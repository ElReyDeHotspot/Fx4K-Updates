package main

import (
	"compress/gzip"
	"context"
	"github.com/gorilla/websocket"
	"io"
	"net"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"strings"
	"sync/atomic"
	"testing"
	"time"
)

const token = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"

func fixture(t *testing.T) *gateway {
	t.Helper()
	dir := t.TempDir()
	f, e := os.Create(filepath.Join(dir, "index.html.gz"))
	if e != nil {
		t.Fatal(e)
	}
	z := gzip.NewWriter(f)
	z.Write([]byte("<html>official GUI fixture</html>"))
	z.Close()
	f.Close()
	return newGateway(dir, "80", func(_ context.Context, s string) bool { return s == token }, func(context.Context, string) bool { return true }, func(context.Context, string, string) (net.Conn, error) { return nil, net.ErrClosed })
}
func request(g *gateway, path, origin, cookie string) *httptest.ResponseRecorder {
	r := httptest.NewRequest("GET", "http://127.0.0.1:224"+path, nil)
	r.RemoteAddr = "127.0.0.1:40000"
	if origin != "" {
		r.Header.Set("Origin", origin)
	}
	if cookie != "" {
		r.AddCookie(&http.Cookie{Name: "qmi_session", Value: cookie})
	}
	w := httptest.NewRecorder()
	g.routes().ServeHTTP(w, r)
	return w
}
func TestSessionAndStaticBoundary(t *testing.T) {
	g := fixture(t)
	if got := request(g, "/view/index.html", "", "").Code; got != 401 {
		t.Fatal(got)
	}
	if got := request(g, "/view/index.html", "", "wrong").Code; got != 401 {
		t.Fatal(got)
	}
	w := request(g, "/view/index.html", "", token)
	if w.Code != 200 || !strings.Contains(w.Body.String(), "official GUI fixture") {
		t.Fatal(w.Code, w.Body.String())
	}
	if w.Header().Get("Cache-Control") != "no-store" || !strings.Contains(w.Header().Get("Content-Type"), "text/html") {
		t.Fatal(w.Header())
	}
	for _, path := range []string{"/view/../secret", "/view/", "/view/./index.html", "/view/missing", "/other/index.html"} {
		if got := request(g, path, "", token).Code; got != 404 {
			t.Fatal(path, got)
		}
	}
	outside := filepath.Join(t.TempDir(), "outside.gz")
	os.WriteFile(outside, []byte("bad"), 0600)
	if os.Symlink(outside, filepath.Join(g.assets, "escape.gz")) == nil {
		if request(g, "/view/escape", "", token).Code != 404 {
			t.Fatal("symlink escaped asset root")
		}
	}
}
func TestGzipAndCrossSite(t *testing.T) {
	g := fixture(t)
	r := httptest.NewRequest("GET", "http://127.0.0.1:224/view/index.html", nil)
	r.AddCookie(&http.Cookie{Name: "qmi_session", Value: token})
	r.Header.Set("Accept-Encoding", "gzip")
	w := httptest.NewRecorder()
	g.routes().ServeHTTP(w, r)
	if w.Code != 200 || w.Header().Get("Content-Encoding") != "gzip" {
		t.Fatal(w.Code, w.Header())
	}
	z, e := gzip.NewReader(w.Body)
	if e != nil {
		t.Fatal(e)
	}
	b, _ := io.ReadAll(z)
	if !strings.Contains(string(b), "official GUI") {
		t.Fatal(string(b))
	}
	r.Header.Set("Sec-Fetch-Site", "cross-site")
	w = httptest.NewRecorder()
	g.routes().ServeHTTP(w, r)
	if w.Code != 403 {
		t.Fatal(w.Code)
	}
}

func TestUncompressedVendorAssets(t *testing.T) {
	g := fixture(t)
	for name, data := range map[string][]byte{"config.json": []byte(`{"vendor":true}`), "font.woff2": {0x77, 0x4f, 0x46, 0x32, 0, 1}} {
		if e := os.WriteFile(filepath.Join(g.assets, name), data, 0600); e != nil {
			t.Fatal(e)
		}
		w := request(g, "/view/"+name, "", token)
		if w.Code != 200 || string(w.Body.Bytes()) != string(data) || w.Header().Get("Content-Encoding") != "" {
			t.Fatal(name, w.Code, w.Header())
		}
	}
}
func TestOriginAndAdminBoundaries(t *testing.T) {
	g := fixture(t)
	for _, o := range []string{"http://127.0.0.1", "http://127.0.0.1:224"} {
		r := httptest.NewRequest("GET", "http://127.0.0.1:224/api/ws", nil)
		r.Header.Set("Origin", o)
		if !g.originOK(r) {
			t.Fatal(o)
		}
	}
	for _, o := range []string{"null", "https://127.0.0.1", "http://evil.test:224", "http://127.0.0.1:9330", "http://127.0.0.1/path", "http://user@127.0.0.1"} {
		if request(g, "/api/ws", o, token).Code != 403 {
			t.Fatal(o)
		}
	}
	if request(g, "/cgi/perform-update.sh", "", token).Code != 403 {
		t.Fatal("vendor update was permitted")
	}
	r := httptest.NewRequest("POST", "http://127.0.0.1:224/cgi/perform-reset.sh", nil)
	r.AddCookie(&http.Cookie{Name: "qmi_session", Value: token})
	w := httptest.NewRecorder()
	g.routes().ServeHTTP(w, r)
	if w.Code != 403 {
		t.Fatal(w.Code)
	}
	r = httptest.NewRequest("GET", "http://127.0.0.1:224/health", nil)
	r.RemoteAddr = "192.0.2.1:2000"
	w = httptest.NewRecorder()
	g.routes().ServeHTTP(w, r)
	if w.Code != 404 {
		t.Fatal("nonlocal health")
	}
}
func TestMessageHooksAndFirmwareRestrictions(t *testing.T) {
	g := fixture(t)
	var actions []string
	g.action = func(_ context.Context, a string) bool { actions = append(actions, a); return true }
	for _, msg := range []string{`{"type":"request_current_state"}`, `{"type":"server_auto_connect","data":{"server":"closest"}}`, `{"type":"server_disconnect"}`, `{"type":"logout"}`, `{"type":"set_pep_enabled","data":{"enable":false}}`, `{"type":"set_connection_transport","data":{"transport_mode":"UDP"}}`} {
		if e := g.inspectMessage(context.Background(), []byte(msg)); e != nil {
			t.Fatal(msg, e)
		}
	}
	for _, msg := range []string{`["request_current_state",null,"speedify_ui"]`, `["request_networks",{}]`, `["set_pep_enabled",{"enable":false},"speedify_ui"]`} {
		if e := g.inspectMessage(context.Background(), []byte(msg)); e != nil {
			t.Fatal(msg, e)
		}
	}
	if strings.Join(actions, ",") != "connect,disconnect,disconnect" {
		t.Fatal(actions)
	}
	for _, msg := range []string{`{}`, `notjson`, `{"type":"set_startup_connect","data":{"connect":true}}`, `{"type":"set_pep_enabled","data":{"enable":true}}`, `{"type":"set_connection_transport","data":{"transport_mode":"TCP"}}`} {
		if g.inspectMessage(context.Background(), []byte(msg)) == nil {
			t.Fatal(msg)
		}
	}
	for _, msg := range []string{`[]`, `["request_current_state"]`, `[5,null]`, `["set_startup_connect",{"connect":true},"speedify_ui"]`, `["set_pep_enabled",{"enable":true},"speedify_ui"]`, `["set_connection_transport",{"transport_mode":"TCP"},"speedify_ui"]`} {
		if g.inspectMessage(context.Background(), []byte(msg)) == nil {
			t.Fatal(msg)
		}
	}
	g.action = func(context.Context, string) bool { return false }
	if g.inspectMessage(context.Background(), []byte(`{"type":"server_auto_connect"}`)) == nil {
		t.Fatal("failed hook accepted")
	}
}
func TestWebSocketForwardingAndFailedHook(t *testing.T) {
	var forwarded atomic.Int32
	var rejectAction atomic.Bool
	backend := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		up := websocket.Upgrader{CheckOrigin: func(r *http.Request) bool { return r.Header.Get("Origin") == "null" }, Subprotocols: []string{"event-protocol"}}
		c, e := up.Upgrade(w, r, nil)
		if e != nil {
			return
		}
		defer c.Close()
		for {
			kind, data, e := c.ReadMessage()
			if e != nil {
				return
			}
			forwarded.Add(1)
			c.WriteMessage(kind, data)
		}
	}))
	defer backend.Close()
	address := strings.TrimPrefix(backend.URL, "http://")
	g := fixture(t)
	g.action = func(context.Context, string) bool { return !rejectAction.Load() }
	g.dial = func(ctx context.Context, _, _ string) (net.Conn, error) {
		return (&net.Dialer{}).DialContext(ctx, "tcp", address)
	}
	server := httptest.NewServer(g.routes())
	defer server.Close()
	dial := websocket.Dialer{Subprotocols: []string{"event-protocol"}}
	headers := http.Header{"Cookie": []string{"qmi_session=" + token}, "Origin": []string{server.URL}}
	c, _, e := dial.Dial("ws"+strings.TrimPrefix(server.URL, "http")+"/api/ws", headers)
	if e != nil {
		t.Fatal(e)
	}
	defer c.Close()
	if c.Subprotocol() != "event-protocol" {
		t.Fatal(c.Subprotocol())
	}
	c.WriteMessage(websocket.TextMessage, []byte(`["request_current_state",null,"speedify_ui"]`))
	c.SetReadDeadline(time.Now().Add(2 * time.Second))
	_, data, e := c.ReadMessage()
	if e != nil || string(data) != `["request_current_state",null,"speedify_ui"]` {
		t.Fatal(e, string(data))
	}
	rejectAction.Store(true)
	c.WriteMessage(websocket.TextMessage, []byte(`["server_auto_connect",{"server":"closest"},"speedify_ui"]`))
	_, _, e = c.ReadMessage()
	if !websocket.IsCloseError(e, websocket.ClosePolicyViolation) {
		t.Fatal(e)
	}
	if forwarded.Load() != 1 {
		t.Fatal("Failed connection command reached vendor", forwarded.Load())
	}
}
func TestFreshSessionRevalidation(t *testing.T) {
	g := fixture(t)
	var valid atomic.Bool
	valid.Store(true)
	g.auth = func(context.Context, string) bool { return valid.Load() }
	if !g.validSession(token, false) {
		t.Fatal("valid rejected")
	}
	valid.Store(false)
	if g.validSession(token, true) || g.validSession(token, false) {
		t.Fatal("expired session retained")
	}
}
