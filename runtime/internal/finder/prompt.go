// Package finder 把一次找功能请求（query + 全量目录 grounding）组装成受约束 prompt，
// 并把模型回答解析、归一化成 output.kind = "finder" 的候选载荷（protocol: 1 可选能力）。
package finder

import (
	"bytes"
	"encoding/json"
	"strings"
	"unicode/utf8"

	"github.com/HeiyeHeiyu/koharu/runtime/internal/protocol"
)

const (
	// promptTokenBudget 是 grounding 摘要的 token 预算上限：ceil(UTF-8 字节 / 3) ≤ 4500。
	promptTokenBudget = 4500
	// maxGroundingBytes 是与 promptTokenBudget 等价的字节上限（ceil(n/3) ≤ 4500 ⟺ n ≤ 13500）。
	maxGroundingBytes = promptTokenBudget * 3
)

// findPromptTemplate 是运行时固定 prompt 模板（约束来自 #72 / #70 与票面）：
// 只答编辑器功能；catalog id 取自摘要；model 不写 id；不确定直说；不编版本差异与菜单路径；
// 候选 ≤ 5 条；每条 source / reason / explain 五块；只读姿态。
const findPromptTemplate = `你在帮用户找 Godot 编辑器里的功能界面。

【找功能规则（必须全部遵守）】
- 只答 Godot 编辑器功能相关；与编辑器功能无关或找不到合适功能时，返回空数组 candidates，不硬凑。
- source 只能是 "catalog" 或 "model"：
  · 推荐下面功能目录摘要里已有的功能时用 "catalog"，且 id 必须原样取自摘要中的 id 字段，绝不编造 id；
  · 摘要里没有、但凭你的编辑器知识确定存在的编辑器功能用 "model"，绝对不要写 id 字段（目录外候选不得写 id）。
- 没有把握的候选把 uncertain 设为 true（有把握可省略），并在 reason 或 explain 文案里直接写明「不确定」，不要含糊装确定。
- 不要编造版本差异、菜单路径、面板名或快捷键；目录摘要里没写的入口细节不要硬写。
- 候选最多 5 条，按与用户描述的相关度从高到低排序；用户描述原文没有截断，请完整理解。
- 每条候选必须包含：
  · source（"catalog" 或 "model"）；
  · name_zh、name_en（候选中文名与英文名）；
  · reason（为什么推荐它，一句话口语短句）；
  · explain 对象，含五个字符串字段：what（这是什么）、when（什么时候用）、entry（从哪里打开/入口位置）、how（怎么用）、cautions（注意点或版本提醒）；
  · 可选 uncertain（布尔值）。
- 只输出一个 JSON 对象，不要代码围栏、不要 Markdown、不要在 JSON 前后加任何解释文字。
- 形状：{"candidates":[{"source":"catalog","id":"摘要中的id","name_zh":"…","name_en":"…","reason":"…","explain":{"what":"…","when":"…","entry":"…","how":"…","cautions":"…"},"uncertain":false}]}；无匹配时输出 {"candidates":[]}。
- 只读声明：你只负责找功能与讲解位置，不修改任何文件、场景或设置，不执行任何操作。`

// BuildPrompt 组装发给 opencode 会话（经桥 ask，agent 固定 plan）的找功能 prompt。
// 目录摘要只由 FinderEntry 白名单结构序列化（actions / 内部 dock 类名 / sources / verification 永不进入）；
// 摘要在预算 ceil(UTF-8 字节 / 3) ≤ 4500 内按 aliases → notes → how_to 首句 → purpose 截断裁剪，绝不丢条目；
// query 原文附在末尾，永不截断。
func BuildPrompt(req protocol.FindRequest) string {
	grounding := marshalGrounding(fitGroundingBudget(req.Entries))
	var b strings.Builder
	b.WriteString(findPromptTemplate)
	b.WriteString("\n\n【功能目录摘要（JSON）】\n")
	b.Write(grounding)
	b.WriteString("\n\n【用户想找的功能】\n")
	b.WriteString(req.Query)
	b.WriteByte('\n')
	return b.String()
}

// fitGroundingBudget 在「绝不丢条目、不改条目顺序」前提下逐级裁剪 grounding 到字节预算内。
func fitGroundingBudget(entries []protocol.FinderEntry) []protocol.FinderEntry {
	base := cloneEntries(entries)
	if withinBudget(base) {
		return base
	}

	noAliases := cloneEntries(base)
	for i := range noAliases {
		noAliases[i].Aliases = nil
	}
	if withinBudget(noAliases) {
		return noAliases
	}

	noNotes := cloneEntries(noAliases)
	for i := range noNotes {
		noNotes[i].Notes = ""
	}
	if withinBudget(noNotes) {
		return noNotes
	}

	shortHowTo := cloneEntries(noNotes)
	for i := range shortHowTo {
		shortHowTo[i].HowTo = []string{firstSentence(shortHowTo[i].HowTo)}
	}
	if withinBudget(shortHowTo) {
		return shortHowTo
	}

	// purpose 截断：用二分找「每条 purpose 最多保留 K 个 rune」的最大可行 K；
	// 若 K=0（purpose 全空串）仍超预算，保留 K=0 的结果——固定字段再超也不丢条目。
	maxRunes := 0
	for _, e := range shortHowTo {
		if n := utf8.RuneCountInString(e.Purpose); n > maxRunes {
			maxRunes = n
		}
	}
	best := 0
	lo, hi := 0, maxRunes
	for lo <= hi {
		mid := (lo + hi) / 2
		if withinBudget(truncatePurposes(shortHowTo, mid)) {
			best = mid
			lo = mid + 1
		} else {
			hi = mid - 1
		}
	}
	return truncatePurposes(shortHowTo, best)
}

func cloneEntries(entries []protocol.FinderEntry) []protocol.FinderEntry {
	out := make([]protocol.FinderEntry, len(entries))
	copy(out, entries)
	return out
}

func truncatePurposes(entries []protocol.FinderEntry, maxRunes int) []protocol.FinderEntry {
	out := cloneEntries(entries)
	for i := range out {
		runes := []rune(out[i].Purpose)
		if len(runes) > maxRunes {
			out[i].Purpose = string(runes[:maxRunes])
		}
	}
	return out
}

func firstSentence(steps []string) string {
	if len(steps) == 0 {
		return ""
	}
	s := steps[0]
	if idx := strings.IndexAny(s, "。！？!?\n"); idx >= 0 {
		_, width := utf8.DecodeRuneInString(s[idx:])
		return s[:idx+width]
	}
	return s
}

func withinBudget(entries []protocol.FinderEntry) bool {
	return len(marshalGrounding(entries)) <= maxGroundingBytes
}

// marshalGrounding 关闭 HTML 转义（不把 '>' '<' '&' 编成 6 字节 \u00XX），
// 保证预算量的是真实 UTF-8 字节数，同时 prompt 里的菜单路径如 Scene > New Scene 原样可读。
func marshalGrounding(entries []protocol.FinderEntry) []byte {
	var buf bytes.Buffer
	enc := json.NewEncoder(&buf)
	enc.SetEscapeHTML(false)
	if err := enc.Encode(entries); err != nil {
		// FinderEntry 只含 string / []string / 嵌套 string 字段，正常不会 encode 失败。
		return []byte("[]")
	}
	return bytes.TrimRight(buf.Bytes(), "\n")
}
