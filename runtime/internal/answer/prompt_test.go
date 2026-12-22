package answer

import (
	"encoding/json"
	"strings"
	"testing"

	"github.com/HeiyeHeiyu/koharu/runtime/internal/protocol"
)

func promptTestDispatch() protocol.DispatchRequest {
	return protocol.DispatchRequest{
		AnchorRef: "q-secret-ref",
		Anchor:    json.RawMessage(`{"editor":"godot","script":{"file":"res://player.gd","line":12}}`),
		Question:  protocol.Question{Text: "这里为什么是灰的？"},
		Context: protocol.Context{
			EditorVersion: "4.7",
			ProjectName:   "Koharu",
			RecentActions: []json.RawMessage{
				json.RawMessage(`{"name":"移动"}`),
				json.RawMessage(`{"name":"重命名"}`),
			},
			CodeExcerpts: []protocol.CodeExcerpt{{
				File:      "res://player.gd",
				FirstLine: 10,
				Lines:     []string{"10: var speed = 0.0", "11: speed = 1.0"},
			}},
		},
	}
}

func TestBuildPromptFillsSkillSlotAndBeatWordingRules(t *testing.T) {
	prompt := BuildPrompt(promptTestDispatch())

	if strings.Contains(prompt, "{skill_slot}") {
		t.Fatal("prompt still contains the unfilled {skill_slot} placeholder")
	}
	required := []string{
		// {skill_slot} 段落 ①：五段式 JSON 合约与解析降级约定。
		`"concept"`, `"where"`, `"how"`, `"verify"`, `"next"`,
		`"kind"`, `"explain"`, `"steps"`, `"hint"`, `"beats"`, `"code_ref"`,
		"降级", "JSON",
		// {skill_slot} 段落 ②：学习模式只读声明。
		"学习模式", "只读", "不修改",
		// 节拍措辞规范（Q4 五条）。
		"3 到 5 拍", "第 1 拍点题", "中间拍讲原因", "最后一拍给下一步",
		"40 个汉字", "软上限", "每拍最多 1 个 code_ref",
		"Markdown", "列表", "编号", "代码块", "emoji", "标题", "不自称 AI",
		"看不到就直说", "不编造", "语言跟着问题文本走",
		// 锚点 / 问题 / 上下文分块。
		`"editor":"godot"`, "res://player.gd", "这里为什么是灰的？",
		"4.7", "Koharu", "移动", "重命名", "10: var speed = 0.0", "11: speed = 1.0",
	}
	for _, want := range required {
		if !strings.Contains(prompt, want) {
			t.Errorf("prompt is missing %q", want)
		}
	}
	if strings.Contains(prompt, "q-secret-ref") {
		t.Error("prompt must not send the internal anchor_ref to the model")
	}
}

func TestBuildPromptRegionOnlyAnchorNote(t *testing.T) {
	cases := []struct {
		name   string
		anchor string
		want   bool
	}{
		{"approximate region only", `{"editor":"godot","confidence":"approximate","region":{"name":"inspector","control_class":"EditorInspector"}}`, true},
		{"region only without confidence", `{"editor":"godot","region":{"name":"scene_tree"}}`, true},
		{"region only marked exact still warns", `{"editor":"godot","confidence":"exact","region":{"name":"script_editor"}}`, true},
		{"region plus script", `{"editor":"godot","confidence":"approximate","region":{"name":"script_editor"},"script":{"file":"res://a.gd","line":3}}`, false},
		{"script only", `{"editor":"godot","script":{"file":"res://a.gd","line":3}}`, false},
		{"scene only", `{"editor":"godot","scene":{"path":"res://main.tscn"}}`, false},
		{"region not an object", `{"editor":"godot","region":null}`, false},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			req := promptTestDispatch()
			req.Anchor = json.RawMessage(tc.anchor)
			prompt := BuildPrompt(req)
			got := strings.Contains(prompt, regionOnlyNote)
			if got != tc.want {
				t.Errorf("region note present = %v, want %v", got, tc.want)
			}
			if tc.want && !strings.Contains(prompt, "不要编造") {
				t.Error("region note must forbid fabrication")
			}
		})
	}
}

func TestBuildPromptIncludesExistingBeatsAndEmptyContext(t *testing.T) {
	req := protocol.DispatchRequest{
		AnchorRef: "q-2",
		Anchor:    json.RawMessage(`{"editor":"godot"}`),
		Question: protocol.Question{
			Text:  "这个报错怎么改？",
			Beats: []json.RawMessage{json.RawMessage(`{"id":"b1","text":"先看报错行"}`)},
		},
		Context: protocol.Context{EditorVersion: "4.7", ProjectName: "Koharu"},
	}
	prompt := BuildPrompt(req)
	for _, want := range []string{"【已有节拍】", `{"id":"b1","text":"先看报错行"}`, "最近动作：无", "代码片段：无"} {
		if !strings.Contains(prompt, want) {
			t.Errorf("prompt is missing %q", want)
		}
	}

	req.Question.Beats = nil
	withoutBeats := BuildPrompt(req)
	if strings.Contains(withoutBeats, "【已有节拍】") {
		t.Error("prompt must omit the beats block when dispatch carries no question beats")
	}
}
