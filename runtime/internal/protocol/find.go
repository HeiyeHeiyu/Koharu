package protocol

import (
	"bytes"
	"encoding/json"
	"errors"
	"fmt"
)

// 找功能协议常量（protocol: 1 可选能力，不升协议号）。
const (
	// KindFinder 是找功能输出的 output.kind。
	KindFinder = "finder"

	// NavigationBring / NavigationGuideOnly 是目录条目的 navigation 枚举。
	NavigationBring     = "bring"
	NavigationGuideOnly = "guide_only"
)

var (
	finderCategories = map[string]bool{
		"menu": true, "main_screen": true, "panel": true,
		"editor_settings": true, "project_settings": true, "context": true,
	}
	finderGuideReasons = map[string]bool{
		"execute": true, "context": true, "unsupported": true,
	}
)

// FinderEntryDisplay 是 grounding 白名单里的展示入口信息（不含任何内部 action / 类名）。
type FinderEntryDisplay struct {
	MenuPath      []string `json:"menu_path,omitempty"`
	PanelName     string   `json:"panel_name,omitempty"`
	SettingsGroup string   `json:"settings_group,omitempty"`
	ShortcutText  string   `json:"shortcut_text,omitempty"`
}

// FinderShortcuts 是 grounding 白名单里的快捷键字段。
type FinderShortcuts struct {
	Default string `json:"default"`
	MacOS   string `json:"macos,omitempty"`
}

// FinderEntry 是 grounding 条目的白名单视图：
// 结构体只含白名单字段，json.Unmarshal 宽容忽略 actions / sources / verification / 未知字段，
// 重新 json.Marshal 时也只输出白名单字段；nil 的可选切片 / 空可选字符串配合 omitempty 供预算裁剪移除。
type FinderEntry struct {
	ID          string              `json:"id"`
	Category    string              `json:"category"`
	NameZH      string              `json:"name_zh"`
	NameEN      string              `json:"name_en"`
	Navigation  string              `json:"navigation"`
	GuideReason string              `json:"guide_reason,omitempty"`
	Purpose     string              `json:"purpose"`
	HowTo       []string            `json:"how_to"`
	Notes       string              `json:"notes,omitempty"`
	Aliases     []string            `json:"aliases,omitempty"`
	Entry       *FinderEntryDisplay `json:"entry,omitempty"`
	Shortcuts   *FinderShortcuts    `json:"shortcuts,omitempty"`
}

// FindRequest 是校验后的 find 请求（TimeoutMS 已填缺省，Entries 已只留白名单字段）。
type FindRequest struct {
	RequestID string
	Query     string
	Entries   []FinderEntry
	TimeoutMS int
}

// FinderExplain 是候选的五块讲解（五字段恒输出字符串，缺省补空串）。
type FinderExplain struct {
	What     string `json:"what"`
	When     string `json:"when"`
	Entry    string `json:"entry"`
	How      string `json:"how"`
	Cautions string `json:"cautions"`
}

// FinderCandidate 是归一化后的候选；ID 仅 catalog 候选非空（model 候选恒省略 id）；
// Uncertain 为 false 时按「缺省可选字段不写」省略（消费方缺省视为 false）。
type FinderCandidate struct {
	Source    string        `json:"source"`
	ID        string        `json:"id,omitempty"`
	NameZH    string        `json:"name_zh"`
	NameEN    string        `json:"name_en"`
	Reason    string        `json:"reason"`
	Explain   FinderExplain `json:"explain"`
	Uncertain bool          `json:"uncertain,omitempty"`
}

// FinderPayload 是 output.kind = "finder" 的 payload；Candidates 恒为非 nil 切片（空时序列化为 []）。
type FinderPayload struct {
	Candidates []FinderCandidate `json:"candidates"`
}

// ParseFind 校验 find 载荷并填缺省超时：
// query 必为字符串（不截断、不改写）；entries 必为长度 ≥ 1 的数组，每条按 #/$defs/finder_entry 校验；
// options 可选，options.timeout_ms 若给出须为 ≥ 1 的整数，缺省回 DefaultTimeoutMS。
// 未知字段宽容忽略；字段类型错 / 缺必填 / 枚举不符均返回错误。
func ParseFind(payload json.RawMessage) (FindRequest, error) {
	top, err := objectFields(payload, "find payload")
	if err != nil {
		return FindRequest{}, err
	}
	query, err := requiredString(top, "query", "find", false)
	if err != nil {
		return FindRequest{}, err
	}
	entriesRaw, err := requiredField(top, "entries", "find")
	if err != nil {
		return FindRequest{}, err
	}
	var rawEntries []json.RawMessage
	if err := json.Unmarshal(entriesRaw, &rawEntries); err != nil || rawEntries == nil {
		return FindRequest{}, errors.New("protocol: find.entries must be an array")
	}
	if len(rawEntries) < 1 {
		return FindRequest{}, errors.New("protocol: find.entries must have at least 1 item")
	}
	entries := make([]FinderEntry, 0, len(rawEntries))
	for i, raw := range rawEntries {
		entry, err := parseFinderEntry(raw, i)
		if err != nil {
			return FindRequest{}, err
		}
		entries = append(entries, entry)
	}
	timeoutMS := DefaultTimeoutMS
	if optsRaw, ok := top["options"]; ok && string(optsRaw) != "null" {
		opts, err := objectFields(optsRaw, "find.options")
		if err != nil {
			return FindRequest{}, err
		}
		if timeoutRaw, ok := opts["timeout_ms"]; ok {
			var parsed int
			if err := json.Unmarshal(timeoutRaw, &parsed); err != nil {
				return FindRequest{}, errors.New("protocol: find.options.timeout_ms must be an integer")
			}
			if parsed < 1 {
				return FindRequest{}, errors.New("protocol: find.options.timeout_ms must be >= 1")
			}
			timeoutMS = parsed
		}
	}
	return FindRequest{Query: query, Entries: entries, TimeoutMS: timeoutMS}, nil
}

func parseFinderEntry(raw json.RawMessage, index int) (FinderEntry, error) {
	what := fmt.Sprintf("find.entries[%d]", index)
	fields, err := objectFields(raw, what)
	if err != nil {
		return FinderEntry{}, err
	}
	var e FinderEntry
	if e.ID, err = requiredString(fields, "id", what, true); err != nil {
		return FinderEntry{}, err
	}
	if e.Category, err = requiredString(fields, "category", what, true); err != nil {
		return FinderEntry{}, err
	}
	if !finderCategories[e.Category] {
		return FinderEntry{}, fmt.Errorf("protocol: %s.category %q is not allowed", what, e.Category)
	}
	if e.NameZH, err = requiredString(fields, "name_zh", what, false); err != nil {
		return FinderEntry{}, err
	}
	if e.NameEN, err = requiredString(fields, "name_en", what, false); err != nil {
		return FinderEntry{}, err
	}
	if e.Navigation, err = requiredString(fields, "navigation", what, true); err != nil {
		return FinderEntry{}, err
	}
	switch e.Navigation {
	case NavigationGuideOnly:
		if e.GuideReason, err = requiredString(fields, "guide_reason", what, true); err != nil {
			return FinderEntry{}, err
		}
		if !finderGuideReasons[e.GuideReason] {
			return FinderEntry{}, fmt.Errorf("protocol: %s.guide_reason %q is not allowed", what, e.GuideReason)
		}
	case NavigationBring:
		if _, present := fields["guide_reason"]; present {
			return FinderEntry{}, fmt.Errorf("protocol: %s must not have guide_reason when navigation is bring", what)
		}
	default:
		return FinderEntry{}, fmt.Errorf("protocol: %s.navigation %q is not allowed", what, e.Navigation)
	}
	if e.Purpose, err = requiredString(fields, "purpose", what, false); err != nil {
		return FinderEntry{}, err
	}
	howRaw, err := requiredField(fields, "how_to", what)
	if err != nil {
		return FinderEntry{}, err
	}
	if e.HowTo, err = decodeStringArray(howRaw, what+".how_to", 1, 3); err != nil {
		return FinderEntry{}, err
	}
	if rawNotes, ok := fields["notes"]; ok {
		if e.Notes, err = decodeString(rawNotes, what+".notes"); err != nil {
			return FinderEntry{}, err
		}
	}
	if rawAliases, ok := fields["aliases"]; ok {
		if e.Aliases, err = decodeStringArray(rawAliases, what+".aliases", 0, -1); err != nil {
			return FinderEntry{}, err
		}
	}
	if rawEntry, ok := fields["entry"]; ok && string(rawEntry) != "null" {
		entryFields, err := objectFields(rawEntry, what+".entry")
		if err != nil {
			return FinderEntry{}, err
		}
		disp := &FinderEntryDisplay{}
		if menuRaw, ok := entryFields["menu_path"]; ok {
			if disp.MenuPath, err = decodeStringArray(menuRaw, what+".entry.menu_path", 0, -1); err != nil {
				return FinderEntry{}, err
			}
		}
		if disp.PanelName, err = optionalString(entryFields, "panel_name", what+".entry"); err != nil {
			return FinderEntry{}, err
		}
		if disp.SettingsGroup, err = optionalString(entryFields, "settings_group", what+".entry"); err != nil {
			return FinderEntry{}, err
		}
		if disp.ShortcutText, err = optionalString(entryFields, "shortcut_text", what+".entry"); err != nil {
			return FinderEntry{}, err
		}
		e.Entry = disp
	}
	if rawShortcuts, ok := fields["shortcuts"]; ok && string(rawShortcuts) != "null" {
		shortFields, err := objectFields(rawShortcuts, what+".shortcuts")
		if err != nil {
			return FinderEntry{}, err
		}
		sh := &FinderShortcuts{}
		if sh.Default, err = requiredString(shortFields, "default", what+".shortcuts", false); err != nil {
			return FinderEntry{}, err
		}
		if sh.MacOS, err = optionalString(shortFields, "macos", what+".shortcuts"); err != nil {
			return FinderEntry{}, err
		}
		e.Shortcuts = sh
	}
	return e, nil
}

// decodeStringArray 严格校验字符串数组：拒绝非数组（含 null）以及数组内的 null / 非字符串元素。
// 不用直接 Unmarshal 进 []string 的原因：Go 会把元素 null 静默解成空字符串 ""。maxItems < 0 表示不限上限。
func decodeStringArray(raw json.RawMessage, what string, minItems, maxItems int) ([]string, error) {
	trimmed := bytes.TrimSpace(raw)
	if len(trimmed) == 0 || trimmed[0] != '[' {
		return nil, fmt.Errorf("protocol: %s must be an array of strings", what)
	}
	var items []json.RawMessage
	if err := json.Unmarshal(trimmed, &items); err != nil || items == nil {
		return nil, fmt.Errorf("protocol: %s must be an array of strings", what)
	}
	if len(items) < minItems || (maxItems >= 0 && len(items) > maxItems) {
		return nil, fmt.Errorf("protocol: %s has %d items, expected %d..%d", what, len(items), minItems, maxItems)
	}
	out := make([]string, 0, len(items))
	for i, item := range items {
		// Go 的 json.Unmarshal 遇到目标 string + 源 null 也会静默写成 ""，必须先看首字符是否为引号。
		elem := bytes.TrimSpace(item)
		if len(elem) == 0 || elem[0] != '"' {
			return nil, fmt.Errorf("protocol: %s[%d] must be a string", what, i)
		}
		s, err := decodeString(item, fmt.Sprintf("%s[%d]", what, i))
		if err != nil {
			return nil, err
		}
		out = append(out, s)
	}
	return out, nil
}

func optionalString(fields map[string]json.RawMessage, key, what string) (string, error) {
	raw, ok := fields[key]
	if !ok {
		return "", nil
	}
	return decodeString(raw, what+"."+key)
}
