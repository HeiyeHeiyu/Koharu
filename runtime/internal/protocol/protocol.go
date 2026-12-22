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

// Valid 报告错误码是否在封闭集合内。
func (c ErrorCode) Valid() bool {
	switch c {
	case ErrUnauthorized, ErrProtocolIncompatible, ErrInvalidRequest, ErrUnavailable,
		ErrTimeout, ErrCancelled, ErrAgentFailed, ErrInternal:
		return true
	default:
		return false
	}
}

// 消息类型。
const (
	TypeHello    = "hello"
	TypeHelloOK  = "hello_ok"
	TypeDispatch = "dispatch"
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
	typeRaw, err := requiredField(fields, "type", "message")
	if err != nil {
		return Envelope{}, err
	}
	msgType, err := decodeString(typeRaw, "type")
	if err != nil {
		return Envelope{}, err
	}
	if strings.TrimSpace(msgType) == "" {
		return Envelope{}, errors.New("protocol: type must be non-empty")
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

// ParseHello 解析 hello 载荷；三个字段都必须存在且类型正确。
func ParseHello(payload json.RawMessage) (HelloPayload, error) {
	fields, err := objectFields(payload, "hello payload")
	if err != nil {
		return HelloPayload{}, err
	}
	var hello HelloPayload
	tokenRaw, err := requiredField(fields, "token", "hello")
	if err != nil {
		return HelloPayload{}, err
	}
	if hello.Token, err = decodeString(tokenRaw, "hello.token"); err != nil {
		return HelloPayload{}, err
	}
	runtimeRaw, err := requiredField(fields, "runtime", "hello")
	if err != nil {
		return HelloPayload{}, err
	}
	if hello.Runtime, err = decodeString(runtimeRaw, "hello.runtime"); err != nil {
		return HelloPayload{}, err
	}
	protocolRaw, err := requiredField(fields, "protocol", "hello")
	if err != nil {
		return HelloPayload{}, err
	}
	if err := json.Unmarshal(protocolRaw, &hello.Protocol); err != nil {
		return HelloPayload{}, errors.New("protocol: hello.protocol must be an integer")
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
	targetRaw, err := requiredField(fields, "target", "cancel")
	if err != nil {
		return CancelPayload{}, err
	}
	target, err := decodeString(targetRaw, "cancel.target")
	if err != nil {
		return CancelPayload{}, err
	}
	if target == "" {
		return CancelPayload{}, errors.New("protocol: cancel.target must be non-empty")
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
type Output struct {
	Kind      string `json:"kind"`
	AnchorRef string `json:"anchor_ref"`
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
	anchorRefRaw, err := requiredField(top, "anchor_ref", "dispatch")
	if err != nil {
		return DispatchRequest{}, err
	}
	anchorRef, err := decodeString(anchorRefRaw, "dispatch.anchor_ref")
	if err != nil {
		return DispatchRequest{}, err
	}
	if anchorRef == "" {
		return DispatchRequest{}, errors.New("protocol: dispatch.anchor_ref must be non-empty")
	}
	anchorRaw, err := requiredField(top, "anchor", "dispatch")
	if err != nil {
		return DispatchRequest{}, err
	}
	anchorFields, err := objectFields(anchorRaw, "dispatch.anchor")
	if err != nil {
		return DispatchRequest{}, err
	}
	editorRaw, err := requiredField(anchorFields, "editor", "dispatch.anchor")
	if err != nil {
		return DispatchRequest{}, err
	}
	editor, err := decodeString(editorRaw, "dispatch.anchor.editor")
	if err != nil {
		return DispatchRequest{}, err
	}
	if editor == "" {
		return DispatchRequest{}, errors.New("protocol: dispatch.anchor.editor must be non-empty")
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
	textRaw, err := requiredField(fields, "text", "dispatch.question")
	if err != nil {
		return Question{}, err
	}
	text, err := decodeString(textRaw, "dispatch.question.text")
	if err != nil {
		return Question{}, err
	}
	if text == "" {
		return Question{}, errors.New("protocol: dispatch.question.text must be non-empty")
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
		beatFields, err := objectFields(beat, fmt.Sprintf("dispatch.question.beats[%d]", i))
		if err != nil {
			return Question{}, err
		}
		idRaw, err := requiredField(beatFields, "id", fmt.Sprintf("dispatch.question.beats[%d]", i))
		if err != nil {
			return Question{}, err
		}
		if _, err := decodeString(idRaw, fmt.Sprintf("dispatch.question.beats[%d].id", i)); err != nil {
			return Question{}, err
		}
		beatTextRaw, err := requiredField(beatFields, "text", fmt.Sprintf("dispatch.question.beats[%d]", i))
		if err != nil {
			return Question{}, err
		}
		if _, err := decodeString(beatTextRaw, fmt.Sprintf("dispatch.question.beats[%d].text", i)); err != nil {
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
	editorVersionRaw, err := requiredField(fields, "editor_version", "dispatch.context")
	if err != nil {
		return Context{}, err
	}
	editorVersion, err := decodeString(editorVersionRaw, "dispatch.context.editor_version")
	if err != nil {
		return Context{}, err
	}
	projectNameRaw, err := requiredField(fields, "project_name", "dispatch.context")
	if err != nil {
		return Context{}, err
	}
	projectName, err := decodeString(projectNameRaw, "dispatch.context.project_name")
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
			itemFields, err := objectFields(item, fmt.Sprintf("dispatch.context.recent_actions[%d]", i))
			if err != nil {
				return Context{}, err
			}
			nameRaw, err := requiredField(itemFields, "name", fmt.Sprintf("dispatch.context.recent_actions[%d]", i))
			if err != nil {
				return Context{}, err
			}
			if _, err := decodeString(nameRaw, fmt.Sprintf("dispatch.context.recent_actions[%d].name", i)); err != nil {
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
	modeRaw, err := requiredField(fields, "mode", "dispatch.options")
	if err != nil {
		return 0, err
	}
	mode, err := decodeString(modeRaw, "dispatch.options.mode")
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

// CompareSemver 比较两个 x.y.z 版本：返回 -1 / 0 / 1；不是纯 x.y.z 时返回错误。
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
		if va[i] < vb[i] {
			return -1, nil
		}
		if va[i] > vb[i] {
			return 1, nil
		}
	}
	return 0, nil
}

func parseSemver(value string) ([3]int, error) {
	var out [3]int
	parts := strings.Split(value, ".")
	if len(parts) != 3 {
		return out, fmt.Errorf("protocol: invalid semver %q", value)
	}
	for i, part := range parts {
		if part == "" || (len(part) > 1 && part[0] == '0') {
			return out, fmt.Errorf("protocol: invalid semver %q", value)
		}
		for _, r := range part {
			if r < '0' || r > '9' {
				return out, fmt.Errorf("protocol: invalid semver %q", value)
			}
		}
		n, err := strconv.Atoi(part)
		if err != nil {
			return out, fmt.Errorf("protocol: invalid semver %q", value)
		}
		out[i] = n
	}
	return out, nil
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
