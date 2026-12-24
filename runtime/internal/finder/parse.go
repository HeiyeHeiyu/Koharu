package finder

import (
	"bytes"
	"encoding/json"
	"errors"
	"strings"

	"github.com/HeiyeHeiyu/koharu/runtime/internal/answer"
	"github.com/HeiyeHeiyu/koharu/runtime/internal/protocol"
)

// ErrInvalidAnswer 表示模型回答为空文本、解析失败或缺少合法 candidates 数组；
// 调用方据此回 agent_failed（插件随后回退本地基础版），不发空白或畸形 finder 结果。
var ErrInvalidAnswer = errors.New("finder: invalid model answer")

// MaxCandidates 是单次 find 最多返回的候选条数。
const MaxCandidates = 5

// Stats 是只含计数的归一化元数据（供日志记录，绝不包含 id / 名称 / 文案 / query）。
type Stats struct {
	Candidates int
	Catalog    int
	Model      int
	Dropped    int
}

// ParseCandidates 把模型原始回答解析并归一化为 finder payload：
// catalog 候选 id 必须在请求 entries 中（否则丢弃该候选）且名称以目录条目为准；
// model 候选丢弃 id；explain 五块缺省或非字符串补空串；uncertain 为布尔（缺省 false）；
// 先剔除无效候选再按原顺序截到最多 5 条；空 candidates 数组是合法「无匹配」；
// 空文本、非对象 JSON、缺 candidates 或非数组、解析失败一律返回 ErrInvalidAnswer。
func ParseCandidates(raw string, entries []protocol.FinderEntry) (protocol.FinderPayload, Stats, error) {
	fields, ok := decodeCandidateRoot(raw)
	if !ok {
		return protocol.FinderPayload{}, Stats{}, ErrInvalidAnswer
	}
	rawList, exists := fields["candidates"]
	if !exists {
		return protocol.FinderPayload{}, Stats{}, ErrInvalidAnswer
	}
	trimmedList := bytes.TrimSpace(rawList)
	if len(trimmedList) == 0 || trimmedList[0] != '[' {
		return protocol.FinderPayload{}, Stats{}, ErrInvalidAnswer
	}
	var items []json.RawMessage
	if err := json.Unmarshal(trimmedList, &items); err != nil {
		return protocol.FinderPayload{}, Stats{}, ErrInvalidAnswer
	}

	byID := make(map[string]protocol.FinderEntry, len(entries))
	for _, e := range entries {
		byID[e.ID] = e
	}

	out := make([]protocol.FinderCandidate, 0, MaxCandidates)
	var stats Stats
	for _, item := range items {
		obj, ok := rawObject(item)
		if !ok {
			stats.Dropped++
			continue
		}
		source, _ := objString(obj, "source")
		var cand protocol.FinderCandidate
		switch source {
		case "catalog":
			id, _ := objString(obj, "id")
			entry, found := byID[id]
			if id == "" || !found {
				stats.Dropped++
				continue
			}
			cand = protocol.FinderCandidate{
				Source:  "catalog",
				ID:      entry.ID,
				NameZH:  entry.NameZH,
				NameEN:  entry.NameEN,
				Reason:  objStringOrEmpty(obj, "reason"),
				Explain: normalizeExplain(obj["explain"]),
			}
		case "model":
			// model 候选永不带 id（结构体 ID 保持空值，序列化 omitempty 省略）。
			cand = protocol.FinderCandidate{
				Source:  "model",
				NameZH:  objStringOrEmpty(obj, "name_zh"),
				NameEN:  objStringOrEmpty(obj, "name_en"),
				Reason:  objStringOrEmpty(obj, "reason"),
				Explain: normalizeExplain(obj["explain"]),
			}
		default:
			stats.Dropped++
			continue
		}
		if rawUncertain, has := obj["uncertain"]; has {
			_ = json.Unmarshal(rawUncertain, &cand.Uncertain)
		}
		if len(out) < MaxCandidates {
			out = append(out, cand)
			if cand.Source == "catalog" {
				stats.Catalog++
			} else {
				stats.Model++
			}
			stats.Candidates++
		}
	}
	return protocol.FinderPayload{Candidates: out}, stats, nil
}

func normalizeExplain(raw json.RawMessage) protocol.FinderExplain {
	obj, ok := rawObject(raw)
	if !ok {
		return protocol.FinderExplain{}
	}
	return protocol.FinderExplain{
		What:     objStringOrEmpty(obj, "what"),
		When:     objStringOrEmpty(obj, "when"),
		Entry:    objStringOrEmpty(obj, "entry"),
		How:      objStringOrEmpty(obj, "how"),
		Cautions: objStringOrEmpty(obj, "cautions"),
	}
}

func rawObject(raw json.RawMessage) (map[string]json.RawMessage, bool) {
	trimmed := bytes.TrimSpace(raw)
	if len(trimmed) == 0 || trimmed[0] != '{' {
		return nil, false
	}
	var m map[string]json.RawMessage
	if err := json.Unmarshal(trimmed, &m); err != nil || m == nil {
		return nil, false
	}
	return m, true
}

func objString(obj map[string]json.RawMessage, key string) (string, bool) {
	raw, ok := obj[key]
	if !ok {
		return "", false
	}
	var s string
	if err := json.Unmarshal(raw, &s); err != nil {
		return "", false
	}
	return s, true
}

func objStringOrEmpty(obj map[string]json.RawMessage, key string) string {
	s, _ := objString(obj, key)
	return s
}

func decodeCandidateRoot(raw string) (map[string]json.RawMessage, bool) {
	trimmed := strings.TrimSpace(raw)
	if trimmed == "" {
		return nil, false
	}
	if obj, ok := rawObject([]byte(trimmed)); ok {
		return obj, true
	}
	// 复用 answer 包的字符串感知唯一顶层对象提取（同时覆盖代码围栏与前后一句话包裹的情况）；
	// 多个 JSON 对象或不闭合一律视为解析失败，交 agent_failed。
	candidate, found, _ := answer.ExtractUniqueJSON(trimmed)
	if !found {
		return nil, false
	}
	return rawObject([]byte(candidate))
}
