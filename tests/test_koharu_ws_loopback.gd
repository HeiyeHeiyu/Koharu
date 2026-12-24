extends GutTest

## 真实回环测试：进程内 TCPServer + WebSocketPeer 当服务端，客户端走真 KoharuBridgeTransport /
## KoharuBridgeClient，覆盖真实握手、分帧、1 MiB 缓冲与收包顺序（不引外部进程、随机端口）。

const KoharuBridgeClient := preload("res://addons/koharu/core/koharu_bridge_client.gd")
const KoharuBridgeTransport := preload("res://addons/koharu/core/koharu_bridge_transport.gd")

const LOOPBACK_MAX_FRAMES := 400

var _tcp: TCPServer
var _server_peer: WebSocketPeer
var _transport: KoharuBridgeTransport
var _client: KoharuBridgeClient
var _port: int = 0
var _server_messages: Array = []


func before_each() -> void:
	_tcp = TCPServer.new()
	var listen_error := _tcp.listen(0, "127.0.0.1")
	assert_eq(listen_error, OK, "loopback TCPServer should listen on an ephemeral port")
	_port = _tcp.get_local_port()
	assert_gt(_port, 0)
	_server_peer = null
	_server_messages = []
	_transport = KoharuBridgeTransport.new()
	_client = KoharuBridgeClient.new(_transport)
	_client.configure("loop-token")
	_client.begin(_port)


func after_each() -> void:
	if _client != null:
		_client.notify_process_exited()
		_client.poll_events()
		_client = null
	if _server_peer != null:
		_server_peer.close(-1)
		_server_peer = null
	if _transport != null:
		_transport.close_abort()
		_transport = null
	if _tcp != null:
		_tcp.stop()
		_tcp = null


func _step() -> void:
	_client.tick()
	if _server_peer == null:
		var connection := _tcp.take_connection()
		if connection != null:
			var peer := WebSocketPeer.new()
			peer.inbound_buffer_size = KoharuBridgeTransport.MAX_MESSAGE_BYTES
			peer.outbound_buffer_size = KoharuBridgeTransport.MAX_MESSAGE_BYTES
			if peer.accept_stream(connection) == OK:
				_server_peer = peer
	else:
		_server_peer.poll()
		while _server_peer.get_available_packet_count() > 0:
			var packet := _server_peer.get_packet()
			var was_text := _server_peer.was_string_packet()
			_server_messages.append({"text": packet.get_string_from_utf8(), "is_text": was_text})


func _condition_met(name: String) -> bool:
	match name:
		"server_open_hello":
			return _server_peer != null and _server_peer.get_ready_state() == WebSocketPeer.STATE_OPEN and _server_messages.size() >= 1
		"client_ready":
			return _client.is_ready()
		"server_got_dispatch":
			return _server_messages.size() >= 2
		"active_cleared":
			return _client.active_id() == ""
		"backoff":
			return _client.get_state() == KoharuBridgeClient.State.BACKOFF
		_:
			return false


func _pump_until(condition: String) -> bool:
	for i in LOOPBACK_MAX_FRAMES:
		await get_tree().process_frame
		_step()
		if _condition_met(condition):
			return true
	return false


func _await_handshake() -> bool:
	var opened := await _pump_until("server_open_hello")
	if not opened:
		return false
	var hello := _server_message_json(0)
	if hello.is_empty() or str(hello.get("type", "")) != "hello":
		return false
	_server_peer.send_text(JSON.stringify({"id": hello["id"], "type": "hello_ok", "payload": {"runtime": "0.1.0", "protocol": 1}}))
	var ready := await _pump_until("client_ready")
	_client.poll_events()
	return ready


func _server_message_json(index: int) -> Dictionary:
	if index < 0 or index >= _server_messages.size():
		return {}
	var entry := _server_messages[index] as Dictionary
	var json := JSON.new()
	if json.parse(str(entry.get("text", ""))) != OK or not (json.data is Dictionary):
		return {}
	return json.data as Dictionary


func _dispatch_payload() -> Dictionary:
	return {
		"anchor_ref": "q-1",
		"anchor": {"editor": "godot"},
		"question": {"text": "这里为什么是灰的？"},
		"context": {"editor_version": "4.7", "project_name": "Koharu"},
		"options": {"mode": "learn", "timeout_ms": 60000},
	}


func test_real_loopback_handshake_sends_hello_and_receives_hello_ok() -> void:
	assert_true(await _await_handshake(), "loopback handshake should finish")
	assert_true(_client.is_ready())
	var hello := _server_message_json(0)
	assert_eq(str(hello.get("type", "")), "hello")
	var payload: Dictionary = hello.get("payload", {})
	assert_eq(str(payload.get("token", "")), "loop-token")
	assert_eq(str(payload.get("runtime", "")), "0.1.0")
	assert_eq(int(payload.get("protocol", 0)), 1)
	assert_eq(_transport.inbound_buffer_bytes(), 1048576, "inbound buffer must be raised to 1 MiB")
	assert_eq(_transport.outbound_buffer_bytes(), 1048576, "outbound buffer must be raised to 1 MiB")


func test_real_loopback_dispatch_and_large_result_roundtrip() -> void:
	assert_true(await _await_handshake(), "loopback handshake should finish")
	var started := _client.dispatch(_dispatch_payload())
	assert_true(bool(started.get("ok", false)))
	var received_dispatch := await _pump_until("server_got_dispatch")
	assert_true(received_dispatch, "server receives dispatch")
	var dispatch_message := _server_message_json(1)
	assert_eq(str(dispatch_message.get("type", "")), "dispatch")
	assert_eq(str(dispatch_message.get("id", "")), str(started.get("id", "")))
	var dispatch_payload: Dictionary = dispatch_message.get("payload", {})
	assert_eq(str(dispatch_payload.get("anchor_ref", "")), "q-1")
	assert_eq(str((dispatch_payload.get("options", {}) as Dictionary).get("mode", "")), "learn")

	var big_text := "看这里。".repeat(50000)
	assert_gt(big_text.to_utf8_buffer().size(), 250000, "payload must exceed the default 64 KiB WebSocket buffer")
	var result := {
		"id": str(started["id"]),
		"type": "result",
		"payload": {
			"output": {"kind": "hint", "anchor_ref": "q-1", "payload": {"text": big_text}},
			"session": {"id": "ses-big", "message_id": "msg-big"},
		},
	}
	_server_peer.send_text(JSON.stringify(result))
	var got_result := await _pump_until("active_cleared")
	assert_true(got_result, "client receives the large result")
	var events := _client.poll_events()
	var result_event := {}
	for event: Variant in events:
		if event is Dictionary and str((event as Dictionary).get("type", "")) == "result":
			result_event = event as Dictionary
	assert_eq(str(result_event.get("id", "")), str(started["id"]))
	var output: Dictionary = result_event.get("output", {})
	assert_eq(str(output.get("kind", "")), "hint")
	assert_eq(str((output.get("payload", {}) as Dictionary).get("text", "")), big_text)
	assert_eq(_client.current_session(), {"id": "ses-big", "message_id": "msg-big"})
	assert_eq(_client.active_id(), "")


func test_real_loopback_multiple_messages_arrive_in_order_with_noise() -> void:
	assert_true(await _await_handshake(), "loopback handshake should finish")
	var started := _client.dispatch(_dispatch_payload())
	_server_peer.send_text("not json at all")
	_server_peer.send_text(JSON.stringify({"id": "x", "type": "progress", "payload": {"ignored": true}}))
	_server_peer.send_text(JSON.stringify({
		"id": str(started["id"]),
		"type": "result",
		"payload": {"output": {"kind": "hint", "anchor_ref": "q-1", "payload": {"text": "第一"}}},
	}))
	_server_peer.send_text(JSON.stringify({"id": str(started["id"]), "type": "result", "payload": {"output": {"kind": "hint", "anchor_ref": "q-1", "payload": {"text": "迟到"}}}}))
	var got_result := await _pump_until("active_cleared")
	assert_true(got_result)
	for i in 4:
		await get_tree().process_frame
		_step()
	var events := _client.poll_events()
	var result_count := 0
	for event: Variant in events:
		if event is Dictionary and str((event as Dictionary).get("type", "")) == "result":
			result_count += 1
			assert_eq(str(((event as Dictionary)["output"] as Dictionary)["payload"]["text"]), "第一")
	assert_eq(result_count, 1, "only the first matching result is delivered")
	assert_true(_client.is_ready(), "noise and late duplicate do not break the connection")


func test_real_loopback_server_abort_moves_client_to_backoff_with_disconnect_event() -> void:
	assert_true(await _await_handshake(), "loopback handshake should finish")
	_client.poll_events()
	_server_peer.close(-1)
	var backed_off := await _pump_until("backoff")
	assert_true(backed_off, "abrupt close should schedule a backoff reconnect")
	var disconnected := false
	for event: Variant in _client.poll_events():
		if event is Dictionary and str((event as Dictionary).get("type", "")) == "disconnected":
			disconnected = true
	assert_true(disconnected)
	assert_false(_client.is_ready())
