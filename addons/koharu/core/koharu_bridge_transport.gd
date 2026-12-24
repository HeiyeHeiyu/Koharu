@tool
class_name KoharuBridgeTransport
extends RefCounted

## 桥接客户端的最小传输层（真实现）：只转发 [WebSocketPeer] 的同步调用，不做重连与协议。
## 状态机（[KoharuBridgeClient]）只依赖下面这些方法；GUT 用脚本化假传输实现同一组方法。
## 收发缓冲放大到协议上限 1 MiB（[WebSocketPeer] 默认 65535，超过会以 1009 关闭或发送失败）。
## 读包顺序固定「先 [method WebSocketPeer.get_packet] 再 [method WebSocketPeer.was_string_packet]」
## （后者取上一条包的类型，颠倒会读到陈旧值）。

const MAX_MESSAGE_BYTES := 1048576

const STATE_CLOSED := 0
const STATE_CONNECTING := 1
const STATE_OPEN := 2

var _peer: WebSocketPeer


func connect_to(url: String) -> int:
	if _peer == null:
		_peer = WebSocketPeer.new()
		_peer.inbound_buffer_size = MAX_MESSAGE_BYTES
		_peer.outbound_buffer_size = MAX_MESSAGE_BYTES
	if _peer.get_ready_state() != WebSocketPeer.STATE_CLOSED:
		_peer.close(-1)
	return _peer.connect_to_url(url)


func poll() -> void:
	if _peer != null:
		_peer.poll()


func get_state() -> int:
	if _peer == null:
		return STATE_CLOSED
	match _peer.get_ready_state():
		WebSocketPeer.STATE_CONNECTING:
			return STATE_CONNECTING
		WebSocketPeer.STATE_OPEN:
			return STATE_OPEN
		_:
			return STATE_CLOSED


func send_text(text: String) -> int:
	if _peer == null or _peer.get_ready_state() != WebSocketPeer.STATE_OPEN:
		return FAILED
	return _peer.send_text(text)


## 排空当前已到达的包：每项 `{text, is_text}`；非文本帧也交给上层忽略。
func take_messages() -> Array:
	var messages: Array = []
	if _peer == null:
		return messages
	while _peer.get_available_packet_count() > 0:
		var packet := _peer.get_packet()
		var was_text := _peer.was_string_packet()
		messages.append({"text": packet.get_string_from_utf8(), "is_text": was_text})
	return messages


## 立即断开（不发关闭帧）：用于连接超时 / 心跳失效 / 停机兜底。
func close_abort() -> void:
	if _peer != null:
		_peer.close(-1)


## 发关闭帧并让对端有机会收尾（状态机继续 poll 直到落到 CLOSED）。
func close_clean(code: int, reason: String) -> void:
	if _peer != null and _peer.get_ready_state() == WebSocketPeer.STATE_OPEN:
		_peer.close(code, reason)


func close_code() -> int:
	if _peer == null:
		return -1
	return _peer.get_close_code()


func close_reason() -> String:
	if _peer == null:
		return ""
	return _peer.get_close_reason()


## 真实的收发缓冲配置（供测试核对 1 MiB 上限确实生效）。
func inbound_buffer_bytes() -> int:
	return _peer.inbound_buffer_size if _peer != null else MAX_MESSAGE_BYTES


func outbound_buffer_bytes() -> int:
	return _peer.outbound_buffer_size if _peer != null else MAX_MESSAGE_BYTES
