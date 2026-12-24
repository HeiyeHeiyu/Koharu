package finder

import (
	"encoding/json"
	"fmt"
	"os"
	"strings"
	"testing"

	"github.com/HeiyeHeiyu/koharu/runtime/internal/protocol"
)

const (
	groundingHeader = "【功能目录摘要（JSON）】\n"
	queryHeader     = "【用户想找的功能】\n"
)

func buildFindRequestFromCatalog(t *testing.T, mutate func(raw []map[string]any) string) (protocol.FindRequest, string) {
	t.Helper()
	data, err := os.ReadFile("../../../addons/koharu/content/finder_catalog.json")
	if err != nil {
		t.Fatalf("read catalog: %v", err)
	}
	var catalog struct {
		Entries []map[string]any `json:"entries"`
	}
	if err := json.Unmarshal(data, &catalog); err != nil {
		t.Fatalf("parse catalog: %v", err)
	}
	rawQuery := mutate(catalog.Entries)
	payload, err := json.Marshal(map[string]any{"query": rawQuery, "entries": catalog.Entries})
	if err != nil {
		t.Fatal(err)
	}
	req, err := protocol.ParseFind(payload)
	if err != nil {
		t.Fatalf("ParseFind on real catalog: %v", err)
	}
	return req, rawQuery
}

func extractBlocks(t *testing.T, prompt string) (string, []map[string]any, string) {
	t.Helper()
	gStart := strings.Index(prompt, groundingHeader)
	if gStart < 0 {
		t.Fatalf("prompt missing grounding header: %s", prompt[:min(200, len(prompt))])
	}
	rest := prompt[gStart+len(groundingHeader):]
	qIdx := strings.Index(rest, queryHeader)
	if qIdx < 0 {
		t.Fatal("prompt missing query header")
	}
	groundingJSON := strings.TrimSpace(rest[:qIdx])
	var entries []map[string]any
	if err := json.Unmarshal([]byte(groundingJSON), &entries); err != nil {
		t.Fatalf("grounding is not JSON array: %v\n%s", err, groundingJSON[:min(300, len(groundingJSON))])
	}
	queryPart := rest[qIdx+len(queryHeader):]
	return groundingJSON, entries, strings.TrimSuffix(queryPart, "\n")
}

func TestBuildPromptIncludesConstraintsAndUntruncatedQuery(t *testing.T) {
	longQuery := strings.Repeat("我想找那个不知道叫啥的节点属性面板？", 300) + "尾部暗号XYZ"
	req, _ := buildFindRequestFromCatalog(t, func(entries []map[string]any) string {
		// 往原始目录条目塞禁发字段与内部 dock 类名，确认 prompt 只发白名单字段。
		for _, e := range entries {
			e["actions"] = []map[string]any{{"type": "open_dock", "dock_class": "SceneTreeDockSecret"}}
			e["sources"] = []string{"4.7-stable:editor/secret_source.cpp:1"}
			e["verification"] = "source"
			e["dock_class"] = "SecretDockClassName"
			e["custom_unknown"] = "unknown-marker-xyz"
		}
		return longQuery
	})

	prompt := BuildPrompt(req)
	if !strings.Contains(prompt, longQuery) {
		t.Fatal("prompt must contain the exact untruncated query")
	}
	groundingJSON, entries, queryInBlock := extractBlocks(t, prompt)
	if queryInBlock != longQuery {
		t.Fatal("query section changed the query text")
	}
	for _, forbidden := range []string{"actions", "sources", "verification", "SceneTreeDockSecret", "SecretDockClassName", "dock_class", "unknown-marker-xyz", "custom_unknown"} {
		if strings.Contains(groundingJSON, forbidden) {
			t.Fatalf("grounding JSON leaked forbidden marker %q", forbidden)
		}
	}
	if len(entries) != 37 {
		t.Fatalf("entries count = %d, want 37", len(entries))
	}

	// 固定约束要点：只答编辑器功能、catalog id 取自摘要、model 不写 id、不确定直说、
	// 不编版本差异与菜单路径、最多 5 条、source/reason/explain 五块、只读。
	if strings.Contains(groundingJSON, `\u003e`) {
		t.Fatal("grounding JSON must not HTML-escape '>' into \\u003e")
	}
	if !strings.Contains(groundingJSON, "Scene > New Scene") {
		t.Error("grounding JSON should contain literal menu path 'Scene > New Scene'")
	}
	for _, want := range []string{
		"Godot 编辑器功能", `"candidates"`, "catalog", "model", "id", "uncertain",
		"「不确定」", "版本差异", "菜单路径", "5", "source", "reason", "explain",
		"what", "when", "entry", "how", "cautions", "guide_reason", "navigation",
	} {
		if !strings.Contains(prompt, want) {
			t.Errorf("prompt template missing constraint marker %q", want)
		}
	}
}

func TestBuildPromptBudgetKeepsFullFieldsWhenAlreadyUnderBudget(t *testing.T) {
	req := protocol.FindRequest{
		Query: "小测试",
		Entries: []protocol.FinderEntry{{
			ID: "a.b", Category: "menu", NameZH: "甲", NameEN: "A",
			Navigation: "bring", Purpose: "短用途", HowTo: []string{"第一步做甲。", "第二步做乙。"},
			Notes: "短备注", Aliases: []string{"别名甲"},
		}},
	}
	_, entries, _ := extractBlocks(t, BuildPrompt(req))
	if len(entries) != 1 {
		t.Fatalf("entries = %d, want 1", len(entries))
	}
	e := entries[0]
	if _, ok := e["aliases"]; !ok {
		t.Errorf("under-budget entry should keep aliases: %v", e)
	}
	if _, ok := e["notes"]; !ok {
		t.Errorf("under-budget entry should keep notes: %v", e)
	}
	howTo := e["how_to"].([]any)
	if len(howTo) != 2 {
		t.Errorf("under-budget how_to must not be cut: %v", howTo)
	}
}

func TestBuildPromptBudgetTrimmingOrderAndNeverDropsEntries(t *testing.T) {
	// 构造可精确控制字段大小的 30 条目录，让裁剪逐级触发。
	makeReq := func(aliasN, noteN, howN, purposeN int) protocol.FindRequest {
		entries := make([]protocol.FinderEntry, 0, 30)
		for i := 0; i < 30; i++ {
			purposeRunes := []rune(strings.Repeat("用", purposeN))
			entries = append(entries, protocol.FinderEntry{
				ID:         fmt.Sprintf("cat.entry_%d", i),
				Category:   "menu",
				NameZH:     fmt.Sprintf("功能%d", i),
				NameEN:     fmt.Sprintf("Feature %d", i),
				Navigation: "bring",
				Purpose:    string(purposeRunes),
				HowTo: []string{
					strings.Repeat("甲", howN) + "。第二句不要。" + strings.Repeat("丙", howN) + "。",
					"第二步保留项。" + strings.Repeat("乙", howN),
				},
				Notes:   strings.Repeat("备", noteN),
				Aliases: []string{strings.Repeat("别", aliasN), "alias_b"},
			})
		}
		return protocol.FindRequest{Query: "预算测试", Entries: entries}
	}

	assertBudget := func(label string, entries []map[string]any, groundingJSON string) {
		t.Helper()
		if len(entries) != 30 {
			t.Fatalf("%s: entries dropped! got %d, want 30", label, len(entries))
		}
		tokens := (len([]byte(groundingJSON)) + 2) / 3
		if tokens > 4500 {
			t.Fatalf("%s: token budget exceeded: ceil(bytes/3)=%d bytes=%d", label, tokens, len(groundingJSON))
		}
	}

	// 1) aliases 档：总长略超预算，去 aliases 即可达标；notes 与完整 how_to 保留。
	p1, e1, _ := extractBlocks(t, BuildPrompt(makeReq(8, 8, 20, 15)))
	assertBudget("stage aliases", e1, p1)
	if _, has := e1[0]["aliases"]; has {
		t.Fatalf("stage aliases: aliases should be removed")
	}
	if _, has := e1[0]["notes"]; !has {
		t.Errorf("stage aliases: notes must still be present (removed too early)")
	}

	// 2) notes 档：去 aliases 后仍超，继续去 notes；how_to 仍保留多条。
	p2, e2, _ := extractBlocks(t, BuildPrompt(makeReq(10, 15, 20, 20)))
	assertBudget("stage notes", e2, p2)
	if _, has := e2[0]["aliases"]; has {
		t.Fatal("stage notes: aliases should be removed before notes")
	}
	if _, has := e2[0]["notes"]; has {
		t.Fatal("stage notes: notes should be removed")
	}
	if how := e2[0]["how_to"].([]any); len(how) != 2 {
		t.Errorf("stage notes: how_to should still be full: %v", how)
	}

	// 3) how_to 首句档：继续超，how_to 截到首句（含句号、只留第 1 条）。
	p3, e3, _ := extractBlocks(t, BuildPrompt(makeReq(14, 30, 30, 25)))
	assertBudget("stage how_to", e3, p3)
	how3 := e3[0]["how_to"].([]any)
	wantFirst := strings.Repeat("甲", 30) + "。"
	if len(how3) != 1 || how3[0].(string) != wantFirst {
		t.Fatalf("stage how_to: want [%q], got %v", wantFirst, how3)
	}

	// 4) purpose 截断档：前三级都去掉后仍超，purpose 被截短但字段保留、id 一个不丢。
	p4, e4, _ := extractBlocks(t, BuildPrompt(makeReq(20, 40, 60, 50)))
	assertBudget("stage purpose", e4, p4)
	gotPurpose := e4[0]["purpose"].(string)
	if len([]rune(gotPurpose)) >= 50 || gotPurpose == "" {
		t.Errorf("stage purpose: purpose should be non-empty shortened prefix (<50 runes), got len=%d", len([]rune(gotPurpose)))
	}
	if strings.TrimRight(gotPurpose, "用") != "" {
		t.Errorf("stage purpose: purpose must be original prefix without ellipsis, got %q", gotPurpose)
	}
	for i, e := range e4 {
		wantID := fmt.Sprintf("cat.entry_%d", i)
		if e["id"] != wantID {
			t.Fatalf("entry order/id changed at %d: got %v want %s", i, e["id"], wantID)
		}
	}

	// 5) 极端超预算（purpose 之外的固定字段也已超预算）：宁可超预算也绝不丢条目。
	_, e5, _ := extractBlocks(t, BuildPrompt(makeReq(30, 60, 120, 200)))
	if len(e5) != 30 {
		t.Fatalf("extreme case must still keep all entries, got %d", len(e5))
	}
}

func TestBuildPromptBudgetMeasuresRealUTF8BytesNotHTMLEscaped(t *testing.T) {
	// 构造大量含 '>' 的路径：若用默认 json.Marshal 转义成 \u003e，JSON 字节数会虚高 5 倍/字符而触发误裁剪。
	// 真实 UTF-8 下这里总量 < 13500 字节，应完整保留 aliases / notes / 原始 purpose 不做任何裁剪。
	entries := make([]protocol.FinderEntry, 0, 25)
	for i := 0; i < 25; i++ {
		entries = append(entries, protocol.FinderEntry{
			ID: fmt.Sprintf("gt.entry_%d", i), Category: "menu", NameZH: "菜单", NameEN: "Menu",
			Navigation: "bring", Purpose: "用于 " + strings.Repeat("A > ", 10) + "路径",
			HowTo: []string{"点击 Menu > Sub > Item 完成操作。"},
			Notes: "保留备注", Aliases: []string{"菜单别名"},
		})
	}
	groundingJSON, out, _ := extractBlocks(t, BuildPrompt(protocol.FindRequest{Query: ">", Entries: entries}))
	if strings.Contains(groundingJSON, `\u003e`) {
		t.Fatal("escaped \\u003e found in grounding JSON")
	}
	if len(out) != 25 || out[0]["aliases"] == nil || out[0]["notes"] == nil {
		t.Fatalf("HTML-escape inflation must not cause premature trimming: %+v", out[0])
	}
	if tokens := (len([]byte(groundingJSON)) + 2) / 3; tokens > 4500 {
		t.Fatalf("budget exceeded: %d tokens (%d bytes)", tokens, len(groundingJSON))
	}
}

func TestBuildPromptRealCatalogFitsBudgetWithoutLosingAnyEntry(t *testing.T) {
	req, rawQuery := buildFindRequestFromCatalog(t, func(entries []map[string]any) string {
		return "我想在编辑器里调节点碰撞形状，顺便看看怎么打开项目设置里的物理层"
	})
	prompt := BuildPrompt(req)
	groundingJSON, entries, q := extractBlocks(t, prompt)
	if q != rawQuery {
		t.Fatal("real catalog query changed")
	}
	tokens := (len([]byte(groundingJSON)) + 2) / 3
	if tokens > 4500 {
		t.Fatalf("real catalog grounding budget = %d tokens (%d bytes), want <= 4500", tokens, len(groundingJSON))
	}
	if len(entries) != 37 {
		t.Fatalf("real catalog entries = %d, want 37", len(entries))
	}
	seen := map[string]bool{}
	for _, e := range entries {
		seen[e["id"].(string)] = true
	}
	for _, orig := range req.Entries {
		if !seen[orig.ID] {
			t.Fatalf("real catalog entry %s lost from prompt grounding", orig.ID)
		}
	}
}
