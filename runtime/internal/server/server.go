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

// UnavailableAdapter 在没有 opencode 桥时把所有 dispatch 回答为 unavailable。
type UnavailableAdapter struct{}

// Dispatch 始终返回 unavailable。
func (UnavailableAdapter) Dispatch(context.Context, protocol.DispatchRequest) (protocol.ResultPayload, error) {
	return protocol.ResultPayload{}, &AdapterError{Code: protocol.ErrUnavailable, Message: "opencode bridge is not connected"}
}

// Config 是服务器装配参数。
type Config struct {
	Token          string
	RuntimeVersion string
	Adapter        Adapter
	Logger         *logging.Logger
	HelloTimeout   time.Duration
	OnShutdown     func()
}

// Server 持有连接集合与停机回调；Handler 提供 /ws 端点。
type Server struct {
	cfg          Config
	log          *logging.Logger
	mu           sync.Mutex
	conns        map[*conn]struct{}
	shutdownOnce sync.Once
}

// New 创建服务器并补齐默认值。
func New(cfg Config) *Server {
	if cfg.Adapter == nil {
		cfg.Adapter = UnavailableAdapter{}
	}
	if cfg.Logger == nil {
		cfg.Logger = logging.New(io.Discard)
	}
	if cfg.HelloTimeout <= 0 {
		cfg.HelloTimeout = defaultHelloTimeout
	}
	if cfg.RuntimeVersion == "" {
		cfg.RuntimeVersion = "0.0.0"
	}
	return &Server{cfg: cfg, log: cfg.Logger, conns: make(map[*conn]struct{})}
}

// Handler 返回只挂 /ws 的 HTTP 处理器；默认 Origin 校验由 WebSocket 库保留。
func (s *Server) Handler() http.Handler {
	mux := http.NewServeMux()
	mux.HandleFunc("/ws", s.handleWS)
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
	c := &conn{s: s, ws: ws, ctx: ctx, cancel: cancel}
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
		_ = c.send(env.ID, protocol.TypeError, protocol.ErrorPayload{Code: protocol.ErrInvalidRequest, Message: "malformed hello"})
		c.closeWithTimeout(websocket.StatusPolicyViolation, "handshake failed")
		return
	}
	if failCode := s.checkHello(hello); failCode != "" {
		s.log.Info("handshake_rejected", logging.Str("reason", string(failCode)))
		_ = c.send(env.ID, protocol.TypeError, protocol.ErrorPayload{Code: failCode, Message: "handshake rejected"})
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
			if err := c.send(env.ID, protocol.TypePong, protocol.EmptyPayload{}); err != nil {
				c.logReadEnd(err)
				return
			}
		case protocol.TypeDispatch:
			c.handleDispatch(env)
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
	_, data, err := c.ws.Read(ctx)
	if err != nil {
		return protocol.Envelope{}, err
	}
	env, err := protocol.ParseEnvelope(data)
	if err != nil {
		return protocol.Envelope{}, err
	}
	return env, nil
}

func (c *conn) send(id, msgType string, payload any) error {
	data, err := protocol.Marshal(id, msgType, payload)
	if err != nil {
		return err
	}
	ctx, cancel := context.WithTimeout(c.ctx, writeTimeout)
	defer cancel()
	c.writeMu.Lock()
	defer c.writeMu.Unlock()
	return c.ws.Write(ctx, websocket.MessageText, data)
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
	if env.ID == "" {
		c.s.log.Info("dispatch_invalid", logging.Str("reason", "missing_id"))
		_ = c.send("", protocol.TypeError, protocol.ErrorPayload{Code: protocol.ErrInvalidRequest, Message: "missing id"})
		return
	}
	c.flightMu.Lock()
	active := c.active
	c.flightMu.Unlock()
	if active != nil {
		_ = c.send(env.ID, protocol.TypeBusy, protocol.BusyPayload{ActiveID: active.id})
		c.s.log.Info("dispatch_busy", logging.Str("id", env.ID))
		return
	}
	req, err := protocol.ParseDispatch(env.Payload)
	if err != nil {
		c.s.log.Info("dispatch_invalid", logging.Str("id", env.ID))
		_ = c.send(env.ID, protocol.TypeError, protocol.ErrorPayload{Code: protocol.ErrInvalidRequest, Message: "invalid dispatch"})
		return
	}
	req.RequestID = env.ID
	timeout := time.Duration(req.TimeoutMS) * time.Millisecond
	flightCtx, cancel := context.WithTimeout(c.ctx, timeout)
	f := &flight{id: env.ID, cancel: cancel}
	c.flightMu.Lock()
	if c.active != nil {
		otherID := c.active.id
		c.flightMu.Unlock()
		cancel()
		_ = c.send(env.ID, protocol.TypeBusy, protocol.BusyPayload{ActiveID: otherID})
		c.s.log.Info("dispatch_busy", logging.Str("id", env.ID))
		return
	}
	c.active = f
	c.flightMu.Unlock()
	go c.runDispatch(flightCtx, cancel, f, req)
}

func (c *conn) runDispatch(ctx context.Context, cancel context.CancelFunc, f *flight, req protocol.DispatchRequest) {
	startedAt := time.Now()
	outcome, err := c.s.cfg.Adapter.Dispatch(ctx, req)
	ctxErr := ctx.Err()
	cancel()

	var msgType string
	var payload any
	var code protocol.ErrorCode
	switch {
	case ctxErr == context.DeadlineExceeded:
		msgType = protocol.TypeError
		code = protocol.ErrTimeout
		payload = protocol.ErrorPayload{Code: code, Message: safeErrorMessage(code)}
	case ctxErr == context.Canceled:
		if c.ctx.Err() != nil {
			c.finishFlight(f)
			return
		}
		msgType = protocol.TypeError
		code = protocol.ErrCancelled
		payload = protocol.ErrorPayload{Code: code, Message: safeErrorMessage(code)}
	case err != nil:
		code = protocol.ErrInternal
		var adapterErr *AdapterError
		if errors.As(err, &adapterErr) && adapterErr.Code.Valid() {
			code = adapterErr.Code
		}
		msgType = protocol.TypeError
		payload = protocol.ErrorPayload{Code: code, Message: safeErrorMessage(code)}
	default:
		msgType = protocol.TypeResult
		payload = outcome
	}
	sendErr := c.send(req.RequestID, msgType, payload)
	c.finishFlight(f)
	fields := []logging.Field{
		logging.Str("id", req.RequestID),
		logging.Int("duration_ms", time.Since(startedAt).Milliseconds()),
	}
	if msgType == protocol.TypeResult {
		fields = append(fields, logging.Str("outcome", "result"), logging.Str("kind", outcome.Output.Kind))
	} else {
		fields = append(fields, logging.Str("outcome", "error"), logging.Str("code", string(code)))
	}
	if sendErr != nil {
		fields = append(fields, logging.Str("send", "failed"))
	}
	c.s.log.Info("request_end", fields...)
}

func safeErrorMessage(code protocol.ErrorCode) string {
	switch code {
	case protocol.ErrUnauthorized:
		return "handshake rejected"
	case protocol.ErrProtocolIncompatible:
		return "protocol or runtime version mismatch"
	case protocol.ErrInvalidRequest:
		return "invalid request"
	case protocol.ErrUnavailable:
		return "adapter unavailable"
	case protocol.ErrTimeout:
		return "request timed out"
	case protocol.ErrCancelled:
		return "request cancelled"
	case protocol.ErrAgentFailed:
		return "agent failed"
	default:
		return "internal error"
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
	done := make(chan struct{})
	go func() {
		_ = c.ws.Close(code, reason)
		close(done)
	}()
	select {
	case <-done:
	case <-time.After(closeWait):
	}
}
