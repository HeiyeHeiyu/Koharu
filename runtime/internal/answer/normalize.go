package answer

import (
	"strings"

	"github.com/HeiyeHeiyu/koharu/runtime/internal/protocol"
)

// NormalizeOutput 把解析结果绑定到请求的 anchor_ref，产出 protocol.Output。
// Output 结构本身没有 undoable_actions 字段，学习模式永不返回该键。
// ParseAnswer 把空文本/五段全空降级为 hint；这里按「不发空白回答」收紧，作为对外归一化边界的最后一道闸：
// 无任何可展示文本（空文本、五段全空或 hint 文本为空）、种类与载荷不匹配、或零值 Parsed 一律返回 ErrEmptyAnswer，
// 调用方按 agent_failed 处理。
func NormalizeOutput(anchorRef string, parsed Parsed) (protocol.Output, error) {
	switch parsed.Kind {
	case kindExplain, kindSteps:
		answer, ok := parsed.payload.(answerPayload)
		if !ok || !answerHasDisplayableText(answer) {
			return protocol.Output{}, ErrEmptyAnswer
		}
	case kindHint:
		hint, ok := parsed.payload.(hintPayload)
		if !ok || strings.TrimSpace(hint.Text) == "" {
			return protocol.Output{}, ErrEmptyAnswer
		}
	default:
		return protocol.Output{}, ErrEmptyAnswer
	}
	return protocol.Output{
		Kind:      parsed.Kind,
		AnchorRef: anchorRef,
		Payload:   parsed.payload,
	}, nil
}

func answerHasDisplayableText(p answerPayload) bool {
	for _, field := range p.fieldValues() {
		if strings.TrimSpace(field) != "" {
			return true
		}
	}
	for _, beat := range p.Beats {
		if strings.TrimSpace(beat.Text) != "" {
			return true
		}
	}
	return false
}
