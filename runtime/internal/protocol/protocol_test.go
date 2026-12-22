package protocol

import (
	"encoding/json"
	"testing"
)

func TestParseEnvelopeAcceptsValidMessageAndIgnoresUnknownFields(t *testing.T) {
	raw := []byte(`{"id":"1","type":"ping","payload":{},"unknown_top":true,"extra":{"a":1}}`)
	env, err := ParseEnvelope(raw)
	if err != nil {
		t.Fatalf("ParseEnvelope: %v", err)
	}
	if env.ID != "1" || env.Type != TypePing {
		t.Fatalf("unexpected envelope: %+v", env)
	}
	if string(env.Payload) != "{}" {
		t.Fatalf("payload = %q, want {}", string(env.Payload))
	}
}

func TestParseEnvelopeRejectsMalformedMessages(t *testing.T) {
	cases := map[string]string{
		"not json":        `{`,
		"missing type":    `{"id":"1","payload":{}}`,
		"empty type":      `{"id":"1","type":"","payload":{}}`,
		"missing payload": `{"id":"1","type":"ping"}`,
		"payload array":   `{"id":"1","type":"ping","payload":[]}`,
		"payload string":  `{"id":"1","type":"ping","payload":"x"}`,
		"id not string":   `{"id":2,"type":"ping","payload":{}}`,
	}
	for name, raw := range cases {
		if _, err := ParseEnvelope([]byte(raw)); err == nil {
			t.Errorf("%s: expected error", name)
		}
	}
}

func TestMarshalProducesEnvelopeWithObjectPayload(t *testing.T) {
	raw, err := Marshal("r-1", TypePong, EmptyPayload{})
	if err != nil {
		t.Fatalf("Marshal: %v", err)
	}
	var env Envelope
	if err := json.Unmarshal(raw, &env); err != nil {
		t.Fatalf("unmarshal marshalled message: %v", err)
	}
	if env.ID != "r-1" || env.Type != TypePong || string(env.Payload) != "{}" {
		t.Fatalf("unexpected marshalled message: %+v payload=%s", env, env.Payload)
	}
	if _, err := Marshal("r-1", TypePong, []int{1}); err == nil {
		t.Fatal("Marshal must reject non-object payload")
	}
}

func TestProtocolVersionIsOne(t *testing.T) {
	if ProtocolVersion != 1 {
		t.Fatalf("ProtocolVersion = %d, want 1", ProtocolVersion)
	}
}

func TestParseHelloAcceptsMissingFieldsAsZeroValues(t *testing.T) {
	hello, err := ParseHello(json.RawMessage(`{}`))
	if err != nil {
		t.Fatalf("ParseHello empty object: %v", err)
	}
	if hello.Token != "" || hello.Runtime != "" || hello.Protocol != 0 {
		t.Fatalf("unexpected zero hello: %+v", hello)
	}
	for _, raw := range []string{
		`[]`,
		`{"token":1,"runtime":"0.1.0","protocol":1}`,
		`{"token":"tok","runtime":"0.1.0","protocol":"1"}`,
		`{"token":"tok","runtime":2,"protocol":1}`,
	} {
		if _, err := ParseHello(json.RawMessage(raw)); err == nil {
			t.Errorf("ParseHello(%s): expected shape error", raw)
		}
	}
}

const validDispatchJSON = `{
  "anchor_ref": "q-1",
  "anchor": {"editor": "godot", "script": {"file": "res://player.gd", "line": 12}},
  "question": {"text": "这里为什么是灰的？", "beats": [{"id": "b1", "text": "先看这里"}]},
  "context": {
    "editor_version": "4.7",
    "project_name": "Koharu",
    "recent_actions": [{"name": "移动"}],
    "code_excerpts": [{"file": "res://player.gd", "first_line": 10, "lines": ["10: a", "11: b"]}]
  },
  "options": {"mode": "learn", "timeout_ms": 1200}
}`

func TestParseDispatchValid(t *testing.T) {
	req, err := ParseDispatch(json.RawMessage(validDispatchJSON))
	if err != nil {
		t.Fatalf("ParseDispatch: %v", err)
	}
	if req.AnchorRef != "q-1" || req.Question.Text != "这里为什么是灰的？" {
		t.Fatalf("unexpected request: %+v", req)
	}
	if req.TimeoutMS != 1200 {
		t.Fatalf("TimeoutMS = %d, want 1200", req.TimeoutMS)
	}
	if len(req.Question.Beats) != 1 || len(req.Context.CodeExcerpts) != 1 || len(req.Context.RecentActions) != 1 {
		t.Fatalf("optional arrays not parsed: %+v", req)
	}
}

func TestParseDispatchDefaultsTimeoutAndToleratesUnknownFields(t *testing.T) {
	raw := `{
	  "anchor_ref": "a",
	  "anchor": {"editor": "godot", "future": {"x": 1}},
	  "question": {"text": "为什么？", "future": true},
	  "context": {"editor_version": "4.7", "project_name": "p", "future": 1},
	  "options": {"mode": "learn", "future": "x"},
	  "future_top": [1, 2]
	}`
	req, err := ParseDispatch(json.RawMessage(raw))
	if err != nil {
		t.Fatalf("ParseDispatch: %v", err)
	}
	if req.TimeoutMS != DefaultTimeoutMS {
		t.Fatalf("TimeoutMS = %d, want %d", req.TimeoutMS, DefaultTimeoutMS)
	}
	if len(req.Question.Beats) != 0 || len(req.Context.CodeExcerpts) != 0 {
		t.Fatalf("optional arrays should stay empty: %+v", req)
	}
}

func TestParseDispatchRejectsInvalidRequests(t *testing.T) {
	cases := map[string]string{
		"not object":             `[]`,
		"missing anchor_ref":     `{"anchor":{"editor":"godot"},"question":{"text":"q"},"context":{"editor_version":"4","project_name":"p"},"options":{"mode":"learn"}}`,
		"empty anchor_ref":       `{"anchor_ref":"","anchor":{"editor":"godot"},"question":{"text":"q"},"context":{"editor_version":"4","project_name":"p"},"options":{"mode":"learn"}}`,
		"anchor not object":      `{"anchor_ref":"a","anchor":"x","question":{"text":"q"},"context":{"editor_version":"4","project_name":"p"},"options":{"mode":"learn"}}`,
		"anchor missing editor":  `{"anchor_ref":"a","anchor":{"script":{}},"question":{"text":"q"},"context":{"editor_version":"4","project_name":"p"},"options":{"mode":"learn"}}`,
		"question missing text":  `{"anchor_ref":"a","anchor":{"editor":"godot"},"question":{},"context":{"editor_version":"4","project_name":"p"},"options":{"mode":"learn"}}`,
		"question empty text":    `{"anchor_ref":"a","anchor":{"editor":"godot"},"question":{"text":""},"context":{"editor_version":"4","project_name":"p"},"options":{"mode":"learn"}}`,
		"beats too many":         `{"anchor_ref":"a","anchor":{"editor":"godot"},"question":{"text":"q","beats":[{"id":"1","text":"a"},{"id":"2","text":"a"},{"id":"3","text":"a"},{"id":"4","text":"a"},{"id":"5","text":"a"},{"id":"6","text":"a"}]},"context":{"editor_version":"4","project_name":"p"},"options":{"mode":"learn"}}`,
		"beat missing text":      `{"anchor_ref":"a","anchor":{"editor":"godot"},"question":{"text":"q","beats":[{"id":"1"}]},"context":{"editor_version":"4","project_name":"p"},"options":{"mode":"learn"}}`,
		"context missing name":   `{"anchor_ref":"a","anchor":{"editor":"godot"},"question":{"text":"q"},"context":{"editor_version":"4"},"options":{"mode":"learn"}}`,
		"actions not array":      `{"anchor_ref":"a","anchor":{"editor":"godot"},"question":{"text":"q"},"context":{"editor_version":"4","project_name":"p","recent_actions":"x"},"options":{"mode":"learn"}}`,
		"excerpt too many lines": `{"anchor_ref":"a","anchor":{"editor":"godot"},"question":{"text":"q"},"context":{"editor_version":"4","project_name":"p","code_excerpts":[{"file":"res://a.gd","first_line":1,"lines":["1","2","3","4","5","6","7","8"]}]},"options":{"mode":"learn"}}`,
		"excerpt bad first line": `{"anchor_ref":"a","anchor":{"editor":"godot"},"question":{"text":"q"},"context":{"editor_version":"4","project_name":"p","code_excerpts":[{"file":"res://a.gd","first_line":0,"lines":["1"]}]},"options":{"mode":"learn"}}`,
		"mode not learn":         `{"anchor_ref":"a","anchor":{"editor":"godot"},"question":{"text":"q"},"context":{"editor_version":"4","project_name":"p"},"options":{"mode":"work"}}`,
		"timeout zero":           `{"anchor_ref":"a","anchor":{"editor":"godot"},"question":{"text":"q"},"context":{"editor_version":"4","project_name":"p"},"options":{"mode":"learn","timeout_ms":0}}`,
		"timeout not number":     `{"anchor_ref":"a","anchor":{"editor":"godot"},"question":{"text":"q"},"context":{"editor_version":"4","project_name":"p"},"options":{"mode":"learn","timeout_ms":"1"}}`,
	}
	for name, raw := range cases {
		if _, err := ParseDispatch(json.RawMessage(raw)); err == nil {
			t.Errorf("%s: expected error", name)
		}
	}
}

func TestParseCancel(t *testing.T) {
	cancel, err := ParseCancel(json.RawMessage(`{"target":"r-1","extra":1}`))
	if err != nil || cancel.Target != "r-1" {
		t.Fatalf("ParseCancel = %+v, %v", cancel, err)
	}
	for _, raw := range []string{`{}`, `{"target":""}`, `{"target":2}`, `[]`} {
		if _, err := ParseCancel(json.RawMessage(raw)); err == nil {
			t.Errorf("ParseCancel(%s): expected error", raw)
		}
	}
}

func TestCompareSemver(t *testing.T) {
	cases := []struct {
		a, b string
		want int
	}{
		{"0.1.0", "0.1.0", 0},
		{"0.2.0", "0.1.9", 1},
		{"0.1.0", "0.1.1", -1},
		{"1.0.0", "0.99.99", 1},
		{"0.10.0", "0.9.0", 1},
		{"0.1.0-beta", "0.1.0", -1},
		{"0.1.0", "0.1.0-beta", 1},
		{"0.1.0-beta.2", "0.1.0-beta.11", -1},
		{"0.1.0-alpha", "0.1.0-beta", -1},
		{"0.1.0-alpha.1", "0.1.0-alpha", 1},
		{"0.1.0+build.1", "0.1.0", 0},
		{"0.1.0-rc.1+build", "0.1.0-rc.1", 0},
	}
	for _, c := range cases {
		got, err := CompareSemver(c.a, c.b)
		if err != nil {
			t.Fatalf("CompareSemver(%s,%s): %v", c.a, c.b, err)
		}
		if got != c.want {
			t.Errorf("CompareSemver(%s,%s) = %d, want %d", c.a, c.b, got, c.want)
		}
	}
	for _, bad := range []string{"", "1.0", "v0.1.0", "0.1.x", "0.1.0.0", "01.2.3", "0.1.0-", "0.1.0-01", "0.1.0+", "0.1.0-beta..1"} {
		if _, err := CompareSemver(bad, "0.1.0"); err == nil {
			t.Errorf("CompareSemver(%q): expected error", bad)
		}
	}
}

func TestErrorCodeValid(t *testing.T) {
	for _, code := range []ErrorCode{
		ErrUnauthorized, ErrProtocolIncompatible, ErrInvalidRequest, ErrUnavailable,
		ErrTimeout, ErrCancelled, ErrAgentFailed, ErrInternal,
	} {
		if !code.Valid() {
			t.Errorf("%q should be valid", code)
		}
	}
	if ErrorCode("parse_failed").Valid() {
		t.Error("unknown code must not be valid")
	}
}
