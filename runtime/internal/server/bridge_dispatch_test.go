package server

import (
	"context"
	"encoding/json"
	"strings"
	"sync"
	"testing"
	"time"

	"github.com/coder/websocket"

	"github.com/HeiyeHeiyu/koharu/runtime/internal/protocol"
)

type fakeBridge struct {
	t     *testing.T
	conn  *websocket.Conn
	mu    sync.Mutex
	inbox chan protocol.Envelope
}

func connectFakeBridge(t *testing.T, env *testEnv) *fakeBridge {
	t.Helper()
	conn := dialBridge(t, env)
	if reply := helloBridge(t, conn, nil); reply.Type != protocol.TypeHelloOK {
		t.Fatalf("fake bridge handshake = %+v", reply)
	}
	fb := &fakeBridge{t: t, conn: conn, inbox: make(chan protocol.Envelope, 64)}
	go func() {
		defer close(fb.inbox)
		for {
			_, raw, err := conn.Read(context.Background())
			if err != nil {
				return
			}
			envMsg, err := protocol.ParseEnvelope(raw)
			if err != nil {
				continue
			}
			if envMsg.Type == protocol.TypePing {
				// 默认模拟健康插件：收到运行时 ping 就回 pong。
				fb.send("", protocol.TypePong, protocol.EmptyPayload{})
			}
			fb.inbox <- envMsg
		}
	}()
	return fb
}

func (fb *fakeBridge) send(id, msgType string, payload any) {
	fb.t.Helper()
	data, err := protocol.Marshal(id, msgType, payload)
	if err != nil {
		fb.t.Fatalf("fake bridge marshal %s: %v", msgType, err)
	}
	ctx, cancel := context.WithTimeout(context.Background(), 3*time.Second)
	defer cancel()
	fb.mu.Lock()
	err = fb.conn.Write(ctx, websocket.MessageText, data)
	fb.mu.Unlock()
	if err != nil {
		fb.t.Fatalf("fake bridge write %s: %v", msgType, err)
	}
}

func (fb *fakeBridge) nextOfType(msgType string) protocol.Envelope {
	fb.t.Helper()
	timer := time.NewTimer(3 * time.Second)
	defer timer.Stop()
	for {
		select {
		case envMsg, ok := <-fb.inbox:
			if !ok {
				fb.t.Fatalf("fake bridge inbox closed while waiting for %s", msgType)
			}
			if envMsg.Type == msgType {
				return envMsg
			}
		case <-timer.C:
			fb.t.Fatalf("timed out waiting for bridge message %s", msgType)
		}
	}
}

// syncBarrier 通过一次 ping/pong 往返确认此前发出的桥通知已被 runtime 消费。
func (fb *fakeBridge) syncBarrier() {
	fb.send("", protocol.TypePing, protocol.EmptyPayload{})
	_ = fb.nextOfType(protocol.TypePong)
}

func (fb *fakeBridge) nextAsk() bridgeAskPayload {
	fb.t.Helper()
	envMsg := fb.nextOfType("ask")
	var ask bridgeAskPayload
	if err := json.Unmarshal(envMsg.Payload, &ask); err != nil {
		fb.t.Fatalf("parse bridge ask: %v", err)
	}
	if ask.RequestID == "" {
		ask.RequestID = envMsg.ID
	}
	return ask
}

func (fb *fakeBridge) replyAnswer(ask bridgeAskPayload, text, finish, sessionID string) {
	fb.send("", "answer", bridgeAnswerPayload{
		RequestID: ask.RequestID,
		Text:      text,
		Finish:    finish,
		SessionID: sessionID,
		MessageID: "msg_" + sessionID,
	})
}

func (fb *fakeBridge) replyError(ask bridgeAskPayload, code, message string) {
	fb.send("", protocol.TypeError, bridgeErrorPayload{
		RequestID: ask.RequestID,
		Code:      code,
		Message:   message,
	})
}

const fiveJSONAnswer = `{"kind":"explain","concept":"概念定位","where":"检查器面板","how":"点一下开关","verify":"运行看效果","next":"再试一次"}`

func decodeResult(t *testing.T, envMsg protocol.Envelope) protocol.ResultPayload {
	t.Helper()
	if envMsg.Type != protocol.TypeResult {
		t.Fatalf("reply = %+v, want result", envMsg)
	}
	var res protocol.ResultPayload
	if err := json.Unmarshal(envMsg.Payload, &res); err != nil {
		t.Fatalf("parse result payload: %v", err)
	}
	return res
}

func decodeErrorCode(t *testing.T, envMsg protocol.Envelope) protocol.ErrorCode {
	t.Helper()
	if envMsg.Type != protocol.TypeError {
		t.Fatalf("reply = %+v, want error", envMsg)
	}
	return decodePayload[protocol.ErrorPayload](t, envMsg).Code
}

func TestDispatchThroughBridgeRoundTripAndSessionMapping(t *testing.T) {
	env := newBridgeServerEnv(t, nil)
	bridge := connectFakeBridge(t, env)
	ws := handshake(t, env)
	projectDir := env.server.bridge.projectDir

	sendMsg(t, ws, "d1", protocol.TypeDispatch, validDispatch())
	ask1 := bridge.nextAsk()
	if ask1.Agent != "plan" || ask1.ProjectDir != projectDir || ask1.SessionID != "" || ask1.RequestID == "" {
		t.Fatalf("ask1 = %+v, want plan agent, project %q, no session_id", ask1, projectDir)
	}
	if !strings.Contains(ask1.Prompt, "秘密问句：这里为什么是灰的？") || strings.Contains(ask1.Prompt, "{skill_slot}") {
		t.Fatalf("ask1 prompt missing question or skill slot: %q", ask1.Prompt)
	}
	bridge.replyAnswer(ask1, fiveJSONAnswer, "stop", "ses_first")
	res1 := decodeResult(t, readMsg(t, ws))
	if res1.Output.Kind != "explain" || res1.Output.AnchorRef != "q-1" {
		t.Fatalf("res1 output = %+v", res1.Output)
	}
	if res1.Session == nil || res1.Session.ID != "ses_first" || res1.Session.MessageID != "msg_ses_first" {
		t.Fatalf("res1 session = %+v, want ses_first/msg_ses_first", res1.Session)
	}

	// Second ask uses cached session from answer.
	sendMsg(t, ws, "d2", protocol.TypeDispatch, validDispatch())
	ask2 := bridge.nextAsk()
	if ask2.SessionID != "ses_first" {
		t.Fatalf("ask2 session_id = %q, want cached ses_first", ask2.SessionID)
	}
	bridge.replyAnswer(ask2, fiveJSONAnswer, "stop", "ses_first")
	_ = readMsg(t, ws)

	// session_changed (with backslash + trailing slash form) switches subsequent asks.
	bridge.send("", "session_changed", map[string]any{
		"project_dir": strings.ReplaceAll(projectDir, "/", `\`) + `\`,
		"session_id":  "ses_manual",
	})
	bridge.syncBarrier()

	sendMsg(t, ws, "d3", protocol.TypeDispatch, validDispatch())
	ask3 := bridge.nextAsk()
	if ask3.SessionID != "ses_manual" {
		t.Fatalf("ask3 session_id = %q, want ses_manual from session_changed", ask3.SessionID)
	}
	// answer without session_id leaves session omitted from result.payload (protocol: 1 compatible).
	bridge.send("", "answer", map[string]any{
		"request_id": ask3.RequestID,
		"text":       fiveJSONAnswer,
		"finish":     "stop",
	})
	res3 := decodeResult(t, readMsg(t, ws))
	if res3.Session != nil {
		t.Fatalf("res3 session = %+v, want nil when answer lacks session_id", res3.Session)
	}
	raw3, _ := json.Marshal(res3)
	if strings.Contains(string(raw3), `"session"`) {
		t.Fatalf("res3 JSON must omit session key, got %s", raw3)
	}
}

func TestDispatchThroughBridgeDegradationAndErrors(t *testing.T) {
	cases := []struct {
		name     string
		answer   bool
		text     string
		finish   string
		errCode  string
		wantKind string
		wantErr  protocol.ErrorCode
	}{
		{"plain text degrades hint", true, "  ```text\n去检查器里看可见性\n```  ", "stop", "", "hint", ""},
		{"truncated json degrades hint", true, `{"kind":"hint","text":"先看这里"}`, "length", "", "hint", ""},
		{"empty answer is agent_failed", true, "   ", "stop", "", "", protocol.ErrAgentFailed},
		{"five empty is agent_failed", true, `{"concept":"","where":"","how":"","verify":"","next":""}`, "stop", "", "", protocol.ErrAgentFailed},
		{"opencode quota error is agent_failed", false, "", "", "quota_exceeded", "", protocol.ErrAgentFailed},
		{"opencode not logged in error is agent_failed", false, "", "", "unauthorized", "", protocol.ErrAgentFailed},
		{"bridge unavailable code maps unavailable", false, "", "", "unavailable", "", protocol.ErrUnavailable},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			env := newBridgeServerEnv(t, nil)
			bridge := connectFakeBridge(t, env)
			ws := handshake(t, env)

			sendMsg(t, ws, "d1", protocol.TypeDispatch, validDispatch())
			ask := bridge.nextAsk()
			if tc.answer {
				bridge.replyAnswer(ask, tc.text, tc.finish, "ses_x")
			} else {
				bridge.replyError(ask, tc.errCode, "模型额度内部秘密诊断 XYZ")
			}
			reply := readMsg(t, ws)
			if reply.ID != "d1" {
				t.Fatalf("reply id = %q, want d1", reply.ID)
			}
			if tc.wantErr != "" {
				code := decodeErrorCode(t, reply)
				if code != tc.wantErr {
					t.Fatalf("error code = %q, want %q", code, tc.wantErr)
				}
				msg := decodePayload[protocol.ErrorPayload](t, reply).Message
				if strings.Contains(msg, "秘密") || strings.Contains(msg, "XYZ") {
					t.Fatalf("bridge error message leaked to Godot: %q", msg)
				}
			} else {
				res := decodeResult(t, reply)
				if res.Output.Kind != tc.wantKind || res.Output.AnchorRef != "q-1" {
					t.Fatalf("output = %+v, want kind %s", res.Output, tc.wantKind)
				}
			}
			logs := env.logs.String()
			for _, secret := range []string{testBridgeToken, testToken, "秘密问句", "XYZ"} {
				if strings.Contains(logs, secret) {
					t.Fatalf("runtime logs leaked %q:\n%s", secret, logs)
				}
			}
		})
	}
}
