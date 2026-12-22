package answer

import (
	"bytes"
	"encoding/json"
	"errors"
	"sort"
	"strings"
	"testing"
	"time"

	"github.com/HeiyeHeiyu/koharu/runtime/internal/logging"
	"github.com/HeiyeHeiyu/koharu/runtime/internal/protocol"
)

const testAnchorRef = "q-anchor-1"

func parseOutput(t *testing.T, raw string, truncated bool) (protocol.Output, Parsed, error) {
	t.Helper()
	parsed := ParseAnswer(raw, truncated, nil)
	out, err := NormalizeOutput(testAnchorRef, parsed)
	return out, parsed, err
}

func outputPayloadMap(t *testing.T, out protocol.Output) map[string]any {
	t.Helper()
	data, err := json.Marshal(out)
	if err != nil {
		t.Fatalf("marshal output: %v", err)
	}
	var decoded map[string]any
	if err := json.Unmarshal(data, &decoded); err != nil {
		t.Fatalf("unmarshal output: %v", err)
	}
	payload, ok := decoded["payload"].(map[string]any)
	if !ok {
		t.Fatalf("payload is not an object: %s", data)
	}
	return payload
}

func keySet(m map[string]any) string {
	keys := make([]string, 0, len(m))
	for k := range m {
		keys = append(keys, k)
	}
	sort.Strings(keys)
	return strings.Join(keys, ",")
}

func TestParseStrictJSONWithBeatsNormalizesOutput(t *testing.T) {
	raw := `{
		"kind": "steps",
		"concept": "速度被每帧重置。",
		"where": "res://player.gd 第 12 行。",
		"how": "把赋值挪进 _physics_process。",
		"verify": "改速度后跑起来，看它是否保持。",
		"next": "先给 speed 加一个导出变量。",
		"beats": [
			{"id": "model-1", "text": "第一拍点题。", "code_ref": "res://player.gd:12", "focus": "should-not-leak"},
			{"id": "model-2", "text": "第二拍讲原因。"},
			{"id": "model-3", "text": "第三拍讲下一步。"}
		],
		"anchor_ref": "model-made-up",
		"undoable_actions": [{"type": "set_property"}]
	}`
	out, parsed, err := parseOutput(t, raw, false)
	if err != nil {
		t.Fatalf("NormalizeOutput: %v", err)
	}
	if parsed.Layer != LayerStrictJSON {
		t.Fatalf("layer = %q, want %q", parsed.Layer, LayerStrictJSON)
	}
	if out.Kind != "steps" || out.AnchorRef != testAnchorRef {
		t.Fatalf("unexpected output header: kind=%q anchor_ref=%q", out.Kind, out.AnchorRef)
	}
	payload := outputPayloadMap(t, out)
	if got := keySet(payload); got != "beats,concept,how,next,verify,where" {
		t.Fatalf("payload keys = %s", got)
	}
	if payload["concept"] != "速度被每帧重置。" || payload["next"] != "先给 speed 加一个导出变量。" {
		t.Fatalf("five-section fields mismatch: %+v", payload)
	}
	beats, ok := payload["beats"].([]any)
	if !ok || len(beats) != 3 {
		t.Fatalf("beats = %#v", payload["beats"])
	}
	for i, want := range []string{"第一拍点题。", "第二拍讲原因。", "第三拍讲下一步。"} {
		beat := beats[i].(map[string]any)
		if beat["text"] != want {
			t.Errorf("beat[%d].text = %v, want %q", i, beat["text"], want)
		}
		if beat["id"] != "b"+string(rune('1'+i)) {
			t.Errorf("beat[%d].id = %v, want normalized id", i, beat["id"])
		}
		if _, hasFocus := beat["focus"]; hasFocus {
			t.Errorf("beat[%d] must not carry focus", i)
		}
	}
	if beats[0].(map[string]any)["code_ref"] != "res://player.gd:12" {
		t.Errorf("first beat code_ref not preserved: %#v", beats[0])
	}
	if _, has := beats[1].(map[string]any)["code_ref"]; has {
		t.Errorf("beat without code_ref must not gain the key: %#v", beats[1])
	}
	data, _ := json.Marshal(out)
	if bytes.Contains(data, []byte("undoable_actions")) {
		t.Errorf("output must never expose undoable_actions: %s", data)
	}
}

func TestParseHintJSONAndStrictWithoutKind(t *testing.T) {
	out, parsed, err := parseOutput(t, `{"kind":"hint","text":"  先看看第 12 行。  "}`, false)
	if err != nil {
		t.Fatalf("hint NormalizeOutput: %v", err)
	}
	if parsed.Layer != LayerStrictJSON || out.Kind != "hint" {
		t.Fatalf("hint parse = layer %q kind %q", parsed.Layer, out.Kind)
	}
	payload := outputPayloadMap(t, out)
	if keySet(payload) != "text" || payload["text"] != "先看看第 12 行。" {
		t.Fatalf("hint payload = %#v", payload)
	}

	raw := `{"concept":"a","where":"b","how":"c","verify":"d","next":"e"}`
	out, parsed, err = parseOutput(t, raw, false)
	if err != nil {
		t.Fatalf("no-kind NormalizeOutput: %v", err)
	}
	if parsed.Layer != LayerStrictJSON || out.Kind != "explain" {
		t.Fatalf("no-kind parse = layer %q kind %q, want strict_json/explain", parsed.Layer, out.Kind)
	}
}

func TestParseKindMismatchFallsBackToHint(t *testing.T) {
	cases := map[string]string{
		"hint kind with five fields":    `{"kind":"hint","concept":"a","where":"b","how":"c","verify":"d","next":"e"}`,
		"diagram kind with five fields": `{"kind":"diagram","concept":"a","where":"b","how":"c","verify":"d","next":"e"}`,
		"explain kind with hint shape":  `{"kind":"explain","text":"just a hint"}`,
		"non-string kind":               `{"kind":1,"concept":"a","where":"b","how":"c","verify":"d","next":"e"}`,
	}
	for name, raw := range cases {
		t.Run(name, func(t *testing.T) {
			out, parsed, err := parseOutput(t, raw, false)
			if err != nil {
				t.Fatalf("NormalizeOutput: %v", err)
			}
			if parsed.Layer != LayerHint || out.Kind != "hint" {
				t.Fatalf("got layer %q kind %q, want hint fallback", parsed.Layer, out.Kind)
			}
			payload := outputPayloadMap(t, out)
			if keySet(payload) != "text" || payload["text"] != strings.TrimSpace(raw) {
				t.Fatalf("hint payload = %#v", payload)
			}
		})
	}
}

func TestParseFailureLogsMetadataOnly(t *testing.T) {
	var buf bytes.Buffer
	logger := logging.New(&buf)
	logger.SetClock(func() time.Time { return time.Date(2026, 12, 23, 6, 0, 0, 0, time.UTC) })

	secret := "SECRET_ANSWER_BODY_xyz"
	parsed := ParseAnswer("not json "+secret, false, logger)
	if parsed.Kind != "hint" || parsed.Layer != LayerHint {
		t.Fatalf("got kind %q layer %q", parsed.Kind, parsed.Layer)
	}
	line := buf.String()
	if !strings.Contains(line, "event=answer_parsed") || !strings.Contains(line, "layer=hint") {
		t.Fatalf("missing metadata fields in log line: %q", line)
	}
	if strings.Contains(line, secret) {
		t.Fatalf("log must never contain answer content: %q", line)
	}
	if strings.Contains(line, "\n\n") {
		t.Fatalf("log must be one line per parse: %q", line)
	}
}

const fiveFieldsNoBeats = `{"kind":"explain","concept":"A","where":"B","how":"C","verify":"D","next":"E"}`

func TestParseExtractsUniqueJSONFromProseAndFence(t *testing.T) {
	cases := []struct {
		name string
		raw  string
	}{
		{name: "prose around object", raw: "好的，下面是回答：\n" + fiveFieldsNoBeats + "\n希望有帮助。"},
		{name: "single json fence", raw: "```json\n" + fiveFieldsNoBeats + "\n```"},
		{name: "braces inside string", raw: `说明：{"kind":"explain","concept":"用 { 和 } 包起来","where":"B","how":"C","verify":"D","next":"E"} 结束`},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			out, parsed, err := parseOutput(t, tc.raw, false)
			if err != nil {
				t.Fatalf("NormalizeOutput: %v", err)
			}
			if parsed.Layer != LayerExtractedJSON || out.Kind != "explain" {
				t.Fatalf("got layer %q kind %q, want extracted_json/explain", parsed.Layer, out.Kind)
			}
			payload := outputPayloadMap(t, out)
			if payload["concept"] == "" || payload["next"] != "E" {
				t.Fatalf("fields not mapped: %+v", payload)
			}
			if tc.name == "braces inside string" && payload["concept"] != "用 { 和 } 包起来" {
				t.Fatalf("string content changed: %v", payload["concept"])
			}
		})
	}
}

func TestParseExtractionRejectsMultipleOrInvalidObjects(t *testing.T) {
	cases := []string{
		`示例 {"concept":"A"} 正式 {"kind":"explain","concept":"A","where":"B","how":"C","verify":"D","next":"E"}`,
		`说明：{"concept":"只有一段"} 完`,
		`说明：{"kind":"explain","concept":"A","where":"B","how":"C","verify":"D","next":"E"} 尾 {`,
	}
	for _, raw := range cases {
		out, parsed, err := parseOutput(t, raw, false)
		if err != nil {
			t.Fatalf("NormalizeOutput: %v", err)
		}
		if parsed.Layer != LayerHint || out.Kind != "hint" {
			t.Fatalf("got layer %q kind %q for %q", parsed.Layer, out.Kind, raw)
		}
		if outputPayloadMap(t, out)["text"] != strings.TrimSpace(raw) {
			t.Fatalf("hint text must be the trimmed raw answer for %q", raw)
		}
	}
}

func TestParseMarkdownFiveSections(t *testing.T) {
	numbered := `1. 概念：速度被每帧重置。
2. 位置：res://player.gd 第 12 行。
3. 步骤：把赋值挪进 _physics_process。
4. 验证：改速度后跑起来，看它是否保持。
5. 下一步：先给 speed 加一个导出变量。`
	out, parsed, err := parseOutput(t, numbered, false)
	if err != nil {
		t.Fatalf("NormalizeOutput: %v", err)
	}
	if parsed.Layer != LayerMarkdown || out.Kind != "explain" {
		t.Fatalf("got layer %q kind %q, want markdown/explain", parsed.Layer, out.Kind)
	}
	payload := outputPayloadMap(t, out)
	wantFields := map[string]string{
		"concept": "速度被每帧重置。",
		"where":   "res://player.gd 第 12 行。",
		"how":     "把赋值挪进 _physics_process。",
		"verify":  "改速度后跑起来，看它是否保持。",
		"next":    "先给 speed 加一个导出变量。",
	}
	for key, want := range wantFields {
		if payload[key] != want {
			t.Errorf("%s = %v, want %q", key, payload[key], want)
		}
	}
	beats, ok := payload["beats"].([]any)
	if !ok || len(beats) != 5 {
		t.Fatalf("beats = %#v", payload["beats"])
	}
	order := []string{"concept", "where", "how", "verify", "next"}
	for i, key := range order {
		beat := beats[i].(map[string]any)
		if beat["text"] != wantFields[key] || beat["id"] != "b"+string(rune('1'+i)) {
			t.Errorf("beat[%d] = %#v, want text from %s", i, beat, key)
		}
		if len(beat) != 2 {
			t.Errorf("fallback beat[%d] must only carry id and text: %#v", i, beat)
		}
	}

	withCode := "## 概念\n速度被每帧重置。\n\n## 位置\nres://player.gd 第 12 行。\n\n## 步骤\n把赋值挪进 _physics_process：\n```gdscript\n# 这是代码注释，不是标题\nspeed = 0.0\n```\n\n## 验证\n改速度后跑起来，看它是否保持。\n\n## 下一步\n先给 speed 加一个导出变量。"
	out, parsed, err = parseOutput(t, withCode, false)
	if err != nil {
		t.Fatalf("NormalizeOutput withCode: %v", err)
	}
	if parsed.Layer != LayerMarkdown || out.Kind != "explain" {
		t.Fatalf("withCode got layer %q kind %q", parsed.Layer, out.Kind)
	}
	payload = outputPayloadMap(t, out)
	how, _ := payload["how"].(string)
	if !strings.Contains(how, "# 这是代码注释，不是标题") || !strings.Contains(how, "```gdscript") {
		t.Fatalf("how section must keep fenced code and ignore in-code headings: %q", how)
	}
	if payload["next"] != "先给 speed 加一个导出变量。" {
		t.Fatalf("next = %v", payload["next"])
	}

	incomplete := "## 概念\nA\n## 位置\nB\n## 步骤\nC\n## 验证\nD"
	out, parsed, err = parseOutput(t, incomplete, false)
	if err != nil {
		t.Fatalf("NormalizeOutput incomplete: %v", err)
	}
	if parsed.Layer != LayerHint || out.Kind != "hint" || outputPayloadMap(t, out)["text"] != incomplete {
		t.Fatalf("incomplete markdown must degrade to raw hint: layer=%q payload=%#v", parsed.Layer, outputPayloadMap(t, out))
	}
}

func TestParseBeatsFallbackFromFiveFields(t *testing.T) {
	noBeats := `{"concept":"概念原文","where":"位置原文","how":"步骤原文","verify":"验证原文","next":"下一步原文"}`
	out, parsed, err := parseOutput(t, noBeats, false)
	if err != nil {
		t.Fatalf("NormalizeOutput: %v", err)
	}
	if parsed.Layer != LayerStrictJSON || out.Kind != "explain" {
		t.Fatalf("got layer %q kind %q", parsed.Layer, out.Kind)
	}
	payload := outputPayloadMap(t, out)
	beats := payload["beats"].([]any)
	if len(beats) != 5 {
		t.Fatalf("beats len = %d, want 5", len(beats))
	}
	wantTexts := []string{"概念原文", "位置原文", "步骤原文", "验证原文", "下一步原文"}
	for i, want := range wantTexts {
		beat := beats[i].(map[string]any)
		if beat["text"] != want || beat["id"] != "b"+string(rune('1'+i)) {
			t.Errorf("beat[%d] = %#v, want text %q", i, beat, want)
		}
		if len(beat) != 2 {
			t.Errorf("fallback beat must not add focus/kicker/code_ref: %#v", beat)
		}
	}

	malformed := []string{
		`{"concept":"A","where":"B","how":"C","verify":"D","next":"E","beats":[{"text":"1"},{"text":"2"}]}`,
		`{"concept":"A","where":"B","how":"C","verify":"D","next":"E","beats":"不是数组"}`,
		`{"concept":"A","where":"B","how":"C","verify":"D","next":"E","beats":null}`,
		`{"concept":"A","where":"B","how":"C","verify":"D","next":"E","beats":[{"text":"1"},{"text":""},{"text":"3"}]}`,
		`{"concept":"A","where":"B","how":"C","verify":"D","next":"E","beats":[{"text":"1"},{"text":2},{"text":"3"}]}`,
		`{"concept":"A","where":"B","how":"C","verify":"D","next":"E","beats":[{"id":"x"},{"text":"2"},{"text":"3"}]}`,
		`{"concept":"A","where":"B","how":"C","verify":"D","next":"E","beats":[{"text":"1"},{"text":"2"},{"text":"3"},{"text":"4"},{"text":"5"},{"text":"6"}]}`,
	}
	for _, raw := range malformed {
		out, parsed, err := parseOutput(t, raw, false)
		if err != nil {
			t.Fatalf("malformed beats NormalizeOutput: %v", err)
		}
		if parsed.Layer != LayerStrictJSON || out.Kind != "explain" {
			t.Fatalf("malformed beats %q got layer %q kind %q", raw, parsed.Layer, out.Kind)
		}
		beats := outputPayloadMap(t, out)["beats"].([]any)
		if len(beats) != 5 {
			t.Fatalf("malformed beats %q: filled %d beats, want 5", raw, len(beats))
		}
		if beats[0].(map[string]any)["text"] != "A" || beats[4].(map[string]any)["text"] != "E" {
			t.Fatalf("malformed beats %q: fallback texts wrong: %#v", raw, beats)
		}
	}

	skipping := `{"concept":"A","where":"","how":"C","verify":"   ","next":"E"}`
	out, _, err = parseOutput(t, skipping, false)
	if err != nil {
		t.Fatalf("skipping NormalizeOutput: %v", err)
	}
	beats = outputPayloadMap(t, out)["beats"].([]any)
	if len(beats) != 3 {
		t.Fatalf("skipping beats len = %d, want 3", len(beats))
	}
	for i, want := range []string{"A", "C", "E"} {
		beat := beats[i].(map[string]any)
		if beat["text"] != want || beat["id"] != "b"+string(rune('1'+i)) {
			t.Errorf("skipping beat[%d] = %#v, want %q", i, beat, want)
		}
	}

	validBeatsWithEmptyFields := `{"concept":"A","where":"","how":"","verify":"","next":"","beats":[{"text":"拍一"},{"text":"拍二"},{"text":"拍三"}]}`
	out, parsed, err = parseOutput(t, validBeatsWithEmptyFields, false)
	if err != nil {
		t.Fatalf("valid beats NormalizeOutput: %v", err)
	}
	if parsed.Layer != LayerStrictJSON || out.Kind != "explain" {
		t.Fatalf("valid beats with empty fields got layer %q kind %q", parsed.Layer, out.Kind)
	}
	if payload := outputPayloadMap(t, out); len(payload["beats"].([]any)) != 3 || payload["where"] != "" {
		t.Fatalf("valid beats payload wrong: %#v", payload)
	}
}

func TestParseTruncatedAndEmptyDegradeToHint(t *testing.T) {
	truncatedJSON := `{"kind":"explain","concept":"A","where":"B"`
	out, parsed, err := parseOutput(t, truncatedJSON, true)
	if err != nil {
		t.Fatalf("truncated NormalizeOutput: %v", err)
	}
	if parsed.Layer != LayerHint || out.Kind != "hint" || outputPayloadMap(t, out)["text"] != truncatedJSON {
		t.Fatalf("truncated JSON must degrade to hint: layer=%q payload=%#v", parsed.Layer, outputPayloadMap(t, out))
	}

	out, parsed, err = parseOutput(t, fiveFieldsNoBeats, true)
	if err != nil {
		t.Fatalf("truncated-but-valid NormalizeOutput: %v", err)
	}
	if parsed.Layer != LayerStrictJSON || out.Kind != "explain" {
		t.Fatalf("truncated-but-valid got layer %q kind %q", parsed.Layer, out.Kind)
	}

	markdown := "## 概念\nA\n## 位置\nB\n## 步骤\nC\n## 验证\nD\n## 下一步\nE"
	out, parsed, err = parseOutput(t, markdown, true)
	if err != nil {
		t.Fatalf("truncated markdown NormalizeOutput: %v", err)
	}
	if parsed.Layer != LayerMarkdown || out.Kind != "explain" {
		t.Fatalf("truncated but complete markdown should parse: layer=%q kind=%q", parsed.Layer, out.Kind)
	}

	incompleteMarkdown := "## 概念\nA\n## 位置\nB"
	out, parsed, err = parseOutput(t, incompleteMarkdown, true)
	if err != nil {
		t.Fatalf("truncated incomplete markdown NormalizeOutput: %v", err)
	}
	if parsed.Layer != LayerHint || out.Kind != "hint" || outputPayloadMap(t, out)["text"] != incompleteMarkdown {
		t.Fatalf("truncated incomplete markdown must degrade to hint: layer=%q", parsed.Layer)
	}

	extractable := "前缀 " + fiveFieldsNoBeats + " 尾巴"
	out, parsed, err = parseOutput(t, extractable, true)
	if err != nil {
		t.Fatalf("truncated extractable NormalizeOutput: %v", err)
	}
	if parsed.Layer != LayerExtractedJSON || out.Kind != "explain" {
		t.Fatalf("truncated but extractable JSON should parse: layer=%q kind=%q", parsed.Layer, out.Kind)
	}

	plain := "先看看第 12 行的赋值，再看它在哪儿被覆盖。"
	out, parsed, err = parseOutput(t, plain, false)
	if err != nil {
		t.Fatalf("plain NormalizeOutput: %v", err)
	}
	if parsed.Layer != LayerHint || out.Kind != "hint" || outputPayloadMap(t, out)["text"] != plain {
		t.Fatalf("plain text must become hint: layer=%q payload=%#v", parsed.Layer, outputPayloadMap(t, out))
	}

	fenced := "```\n" + plain + "\n```"
	out, _, err = parseOutput(t, fenced, false)
	if err != nil {
		t.Fatalf("fenced NormalizeOutput: %v", err)
	}
	if outputPayloadMap(t, out)["text"] != plain {
		t.Fatalf("fenced hint must strip the wrapping fence: %#v", outputPayloadMap(t, out))
	}

	for _, raw := range []string{"", "   \n\t ", `{"kind":"hint","text":"   "}`} {
		_, parsed, err = parseOutput(t, raw, false)
		if !errors.Is(err, ErrEmptyAnswer) {
			t.Fatalf("raw %q: err = %v, want ErrEmptyAnswer", raw, err)
		}
		if parsed.Kind != "hint" || parsed.Layer != LayerHint {
			t.Fatalf("raw %q: parse stage must degrade to hint, got kind=%q layer=%q", raw, parsed.Kind, parsed.Layer)
		}
	}
}

func TestParseAllEmptyFiveSectionsGoesAgentFailed(t *testing.T) {
	cases := []string{
		`{"concept":"","where":"","how":"","verify":"","next":""}`,
		`{"kind":"explain","concept":"  ","where":"","how":"","verify":"","next":""}`,
		`{"concept":"","where":"","how":"","verify":"","next":"","beats":[]}`,
	}
	for _, raw := range cases {
		_, parsed, err := parseOutput(t, raw, false)
		if !errors.Is(err, ErrEmptyAnswer) {
			t.Fatalf("raw %q: err = %v, want ErrEmptyAnswer", raw, err)
		}
		if parsed.Kind != "hint" || parsed.Layer != LayerHint {
			t.Fatalf("raw %q: parse stage = kind %q layer %q", raw, parsed.Kind, parsed.Layer)
		}
	}

	beatsOnly := `{"concept":"","where":"","how":"","verify":"","next":"","beats":[{"text":"拍一"},{"text":"拍二"},{"text":"拍三"}]}`
	out, parsed, err := parseOutput(t, beatsOnly, false)
	if err != nil {
		t.Fatalf("beatsOnly NormalizeOutput: %v", err)
	}
	if parsed.Layer != LayerStrictJSON || out.Kind != "explain" || len(outputPayloadMap(t, out)["beats"].([]any)) != 3 {
		t.Fatalf("beatsOnly must stay a valid answer: layer=%q kind=%q", parsed.Layer, out.Kind)
	}

	partial := `{"concept":"只有这一段","where":"","how":"","verify":"","next":""}`
	out, parsed, err = parseOutput(t, partial, false)
	if err != nil {
		t.Fatalf("partial NormalizeOutput: %v", err)
	}
	if parsed.Layer != LayerStrictJSON || out.Kind != "explain" {
		t.Fatalf("partial sections should stay a structured answer: layer=%q kind=%q", parsed.Layer, out.Kind)
	}
	payload := outputPayloadMap(t, out)
	if payload["concept"] != "只有这一段" || payload["where"] != "" {
		t.Fatalf("partial fields mismatch: %#v", payload)
	}
	if _, hasBeats := payload["beats"]; hasBeats {
		t.Fatalf("fewer than 3 non-empty sections must omit beats instead of fabricating malformed 1-2 beats: %#v", payload)
	}

	twoSections := `{"concept":"甲","where":"乙","how":"","verify":"","next":"","beats":"坏"}`
	out, parsed, err = parseOutput(t, twoSections, false)
	if err != nil {
		t.Fatalf("two sections NormalizeOutput: %v", err)
	}
	if parsed.Layer != LayerStrictJSON || out.Kind != "explain" {
		t.Fatalf("two sections got layer=%q kind=%q", parsed.Layer, out.Kind)
	}
	payload = outputPayloadMap(t, out)
	if payload["concept"] != "甲" || payload["where"] != "乙" {
		t.Fatalf("two sections fields mismatch: %#v", payload)
	}
	if _, hasBeats := payload["beats"]; hasBeats {
		t.Fatalf("two non-empty sections must omit beats: %#v", payload)
	}
}

func TestParseSuccessLogsMetadataWithoutContent(t *testing.T) {
	var buf bytes.Buffer
	logger := logging.New(&buf)
	logger.SetClock(func() time.Time { return time.Date(2026, 12, 23, 6, 0, 0, 0, time.UTC) })

	secret := "SECRET_FIELD_BODY"
	raw := `{"kind":"steps","concept":"` + secret + `","where":"B","how":"C","verify":"D","next":"E"}`
	parsed := ParseAnswer(raw, false, logger)
	out, err := NormalizeOutput(testAnchorRef, parsed)
	if err != nil || out.Kind != "steps" {
		t.Fatalf("parse/normalize failed: kind=%q err=%v", out.Kind, err)
	}
	line := buf.String()
	for _, want := range []string{"event=answer_parsed", "kind=steps", "layer=strict_json", "beats=5", "truncated=false"} {
		if !strings.Contains(line, want) {
			t.Errorf("log line %q missing %q", line, want)
		}
	}
	if strings.Contains(line, secret) {
		t.Fatalf("log must never contain answer content: %q", line)
	}
}

func TestParseMarkdownBoldAndEnglishHeadings(t *testing.T) {
	cases := []struct {
		name string
		raw  string
	}{
		{"bold colon headings", "**概念**：A\n**位置**：B\n**步骤**：C\n**验证**：D\n**下一步**：E"},
		{"bold keyword headings", "**概念：** A\n**位置：** B\n**步骤：** C\n**验证：** D\n**下一步：** E"},
		{"english headings", "## Concept\nA\n## Where\nB\n## How\nC\n## Verify\nD\n## Next\nE"},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			out, parsed, err := parseOutput(t, tc.raw, false)
			if err != nil {
				t.Fatalf("NormalizeOutput: %v", err)
			}
			if parsed.Layer != LayerMarkdown || out.Kind != "explain" {
				t.Fatalf("got layer %q kind %q", parsed.Layer, out.Kind)
			}
			payload := outputPayloadMap(t, out)
			for key, want := range map[string]string{"concept": "A", "where": "B", "how": "C", "verify": "D", "next": "E"} {
				if payload[key] != want {
					t.Errorf("%s = %v, want %q", key, payload[key], want)
				}
			}
		})
	}
}

func TestParseMalformedJSONShapesDegradeToHint(t *testing.T) {
	cases := []string{
		`[1,2,3]`,
		`null`,
		`{}`,
		`{"kind":"hint"}`,
		`{"concept":1,"where":"B","how":"C","verify":"D","next":"E"}`,
		`{"concept":"A","where":"B","how":"C","verify":"D"}`,
		`{"kind":"explain","text":123}`,
	}
	for _, raw := range cases {
		out, parsed, err := parseOutput(t, raw, false)
		if err != nil {
			t.Fatalf("raw %q: NormalizeOutput: %v", raw, err)
		}
		if parsed.Layer != LayerHint || out.Kind != "hint" {
			t.Fatalf("raw %q: got layer %q kind %q, want hint", raw, parsed.Layer, out.Kind)
		}
		if outputPayloadMap(t, out)["text"] != strings.TrimSpace(raw) {
			t.Fatalf("raw %q: hint text mismatch: %#v", raw, outputPayloadMap(t, out))
		}
	}
}

func TestParseLogsMetadataForEveryLayer(t *testing.T) {
	cases := []struct {
		name      string
		raw       string
		truncated bool
		wantLayer string
	}{
		{"strict", `{"kind":"steps","concept":"SECRET_BODY","where":"B","how":"C","verify":"D","next":"E"}`, false, "strict_json"},
		{"extracted", "前缀 SECRET_BODY " + `{"concept":"A","where":"B","how":"C","verify":"D","next":"E"}`, false, "extracted_json"},
		{"markdown", "## 概念\nSECRET_BODY\n## 位置\nB\n## 步骤\nC\n## 验证\nD\n## 下一步\nE", false, "markdown"},
		{"truncated hint", `{"concept":"SECRET_BODY"`, true, "hint"},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			var buf bytes.Buffer
			logger := logging.New(&buf)
			logger.SetClock(func() time.Time { return time.Date(2026, 12, 23, 6, 0, 0, 0, time.UTC) })
			ParseAnswer(tc.raw, tc.truncated, logger)
			line := buf.String()
			if !strings.Contains(line, "event=answer_parsed") || !strings.Contains(line, "layer="+tc.wantLayer) {
				t.Fatalf("log %q missing layer %q", line, tc.wantLayer)
			}
			if !strings.Contains(line, "bytes=") || !strings.Contains(line, "truncated=") {
				t.Fatalf("log %q missing metadata", line)
			}
			if strings.Contains(line, "SECRET_BODY") {
				t.Fatalf("log must never contain answer content: %q", line)
			}
		})
	}
}

func TestNormalizeOutputRejectsZeroAndUndisplayableParsed(t *testing.T) {
	if _, err := NormalizeOutput(testAnchorRef, Parsed{}); !errors.Is(err, ErrEmptyAnswer) {
		t.Fatalf("zero Parsed err = %v, want ErrEmptyAnswer", err)
	}
	blank := Parsed{Kind: "explain", Layer: LayerStrictJSON, payload: answerPayload{
		Beats: []beat{{ID: "b1", Text: "   "}},
	}}
	if _, err := NormalizeOutput(testAnchorRef, blank); !errors.Is(err, ErrEmptyAnswer) {
		t.Fatalf("blank payload err = %v, want ErrEmptyAnswer", err)
	}
}
