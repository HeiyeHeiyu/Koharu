@tool
class_name KoharuBridgeClient
extends RefCounted

## 插件到本地运行时的 `/ws` 桥接客户端（纯逻辑状态机，不依赖场景树与编辑器 API）。
##
## 四态 `IDLE / CONNECTING / OPEN / BACKOFF`：连接超时 1.5 秒；失败按 0.25–0.5 秒起带抖动退避
## 至 5 秒；连上后发 `hello`，只认 `hello_ok` 为握手成功（`protocol: 1` 精确相等且 runtime 版本
## 不低于插件要求），不匹配进入致命「运行时需要更新」态、不再重连。连接就绪后可 `dispatch`
## （本地单飞：在飞时再发返回忙不排队）、`cancel`（等终态 `cancelled`）、每 15 秒 `ping`（10 秒
## 无 `pong` 判连接失效）。本地守卫超时 = `timeout_ms + 5 秒`，到点合成 `timeout` 终态并释放单飞；
## 断连时在飞请求合成 `unavailable` 终态。`shutdown` 无 id 无回执，停机后在飞请求随关闭合成
## `cancelled`。收到的 `result.payload.session` 缓存为「当前项目会话」。
##
## 主线程收件队列语义：传输层回调（[method enqueue_incoming]）只入队，[method tick] 在下一段
## 统一消费；消费结果进事件队列，由主线程 [method poll_events] 取走（重复取不重入、不重放）。
## 时间由注入的 `now_ms` 提供（缺省 `Time.get_ticks_msec`），退避抖动由注入的 `random01` 提供。

enum State { IDLE, CONNECTING, OPEN, BACKOFF }

const PROTOCOL_VERSION := 1
const MIN_RUNTIME_VERSION := "0.1.0"
const CONNECT_TIMEOUT_MS := 1500
const HELLO_TIMEOUT_MS := 5000
const PING_INTERVAL_MS := 15000
const PONG_TIMEOUT_MS := 10000
const DEFAULT_REQUEST_TIMEOUT_MS := KoharuSettings.DEFAULT_REQUEST_TIMEOUT_MS
const REQUEST_GUARD_SLACK_MS := 5000
const BACKOFF_FIRST_MIN_MS := 250
const BACKOFF_FIRST_MAX_MS := 500
const BACKOFF_STEP_BASE_MS := 500
const BACKOFF_CAP_MS := 5000
const BACKOFF_JITTER_LOW := 0.8
const BACKOFF_JITTER_HIGH := 1.2
const SHUTDOWN_CLOSE_CODE := 1001
const UNKNOWN_ERROR_CODE := "internal"
const KNOWN_ERROR_CODES := [
	"unauthorized", "protocol_incompatible", "invalid_request", "unavailable",
	"timeout", "cancelled", "agent_failed", "internal",
]

var _transport: Object
var _now_ms: Callable
var _random01: Callable

var _state: int = State.IDLE
var _token: String = ""
var _min_runtime_version: String = MIN_RUNTIME_VERSION
var _port: int = 0
var _handshake_done: bool = false
var _fatal_reason: String = ""
var _stopped: bool = true

var _attempt_started_ms: int = 0
var _hello_id: String = ""
var _hello_deadline_ms: int = 0
var _next_connect_at_ms: int = 0
var _backoff_attempts: int = 0

var _next_ping_at_ms: int = 0
var _pending_ping_id: String = ""
var _pending_ping_sent_ms: int = 0

var _next_message_seq: int = 1
var _next_dispatch_seq: int = 1

var _active_id: String = ""
var _active_guard_deadline_ms: int = 0
var _current_session: Dictionary = {}

var _inbox: Array = []
var _events: Array = []


func _init(transport: Object = null, now_ms: Variant = null, random01: Variant = null) -> void:
	_transport = transport if transport != null else KoharuBridgeTransport.new()
	if now_ms is Callable and (now_ms as Callable).is_valid():
		_now_ms = now_ms as Callable
	else:
		_now_ms = Callable(self, "_default_now_ms")
	_random01 = Callable()
	if random01 is Callable and (random01 as Callable).is_valid():
		_random01 = random01 as Callable


func _default_now_ms() -> int:
	return Time.get_ticks_msec()


# ---------------------------------------------------------------- configuration

## 每次运行时进程拉起后配置门票与最低版本；换进程即清空「当前项目会话」缓存。
func configure(token_value: String, min_runtime_version: String = MIN_RUNTIME_VERSION) -> void:
	_token = token_value
	_min_runtime_version = min_runtime_version if not min_runtime_version.is_empty() else MIN_RUNTIME_VERSION
	_current_session = {}


## 运行时已就绪：以新端口重新开始连接（不懒启动由宿主保证），清致命 / 退避状态并立刻尝试一次。
func begin(port: int) -> void:
	if _active_id != "":
		_fail_active("cancelled")
	_transport.close_abort()
	_fatal_reason = ""
	_stopped = false
	_handshake_done = false
	_hello_id = ""
	_backoff_attempts = 0
	_next_connect_at_ms = 0
	_port = port
	_clear_heartbeat()
	_attempt_connect()


## 停机序列：发 `shutdown`（无 id 无回执）→ 关闭连接 → 不再重连；在飞请求随关闭合成 `cancelled`。
func stop_graceful() -> void:
	if _state == State.OPEN and _handshake_done:
		_send({"type": "shutdown", "payload": {}})
	if _active_id != "":
		_fail_active("cancelled")
	_stopped = true
	_fatal_reason = ""
	_handshake_done = false
	_hello_id = ""
	_clear_heartbeat()
	if _state == State.OPEN:
		_transport.close_clean(SHUTDOWN_CLOSE_CODE, "plugin disabled")
	elif _state == State.CONNECTING:
		_transport.close_abort()
	# 立刻 poll 一次，把 shutdown / 关闭帧推出去（WebSocketPeer 的发送队列靠 poll 驱动）。
	_transport.poll()
	_set_state(State.IDLE)
	_inbox.clear()


## 运行时进程已退出（崩溃 / 被停用）：立刻释放连接与在飞请求，不自动重连（等下一次 [method begin]）。
func notify_process_exited() -> void:
	if _active_id != "":
		_fail_active("unavailable")
	_transport.close_abort()
	_stopped = true
	_handshake_done = false
	_hello_id = ""
	_clear_heartbeat()
	_set_state(State.IDLE)


# ---------------------------------------------------------------- main loop

## 主线程每帧推进：poll 传输 → 收包入队 → 消费收件队列 → 推进计时器与状态迁移。
func tick() -> void:
	if _stopped:
		return
	_transport.poll()
	_collect_transport_messages()
	_consume_inbox()
	_advance_state()


## 传输层回调入口：只入队，不改状态、不发事件（下一段主线程 [method tick] 才处理）。
func enqueue_incoming(text: String, is_text: bool = true) -> void:
	if text.is_empty():
		return
	_inbox.append({"text": text, "is_text": is_text})


## 取走并清空主线程事件队列（重复取返回空，不重放已消费事件）。
func poll_events() -> Array:
	var events := _events
	_events = []
	return events


# ---------------------------------------------------------------- request api

func get_state() -> int:
	return _state


func is_ready() -> bool:
	return _state == State.OPEN and _handshake_done and not _stopped and _fatal_reason.is_empty()


func active_id() -> String:
	return _active_id


func current_session() -> Dictionary:
	return _current_session.duplicate(true)


## 发一条 `dispatch`（#52 的自动发问 / 「问问小春」调用）：未就绪返回 `not_ready`，本地在飞返回
## `busy`（不排队，不影响在飞请求）。成功返回 `{"ok": true, "id": ...}` 并开始
## `timeout_ms + 5 秒` 守卫计时。
func dispatch(payload: Dictionary) -> Dictionary:
	if not is_ready():
		return {"ok": false, "reason": "not_ready"}
	if not _active_id.is_empty():
		return {"ok": false, "reason": "busy", "active_id": _active_id}
	var id := "d-%d" % _next_dispatch_seq
	_next_dispatch_seq += 1
	if not _send({"id": id, "type": "dispatch", "payload": payload}):
		return {"ok": false, "reason": "send_failed"}
	_active_id = id
	_active_guard_deadline_ms = _now() + effective_timeout_ms(payload) + REQUEST_GUARD_SLACK_MS
	return {"ok": true, "id": id}


## 取消当前在飞请求（`cancel` 无 id 无回执；#52 的 Esc 取消调用）；终态 `cancelled` 回来前请求仍
## 在飞、仍占单飞。
func cancel(dispatch_id: String) -> bool:
	if not is_ready() or dispatch_id.is_empty() or dispatch_id != _active_id:
		return false
	return _send({"type": "cancel", "payload": {"target": dispatch_id}})


# ---------------------------------------------------------------- protocol handling

func _collect_transport_messages() -> void:
	var messages: Variant = _transport.take_messages()
	if not (messages is Array):
		return
	for item: Variant in (messages as Array):
		if item is Dictionary:
			var entry := item as Dictionary
			enqueue_incoming(str(entry.get("text", "")), bool(entry.get("is_text", true)))
		elif item is String:
			enqueue_incoming(item as String)


func _consume_inbox() -> void:
	if _inbox.is_empty():
		return
	var batch: Array = _inbox
	_inbox = []
	for item: Variant in batch:
		var entry := item as Dictionary
		if not bool(entry.get("is_text", true)):
			continue
		var parsed: Variant = parse_json(str(entry.get("text", "")))
		if parsed is Dictionary:
			_handle_message(parsed as Dictionary)


func _handle_message(message: Dictionary) -> void:
	var message_type := _as_string(message.get("type"))
	var id := _as_string(message.get("id"))
	var raw_payload: Variant = message.get("payload")
	var payload: Dictionary = {}
	if raw_payload is Dictionary:
		payload = raw_payload as Dictionary
	match message_type:
		"hello_ok":
			_handle_hello_ok(id, payload)
		"pong":
			_handle_pong(id)
		"result":
			_handle_result(id, payload)
		"error":
			_handle_error(id, payload)
		"busy":
			_handle_busy(id, payload)
		_:
			# 未知类型（含宽容读下的新字段 / 新消息）忽略。
			pass


func _handle_hello_ok(id: String, payload: Dictionary) -> void:
	if _state != State.OPEN or _handshake_done or _hello_id.is_empty() or id != _hello_id:
		return
	var protocol := _as_int(payload.get("protocol"), -1)
	var runtime := _as_string(payload.get("runtime"))
	if protocol != PROTOCOL_VERSION or not version_at_least(runtime, _min_runtime_version):
		_enter_protocol_mismatch()
		return
	_hello_id = ""
	_handshake_done = true
	_backoff_attempts = 0
	_clear_heartbeat()
	_next_ping_at_ms = _now() + PING_INTERVAL_MS
	_events.append({"type": "connected", "runtime": runtime, "protocol": protocol})
	_emit_state_event()


func _handle_pong(id: String) -> void:
	if _state != State.OPEN or not _handshake_done or _pending_ping_id.is_empty() or id != _pending_ping_id:
		return
	_pending_ping_id = ""
	_pending_ping_sent_ms = 0


func _handle_result(id: String, payload: Dictionary) -> void:
	if id.is_empty() or id != _active_id:
		return
	var output: Variant = payload.get("output")
	if not (output is Dictionary):
		_finish_active()
		_events.append({"type": "error", "id": id, "code": UNKNOWN_ERROR_CODE, "message": "malformed_result", "synthetic": true})
		return
	var session := normalize_session(payload.get("session"))
	if not session.is_empty():
		_current_session = session.duplicate(true)
	var event := {"type": "result", "id": id, "output": (output as Dictionary).duplicate(true)}
	if not session.is_empty():
		event["session"] = session.duplicate(true)
	_finish_active()
	_events.append(event)


func _handle_error(id: String, payload: Dictionary) -> void:
	var code := _as_string(payload.get("code"))
	if not KNOWN_ERROR_CODES.has(code):
		code = UNKNOWN_ERROR_CODE
	var message := _as_string(payload.get("message"))
	if not _handshake_done and not _hello_id.is_empty() and id == _hello_id:
		_hello_id = ""
		if code == "protocol_incompatible":
			_enter_protocol_mismatch()
			return
		_handle_failure("hello_" + code)
		return
	if id.is_empty() or id != _active_id:
		return
	_finish_active()
	_events.append({"type": "error", "id": id, "code": code, "message": message})


func _handle_busy(id: String, payload: Dictionary) -> void:
	if id.is_empty() or id != _active_id:
		return
	var busy_active := _as_string(payload.get("active_id"))
	_finish_active()
	_events.append({"type": "busy", "id": id, "active_id": busy_active})


func _enter_protocol_mismatch() -> void:
	_fatal_reason = "protocol_incompatible"
	_stopped = true
	_handshake_done = false
	_hello_id = ""
	_clear_heartbeat()
	_transport.close_abort()
	_set_state(State.IDLE)
	_events.append({"type": "protocol_mismatch"})


# ---------------------------------------------------------------- state machine

func _advance_state() -> void:
	match _state:
		State.CONNECTING:
			_advance_connecting()
		State.OPEN:
			if _handshake_done:
				_advance_open()
			else:
				_advance_handshaking()
		State.BACKOFF:
			if _now() >= _next_connect_at_ms:
				_attempt_connect()
		_:
			pass


func _attempt_connect() -> void:
	_handshake_done = false
	_hello_id = ""
	_clear_heartbeat()
	_attempt_started_ms = _now()
	var url := "ws://127.0.0.1:%d/ws" % _port
	var err := int(_transport.connect_to(url))
	_set_state(State.CONNECTING)
	if err != OK:
		_handle_failure("connect_error")


func _advance_connecting() -> void:
	var transport_state := _transport_state()
	if transport_state == KoharuBridgeTransport.STATE_OPEN:
		_set_state(State.OPEN)
		_hello_id = _allocate_message_id()
		var hello := {
			"id": _hello_id,
			"type": "hello",
			"payload": {"token": _token, "runtime": _min_runtime_version, "protocol": PROTOCOL_VERSION},
		}
		if not _send(hello):
			_hello_id = ""
			_handle_failure("hello_send_failed")
			return
		_hello_deadline_ms = _now() + HELLO_TIMEOUT_MS
		return
	if transport_state == KoharuBridgeTransport.STATE_CLOSED:
		_handle_failure("connect_failed")
		return
	if _now() - _attempt_started_ms >= CONNECT_TIMEOUT_MS:
		_handle_failure("connect_timeout")


func _advance_handshaking() -> void:
	if _transport_state() != KoharuBridgeTransport.STATE_OPEN:
		_hello_id = ""
		_handle_failure("closed_during_handshake")
		return
	if _now() >= _hello_deadline_ms:
		_hello_id = ""
		_handle_failure("hello_timeout")


func _advance_open() -> void:
	if _transport_state() != KoharuBridgeTransport.STATE_OPEN:
		_handle_failure("connection_lost")
		return
	var now := _now()
	if not _active_id.is_empty() and now >= _active_guard_deadline_ms:
		var expired_id := _active_id
		_finish_active()
		_events.append({"type": "error", "id": expired_id, "code": "timeout", "message": "", "synthetic": true})
	if not _pending_ping_id.is_empty() and now - _pending_ping_sent_ms >= PONG_TIMEOUT_MS:
		_handle_failure("heartbeat_timeout")
		return
	if _pending_ping_id.is_empty() and now >= _next_ping_at_ms:
		var ping_id := _allocate_message_id()
		if _send({"id": ping_id, "type": "ping", "payload": {}}):
			_pending_ping_id = ping_id
			_pending_ping_sent_ms = now
		_next_ping_at_ms = now + PING_INTERVAL_MS


func _handle_failure(reason: String) -> void:
	if _active_id != "":
		_fail_active("unavailable")
	_transport.close_abort()
	_handshake_done = false
	_hello_id = ""
	_clear_heartbeat()
	_events.append({"type": "disconnected", "reason": reason})
	_next_connect_at_ms = _now() + _next_backoff_delay_ms()
	_set_state(State.BACKOFF)


func _next_backoff_delay_ms() -> int:
	var attempt := _backoff_attempts
	_backoff_attempts += 1
	if attempt == 0:
		var first := float(BACKOFF_FIRST_MIN_MS) + float(BACKOFF_FIRST_MAX_MS - BACKOFF_FIRST_MIN_MS) * _random_value()
		return int(round(first))
	var base := float(BACKOFF_STEP_BASE_MS) * pow(2.0, float(attempt - 1))
	var jitter := BACKOFF_JITTER_LOW + (BACKOFF_JITTER_HIGH - BACKOFF_JITTER_LOW) * _random_value()
	return int(round(minf(base * jitter, float(BACKOFF_CAP_MS))))


func _finish_active() -> void:
	_active_id = ""
	_active_guard_deadline_ms = 0


func _fail_active(code: String) -> void:
	if _active_id.is_empty():
		return
	var id := _active_id
	_finish_active()
	_events.append({"type": "error", "id": id, "code": code, "message": "", "synthetic": true})


func _set_state(new_state: int) -> void:
	if _state == new_state:
		return
	_state = new_state
	_emit_state_event()


func _emit_state_event() -> void:
	_events.append({"type": "state_changed", "state": _state, "connected": is_ready()})


func _clear_heartbeat() -> void:
	_pending_ping_id = ""
	_pending_ping_sent_ms = 0
	_next_ping_at_ms = 0


func _transport_state() -> int:
	return int(_transport.get_state())


func _send(message: Dictionary) -> bool:
	return int(_transport.send_text(JSON.stringify(message))) == OK


func _allocate_message_id() -> String:
	var id := str(_next_message_seq)
	_next_message_seq += 1
	return id


func _now() -> int:
	return int(_now_ms.call())


func _random_value() -> float:
	if _random01.is_valid():
		return clampf(float(_random01.call()), 0.0, 1.0)
	return randf()


# ---------------------------------------------------------------- static helpers

## `dispatch.payload.options.timeout_ms` 的有效值（缺省 / 非法回退 60000 毫秒）。
static func effective_timeout_ms(payload: Dictionary) -> int:
	var options: Variant = payload.get("options")
	if options is Dictionary:
		var value: Variant = (options as Dictionary).get("timeout_ms")
		if value is int or value is float:
			var milliseconds := int(value)
			if milliseconds >= 1:
				return milliseconds
	return DEFAULT_REQUEST_TIMEOUT_MS


## 宽容读：只保留合法的 `{id, message_id?}` 会话引用；缺 `id` 视为没有会话。
static func normalize_session(value: Variant) -> Dictionary:
	if not (value is Dictionary):
		return {}
	var source := value as Dictionary
	var id := _as_string(source.get("id"))
	if id.is_empty():
		return {}
	var session := {"id": id}
	var message_id := _as_string(source.get("message_id"))
	if not message_id.is_empty():
		session["message_id"] = message_id
	return session


## 语义化版本下限比较：`actual` 不低于 `required`。只比 `主.次.补丁` 数字段；核心相等时，
## `required` 不带预发布后缀而 `actual` 带时判低。
static func version_at_least(actual: String, required: String) -> bool:
	var actual_parts := _version_parts(actual)
	var required_parts := _version_parts(required)
	if actual_parts.is_empty() or required_parts.is_empty():
		return false
	for i in maxi(actual_parts.size(), required_parts.size()):
		var a := actual_parts[i] if i < actual_parts.size() else 0
		var r := required_parts[i] if i < required_parts.size() else 0
		if a != r:
			return a > r
	var actual_prerelease := _prerelease_suffix(actual)
	var required_prerelease := _prerelease_suffix(required)
	if actual_prerelease.is_empty():
		return true
	if required_prerelease.is_empty():
		return false
	return actual_prerelease == required_prerelease


static func _version_parts(text: String) -> Array[int]:
	var trimmed := text.strip_edges()
	if trimmed.begins_with("v") or trimmed.begins_with("V"):
		trimmed = trimmed.substr(1)
	var core := _strip_prerelease(trimmed)
	if core.is_empty():
		return []
	var parts: Array[int] = []
	for piece: String in core.split("."):
		if piece.is_empty() or not piece.is_valid_int():
			return []
		parts.append(piece.to_int())
	return parts


static func _strip_prerelease(text: String) -> String:
	var dash := text.find("-")
	return text if dash < 0 else text.substr(0, dash)


static func _prerelease_suffix(text: String) -> String:
	var trimmed := text.strip_edges()
	if trimmed.begins_with("v") or trimmed.begins_with("V"):
		trimmed = trimmed.substr(1)
	var dash := trimmed.find("-")
	return "" if dash < 0 else trimmed.substr(dash + 1)


## 宽容读用的 JSON 解析（运行时 stdout 就绪行与入站消息共用）：失败返回 null 且不打印引擎错误
## （`JSON.parse_string` 失败会报 ERROR，GUT 闸门会拦截）。
static func parse_json(text: String) -> Variant:
	var json := JSON.new()
	if json.parse(text) != OK:
		return null
	return json.data


static func _as_string(value: Variant) -> String:
	if value is String:
		return value as String
	return ""


static func _as_int(value: Variant, fallback: int) -> int:
	if value is int:
		return int(value)
	if value is float:
		return int(value)
	return fallback
