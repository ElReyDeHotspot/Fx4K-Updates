package main

import (
	"bytes"
	"context"
	"crypto/ed25519"
	"crypto/rand"
	"encoding/json"
	"errors"
	"io"
	"net"
	"net/http"
	"net/http/httptest"
	"os"
	"strings"
	"sync"
	"sync/atomic"
	"testing"
	"time"

	"github.com/gorilla/websocket"
	"golang.org/x/crypto/ssh"
)

const testToken = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"

type fakeSSH struct {
	key           ssh.Signer
	passwordCalls atomic.Int32
	open          atomic.Int32
	sizes         chan [2]uint32
}

func startSSH(t *testing.T) (string, *fakeSSH) {
	t.Helper()
	_, private, e := ed25519.GenerateKey(rand.Reader)
	if e != nil {
		t.Fatal(e)
	}
	key, e := ssh.NewSignerFromKey(private)
	if e != nil {
		t.Fatal(e)
	}
	state := &fakeSSH{key: key, sizes: make(chan [2]uint32, 8)}
	cfg := &ssh.ServerConfig{PasswordCallback: func(c ssh.ConnMetadata, p []byte) (*ssh.Permissions, error) {
		state.passwordCalls.Add(1)
		if c.User() == "root" && string(p) == "test-password" {
			return nil, nil
		}
		return nil, errors.New("bad login")
	}}
	cfg.AddHostKey(key)
	listener, e := net.Listen("tcp", "127.0.0.1:0")
	if e != nil {
		t.Fatal(e)
	}
	t.Cleanup(func() { listener.Close() })
	go func() {
		for {
			raw, e := listener.Accept()
			if e != nil {
				return
			}
			go func() {
				conn, chans, reqs, e := ssh.NewServerConn(raw, cfg)
				if e != nil {
					raw.Close()
					return
				}
				state.open.Add(1)
				defer state.open.Add(-1)
				defer conn.Close()
				go ssh.DiscardRequests(reqs)
				for ch := range chans {
					if ch.ChannelType() != "session" {
						ch.Reject(ssh.UnknownChannelType, "sessions only")
						continue
					}
					channel, requests, e := ch.Accept()
					if e != nil {
						return
					}
					var shell sync.Once
					go func() {
						defer channel.Close()
						for r := range requests {
							switch r.Type {
							case "pty-req":
								var p struct {
									Term                      string
									Cols, Rows, Width, Height uint32
									Modes                     string
								}
								if ssh.Unmarshal(r.Payload, &p) == nil {
									state.sizes <- [2]uint32{p.Cols, p.Rows}
								}
								r.Reply(true, nil)
							case "window-change":
								var p struct{ Cols, Rows, Width, Height uint32 }
								if ssh.Unmarshal(r.Payload, &p) == nil {
									state.sizes <- [2]uint32{p.Cols, p.Rows}
								}
								if r.WantReply {
									r.Reply(true, nil)
								}
							case "shell":
								r.Reply(true, nil)
								shell.Do(func() {
									go func() {
										channel.Write([]byte("ready\r\n"))
										buf := make([]byte, 4096)
										for {
											n, e := channel.Read(buf)
											if n > 0 {
												if bytes.Contains(buf[:n], []byte("exit")) {
													channel.Write([]byte("bye\r\n"))
													channel.SendRequest("exit-status", false, ssh.Marshal(struct{ Status uint32 }{0}))
													channel.Close()
													return
												}
												channel.Write(append([]byte("echo:"), buf[:n]...))
											}
											if e != nil {
												return
											}
										}
									}()
								})
							default:
								r.Reply(false, nil)
							}
						}
					}()
				}
			}()
		}
	}()
	return listener.Addr().String(), state
}
func setupGateway(t *testing.T) (*gateway, *httptest.Server, *fakeSSH) {
	t.Helper()
	target, remote := startSSH(t)
	g := newGateway(target, "80", func(_ context.Context, token string) bool { return token == testToken }, func(context.Context) ([]ssh.PublicKey, error) { return []ssh.PublicKey{remote.key.PublicKey()}, nil })
	server := httptest.NewServer(g.routes())
	t.Cleanup(func() { g.closeAll(); server.Close() })
	return g, server, remote
}
func dialGateway(t *testing.T, server *httptest.Server, token, origin string) (*websocket.Conn, *http.Response, error) {
	t.Helper()
	h := http.Header{}
	if token != "" {
		h.Set("Cookie", "qmi_session="+token)
	}
	if origin != "" {
		h.Set("Origin", origin)
	}
	return websocket.DefaultDialer.Dial("ws"+strings.TrimPrefix(server.URL, "http")+"/ssh", h)
}
func loginWS(t *testing.T, server *httptest.Server, password string) *websocket.Conn {
	t.Helper()
	ws, _, e := dialGateway(t, server, testToken, "http://127.0.0.1")
	if e != nil {
		t.Fatal(e)
	}
	t.Cleanup(func() { ws.Close() })
	ws.SetReadDeadline(time.Now().Add(5 * time.Second))
	if e = ws.WriteJSON(login{Type: "auth", Password: password, Cols: 80, Rows: 24}); e != nil {
		t.Fatal(e)
	}
	return ws
}
func readControl(t *testing.T, ws *websocket.Conn) map[string]any {
	t.Helper()
	for {
		kind, data, e := ws.ReadMessage()
		if e != nil {
			t.Fatal(e)
		}
		if kind == websocket.TextMessage {
			var v map[string]any
			if e = json.Unmarshal(data, &v); e != nil {
				t.Fatal(e)
			}
			return v
		}
	}
}
func waitFor(t *testing.T, check func() bool) {
	t.Helper()
	until := time.Now().Add(2 * time.Second)
	for time.Now().Before(until) {
		if check() {
			return
		}
		time.Sleep(10 * time.Millisecond)
	}
	t.Fatal("condition not reached")
}
func TestOriginAndSessionGuards(t *testing.T) {
	_, server, remote := setupGateway(t)
	for _, c := range []struct {
		token, origin string
		code          int
	}{
		{"", "http://127.0.0.1", 401}, {"bad", "http://127.0.0.1", 401}, {strings.Repeat("b", 64), "http://127.0.0.1", 401},
		{testToken, "", 403}, {testToken, "http://evil.example", 403}, {testToken, "http://127.0.0.1:8080", 403}, {testToken, "http://user@127.0.0.1", 403}, {testToken, "https://127.0.0.1", 403},
	} {
		ws, response, e := dialGateway(t, server, c.token, c.origin)
		if ws != nil {
			ws.Close()
		}
		if e == nil || response == nil || response.StatusCode != c.code {
			t.Fatalf("guard: got %v/%v, expected %d", e, response, c.code)
		}
	}
	if remote.passwordCalls.Load() != 0 {
		t.Fatal("unauthenticated request reached SSH")
	}
}
func TestInteractiveSSHAndResize(t *testing.T) {
	_, server, remote := setupGateway(t)
	ws := loginWS(t, server, "test-password")
	v := readControl(t, ws)
	if v["type"] != "connected" || v["fingerprint"] != ssh.FingerprintSHA256(remote.key.PublicKey()) {
		t.Fatal(v)
	}
	initial := <-remote.sizes
	if initial != [2]uint32{80, 24} {
		t.Fatal(initial)
	}
	ws.WriteJSON(resize{Type: "resize", Cols: 101, Rows: 42})
	select {
	case s := <-remote.sizes:
		if s != [2]uint32{101, 42} {
			t.Fatal(s)
		}
	case <-time.After(time.Second):
		t.Fatal("resize missing")
	}
	ws.WriteMessage(websocket.BinaryMessage, []byte("hello\r\x03"))
	var output []byte
	for !bytes.Contains(output, []byte("echo:hello\r\x03")) {
		kind, b, e := ws.ReadMessage()
		if e != nil {
			t.Fatal(e)
		}
		if kind == websocket.BinaryMessage {
			output = append(output, b...)
		}
	}
	ws.WriteMessage(websocket.BinaryMessage, []byte("exit\r"))
	closed := false
	for !closed {
		kind, b, e := ws.ReadMessage()
		if e != nil {
			t.Fatal(e)
		}
		if kind == websocket.BinaryMessage {
			output = append(output, b...)
		} else {
			var msg map[string]any
			json.Unmarshal(b, &msg)
			closed = msg["type"] == "closed"
		}
	}
	if !bytes.Contains(output, []byte("bye\r\n")) {
		t.Fatal("final SSH output was lost")
	}
}
func TestWrongPasswordDoesNotOpenShell(t *testing.T) {
	_, server, remote := setupGateway(t)
	ws := loginWS(t, server, "wrong-password")
	v := readControl(t, ws)
	if v["type"] != "error" {
		t.Fatal(v)
	}
	waitFor(t, func() bool { return remote.open.Load() == 0 })
}
func TestHostKeyMismatchNeverSendsPassword(t *testing.T) {
	g, server, remote := setupGateway(t)
	_, private, _ := ed25519.GenerateKey(rand.Reader)
	wrong, _ := ssh.NewSignerFromKey(private)
	g.keys = func(context.Context) ([]ssh.PublicKey, error) { return []ssh.PublicKey{wrong.PublicKey()}, nil }
	ws := loginWS(t, server, "test-password")
	v := readControl(t, ws)
	if v["type"] != "error" {
		t.Fatal(v)
	}
	if remote.passwordCalls.Load() != 0 {
		t.Fatal("password sent before host-key verification")
	}
}
func TestDisconnectClosesSSH(t *testing.T) {
	g, server, remote := setupGateway(t)
	ws := loginWS(t, server, "test-password")
	if readControl(t, ws)["type"] != "connected" {
		t.Fatal("not connected")
	}
	ws.Close()
	waitFor(t, func() bool { return remote.open.Load() == 0 && len(g.active) == 0 })
}
func TestInvalidFirstFrameNeverDialsSSH(t *testing.T) {
	_, server, remote := setupGateway(t)
	ws, _, e := dialGateway(t, server, testToken, "http://127.0.0.1")
	if e != nil {
		t.Fatal(e)
	}
	defer ws.Close()
	ws.WriteMessage(websocket.BinaryMessage, []byte("whoami\n"))
	if readControl(t, ws)["type"] != "error" {
		t.Fatal("invalid login accepted")
	}
	if remote.passwordCalls.Load() != 0 {
		t.Fatal("invalid request reached SSH")
	}
}
func TestInvalidResizeTerminatesSession(t *testing.T) {
	_, server, remote := setupGateway(t)
	ws := loginWS(t, server, "test-password")
	readControl(t, ws)
	ws.WriteJSON(resize{Type: "resize", Cols: 0, Rows: 24})
	if readControl(t, ws)["type"] != "error" {
		t.Fatal("bad size accepted")
	}
	waitFor(t, func() bool { return remote.open.Load() == 0 })
}
func TestConcurrentSessionLimit(t *testing.T) {
	_, server, _ := setupGateway(t)
	var sockets []*websocket.Conn
	defer func() {
		for _, ws := range sockets {
			ws.Close()
		}
	}()
	for range 2 {
		ws, _, e := dialGateway(t, server, testToken, "http://127.0.0.1")
		if e != nil {
			t.Fatal(e)
		}
		sockets = append(sockets, ws)
	}
	ws, response, e := dialGateway(t, server, testToken, "http://127.0.0.1")
	if ws != nil {
		ws.Close()
	}
	if e == nil || response.StatusCode != 503 {
		t.Fatal("session limit missing")
	}
}
func TestConnectionAttemptLimit(t *testing.T) {
	g, server, _ := setupGateway(t)
	for range 6 {
		ws, _, e := dialGateway(t, server, testToken, "http://127.0.0.1")
		if e != nil {
			t.Fatal(e)
		}
		ws.Close()
		waitFor(t, func() bool { return len(g.active) == 0 })
	}
	ws, response, e := dialGateway(t, server, testToken, "http://127.0.0.1")
	if ws != nil {
		ws.Close()
	}
	if e == nil || response.StatusCode != 429 {
		t.Fatal("attempt limit missing")
	}
}
func TestSessionRevocation(t *testing.T) {
	g, server, remote := setupGateway(t)
	var allowed atomic.Bool
	allowed.Store(true)
	g.auth = func(context.Context, string) bool { return allowed.Load() }
	ws := loginWS(t, server, "test-password")
	readControl(t, ws)
	allowed.Store(false)
	ws.SetReadDeadline(time.Now().Add(20 * time.Second))
	if readControl(t, ws)["type"] != "error" {
		t.Fatal("revocation missing")
	}
	waitFor(t, func() bool { return remote.open.Load() == 0 })
}
func TestLocalTargetsAndDimensions(t *testing.T) {
	for _, s := range []string{"example.com:22", "192.0.2.1:22", "0.0.0.0:22", "127.0.0.1:0", "127.0.0.1:65536"} {
		if localTarget(s) {
			t.Fatal("nonlocal/invalid target accepted", s)
		}
	}
	if !localTarget("127.0.0.1:22") || !localTarget("[::1]:22") {
		t.Fatal("loopback target rejected")
	}
	if dimensions(0, 24) || dimensions(80, 201) || dimensions(501, 24) || !dimensions(80, 24) {
		t.Fatal("bad size bounds")
	}
}
func TestHealthDoesNotOpenSSH(t *testing.T) {
	_, server, remote := setupGateway(t)
	r, e := http.Get(server.URL + "/health")
	if e != nil {
		t.Fatal(e)
	}
	defer r.Body.Close()
	body, _ := io.ReadAll(r.Body)
	if string(body) != "QMI-SSH-WEB-1\n" || remote.passwordCalls.Load() != 0 {
		t.Fatal("unexpected health side effects")
	}
}

// Opt-in on the actual router: verify its pinned host key, but never send a password.
func TestNativeRouterHostKey(t *testing.T) {
	if os.Getenv("QMI_NATIVE_SSH_TEST") != "1" {
		t.Skip("native router only")
	}
	target := os.Getenv("QMI_NATIVE_SSH_TARGET")
	if !localTarget(target) {
		t.Fatal("target must be local")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
	defer cancel()
	keys, e := nativeHostKeys(ctx)
	if e != nil || len(keys) == 0 {
		t.Fatal("no native host keys")
	}
	matched := false
	cfg := &ssh.ClientConfig{User: "root", Timeout: 5 * time.Second, HostKeyCallback: func(_ string, _ net.Addr, key ssh.PublicKey) error {
		for _, k := range keys {
			if bytes.Equal(k.Marshal(), key.Marshal()) {
				matched = true
				return nil
			}
		}
		return errHostKey
	}, Auth: []ssh.AuthMethod{ssh.PasswordCallback(func() (string, error) { return "", errors.New("credential-free diagnostic completed") })}}
	raw, e := net.DialTimeout("tcp", target, 5*time.Second)
	if e != nil {
		t.Fatal(e)
	}
	defer raw.Close()
	raw.SetDeadline(time.Now().Add(5 * time.Second))
	conn, _, _, _ := ssh.NewClientConn(raw, target, cfg)
	if conn != nil {
		conn.Close()
	}
	if !matched {
		t.Fatal("native SSH host key did not match")
	}
	t.Log("Native SSH host key verified without sending credentials")
}
