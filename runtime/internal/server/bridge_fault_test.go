package server

import (
	"context"
	"encoding/json"
	"fmt"
	"runtime"
	"testing"
	"time"

	"github.com/HeiyeHeiyu/koharu/runtime/internal/protocol"
)

func dispatchWithTimeout(timeoutMS int) map[string]any {
	d := validDispatch()
	d["options"] = map[string]any{"mode": "learn", "timeout_ms": timeoutMS}
	return d
}

func (fb *fakeBridge) expectNoAskWithin(d time.Duration) {
	fb.t.Helper()
	timer := time.NewTimer(d)
	defer timer.Stop()
	for {
		select {
		case envMsg, ok := <-fb.inbox:
			if !ok {
				return
			}
			if envMsg.Type == "ask" {
				fb.t.Fatalf("unexpected second bridge ask while single-flight busy: %s", envMsg.Payload)
			}
		case <-timer.C:
			return
		}
	}
}

func TestBridgeTimeoutSendsCancelAndIgnoresLateAnswer(t *testing.T) {
	env := newBridgeServerEnv(t, nil)
	bridge := connectFakeBridge(t, env)
	ws := handshake(t, env)

	sendMsg(t, ws, "d-timeout", protocol.TypeDispatch, dispatchWithTimeout(80))
	ask := bridge.nextAsk()
	if code := decodeErrorCode(t, readMsg(t, ws)); code != protocol.ErrTimeout {
		t.Fatalf("Godot timeout reply code = %q, want timeout", code)
	}
	// 桥收到 cancel（尽力 abort），request_id 对应原 ask。
	cancelEnv := bridge.nextOfType("cancel")
	var cancel bridgeCancelPayload
	if err := json.Unmarshal(cancelEnv.Payload, &cancel); err != nil || cancel.RequestID != ask.RequestID {
		t.Fatalf("bridge cancel payload = %s err=%v, want request_id %s", cancelEnv.Payload, err, ask.RequestID)
	}
	// 桥迟到 answer：必须被忽略，不会在 /ws 上冒出 result。
	bridge.replyAnswer(ask, fiveJSONAnswer, "stop", "ses_late")
	sendMsg(t, ws, "p-after-timeout", protocol.TypePing, protocol.EmptyPayload{})
	if reply := readMsg(t, ws); reply.Type != protocol.TypePong || reply.ID != "p-after-timeout" {
		t.Fatalf("after late answer /ws should answer pong cleanly, got %+v", reply)
	}

	// 单飞已释放，下一次提问照常完成。
	sendMsg(t, ws, "d-after-timeout", protocol.TypeDispatch, validDispatch())
	ask2 := bridge.nextAsk()
	bridge.replyAnswer(ask2, fiveJSONAnswer, "stop", "ses_ok")
	if res := decodeResult(t, readMsg(t, ws)); res.Output.Kind != "explain" {
		t.Fatalf("post-timeout result = %+v", res)
	}
}

func TestBridgeGodotCancelRepliesCancelledThenCancelsBridge(t *testing.T) {
	env := newBridgeServerEnv(t, nil)
	bridge := connectFakeBridge(t, env)
	ws := handshake(t, env)

	sendMsg(t, ws, "d-cancel", protocol.TypeDispatch, validDispatch())
	ask := bridge.nextAsk()
	sendMsg(t, ws, "", protocol.TypeCancel, protocol.CancelPayload{Target: "d-cancel"})
	if code := decodeErrorCode(t, readMsg(t, ws)); code != protocol.ErrCancelled {
		t.Fatalf("cancel reply code = %q, want cancelled", code)
	}
	cancelEnv := bridge.nextOfType("cancel")
	var cancel bridgeCancelPayload
	if err := json.Unmarshal(cancelEnv.Payload, &cancel); err != nil || cancel.RequestID != ask.RequestID {
		t.Fatalf("bridge cancel = %+v err=%v, want request_id %s", cancel, err, ask.RequestID)
	}

	// 取消后立即新提问（不等桥回包）可正常完成。
	sendMsg(t, ws, "d-next", protocol.TypeDispatch, validDispatch())
	ask2 := bridge.nextAsk()
	bridge.replyAnswer(ask2, fiveJSONAnswer, "stop", "ses_next")
	if res := decodeResult(t, readMsg(t, ws)); res.Output.AnchorRef != "q-1" {
		t.Fatalf("post-cancel result = %+v", res)
	}
}

func TestBridgeDisconnectInFlightReturnsUnavailableAndRecovers(t *testing.T) {
	env := newBridgeServerEnv(t, nil)
	bridge := connectFakeBridge(t, env)
	ws := handshake(t, env)

	sendMsg(t, ws, "d-disconnect", protocol.TypeDispatch, validDispatch())
	_ = bridge.nextAsk()
	// 在飞期间桥主动断开。
	_ = bridge.conn.CloseNow()
	if code := decodeErrorCode(t, readMsg(t, ws)); code != protocol.ErrUnavailable {
		t.Fatalf("in-flight bridge disconnect code = %q, want unavailable", code)
	}

	// 桥未重连时新提问仍回 unavailable。
	sendMsg(t, ws, "d-no-bridge", protocol.TypeDispatch, validDispatch())
	if code := decodeErrorCode(t, readMsg(t, ws)); code != protocol.ErrUnavailable {
		t.Fatalf("no bridge dispatch code = %q, want unavailable", code)
	}

	// 桥重连后新提问成功。
	bridge2 := connectFakeBridge(t, env)
	sendMsg(t, ws, "d-reconnected", protocol.TypeDispatch, validDispatch())
	ask := bridge2.nextAsk()
	bridge2.replyAnswer(ask, fiveJSONAnswer, "stop", "ses_r")
	if res := decodeResult(t, readMsg(t, ws)); res.Session == nil || res.Session.ID != "ses_r" {
		t.Fatalf("reconnected result = %+v", res)
	}
}

func TestBridgeSingleFlightAcrossGodotConnections(t *testing.T) {
	env := newBridgeServerEnv(t, nil)
	bridge := connectFakeBridge(t, env)
	wsA := handshake(t, env)
	wsB := handshake(t, env)

	sendMsg(t, wsA, "da", protocol.TypeDispatch, validDispatch())
	askA := bridge.nextAsk()

	// 第二条 Godot 连接的 dispatch 不得在桥上并发产生第二个 ask（等待单飞槽或本地拦截）。
	sendMsg(t, wsB, "db", protocol.TypeDispatch, validDispatch())
	bridge.expectNoAskWithin(60 * time.Millisecond)

	bridge.replyAnswer(askA, fiveJSONAnswer, "stop", "ses_a")
	_ = decodeResult(t, readMsg(t, wsA))

	// B 若在桥上排队则会收到 ask 并回包；若被 busy 拒绝则回 busy。两种都不破坏桥单飞，
	// 但本实现桥适配器内排队，故 B 应拿到 ask。
	askB := bridge.nextAsk()
	if askB.SessionID != "ses_a" {
		t.Fatalf("askB session_id = %q, want ses_a", askB.SessionID)
	}
	bridge.replyAnswer(askB, fiveJSONAnswer, "stop", "ses_b")
	if reply := readMsg(t, wsB); reply.Type != protocol.TypeResult && reply.Type != protocol.TypeBusy {
		t.Fatalf("wsB reply = %+v, want result or busy", reply)
	}
}

func TestBridgeCancelDuringDispatchStartupNeverOrphansAsk(t *testing.T) {
	env := newBridgeServerEnv(t, nil)
	bridge := connectFakeBridge(t, env)
	h := env.server.bridge

	// 并发交错 cancel() 与 CancelFlight 和 Dispatch 启动：模拟 runDispatch 的取消路径与
	// adapter goroutine 启动 / 注册 / 重试交错。不变量：
	// 1) 所有 goroutine 结束后 hub 内不留任何在飞项；2) 桥收到的每个 ask 都有配对 cancel（无孤儿 ask）。
	const n = 800
	dones := make([]chan struct{}, 0, n)
	for i := 0; i < n; i++ {
		ctx, cancel := context.WithCancel(context.Background())
		godotID := fmt.Sprintf("godot-race-%d", i)
		req := protocol.DispatchRequest{
			RequestID: godotID,
			AnchorRef: "q-1",
			Anchor:    json.RawMessage(`{"editor":"godot"}`),
			Question:  protocol.Question{Text: "并发取消测试"},
			Context:   protocol.Context{EditorVersion: "4.7", ProjectName: "Koharu"},
			TimeoutMS: 60000,
		}
		done := make(chan struct{})
		dones = append(dones, done)
		go func() {
			defer close(done)
			_, _ = h.Dispatch(ctx, req)
		}()
		for j := 0; j < i%11; j++ {
			runtime.Gosched()
		}
		cancel()
		h.CancelFlight(godotID)
	}
	for _, done := range dones {
		<-done
	}
	h.sem <- struct{}{}
	<-h.sem // 所有 Dispatch 均已退出临界区

	// 在安静窗口内把 inbox 排空（安静 40ms 即认为不再有在飞写入）。
	asks := map[string]bool{}
	cancels := map[string]bool{}
	quiet := time.NewTimer(40 * time.Millisecond)
	defer quiet.Stop()
drain:
	for {
		select {
		case e, ok := <-bridge.inbox:
			if !ok {
				break drain
			}
			switch e.Type {
			case "ask":
				var a bridgeAskPayload
				if json.Unmarshal(e.Payload, &a) == nil {
					asks[a.RequestID] = true
				}
			case "cancel":
				var c bridgeCancelPayload
				if json.Unmarshal(e.Payload, &c) == nil {
					cancels[c.RequestID] = true
				}
			}
			if !quiet.Stop() {
				<-quiet.C
			}
			quiet.Reset(40 * time.Millisecond)
		case <-quiet.C:
			break drain
		}
	}

	h.mu.Lock()
	leftFlights, leftByGodot := len(h.flights), len(h.byGodot)
	h.mu.Unlock()
	if leftFlights != 0 || leftByGodot != 0 {
		t.Fatalf("flights leaked after all cancelled: flights=%d byGodot=%d", leftFlights, leftByGodot)
	}
	for reqID := range asks {
		if !cancels[reqID] {
			t.Fatalf("bridge received ask %s with no matching cancel (orphan ask)", reqID)
		}
	}
}

func TestBridgeSessionInvalidRetriesOnceThenSucceedsOrFails(t *testing.T) {
	t.Run("retry without session_id succeeds", func(t *testing.T) {
		env := newBridgeServerEnv(t, nil)
		bridge := connectFakeBridge(t, env)
		ws := handshake(t, env)

		// 先建立缓存会话 ses_stale。
		sendMsg(t, ws, "d0", protocol.TypeDispatch, validDispatch())
		ask0 := bridge.nextAsk()
		bridge.replyAnswer(ask0, fiveJSONAnswer, "stop", "ses_stale")
		_ = decodeResult(t, readMsg(t, ws))

		sendMsg(t, ws, "d1", protocol.TypeDispatch, validDispatch())
		ask1 := bridge.nextAsk()
		if ask1.SessionID != "ses_stale" {
			t.Fatalf("ask1 session_id = %q, want ses_stale", ask1.SessionID)
		}
		bridge.replyError(ask1, "session_not_found", "session expired")

		// 同一次 Godot dispatch 内重发一次 ask：不带失效 session_id，且用新的桥 request_id。
		askRetry := bridge.nextAsk()
		if askRetry.SessionID != "" || askRetry.RequestID == ask1.RequestID {
			t.Fatalf("retry ask = %+v, want empty session_id and fresh request_id", askRetry)
		}
		bridge.replyAnswer(askRetry, fiveJSONAnswer, "stop", "ses_rebuilt")
		res := decodeResult(t, readMsg(t, ws))
		if res.Session == nil || res.Session.ID != "ses_rebuilt" {
			t.Fatalf("retried result session = %+v", res.Session)
		}
	})

	t.Run("second failure maps agent_failed and stops retrying", func(t *testing.T) {
		env := newBridgeServerEnv(t, nil)
		bridge := connectFakeBridge(t, env)
		ws := handshake(t, env)

		sendMsg(t, ws, "d0", protocol.TypeDispatch, validDispatch())
		ask0 := bridge.nextAsk()
		bridge.replyAnswer(ask0, fiveJSONAnswer, "stop", "ses_stale")
		_ = decodeResult(t, readMsg(t, ws))

		sendMsg(t, ws, "d1", protocol.TypeDispatch, validDispatch())
		bridge.replyError(bridge.nextAsk(), "session_invalid", "gone")
		bridge.replyError(bridge.nextAsk(), "session_invalid", "gone again")
		if code := decodeErrorCode(t, readMsg(t, ws)); code != protocol.ErrAgentFailed {
			t.Fatalf("double session failure code = %q, want agent_failed", code)
		}
		bridge.expectNoAskWithin(50 * time.Millisecond)
	})
}
