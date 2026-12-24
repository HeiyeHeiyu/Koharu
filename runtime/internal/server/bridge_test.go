package server

import (
	"context"
	"encoding/json"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"github.com/coder/websocket"

	"github.com/HeiyeHeiyu/koharu/runtime/internal/logging"
	"github.com/HeiyeHeiyu/koharu/runtime/internal/protocol"
)

const testBridgeToken = "bridge-only-token-abcdef0123456789"

func newBridgeServerEnv(t *testing.T, mutate func(*Config)) *testEnv {
	t.Helper()
	mutateCfg := func(cfg *Config) {
		cfg.BridgeToken = testBridgeToken
		cfg.ProjectDir = NormalizeProjectDir(t.TempDir())
	}
	if mutate != nil {
		orig := mutate
		mutateCfg = func(cfg *Config) {
			cfg.BridgeToken = testBridgeToken
			cfg.ProjectDir = NormalizeProjectDir(t.TempDir())
			orig(cfg)
		}
	}
	// Build via testEnv-like harness with custom server.Config.
	return newBridgeEnvWithConfig(t, mutateCfg)
}

func newBridgeEnvWithConfig(t *testing.T, apply func(*Config)) *testEnv {
	t.Helper()
	logs := &syncBuffer{}
	cfg := Config{
		Token:          testToken,
		RuntimeVersion: "0.1.0",
		Logger:         logging.New(logs),
	}
	if apply != nil {
		apply(&cfg)
	}
	srv := New(cfg)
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
		shutdown:   make(chan struct{}, 2),
	}
}

func bridgeURL(env *testEnv) string {
	return "ws" + strings.TrimPrefix(env.httpServer.URL, "http") + "/bridge"
}

func dialBridge(t *testing.T, env *testEnv) *websocket.Conn {
	t.Helper()
	return dial(t, bridgeURL(env))
}

func defaultBridgeHello() map[string]any {
	return map[string]any{
		"token":          testBridgeToken,
		"bridge":         1,
		"plugin_version": "0.1.0",
	}
}

func helloBridge(t *testing.T, conn *websocket.Conn, payload map[string]any) protocol.Envelope {
	t.Helper()
	if payload == nil {
		payload = defaultBridgeHello()
	}
	sendMsg(t, conn, "bh1", protocol.TypeHello, payload)
	return readMsg(t, conn)
}

// expectBridgeClosed 排空桥上的 ping 等普通消息直到连接关闭。
func expectBridgeClosed(t *testing.T, conn *websocket.Conn) error {
	t.Helper()
	ctx, cancel := context.WithTimeout(context.Background(), 3*time.Second)
	defer cancel()
	for {
		_, _, err := conn.Read(ctx)
		if err != nil {
			return err
		}
	}
}

func TestBridgeHandshakeHelloOKAndUnknownFieldsIgnored(t *testing.T) {
	env := newBridgeServerEnv(t, nil)
	conn := dialBridge(t, env)
	hello := defaultBridgeHello()
	hello["desktop_version"] = "2.6.7"
	hello["future_field"] = map[string]any{"ok": true}
	reply := helloBridge(t, conn, hello)
	if reply.Type != protocol.TypeHelloOK {
		t.Fatalf("bridge hello reply = %+v, want hello_ok (payload=%s)", reply, reply.Payload)
	}
	var okPayload struct {
		Runtime string `json:"runtime"`
		Bridge  int    `json:"bridge"`
	}
	if err := json.Unmarshal(reply.Payload, &okPayload); err != nil {
		t.Fatalf("hello_ok payload: %v", err)
	}
	if okPayload.Runtime != "0.1.0" || okPayload.Bridge != 1 {
		t.Fatalf("hello_ok = %+v, want runtime 0.1.0 bridge 1", okPayload)
	}
	// Bridge ping gets pong; bridge pong is accepted.
	sendMsg(t, conn, "bp1", protocol.TypePing, map[string]any{"extra": 1})
	if pong := readMsg(t, conn); pong.Type != protocol.TypePong {
		t.Fatalf("bridge ping reply = %+v, want pong", pong)
	}
	sendMsg(t, conn, "", protocol.TypePong, protocol.EmptyPayload{})

	// Bridge token is distinct from Godot /ws token.
	if env.server.BridgeToken() == testToken || env.server.BridgeToken() != testBridgeToken {
		t.Fatalf("BridgeToken() = %q, want configured distinct bridge token", env.server.BridgeToken())
	}
	if strings.Contains(env.logs.String(), testBridgeToken) {
		t.Fatalf("bridge token leaked into logs: %s", env.logs.String())
	}
}

func TestBridgeHandshakeFailuresReplyErrorThenClose(t *testing.T) {
	cases := []struct {
		name string
		edit func(map[string]any)
	}{
		{"wrong token", func(p map[string]any) { p["token"] = "wrong-bridge-token" }},
		{"missing token", func(p map[string]any) { delete(p, "token") }},
		{"bridge mismatch", func(p map[string]any) { p["bridge"] = 2 }},
		{"missing bridge", func(p map[string]any) { delete(p, "bridge") }},
		{"plugin version too old", func(p map[string]any) { p["plugin_version"] = "0.0.9" }},
		{"plugin version malformed", func(p map[string]any) { p["plugin_version"] = "latest" }},
		{"plugin version missing", func(p map[string]any) { delete(p, "plugin_version") }},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			env := newBridgeServerEnv(t, nil)
			conn := dialBridge(t, env)
			payload := map[string]any{}
			tc.edit(payload)
			reply := helloBridge(t, conn, payload)
			if reply.Type != protocol.TypeError {
				t.Fatalf("reply = %+v, want bridge error", reply)
			}
			expectReadError(t, conn)
			// Bridge is NOT ready after failed handshake: Godot dispatch gets unavailable.
			ws := handshake(t, env)
			sendMsg(t, ws, "d-after-fail", protocol.TypeDispatch, validDispatch())
			failReply := readMsg(t, ws)
			if failReply.Type != protocol.TypeError ||
				decodePayload[protocol.ErrorPayload](t, failReply).Code != protocol.ErrUnavailable {
				t.Fatalf("dispatch with failed bridge = %+v, want unavailable", failReply)
			}
			if strings.Contains(env.logs.String(), testBridgeToken) || strings.Contains(env.logs.String(), "wrong-bridge-token") {
				t.Fatalf("token leaked into logs: %s", env.logs.String())
			}
		})
	}
}

func TestBridgeHeartbeatTimeoutMarksBridgeDead(t *testing.T) {
	env := newBridgeServerEnv(t, func(cfg *Config) {
		cfg.BridgeHeartbeatInterval = 20 * time.Millisecond
		cfg.BridgeHeartbeatTimeout = 80 * time.Millisecond
	})
	bridge := dialBridge(t, env)
	if reply := helloBridge(t, bridge, nil); reply.Type != protocol.TypeHelloOK {
		t.Fatalf("bridge handshake = %+v", reply)
	}
	// Do not answer runtime pings and send nothing: bridge must be closed and marked not ready.
	expectBridgeClosed(t, bridge)

	ws := handshake(t, env)
	sendMsg(t, ws, "d-hb", protocol.TypeDispatch, validDispatch())
	reply := readMsg(t, ws)
	if reply.Type != protocol.TypeError || decodePayload[protocol.ErrorPayload](t, reply).Code != protocol.ErrUnavailable {
		t.Fatalf("dispatch after heartbeat timeout = %+v, want unavailable", reply)
	}
}

func TestBridgeHeartbeatPongKeepsBridgeAlive(t *testing.T) {
	env := newBridgeServerEnv(t, func(cfg *Config) {
		cfg.BridgeHeartbeatInterval = 15 * time.Millisecond
		cfg.BridgeHeartbeatTimeout = 60 * time.Millisecond
	})
	bridge := dialBridge(t, env)
	if reply := helloBridge(t, bridge, nil); reply.Type != protocol.TypeHelloOK {
		t.Fatalf("bridge handshake = %+v", reply)
	}
	// Answer at least 4 rounds of ping/pong across well over the timeout window.
	deadline := time.Now().Add(150 * time.Millisecond)
	pongs := 0
	for time.Now().Before(deadline) {
		ctx, cancel := context.WithTimeout(context.Background(), 2*time.Second)
		_, raw, err := bridge.Read(ctx)
		cancel()
		if err != nil {
			t.Fatalf("bridge closed despite pong replies: %v", err)
		}
		envMsg, err := protocol.ParseEnvelope(raw)
		if err != nil {
			t.Fatalf("parse bridge message: %v", err)
		}
		if envMsg.Type == protocol.TypePing {
			sendMsg(t, bridge, envMsg.ID, protocol.TypePong, protocol.EmptyPayload{})
			pongs++
		}
	}
	if pongs < 3 {
		t.Fatalf("expected runtime to send pings, got %d", pongs)
	}
	// Still connected: an unsolicited extra ping gets pong.
	sendMsg(t, bridge, "after-alive", protocol.TypePing, protocol.EmptyPayload{})
	if reply := readMsg(t, bridge); reply.Type != protocol.TypePong {
		t.Fatalf("bridge still alive should pong, got %+v", reply)
	}
}
