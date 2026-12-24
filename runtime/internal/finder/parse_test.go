package finder

import (
	"encoding/json"
	"errors"
	"strings"
	"testing"

	"github.com/HeiyeHeiyu/koharu/runtime/internal/protocol"
)

func sampleEntries() []protocol.FinderEntry {
	return []protocol.FinderEntry{
		{ID: "scene.new", NameZH: "新建场景", NameEN: "New Scene"},
		{ID: "dock.inspector", NameZH: "检查器", NameEN: "Inspector"},
	}
}

func TestParseCandidatesNormalizesCatalogModelExplainAndUncertain(t *testing.T) {
	raw := `{
	  "extra_top": "ignored",
	  "candidates": [
	    {
	      "source": "catalog",
	      "id": "scene.new",
	      "name_zh": "模型写错的中文名",
	      "name_en": "Wrong English Name",
	      "reason": "能新建场景",
	      "explain": {"what": "新建空场景", "when": "开新项目", "entry": "Scene 菜单", "how": "点一下", "cautions": "会换页签", "extra_block": "drop me"},
	      "uncertain": true,
	      "unknown_field": 1
	    },
	    {
	      "source": "model",
	      "id": "should.be.removed",
	      "name_zh": "节点属性面板",
	      "name_en": "Node Inspector Custom",
	      "reason": "目录外补充",
	      "explain": {"what": 123, "when": null, "entry": "某处"},
	      "uncertain": "yes"
	    },
	    {
	      "source": "catalog",
	      "id": "dock.inspector",
	      "name_zh": "错误名",
	      "name_en": "Wrong",
	      "reason": "看属性",
	      "explain": "not an object"
	    }
	  ]
	}`
	out, stats, err := ParseCandidates(raw, sampleEntries())
	if err != nil {
		t.Fatalf("ParseCandidates: %v", err)
	}
	if len(out.Candidates) != 3 {
		t.Fatalf("candidates len = %d, want 3", len(out.Candidates))
	}
	c0 := out.Candidates[0]
	if c0.Source != "catalog" || c0.ID != "scene.new" || c0.NameZH != "新建场景" || c0.NameEN != "New Scene" {
		t.Errorf("catalog candidate must override name from entry and keep id: %+v", c0)
	}
	if !c0.Uncertain || c0.Explain.What != "新建空场景" || c0.Explain.Cautions != "会换页签" || c0.Reason != "能新建场景" {
		t.Errorf("catalog candidate fields wrong: %+v", c0)
	}
	c1 := out.Candidates[1]
	if c1.Source != "model" || c1.ID != "" {
		t.Errorf("model candidate must clear id: %+v", c1)
	}
	if c1.Explain.What != "" || c1.Explain.When != "" || c1.Explain.Entry != "某处" || c1.Explain.How != "" || c1.Explain.Cautions != "" {
		t.Errorf("model explain normalization wrong: %+v", c1.Explain)
	}
	if c1.Uncertain {
		t.Errorf("non-bool uncertain must default to false: %+v", c1)
	}
	c2 := out.Candidates[2]
	if c2.ID != "dock.inspector" || c2.NameZH != "检查器" || c2.NameEN != "Inspector" || c2.Explain != (protocol.FinderExplain{}) || c2.Uncertain {
		t.Errorf("third candidate normalization wrong: %+v", c2)
	}

	// JSON 线上形状：model 候选不带 id 键；explain 五键齐全；uncertain 是布尔；无 anchor_ref。
	data, err := json.Marshal(protocol.Output{Kind: protocol.KindFinder, Payload: out})
	if err != nil {
		t.Fatal(err)
	}
	text := string(data)
	if strings.Contains(text, "should.be.removed") || strings.Contains(text, "extra_block") {
		t.Fatalf("leaked unwanted content: %s", text)
	}
	if strings.Contains(text, "anchor_ref") {
		t.Fatalf("finder result must not contain anchor_ref: %s", text)
	}
	var decoded struct {
		Payload struct {
			Candidates []map[string]any `json:"candidates"`
		} `json:"payload"`
	}
	if err := json.Unmarshal(data, &decoded); err != nil {
		t.Fatal(err)
	}
	cs := decoded.Payload.Candidates
	if _, has := cs[0]["id"]; !has {
		t.Error("catalog candidate JSON missing id")
	}
	if _, has := cs[1]["id"]; has {
		t.Error("model candidate JSON must not have id key")
	}
	for i, c := range cs {
		exp, ok := c["explain"].(map[string]any)
		if !ok || len(exp) != 5 {
			t.Errorf("candidate %d explain must have exactly 5 keys: %v", i, exp)
		}
		if v, has := c["uncertain"]; has {
			if _, ok := v.(bool); !ok {
				t.Errorf("candidate %d uncertain present but not JSON boolean: %v", i, v)
			}
		}
	}
	// uncertain=false 是缺省值，按「缺省可选字段不写」省略；uncertain=true 显式输出。
	if _, has := cs[1]["uncertain"]; has {
		t.Errorf("model candidate with default uncertain=false must omit uncertain: %v", cs[1])
	}
	if cs[0]["uncertain"] != true {
		t.Errorf("candidate 0 uncertain=true must be emitted: %v", cs[0])
	}
	if _, has := cs[2]["uncertain"]; has {
		t.Errorf("candidate 2 missing uncertain in input must omit uncertain on output: %v", cs[2])
	}
	if stats.Candidates != 3 || stats.Catalog != 2 || stats.Model != 1 || stats.Dropped != 0 {
		t.Errorf("stats mismatch: %+v", stats)
	}
}

func TestParseCandidatesDropsInvalidCatalogIDsThenTruncatesToFive(t *testing.T) {
	// 3 条无效 catalog 混在最前面，后面 7 条合法（catalog + model 混合）：
	// 必须先丢弃无效 catalog，再从剩余合法候选里按原顺序取前 5 条。
	items := []string{
		`{"source":"catalog","id":"no.such.id","name_zh":"坏1","name_en":"bad1"}`,
		`{"source":"catalog","id":"","name_zh":"空id","name_en":"empty"}`,
		`{"source":"catalog","name_zh":"缺id","name_en":"noid"}`,
		`{"source":"weird","id":"scene.new","name_zh":"坏source","name_en":"x"}`,
		`"just a string item"`,
	}
	for i := 0; i < 7; i++ {
		if i%2 == 0 {
			items = append(items, `{"source":"catalog","id":"scene.new","name_zh":"n","name_en":"e","reason":"r`+string(rune('0'+i))+`"}`)
		} else {
			items = append(items, `{"source":"model","name_zh":"模型候选`+string(rune('0'+i))+`","name_en":"M","reason":"r"}`)
		}
	}
	payload := `{"candidates":[` + strings.Join(items, ",") + `]}`
	out, stats, err := ParseCandidates(payload, sampleEntries())
	if err != nil {
		t.Fatalf("ParseCandidates: %v", err)
	}
	if len(out.Candidates) != 5 {
		t.Fatalf("want 5 candidates after filtering, got %d", len(out.Candidates))
	}
	// 合法序列顺序为：c0(catalog) c1(model) c2(catalog) c3(model) c4(catalog) c5(model) c6(catalog) -> 前 5 是 c0..c4
	wantSources := []string{"catalog", "model", "catalog", "model", "catalog"}
	for i, c := range out.Candidates {
		if c.Source != wantSources[i] {
			t.Fatalf("candidate %d source = %s, want %s", i, c.Source, wantSources[i])
		}
		if c.Source == "catalog" && c.ID != "scene.new" {
			t.Fatalf("candidate %d catalog id = %q", i, c.ID)
		}
	}
	if stats.Dropped != 5 || stats.Candidates != 5 || stats.Catalog != 3 || stats.Model != 2 {
		t.Errorf("stats after drop+truncate mismatch: %+v", stats)
	}
}

func TestParseCandidatesEmptyArrayIsValidAndWrappedTextAccepted(t *testing.T) {
	out, stats, err := ParseCandidates(`{"candidates":[]}`, sampleEntries())
	if err != nil {
		t.Fatalf("empty candidates array must be valid: %v", err)
	}
	if out.Candidates == nil || len(out.Candidates) != 0 || stats.Candidates != 0 {
		t.Fatalf("empty candidates must be non-nil empty slice: %+v stats=%+v", out.Candidates, stats)
	}
	data, _ := json.Marshal(out)
	if string(data) != `{"candidates":[]}` {
		t.Fatalf("empty candidates JSON = %s, want {\"candidates\":[]}", string(data))
	}

	// 宽容处理代码围栏或前后带一句话说明的单个 JSON 对象；解析仍失败才 agent_failed。
	fenced := "好的，结果如下：\n```json\n{\"candidates\":[{\"source\":\"model\",\"name_zh\":\"视图菜单\",\"name_en\":\"View\",\"reason\":\"r\",\"explain\":{\"what\":\"w\",\"when\":\"t\",\"entry\":\"e\",\"how\":\"h\",\"cautions\":\"c\"}}]}\n```\n"
	out2, _, err := ParseCandidates(fenced, sampleEntries())
	if err != nil || len(out2.Candidates) != 1 || out2.Candidates[0].NameZH != "视图菜单" {
		t.Fatalf("fenced/prose-wrapped JSON should parse: out=%+v err=%v", out2, err)
	}
}

func TestParseCandidatesEmptyOrUnparseableReturnsErrInvalidAnswer(t *testing.T) {
	cases := map[string]string{
		"empty":            "",
		"whitespace only":  "  \n\t ",
		"plain prose":      "你可以去顶部菜单找一下，我这边给不出 JSON。",
		"broken json":      `{"candidates":[{"source":"catalog"`,
		"bare array":       `[]`,
		"json null":        `null`,
		"json string":      `"hello"`,
		"missing key":      `{}`,
		"candidates null":  `{"candidates":null}`,
		"candidates obj":   `{"candidates":{}}`,
		"candidates str":   `{"candidates":"none"}`,
		"multiple objects": `{"candidates":[]} {"candidates":[]}`,
	}
	for name, raw := range cases {
		_, _, err := ParseCandidates(raw, sampleEntries())
		if !errors.Is(err, ErrInvalidAnswer) {
			t.Errorf("%s: want ErrInvalidAnswer, got %v", name, err)
		}
	}
}
