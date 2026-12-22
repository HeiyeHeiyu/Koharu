package stub

import (
	"context"
	"encoding/json"
	"errors"
	"testing"
	"time"

	"github.com/HeiyeHeiyu/koharu/runtime/internal/protocol"
	"github.com/HeiyeHeiyu/koharu/runtime/internal/server"
)

func envLookup(values map[string]string) func(string) string {
	return func(key string) string { return values[key] }
}

func testRequest(anchorRef string) protocol.DispatchRequest {
	return protocol.DispatchRequest{RequestID: "r-1", AnchorRef: anchorRef}
}

type answerPayload struct {
	Concept string `json:"concept"`
	Where   string `json:"where"`
	How     string `json:"how"`
	Verify  string `json:"verify"`
	Next    string `json:"next"`
	Beats   []struct {
		ID      string `json:"id"`
		Text    string `json:"text"`
		CodeRef string `json:"code_ref"`
	} `json:"beats"`
}

func TestExplainModeReturnsCompleteAnswerPayload(t *testing.T) {
	adapter := FromEnv(envLookup(map[string]string{"KOHARU_STUB_MODE": "explain"}))
	result, err := adapter.Dispatch(context.Background(), testRequest("q-1"))
	if err != nil {
		t.Fatalf("Dispatch: %v", err)
	}
	if result.Output.Kind != "explain" || result.Output.AnchorRef != "q-1" {
		t.Fatalf("output = %+v", result.Output)
	}
	raw, err := json.Marshal(result.Output.Payload)
	if err != nil {
		t.Fatalf("marshal payload: %v", err)
	}
	var payload answerPayload
	if err := json.Unmarshal(raw, &payload); err != nil {
		t.Fatalf("unmarshal payload: %v", err)
	}
	if payload.Concept == "" || payload.Where == "" || payload.How == "" || payload.Verify == "" || payload.Next == "" {
		t.Fatalf("five fields must be non-empty: %+v", payload)
	}
	if len(payload.Beats) != 3 {
		t.Fatalf("explain beats = %d, want 3", len(payload.Beats))
	}
	for i, beat := range payload.Beats {
		if beat.ID == "" || beat.Text == "" {
			t.Fatalf("beat %d incomplete: %+v", i, beat)
		}
	}
	if payload.Beats[0].CodeRef == "" {
		t.Fatal("first beat should carry a code_ref")
	}
	if result.Session == nil || result.Session.ID == "" {
		t.Fatalf("session = %+v, want non-empty", result.Session)
	}
}

func TestDefaultModeIsExplain(t *testing.T) {
	adapter := FromEnv(envLookup(nil))
	result, err := adapter.Dispatch(context.Background(), testRequest("q-2"))
	if err != nil || result.Output.Kind != "explain" {
		t.Fatalf("default mode result = %+v, err=%v", result.Output, err)
	}
}

func TestStepsAndHintModes(t *testing.T) {
	steps := FromEnv(envLookup(map[string]string{"KOHARU_STUB_MODE": "steps"}))
	result, err := steps.Dispatch(context.Background(), testRequest("q-1"))
	if err != nil || result.Output.Kind != "steps" {
		t.Fatalf("steps result = %+v, err=%v", result.Output, err)
	}
	var payload answerPayload
	raw, _ := json.Marshal(result.Output.Payload)
	if err := json.Unmarshal(raw, &payload); err != nil || len(payload.Beats) != 4 {
		t.Fatalf("steps payload = %+v, err=%v", payload, err)
	}

	hint := FromEnv(envLookup(map[string]string{"KOHARU_STUB_MODE": "hint"}))
	hintResult, err := hint.Dispatch(context.Background(), testRequest("q-1"))
	if err != nil || hintResult.Output.Kind != "hint" {
		t.Fatalf("hint result = %+v, err=%v", hintResult.Output, err)
	}
	hintRaw, _ := json.Marshal(hintResult.Output.Payload)
	var hintPayload map[string]any
	if err := json.Unmarshal(hintRaw, &hintPayload); err != nil {
		t.Fatalf("hint payload: %v", err)
	}
	if text, _ := hintPayload["text"].(string); text == "" || len(hintPayload) != 1 {
		t.Fatalf("hint payload = %+v, want only non-empty text", hintPayload)
	}
}

func TestErrorModesMapToAdapterErrors(t *testing.T) {
	cases := map[string]protocol.ErrorCode{
		"error:invalid_request": protocol.ErrInvalidRequest,
		"error:agent_failed":    protocol.ErrAgentFailed,
		"error:bogus_code":      protocol.ErrInternal,
		"mystery_mode":          protocol.ErrInternal,
	}
	for mode, wantCode := range cases {
		adapter := Adapter{Mode: mode}
		_, err := adapter.Dispatch(context.Background(), testRequest("q"))
		var adapterErr *server.AdapterError
		if !errors.As(err, &adapterErr) || adapterErr.Code != wantCode {
			t.Errorf("mode %q: err = %v, want AdapterError %q", mode, err, wantCode)
		}
	}
}

func TestDelayHonorsCancel(t *testing.T) {
	adapter := Adapter{Mode: "explain", Delay: 5 * time.Second}
	ctx, cancel := context.WithCancel(context.Background())
	cancel()
	start := time.Now()
	_, err := adapter.Dispatch(ctx, testRequest("q"))
	if !errors.Is(err, context.Canceled) {
		t.Fatalf("err = %v, want context.Canceled", err)
	}
	if time.Since(start) > time.Second {
		t.Fatal("canceled dispatch must return promptly")
	}
}

func TestIgnoreCancelWaitsForDelay(t *testing.T) {
	adapter := Adapter{Mode: "explain", Delay: 5 * time.Millisecond, IgnoreCancel: true}
	ctx, cancel := context.WithCancel(context.Background())
	cancel()
	result, err := adapter.Dispatch(ctx, testRequest("q"))
	if err != nil || result.Output.Kind != "explain" {
		t.Fatalf("ignore-cancel result = %+v, err=%v", result.Output, err)
	}
}

func TestHangModeNeverReturns(t *testing.T) {
	adapter := Adapter{Mode: "hang"}
	done := make(chan struct{})
	go func() {
		_, _ = adapter.Dispatch(context.Background(), testRequest("q"))
		close(done)
	}()
	select {
	case <-done:
		t.Fatal("hang mode must not return")
	case <-time.After(30 * time.Millisecond):
	}
}
