package server

import (
	"context"
	"encoding/json"
	"strings"
	"sync"
	"testing"
	"time"

	"github.com/HeiyeHeiyu/koharu/runtime/internal/protocol"
)

type dualAdapter struct {
	dispatch func(ctx context.Context, req protocol.DispatchRequest) (protocol.ResultPayload, error)
	find     func(ctx context.Context, req protocol.FindRequest) (protocol.ResultPayload, error)
	cancels  *cancelLog
}

type cancelLog struct {
	mu  sync.Mutex
	ids []string
}

func (c *cancelLog) add(id string) {
	c.mu.Lock()
	c.ids = append(c.ids, id)
	c.mu.Unlock()
}

func (c *cancelLog) snapshot() []string {
	c.mu.Lock()
	defer c.mu.Unlock()
	return append([]string(nil), c.ids...)
}

func (d *dualAdapter) Dispatch(ctx context.Context, req protocol.DispatchRequest) (protocol.ResultPayload, error) {
	return d.dispatch(ctx, req)
}

func (d *dualAdapter) Find(ctx context.Context, req protocol.FindRequest) (protocol.ResultPayload, error) {
	return d.find(ctx, req)
}

func (d *dualAdapter) CancelFlight(godotRequestID string) {
	if d.cancels != nil {
		d.cancels.add(godotRequestID)
	}
}

func validFindPayload() map[string]any {
	return map[string]any{
		"query": "怎么新建场景",
		"entries": []map[string]any{{
			"id": "scene.new", "category": "menu", "name_zh": "新建场景", "name_en": "New Scene",
			"navigation": "guide_only", "guide_reason": "execute",
			"purpose": "新建空场景", "how_to": []string{"点 Scene 菜单"},
		}},
	}
}

func findResultPayload(candidatesJSON string) protocol.ResultPayload {
	var payload protocol.FinderPayload
	_ = json.Unmarshal([]byte(`{"candidates":`+candidatesJSON+`}`), &payload)
	if payload.Candidates == nil {
		payload.Candidates = []protocol.FinderCandidate{}
	}
	return protocol.ResultPayload{Output: protocol.Output{Kind: protocol.KindFinder, Payload: payload}}
}

func readRawOutputKeys(t *testing.T, env protocol.Envelope) map[string]json.RawMessage {
	t.Helper()
	var res struct {
		Output map[string]json.RawMessage `json:"output"`
	}
	if err := json.Unmarshal(env.Payload, &res); err != nil {
		t.Fatalf("parse result payload map: %v", err)
	}
	return res.Output
}

func TestFindInvalidPayloadsAndMissingCapability(t *testing.T) {
	// 仅实现 Dispatch 的旧式 adapter：find 回 unavailable，而不是 panic 或挂起。
	envOld := newTestEnv(t, adapterFunc(func(ctx context.Context, req protocol.DispatchRequest) (protocol.ResultPayload, error) {
		return protocol.ResultPayload{}, nil
	}), time.Second)
	wsOld := handshake(t, envOld)
	sendMsg(t, wsOld, "f-old", protocol.TypeFind, validFindPayload())
	if code := decodeErrorCode(t, readMsg(t, wsOld)); code != protocol.ErrUnavailable {
		t.Fatalf("adapter without Find capability: code = %s, want unavailable", code)
	}

	// 共享 single-flight adapter 测试载荷校验。
	adapter := &dualAdapter{
		dispatch: func(ctx context.Context, req protocol.DispatchRequest) (protocol.ResultPayload, error) {
			return findResultPayload(`[]`), nil
		},
		find: func(ctx context.Context, req protocol.FindRequest) (protocol.ResultPayload, error) {
			return findResultPayload(`[]`), nil
		},
	}
	env := newTestEnv(t, adapter, time.Second)
	ws := handshake(t, env)

	// 无 id 的 find 忽略：随后用 ping/pong 确认连接正常且未发出任何 f-noid 回执。
	sendMsg(t, ws, "", protocol.TypeFind, validFindPayload())
	sendMsg(t, ws, "ping-after-noid", protocol.TypePing, protocol.EmptyPayload{})
	if pong := readMsg(t, ws); pong.Type != protocol.TypePong || pong.ID != "ping-after-noid" {
		t.Fatalf("expected pong after id-less find, got %+v", pong)
	}

	invalid := []map[string]any{
		{"entries": validFindPayload()["entries"]}, // missing query
		{"query": "q", "entries": []any{}},         // empty entries
		{"query": "q", "entries": []any{map[string]any{
			"id": "a.b", "category": "bad_cat", "name_zh": "n", "name_en": "n",
			"navigation": "bring", "purpose": "p", "how_to": []string{"s"},
		}}},
		{"query": "q", "entries": validFindPayload()["entries"], "options": map[string]any{"timeout_ms": 0}},
	}
	for i, payload := range invalid {
		id := "bad-find-" + string(rune('a'+i))
		sendMsg(t, ws, id, protocol.TypeFind, payload)
		envMsg := readMsg(t, ws)
		if envMsg.ID != id || decodeErrorCode(t, envMsg) != protocol.ErrInvalidRequest {
			t.Fatalf("invalid find %d reply = %+v, want invalid_request", i, envMsg)
		}
	}
}

func TestFindAndDispatchShareSingleFlightAndFinderOmitsAnchorRef(t *testing.T) {
	enteredFind := make(chan struct{})
	releaseFind := make(chan struct{})
	adapter := &dualAdapter{
		dispatch: func(ctx context.Context, req protocol.DispatchRequest) (protocol.ResultPayload, error) {
			return protocol.ResultPayload{Output: protocol.Output{Kind: "hint", AnchorRef: req.AnchorRef, Payload: map[string]any{"text": "ok"}}}, nil
		},
		find: func(ctx context.Context, req protocol.FindRequest) (protocol.ResultPayload, error) {
			close(enteredFind)
			<-releaseFind
			return findResultPayload(`[{"source":"catalog","id":"scene.new","name_zh":"新建场景","name_en":"New Scene","reason":"r","explain":{"what":"w","when":"t","entry":"e","how":"h","cautions":"c"}}]`), nil
		},
	}
	env := newTestEnv(t, adapter, time.Second)
	ws := handshake(t, env)

	sendMsg(t, ws, "f1", protocol.TypeFind, validFindPayload())
	select {
	case <-enteredFind:
	case <-time.After(2 * time.Second):
		t.Fatal("find handler not invoked within 2s")
	}

	// 在飞期间 dispatch 与新 find 都回 busy{active_id:"f1"}。
	sendMsg(t, ws, "d-during-find", protocol.TypeDispatch, validDispatch())
	busy1 := readMsg(t, ws)
	if busy1.Type != protocol.TypeBusy || busy1.ID != "d-during-find" || decodePayload[protocol.BusyPayload](t, busy1).ActiveID != "f1" {
		t.Fatalf("dispatch during find busy = %+v", busy1)
	}
	sendMsg(t, ws, "f-during-find", protocol.TypeFind, validFindPayload())
	busy2 := readMsg(t, ws)
	if busy2.Type != protocol.TypeBusy || busy2.ID != "f-during-find" || decodePayload[protocol.BusyPayload](t, busy2).ActiveID != "f1" {
		t.Fatalf("find during find busy = %+v", busy2)
	}

	close(releaseFind)
	res := readMsg(t, ws)
	if res.Type != protocol.TypeResult || res.ID != "f1" {
		t.Fatalf("find result = %+v", res)
	}
	outKeys := readRawOutputKeys(t, res)
	if _, has := outKeys["anchor_ref"]; has {
		t.Fatalf("finder output must not carry anchor_ref key, raw=%s", outKeys)
	}
	var kind string
	_ = json.Unmarshal(outKeys["kind"], &kind)
	if kind != protocol.KindFinder {
		t.Fatalf("kind = %s, want finder", kind)
	}

	// 单飞已释放：dispatch 现在能正常跑；同时反向验证 dispatch 在飞时 find 也拿 busy。
	sendMsg(t, ws, "d-after", protocol.TypeDispatch, validDispatch())
	if after := readMsg(t, ws); after.Type != protocol.TypeResult || after.ID != "d-after" {
		t.Fatalf("dispatch after find = %+v", after)
	}

	// 反向：dispatch 在飞时 find 回 busy。
	blockD := make(chan struct{})
	dIn := make(chan struct{})
	adapter2 := &dualAdapter{
		dispatch: func(ctx context.Context, req protocol.DispatchRequest) (protocol.ResultPayload, error) {
			close(dIn)
			<-blockD
			return protocol.ResultPayload{Output: protocol.Output{Kind: "hint", AnchorRef: req.AnchorRef, Payload: map[string]any{"text": "ok"}}}, nil
		},
		find: func(ctx context.Context, req protocol.FindRequest) (protocol.ResultPayload, error) {
			return findResultPayload(`[]`), nil
		},
	}
	env2 := newTestEnv(t, adapter2, time.Second)
	ws2 := handshake(t, env2)
	sendMsg(t, ws2, "d-block", protocol.TypeDispatch, validDispatch())
	select {
	case <-dIn:
	case <-time.After(2 * time.Second):
		t.Fatal("dispatch handler not invoked within 2s")
	}
	sendMsg(t, ws2, "f-blocked", protocol.TypeFind, validFindPayload())
	b := readMsg(t, ws2)
	if b.Type != protocol.TypeBusy || b.ID != "f-blocked" || decodePayload[protocol.BusyPayload](t, b).ActiveID != "d-block" {
		t.Fatalf("find during dispatch busy = %+v", b)
	}
	close(blockD)
	_ = readMsg(t, ws2)
}

func TestFindTimeoutCancelAndLateResultIgnore(t *testing.T) {
	cancels := &cancelLog{}
	adapter := &dualAdapter{
		dispatch: func(ctx context.Context, req protocol.DispatchRequest) (protocol.ResultPayload, error) {
			return protocol.ResultPayload{}, nil
		},
		find: func(ctx context.Context, req protocol.FindRequest) (protocol.ResultPayload, error) {
			// 故意忽略 ctx 迟到返回（验证运行时不依赖 adapter 配合也能先回终态）。
			time.Sleep(250 * time.Millisecond)
			return findResultPayload(`[{"source":"model","name_zh":"迟到","name_en":"Late"}]`), nil
		},
		cancels: cancels,
	}
	env := newTestEnv(t, adapter, time.Second)
	ws := handshake(t, env)

	// 超时：40ms 后先回 timeout，再尽力 CancelFlight；250ms 迟到的结果不发给 Godot。
	timeoutPayload := validFindPayload()
	timeoutPayload["options"] = map[string]any{"timeout_ms": 40}
	start := time.Now()
	sendMsg(t, ws, "f-timeout", protocol.TypeFind, timeoutPayload)
	envMsg := readMsg(t, ws)
	if envMsg.ID != "f-timeout" || decodeErrorCode(t, envMsg) != protocol.ErrTimeout {
		t.Fatalf("timeout reply = %+v", envMsg)
	}
	if elapsed := time.Since(start); elapsed > 180*time.Millisecond {
		t.Fatalf("timeout terminal took too long: %v", elapsed)
	}
	waitForCancels(t, cancels, 1)

	// 取消：先发长超时 find，再发 cancel 立即回 cancelled 并触发桥 cancel；迟到结果忽略。
	longPayload := validFindPayload()
	longPayload["options"] = map[string]any{"timeout_ms": 5000}
	sendMsg(t, ws, "f-cancel", protocol.TypeFind, longPayload)
	sendMsg(t, ws, "", protocol.TypeCancel, protocol.CancelPayload{Target: "f-cancel"})
	cenv := readMsg(t, ws)
	if cenv.ID != "f-cancel" || decodeErrorCode(t, cenv) != protocol.ErrCancelled {
		t.Fatalf("cancel reply = %+v", cenv)
	}
	waitForCancels(t, cancels, 2)

	// 用 ping/pong 作为屏障等过迟到结果窗口（>250ms），确认迟到结果没有顶到 /ws 上。
	time.Sleep(320 * time.Millisecond)
	sendMsg(t, ws, "ping-barrier", protocol.TypePing, protocol.EmptyPayload{})
	if pong := readMsg(t, ws); pong.Type != protocol.TypePong || pong.ID != "ping-barrier" {
		t.Fatalf("late find result leaked to Godot before pong: %+v", pong)
	}
}

func waitForCancels(t *testing.T, c *cancelLog, want int) {
	t.Helper()
	deadline := time.Now().Add(1 * time.Second)
	for time.Now().Before(deadline) {
		if len(c.snapshot()) >= want {
			return
		}
		time.Sleep(5 * time.Millisecond)
	}
	t.Fatalf("CancelFlight calls = %v, want at least %d", c.snapshot(), want)
}

func TestFindLogsMetadataOnlyAndNeverLeaksContent(t *testing.T) {
	secretQuery := "绝密查询暗号ZQX998"
	secretName := "秘密功能名称暗号KLM123"
	secretExplain := "秘密讲解正文暗号PQR456"
	secretToken := "token-secret-777xyz"

	adapter := &dualAdapter{
		dispatch: func(ctx context.Context, req protocol.DispatchRequest) (protocol.ResultPayload, error) {
			return protocol.ResultPayload{}, nil
		},
		find: func(ctx context.Context, req protocol.FindRequest) (protocol.ResultPayload, error) {
			return findResultPayload(`[{"source":"model","name_zh":"` + secretName + `","name_en":"N","reason":"r","explain":{"what":"` + secretExplain + `"}}]`), nil
		},
	}
	env := newTestEnv(t, adapter, time.Second)
	ws := handshake(t, env)

	payload := validFindPayload()
	payload["query"] = secretQuery
	entries := payload["entries"].([]map[string]any)
	entries[0]["name_zh"] = secretName
	entries[0]["token"] = secretToken
	sendMsg(t, ws, "f-secret-ok", protocol.TypeFind, payload)
	_ = readMsg(t, ws)

	// 再触发一次失败终态（错误码 + 耗时）。
	errAdapter := &dualAdapter{
		dispatch: func(ctx context.Context, req protocol.DispatchRequest) (protocol.ResultPayload, error) {
			return protocol.ResultPayload{}, nil
		},
		find: func(ctx context.Context, req protocol.FindRequest) (protocol.ResultPayload, error) {
			return protocol.ResultPayload{}, &AdapterError{Code: protocol.ErrAgentFailed, Message: secretQuery}
		},
	}
	env2 := newTestEnv(t, errAdapter, time.Second)
	ws2 := handshake(t, env2)
	sendMsg(t, ws2, "f-secret-fail", protocol.TypeFind, payload)
	if code := decodeErrorCode(t, readMsg(t, ws2)); code != protocol.ErrAgentFailed {
		t.Fatalf("adapter failure code = %s, want agent_failed", code)
	}
	_ = ws2

	// 聚合日志检查（两连接各自的日志里都不能出现内容暗号）。
	combined := env.logs.String() + "\n" + env2.logs.String()
	for _, secret := range []string{secretQuery, secretName, secretExplain, secretToken} {
		if strings.Contains(combined, secret) {
			t.Fatalf("log leaked secret %q:\n%s", secret, combined)
		}
	}
	if !strings.Contains(combined, "duration_ms=") {
		t.Fatalf("logs missing duration metadata:\n%s", combined)
	}
}
