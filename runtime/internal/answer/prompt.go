// Package answer 把一次 dispatch 组装成受约束的 prompt，并把模型的原始回答解析、归一化成
// explain / steps / hint 三种受约束输出（protocol: 1）。
//
// 使用顺序：BuildPrompt(req) 生成发给会话的 prompt；收到回答文本后 ParseAnswer 按四级降级解析，
// 再用 NormalizeOutput 绑定 anchor_ref 得到 protocol.Output；若返回 ErrEmptyAnswer，调用方按 agent_failed 处理。
package answer

import (
	"bytes"
	"encoding/json"
	"fmt"
	"strings"

	"github.com/HeiyeHeiyu/koharu/runtime/internal/protocol"
)

// promptTemplate 是运行时内置的回答 prompt 模板；固定槽 {skill_slot} 由 skillSlotText 填充。
// 节拍措辞规范只进模板，不进 schema 校验。
const promptTemplate = `你在帮用户看懂 Godot 编辑器里的一处疑问。

{skill_slot}

回答节拍的写法（必须遵守）：
- 3 到 5 拍；第 1 拍点题，中间拍讲原因或机制，最后一拍给下一步。
- 每拍一句手写短注口吻的口语短句，建议不超过 40 个汉字（软上限，不硬截断）。
- 每拍最多 1 个 code_ref；不用 Markdown、列表、编号、代码块或 emoji，不加标题，不自称 AI。
- 只用下面提供的锚点、代码片段、最近动作和问题；看不到就直说看不到，不编造。
- 语言跟着问题文本走。
`

// skillSlotText 是 {skill_slot} 首版填充的两段固定文本：
// ① 五段式 JSON 合约与解析降级约定（依据 #35）；② 学习模式只读声明。
const skillSlotText = `【输出合约】
只输出一个 JSON 对象，不要代码围栏，不要在对象前后加说明。
需要展开讲时，对象带五个必填字符串字段：
"concept"（概念定位：这是什么、为什么是它）、"where"（编辑器位置：在哪个面板、点哪里）、
"how"（操作步骤或带注释的代码：怎么做）、"verify"（运行后要验证什么）、"next"（建议的下一步）；
可带 "kind"（"explain" 或 "steps"）和可选 "beats"（3 到 5 个对象，各含 "text" 与可选 "code_ref"）。
只能给简短提示时，输出 {"kind":"hint","text":"…"}。
不要输出 "anchor_ref" 或 "undoable_actions"。
解析失败或输出被截断时会降级为纯文本提示，请尽量输出完整、合法的 JSON。

【只读声明】
当前是学习模式：你只解释、只说明位置和做法，不修改任何文件、场景或设置，不执行会改动项目的操作，也不要替用户动手；只能使用本次提供的信息作答。`

// regionOnlyNote 是只有近似 region 锚点时固定加进 prompt 的注明（决议固定口径）。
const regionOnlyNote = "本次锚点是近似区域，不要编造具体节点 / 属性。"

// BuildPrompt 把一次 dispatch 组装成发给会话的受约束 prompt：
// 模板（含固定槽 {skill_slot} 与节拍措辞规范）+ 锚点 + 问题（与已有节拍）+ 上下文分块。
func BuildPrompt(req protocol.DispatchRequest) string {
	var b strings.Builder
	b.WriteString(strings.Replace(promptTemplate, "{skill_slot}", skillSlotText, 1))
	b.WriteString("\n【锚点】\n")
	b.WriteString(formatAnchor(req.Anchor))
	b.WriteString("\n\n【问题】\n")
	b.WriteString(req.Question.Text)
	if len(req.Question.Beats) > 0 {
		b.WriteString("\n\n【已有节拍】\n")
		b.WriteString(formatRawArray(req.Question.Beats))
	}
	b.WriteString("\n\n【上下文】\n")
	b.WriteString(formatContext(req.Context))
	b.WriteByte('\n')
	return b.String()
}

func formatAnchor(raw json.RawMessage) string {
	compact := compactJSON(raw)
	var fields map[string]json.RawMessage
	if err := json.Unmarshal(raw, &fields); err != nil || fields == nil {
		return compact
	}
	if isRegionOnlyAnchor(fields) {
		return compact + "\n" + regionOnlyNote
	}
	return compact
}

// isRegionOnlyAnchor 按决议口径判断：锚点里有 region 对象，且不存在其它语义锚点类型
// （scene / scene_node / resource / property / script / error）。region 本身是近似兜底锚点，
// 判定只看「是否只有 region」；confidence 缺省或标为其它值也照加不得编造的注记（保守提醒，避免编造具体节点 / 属性）。
func isRegionOnlyAnchor(fields map[string]json.RawMessage) bool {
	region, ok := fields["region"]
	if !ok || !isJSONObject(region) {
		return false
	}
	for _, key := range []string{"scene", "scene_node", "resource", "property", "script", "error"} {
		if _, ok := fields[key]; ok {
			return false
		}
	}
	return true
}

func formatRawArray(items []json.RawMessage) string {
	data, err := json.Marshal(items)
	if err != nil {
		parts := make([]string, len(items))
		for i, item := range items {
			parts[i] = compactJSON(item)
		}
		return "[" + strings.Join(parts, ",") + "]"
	}
	return string(data)
}

func formatContext(ctx protocol.Context) string {
	lines := []string{
		"编辑器版本：" + ctx.EditorVersion,
		"项目名：" + ctx.ProjectName,
	}
	names := make([]string, 0, len(ctx.RecentActions))
	for _, raw := range ctx.RecentActions {
		var action struct {
			Name string `json:"name"`
		}
		if err := json.Unmarshal(raw, &action); err == nil && action.Name != "" {
			names = append(names, action.Name)
		}
	}
	if len(names) == 0 {
		lines = append(lines, "最近动作：无")
	} else {
		lines = append(lines, "最近动作："+strings.Join(names, "、"))
	}
	if len(ctx.CodeExcerpts) == 0 {
		lines = append(lines, "代码片段：无")
		return strings.Join(lines, "\n")
	}
	lines = append(lines, "代码片段：")
	for i, excerpt := range ctx.CodeExcerpts {
		if i > 0 {
			lines = append(lines, "")
		}
		lines = append(lines, fmt.Sprintf("%s（从第 %d 行起）", excerpt.File, excerpt.FirstLine))
		lines = append(lines, excerpt.Lines...)
	}
	return strings.Join(lines, "\n")
}

func compactJSON(raw json.RawMessage) string {
	var buf bytes.Buffer
	if err := json.Compact(&buf, raw); err != nil {
		return strings.TrimSpace(string(raw))
	}
	return buf.String()
}

func isJSONObject(raw json.RawMessage) bool {
	trimmed := bytes.TrimSpace(raw)
	return len(trimmed) > 0 && trimmed[0] == '{' && json.Valid(trimmed)
}
