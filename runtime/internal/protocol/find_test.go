package protocol

import (
	"encoding/json"
	"strings"
	"testing"
)

const validFindPayloadJSON = `{
  "query": "我想新建场景，也想看看怎么  摆放节点？",
  "entries": [
    {
      "id": "scene.new",
      "category": "menu",
      "name_zh": "新建场景",
      "name_en": "New Scene",
      "navigation": "guide_only",
      "guide_reason": "execute",
      "purpose": "新建一个空场景。",
      "how_to": ["点顶部菜单 Scene > New Scene。"],
      "notes": "只指路不执行",
      "aliases": ["新场景"],
      "entry": {"menu_path": ["Scene", "New Scene"], "shortcut_text": "Ctrl+N"},
      "shortcuts": {"default": "Ctrl+N"}
    },
    {
      "id": "dock.inspector",
      "category": "panel",
      "name_zh": "检查器",
      "name_en": "Inspector",
      "navigation": "bring",
      "purpose": "查看选中节点属性。",
      "how_to": ["选中节点后看右侧检查器。"],
      "entry": {"panel_name": "Inspector"}
    }
  ],
  "options": {"timeout_ms": 45000}
}`

func TestParseFindAcceptsValidPayloadAndNormalizesDefaults(t *testing.T) {
	req, err := ParseFind(json.RawMessage(validFindPayloadJSON))
	if err != nil {
		t.Fatalf("ParseFind: %v", err)
	}
	wantQuery := "我想新建场景，也想看看怎么  摆放节点？"
	if req.Query != wantQuery {
		t.Fatalf("query = %q, want exact untruncated %q", req.Query, wantQuery)
	}
	if req.TimeoutMS != 45000 {
		t.Fatalf("timeout = %d, want 45000", req.TimeoutMS)
	}
	if len(req.Entries) != 2 {
		t.Fatalf("entries len = %d, want 2", len(req.Entries))
	}
	if req.Entries[0].GuideReason != "execute" || req.Entries[0].Entry == nil || req.Entries[0].Entry.MenuPath[1] != "New Scene" {
		t.Fatalf("entry[0] mismatch: %+v", req.Entries[0])
	}
	if req.Entries[0].Shortcuts == nil || req.Entries[0].Shortcuts.Default != "Ctrl+N" {
		t.Fatalf("shortcuts missing: %+v", req.Entries[0])
	}

	// options 缺省与 timeout_ms 缺省都回 DefaultTimeoutMS；未知字段宽容忽略。
	noOpts := `{"query":"找节点面板","entries":[{"id":"a.b","category":"panel","name_zh":"面板","name_en":"Panel","navigation":"bring","purpose":"p","how_to":["s1"],"future_field":123}],"unknown":true}`
	req2, err := ParseFind(json.RawMessage(noOpts))
	if err != nil {
		t.Fatalf("ParseFind default options: %v", err)
	}
	if req2.TimeoutMS != DefaultTimeoutMS || DefaultTimeoutMS != 60000 {
		t.Fatalf("default timeout = %d (DefaultTimeoutMS=%d), want 60000", req2.TimeoutMS, DefaultTimeoutMS)
	}

	// options 为空对象时也回缺省超时；空 query 字符串 schema 允许（string 无 minLength）。
	emptyOpts := `{"query":"","entries":[{"id":"a.b","category":"menu","name_zh":"n","name_en":"n","navigation":"bring","purpose":"","how_to":["s"]}],"options":{}}`
	req3, err := ParseFind(json.RawMessage(emptyOpts))
	if err != nil || req3.TimeoutMS != DefaultTimeoutMS {
		t.Fatalf("empty options: req=%+v err=%v", req3, err)
	}
}

func TestParseFindRejectsInvalidPayloads(t *testing.T) {
	entry := func(override string) string {
		base := `"id":"a.b","category":"menu","name_zh":"n","name_en":"n","navigation":"bring","purpose":"p","how_to":["s"]`
		if override != "" {
			base = override
		}
		return `{"query":"q","entries":[{` + base + `}]}`
	}
	cases := map[string]string{
		"not object":             `[]`,
		"missing query":          `{"entries":[{"id":"a.b"}]}`,
		"query not string":       `{"query":1,"entries":[{"id":"a.b"}]}`,
		"missing entries":        `{"query":"q"}`,
		"entries not array":      `{"query":"q","entries":{}}`,
		"entries empty":          `{"query":"q","entries":[]}`,
		"entry not object":       `{"query":"q","entries":[1]}`,
		"missing id":             entry(`"category":"menu","name_zh":"n","name_en":"n","navigation":"bring","purpose":"p","how_to":["s"]`),
		"empty id":               entry(`"id":"  ","category":"menu","name_zh":"n","name_en":"n","navigation":"bring","purpose":"p","how_to":["s"]`),
		"bad category":           entry(`"id":"a.b","category":"dock","name_zh":"n","name_en":"n","navigation":"bring","purpose":"p","how_to":["s"]`),
		"missing name_en":        entry(`"id":"a.b","category":"menu","name_zh":"n","navigation":"bring","purpose":"p","how_to":["s"]`),
		"bad navigation":         entry(`"id":"a.b","category":"menu","name_zh":"n","name_en":"n","navigation":"auto","purpose":"p","how_to":["s"]`),
		"guide_only no reason":   entry(`"id":"a.b","category":"menu","name_zh":"n","name_en":"n","navigation":"guide_only","purpose":"p","how_to":["s"]`),
		"guide_only bad reason":  entry(`"id":"a.b","category":"menu","name_zh":"n","name_en":"n","navigation":"guide_only","guide_reason":"magic","purpose":"p","how_to":["s"]`),
		"bring has guide_reason": entry(`"id":"a.b","category":"menu","name_zh":"n","name_en":"n","navigation":"bring","guide_reason":"execute","purpose":"p","how_to":["s"]`),
		"how_to empty":           entry(`"id":"a.b","category":"menu","name_zh":"n","name_en":"n","navigation":"bring","purpose":"p","how_to":[]`),
		"how_to too long":        entry(`"id":"a.b","category":"menu","name_zh":"n","name_en":"n","navigation":"bring","purpose":"p","how_to":["1","2","3","4"]`),
		"how_to non string":      entry(`"id":"a.b","category":"menu","name_zh":"n","name_en":"n","navigation":"bring","purpose":"p","how_to":[1]`),
		"how_to null element":    entry(`"id":"a.b","category":"menu","name_zh":"n","name_en":"n","navigation":"bring","purpose":"p","how_to":[null]`),
		"how_to null field":      entry(`"id":"a.b","category":"menu","name_zh":"n","name_en":"n","navigation":"bring","purpose":"p","how_to":null`),
		"aliases null element":   entry(`"id":"a.b","category":"menu","name_zh":"n","name_en":"n","navigation":"bring","purpose":"p","how_to":["s"],"aliases":[null]`),
		"aliases null field":     entry(`"id":"a.b","category":"menu","name_zh":"n","name_en":"n","navigation":"bring","purpose":"p","how_to":["s"],"aliases":null`),
		"menu_path null elem":    entry(`"id":"a.b","category":"menu","name_zh":"n","name_en":"n","navigation":"bring","purpose":"p","how_to":["s"],"entry":{"menu_path":[null]}`),
		"entry bad menu_path":    entry(`"id":"a.b","category":"menu","name_zh":"n","name_en":"n","navigation":"bring","purpose":"p","how_to":["s"],"entry":{"menu_path":[1]}}`),
		"shortcuts missing def":  entry(`"id":"a.b","category":"menu","name_zh":"n","name_en":"n","navigation":"bring","purpose":"p","how_to":["s"],"shortcuts":{"macos":"Cmd+S"}}`),
		"timeout zero":           `{"query":"q","entries":[{"id":"a.b","category":"menu","name_zh":"n","name_en":"n","navigation":"bring","purpose":"p","how_to":["s"]}],"options":{"timeout_ms":0}}`,
		"timeout negative":       `{"query":"q","entries":[{"id":"a.b","category":"menu","name_zh":"n","name_en":"n","navigation":"bring","purpose":"p","how_to":["s"]}],"options":{"timeout_ms":-5}}`,
		"timeout string":         `{"query":"q","entries":[{"id":"a.b","category":"menu","name_zh":"n","name_en":"n","navigation":"bring","purpose":"p","how_to":["s"]}],"options":{"timeout_ms":"10"}}`,
		"options not object":     `{"query":"q","entries":[{"id":"a.b","category":"menu","name_zh":"n","name_en":"n","navigation":"bring","purpose":"p","how_to":["s"]}],"options":5}`,
	}
	for name, raw := range cases {
		if _, err := ParseFind(json.RawMessage(raw)); err == nil {
			t.Errorf("%s: expected error, got nil", name)
		}
	}
}

func TestFinderEntryMarshalOnlyWhitelistedFieldsAndOmitsEmptyOptional(t *testing.T) {
	req, err := ParseFind(json.RawMessage(`{"query":"q","entries":[{"id":"scene.new","category":"menu","name_zh":"新建场景","name_en":"New Scene","navigation":"bring","purpose":"p","how_to":["s1"],"actions":[{"type":"open_dock"}],"sources":["4.7-stable:a:1"],"verification":"source","dock_class":"SceneTreeDock","notes":"n","aliases":["别名"]}]}`))
	if err != nil {
		t.Fatalf("ParseFind must ignore non-whitelist extras via tolerant read: %v", err)
	}
	raw, err := json.Marshal(req.Entries[0])
	if err != nil {
		t.Fatalf("marshal entry: %v", err)
	}
	text := string(raw)
	for _, banned := range []string{"actions", "sources", "verification", "dock_class", "SceneTreeDock"} {
		if strings.Contains(text, banned) {
			t.Fatalf("serialized entry leaked %q: %s", banned, text)
		}
	}
	if strings.Contains(text, "guide_reason") {
		t.Fatalf("bring entry must not emit guide_reason: %s", text)
	}

	// 预算裁剪清空 aliases / notes 后重新序列化不应再出现这两个键。
	trimmed := req.Entries[0]
	trimmed.Aliases = nil
	trimmed.Notes = ""
	raw2, _ := json.Marshal(trimmed)
	if strings.Contains(string(raw2), "aliases") || strings.Contains(string(raw2), "notes") {
		t.Fatalf("trimmed entry still has aliases/notes: %s", raw2)
	}
}

func TestOutputOmitsAnchorRefOnlyWhenEmpty(t *testing.T) {
	finderOut, err := json.Marshal(Output{Kind: KindFinder, Payload: FinderPayload{Candidates: []FinderCandidate{}}})
	if err != nil {
		t.Fatal(err)
	}
	if strings.Contains(string(finderOut), "anchor_ref") {
		t.Fatalf("finder output must not carry anchor_ref: %s", finderOut)
	}
	if !strings.Contains(string(finderOut), `"candidates":[]`) {
		t.Fatalf("empty candidates must serialize as [], got: %s", finderOut)
	}

	explainOut, err := json.Marshal(Output{Kind: "explain", AnchorRef: "q-1", Payload: map[string]any{"concept": "c"}})
	if err != nil {
		t.Fatal(err)
	}
	if !strings.Contains(string(explainOut), `"anchor_ref":"q-1"`) {
		t.Fatalf("explain output must keep non-empty anchor_ref: %s", explainOut)
	}
}
