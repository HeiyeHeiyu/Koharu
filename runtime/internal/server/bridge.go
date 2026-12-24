package server

import (
	"context"
	"crypto/rand"
	"crypto/subtle"
	"encoding/hex"
	"encoding/json"
	"net/http"
	"strings"
	"sync"
	"sync/atomic"
	"time"

	"github.com/coder/websocket"

	"github.com/HeiyeHeiyu/koharu/runtime/internal/answer"
	"github.com/HeiyeHeiyu/koharu/runtime/internal/finder"
	"github.com/HeiyeHeiyu/koharu/runtime/internal/logging"
	"github.com/HeiyeHeiyu/koharu/runtime/internal/protocol"
)

const (
	// BridgeVersion 是 /bridge 独立协议号（bridge: 1），不复用 Godot 侧 protocol: 1。
	BridgeVersion = 1
	// DefaultMinBridgePluginVersion 是桥 hello 可接受的最低 opencode 插件版本。
	DefaultMinBridgePluginVersion  = "0.1.0"
	defaultBridgeHeartbeatInterval = 15 * time.Second
	defaultBridgeHeartbeatTimeout  = 30 * time.Second
	bridgeCancelWriteTimeout       = 1 * time.Second
)

type bridgeHelloPayload struct {
	Token          string `json:"token"`
	Bridge         int    `json:"bridge"`
	PluginVersion  string `json:"plugin_version"`
	DesktopVersion string `json:"desktop_version"`
}

type bridgeHelloOKPayload struct {
	Runtime string `json:"runtime"`
	Bridge  int    `json:"bridge"`
}

type bridgeAskPayload struct {
	RequestID  string `json:"request_id"`
	ProjectDir string `json:"project_dir"`
	SessionID  string `json:"session_id,omitempty"`
	Prompt     string `json:"prompt"`
	Agent      string `json:"agent"`
}

type bridgeAnswerPayload struct {
	RequestID string `json:"request_id"`
	Text      string `json:"text"`
	Finish    string `json:"finish"`
	SessionID string `json:"session_id"`
	MessageID string `json:"message_id"`
}

type bridgeErrorPayload struct {
	RequestID string `json:"request_id,omitempty"`
	Code      string `json:"code"`
	Message   string `json:"message,omitempty"`
}

type bridgeCancelPayload struct {
	RequestID string `json:"request_id"`
}

type bridgeSessionChangedPayload struct {
	ProjectDir string `json:"project_dir"`
	SessionID  string `json:"session_id"`
}

type bridgeFlight struct {
	requestID  string
	godotID    string
	projectDir string
	b          *bridgeConn
	replyCh    chan bridgeReply
}

type bridgeReply struct {
	isAnswer bool
	answer   bridgeAnswerPayload
	errCode  string
}

type bridgeAttemptOutcome struct {
	result protocol.ResultPayload
	err    error
	retry  bool
}

type bridgeHub struct {
	s            *Server
	token        string
	projectDir   string
	minPluginVer string
	beatInterval time.Duration
	beatTimeout  time.Duration

	mu           sync.Mutex
	conns        map[*bridgeConn]struct{}
	active       *bridgeConn
	sessions     map[string]string
	flights      map[string]*bridgeFlight
	byGodot      map[string]*bridgeFlight
	innerCancels map[string]context.CancelFunc
	sem          chan struct{}
}

func newBridgeHub(s *Server, cfg Config) *bridgeHub {
	token := cfg.BridgeToken
	if token == "" {
		token = generateBridgeToken()
	}
	minVer := cfg.MinBridgePluginVersion
	if minVer == "" {
		minVer = DefaultMinBridgePluginVersion
	}
	interval := cfg.BridgeHeartbeatInterval
	if interval <= 0 {
		interval = defaultBridgeHeartbeatInterval
	}
	timeout := cfg.BridgeHeartbeatTimeout
	if timeout <= 0 {
		timeout = defaultBridgeHeartbeatTimeout
	}
	return &bridgeHub{
		s:            s,
		token:        token,
		projectDir:   NormalizeProjectDir(cfg.ProjectDir),
		minPluginVer: minVer,
		beatInterval: interval,
		beatTimeout:  timeout,
		conns:        make(map[*bridgeConn]struct{}),
		sessions:     make(map[string]string),
		flights:      make(map[string]*bridgeFlight),
		byGodot:      make(map[string]*bridgeFlight),
		innerCancels: make(map[string]context.CancelFunc),
		sem:          make(chan struct{}, 1),
	}
}

func generateBridgeToken() string {
	var buf [32]byte
	if _, err := rand.Read(buf[:]); err != nil {
		// 门票必须来自 CSPRNG：失败关闭，绝不回退到可预测的时间戳。
		panic("server: crypto/rand failed for bridge token")
	}
	return hex.EncodeToString(buf[:])
}

// Dispatch 把一次 Godot dispatch 交给已就绪的桥：固定 plan agent，经 answer 包组装 prompt，
// 会话解析 / 建会话 / 会话失效重建由桥侧插件在一次 ask 内完成；若桥仍回报会话失效码，runtime
// 额外清缓存并重发一次不带 session_id 的 ask。回答文本交 answer.ParseAnswer / NormalizeOutput 归一化。
//
// 并发契约（防 CancelFlight 与注册竞态）：
//   - 锁序恒为 h.mu -> b.writeMu，不在别处反序嵌套。
//   - innerCancel 登记在 h.innerCancels，defer 移除；CancelFlight 在同一 h.mu 临界区内调 innerCancel 并摘 byGodot。
//     因此 CancelFlight 若先拿锁，下一轮循环看到 innerCtx.Err() != nil 绝不会再发 ask；
//     若注册先发方先拿锁，ask 在持 b.writeMu 期间写出，CancelFlight 必等其写完后再写 cancel，且已摘除地图项。
func (h *bridgeHub) Dispatch(ctx context.Context, req protocol.DispatchRequest) (protocol.ResultPayload, error) {
	return h.runAsk(ctx, req.RequestID, answer.BuildPrompt(req), func(text string, truncated bool) (protocol.Output, error) {
		parsed := answer.ParseAnswer(text, truncated, h.s.log)
		return answer.NormalizeOutput(req.AnchorRef, parsed)
	})
}

// Find 把一次 find 请求经桥 ask（固定 plan agent）发给 opencode 项目会话：
// prompt 由 finder.BuildPrompt 组装；桥回答交 finder.ParseCandidates 归一化为 output.kind = "finder"
// （不带 anchor_ref）；空文本 / 解析失败回 agent_failed。会话缓存、单飞、超时取消与 CancelFlight 与 dispatch 共用。
func (h *bridgeHub) Find(ctx context.Context, req protocol.FindRequest) (protocol.ResultPayload, error) {
	return h.runAsk(ctx, req.RequestID, finder.BuildPrompt(req), func(text string, _ bool) (protocol.Output, error) {
		payload, stats, err := finder.ParseCandidates(text, req.Entries)
		if err != nil {
			return protocol.Output{}, err
		}
		h.s.log.Info("find_candidates",
			logging.Int("candidates", int64(stats.Candidates)),
			logging.Int("catalog", int64(stats.Catalog)),
			logging.Int("model", int64(stats.Model)),
			logging.Int("dropped", int64(stats.Dropped)),
		)
		return protocol.Output{Kind: protocol.KindFinder, Payload: payload}, nil
	})
}

// bridgeTextParser 把桥 answer 正文解析归一化为 protocol.Output（不附带 session，由桥层统一填）。
type bridgeTextParser func(text string, truncated bool) (protocol.Output, error)

// runAsk 是 dispatch 与 find 共用的桥 ask 通道：桥单飞兜底 + innerCancel 注册 + 会话失效清缓存重试一次。
func (h *bridgeHub) runAsk(ctx context.Context, requestID string, prompt string, parse bridgeTextParser) (protocol.ResultPayload, error) {
	// 桥单飞兜底：真实拓扑每 runtime 只连一个 Godot /ws 连接，/ws 本地单飞已直接回 busy 不进桥；
	// 此处 sem 只防异常多连接时桥上并发出现两条 ask，且等待受自身 ctx 超时 / 取消约束。
	select {
	case h.sem <- struct{}{}:
		defer func() { <-h.sem }()
	case <-ctx.Done():
		return protocol.ResultPayload{}, ctx.Err()
	}

	innerCtx, innerCancel := context.WithCancel(ctx)
	if requestID != "" {
		h.mu.Lock()
		h.innerCancels[requestID] = innerCancel
		h.mu.Unlock()
	}
	defer func() {
		innerCancel()
		if requestID != "" {
			h.mu.Lock()
			delete(h.innerCancels, requestID)
			h.mu.Unlock()
		}
	}()

	projectDir := h.projectDir
	for attempt := 0; attempt < 2; attempt++ {
		bf, err := h.sendAsk(innerCtx, requestID, projectDir, prompt)
		if err != nil {
			return protocol.ResultPayload{}, err
		}
		outcome := h.awaitBridgeReply(innerCtx, bf.b, bf, attempt, parse)
		if outcome.retry {
			h.mu.Lock()
			delete(h.sessions, projectDir)
			h.mu.Unlock()
			continue
		}
		return outcome.result, outcome.err
	}
	return protocol.ResultPayload{}, &AdapterError{Code: protocol.ErrAgentFailed, Message: protocol.ErrAgentFailed.DefaultMessage()}
}

// sendAsk 在锁序 h.mu -> b.writeMu 下原子完成「检查取消 → 查会话缓存 → 登记在飞 → 写出 ask」。
func (h *bridgeHub) sendAsk(ctx context.Context, godotRequestID, projectDir, prompt string) (*bridgeFlight, error) {
	h.mu.Lock()
	if err := ctx.Err(); err != nil {
		h.mu.Unlock()
		return nil, err
	}
	b := h.active
	sessionID := h.sessions[projectDir]
	if b == nil {
		h.mu.Unlock()
		return nil, &AdapterError{Code: protocol.ErrUnavailable, Message: protocol.ErrUnavailable.DefaultMessage()}
	}
	bf := &bridgeFlight{
		requestID:  newBridgeRequestID(),
		godotID:    godotRequestID,
		projectDir: projectDir,
		b:          b,
		replyCh:    make(chan bridgeReply, 1),
	}
	h.flights[bf.requestID] = bf
	if bf.godotID != "" {
		h.byGodot[bf.godotID] = bf
	}
	b.writeMu.Lock()
	h.mu.Unlock()

	askPayload := bridgeAskPayload{
		RequestID:  bf.requestID,
		ProjectDir: projectDir,
		SessionID:  sessionID,
		Prompt:     prompt,
		Agent:      "plan",
	}
	err := writeEnvelopeWSLocked(b.ctx, b.ws, writeTimeout, bf.requestID, "ask", askPayload)
	b.writeMu.Unlock()
	if err != nil {
		h.removeFlight(bf)
		b.close()
		return nil, &AdapterError{Code: protocol.ErrUnavailable, Message: protocol.ErrUnavailable.DefaultMessage()}
	}
	return bf, nil
}

func (h *bridgeHub) awaitBridgeReply(ctx context.Context, b *bridgeConn, bf *bridgeFlight, attempt int, parse bridgeTextParser) bridgeAttemptOutcome {
	agentFailed := bridgeAttemptOutcome{err: &AdapterError{Code: protocol.ErrAgentFailed, Message: protocol.ErrAgentFailed.DefaultMessage()}}
	unavailable := bridgeAttemptOutcome{err: &AdapterError{Code: protocol.ErrUnavailable, Message: protocol.ErrUnavailable.DefaultMessage()}}

	handleReply := func(rep bridgeReply) bridgeAttemptOutcome {
		h.removeFlight(bf)
		if rep.isAnswer {
			if rep.answer.SessionID != "" {
				h.mu.Lock()
				h.sessions[bf.projectDir] = rep.answer.SessionID
				h.mu.Unlock()
			}
			out, err := parse(rep.answer.Text, rep.answer.Finish == "length")
			if err != nil {
				return agentFailed
			}
			var sessionRef *protocol.SessionRef
			if rep.answer.SessionID != "" {
				sessionRef = &protocol.SessionRef{ID: rep.answer.SessionID, MessageID: rep.answer.MessageID}
			}
			return bridgeAttemptOutcome{result: protocol.ResultPayload{Output: out, Session: sessionRef}}
		}
		if isSessionInvalidCode(rep.errCode) && attempt == 0 {
			return bridgeAttemptOutcome{retry: true}
		}
		if protocol.ErrorCode(rep.errCode) == protocol.ErrUnavailable {
			return unavailable
		}
		return agentFailed
	}

	select {
	case rep := <-bf.replyCh:
		return handleReply(rep)

	case <-b.doneCh:
		// 桥在关闭前刚送来的回包优先（读循环先收 answer 再收到 close 时，replyCh 可能已就绪）。
		select {
		case rep := <-bf.replyCh:
			return handleReply(rep)
		default:
		}
		h.removeFlight(bf)
		// 在飞期间桥断开：若 ctx 已先取消（Godot 断开 / 超时 / cancel），交 ctx 分支处理终态。
		if ctx.Err() != nil {
			return bridgeAttemptOutcome{err: ctx.Err()}
		}
		return unavailable

	case <-ctx.Done():
		// 不在这里摘 byGodot，也不在这里写桥 cancel：runFlight 先把 timeout / cancelled 发给 Godot，
		// 再调 CancelFlight 从 byGodot 摘出 bf 并向桥写 cancel。bridge cancel 仍只由 CancelFlight 写一次。
		return bridgeAttemptOutcome{err: ctx.Err()}
	}
}

// CancelFlight 实现 FlightCanceller：在 runFlight 已给 Godot 发完终态并释放 /ws 单飞后调用。
// 尽力向桥发 cancel（不等回包），并把 request_id 从在飞表移除以忽略迟到 answer。
func (h *bridgeHub) CancelFlight(godotID string) {
	if godotID == "" {
		return
	}
	h.mu.Lock()
	if ic := h.innerCancels[godotID]; ic != nil {
		ic() // 同一 h.mu 临界区内取消 innerCtx：尚未登记的后续轮次会在 sendAsk 入口看到并放弃。
	}
	bf := h.byGodot[godotID]
	if bf == nil {
		h.mu.Unlock()
		return
	}
	delete(h.byGodot, godotID)
	if h.flights[bf.requestID] == bf {
		delete(h.flights, bf.requestID)
	}
	b := bf.b
	b.writeMu.Lock()
	h.mu.Unlock()

	// 用 Background 而非 b.ctx 作超时父级：停机 / 桥上下文收尾时尽力把 cancel 写出去。
	_ = writeEnvelopeWSLocked(context.Background(), b.ws, bridgeCancelWriteTimeout, "", "cancel", bridgeCancelPayload{RequestID: bf.requestID})
	b.writeMu.Unlock()
}

func (h *bridgeHub) removeFlight(bf *bridgeFlight) {
	h.mu.Lock()
	if h.flights[bf.requestID] == bf {
		delete(h.flights, bf.requestID)
	}
	if bf.godotID != "" && h.byGodot[bf.godotID] == bf {
		delete(h.byGodot, bf.godotID)
	}
	h.mu.Unlock()
}

func isSessionInvalidCode(code string) bool {
	switch strings.ToLower(strings.TrimSpace(code)) {
	case "session_not_found", "session_invalid", "session_expired", "session_missing", "invalid_session":
		return true
	}
	return false
}

func newBridgeRequestID() string {
	var buf [16]byte
	if _, err := rand.Read(buf[:]); err != nil {
		panic("server: crypto/rand failed for bridge request id")
	}
	return hex.EncodeToString(buf[:])
}

func (h *bridgeHub) closeAll() {
	h.mu.Lock()
	conns := make([]*bridgeConn, 0, len(h.conns))
	for b := range h.conns {
		conns = append(conns, b)
	}
	h.mu.Unlock()
	for _, b := range conns {
		b.close()
	}
}

type bridgeConn struct {
	hub       *bridgeHub
	ws        *websocket.Conn
	ctx       context.Context
	cancel    context.CancelFunc
	writeMu   sync.Mutex
	doneCh    chan struct{}
	closeOnce sync.Once
	lastBeat  atomic.Int64
}

func (s *Server) handleBridgeWS(w http.ResponseWriter, r *http.Request) {
	ws, err := websocket.Accept(w, r, nil)
	if err != nil {
		s.log.Info("bridge_accept_failed")
		return
	}
	ws.SetReadLimit(protocol.MaxMessageBytes)
	ctx, cancel := context.WithCancel(context.Background())
	b := &bridgeConn{hub: s.bridge, ws: ws, ctx: ctx, cancel: cancel, doneCh: make(chan struct{})}
	h := s.bridge
	h.mu.Lock()
	h.conns[b] = struct{}{}
	h.mu.Unlock()
	defer func() {
		h.detachBridge(b)
		b.close()
		ws.CloseNow()
	}()

	helloCtx, cancelHello := context.WithTimeout(b.ctx, s.cfg.HelloTimeout)
	env, err := b.read(helloCtx)
	cancelHello()
	if err != nil {
		s.log.Info("bridge_handshake_rejected", logging.Str("reason", "no_hello"))
		return
	}
	if env.Type != protocol.TypeHello {
		s.log.Info("bridge_handshake_rejected", logging.Str("reason", "expected_hello"))
		_ = b.send(env.ID, protocol.TypeError, protocol.ErrorPayload{Code: protocol.ErrInvalidRequest, Message: protocol.ErrInvalidRequest.DefaultMessage()})
		b.closeWithTimeout(websocket.StatusPolicyViolation, "expected hello")
		return
	}
	var hello bridgeHelloPayload
	if err := json.Unmarshal(env.Payload, &hello); err != nil {
		s.log.Info("bridge_handshake_rejected", logging.Str("reason", "malformed_hello"))
		_ = b.send(env.ID, protocol.TypeError, protocol.ErrorPayload{Code: protocol.ErrInvalidRequest, Message: protocol.ErrInvalidRequest.DefaultMessage()})
		b.closeWithTimeout(websocket.StatusPolicyViolation, "malformed hello")
		return
	}
	if code := h.checkBridgeHello(hello); code != "" {
		s.log.Info("bridge_handshake_rejected", logging.Str("reason", string(code)))
		_ = b.send(env.ID, protocol.TypeError, protocol.ErrorPayload{Code: code, Message: code.DefaultMessage()})
		b.closeWithTimeout(websocket.StatusPolicyViolation, string(code))
		return
	}
	if err := b.send(env.ID, protocol.TypeHelloOK, bridgeHelloOKPayload{Runtime: s.cfg.RuntimeVersion, Bridge: BridgeVersion}); err != nil {
		s.log.Info("bridge_closed", logging.Str("reason", "hello_ok_failed"))
		return
	}
	h.attachBridge(b)
	go h.runBridgeHeartbeat(b)

	for {
		env, err := b.read(b.ctx)
		if err != nil {
			return
		}
		switch env.Type {
		case protocol.TypePing:
			b.touchBeat()
			if err := b.send(env.ID, protocol.TypePong, protocol.EmptyPayload{}); err != nil {
				return
			}
		case protocol.TypePong:
			b.touchBeat()
		case "answer":
			var ans bridgeAnswerPayload
			if err := json.Unmarshal(env.Payload, &ans); err != nil {
				s.log.Info("bridge_message_ignored", logging.Str("reason", "malformed_answer"))
				continue
			}
			if ans.RequestID == "" {
				ans.RequestID = env.ID
			}
			h.routeBridgeReply(b, ans.RequestID, bridgeReply{isAnswer: true, answer: ans})
		case protocol.TypeError:
			var bp bridgeErrorPayload
			if err := json.Unmarshal(env.Payload, &bp); err != nil || bp.Code == "" {
				s.log.Info("bridge_message_ignored", logging.Str("reason", "malformed_error"))
				continue
			}
			if bp.RequestID == "" {
				bp.RequestID = env.ID
			}
			if !h.routeBridgeReply(b, bp.RequestID, bridgeReply{errCode: bp.Code}) {
				// 只记桥错误码，不记桥 message（可能夹带模型 / 账号诊断内容）。
				s.log.Info("bridge_error_unmatched", logging.Str("code", bp.Code))
			}
		case "session_changed":
			var sc bridgeSessionChangedPayload
			if err := json.Unmarshal(env.Payload, &sc); err != nil || sc.SessionID == "" {
				continue
			}
			dir := NormalizeProjectDir(sc.ProjectDir)
			if dir == "" {
				continue
			}
			h.mu.Lock()
			h.sessions[dir] = sc.SessionID
			h.mu.Unlock()
			s.log.Info("bridge_session_changed")
		default:
			// 宽容读：忽略未知桥消息。
			s.log.Info("bridge_unknown_message", logging.Str("type", env.Type))
		}
	}
}

func (h *bridgeHub) checkBridgeHello(hello bridgeHelloPayload) protocol.ErrorCode {
	if h.token == "" || hello.Token == "" || subtle.ConstantTimeCompare([]byte(hello.Token), []byte(h.token)) != 1 {
		return protocol.ErrUnauthorized
	}
	if hello.Bridge != BridgeVersion {
		return protocol.ErrProtocolIncompatible
	}
	if hello.PluginVersion == "" {
		return protocol.ErrProtocolIncompatible
	}
	cmp, err := protocol.CompareSemver(hello.PluginVersion, h.minPluginVer)
	if err != nil || cmp < 0 {
		return protocol.ErrProtocolIncompatible
	}
	return ""
}

func (h *bridgeHub) attachBridge(b *bridgeConn) {
	b.lastBeat.Store(time.Now().UnixNano())
	h.mu.Lock()
	prev := h.active
	h.active = b
	h.mu.Unlock()
	if prev != nil && prev != b {
		prev.close()
	}
	h.s.log.Info("bridge_ready", logging.Int("bridge", BridgeVersion))
}

func (h *bridgeHub) detachBridge(b *bridgeConn) {
	h.mu.Lock()
	delete(h.conns, b)
	if h.active == b {
		h.active = nil
	}
	h.mu.Unlock()
}

func (h *bridgeHub) routeBridgeReply(b *bridgeConn, requestID string, reply bridgeReply) bool {
	if requestID == "" {
		return false
	}
	h.mu.Lock()
	f := h.flights[requestID]
	if f == nil || f.b != b {
		h.mu.Unlock()
		return false
	}
	delete(h.flights, requestID)
	delete(h.byGodot, f.godotID)
	h.mu.Unlock()
	f.replyCh <- reply
	return true
}

func (h *bridgeHub) runBridgeHeartbeat(b *bridgeConn) {
	ticker := time.NewTicker(h.beatInterval)
	defer ticker.Stop()
	for {
		select {
		case <-b.ctx.Done():
			return
		case <-ticker.C:
			last := time.Unix(0, b.lastBeat.Load())
			if time.Since(last) > h.beatTimeout {
				h.s.log.Info("bridge_heartbeat_timeout")
				b.close()
				return
			}
			if err := b.send("", protocol.TypePing, protocol.EmptyPayload{}); err != nil {
				b.close()
				return
			}
		}
	}
}

func (b *bridgeConn) touchBeat() {
	b.lastBeat.Store(time.Now().UnixNano())
}

func (b *bridgeConn) read(ctx context.Context) (protocol.Envelope, error) {
	return readEnvelopeWS(b.ws, ctx)
}

func (b *bridgeConn) send(id, msgType string, payload any) error {
	return writeEnvelopeWS(b.ctx, b.ws, &b.writeMu, writeTimeout, id, msgType, payload)
}

func (b *bridgeConn) close() {
	b.closeWithTimeout(websocket.StatusGoingAway, "bridge closed")
}

func (b *bridgeConn) closeWithTimeout(code websocket.StatusCode, reason string) {
	b.closeOnce.Do(func() {
		close(b.doneCh)
		b.cancel()
		closeWSWithTimeout(b.ws, code, reason)
	})
}

func closeWSWithTimeout(ws *websocket.Conn, code websocket.StatusCode, reason string) {
	done := make(chan struct{})
	go func() {
		_ = ws.Close(code, reason)
		close(done)
	}()
	select {
	case <-done:
	case <-time.After(closeWait):
	}
}
