// Package protocol 定义插件与运行时之间的 v3 协议（protocol: 1）：统一信封、消息载荷与校验。
package protocol

import (
	"bytes"
	"encoding/json"
	"errors"
	"fmt"
	"strconv"
	"strings"
)

const (
	// ProtocolVersion 是插件与运行时都必须精确相等的协议版本号。
	ProtocolVersion = 1
	// MaxMessageBytes 是单条消息上限（两端一致）。
	MaxMessageBytes = 1 << 20
	// DefaultTimeoutMS 是 dispatch 未指定 timeout_ms 时的运行时缺省超时。
	DefaultTimeoutMS = 60000
	// MaxQuestionBeats 是 dispatch.question.beats 最多携带的拍数。
	MaxQuestionBeats = 5
	// MaxCodeExcerptLines 是单个代码片段窗口的最大行数。
	MaxCodeExcerptLines = 7
)

// ErrorCode 是 8 个封闭错误码之一。
type ErrorCode string

const (
	ErrUnauthorized         ErrorCode = "unauthorized"
	ErrProtocolIncompatible ErrorCode = "protocol_incompatible"
	ErrInvalidRequest       ErrorCode = "invalid_request"
	ErrUnavailable          ErrorCode = "unavailable"
	ErrTimeout              ErrorCode = "timeout"
	ErrCancelled            ErrorCode = "cancelled"
	ErrAgentFailed          ErrorCode = "agent_failed"
	ErrInternal             ErrorCode = "internal"
)

var errorMessages = map[ErrorCode]string{
	ErrUnauthorized:         "handshake rejected",
	ErrProtocolIncompatible: "protocol or runtime version mismatch",
	ErrInvalidRequest:       "invalid request",
	ErrUnavailable:          "adapter unavailable",
	ErrTimeout:              "request timed out",
	ErrCancelled:            "request cancelled",
	ErrAgentFailed:          "agent failed",
	ErrInternal:             "internal error",
}

// Valid 报告错误码是否在封闭集合内。
func (c ErrorCode) Valid() bool {
	_, ok := errorMessages[c]
	return ok
}

// DefaultMessage 返回错误码的安全诊断文案（不含任何用户内容，可直接给插件与日志）。
func (c ErrorCode) DefaultMessage() string {
	if message, ok := errorMessages[c]; ok {
		return message
	}
	return errorMessages[ErrInternal]
}

// 消息类型。
const (
	TypeHello    = "hello"
	TypeHelloOK  = "hello_ok"
	TypeDispatch = "dispatch"
	TypeFind     = "find"
	TypeCancel   = "cancel"
	TypePing     = "ping"
	TypePong     = "pong"
	TypeShutdown = "shutdown"
	TypeResult   = "result"
	TypeError    = "error"
	TypeBusy     = "busy"
)

// Envelope 是统一信封 {id?, type, payload}；payload 恒为 JSON 对象。
type Envelope struct {
	ID      string          `json:"id,omitempty"`
	Type    string          `json:"type"`
	Payload json.RawMessage `json:"payload"`
}

// ParseEnvelope 解析并校验信封：type 为非空字符串、payload 为 JSON 对象；未知字段忽略。
func ParseEnvelope(data []byte) (Envelope, error) {
	fields, err := objectFields(json.RawMessage(data), "message")
	if err != nil {
		return Envelope{}, err
	}
	var env Envelope
	if idRaw, ok := fields["id"]; ok {
		id, err := decodeString(idRaw, "id")
		if err != nil {
			return Envelope{}, err
		}
		env.ID = id
	}
	msgType, err := requiredString(fields, "type", "message", true)
	if err != nil {
		return Envelope{}, err
	}
	payloadRaw, err := requiredField(fields, "payload", "message")
	if err != nil {
		return Envelope{}, err
	}
	if !isJSONObject(payloadRaw) {
		return Envelope{}, errors.New("protocol: payload must be a JSON object")
	}
	env.Type = msgType
	env.Payload = append(json.RawMessage(nil), bytes.TrimSpace(payloadRaw)...)
	return env, nil
}

// Marshal 编码一条消息；payload 必须是 JSON 对象（结构体或 map）。
func Marshal(id, msgType string, payload any) ([]byte, error) {
	raw, err := json.Marshal(payload)
	if err != nil {
		return nil, fmt.Errorf("protocol: marshal %s payload: %w", msgType, err)
	}
	if !isJSONObject(raw) {
		return nil, fmt.Errorf("protocol: payload for %s must be a JSON object", msgType)
	}
	data, err := json.Marshal(Envelope{ID: id, Type: msgType, Payload: raw})
	if err != nil {
		return nil, fmt.Errorf("protocol: marshal %s: %w", msgType, err)
	}
	return data, nil
}

// HelloPayload 是插件发来的握手：token 是门票，runtime 是插件要求的最低运行时版本。
type HelloPayload struct {
	Token    string `json:"token"`
	Runtime  string `json:"runtime"`
	Protocol int    `json:"protocol"`
}

// ParseHello 解析 hello 载荷：必须是 JSON 对象；字段类型错报错，字段缺失留零值（由握手校验分类：
// 缺 token 归 unauthorized，缺 protocol / runtime 归 protocol_incompatible）。
func ParseHello(payload json.RawMessage) (HelloPayload, error) {
	fields, err := objectFields(payload, "hello payload")
	if err != nil {
		return HelloPayload{}, err
	}
	var hello HelloPayload
	if raw, ok := fields["token"]; ok {
		if hello.Token, err = decodeString(raw, "hello.token"); err != nil {
			return HelloPayload{}, err
		}
	}
	if raw, ok := fields["runtime"]; ok {
		if hello.Runtime, err = decodeString(raw, "hello.runtime"); err != nil {
			return HelloPayload{}, err
		}
	}
	if raw, ok := fields["protocol"]; ok {
		if err := json.Unmarshal(raw, &hello.Protocol); err != nil {
			return HelloPayload{}, errors.New("protocol: hello.protocol must be an integer")
		}
	}
	return hello, nil
}

// HelloOKPayload 是握手成功的回执。
type HelloOKPayload struct {
	Runtime  string `json:"runtime"`
	Protocol int    `json:"protocol"`
}

// EmptyPayload 用于 ping / pong / shutdown 的空对象载荷。
type EmptyPayload struct{}

// CancelPayload 是无 id、无回执的取消通知载荷。
type CancelPayload struct {
	Target string `json:"target"`
}

// ParseCancel 解析 cancel 载荷：target 必须是非空 string；未知字段忽略。
func ParseCancel(payload json.RawMessage) (CancelPayload, error) {
	fields, err := objectFields(payload, "cancel payload")
	if err != nil {
		return CancelPayload{}, err
	}
	target, err := requiredString(fields, "target", "cancel", true)
	if err != nil {
		return CancelPayload{}, err
	}
	return CancelPayload{Target: target}, nil
}

// BusyPayload 是单飞忙的终态响应载荷。
type BusyPayload struct {
	ActiveID string `json:"active_id"`
}

// ErrorPayload 是错误终态载荷；Message 只进日志与诊断，不直接展示给用户。
type ErrorPayload struct {
	Code    ErrorCode `json:"code"`
	Message string    `json:"message"`
}

// SessionRef 是回答实际落到的 opencode 会话引用。
type SessionRef struct {
	ID        string `json:"id"`
	MessageID string `json:"message_id,omitempty"`
}

// Output 是运行时归一化后的受约束输出（v3 学习模式永不返回 undoable_actions）。
// AnchorRef 对 diagram / explain / steps / hint 必填；finder 输出不带 anchor_ref（留空即省略）。
type Output struct {
	Kind      string `json:"kind"`
	AnchorRef string `json:"anchor_ref,omitempty"`
	Payload   any    `json:"payload"`
}

// ResultPayload 是 result 终态载荷：output 加可选 session。
type ResultPayload struct {
	Output  Output      `json:"output"`
	Session *SessionRef `json:"session,omitempty"`
}

// Question 是 dispatch 携带的问句与已有节拍。
type Question struct {
	Text  string            `json:"text"`
	Beats []json.RawMessage `json:"beats,omitempty"`
}

// CodeExcerpt 是锚点附近最多 7 行的代码窗口。
type CodeExcerpt struct {
	File      string   `json:"file"`
	FirstLine int      `json:"first_line"`
	Lines     []string `json:"lines"`
}

// Context 是 dispatch 附带的编辑器与项目上下文。
type Context struct {
	EditorVersion string            `json:"editor_version"`
	ProjectName   string            `json:"project_name"`
	RecentActions []json.RawMessage `json:"recent_actions,omitempty"`
	CodeExcerpts  []CodeExcerpt     `json:"code_excerpts,omitempty"`
}

// DispatchOptions 是 dispatch 的选项；v3 只允许 mode = "learn"。
type DispatchOptions struct {
	Mode      string `json:"mode"`
	TimeoutMS *int   `json:"timeout_ms,omitempty"`
}

// Dispatch 是 dispatch 载荷的线形状。
type Dispatch struct {
	AnchorRef string          `json:"anchor_ref"`
	Anchor    json.RawMessage `json:"anchor"`
	Question  Question        `json:"question"`
	Context   Context         `json:"context"`
	Options   DispatchOptions `json:"options"`
}

// DispatchRequest 是校验后的 dispatch（含缺省填好的超时毫秒）。
type DispatchRequest struct {
	RequestID string
	AnchorRef string
	Anchor    json.RawMessage
	Question  Question
	Context   Context
	TimeoutMS int
}

// ParseDispatch 校验 dispatch 载荷并归一化缺省值；未知字段忽略，缺必填 / 类型错 / mode 非 learn 均报错。
func ParseDispatch(payload json.RawMessage) (DispatchRequest, error) {
	top, err := objectFields(payload, "dispatch payload")
	if err != nil {
		return DispatchRequest{}, err
	}
	anchorRef, err := requiredString(top, "anchor_ref", "dispatch", true)
	if err != nil {
		return DispatchRequest{}, err
	}
	anchorRaw, err := requiredField(top, "anchor", "dispatch")
	if err != nil {
		return DispatchRequest{}, err
	}
	anchorFields, err := objectFields(anchorRaw, "dispatch.anchor")
	if err != nil {
		return DispatchRequest{}, err
	}
	if _, err := requiredString(anchorFields, "editor", "dispatch.anchor", true); err != nil {
		return DispatchRequest{}, err
	}
	question, err := parseQuestion(top)
	if err != nil {
		return DispatchRequest{}, err
	}
	contextValue, err := parseContext(top)
	if err != nil {
		return DispatchRequest{}, err
	}
	timeoutMS, err := parseOptions(top)
	if err != nil {
		return DispatchRequest{}, err
	}
	return DispatchRequest{
		AnchorRef: anchorRef,
		Anchor:    append(json.RawMessage(nil), bytes.TrimSpace(anchorRaw)...),
		Question:  question,
		Context:   contextValue,
		TimeoutMS: timeoutMS,
	}, nil
}

func parseQuestion(top map[string]json.RawMessage) (Question, error) {
	raw, err := requiredField(top, "question", "dispatch")
	if err != nil {
		return Question{}, err
	}
	fields, err := objectFields(raw, "dispatch.question")
	if err != nil {
		return Question{}, err
	}
	text, err := requiredString(fields, "text", "dispatch.question", true)
	if err != nil {
		return Question{}, err
	}
	question := Question{Text: text}
	beatsRaw, ok := fields["beats"]
	if !ok {
		return question, nil
	}
	var beats []json.RawMessage
	if err := json.Unmarshal(beatsRaw, &beats); err != nil {
		return Question{}, errors.New("protocol: dispatch.question.beats must be an array")
	}
	if len(beats) > MaxQuestionBeats {
		return Question{}, fmt.Errorf("protocol: dispatch.question.beats has %d items, max %d", len(beats), MaxQuestionBeats)
	}
	for i, beat := range beats {
		what := fmt.Sprintf("dispatch.question.beats[%d]", i)
		beatFields, err := objectFields(beat, what)
		if err != nil {
			return Question{}, err
		}
		if _, err := requiredString(beatFields, "id", what, true); err != nil {
			return Question{}, err
		}
		if _, err := requiredString(beatFields, "text", what, false); err != nil {
			return Question{}, err
		}
	}
	question.Beats = beats
	return question, nil
}

func parseContext(top map[string]json.RawMessage) (Context, error) {
	raw, err := requiredField(top, "context", "dispatch")
	if err != nil {
		return Context{}, err
	}
	fields, err := objectFields(raw, "dispatch.context")
	if err != nil {
		return Context{}, err
	}
	editorVersion, err := requiredString(fields, "editor_version", "dispatch.context", false)
	if err != nil {
		return Context{}, err
	}
	projectName, err := requiredString(fields, "project_name", "dispatch.context", false)
	if err != nil {
		return Context{}, err
	}
	ctx := Context{EditorVersion: editorVersion, ProjectName: projectName}
	if actionsRaw, ok := fields["recent_actions"]; ok {
		var actions []json.RawMessage
		if err := json.Unmarshal(actionsRaw, &actions); err != nil {
			return Context{}, errors.New("protocol: dispatch.context.recent_actions must be an array")
		}
		for i, item := range actions {
			what := fmt.Sprintf("dispatch.context.recent_actions[%d]", i)
			itemFields, err := objectFields(item, what)
			if err != nil {
				return Context{}, err
			}
			if _, err := requiredString(itemFields, "name", what, false); err != nil {
				return Context{}, err
			}
		}
		ctx.RecentActions = actions
	}
	if excerptsRaw, ok := fields["code_excerpts"]; ok {
		var excerpts []CodeExcerpt
		if err := json.Unmarshal(excerptsRaw, &excerpts); err != nil {
			return Context{}, errors.New("protocol: dispatch.context.code_excerpts is malformed")
		}
		for i, excerpt := range excerpts {
			if excerpt.File == "" {
				return Context{}, fmt.Errorf("protocol: dispatch.context.code_excerpts[%d].file must be non-empty", i)
			}
			if excerpt.FirstLine < 1 {
				return Context{}, fmt.Errorf("protocol: dispatch.context.code_excerpts[%d].first_line must be >= 1", i)
			}
			if len(excerpt.Lines) < 1 || len(excerpt.Lines) > MaxCodeExcerptLines {
				return Context{}, fmt.Errorf("protocol: dispatch.context.code_excerpts[%d].lines must have 1-%d items", i, MaxCodeExcerptLines)
			}
		}
		ctx.CodeExcerpts = excerpts
	}
	return ctx, nil
}

func parseOptions(top map[string]json.RawMessage) (int, error) {
	raw, err := requiredField(top, "options", "dispatch")
	if err != nil {
		return 0, err
	}
	fields, err := objectFields(raw, "dispatch.options")
	if err != nil {
		return 0, err
	}
	mode, err := requiredString(fields, "mode", "dispatch.options", true)
	if err != nil {
		return 0, err
	}
	if mode != "learn" {
		return 0, fmt.Errorf("protocol: dispatch.options.mode must be \"learn\", got %q", mode)
	}
	timeoutMS := DefaultTimeoutMS
	if timeoutRaw, ok := fields["timeout_ms"]; ok {
		var parsed int
		if err := json.Unmarshal(timeoutRaw, &parsed); err != nil {
			return 0, errors.New("protocol: dispatch.options.timeout_ms must be an integer")
		}
		if parsed < 1 {
			return 0, errors.New("protocol: dispatch.options.timeout_ms must be >= 1")
		}
		timeoutMS = parsed
	}
	return timeoutMS, nil
}

// CompareSemver 按 SemVer 2.0 优先级比较两个版本（含预发布标签，忽略 +build 元数据）：
// 返回 -1 / 0 / 1；不是 x.y.z[-pre][+build] 时返回错误。
func CompareSemver(a, b string) (int, error) {
	va, err := parseSemver(a)
	if err != nil {
		return 0, err
	}
	vb, err := parseSemver(b)
	if err != nil {
		return 0, err
	}
	for i := 0; i < 3; i++ {
		if va.core[i] < vb.core[i] {
			return -1, nil
		}
		if va.core[i] > vb.core[i] {
			return 1, nil
		}
	}
	return comparePrerelease(va.pre, vb.pre), nil
}

type semver struct {
	core [3]int
	pre  []string
}

func parseSemver(value string) (semver, error) {
	var out semver
	invalid := func() (semver, error) {
		return semver{}, fmt.Errorf("protocol: invalid semver %q", value)
	}
	main := value
	if idx := strings.IndexByte(main, '+'); idx >= 0 {
		build := main[idx+1:]
		main = main[:idx]
		if build == "" || !validSemverIdentifiers(build, false) {
			return invalid()
		}
	}
	if idx := strings.IndexByte(main, '-'); idx >= 0 {
		pre := main[idx+1:]
		main = main[:idx]
		if pre == "" || !validSemverIdentifiers(pre, true) {
			return invalid()
		}
		out.pre = strings.Split(pre, ".")
	}
	parts := strings.Split(main, ".")
	if len(parts) != 3 {
		return invalid()
	}
	for i, part := range parts {
		if part == "" || (len(part) > 1 && part[0] == '0') {
			return invalid()
		}
		for _, r := range part {
			if r < '0' || r > '9' {
				return invalid()
			}
		}
		n, err := strconv.Atoi(part)
		if err != nil {
			return invalid()
		}
		out.core[i] = n
	}
	return out, nil
}

func validSemverIdentifiers(value string, rejectLeadingZero bool) bool {
	for _, ident := range strings.Split(value, ".") {
		if ident == "" {
			return false
		}
		numeric := true
		for _, r := range ident {
			if r < '0' || r > '9' {
				numeric = false
			}
			if !(r >= '0' && r <= '9') && !(r >= 'a' && r <= 'z') && !(r >= 'A' && r <= 'Z') && r != '-' {
				return false
			}
		}
		if numeric && rejectLeadingZero && len(ident) > 1 && ident[0] == '0' {
			return false
		}
	}
	return true
}

func comparePrerelease(a, b []string) int {
	if len(a) == 0 && len(b) == 0 {
		return 0
	}
	if len(a) == 0 {
		return 1
	}
	if len(b) == 0 {
		return -1
	}
	for i := 0; i < len(a) && i < len(b); i++ {
		if a[i] == b[i] {
			continue
		}
		aNum, bNum := isAllDigits(a[i]), isAllDigits(b[i])
		switch {
		case aNum && bNum:
			av, _ := strconv.Atoi(a[i])
			bv, _ := strconv.Atoi(b[i])
			if av < bv {
				return -1
			}
			return 1
		case aNum:
			return -1
		case bNum:
			return 1
		default:
			return strings.Compare(a[i], b[i])
		}
	}
	if len(a) < len(b) {
		return -1
	}
	if len(a) > len(b) {
		return 1
	}
	return 0
}

func isAllDigits(value string) bool {
	for _, r := range value {
		if r < '0' || r > '9' {
			return false
		}
	}
	return true
}

func requiredString(fields map[string]json.RawMessage, key, what string, nonEmpty bool) (string, error) {
	raw, err := requiredField(fields, key, what)
	if err != nil {
		return "", err
	}
	value, err := decodeString(raw, what+"."+key)
	if err != nil {
		return "", err
	}
	if nonEmpty && strings.TrimSpace(value) == "" {
		return "", fmt.Errorf("protocol: %s.%s must be non-empty", what, key)
	}
	return value, nil
}

func objectFields(raw json.RawMessage, what string) (map[string]json.RawMessage, error) {
	trimmed := bytes.TrimSpace(raw)
	if len(trimmed) == 0 || trimmed[0] != '{' {
		return nil, fmt.Errorf("protocol: %s must be a JSON object", what)
	}
	var fields map[string]json.RawMessage
	if err := json.Unmarshal(trimmed, &fields); err != nil {
		return nil, fmt.Errorf("protocol: %s: %w", what, err)
	}
	if fields == nil {
		return nil, fmt.Errorf("protocol: %s must be a JSON object", what)
	}
	return fields, nil
}

func requiredField(fields map[string]json.RawMessage, key, what string) (json.RawMessage, error) {
	raw, ok := fields[key]
	if !ok {
		return nil, fmt.Errorf("protocol: %s missing %s", what, key)
	}
	return raw, nil
}

func decodeString(raw json.RawMessage, what string) (string, error) {
	var value string
	if err := json.Unmarshal(raw, &value); err != nil {
		return "", fmt.Errorf("protocol: %s must be a string", what)
	}
	return value, nil
}

func isJSONObject(raw json.RawMessage) bool {
	trimmed := bytes.TrimSpace(raw)
	return len(trimmed) > 0 && trimmed[0] == '{' && json.Valid(trimmed)
}
