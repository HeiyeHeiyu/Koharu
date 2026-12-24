// Package server 实现 /ws 的 WebSocket 传输、握手、单飞与终态响应。
package server

import (
	"context"
	"crypto/subtle"
	"errors"
	"fmt"
	"io"
	"net/http"
	"strconv"
	"sync"
	"time"

	"github.com/coder/websocket"

	"github.com/HeiyeHeiyu/koharu/runtime/internal/logging"
	"github.com/HeiyeHeiyu/koharu/runtime/internal/protocol"
)

const (
	defaultHelloTimeout = 5 * time.Second
	writeTimeout        = 5 * time.Second
	closeWait           = 200 * time.Millisecond
)

// Adapter 是一次 dispatch 的真正答复者（v3 起是 opencode 桥；底座里默认是回 unavailable 的占位）。
type Adapter interface {
	Dispatch(ctx context.Context, req protocol.DispatchRequest) (protocol.ResultPayload, error)
}

// Finder 是适配器的可选接口：实现它的适配器支持处理 find 消息；未实现时 find 直接回 unavailable。
type Finder interface {
	Find(ctx context.Context, req protocol.FindRequest) (protocol.ResultPayload, error)
}

// FlightCanceller 是适配器的可选接口：runFlight 在给 Godot 发完 timeout / cancelled 终态并释放
// /ws 单飞后调用（桥断开 / 停机无回执时也在释放单飞后调用），保证「先回 Godot、再向桥 cancel」的顺序。
type FlightCanceller interface {
	CancelFlight(godotRequestID string)
}

// AdapterError 让适配器给出协议错误码；Message 只作诊断，不直接展示给用户。
type AdapterError struct {
	Code    protocol.ErrorCode
	Message string
}

func (e *AdapterError) Error() string {
	if e == nil {
		return ""
	}
	if e.Message != "" {
		return fmt.Sprintf("%s: %s", e.Code, e.Message)
	}
	return string(e.Code)
}

// Config 是服务器装配参数。
type Config struct {
	Token          string
	RuntimeVersion string
	Adapter        Adapter
	Logger         *logging.Logger
	HelloTimeout   time.Duration
	OnShutdown     func()

	// BridgeToken 是 /bridge 专用门票（与 Godot Token 分开）；留空自动生成。
	BridgeToken string
	// ProjectDir 是 KOHARU_PROJECT_DIR 传入的规范化项目根。
	ProjectDir string
	// MinBridgePluginVersion 是桥插件最低版本（缺省 0.1.0）。
	MinBridgePluginVersion string
	// BridgeHeartbeatInterval / BridgeHeartbeatTimeout 缺省 15s / 30s，测试可缩短。
	BridgeHeartbeatInterval time.Duration
	BridgeHeartbeatTimeout  time.Duration
}

// Server 持有连接集合与停机回调；Handler 提供 /ws 与 /bridge 端点。
type Server struct {
	cfg          Config
	log          *logging.Logger
	bridge       *bridgeHub
	mu           sync.Mutex
	conns        map[*conn]struct{}
	shutdownOnce sync.Once
}

// New 创建服务器并补齐默认值。Adapter 为 nil 时默认接 /bridge 桥适配器（桥未就绪回 unavailable）。
func New(cfg Config) *Server {
	s := &Server{cfg: cfg, log: cfg.Logger, conns: make(map[*conn]struct{})}
	if cfg.Logger == nil {
		cfg.Logger = logging.New(io.Discard)
		s.log = cfg.Logger
	}
	if cfg.HelloTimeout <= 0 {
		cfg.HelloTimeout = defaultHelloTimeout
	}
	if cfg.RuntimeVersion == "" {
		cfg.RuntimeVersion = "0.0.0"
	}
	s.cfg = cfg
	s.bridge = newBridgeHub(s, cfg)
	if s.cfg.Adapter == nil {
		s.cfg.Adapter = s.bridge
	}
	return s
}

// BridgeToken 返回本次运行 /bridge 的专用随机门票（供发现文件使用；不写日志）。
func (s *Server) BridgeToken() string {
	return s.bridge.token
}

// Handler 返回挂 /ws 与 /bridge 的 HTTP 处理器；默认 Origin 校验由 WebSocket 库保留。
func (s *Server) Handler() http.Handler {
	mux := http.NewServeMux()
	mux.HandleFunc("/ws", s.handleWS)
	mux.HandleFunc("/bridge", s.handleBridgeWS)
	return mux
}

// CloseConnections 以 1001 关闭所有活跃连接并取消在飞请求（供外部停机 / 测试清理）。
func (s *Server) CloseConnections() {
	s.mu.Lock()
	conns := make([]*conn, 0, len(s.conns))
	for c := range s.conns {
		conns = append(conns, c)
	}
	s.mu.Unlock()
	for _, c := range conns {
		c.closeGoingAway()
	}
	if s.bridge != nil {
		s.bridge.closeAll()
	}
}

type flight struct {
	id     string
	cancel context.CancelFunc
}

type conn struct {
	s        *Server
	ws       *websocket.Conn
	ctx      context.Context
	cancel   context.CancelFunc
	writeMu  sync.Mutex
	flightMu sync.Mutex
	active   *flight
	seen     map[string]struct{}
}

func (s *Server) addConn(c *conn) {
	s.mu.Lock()
	s.conns[c] = struct{}{}
	s.mu.Unlock()
}

func (s *Server) removeConn(c *conn) {
	s.mu.Lock()
	delete(s.conns, c)
	s.mu.Unlock()
}

func (s *Server) handleWS(w http.ResponseWriter, r *http.Request) {
	ws, err := websocket.Accept(w, r, nil)
	if err != nil {
		s.log.Info("ws_accept_failed")
		return
	}
	defer ws.CloseNow()
	ws.SetReadLimit(protocol.MaxMessageBytes)
	ctx, cancel := context.WithCancel(context.Background())
	c := &conn{s: s, ws: ws, ctx: ctx, cancel: cancel, seen: make(map[string]struct{})}
	s.addConn(c)
	defer s.removeConn(c)
	defer cancel()
	s.serveConn(c)
}

func (s *Server) serveConn(c *conn) {
	helloCtx, cancelHello := context.WithTimeout(c.ctx, s.cfg.HelloTimeout)
	env, err := c.read(helloCtx)
	cancelHello()
	if err != nil {
		if errors.Is(err, context.DeadlineExceeded) {
			s.log.Info("handshake_timeout")
		} else {
			s.log.Info("handshake_rejected", logging.Str("reason", "no_hello"))
		}
		c.closeWithTimeout(websocket.StatusPolicyViolation, "hello required")
		return
	}
	if env.Type != protocol.TypeHello || env.ID == "" {
		s.log.Info("handshake_rejected", logging.Str("reason", "expected_hello"))
		c.closeWithTimeout(websocket.StatusPolicyViolation, "expected hello")
		return
	}
	hello, err := protocol.ParseHello(env.Payload)
	if err != nil {
		s.log.Info("handshake_rejected", logging.Str("reason", "malformed_hello"))
		_ = c.sendEnvError(env.ID, protocol.ErrInvalidRequest)
		c.closeWithTimeout(websocket.StatusPolicyViolation, "handshake failed")
		return
	}
	if failCode := s.checkHello(hello); failCode != "" {
		s.log.Info("handshake_rejected", logging.Str("reason", string(failCode)))
		_ = c.sendEnvError(env.ID, failCode)
		c.closeWithTimeout(websocket.StatusPolicyViolation, string(failCode))
		return
	}
	if err := c.send(env.ID, protocol.TypeHelloOK, protocol.HelloOKPayload{Runtime: s.cfg.RuntimeVersion, Protocol: protocol.ProtocolVersion}); err != nil {
		s.log.Info("connection_closed", logging.Str("reason", "hello_ok_failed"))
		return
	}
	s.log.Info("handshake_ok", logging.Int("protocol", protocol.ProtocolVersion))

	for {
		env, err := c.read(c.ctx)
		if err != nil {
			c.logReadEnd(err)
			return
		}
		switch env.Type {
		case protocol.TypePing:
			if env.ID == "" {
				s.log.Info("ping_invalid", logging.Str("reason", "missing_id"))
				continue
			}
			if err := c.send(env.ID, protocol.TypePong, protocol.EmptyPayload{}); err != nil {
				c.logReadEnd(err)
				return
			}
		case protocol.TypeDispatch:
			c.handleDispatch(env)
		case protocol.TypeFind:
			c.handleFind(env)
		case protocol.TypeCancel:
			payload, err := protocol.ParseCancel(env.Payload)
			if err != nil {
				s.log.Info("cancel_ignored", logging.Str("reason", "invalid_payload"))
				continue
			}
			c.cancelFlight(payload.Target)
		case protocol.TypeShutdown:
			s.log.Info("shutdown_requested")
			c.startShutdown()
			return
		default:
			s.log.Info("unknown_message", logging.Str("type", env.Type))
		}
	}
}

func (s *Server) checkHello(hello protocol.HelloPayload) protocol.ErrorCode {
	if s.cfg.Token == "" || subtle.ConstantTimeCompare([]byte(hello.Token), []byte(s.cfg.Token)) != 1 {
		return protocol.ErrUnauthorized
	}
	if hello.Protocol != protocol.ProtocolVersion {
		return protocol.ErrProtocolIncompatible
	}
	cmp, err := protocol.CompareSemver(s.cfg.RuntimeVersion, hello.Runtime)
	if err != nil || cmp < 0 {
		return protocol.ErrProtocolIncompatible
	}
	return ""
}

func (c *conn) read(ctx context.Context) (protocol.Envelope, error) {
	return readEnvelopeWS(c.ws, ctx)
}

func (c *conn) send(id, msgType string, payload any) error {
	return writeEnvelopeWS(c.ctx, c.ws, &c.writeMu, writeTimeout, id, msgType, payload)
}

func readEnvelopeWS(ws *websocket.Conn, ctx context.Context) (protocol.Envelope, error) {
	_, data, err := ws.Read(ctx)
	if err != nil {
		return protocol.Envelope{}, err
	}
	env, err := protocol.ParseEnvelope(data)
	if err != nil {
		return protocol.Envelope{}, err
	}
	return env, nil
}

func writeEnvelopeWS(parent context.Context, ws *websocket.Conn, writeMu *sync.Mutex, timeout time.Duration, id, msgType string, payload any) error {
	writeMu.Lock()
	defer writeMu.Unlock()
	return writeEnvelopeWSLocked(parent, ws, timeout, id, msgType, payload)
}

// writeEnvelopeWSLocked 在调用方已持有写锁时编码并写出一条消息，带 timeout 超时。
func writeEnvelopeWSLocked(parent context.Context, ws *websocket.Conn, timeout time.Duration, id, msgType string, payload any) error {
	data, err := protocol.Marshal(id, msgType, payload)
	if err != nil {
		return err
	}
	ctx, cancel := context.WithTimeout(parent, timeout)
	defer cancel()
	return ws.Write(ctx, websocket.MessageText, data)
}

func (c *conn) sendEnvError(id string, code protocol.ErrorCode) error {
	return c.send(id, protocol.TypeError, protocol.ErrorPayload{Code: code, Message: code.DefaultMessage()})
}

func (c *conn) logReadEnd(err error) {
	switch {
	case errors.Is(err, websocket.ErrMessageTooBig):
		c.s.log.Info("message_too_large")
	case websocket.CloseStatus(err) != -1:
		c.s.log.Info("connection_closed", logging.Str("code", strconv.Itoa(int(websocket.CloseStatus(err)))))
	case errors.Is(err, context.Canceled):
		c.s.log.Info("connection_closed", logging.Str("reason", "canceled"))
	case errors.Is(err, context.DeadlineExceeded):
		c.s.log.Info("connection_closed", logging.Str("reason", "timeout"))
	default:
		c.s.log.Info("connection_closed", logging.Str("reason", "read_failed"))
	}
}

func (c *conn) handleDispatch(env protocol.Envelope) {
	if !c.admitRequest(env, protocol.TypeDispatch) {
		return
	}
	req, err := protocol.ParseDispatch(env.Payload)
	if err != nil {
		c.s.log.Info("dispatch_invalid", logging.Str("id", env.ID))
		_ = c.sendEnvError(env.ID, protocol.ErrInvalidRequest)
		return
	}
	req.RequestID = env.ID
	flightCtx, cancel, f, busyID := c.installFlight(env.ID, time.Duration(req.TimeoutMS)*time.Millisecond)
	if f == nil {
		c.replyBusy(env.ID, busyID)
		return
	}
	go c.runFlight(flightCtx, cancel, f, req.RequestID, func(ctx context.Context) (protocol.ResultPayload, error) {
		return c.s.cfg.Adapter.Dispatch(ctx, req)
	}, nil)
}

func (c *conn) handleFind(env protocol.Envelope) {
	if !c.admitRequest(env, protocol.TypeFind) {
		return
	}
	req, err := protocol.ParseFind(env.Payload)
	if err != nil {
		c.s.log.Info("find_invalid", logging.Str("id", env.ID))
		_ = c.sendEnvError(env.ID, protocol.ErrInvalidRequest)
		return
	}
	req.RequestID = env.ID
	finderAdapter, ok := c.s.cfg.Adapter.(Finder)
	if !ok {
		c.s.log.Info("find_unavailable", logging.Str("reason", "adapter_no_find"))
		_ = c.sendEnvError(env.ID, protocol.ErrUnavailable)
		return
	}
	flightCtx, cancel, f, busyID := c.installFlight(env.ID, time.Duration(req.TimeoutMS)*time.Millisecond)
	if f == nil {
		c.replyBusy(env.ID, busyID)
		return
	}
	go c.runFlight(flightCtx, cancel, f, req.RequestID, func(ctx context.Context) (protocol.ResultPayload, error) {
		return finderAdapter.Find(ctx, req)
	}, func(out protocol.ResultPayload) []logging.Field {
		if payload, ok := out.Output.Payload.(protocol.FinderPayload); ok {
			return []logging.Field{logging.Int("candidates", int64(len(payload.Candidates)))}
		}
		return nil
	})
}

// admitRequest 做 id 必带、去重（dispatch 与 find 共用 seen）与单飞预检；返回 false 表示已处理无需开 flight。
func (c *conn) admitRequest(env protocol.Envelope, msgType string) bool {
	if env.ID == "" {
		c.s.log.Info(msgType+"_invalid", logging.Str("reason", "missing_id"))
		return false
	}
	c.flightMu.Lock()
	if _, duplicate := c.seen[env.ID]; duplicate {
		c.flightMu.Unlock()
		c.s.log.Info(msgType+"_duplicate", logging.Str("id", env.ID))
		return false
	}
	c.seen[env.ID] = struct{}{}
	active := c.active
	c.flightMu.Unlock()
	if active != nil {
		c.replyBusy(env.ID, active.id)
		return false
	}
	return true
}

// installFlight 在 flightMu 下原子装填单飞槽（dispatch 与 find 共用同一 active 槽）；
// 若槽已被占，返回 nil 切片与占用者 activeID（busyID）。
func (c *conn) installFlight(id string, timeout time.Duration) (context.Context, context.CancelFunc, *flight, string) {
	c.flightMu.Lock()
	if c.active != nil {
		otherID := c.active.id
		c.flightMu.Unlock()
		return nil, nil, nil, otherID
	}
	ctx, cancel := context.WithTimeout(c.ctx, timeout)
	f := &flight{id: id, cancel: cancel}
	c.active = f
	c.flightMu.Unlock()
	return ctx, cancel, f, ""
}

func (c *conn) replyBusy(id, activeID string) {
	_ = c.send(id, protocol.TypeBusy, protocol.BusyPayload{ActiveID: activeID})
	c.s.log.Info("dispatch_busy", logging.Str("id", id))
}

type adapterResult struct {
	outcome protocol.ResultPayload
	err     error
}

// runFlight 不依赖 adapter 配合：work 在独立 goroutine 跑，超时 / 取消 / 连接关闭由 ctx 触发并立刻给终态，
// 之后 adapter 迟到的返回只记一条 response_ignored 日志。dispatch 与 find 共用同一终态顺序与日志脱敏规则。
func (c *conn) runFlight(ctx context.Context, cancel context.CancelFunc, f *flight, requestID string, work func(context.Context) (protocol.ResultPayload, error), extraResultFields func(protocol.ResultPayload) []logging.Field) {
	startedAt := time.Now()
	resultCh := make(chan adapterResult, 1)
	go func() {
		outcome, err := work(ctx)
		resultCh <- adapterResult{outcome: outcome, err: err}
	}()

	var (
		res     adapterResult
		viaCtx  bool
		msgType string
		payload any
		code    protocol.ErrorCode
		kind    string
	)
	select {
	case res = <-resultCh:
	case <-ctx.Done():
		viaCtx = true
	}
	ctxErr := ctx.Err()
	cancel()

	if viaCtx {
		switch {
		case ctxErr == context.DeadlineExceeded:
			msgType = protocol.TypeError
			code = protocol.ErrTimeout
		case c.ctx.Err() != nil:
			// 连接关闭 / 停机：不再回终态，直接释放单飞，并尽力向桥 cancel。
			c.finishFlight(f)
			c.s.cancelAdapterFlight(requestID)
			c.waitLateResult(requestID, resultCh)
			return
		default:
			msgType = protocol.TypeError
			code = protocol.ErrCancelled
		}
		c.waitLateResult(requestID, resultCh)
	} else {
		switch {
		case ctxErr == context.DeadlineExceeded:
			msgType = protocol.TypeError
			code = protocol.ErrTimeout
		case ctxErr == context.Canceled && c.ctx.Err() != nil:
			c.finishFlight(f)
			c.s.cancelAdapterFlight(requestID)
			return
		case ctxErr == context.Canceled:
			msgType = protocol.TypeError
			code = protocol.ErrCancelled
		case res.err != nil:
			code = protocol.ErrInternal
			var adapterErr *AdapterError
			if errors.As(res.err, &adapterErr) && adapterErr.Code.Valid() {
				code = adapterErr.Code
			}
			msgType = protocol.TypeError
		default:
			msgType = protocol.TypeResult
			payload = res.outcome
			kind = res.outcome.Output.Kind
		}
	}
	if msgType == protocol.TypeError {
		payload = protocol.ErrorPayload{Code: code, Message: code.DefaultMessage()}
	}
	// 先释放 /ws 单飞槽再写终态：否则客户端收到 result / error 立刻发下一笔时，
	// 可能撞上 active 尚未清掉的窗口收到 busy。
	c.finishFlight(f)
	sendErr := c.send(requestID, msgType, payload)
	if msgType == protocol.TypeError && (code == protocol.ErrTimeout || code == protocol.ErrCancelled) {
		c.s.cancelAdapterFlight(requestID)
	}
	fields := []logging.Field{
		logging.Str("id", requestID),
		logging.Int("duration_ms", time.Since(startedAt).Milliseconds()),
	}
	if msgType == protocol.TypeResult {
		fields = append(fields, logging.Str("outcome", "result"), logging.Str("kind", kind))
		if extraResultFields != nil {
			fields = append(fields, extraResultFields(res.outcome)...)
		}
	} else {
		fields = append(fields, logging.Str("outcome", "error"), logging.Str("code", string(code)))
	}
	if sendErr != nil {
		fields = append(fields, logging.Str("send", "failed"))
	}
	c.s.log.Info("request_end", fields...)
}

// waitLateResult 在已先发终态后等 adapter 迟到返回，只记元数据日志，结果本身丢弃。
func (c *conn) waitLateResult(id string, resultCh <-chan adapterResult) {
	go func() {
		late := <-resultCh
		fields := []logging.Field{logging.Str("id", id)}
		if late.err != nil {
			fields = append(fields, logging.Str("late", "error"))
		} else {
			fields = append(fields, logging.Str("late", "result"))
		}
		c.s.log.Info("response_ignored", fields...)
	}()
}

func (s *Server) cancelAdapterFlight(requestID string) {
	if fc, ok := s.cfg.Adapter.(FlightCanceller); ok {
		fc.CancelFlight(requestID)
	}
}

func (c *conn) finishFlight(f *flight) {
	c.flightMu.Lock()
	if c.active == f {
		c.active = nil
	}
	c.flightMu.Unlock()
}

func (c *conn) cancelFlight(target string) {
	c.flightMu.Lock()
	active := c.active
	c.flightMu.Unlock()
	if active == nil || active.id != target {
		c.s.log.Info("cancel_ignored", logging.Str("reason", "no_active_match"))
		return
	}
	active.cancel()
}

func (c *conn) startShutdown() {
	c.flightMu.Lock()
	active := c.active
	c.flightMu.Unlock()
	if active != nil {
		active.cancel()
	}
	c.cancel()
	closed := make(chan struct{})
	go func() {
		_ = c.ws.Close(websocket.StatusGoingAway, "shutdown")
		close(closed)
	}()
	select {
	case <-closed:
	case <-time.After(closeWait):
	}
	c.s.shutdownOnce.Do(func() {
		if c.s.cfg.OnShutdown != nil {
			c.s.cfg.OnShutdown()
		}
	})
}

func (c *conn) closeGoingAway() {
	c.cancel()
	c.closeWithTimeout(websocket.StatusGoingAway, "shutdown")
}

// closeWithTimeout 发起关闭握手并最多等 closeWait；不等待对端回应完也不重复强制断开，
// 超时后交给调用方返回（连接会在处理器退出时由 CloseNow 收尾）。
func (c *conn) closeWithTimeout(code websocket.StatusCode, reason string) {
	closeWSWithTimeout(c.ws, code, reason)
}
