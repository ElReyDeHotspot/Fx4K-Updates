// Authenticated, interactive SSH to this router only. No command/transcript logs.
package main

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"flag"
	"io"
	"log"
	"net"
	"net/http"
	"net/url"
	"os"
	"os/exec"
	"os/signal"
	"regexp"
	"strconv"
	"strings"
	"sync"
	"syscall"
	"time"

	"github.com/gorilla/websocket"
	"golang.org/x/crypto/ssh"
)

var tokenPattern = regexp.MustCompile(`^[a-f0-9]{64}$`)
var errHostKey = errors.New("router SSH host key did not match")

type gateway struct {
	target, originPort string
	auth               func(context.Context, string) bool
	keys               func(context.Context) ([]ssh.PublicKey, error)
	active, authSlots  chan struct{}
	mu                 sync.Mutex
	attempts           []time.Time
	connections        map[*websocket.Conn]struct{}
}

func newGateway(target, port string, auth func(context.Context, string) bool, keys func(context.Context) ([]ssh.PublicKey, error)) *gateway {
	return &gateway{target: target, originPort: port, auth: auth, keys: keys, active: make(chan struct{}, 2), authSlots: make(chan struct{}, 4), connections: make(map[*websocket.Conn]struct{})}
}
func (g *gateway) originOK(r *http.Request) bool {
	u, e := url.Parse(r.Header.Get("Origin"))
	if e != nil || u.User != nil || u.Path != "" || u.RawQuery != "" || u.Fragment != "" || u.Scheme != "http" {
		return false
	}
	host, _, e := net.SplitHostPort(r.Host)
	if e != nil {
		return false
	}
	port := u.Port()
	if port == "" {
		port = "80"
	}
	return strings.EqualFold(u.Hostname(), host) && port == g.originPort
}
func (g *gateway) validSession(token string) bool {
	if !tokenPattern.MatchString(token) {
		return false
	}
	select {
	case g.authSlots <- struct{}{}:
		defer func() { <-g.authSlots }()
	default:
		return false
	}
	ctx, cancel := context.WithTimeout(context.Background(), 2*time.Second)
	defer cancel()
	return g.auth(ctx, token)
}
func (g *gateway) admit() bool {
	g.mu.Lock()
	defer g.mu.Unlock()
	now := time.Now()
	kept := g.attempts[:0]
	for _, at := range g.attempts {
		if now.Sub(at) < time.Minute {
			kept = append(kept, at)
		}
	}
	g.attempts = kept
	if len(kept) >= 6 {
		return false
	}
	g.attempts = append(g.attempts, now)
	return true
}
func (g *gateway) closeAll() {
	g.mu.Lock()
	defer g.mu.Unlock()
	for c := range g.connections {
		c.Close()
	}
}
func (g *gateway) routes() http.Handler {
	mux := http.NewServeMux()
	mux.HandleFunc("GET /health", func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Cache-Control", "no-store")
		io.WriteString(w, "QMI-SSH-WEB-1\n")
	})
	mux.HandleFunc("GET /ssh", g.connect)
	return mux
}

type login struct {
	Type     string `json:"type"`
	Password string `json:"password"`
	Cols     uint16 `json:"cols"`
	Rows     uint16 `json:"rows"`
}
type resize struct {
	Type string `json:"type"`
	Cols uint16 `json:"cols"`
	Rows uint16 `json:"rows"`
}

func dimensions(cols, rows uint16) bool { return cols >= 2 && cols <= 500 && rows >= 2 && rows <= 200 }
func strictJSON(data []byte, v any) error {
	d := json.NewDecoder(bytes.NewReader(data))
	d.DisallowUnknownFields()
	if e := d.Decode(v); e != nil {
		return e
	}
	if d.Decode(new(any)) != io.EOF {
		return errors.New("extra JSON")
	}
	return nil
}

func (g *gateway) connect(w http.ResponseWriter, r *http.Request) {
	if !g.originOK(r) {
		http.Error(w, "Origin rejected", http.StatusForbidden)
		return
	}
	cookie, e := r.Cookie("qmi_session")
	if e != nil || !g.validSession(cookie.Value) {
		http.Error(w, "Sign in to QManager", http.StatusUnauthorized)
		return
	}
	select {
	case g.active <- struct{}{}:
		defer func() { <-g.active }()
	default:
		http.Error(w, "Two terminal sessions are already active", http.StatusServiceUnavailable)
		return
	}
	if !g.admit() {
		http.Error(w, "Wait a minute before reconnecting", http.StatusTooManyRequests)
		return
	}
	up := websocket.Upgrader{ReadBufferSize: 4096, WriteBufferSize: 16384, CheckOrigin: g.originOK, EnableCompression: false}
	ws, e := up.Upgrade(w, r, nil)
	if e != nil {
		return
	}
	defer ws.Close()
	g.mu.Lock()
	g.connections[ws] = struct{}{}
	g.mu.Unlock()
	defer func() { g.mu.Lock(); delete(g.connections, ws); g.mu.Unlock() }()
	var writeMu sync.Mutex
	send := func(v any) {
		writeMu.Lock()
		defer writeMu.Unlock()
		ws.SetWriteDeadline(time.Now().Add(10 * time.Second))
		ws.WriteJSON(v)
	}
	fail := func(message string) { send(map[string]any{"type": "error", "message": message}) }
	ws.SetReadLimit(16384)
	ws.SetReadDeadline(time.Now().Add(15 * time.Second))
	kind, data, e := ws.ReadMessage()
	var auth login
	if e != nil || kind != websocket.TextMessage || strictJSON(data, &auth) != nil || auth.Type != "auth" || len(auth.Password) > 1024 || !dimensions(auth.Cols, auth.Rows) {
		fail("Invalid terminal connection request.")
		return
	}
	clear(data)
	data = nil
	defer func() { auth.Password = "" }()
	ctx, cancel := context.WithTimeout(context.Background(), 10*time.Second)
	keys, e := g.keys(ctx)
	if e != nil || len(keys) == 0 {
		cancel()
		fail("The router's SSH host key could not be verified.")
		return
	}
	fingerprint := ""
	cfg := &ssh.ClientConfig{User: "root", Timeout: 10 * time.Second,
		Auth: []ssh.AuthMethod{ssh.PasswordCallback(func() (string, error) { p := auth.Password; auth.Password = ""; return p, nil })},
		HostKeyCallback: func(_ string, _ net.Addr, key ssh.PublicKey) error {
			for _, trusted := range keys {
				if bytes.Equal(trusted.Marshal(), key.Marshal()) {
					fingerprint = ssh.FingerprintSHA256(key)
					return nil
				}
			}
			return errHostKey
		},
	}
	raw, e := (&net.Dialer{Timeout: 10 * time.Second}).DialContext(ctx, "tcp", g.target)
	if e != nil {
		cancel()
		fail("Cannot reach this router's SSH service. Check that SSH is enabled.")
		return
	}
	raw.SetDeadline(time.Now().Add(10 * time.Second))
	conn, chans, requests, e := ssh.NewClientConn(raw, g.target, cfg)
	cfg.Auth = nil
	auth.Password = ""
	cancel()
	if e != nil {
		raw.Close()
		if errors.Is(e, errHostKey) {
			fail("SSH host-key verification failed.")
		} else {
			fail("SSH login failed. Use the root SSH password, which may differ from QManager's password.")
		}
		return
	}
	raw.SetDeadline(time.Time{})
	client := ssh.NewClient(conn, chans, requests)
	defer client.Close()
	session, e := client.NewSession()
	if e != nil {
		fail("Could not open the SSH terminal.")
		return
	}
	defer session.Close()
	stdin, e := session.StdinPipe()
	if e != nil {
		fail("Could not open SSH input.")
		return
	}
	stdout, e := session.StdoutPipe()
	if e != nil {
		fail("Could not open SSH output.")
		return
	}
	stderr, e := session.StderrPipe()
	if e != nil {
		fail("Could not open SSH output.")
		return
	}
	if session.RequestPty("xterm-256color", int(auth.Rows), int(auth.Cols), ssh.TerminalModes{ssh.ECHO: 1, ssh.TTY_OP_ISPEED: 38400, ssh.TTY_OP_OSPEED: 38400}) != nil || session.Shell() != nil {
		fail("The SSH server did not allow an interactive terminal.")
		return
	}
	send(map[string]any{"type": "connected", "target": g.target, "fingerprint": fingerprint})
	alive, stop := context.WithCancel(context.Background())
	defer stop()
	ws.SetReadDeadline(time.Now().Add(60 * time.Second))
	ws.SetPongHandler(func(string) error { return ws.SetReadDeadline(time.Now().Add(60 * time.Second)) })
	var outputWG sync.WaitGroup
	outputWG.Add(2)
	pump := func(reader io.Reader) {
		defer outputWG.Done()
		buf := make([]byte, 16384)
		for {
			n, e := reader.Read(buf)
			if n > 0 {
				writeMu.Lock()
				ws.SetWriteDeadline(time.Now().Add(10 * time.Second))
				err := ws.WriteMessage(websocket.BinaryMessage, buf[:n])
				writeMu.Unlock()
				if err != nil {
					stop()
					return
				}
			}
			if e != nil {
				return
			}
		}
	}
	go pump(stdout)
	go pump(stderr)
	go func() {
		session.Wait()
		outputWG.Wait()
		send(map[string]any{"type": "closed", "message": "SSH session ended."})
		stop()
		ws.Close()
	}()
	go func() {
		tick := time.NewTicker(15 * time.Second)
		defer tick.Stop()
		for {
			select {
			case <-alive.Done():
				return
			case <-tick.C:
				if !g.validSession(cookie.Value) {
					fail("QManager session expired. Sign in again.")
					stop()
					ws.Close()
					return
				}
				if ws.WriteControl(websocket.PingMessage, nil, time.Now().Add(5*time.Second)) != nil {
					stop()
					ws.Close()
					return
				}
			}
		}
	}()
	for {
		kind, data, e = ws.ReadMessage()
		if e != nil {
			return
		}
		if !g.validInput(alive) {
			return
		}
		switch kind {
		case websocket.BinaryMessage:
			if _, e = stdin.Write(data); e != nil {
				return
			}
		case websocket.TextMessage:
			var size resize
			if strictJSON(data, &size) != nil || size.Type != "resize" || !dimensions(size.Cols, size.Rows) {
				fail("Invalid terminal size.")
				return
			}
			if session.WindowChange(int(size.Rows), int(size.Cols)) != nil {
				return
			}
		default:
			return
		}
	}
}
func (g *gateway) validInput(ctx context.Context) bool {
	select {
	case <-ctx.Done():
		return false
	default:
		return true
	}
}

func shellAuthenticator(script string) func(context.Context, string) bool {
	return func(ctx context.Context, token string) bool {
		cmd := exec.CommandContext(ctx, "/bin/sh", script)
		cmd.Stdin = strings.NewReader(token + "\n")
		cmd.Env = []string{"PATH=/usr/sbin:/usr/bin:/sbin:/bin"}
		cmd.Stdout = io.Discard
		cmd.Stderr = io.Discard
		return cmd.Run() == nil
	}
}
func nativeHostKeys(ctx context.Context) ([]ssh.PublicKey, error) {
	var keys []ssh.PublicKey
	for _, file := range []string{"/etc/dropbear/dropbear_ed25519_host_key", "/etc/dropbear/dropbear_rsa_host_key", "/etc/dropbear/dropbear_ecdsa_host_key"} {
		stat, e := os.Stat(file)
		if e != nil || !stat.Mode().IsRegular() {
			continue
		}
		owner, ok := stat.Sys().(*syscall.Stat_t)
		if !ok || owner.Uid != 0 {
			continue
		}
		output, e := exec.CommandContext(ctx, "/usr/bin/dropbearkey", "-y", "-f", file).Output()
		if e != nil {
			continue
		}
		for _, line := range bytes.Split(output, []byte{'\n'}) {
			if key, _, _, _, e := ssh.ParseAuthorizedKey(line); e == nil {
				keys = append(keys, key)
			}
		}
	}
	return keys, nil
}
func localTarget(target string) bool {
	host, port, e := net.SplitHostPort(target)
	if e != nil {
		return false
	}
	n, e := strconv.Atoi(port)
	if e != nil || n < 1 || n > 65535 {
		return false
	}
	ip := net.ParseIP(host)
	if ip == nil {
		return false
	}
	if ip.IsLoopback() {
		return true
	}
	addresses, e := net.InterfaceAddrs()
	if e != nil {
		return false
	}
	for _, a := range addresses {
		if network, ok := a.(*net.IPNet); ok && network.IP.Equal(ip) {
			return true
		}
	}
	return false
}

type repeatFlag []string

func (f *repeatFlag) String() string     { return strings.Join(*f, ",") }
func (f *repeatFlag) Set(s string) error { *f = append(*f, s); return nil }
func main() {
	var listeners repeatFlag
	flag.Var(&listeners, "listen", "Local listener address; repeat for LAN/VPN interfaces")
	target := flag.String("target", "127.0.0.1:22", "This router's SSH endpoint")
	port := flag.String("origin-port", "80", "QManager HTTP port")
	auth := flag.String("auth-script", "/data/qmanager-inseego/ssh-web-auth.sh", "Session validator")
	flag.Parse()
	if !localTarget(*target) || len(listeners) == 0 {
		log.Fatal("SSH gateway requires a local SSH target and explicit listener addresses")
	}
	if _, e := strconv.ParseUint(*port, 10, 16); e != nil {
		log.Fatal("Invalid QManager origin port")
	}
	g := newGateway(*target, *port, shellAuthenticator(*auth), nativeHostKeys)
	var servers []*http.Server
	var sockets []net.Listener
	for _, addr := range listeners {
		host, _, e := net.SplitHostPort(addr)
		if e != nil || net.ParseIP(host) == nil || net.ParseIP(host).IsUnspecified() {
			log.Fatal("Explicit IP listeners are required")
		}
		socket, e := net.Listen("tcp", addr)
		if e != nil {
			for _, s := range sockets {
				s.Close()
			}
			log.Fatal("SSH gateway could not bind its configured listeners")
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
		shutdown, cancel := context.WithTimeout(context.Background(), time.Second)
		server.Shutdown(shutdown)
		cancel()
	}
}
