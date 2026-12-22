package server

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"net/http"
	"net/http/httptest"
	"runtime"
	"strings"
	"sync"
	"testing"
	"time"

	"github.com/coder/websocket"

	"github.com/HeiyeHeiyu/koharu/runtime/internal/logging"
	"github.com/HeiyeHeiyu/koharu/runtime/internal/protocol"
)

const testToken = "test-token-0123456789abcdef"

type adapterFunc func(ctx context.Context, req protocol.DispatchRequest) (protocol.ResultPayload, error)

func (f adapterFunc) Dispatch(ctx context.Context, req protocol.DispatchRequest) (protocol.ResultPayload, error) {
	return f(ctx, req)
}

type syncBuffer struct {
	mu  sync.Mutex
	buf bytes.Buffer
}

func (b *syncBuffer) Write(p []byte) (int, error) {
	b.mu.Lock()
	defer b.mu.Unlock()
	return b.buf.Write(p)
}

func (b *syncBuffer) String() string {
	b.mu.Lock()
	defer b.mu.Unlock()
	return b.buf.String()
}

type testEnv struct {
	server     *Server
	httpServer *httptest.Server
	wsURL      string
	logs       *syncBuffer
	shutdown   chan struct{}
}

func newTestEnv(t *testing.T, adapter Adapter, helloTimeout time.Duration) *testEnv {
	t.Helper()
	logs := &syncBuffer{}
	shutdown := make(chan struct{}, 2)
	var once sync.Once
	srv := New(Config{
		Token:          testToken,
		RuntimeVersion: "0.1.0",
		Adapter:        adapter,
		Logger:         logging.New(logs),
		HelloTimeout:   helloTimeout,
		OnShutdown: func() {
			once.Do(func() { shutdown <- struct{}{} })
		},
	})
	hs := httptest.NewServer(srv.Handler())
	t.Cleanup(func() {
		srv.CloseConnections()
		hs.Close()
	})
	return &testEnv{
		server:     srv,
		httpServer: hs,
		wsURL:      "ws" + strings.TrimPrefix(hs.URL, "http") + "/ws",
		logs:       logs,
		shutdown:   shutdown,
	}
}

func dial(t *testing.T, url string) *websocket.Conn {
	t.Helper()
	ctx, cancel := context.WithTimeout(context.Background(), 3*time.Second)
	defer cancel()
	conn, _, err := websocket.Dial(ctx, url, nil)
	if err != nil {
		t.Fatalf("dial: %v", err)
	}
	t.Cleanup(func() { _ = conn.CloseNow() })
	return conn
}

func sendMsg(t *testing.T, conn *websocket.Conn, id, msgType string, payload any) {
	t.Helper()
	data, err := protocol.Marshal(id, msgType, payload)
	if err != nil {
		t.Fatalf("marshal %s: %v", msgType, err)
	}
	ctx, cancel := context.WithTimeout(context.Background(), 3*time.Second)
	defer cancel()
	if err := conn.Write(ctx, websocket.MessageText, data); err != nil {
		t.Fatalf("write %s: %v", msgType, err)
	}
}

func readMsg(t *testing.T, conn *websocket.Conn) protocol.Envelope {
	t.Helper()
	ctx, cancel := context.WithTimeout(context.Background(), 3*time.Second)
	defer cancel()
	_, data, err := conn.Read(ctx)
	if err != nil {
		t.Fatalf("read message: %v", err)
	}
	env, err := protocol.ParseEnvelope(data)
	if err != nil {
		t.Fatalf("parse envelope %q: %v", data, err)
	}
	return env
}

func expectReadError(t *testing.T, conn *websocket.Conn) error {
	t.Helper()
	ctx, cancel := context.WithTimeout(context.Background(), 3*time.Second)
	defer cancel()
	_, _, err := conn.Read(ctx)
	if err == nil {
		t.Fatal("expected read to fail / connection to close")
	}
	return err
}

func decodePayload[T any](t *testing.T, env protocol.Envelope) T {
	t.Helper()
	var value T
	if err := json.Unmarshal(env.Payload, &value); err != nil {
		t.Fatalf("decode payload %s: %v", env.Payload, err)
	}
	return value
}

func handshake(t *testing.T, env *testEnv) *websocket.Conn {
	t.Helper()
	conn := dial(t, env.wsURL)
	sendMsg(t, conn, "h1", protocol.TypeHello, protocol.HelloPayload{Token: testToken, Runtime: "0.1.0", Protocol: 1})
	reply := readMsg(t, conn)
	if reply.Type != protocol.TypeHelloOK || reply.ID != "h1" {
		t.Fatalf("hello reply = %+v", reply)
	}
	helloOK := decodePayload[protocol.HelloOKPayload](t, reply)
	if helloOK.Runtime != "0.1.0" || helloOK.Protocol != 1 {
		t.Fatalf("hello_ok payload = %+v", helloOK)
	}
	return conn
}

func validDispatch() map[string]any {
	return map[string]any{
		"anchor_ref": "q-1",
		"anchor":     map[string]any{"editor": "godot"},
		"question":   map[string]any{"text": "秘密问句：这里为什么是灰的？"},
		"context":    map[string]any{"editor_version": "4.7", "project_name": "Koharu"},
		"options":    map[string]any{"mode": "learn"},
	}
}

func TestHandshakePingPongUnknownTypeAndShutdown(t *testing.T) {
	env := newTestEnv(t, nil, 0)
	conn := handshake(t, env)

	sendMsg(t, conn, "p1", protocol.TypePing, protocol.EmptyPayload{})
	pong := readMsg(t, conn)
	if pong.Type != protocol.TypePong || pong.ID != "p1" || string(pong.Payload) != "{}" {
		t.Fatalf("pong = %+v payload=%s", pong, pong.Payload)
	}

	sendMsg(t, conn, "u1", "future_message", map[string]any{"x": 1})
	sendMsg(t, conn, "p2", protocol.TypePing, protocol.EmptyPayload{})
	if reply := readMsg(t, conn); reply.Type != protocol.TypePong || reply.ID != "p2" {
		t.Fatalf("unknown message type should be ignored, got %+v", reply)
	}

	sendMsg(t, conn, "", protocol.TypeShutdown, protocol.EmptyPayload{})
	select {
	case <-env.shutdown:
	case <-time.After(3 * time.Second):
		t.Fatal("shutdown callback was not invoked")
	}
	err := expectReadError(t, conn)
	if status := websocket.CloseStatus(err); status != websocket.StatusGoingAway {
		t.Fatalf("close status = %d, want %d (err=%v)", status, websocket.StatusGoingAway, err)
	}
	if strings.Contains(env.logs.String(), testToken) {
		t.Fatalf("token leaked into logs: %s", env.logs.String())
	}
}

func TestHandshakeRejectsBadCredentialsAndCloses(t *testing.T) {
	cases := []struct {
		name     string
		payload  protocol.HelloPayload
		wantCode protocol.ErrorCode
	}{
		{"wrong token", protocol.HelloPayload{Token: "wrong", Runtime: "0.1.0", Protocol: 1}, protocol.ErrUnauthorized},
		{"missing token", protocol.HelloPayload{Runtime: "0.1.0", Protocol: 1}, protocol.ErrUnauthorized},
		{"protocol mismatch", protocol.HelloPayload{Token: testToken, Runtime: "0.1.0", Protocol: 2}, protocol.ErrProtocolIncompatible},
		{"missing protocol", protocol.HelloPayload{Token: testToken, Runtime: "0.1.0"}, protocol.ErrProtocolIncompatible},
		{"missing runtime", protocol.HelloPayload{Token: testToken, Protocol: 1}, protocol.ErrProtocolIncompatible},
		{"runtime too old", protocol.HelloPayload{Token: testToken, Runtime: "9.0.0", Protocol: 1}, protocol.ErrProtocolIncompatible},
		{"runtime malformed", protocol.HelloPayload{Token: testToken, Runtime: "latest", Protocol: 1}, protocol.ErrProtocolIncompatible},
	}
	for _, c := range cases {
		t.Run(c.name, func(t *testing.T) {
			env := newTestEnv(t, nil, 0)
			conn := dial(t, env.wsURL)
			sendMsg(t, conn, "h1", protocol.TypeHello, c.payload)
			reply := readMsg(t, conn)
			if reply.Type != protocol.TypeError || reply.ID != "h1" {
				t.Fatalf("reply = %+v, want error for h1", reply)
			}
			errPayload := decodePayload[protocol.ErrorPayload](t, reply)
			if errPayload.Code != c.wantCode {
				t.Fatalf("code = %q, want %q", errPayload.Code, c.wantCode)
			}
			expectReadError(t, conn)
			if strings.Contains(env.logs.String(), testToken) || strings.Contains(env.logs.String(), "wrong") {
				t.Fatalf("token leaked into logs: %s", env.logs.String())
			}
		})
	}
}

func TestFirstMessageMustBeHelloWithinTimeout(t *testing.T) {
	t.Run("non-hello first message closes", func(t *testing.T) {
		env := newTestEnv(t, nil, 0)
		conn := dial(t, env.wsURL)
		sendMsg(t, conn, "p1", protocol.TypePing, protocol.EmptyPayload{})
		expectReadError(t, conn)
	})
	t.Run("silent connection times out", func(t *testing.T) {
		env := newTestEnv(t, nil, 40*time.Millisecond)
		conn := dial(t, env.wsURL)
		expectReadError(t, conn)
	})
}

func TestDispatchUnavailableByDefaultAndInvalidRequests(t *testing.T) {
	env := newTestEnv(t, nil, 0)
	conn := handshake(t, env)

	sendMsg(t, conn, "d1", protocol.TypeDispatch, validDispatch())
	reply := readMsg(t, conn)
	if reply.Type != protocol.TypeError || reply.ID != "d1" {
		t.Fatalf("reply = %+v, want error d1", reply)
	}
	errPayload := decodePayload[protocol.ErrorPayload](t, reply)
	if errPayload.Code != protocol.ErrUnavailable || errPayload.Message == "" {
		t.Fatalf("error payload = %+v, want unavailable with message", errPayload)
	}

	workMode := validDispatch()
	workMode["options"] = map[string]any{"mode": "work"}
	sendMsg(t, conn, "d2", protocol.TypeDispatch, workMode)
	if reply := readMsg(t, conn); reply.ID != "d2" || reply.Type != protocol.TypeError {
		t.Fatalf("work mode reply = %+v", reply)
	} else if decodePayload[protocol.ErrorPayload](t, reply).Code != protocol.ErrInvalidRequest {
		t.Fatalf("work mode code = %+v", decodePayload[protocol.ErrorPayload](t, reply))
	}

	missing := validDispatch()
	delete(missing, "question")
	sendMsg(t, conn, "d3", protocol.TypeDispatch, missing)
	if reply := readMsg(t, conn); reply.ID != "d3" || reply.Type != protocol.TypeError {
		t.Fatalf("missing field reply = %+v", reply)
	} else if decodePayload[protocol.ErrorPayload](t, reply).Code != protocol.ErrInvalidRequest {
		t.Fatalf("missing field code = %+v", decodePayload[protocol.ErrorPayload](t, reply))
	}

	if strings.Contains(env.logs.String(), "秘密问句") {
		t.Fatalf("dispatch content leaked into logs: %s", env.logs.String())
	}
	if strings.Contains(env.logs.String(), testToken) {
		t.Fatalf("token leaked into logs: %s", env.logs.String())
	}
}

func TestSingleFlightBusyAndRecovery(t *testing.T) {
	started := make(chan struct{})
	release := make(chan struct{})
	adapter := adapterFunc(func(ctx context.Context, req protocol.DispatchRequest) (protocol.ResultPayload, error) {
		if req.RequestID == "d1" {
			close(started)
			<-release
		}
		return protocol.ResultPayload{
			Output:  protocol.Output{Kind: "hint", AnchorRef: req.AnchorRef, Payload: map[string]any{"text": "好"}},
			Session: &protocol.SessionRef{ID: "s-1"},
		}, nil
	})
	env := newTestEnv(t, adapter, 0)
	conn := handshake(t, env)

	sendMsg(t, conn, "d1", protocol.TypeDispatch, validDispatch())
	<-started
	sendMsg(t, conn, "d2", protocol.TypeDispatch, validDispatch())
	busy := readMsg(t, conn)
	if busy.Type != protocol.TypeBusy || busy.ID != "d2" {
		t.Fatalf("busy = %+v", busy)
	}
	if payload := decodePayload[protocol.BusyPayload](t, busy); payload.ActiveID != "d1" {
		t.Fatalf("busy active_id = %q, want d1", payload.ActiveID)
	}
	close(release)
	result := readMsg(t, conn)
	if result.Type != protocol.TypeResult || result.ID != "d1" {
		t.Fatalf("result = %+v", result)
	}
	payload := decodePayload[protocol.ResultPayload](t, result)
	if payload.Output.Kind != "hint" || payload.Output.AnchorRef != "q-1" {
		t.Fatalf("result payload = %+v", payload)
	}
	if payload.Session == nil || payload.Session.ID != "s-1" {
		t.Fatalf("result session = %+v", payload.Session)
	}

	sendMsg(t, conn, "d3", protocol.TypeDispatch, validDispatch())
	if reply := readMsg(t, conn); reply.Type != protocol.TypeResult || reply.ID != "d3" {
		t.Fatalf("after release reply = %+v", reply)
	}
}

func TestTimeoutAbortsAdapterAndReturnsTerminal(t *testing.T) {
	adapterCanceled := make(chan struct{})
	adapter := adapterFunc(func(ctx context.Context, req protocol.DispatchRequest) (protocol.ResultPayload, error) {
		<-ctx.Done()
		close(adapterCanceled)
		return protocol.ResultPayload{}, ctx.Err()
	})
	env := newTestEnv(t, adapter, 0)
	conn := handshake(t, env)
	dispatch := validDispatch()
	dispatch["options"] = map[string]any{"mode": "learn", "timeout_ms": 30}
	sendMsg(t, conn, "d1", protocol.TypeDispatch, dispatch)
	reply := readMsg(t, conn)
	if reply.Type != protocol.TypeError || reply.ID != "d1" {
		t.Fatalf("timeout reply = %+v", reply)
	}
	if payload := decodePayload[protocol.ErrorPayload](t, reply); payload.Code != protocol.ErrTimeout {
		t.Fatalf("timeout code = %+v", payload)
	}
	select {
	case <-adapterCanceled:
	case <-time.After(3 * time.Second):
		t.Fatal("adapter context was not canceled on timeout")
	}
}

func TestCancelReturnsCancelledTerminalAndIgnoresUnknown(t *testing.T) {
	started := make(chan struct{})
	adapterDone := make(chan struct{})
	adapter := adapterFunc(func(ctx context.Context, req protocol.DispatchRequest) (protocol.ResultPayload, error) {
		close(started)
		<-ctx.Done()
		close(adapterDone)
		return protocol.ResultPayload{}, ctx.Err()
	})
	env := newTestEnv(t, adapter, 0)
	conn := handshake(t, env)

	sendMsg(t, conn, "", protocol.TypeCancel, protocol.CancelPayload{Target: "missing"})
	sendMsg(t, conn, "p1", protocol.TypePing, protocol.EmptyPayload{})
	if reply := readMsg(t, conn); reply.Type != protocol.TypePong || reply.ID != "p1" {
		t.Fatalf("unknown cancel should be ignored, got %+v", reply)
	}

	sendMsg(t, conn, "d1", protocol.TypeDispatch, validDispatch())
	<-started
	sendMsg(t, conn, "", protocol.TypeCancel, protocol.CancelPayload{Target: "d1"})
	reply := readMsg(t, conn)
	if reply.Type != protocol.TypeError || reply.ID != "d1" {
		t.Fatalf("cancel reply = %+v", reply)
	}
	if payload := decodePayload[protocol.ErrorPayload](t, reply); payload.Code != protocol.ErrCancelled {
		t.Fatalf("cancel code = %+v", payload)
	}
	select {
	case <-adapterDone:
	case <-time.After(3 * time.Second):
		t.Fatal("adapter context was not canceled by cancel")
	}
	// A second cancel for the finished request is ignored; the connection stays usable.
	sendMsg(t, conn, "", protocol.TypeCancel, protocol.CancelPayload{Target: "d1"})
	sendMsg(t, conn, "p2", protocol.TypePing, protocol.EmptyPayload{})
	if reply := readMsg(t, conn); reply.Type != protocol.TypePong || reply.ID != "p2" {
		t.Fatalf("connection unusable after late cancel: %+v", reply)
	}
}

func TestShutdownCancelsInFlightAndClosesGoingAway(t *testing.T) {
	started := make(chan struct{})
	adapterCanceled := make(chan struct{})
	adapter := adapterFunc(func(ctx context.Context, req protocol.DispatchRequest) (protocol.ResultPayload, error) {
		close(started)
		<-ctx.Done()
		close(adapterCanceled)
		return protocol.ResultPayload{}, ctx.Err()
	})
	env := newTestEnv(t, adapter, 0)
	conn := handshake(t, env)
	sendMsg(t, conn, "d1", protocol.TypeDispatch, validDispatch())
	<-started
	sendMsg(t, conn, "", protocol.TypeShutdown, protocol.EmptyPayload{})
	select {
	case <-adapterCanceled:
	case <-time.After(3 * time.Second):
		t.Fatal("in-flight adapter was not canceled on shutdown")
	}
	select {
	case <-env.shutdown:
	case <-time.After(3 * time.Second):
		t.Fatal("shutdown callback was not invoked")
	}
	err := expectReadError(t, conn)
	if status := websocket.CloseStatus(err); status != websocket.StatusGoingAway {
		t.Fatalf("close status = %d, want 1001 (err=%v)", status, err)
	}
}

func TestMissingIDsAndDuplicateDispatchAreIgnored(t *testing.T) {
	env := newTestEnv(t, nil, 0)
	conn := handshake(t, env)

	sendMsg(t, conn, "", protocol.TypePing, protocol.EmptyPayload{})
	sendMsg(t, conn, "p1", protocol.TypePing, protocol.EmptyPayload{})
	if reply := readMsg(t, conn); reply.Type != protocol.TypePong || reply.ID != "p1" {
		t.Fatalf("ping without id must be ignored, got first reply %+v", reply)
	}

	sendMsg(t, conn, "", protocol.TypeDispatch, validDispatch())
	sendMsg(t, conn, "p2", protocol.TypePing, protocol.EmptyPayload{})
	if reply := readMsg(t, conn); reply.Type != protocol.TypePong || reply.ID != "p2" {
		t.Fatalf("dispatch without id must be ignored, got first reply %+v", reply)
	}

	sendMsg(t, conn, "d1", protocol.TypeDispatch, validDispatch())
	if reply := readMsg(t, conn); reply.Type != protocol.TypeError || reply.ID != "d1" {
		t.Fatalf("first dispatch reply = %+v", reply)
	}
	sendMsg(t, conn, "d1", protocol.TypeDispatch, validDispatch())
	sendMsg(t, conn, "p3", protocol.TypePing, protocol.EmptyPayload{})
	if reply := readMsg(t, conn); reply.Type != protocol.TypePong || reply.ID != "p3" {
		t.Fatalf("duplicate dispatch id must be ignored, got first reply %+v", reply)
	}
	logs := env.logs.String()
	for _, want := range []string{"event=ping_invalid", "event=dispatch_invalid", "event=dispatch_duplicate"} {
		if !strings.Contains(logs, want) {
			t.Errorf("logs missing %q:\n%s", want, logs)
		}
	}
}

func TestTimeoutTerminalSentEvenWhenAdapterIgnoresContext(t *testing.T) {
	started := make(chan struct{})
	release := make(chan struct{})
	adapter := adapterFunc(func(ctx context.Context, req protocol.DispatchRequest) (protocol.ResultPayload, error) {
		if req.RequestID == "d1" {
			close(started)
			<-release // 故意忽略 ctx，验证运行时仍回 timeout 并释放单飞
			return protocol.ResultPayload{}, errors.New("late failure")
		}
		return protocol.ResultPayload{
			Output: protocol.Output{Kind: "hint", AnchorRef: req.AnchorRef, Payload: map[string]any{"text": "ok"}},
		}, nil
	})
	env := newTestEnv(t, adapter, 0)
	conn := handshake(t, env)
	dispatch := validDispatch()
	dispatch["options"] = map[string]any{"mode": "learn", "timeout_ms": 30}
	sendMsg(t, conn, "d1", protocol.TypeDispatch, dispatch)
	<-started
	reply := readMsg(t, conn)
	if reply.Type != protocol.TypeError || reply.ID != "d1" {
		t.Fatalf("timeout reply = %+v", reply)
	}
	if got := decodePayload[protocol.ErrorPayload](t, reply); got.Code != protocol.ErrTimeout {
		t.Fatalf("timeout code = %+v", got)
	}
	sendMsg(t, conn, "d2", protocol.TypeDispatch, validDispatch())
	if reply := readMsg(t, conn); reply.Type != protocol.TypeResult || reply.ID != "d2" {
		t.Fatalf("single-flight should be released after timeout, got %+v", reply)
	}
	close(release)
	waitForLog(t, env, "event=response_ignored")
}

func TestCancelTerminalSentEvenWhenAdapterIgnoresContext(t *testing.T) {
	started := make(chan struct{})
	release := make(chan struct{})
	adapter := adapterFunc(func(ctx context.Context, req protocol.DispatchRequest) (protocol.ResultPayload, error) {
		if req.RequestID == "d1" {
			close(started)
			<-release // 故意忽略 ctx，验证取消先回终态
			return protocol.ResultPayload{}, errors.New("late failure")
		}
		return protocol.ResultPayload{
			Output: protocol.Output{Kind: "hint", AnchorRef: req.AnchorRef, Payload: map[string]any{"text": "ok"}},
		}, nil
	})
	env := newTestEnv(t, adapter, 0)
	conn := handshake(t, env)
	sendMsg(t, conn, "d1", protocol.TypeDispatch, validDispatch())
	<-started
	sendMsg(t, conn, "", protocol.TypeCancel, protocol.CancelPayload{Target: "d1"})
	reply := readMsg(t, conn)
	if reply.Type != protocol.TypeError || reply.ID != "d1" {
		t.Fatalf("cancel reply = %+v", reply)
	}
	if got := decodePayload[protocol.ErrorPayload](t, reply); got.Code != protocol.ErrCancelled {
		t.Fatalf("cancel code = %+v", got)
	}
	sendMsg(t, conn, "d2", protocol.TypeDispatch, validDispatch())
	if reply := readMsg(t, conn); reply.Type != protocol.TypeResult || reply.ID != "d2" {
		t.Fatalf("single-flight should be released after cancel, got %+v", reply)
	}
	close(release)
	waitForLog(t, env, "event=response_ignored")
}

func waitForLog(t *testing.T, env *testEnv, substr string) {
	t.Helper()
	deadline := time.Now().Add(2 * time.Second)
	for !strings.Contains(env.logs.String(), substr) {
		if time.Now().After(deadline) {
			t.Fatalf("logs missing %q:\n%s", substr, env.logs.String())
		}
		runtime.Gosched()
	}
}

func TestMessagesOverOneMiBCloseWithTooBig(t *testing.T) {
	env := newTestEnv(t, nil, 0)
	conn := handshake(t, env)
	huge := []byte(`{"id":"x","type":"ping","payload":{"pad":"` + strings.Repeat("a", protocol.MaxMessageBytes) + `"}}`)
	ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
	defer cancel()
	_ = conn.Write(ctx, websocket.MessageText, huge)
	err := expectReadError(t, conn)
	if status := websocket.CloseStatus(err); status != websocket.StatusMessageTooBig {
		t.Fatalf("close status = %d, want 1009 (err=%v)", status, err)
	}
	deadline := time.Now().Add(2 * time.Second)
	for !strings.Contains(env.logs.String(), "message_too_large") {
		if time.Now().After(deadline) {
			t.Fatalf("expected message_too_large log, got: %s", env.logs.String())
		}
		runtime.Gosched()
	}
}

func TestCrossOriginUpgradeIsRejected(t *testing.T) {
	env := newTestEnv(t, nil, 0)
	req, err := http.NewRequest(http.MethodGet, env.httpServer.URL+"/ws", nil)
	if err != nil {
		t.Fatalf("new request: %v", err)
	}
	req.Header.Set("Connection", "Upgrade")
	req.Header.Set("Upgrade", "websocket")
	req.Header.Set("Sec-WebSocket-Version", "13")
	req.Header.Set("Sec-WebSocket-Key", "dGhlIHNhbXBsZSBub25jZQ==")
	req.Header.Set("Origin", "http://evil.example")
	resp, err := env.httpServer.Client().Do(req)
	if err != nil {
		t.Fatalf("cross-origin upgrade request: %v", err)
	}
	defer resp.Body.Close()
	if resp.StatusCode != http.StatusForbidden {
		t.Fatalf("status = %d, want 403 for cross-origin upgrade", resp.StatusCode)
	}
}

func TestAdapterErrorCodesAreMappedAndUnknownBecomesInternal(t *testing.T) {
	codes := []protocol.ErrorCode{protocol.ErrAgentFailed, protocol.ErrTimeout, "bogus"}
	var mu sync.Mutex
	idx := 0
	adapter := adapterFunc(func(ctx context.Context, req protocol.DispatchRequest) (protocol.ResultPayload, error) {
		mu.Lock()
		code := codes[idx]
		idx++
		mu.Unlock()
		return protocol.ResultPayload{}, &AdapterError{Code: code, Message: "diagnostic text"}
	})
	env := newTestEnv(t, adapter, 0)
	conn := handshake(t, env)
	want := []protocol.ErrorCode{protocol.ErrAgentFailed, protocol.ErrTimeout, protocol.ErrInternal}
	for i, wantCode := range want {
		sendMsg(t, conn, "d"+string(rune('1'+i)), protocol.TypeDispatch, validDispatch())
		reply := readMsg(t, conn)
		if reply.Type != protocol.TypeError {
			t.Fatalf("case %d: reply = %+v", i, reply)
		}
		if got := decodePayload[protocol.ErrorPayload](t, reply); got.Code != wantCode {
			t.Fatalf("case %d: code = %q, want %q", i, got.Code, wantCode)
		}
	}
}
