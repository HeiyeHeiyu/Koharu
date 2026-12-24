package answer

import (
	"encoding/json"
	"errors"
	"fmt"
	"strings"
	"unicode/utf8"

	"github.com/HeiyeHeiyu/koharu/runtime/internal/logging"
)

// Layer 记录回答最终落到的解析层（只用于诊断日志）：五段全空的空答案在解析阶段归入 hint。
type Layer string

const (
	// LayerStrictJSON：整段回答就是合法 JSON。
	LayerStrictJSON Layer = "strict_json"
	// LayerExtractedJSON：从回答正文里提取到唯一 JSON 对象。
	LayerExtractedJSON Layer = "extracted_json"
	// LayerMarkdown：按 Markdown 五段识别。
	LayerMarkdown Layer = "markdown"
	// LayerHint：降级为纯文本提示。
	LayerHint Layer = "hint"
)

// 回答种类（与 protocol.$defs/output.kind 一致）。
const (
	kindExplain = "explain"
	kindSteps   = "steps"
	kindHint    = "hint"
)

// ErrEmptyAnswer 表示回答没有任何可展示文本（空文本、五段全空或 hint 文本为空）；
// 调用方（桥 adapter）按 agent_failed 处理，不发空白回答。
var ErrEmptyAnswer = errors.New("answer: no displayable text")

// 回答节拍数量上下限（对应 protocol.$defs/answer_payload.beats 的 minItems / maxItems）。
const (
	minAnswerBeats = 3
	maxAnswerBeats = 5
)

// answerFieldOrder 是五段式字段的唯一顺序（concept → where → how → verify → next），
// 同时用于 JSON 字段校验、Markdown 五段顺序与兜底节拍。
var answerFieldOrder = []string{"concept", "where", "how", "verify", "next"}

// beat 是回答节拍（与 protocol.$defs/beat 一致；回答节拍永不带 focus）。
type beat struct {
	ID      string `json:"id"`
	Text    string `json:"text"`
	CodeRef string `json:"code_ref,omitempty"`
}

// answerPayload 是 explain / steps 的 payload（与 protocol.$defs/answer_payload 一致）。
type answerPayload struct {
	Concept string `json:"concept"`
	Where   string `json:"where"`
	How     string `json:"how"`
	Verify  string `json:"verify"`
	Next    string `json:"next"`
	Beats   []beat `json:"beats,omitempty"`
}

// hintPayload 是 hint 的 payload（与 protocol.$defs/hint_payload 一致）。
type hintPayload struct {
	Text string `json:"text"`
}

// Parsed 是一次解析的结果：Kind 是运行时决定的最终种类，Layer 是命中的解析层。
type Parsed struct {
	Kind    string
	Layer   Layer
	payload any
}

// ParseAnswer 按四级降级解析模型的原始回答文本：
// 严格 JSON → 提取唯一 JSON → Markdown 五段 → hint。
// truncated 表示模型输出被截断（finish == "length"）：截断但 JSON/唯一对象或 Markdown 五段完整可解析时照常使用，
// 截断且解析失败时降级 hint；截断优先降级只是诊断信息，不额外跳过 Markdown 层。
// 诊断日志只记元数据（layer / kind / bytes / beats / reason），绝不记回答正文。
func ParseAnswer(raw string, truncated bool, logger *logging.Logger) Parsed {
	trimmed := strings.TrimSpace(raw)
	parsed, reason := parseAnswer(trimmed, truncated)
	logParse(logger, len(raw), truncated, parsed, reason)
	return parsed
}

func parseAnswer(trimmed string, truncated bool) (Parsed, string) {
	if trimmed == "" {
		return Parsed{Kind: kindHint, Layer: LayerHint, payload: hintPayload{}}, "empty"
	}
	parsed, ok, reason := parseStrictJSON(trimmed)
	if ok {
		if parsed.Layer == "" {
			parsed.Layer = LayerStrictJSON
		}
		return parsed, reason
	}
	lastReason := reason

	// L2：提取唯一的顶层 JSON 对象（字符串感知的括号配对；多个候选或不闭合都算失败）。
	if candidate, found, extractReason := extractUniqueJSON(trimmed); found {
		parsed, ok, reason = parseStrictJSON(candidate)
		if ok {
			if parsed.Layer == "" {
				parsed.Layer = LayerExtractedJSON
			}
			return parsed, reason
		}
		if reason != "invalid_json" {
			lastReason = reason
		}
	} else if extractReason == "multiple_json" {
		lastReason = extractReason
	}

	// L3：Markdown 五段识别；五段齐全且非空才算解析成功（截断但结构完整时照常接受）。
	if payload, ok := parseMarkdownFive(trimmed); ok {
		return Parsed{Kind: kindExplain, Layer: LayerMarkdown, payload: payload}, ""
	}

	// L4：降级 hint（清洁纯文本）；空文本/全空文本由 NormalizeOutput 拒绝为 ErrEmptyAnswer。
	text := cleanHintText(trimmed)
	return Parsed{Kind: kindHint, Layer: LayerHint, payload: hintPayload{Text: text}}, fallbackReason(lastReason, truncated, text)
}

// ExtractUniqueJSON 导出唯一顶层 JSON 对象的提取能力，供 finder 等其它模型输出解析器复用，
// 避免各处各抄一份字符串感知的括号配对逻辑（内部签名与行为保持不变）。
func ExtractUniqueJSON(text string) (string, bool, string) {
	return extractUniqueJSON(text)
}

// extractUniqueJSON 从任意文本里找顶层平衡的 JSON 对象：
// 恰好一个且闭合才返回 found=true；出现第二个候选或括号不闭合都返回 found=false。
func extractUniqueJSON(text string) (string, bool, string) {
	start := -1
	depth := 0
	inString := false
	escaped := false
	candidates := 0
	var found string
	for i := 0; i < len(text); i++ {
		c := text[i]
		if start == -1 {
			if c == '{' {
				candidates++
				if candidates > 1 {
					return "", false, "multiple_json"
				}
				start = i
				depth = 1
				inString = false
				escaped = false
			}
			continue
		}
		if inString {
			if escaped {
				escaped = false
				continue
			}
			switch c {
			case '\\':
				escaped = true
			case '"':
				inString = false
			}
			continue
		}
		switch c {
		case '"':
			inString = true
		case '{':
			depth++
		case '}':
			depth--
			if depth == 0 {
				found = text[start : i+1]
				start = -1
			}
		}
	}
	if candidates == 0 {
		return "", false, "no_json"
	}
	if start != -1 || found == "" {
		return "", false, "unbalanced_json"
	}
	return found, true, ""
}

// sectionKeywords 是 Markdown 五段标题关键词（键与 answerFieldOrder 一致，顺序由 answerFieldOrder 决定）。
var sectionKeywords = map[string][]string{
	"concept": {"concept", "概念", "概念定位"},
	"where":   {"where", "位置", "编辑器位置"},
	"how":     {"how", "步骤", "操作步骤", "怎么做", "如何"},
	"verify":  {"verify", "验证", "怎么验证", "运行后要验证什么"},
	"next":    {"next", "下一步", "建议的下一步"},
}

// parseMarkdownFive 按标题关键词（编号 / # 标题 / 加粗 / 冒号行）切五段；要求五段齐全且非空。
// 代码围栏内的行不当作标题。
func parseMarkdownFive(text string) (answerPayload, bool) {
	lines := strings.Split(text, "\n")
	sections := make(map[string][]string, len(answerFieldOrder))
	current := ""
	inCode := false
	for _, line := range lines {
		trimmedLine := strings.TrimSpace(line)
		if strings.HasPrefix(trimmedLine, "```") {
			inCode = !inCode
			if current != "" {
				sections[current] = append(sections[current], line)
			}
			continue
		}
		if !inCode {
			if key, inline, ok := matchSectionHeader(line); ok {
				if _, exists := sections[key]; exists {
					current = ""
					continue
				}
				current = key
				sections[key] = nil
				if inline = strings.TrimSpace(inline); inline != "" {
					sections[key] = append(sections[key], inline)
				}
				continue
			}
		}
		if current != "" {
			sections[current] = append(sections[current], line)
		}
	}
	values := make(map[string]string, len(answerFieldOrder))
	for _, key := range answerFieldOrder {
		content := strings.TrimSpace(strings.Join(sections[key], "\n"))
		if content == "" {
			return answerPayload{}, false
		}
		values[key] = content
	}
	payload := answerPayload{
		Concept: values["concept"],
		Where:   values["where"],
		How:     values["how"],
		Verify:  values["verify"],
		Next:    values["next"],
	}
	beats := fallbackBeats(payload)
	if len(beats) < minAnswerBeats {
		return answerPayload{}, false
	}
	payload.Beats = beats
	return payload, true
}

func matchSectionHeader(line string) (string, string, bool) {
	head := strings.TrimSpace(line)
	if head == "" {
		return "", "", false
	}
	head = strings.TrimLeft(head, "#")
	head = strings.TrimSpace(head)
	head = stripOrderedListMarker(head)
	head = stripBulletMarker(head)
	head = strings.TrimSpace(head)
	if head == "" {
		return "", "", false
	}
	inline := ""
	if idx := strings.IndexAny(head, "：:"); idx >= 0 {
		_, width := utf8.DecodeRuneInString(head[idx:])
		inline = strings.TrimSpace(head[idx+width:])
		head = head[:idx]
	}
	head = strings.Trim(head, " \t*_`")
	if head == "" {
		return "", "", false
	}
	lowerHead := strings.ToLower(head)
	for _, key := range answerFieldOrder {
		for _, keyword := range sectionKeywords[key] {
			if matchSectionKeyword(lowerHead, keyword) {
				return key, strings.TrimLeft(inline, "*_ "), true
			}
		}
	}
	return "", "", false
}

// matchSectionKeyword 判断清洗后的标题头是否命中关键词：
// ASCII 关键词（英语）只做整词或前缀匹配；中文关键词额外允许反向包含，
// 以兼容「位置」对应「编辑器位置」、「概念」对应「概念定位」这类写法。
func matchSectionKeyword(head, keyword string) bool {
	if head == keyword || strings.HasPrefix(head, keyword) {
		return true
	}
	if isASCII(keyword) {
		return false
	}
	return strings.Contains(keyword, head)
}

func isASCII(value string) bool {
	for _, r := range value {
		if r > 127 {
			return false
		}
	}
	return true
}

func stripOrderedListMarker(s string) string {
	i := 0
	for i < len(s) && s[i] >= '0' && s[i] <= '9' {
		i++
	}
	if i == 0 || i >= len(s) {
		return s
	}
	switch {
	case s[i] == '.' || s[i] == ')':
		return strings.TrimSpace(s[i+1:])
	case strings.HasPrefix(s[i:], "、"):
		return strings.TrimSpace(s[i+len("、"):])
	}
	return s
}

func stripBulletMarker(s string) string {
	for _, marker := range []string{"- ", "* ", "+ "} {
		if strings.HasPrefix(s, marker) {
			return strings.TrimSpace(strings.TrimPrefix(s, marker))
		}
	}
	return s
}

func fallbackReason(lastReason string, truncated bool, hintText string) string {
	switch {
	case strings.TrimSpace(hintText) == "":
		return "empty"
	case truncated:
		return "truncated"
	case lastReason != "":
		return lastReason
	default:
		return "fallback"
	}
}

// parseStrictJSON 把整段文本当作单个 JSON 对象解析并校验回答合约。
// 返回的 ok=false 时 reason 给出失败归类（只作诊断，不含内容）。
func parseStrictJSON(text string) (Parsed, bool, string) {
	trimmed := strings.TrimSpace(text)
	if trimmed == "" || trimmed[0] != '{' {
		return Parsed{}, false, "invalid_json"
	}
	var fields map[string]json.RawMessage
	if err := json.Unmarshal([]byte(trimmed), &fields); err != nil || fields == nil {
		return Parsed{}, false, "invalid_json"
	}
	return validateJSONAnswer(fields)
}

// validateJSONAnswer 校验一个已解析的 JSON 对象：
//   - 五段式对象：concept/where/how/verify/next 五个字段必须都是字符串；kind（若有）必须是 explain 或 steps；
//     beats 缺失或畸形时从五字段补齐（跳过空串、取字段原文、不改写、不带 focus）；
//     非空段不足 3 个时不造 1–2 拍的畸形 beats（省略 beats，由插件按五字段兜底成拍）。
//   - hint 对象：text 为字符串；kind（若有）必须是 hint。
//   - 模型自报 kind 只作一致性检查，不符按解析失败处理；未自报时运行时默认 explain（五段）或 hint（text）。
func validateJSONAnswer(fields map[string]json.RawMessage) (Parsed, bool, string) {
	reportedKind := ""
	hasKind := false
	if rawKind, ok := fields["kind"]; ok {
		hasKind = true
		if err := json.Unmarshal(rawKind, &reportedKind); err != nil {
			return Parsed{}, false, "kind_mismatch"
		}
	}

	fiveValues := make(map[string]string, len(answerFieldOrder))
	fivePresent := 0
	fiveStrings := true
	for _, name := range answerFieldOrder {
		rawValue, ok := fields[name]
		if !ok {
			continue
		}
		fivePresent++
		var value string
		if err := json.Unmarshal(rawValue, &value); err != nil {
			fiveStrings = false
			continue
		}
		fiveValues[name] = value
	}
	isFive := fivePresent == len(answerFieldOrder) && fiveStrings

	hintText := ""
	hintShape := false
	if rawText, ok := fields["text"]; ok && !isFive {
		var text string
		if err := json.Unmarshal(rawText, &text); err == nil {
			hintText = text
			hintShape = true
		}
	}

	if isFive {
		kind := kindExplain
		if hasKind {
			if reportedKind != kindExplain && reportedKind != kindSteps {
				return Parsed{}, false, "kind_mismatch"
			}
			kind = reportedKind
		}
		payload := answerPayload{
			Concept: fiveValues["concept"],
			Where:   fiveValues["where"],
			How:     fiveValues["how"],
			Verify:  fiveValues["verify"],
			Next:    fiveValues["next"],
		}
		beats, ok := parseModelBeats(fields["beats"])
		if !ok {
			beats = fallbackBeats(payload)
		}
		switch {
		case len(beats) == 0:
			// 五段全空（无任何可展示文本）：降级为空的 hint，由 NormalizeOutput 拒绝为 ErrEmptyAnswer。
			return Parsed{Kind: kindHint, Layer: LayerHint, payload: hintPayload{}}, true, "empty"
		case len(beats) >= minAnswerBeats:
			payload.Beats = beats
		default:
			// 非空段不足 3 个：不造 1–2 拍的畸形 beats；省略 beats 保留五字段原文（schema 允许 beats 缺省），
			// 插件按五字段依次兜底成拍（空串字段跳过）。
			payload.Beats = nil
		}
		return Parsed{Kind: kind, payload: payload}, true, ""
	}

	if hintShape {
		if hasKind && reportedKind != kindHint {
			return Parsed{}, false, "kind_mismatch"
		}
		text := cleanHintText(hintText)
		if strings.TrimSpace(text) == "" {
			return Parsed{Kind: kindHint, Layer: LayerHint, payload: hintPayload{Text: text}}, true, "empty"
		}
		return Parsed{Kind: kindHint, payload: hintPayload{Text: text}}, true, ""
	}

	if hasKind && reportedKind != kindHint && reportedKind != kindExplain && reportedKind != kindSteps {
		return Parsed{}, false, "kind_mismatch"
	}
	return Parsed{}, false, "invalid_shape"
}

// parseModelBeats 校验模型给的 beats：必须 3–5 个对象，每个 text 非空字符串，可选 code_ref 字符串；
// 合法时返回归一化节拍（id 重排为 b1..bN、丢弃 focus 与未知字段）；任何畸形都返回 ok=false 由五字段补齐。
func parseModelBeats(raw json.RawMessage) ([]beat, bool) {
	if len(raw) == 0 {
		return nil, false
	}
	var items []json.RawMessage
	if err := json.Unmarshal(raw, &items); err != nil {
		return nil, false
	}
	if len(items) < minAnswerBeats || len(items) > maxAnswerBeats {
		return nil, false
	}
	out := make([]beat, 0, len(items))
	for _, item := range items {
		var obj map[string]json.RawMessage
		if err := json.Unmarshal(item, &obj); err != nil || obj == nil {
			return nil, false
		}
		textRaw, ok := obj["text"]
		if !ok {
			return nil, false
		}
		var text string
		if err := json.Unmarshal(textRaw, &text); err != nil || strings.TrimSpace(text) == "" {
			return nil, false
		}
		codeRef := ""
		if codeRaw, ok := obj["code_ref"]; ok {
			if err := json.Unmarshal(codeRaw, &codeRef); err != nil {
				return nil, false
			}
		}
		out = append(out, beat{ID: beatID(len(out)), Text: text, CodeRef: codeRef})
	}
	return out, true
}

func beatID(index int) string {
	return fmt.Sprintf("b%d", index+1)
}

// fallbackBeats 按 concept → where → how → verify → next 各 1 拍补齐：
// 文案取字段原文（不改写）、不套主题 kicker、不带 focus、空串字段跳过。
func fallbackBeats(p answerPayload) []beat {
	out := make([]beat, 0, len(answerFieldOrder))
	for _, value := range p.fieldValues() {
		if strings.TrimSpace(value) == "" {
			continue
		}
		out = append(out, beat{ID: beatID(len(out)), Text: value})
	}
	return out
}

// fieldValues 按 answerFieldOrder 返回五段字段的原文（不改写）。
func (p answerPayload) fieldValues() [5]string {
	return [5]string{p.Concept, p.Where, p.How, p.Verify, p.Next}
}

// cleanHintText 把 hint 文本清成可展示的纯文本：去首尾空白、去掉整段包裹的单层代码围栏。
func cleanHintText(text string) string {
	trimmed := strings.TrimSpace(text)
	lines := strings.Split(trimmed, "\n")
	if len(lines) < 2 {
		return trimmed
	}
	if !strings.HasPrefix(strings.TrimSpace(lines[0]), "```") || strings.TrimSpace(lines[len(lines)-1]) != "```" {
		return trimmed
	}
	for _, line := range lines[1 : len(lines)-1] {
		if strings.HasPrefix(strings.TrimSpace(line), "```") {
			return trimmed
		}
	}
	return strings.TrimSpace(strings.Join(lines[1:len(lines)-1], "\n"))
}

func logParse(logger *logging.Logger, rawBytes int, truncated bool, parsed Parsed, reason string) {
	if logger == nil {
		return
	}
	fields := []logging.Field{
		logging.Str("kind", parsed.Kind),
		logging.Str("layer", string(parsed.Layer)),
		logging.Int("bytes", int64(rawBytes)),
		logging.Str("truncated", fmt.Sprintf("%t", truncated)),
	}
	if answer, ok := parsed.payload.(answerPayload); ok {
		fields = append(fields, logging.Int("beats", int64(len(answer.Beats))))
	}
	if reason != "" {
		fields = append(fields, logging.Str("reason", reason))
	}
	logger.Info("answer_parsed", fields...)
}
