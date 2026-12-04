// Authenticated gateway for the unchanged publisher GUI. No credentials or message logs.
package main

import (
	"bytes"
	"compress/gzip"
	"context"
	"encoding/json"
	"errors"
	"flag"
	"io"
	"log"
	"mime"
	"net"
	"net/http"
	"net/url"
	"os"
	"os/exec"
	"os/signal"
	"path/filepath"
	"regexp"
	"strconv"
	"strings"
	"sync"
	"syscall"
	"time"

	"github.com/gorilla/websocket"
)

var tokenPattern = regexp.MustCompile(`^[a-f0-9]{64}$`)

type gateway struct {
	assets, originPort string
	auth               func(context.Context, string) bool
	action             func(context.Context, string) bool
	dial               func(context.Context, string, string) (net.Conn, error)
	active, authSlots  chan struct{}
	mu                 sync.Mutex
	connections        map[*websocket.Conn]struct{}
	cached             map[string]time.Time
}

func newGateway(assets, port string, auth func(context.Context, string) bool, action func(context.Context, string) bool, dial func(context.Context, string, string) (net.Conn, error)) *gateway {
	return &gateway{assets: assets, originPort: port, auth: auth, action: action, dial: dial, active: make(chan struct{}, 4), authSlots: make(chan struct{}, 4), connections: map[*websocket.Conn]struct{}{}, cached: map[string]time.Time{}}
}
func (g *gateway) originOK(r *http.Request) bool {
	u, e := url.Parse(r.Header.Get("Origin"))
	if e != nil || u.User != nil || u.Path != "" || u.RawQuery != "" || u.Fragment != "" || u.Scheme != "http" {
		return false
	}
	host, gatewayPort, e := net.SplitHostPort(r.Host)
	if e != nil {
		return false
	}
	port := u.Port()
	if port == "" {
		port = "80"
	}
	return strings.EqualFold(u.Hostname(), host) && (port == g.originPort || port == gatewayPort)
}
func (g *gateway) validSession(token string, fresh bool) bool {
	if !tokenPattern.MatchString(token) {
		return false
	}
	g.mu.Lock()
	until := g.cached[token]
	g.mu.Unlock()
	if !fresh && time.Now().Before(until) {
		return true
	}
	select {
	case g.authSlots <- struct{}{}:
		defer func() { <-g.authSlots }()
	default:
		return false
	}
	ctx, cancel := context.WithTimeout(context.Background(), 2*time.Second)
	defer cancel()
	ok := g.auth(ctx, token)
	g.mu.Lock()
	defer g.mu.Unlock()
	if len(g.cached) > 64 {
		clear(g.cached)
	}
	if ok {
		g.cached[token] = time.Now().Add(5 * time.Second)
	} else {
		delete(g.cached, token)
	}
	return ok
}
func (g *gateway) routes() http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Cache-Control", "no-store")
		w.Header().Set("X-Content-Type-Options", "nosniff")
		w.Header().Set("Referrer-Policy", "no-referrer")
		if r.URL.Path == "/health" {
			host, _, _ := net.SplitHostPort(r.RemoteAddr)
			if r.Method != "GET" || !net.ParseIP(host).IsLoopback() {
				http.Error(w, "Not found", 404)
				return
			}
			io.WriteString(w, "QMI-SPEEDIFY-WEB-1\n")
			return
		}
		if r.Header.Get("Sec-Fetch-Site") == "cross-site" {
			http.Error(w, "Origin rejected", 403)
			return
		}
		cookie, e := r.Cookie("qmi_session")
		if e != nil || !g.validSession(cookie.Value, false) {
			http.Error(w, "Sign in to QManager, then reopen Speedify.", 401)
			return
		}
		if r.URL.Path == "/api/ws" {
			g.connect(w, r, cookie.Value)
			return
		}
		if r.Method != "GET" && r.Method != "HEAD" {
			http.Error(w, "Use QManager to install, update, restart or reset Speedify.", 403)
			return
		}
		if strings.HasPrefix(r.URL.Path, "/cgi/") {
			http.Error(w, "Use QManager to install, update, restart or reset Speedify.", 403)
			return
		}
		if r.URL.Path == "/" {
			http.Redirect(w, r, "/view/index.html#/?wsPort=match&wsEndpoint=/api/ws", http.StatusTemporaryRedirect)
			return
		}
		g.static(w, r)
	})
}
func (g *gateway) static(w http.ResponseWriter, r *http.Request) {
	name := strings.TrimPrefix(r.URL.Path, "/view/")
	if name == r.URL.Path || name == "" || strings.Contains(name, "\\") || strings.HasPrefix(name, "/") {
		http.NotFound(w, r)
		return
	}
	for _, part := range strings.Split(name, "/") {
		if part == ".." || part == "." || part == "" {
			http.NotFound(w, r)
			return
		}
	}
	target := filepath.Join(g.assets, filepath.FromSlash(name)) + ".gz"
	resolved, e := filepath.EvalSymlinks(target)
	compressed := true
	if os.IsNotExist(e) {
		compressed = false
		resolved, e = filepath.EvalSymlinks(strings.TrimSuffix(target, ".gz"))
	}
	if e != nil {
		http.NotFound(w, r)
		return
	}
	root, e := filepath.EvalSymlinks(g.assets)
	if e != nil || !strings.HasPrefix(resolved, root+string(filepath.Separator)) {
		http.NotFound(w, r)
		return
	}
	file, e := os.Open(resolved)
	if e != nil {
		http.NotFound(w, r)
		return
	}
	defer file.Close()
	info, e := file.Stat()
	if e != nil || !info.Mode().IsRegular() {
		http.NotFound(w, r)
		return
	}
	contentType := mime.TypeByExtension(filepath.Ext(name))
	if contentType == "" {
		contentType = "application/octet-stream"
	}
	w.Header().Set("Content-Type", contentType)
	if !compressed {
		http.ServeContent(w, r, name, info.ModTime(), file)
		return
	}
	w.Header().Set("Vary", "Accept-Encoding")
	if strings.Contains(r.Header.Get("Accept-Encoding"), "gzip") {
		w.Header().Set("Content-Encoding", "gzip")
		http.ServeContent(w, r, name, info.ModTime(), file)
		return
	}
	zr, e := gzip.NewReader(file)
	if e != nil {
		http.Error(w, "Invalid GUI asset", 500)
		return
	}
	defer zr.Close()
	data, e := io.ReadAll(io.LimitReader(zr, 8*1024*1024+1))
	if e != nil || len(data) > 8*1024*1024 {
		http.Error(w, "Invalid GUI asset", 500)
		return
	}
	http.ServeContent(w, r, name, info.ModTime(), bytes.NewReader(data))
}
func (g *gateway) inspectMessage(ctx context.Context, data []byte) error {
	var msg struct {
		Type string          `json:"type"`
		Data json.RawMessage `json:"data"`
	}
	trimmed := bytes.TrimSpace(data)
	if len(trimmed) > 0 && trimmed[0] == '[' {
		// The publisher serializer emits [type, data, "speedify_ui"]. Keep
		// the original frame unchanged when forwarding to the daemon.
		var frame []json.RawMessage
		if json.Unmarshal(trimmed, &frame) != nil || len(frame) < 2 || len(frame) > 3 || json.Unmarshal(frame[0], &msg.Type) != nil {
			return errors.New("Invalid Speedify request")
		}
		msg.Data = frame[1]
	} else if json.Unmarshal(data, &msg) != nil {
		return errors.New("Invalid Speedify request")
	}
	if msg.Type == "" {
		return errors.New("Invalid Speedify request")
	}
	action := ""
	switch msg.Type {
	case "server_auto_connect":
		action = "connect"
	case "server_disconnect", "logout":
		action = "disconnect"
	case "set_startup_connect":
		return errors.New("Use QManager's startup setting")
	case "set_pep_enabled":
		var p struct {
			Enable bool `json:"enable"`
		}
		if json.Unmarshal(msg.Data, &p) != nil || p.Enable {
			return errors.New("This firmware requires TCP PEP off")
		}
	case "set_connection_transport":
		var p struct {
			Transport string `json:"transport_mode"`
		}
		if json.Unmarshal(msg.Data, &p) != nil || !strings.EqualFold(p.Transport, "udp") {
			return errors.New("This firmware requires UDP transport")
		}
	}
	if action != "" && !g.action(ctx, action) {
		return errors.New("QManager could not apply this request; check activation and WAN Bonding status")
	}
	return nil
}
func (g *gateway) connect(w http.ResponseWriter, r *http.Request, token string) {
	if r.Method != "GET" || !g.originOK(r) {
		http.Error(w, "Origin rejected", 403)
		return
	}
	select {
	case g.active <- struct{}{}:
		defer func() { <-g.active }()
	default:
		http.Error(w, "Close another Speedify window first", 503)
		return
	}
	ctx, cancel := context.WithTimeout(r.Context(), 5*time.Second)
	dialer := websocket.Dialer{NetDialContext: g.dial, HandshakeTimeout: 5 * time.Second, Subprotocols: []string{"event-protocol"}}
	headers := http.Header{"Origin": []string{"null"}}
	upstream, _, e := dialer.DialContext(ctx, "ws://localhost:9330/", headers)
	cancel()
	if e != nil {
		http.Error(w, "Start Speedify in QManager, then reopen its GUI.", 503)
		return
	}
	defer upstream.Close()
	upgrader := websocket.Upgrader{CheckOrigin: g.originOK, Subprotocols: []string{"event-protocol"}, ReadBufferSize: 4096, WriteBufferSize: 4096}
	client, e := upgrader.Upgrade(w, r, nil)
	if e != nil {
		return
	}
	defer client.Close()
	g.mu.Lock()
	g.connections[client] = struct{}{}
	g.mu.Unlock()
	defer func() { g.mu.Lock(); delete(g.connections, client); g.mu.Unlock() }()
	client.SetReadLimit(1024 * 1024)
	upstream.SetReadLimit(4 * 1024 * 1024)
	done := make(chan struct{})
	var once sync.Once
	finish := func() { once.Do(func() { close(done); client.Close(); upstream.Close() }) }
	defer finish()
	go func() {
		defer finish()
		for {
			kind, data, err := upstream.ReadMessage()
			if err != nil {
				return
			}
			client.SetWriteDeadline(time.Now().Add(10 * time.Second))
			if client.WriteMessage(kind, data) != nil {
				return
			}
		}
	}()
	go func() {
		ticker := time.NewTicker(10 * time.Second)
		defer ticker.Stop()
		for {
			select {
			case <-done:
				return
			case <-ticker.C:
				if !g.validSession(token, true) {
					finish()
					return
				}
			}
		}
	}()
	for {
		kind, data, err := client.ReadMessage()
		if err != nil {
			return
		}
		if kind != websocket.TextMessage {
			return
		}
		ctx, cancel := context.WithTimeout(context.Background(), 20*time.Second)
		err = g.inspectMessage(ctx, data)
		cancel()
		if err != nil {
			client.WriteControl(websocket.CloseMessage, websocket.FormatCloseMessage(websocket.ClosePolicyViolation, err.Error()), time.Now().Add(time.Second))
			return
		}
		upstream.SetWriteDeadline(time.Now().Add(10 * time.Second))
		if upstream.WriteMessage(kind, data) != nil {
			return
		}
	}
}
func (g *gateway) closeAll() {
	g.mu.Lock()
	defer g.mu.Unlock()
	for c := range g.connections {
		c.Close()
	}
}
func shellAuth(script string) func(context.Context, string) bool {
	return func(ctx context.Context, token string) bool {
		cmd := exec.CommandContext(ctx, "/bin/sh", script)
		cmd.Stdin = strings.NewReader(token + "\n")
		cmd.Env = []string{"PATH=/usr/sbin:/usr/bin:/sbin:/bin"}
		cmd.Stdout = io.Discard
		cmd.Stderr = io.Discard
		return cmd.Run() == nil
	}
}
func shellAction(script string) func(context.Context, string) bool {
	return func(ctx context.Context, action string) bool {
		if action != "connect" && action != "disconnect" {
			return false
		}
		cmd := exec.CommandContext(ctx, "/bin/sh", script, action)
		cmd.Env = []string{"PATH=/usr/sbin:/usr/bin:/sbin:/bin"}
		cmd.Stdout = io.Discard
		cmd.Stderr = io.Discard
		return cmd.Run() == nil
	}
}

type repeatFlag []string

func (f *repeatFlag) String() string     { return strings.Join(*f, ",") }
func (f *repeatFlag) Set(s string) error { *f = append(*f, s); return nil }
func main() {
	var listeners repeatFlag
	flag.Var(&listeners, "listen", "Explicit LAN or VPN listener address; repeat")
	assets := flag.String("assets", "", "Publisher docroot")
	auth := flag.String("auth-script", "/data/qmanager-inseego/ssh-web-auth.sh", "QManager session validator")
	action := flag.String("action-script", "/data/qmanager-inseego/speedify-web-action.sh", "Managed connection hook")
	port := flag.String("origin-port", "80", "QManager HTTP port")
	flag.Parse()
	if len(listeners) == 0 || *assets == "" {
		log.Fatal("Explicit listeners and GUI assets are required")
	}
	if _, e := strconv.ParseUint(*port, 10, 16); e != nil {
		log.Fatal("Invalid QManager origin port")
	}
	g := newGateway(*assets, *port, shellAuth(*auth), shellAction(*action), namespaceDial)
	var servers []*http.Server
	var sockets []net.Listener
	for _, addr := range listeners {
		host, _, e := net.SplitHostPort(addr)
		if e != nil || net.ParseIP(host) == nil || net.ParseIP(host).IsUnspecified() {
			log.Fatal("Explicit IP listeners required")
		}
		socket, e := net.Listen("tcp", addr)
		if e != nil {
			for _, s := range sockets {
				s.Close()
			}
			log.Fatal("Speedify GUI could not bind its configured listeners")
		}
		sockets = append(sockets, socket)
	}
	for _, socket := range sockets {
		server := &http.Server{Handler: g.routes(), ReadHeaderTimeout: 5 * time.Second, IdleTimeout: 30 * time.Second, MaxHeaderBytes: 8192, ErrorLog: log.New(io.Discard, "", 0)}
		servers = append(servers, server)
		go server.Serve(socket)
	}
	ctx, stop := signal.NotifyContext(context.Background(), syscall.SIGTERM, os.Interrupt)
	defer stop()
	<-ctx.Done()
	g.closeAll()
	for _, server := range servers {
		ctx, cancel := context.WithTimeout(context.Background(), time.Second)
		server.Shutdown(ctx)
		cancel()
	}
}
