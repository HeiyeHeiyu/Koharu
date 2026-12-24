package server

import (
	"encoding/json"
	"strings"
	"testing"
	"time"

	"github.com/HeiyeHeiyu/koharu/runtime/internal/protocol"
)

const finderModelReply = `{
  "candidates": [
    {
      "source": "catalog",
      "id": "scene.new",
      "name_zh": "模型写错的名",
      "name_en": "Wrong",
      "reason": "新建场景从这里开始",
      "explain": {"what": "新建场景", "when": "开新场景", "entry": "Scene 菜单", "how": "点 New Scene", "cautions": "会切页签"}
    },
    {
      "source": "catalog",
      "id": "invented.not_in_catalog",
      "name_zh": "不存在的目录项",
      "name_en": "Ghost",
      "reason": "幻觉",
      "explain": {"what": "x"}
    },
    {
      "source": "model",
      "id": "model.id.forbidden",
      "name_zh": "场景面板",
      "name_en": "Scene Panel",
      "reason": "目录外补充",
      "explain": {"what": "面板", "when": "切换", "entry": "顶部", "how": "点一下"},
      "uncertain": true
    }
  ]
}`

func findEntriesForBridge() []map[string]any {
	return []map[string]any{
		{
			"id": "scene.new", "category": "menu", "name_zh": "新建场景", "name_en": "New Scene",
			"navigation": "guide_only", "guide_reason": "execute",
			"purpose": "新建空场景", "how_to": []string{"点顶部菜单 Scene > New Scene。"},
			"entry":   map[string]any{"menu_path": []string{"Scene", "New Scene"}, "shortcut_text": "Ctrl+N"},
			"sources": []string{"4.7-stable:editor/editor_node.cpp:1"}, "verification": "source",
		},
	}
}

func TestFindThroughBridgeFullLifecycleAndErrorMapping(t *testing.T) {
	env := newBridgeServerEnv(t, nil)
	ws := handshake(t, env)

	// 1) 桥未连：回 unavailable，不超时白等。
	sendMsg(t, ws, "f-offline", protocol.TypeFind, map[string]any{"query": "新建场景", "entries": findEntriesForBridge()})
	offlineMsg := readMsg(t, ws)
	if offlineMsg.ID != "f-offline" || decodeErrorCode(t, offlineMsg) != protocol.ErrUnavailable {
		t.Fatalf("bridge offline reply = %+v, want unavailable", offlineMsg)
	}

	bridge := connectFakeBridge(t, env)

	// 2) 正常经桥 ask（plan agent、项目目录、query 与约束进 prompt、不带白名单外字段）。
	sendMsg(t, ws, "f-ok", protocol.TypeFind, map[string]any{
		"query": "我想新建一个场景，英文描述也保留", "entries": findEntriesForBridge(), "options": map[string]any{"timeout_ms": 5000},
	})
	ask := bridge.nextAsk()
	if ask.Agent != "plan" || ask.ProjectDir != env.server.bridge.projectDir || ask.RequestID == "" || ask.SessionID != "" {
		t.Fatalf("bridge ask = %+v", ask)
	}
	if !strings.Contains(ask.Prompt, "我想新建一个场景，英文描述也保留") {
		t.Fatal("ask prompt missing original query")
	}
	for _, banned := range []string{"editor_node.cpp", `"sources"`, `"verification"`, `"actions"`} {
		if strings.Contains(ask.Prompt, banned) {
			t.Fatalf("ask prompt leaked %s", banned)
		}
	}

	bridge.replyAnswer(ask, finderModelReply, "stop", "ses_find_1")
	resEnv := readMsg(t, ws)
	if resEnv.ID != "f-ok" || resEnv.Type != protocol.TypeResult {
		t.Fatalf("find reply = %+v, want result", resEnv)
	}
	outKeys := readRawOutputKeys(t, resEnv)
	if _, has := outKeys["anchor_ref"]; has {
		t.Fatalf("finder output must not carry anchor_ref, got %s", resEnv.Payload)
	}
	var resBody struct {
		Output struct {
			Kind    string `json:"kind"`
			Payload struct {
				Candidates []map[string]any `json:"candidates"`
			} `json:"payload"`
		} `json:"output"`
	}
	if err := json.Unmarshal(resEnv.Payload, &resBody); err != nil {
		t.Fatal(err)
	}
	out := resBody.Output
	if out.Kind != protocol.KindFinder || len(out.Payload.Candidates) != 2 {
		t.Fatalf("finder output = %+v, want 2 candidates (invalid catalog id dropped)", out)
	}
	c0, c1 := out.Payload.Candidates[0], out.Payload.Candidates[1]
	if c0["id"] != "scene.new" || c0["name_zh"] != "新建场景" || c0["name_en"] != "New Scene" {
		t.Errorf("catalog candidate not corrected from entries: %v", c0)
	}
	if _, hasID := c1["id"]; hasID || c1["source"] != "model" || c1["uncertain"] != true {
		t.Errorf("model candidate not normalized: %v", c1)
	}
	resFull := decodeResult(t, resEnv)
	if resFull.Session == nil || resFull.Session.ID != "ses_find_1" {
		t.Fatalf("finder result session = %+v, want ses_find_1", resFull.Session)
	}

	// 3) 第二次 find 复用同项目会话缓存的 session_id。
	sendMsg(t, ws, "f-ses", protocol.TypeFind, map[string]any{"query": "再问一次", "entries": findEntriesForBridge()})
	askSes := bridge.nextAsk()
	if askSes.SessionID != "ses_find_1" {
		t.Fatalf("find should reuse project session ses_find_1, got %q", askSes.SessionID)
	}

	// 4) 空 candidates 数组合法 → result；空文本 / 非 JSON → agent_failed（不是 result）。
	bridge.replyAnswer(askSes, `{"candidates":[]}`, "stop", "ses_find_1")
	emptyRes := readMsg(t, ws)
	if emptyRes.Type != protocol.TypeResult || !strings.Contains(string(emptyRes.Payload), `"candidates":[]`) {
		t.Fatalf("empty candidates should be result with [], got %+v", emptyRes)
	}

	sendMsg(t, ws, "f-prose", protocol.TypeFind, map[string]any{"query": "x", "entries": findEntriesForBridge()})
	askProse := bridge.nextAsk()
	bridge.replyAnswer(askProse, "我觉得你可能在找场景菜单，但我不确定。", "stop", "ses_find_1")
	if code := decodeErrorCode(t, readMsg(t, ws)); code != protocol.ErrAgentFailed {
		t.Fatalf("unparseable find answer code = %s, want agent_failed", code)
	}

	sendMsg(t, ws, "f-empty-text", protocol.TypeFind, map[string]any{"query": "x", "entries": findEntriesForBridge()})
	askEmpty := bridge.nextAsk()
	bridge.replyAnswer(askEmpty, "   ", "stop", "ses_find_1")
	if code := decodeErrorCode(t, readMsg(t, ws)); code != protocol.ErrAgentFailed {
		t.Fatalf("blank find answer code = %s, want agent_failed", code)
	}

	// 5) 桥错误映射：普通 opencode 错 → agent_failed；unavailable → unavailable。
	sendMsg(t, ws, "f-opencode-err", protocol.TypeFind, map[string]any{"query": "x", "entries": findEntriesForBridge()})
	askErr := bridge.nextAsk()
	bridge.replyError(askErr, "rate_limit_exceeded", "some provider detail")
	if code := decodeErrorCode(t, readMsg(t, ws)); code != protocol.ErrAgentFailed {
		t.Fatalf("opencode bridge error code = %s, want agent_failed", code)
	}

	sendMsg(t, ws, "f-unavail-err", protocol.TypeFind, map[string]any{"query": "x", "entries": findEntriesForBridge()})
	askUnavail := bridge.nextAsk()
	bridge.replyError(askUnavail, "unavailable", "desktop not running")
	if code := decodeErrorCode(t, readMsg(t, ws)); code != protocol.ErrUnavailable {
		t.Fatalf("unavailable bridge error code = %s, want unavailable", code)
	}

	// 6) 会话失效码：清缓存重发一次不带 session_id 的 ask，第二次成功。
	sendMsg(t, ws, "f-retry", protocol.TypeFind, map[string]any{"query": "重试", "entries": findEntriesForBridge()})
	askRetry1 := bridge.nextAsk()
	if askRetry1.SessionID != "ses_find_1" {
		t.Fatalf("retry test expected cached session ses_find_1, got %q", askRetry1.SessionID)
	}
	bridge.replyError(askRetry1, "session_not_found", "session gone")
	askRetry2 := bridge.nextAsk()
	if askRetry2.SessionID != "" || askRetry2.RequestID == askRetry1.RequestID {
		t.Fatalf("session-invalid retry should use fresh request_id and no session_id: %+v vs %+v", askRetry1, askRetry2)
	}
	bridge.replyAnswer(askRetry2, `{"candidates":[]}`, "stop", "ses_find_2")
	if res := readMsg(t, ws); res.ID != "f-retry" || res.Type != protocol.TypeResult {
		t.Fatalf("find session retry result = %+v", res)
	}
}

func TestFindThroughBridgeTimeoutAndCancelSendBridgeCancelAndIgnoreLate(t *testing.T) {
	env := newBridgeServerEnv(t, nil)
	bridge := connectFakeBridge(t, env)
	ws := handshake(t, env)

	// 超时：先回 timeout，随后桥收到 cancel；迟到 answer 不发给 Godot。
	timeoutPayload := map[string]any{"query": "超时测试", "entries": findEntriesForBridge(), "options": map[string]any{"timeout_ms": 50}}
	sendMsg(t, ws, "ft1", protocol.TypeFind, timeoutPayload)
	ask1 := bridge.nextAsk()
	if code := decodeErrorCode(t, readMsg(t, ws)); code != protocol.ErrTimeout {
		t.Fatalf("want timeout, got %s", code)
	}
	cancelEnv := bridge.nextOfType("cancel")
	var cancelPayload bridgeCancelPayload
	if err := json.Unmarshal(cancelEnv.Payload, &cancelPayload); err != nil || cancelPayload.RequestID != ask1.RequestID {
		t.Fatalf("bridge cancel payload = %+v (err=%v), want request_id %s", cancelPayload, err, ask1.RequestID)
	}
	bridge.replyAnswer(ask1, finderModelReply, "stop", "ses_late")

	// Godot 主动 cancel：回 cancelled，桥收 cancel。
	sendMsg(t, ws, "fc1", protocol.TypeFind, map[string]any{"query": "取消测试", "entries": findEntriesForBridge(), "options": map[string]any{"timeout_ms": 5000}})
	ask2 := bridge.nextAsk()
	sendMsg(t, ws, "", protocol.TypeCancel, protocol.CancelPayload{Target: "fc1"})
	cancelReply := readMsg(t, ws)
	if cancelReply.ID != "fc1" || decodeErrorCode(t, cancelReply) != protocol.ErrCancelled {
		t.Fatalf("cancel reply = %+v, want cancelled", cancelReply)
	}
	cancelEnv2 := bridge.nextOfType("cancel")
	var cancelPayload2 bridgeCancelPayload
	_ = json.Unmarshal(cancelEnv2.Payload, &cancelPayload2)
	if cancelPayload2.RequestID != ask2.RequestID {
		t.Fatalf("bridge cancel2 request_id = %s, want %s", cancelPayload2.RequestID, ask2.RequestID)
	}
	bridge.replyAnswer(ask2, finderModelReply, "stop", "ses_late2")

	// 单飞已释放且迟到 answer 被忽略：ping/pong 屏障后再发一笔 find 能成功拿到新回答。
	time.Sleep(50 * time.Millisecond)
	sendMsg(t, ws, "ping-find-barrier", protocol.TypePing, protocol.EmptyPayload{})
	for {
		msg := readMsg(t, ws)
		if msg.Type == protocol.TypePong && msg.ID == "ping-find-barrier" {
			break
		}
		if msg.ID == "ft1" || msg.ID == "fc1" {
			t.Fatalf("late find result leaked for %s: %+v", msg.ID, msg)
		}
		t.Fatalf("unexpected message on /ws: %+v", msg)
	}

	sendMsg(t, ws, "f-after-cancel", protocol.TypeFind, map[string]any{"query": "恢复", "entries": findEntriesForBridge()})
	ask3 := bridge.nextAsk()
	bridge.replyAnswer(ask3, `{"candidates":[]}`, "stop", "ses_after")
	if res := readMsg(t, ws); res.ID != "f-after-cancel" || res.Type != protocol.TypeResult {
		t.Fatalf("find after cancel did not recover: %+v", res)
	}
}
