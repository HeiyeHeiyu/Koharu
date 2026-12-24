package protocol

import (
	"encoding/json"
	"os"
	"reflect"
	"testing"
)

func loadSharedFixture(t *testing.T) map[string]json.RawMessage {
	t.Helper()
	data, err := os.ReadFile("../../../protocol/fixtures/finder_protocol.json")
	if err != nil {
		t.Fatalf("read shared finder fixture: %v", err)
	}
	var out map[string]json.RawMessage
	if err := json.Unmarshal(data, &out); err != nil {
		t.Fatalf("parse shared finder fixture: %v", err)
	}
	return out
}

func decodeMap(t *testing.T, raw []byte) map[string]any {
	t.Helper()
	var m map[string]any
	if err := json.Unmarshal(raw, &m); err != nil {
		t.Fatalf("decode JSON object: %v", err)
	}
	return m
}

func TestSharedFinderFixtureParsesOnGoSide(t *testing.T) {
	fix := loadSharedFixture(t)

	// 1) find 消息信封与 ParseFind 对账（query 与 fixture 原文一致、timeout_ms=30000）。
	findEnv, err := ParseEnvelope(fix["find_message"])
	if err != nil {
		t.Fatalf("ParseEnvelope find fixture: %v", err)
	}
	if findEnv.Type != TypeFind || findEnv.ID == "" {
		t.Fatalf("fixture find envelope = %+v", findEnv)
	}
	wantFindPayload := decodeMap(t, findEnv.Payload)
	req, err := ParseFind(findEnv.Payload)
	if err != nil {
		t.Fatalf("ParseFind fixture payload: %v", err)
	}
	if req.Query != wantFindPayload["query"].(string) {
		t.Fatalf("parsed query %q != fixture query %q", req.Query, wantFindPayload["query"])
	}
	if len(req.Entries) != 2 || req.TimeoutMS != 30000 {
		t.Fatalf("fixture find parsed timeout=%d entries=%d", req.TimeoutMS, len(req.Entries))
	}
	if req.Entries[0].GuideReason != "execute" || req.Entries[1].GuideReason != "" || req.Entries[1].Navigation != NavigationBring {
		t.Fatalf("fixture navigation / guide_reason mismatch: %+v", req.Entries)
	}

	// 缺省 options 的 fixture 回 DefaultTimeoutMS。
	envDef, err := ParseEnvelope(fix["find_message_default_options"])
	if err != nil {
		t.Fatal(err)
	}
	reqDef, err := ParseFind(envDef.Payload)
	if err != nil || reqDef.TimeoutMS != DefaultTimeoutMS {
		t.Fatalf("default options fixture: timeout=%d err=%v", reqDef.TimeoutMS, err)
	}

	// 2) finder result fixture：output 不带 anchor_ref，Go 结构往返后与 fixture 完全同形（不多键、不缺键）。
	resEnv, err := ParseEnvelope(fix["finder_result_message"])
	if err != nil || resEnv.Type != TypeResult || resEnv.ID != findEnv.ID {
		t.Fatalf("finder result envelope = %+v err=%v", resEnv, err)
	}
	var resultMsg struct {
		Output map[string]any `json:"output"`
	}
	if err := json.Unmarshal(resEnv.Payload, &resultMsg); err != nil {
		t.Fatal(err)
	}
	if _, has := resultMsg.Output["anchor_ref"]; has {
		t.Fatalf("fixture finder result must not contain anchor_ref: %v", resultMsg.Output)
	}
	var resultPayload struct {
		Output struct {
			Kind    string        `json:"kind"`
			Payload FinderPayload `json:"payload"`
		} `json:"output"`
		Session *SessionRef `json:"session"`
	}
	if err := json.Unmarshal(resEnv.Payload, &resultPayload); err != nil {
		t.Fatalf("unmarshal fixture finder result: %v", err)
	}
	if resultPayload.Output.Kind != KindFinder || len(resultPayload.Output.Payload.Candidates) != 2 {
		t.Fatalf("fixture finder candidates = %+v", resultPayload.Output.Payload)
	}
	cands := resultPayload.Output.Payload.Candidates
	if cands[0].ID != "scene.new" || cands[1].ID != "" || !cands[1].Uncertain {
		t.Fatalf("fixture candidate fields mismatch: %+v", cands)
	}
	if resultPayload.Session == nil || resultPayload.Session.ID != "ses_fixture_1" {
		t.Fatalf("fixture session = %+v", resultPayload.Session)
	}

	// 用运行时线上输出结构重新编码 output，与 fixture 的 output 深度相等。
	goOutRaw, err := json.Marshal(Output{Kind: KindFinder, Payload: resultPayload.Output.Payload})
	if err != nil {
		t.Fatal(err)
	}
	goOutMap := decodeMap(t, goOutRaw)
	if !reflect.DeepEqual(goOutMap, resultMsg.Output) {
		t.Fatalf("Go re-marshaled finder output differs from fixture:\nGo:      %#v\nFixture: %#v", goOutMap, resultMsg.Output)
	}

	// 3) 空候选 fixture：Go 空切片序列化为 [] 而非 null，且与 fixture 深度相等。
	emptyEnv, err := ParseEnvelope(fix["finder_empty_result_message"])
	if err != nil {
		t.Fatal(err)
	}
	var emptyMsg struct {
		Output map[string]any `json:"output"`
	}
	if err := json.Unmarshal(emptyEnv.Payload, &emptyMsg); err != nil {
		t.Fatal(err)
	}
	goEmptyRaw, _ := json.Marshal(Output{Kind: KindFinder, Payload: FinderPayload{Candidates: []FinderCandidate{}}})
	if goEmptyMap := decodeMap(t, goEmptyRaw); !reflect.DeepEqual(goEmptyMap, emptyMsg.Output) {
		t.Fatalf("Go empty finder output differs from fixture: %v vs %v", goEmptyMap, emptyMsg.Output)
	}
}

func TestSharedSchemaAnchorRefRequiredOnlyForNonFinderOutputs(t *testing.T) {
	fix := loadSharedFixture(t)
	schemaBytes, err := os.ReadFile("../../../protocol/koharu.schema.json")
	if err != nil {
		t.Fatalf("read schema: %v", err)
	}
	var schema struct {
		Defs map[string]map[string]any `json:"$defs"`
	}
	if err := json.Unmarshal(schemaBytes, &schema); err != nil {
		t.Fatalf("parse schema: %v", err)
	}
	outDef := schema.Defs["output"]
	required, ok := outDef["required"].([]any)
	if !ok {
		t.Fatal("output.required missing")
	}
	for _, r := range required {
		if r == "anchor_ref" {
			t.Fatalf("output.required must not list anchor_ref unconditionally: %v", required)
		}
	}

	wantConditional := map[string]bool{"diagram": true, "explain": true, "steps": true, "hint": true}
	foundAnchorRule := false
	for _, branchAny := range outDef["allOf"].([]any) {
		branch := branchAny.(map[string]any)
		thenBlock, _ := branch["then"].(map[string]any)
		thenReq, _ := thenBlock["required"].([]any)
		hasAnchor := false
		for _, r := range thenReq {
			if r == "anchor_ref" {
				hasAnchor = true
			}
		}
		if hasAnchor {
			foundAnchorRule = true
			ifBlock := branch["if"].(map[string]any)
			props := ifBlock["properties"].(map[string]any)
			kindCond := props["kind"].(map[string]any)
			enumVals, _ := kindCond["enum"].([]any)
			gotSet := map[string]bool{}
			for _, v := range enumVals {
				gotSet[v.(string)] = true
			}
			if !reflect.DeepEqual(gotSet, wantConditional) {
				t.Errorf("anchor_ref enum branch = %v, want [diagram explain steps hint]", enumVals)
			}
		}
	}
	if !foundAnchorRule {
		t.Fatal("schema missing anchor_ref conditional rule for diagram/explain/steps/hint")
	}

	// fixture 对照：hint 带 anchor_ref，finder 不带。
	hintEnv, err := ParseEnvelope(fix["hint_result_with_anchor_ref"])
	if err != nil {
		t.Fatal(err)
	}
	var hintMsg struct {
		Output map[string]any `json:"output"`
	}
	_ = json.Unmarshal(hintEnv.Payload, &hintMsg)
	if hintMsg.Output["anchor_ref"] != "q-fixture" {
		t.Fatalf("fixture hint result must keep anchor_ref: %v", hintMsg.Output)
	}
}
