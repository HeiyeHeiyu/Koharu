extends GutTest

const KoharuSettings := preload("res://addons/koharu/core/koharu_settings.gd")
const KoharuBridgeClient := preload("res://addons/koharu/core/koharu_bridge_client.gd")
const KoharuRuntimeHost := preload("res://addons/koharu/core/koharu_runtime_host.gd")

const WHITELIST := ["SystemRoot", "TEMP", "TMP", "USERPROFILE", "APPDATA", "LOCALAPPDATA", "HOME", "PATH"]
const PROJECT_DIR := "D:/Work/Koharu"


class FakeTransport:
	extends RefCounted

	const STATE_CLOSED := 0
	const STATE_CONNECTING := 1
	const STATE_OPEN := 2

	var state: int = STATE_CLOSED
	var connect_calls: Array = []
	var sent: Array = []
	var inbox: Array = []
	var close_clean_calls: Array = []

	func connect_to(url: String) -> int:
		connect_calls.append(url)
		state = STATE_CONNECTING
		return OK

	func poll() -> void:
		pass

	func get_state() -> int:
		return state

	func send_text(text: String) -> int:
		sent.append(text)
		return OK

	func take_messages() -> Array:
		var out: Array = inbox.duplicate()
		inbox.clear()
		return out

	func close_abort() -> void:
		state = STATE_CLOSED

	func close_clean(code: int, reason: String) -> void:
		close_clean_calls.append({"code": code, "reason": reason})
		state = STATE_CLOSED


class FakeHandle:
	extends RefCounted

	var _pid: int
	var running: bool = true
	var lines: Array = []
	var auto_exit_on_stdin: bool = true
	var killed: int = 0
	var stdin_closed: int = 0

	func _init(pid_value: int) -> void:
		_pid = pid_value

	func pid() -> int:
		return _pid

	func is_running() -> bool:
		return running

	func read_lines() -> Array:
		var out: Array = lines.duplicate()
		lines.clear()
		return out

	func close_stdin() -> void:
		stdin_closed += 1
		if auto_exit_on_stdin:
			running = false

	func kill() -> void:
		killed += 1
		running = false


class FakeSpawner:
	extends RefCounted

	var spawn_calls: Array = []
	var handles: Array = []
	var next_pid: int = 100
	var auto_exit_on_stdin: bool = true
	var fail_next: bool = false

	func spawn(path: String, args: PackedStringArray, env: Dictionary) -> Dictionary:
		spawn_calls.append({"path": path, "args": args, "env": env})
		if fail_next:
			fail_next = false
			return {"ok": false, "handle": null}
		var handle := FakeHandle.new(next_pid)
		next_pid += 1
		handle.auto_exit_on_stdin = auto_exit_on_stdin
		handles.append(handle)
		return {"ok": true, "handle": handle}


var _data_dir: String = ""
var _settings: KoharuSettings
var _spawner: FakeSpawner
var _transport: FakeTransport
var _client: KoharuBridgeClient
var _host: KoharuRuntimeHost
var _clock: Array = [1000]
var _sleep_calls: int = 0
var _sleep_exit_after: int = -1


func before_each() -> void:
	_data_dir = OS.get_temp_dir().path_join("koharu_host_test_%d_%d" % [OS.get_process_id(), randi()])
	DirAccess.make_dir_recursive_absolute(_data_dir)
	_clock = [1000]
	_sleep_calls = 0
	_sleep_exit_after = 0
	_settings = KoharuSettings.new(_data_dir)
	_spawner = FakeSpawner.new()
	_transport = FakeTransport.new()
	_client = KoharuBridgeClient.new(_transport, Callable(self, "_now_ms"), Callable(self, "_random_zero"))
	_host = KoharuRuntimeHost.new(_settings, _data_dir, PROJECT_DIR, {
		"spawner": _spawner,
		"client": _client,
		"now_ms": Callable(self, "_now_ms"),
		"sleep": Callable(self, "_fake_sleep"),
	})


func after_each() -> void:
	_host = null
	_client = null
	_transport = null
	_spawner = null
	_settings = null
	_remove_tree(_data_dir)


func _now_ms() -> int:
	return int(_clock[0])


func _random_zero() -> float:
	return 0.0


func _fake_sleep(milliseconds: int) -> void:
	_sleep_calls += 1
	_clock[0] += milliseconds
	if _sleep_exit_after > 0 and _sleep_calls >= _sleep_exit_after and not _spawner.handles.is_empty():
		(_spawner.handles.back() as FakeHandle).running = false


func _remove_tree(path: String) -> void:
	if not DirAccess.dir_exists_absolute(path):
		return
	for file_name: String in DirAccess.get_files_at(path):
		DirAccess.remove_absolute(path.path_join(file_name))
	for dir_name: String in DirAccess.get_directories_at(path):
		_remove_tree(path.path_join(dir_name))
	DirAccess.remove_absolute(path)


func _managed_path(version: String) -> String:
	return _data_dir.path_join("koharu").path_join("runtime").path_join(version).path_join(KoharuRuntimeHost.runtime_binary_name())


func _create_runtime_file(path: String) -> void:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var file := FileAccess.open(path, FileAccess.WRITE)
	assert_not_null(file)
	file.store_buffer(PackedByteArray([0x4d, 0x5a, 0x2d, 0x73, 0x74, 0x75, 0x62, 0x2d, 0x62, 0x69, 0x6e, 0x61, 0x72, 0x79]))
	file.close()


func _enable_with_managed_runtime(version: String = "0.1.0") -> void:
	_create_runtime_file(_managed_path(version))
	_settings.set_opencode_enabled(true)
	_host.sync_settings()


func _ready_line(port: int = 5000, runtime: String = "0.1.0", protocol: int = 1) -> String:
	return KoharuRuntimeHost.READY_PREFIX + JSON.stringify({"port": port, "runtime": runtime, "protocol": protocol})


func _last_sent_json() -> Dictionary:
	assert_gt(_transport.sent.size(), 0)
	var json := JSON.new()
	assert_eq(json.parse(str(_transport.sent.back())), OK)
	return json.data as Dictionary


func _drive_connect(port: int = 5000) -> FakeHandle:
	var handle := _spawner.handles.back() as FakeHandle
	handle.lines.append(_ready_line(port))
	_host.tick()
	assert_eq(_transport.connect_calls.back(), "ws://127.0.0.1:%d/ws" % port)
	_transport.state = FakeTransport.STATE_OPEN
	_host.tick()
	var hello := _last_sent_json()
	assert_eq(str(hello.get("type", "")), "hello")
	_transport.inbox.append(JSON.stringify({"id": hello["id"], "type": "hello_ok", "payload": {"runtime": "0.1.0", "protocol": 1}}))
	_host.tick()
	assert_eq(_host.status_id(), KoharuRuntimeHost.STATUS_CONNECTED, "hello_ok turns the host connected")
	return handle


# ---------------------------------------------------------------- zero presence & resolution

func test_disabled_by_default_spawns_nothing_and_creates_no_files() -> void:
	_host.sync_settings()
	for i in 5:
		_host.tick()
	assert_eq(_host.status_id(), KoharuRuntimeHost.STATUS_DISABLED)
	assert_eq(_spawner.spawn_calls.size(), 0, "disabled host never spawns")
	assert_false(DirAccess.dir_exists_absolute(_data_dir.path_join("koharu")), "disabled host does not touch disk")
	assert_eq(_host.process_pid(), 0)
	assert_eq(_host.detail_id(), "")
	assert_eq(_host.current_session(), {})


func test_missing_runtime_spawns_nothing_and_reports_not_installed() -> void:
	_settings.set_opencode_enabled(true)
	_host.sync_settings()
	for i in 5:
		_host.tick()
	assert_eq(_host.status_id(), KoharuRuntimeHost.STATUS_NOT_INSTALLED)
	assert_eq(_spawner.spawn_calls.size(), 0, "no runtime binary means no spawn")
	assert_eq(_host.process_pid(), 0)
	assert_false(DirAccess.dir_exists_absolute(_data_dir.path_join("koharu").path_join("logs")), "no log directory created when runtime is missing")


func test_valid_runtime_spawns_with_whitelisted_env_token_project_dir_and_ready_line() -> void:
	_enable_with_managed_runtime()
	assert_eq(_spawner.spawn_calls.size(), 1, "enabling starts the runtime immediately (no lazy start)")
	var call := _spawner.spawn_calls[0] as Dictionary
	assert_eq(str(call["path"]), _managed_path("0.1.0"))
	assert_eq(call["args"], PackedStringArray(["--log-file", KoharuRuntimeHost.log_path_for(_data_dir), "--watch-stdin"]))
	var env: Dictionary = call["env"]
	var token := str(env.get(KoharuRuntimeHost.ENV_TOKEN, ""))
	assert_eq(token.length(), 64, "token is 32 random bytes as hex")
	assert_true(token.is_valid_hex_number(), "token is hex")
	assert_eq(str(env.get(KoharuRuntimeHost.ENV_PROJECT_DIR, "")), PROJECT_DIR)
	for key: String in env.keys():
		assert_true(key == KoharuRuntimeHost.ENV_TOKEN or key == KoharuRuntimeHost.ENV_PROJECT_DIR or WHITELIST.has(key), "unexpected env key: %s" % key)
	assert_eq(_host.status_id(), KoharuRuntimeHost.STATUS_CONNECTING)
	assert_eq(_host.process_pid(), 100)
	assert_eq(_host.detail_id(), "", "managed runtime needs no source note")

	var handle := _spawner.handles.back() as FakeHandle
	handle.lines.append(_ready_line(5000))
	_host.tick()
	assert_eq(_transport.connect_calls.back(), "ws://127.0.0.1:5000/ws")
	_transport.state = FakeTransport.STATE_OPEN
	_host.tick()
	var hello := _last_sent_json()
	assert_eq(str(hello.get("type", "")), "hello")
	assert_eq(str((hello["payload"] as Dictionary).get("token", "")), token, "hello carries the same token as the env")
	_transport.inbox.append(JSON.stringify({"id": hello["id"], "type": "hello_ok", "payload": {"runtime": "0.1.0", "protocol": 1}}))
	_host.tick()
	assert_eq(_host.status_id(), KoharuRuntimeHost.STATUS_CONNECTED)


func test_runtime_path_local_binary_is_used_and_marked_unverified() -> void:
	var local_path := _data_dir.path_join("custom").path_join("my-runtime.exe")
	_create_runtime_file(local_path)
	_create_runtime_file(_managed_path("0.1.0"))
	_settings.set_runtime_path(local_path)
	_settings.set_opencode_enabled(true)
	_host.sync_settings()
	assert_eq(str((_spawner.spawn_calls[0] as Dictionary)["path"]), local_path)
	assert_eq(_host.detail_id(), KoharuRuntimeHost.DETAIL_LOCAL_UNVERIFIED)
	assert_eq(_host.status_id(), KoharuRuntimeHost.STATUS_CONNECTING)


func test_invalid_runtime_path_falls_back_to_managed_with_note() -> void:
	_create_runtime_file(_managed_path("0.1.0"))
	_settings.set_runtime_path("Z:/does/not/exist/koharu-runtime.exe")
	_settings.set_opencode_enabled(true)
	_host.sync_settings()
	assert_eq(str((_spawner.spawn_calls[0] as Dictionary)["path"]), _managed_path("0.1.0"), "falls back to managed copy")
	assert_eq(_host.detail_id(), KoharuRuntimeHost.DETAIL_PATH_FALLBACK)


func test_invalid_runtime_path_without_managed_copy_reports_not_installed_with_fallback_note() -> void:
	_settings.set_runtime_path("Z:/does/not/exist/koharu-runtime.exe")
	_settings.set_opencode_enabled(true)
	_host.sync_settings()
	assert_eq(_host.status_id(), KoharuRuntimeHost.STATUS_NOT_INSTALLED)
	assert_eq(_host.detail_id(), KoharuRuntimeHost.DETAIL_PATH_FALLBACK)
	assert_eq(_spawner.spawn_calls.size(), 0)


func test_managed_runtime_lookup_prefers_highest_semver_and_ignores_non_version_dirs() -> void:
	_create_runtime_file(_managed_path("0.2.0"))
	_create_runtime_file(_managed_path("0.10.0"))
	_create_runtime_file(_managed_path("0.1.0"))
	_create_runtime_file(_data_dir.path_join("koharu").path_join("runtime").path_join("tmp-abc").path_join(KoharuRuntimeHost.runtime_binary_name()))
	var resolved: Dictionary = KoharuRuntimeHost.resolve_runtime(_data_dir, "")
	assert_true(bool(resolved.get("ok", false)))
	assert_eq(str(resolved.get("path", "")), _managed_path("0.10.0"), "highest semver wins")


func test_build_child_env_keeps_only_whitelist_plus_token_and_project_dir() -> void:
	var base := {"SystemRoot": "C:\\Windows", "TEMP": "C:\\Temp", "PATH": "C:\\bin", "XDG_STATE_HOME": "/tmp/xdg-state", "SECRET_KEY": "nope", "AWS_TOKEN": "nope"}
	var env: Dictionary = KoharuRuntimeHost.build_child_env(base, "abc123", "D:/Proj/Game")
	assert_eq(env.keys().size(), 6)
	assert_eq(str(env.get("SystemRoot", "")), "C:\\Windows")
	assert_eq(str(env.get("TEMP", "")), "C:\\Temp")
	assert_eq(str(env.get("PATH", "")), "C:\\bin")
	assert_eq(str(env.get("XDG_STATE_HOME", "")), "/tmp/xdg-state", "XDG_STATE_HOME must reach runtime for bridge discovery dir")
	assert_eq(str(env.get(KoharuRuntimeHost.ENV_TOKEN, "")), "abc123")
	assert_eq(str(env.get(KoharuRuntimeHost.ENV_PROJECT_DIR, "")), "D:/Proj/Game")
	assert_false(env.has("SECRET_KEY"))
	assert_false(env.has("AWS_TOKEN"))
	assert_eq(KoharuRuntimeHost.normalize_project_dir("D:\\Proj\\Game\\"), "D:/Proj/Game")
	assert_eq(KoharuRuntimeHost.normalize_project_dir("D:/Proj//Game/"), "D:/Proj/Game")
	assert_eq(KoharuRuntimeHost.normalize_project_dir("D:/"), "D:/")


# ---------------------------------------------------------------- readiness, timeout, crash backoff

func test_ready_line_ignores_noise_and_malformed_payloads_without_errors() -> void:
	_enable_with_managed_runtime()
	var handle := _spawner.handles.back() as FakeHandle
	handle.lines = [
		"some stdout noise",
		"KOHARU_READY {not json",
		KoharuRuntimeHost.READY_PREFIX + JSON.stringify({"port": 0, "runtime": "0.1.0", "protocol": 1}),
		KoharuRuntimeHost.READY_PREFIX + JSON.stringify({"port": 70000, "runtime": "0.1.0", "protocol": 1}),
		KoharuRuntimeHost.READY_PREFIX + JSON.stringify({"port": 5000, "runtime": 7, "protocol": 1}),
		"KOHARU_READY_NO_SPACE {\"port\":5000}",
	]
	_host.tick()
	assert_eq(_transport.connect_calls.size(), 0, "malformed ready lines never start the client")
	assert_eq(_host.status_id(), KoharuRuntimeHost.STATUS_CONNECTING)

	handle.lines.append(_ready_line(5123))
	_host.tick()
	assert_eq(_transport.connect_calls, ["ws://127.0.0.1:5123/ws"])


func test_five_seconds_without_ready_line_kills_process_and_restarts_with_backoff() -> void:
	_enable_with_managed_runtime()
	var first := _spawner.handles.back() as FakeHandle
	var first_token := str(((_spawner.spawn_calls[0] as Dictionary)["env"] as Dictionary).get(KoharuRuntimeHost.ENV_TOKEN, ""))
	_clock[0] += 4999
	_host.tick()
	assert_true(first.running, "still waiting before 5 seconds")
	assert_eq(_spawner.spawn_calls.size(), 1)
	_clock[0] += 1
	_host.tick()
	assert_eq(first.killed, 1, "not-ready process is killed at 5 seconds")
	assert_eq(_host.status_id(), KoharuRuntimeHost.STATUS_NOT_READY)
	assert_eq(_host.process_pid(), 0)
	_clock[0] += 499
	_host.tick()
	assert_eq(_spawner.spawn_calls.size(), 1, "restart waits 0.5s")
	_clock[0] += 1
	_host.tick()
	assert_eq(_spawner.spawn_calls.size(), 2, "restart happens after 0.5s backoff")
	assert_eq(_host.status_id(), KoharuRuntimeHost.STATUS_CONNECTING)
	var second_token := str(((_spawner.spawn_calls[1] as Dictionary)["env"] as Dictionary).get(KoharuRuntimeHost.ENV_TOKEN, ""))
	assert_ne(second_token, first_token, "each launch gets a fresh token")
	assert_eq(_host.process_pid(), 101)


func test_crash_backoff_sequence_limits_to_three_restarts_and_manual_restart_resets() -> void:
	_enable_with_managed_runtime()
	_clock[0] = 1000
	_spawner.handles.back().running = false
	_host.tick()
	assert_eq(_host.status_id(), KoharuRuntimeHost.STATUS_NOT_READY)
	_clock[0] = 1499
	_host.tick()
	assert_eq(_spawner.spawn_calls.size(), 1)
	_clock[0] = 1500
	_host.tick()
	assert_eq(_spawner.spawn_calls.size(), 2, "first restart after 0.5s")
	_spawner.handles.back().running = false
	_host.tick()
	_clock[0] = 2499
	_host.tick()
	assert_eq(_spawner.spawn_calls.size(), 2)
	_clock[0] = 2500
	_host.tick()
	assert_eq(_spawner.spawn_calls.size(), 3, "second restart after 1s")
	_spawner.handles.back().running = false
	_host.tick()
	_clock[0] = 4499
	_host.tick()
	assert_eq(_spawner.spawn_calls.size(), 3)
	_clock[0] = 4500
	_host.tick()
	assert_eq(_spawner.spawn_calls.size(), 4, "third restart after 2s")
	_spawner.handles.back().running = false
	_host.tick()
	assert_eq(_host.status_id(), KoharuRuntimeHost.STATUS_RESTART_LIMITED, "fourth crash within 60s stops restarting")
	assert_eq(_host.process_pid(), 0)
	_clock[0] += 60000
	_host.tick()
	assert_eq(_spawner.spawn_calls.size(), 4, "limited host stays quiet")

	_host.request_restart()
	assert_eq(_spawner.spawn_calls.size(), 5, "manual restart spawns a new process")
	assert_eq(_host.status_id(), KoharuRuntimeHost.STATUS_CONNECTING)
	_spawner.handles.back().running = false
	_host.tick()
	_clock[0] += 500
	_host.tick()
	assert_eq(_spawner.spawn_calls.size(), 6, "manual restart clears the crash budget back to the 0.5s step")


func test_crash_window_expires_after_sixty_seconds() -> void:
	_enable_with_managed_runtime()
	_spawner.handles.back().running = false
	_host.tick()
	_clock[0] += 500
	_host.tick()
	_spawner.handles.back().running = false
	_host.tick()
	_clock[0] += 1000
	_host.tick()
	assert_eq(_spawner.spawn_calls.size(), 3)
	_clock[0] += 61000
	_spawner.handles.back().running = false
	_host.tick()
	assert_eq(_host.status_id(), KoharuRuntimeHost.STATUS_NOT_READY, "old crashes fall outside the 60s window")
	_clock[0] += 500
	_host.tick()
	assert_eq(_spawner.spawn_calls.size(), 4, "backoff restarts from the first step")


func test_spawn_failure_counts_as_a_failed_start_and_retries() -> void:
	_spawner.fail_next = true
	_enable_with_managed_runtime()
	assert_eq(_spawner.spawn_calls.size(), 1)
	assert_eq(_host.status_id(), KoharuRuntimeHost.STATUS_NOT_READY)
	assert_eq(_host.process_pid(), 0)
	_clock[0] += 500
	_host.tick()
	assert_eq(_spawner.spawn_calls.size(), 2)
	assert_eq(_host.status_id(), KoharuRuntimeHost.STATUS_CONNECTING)


func test_ready_line_protocol_or_version_mismatch_marks_update_required_without_restart() -> void:
	_enable_with_managed_runtime()
	var handle := _spawner.handles.back() as FakeHandle
	handle.lines.append(_ready_line(5000, "0.1.0", 2))
	_host.tick()
	assert_eq(_host.status_id(), KoharuRuntimeHost.STATUS_UPDATE_REQUIRED)
	assert_eq(handle.killed, 1, "incompatible runtime is terminated")
	assert_eq(_host.process_pid(), 0)
	assert_eq(_transport.connect_calls.size(), 0, "client never connects to an incompatible runtime")
	var spawns_before := _spawner.spawn_calls.size()
	_clock[0] += 60000
	_host.tick()
	assert_eq(_spawner.spawn_calls.size(), spawns_before, "update-required host never auto-restarts")

	# 版本过旧同样提示更新。
	_spawner = FakeSpawner.new()
	_host = KoharuRuntimeHost.new(_settings, _data_dir, PROJECT_DIR, {
		"spawner": _spawner,
		"client": _client,
		"now_ms": Callable(self, "_now_ms"),
		"sleep": Callable(self, "_fake_sleep"),
	})
	_host.sync_settings()
	var old_handle := _spawner.handles.back() as FakeHandle
	old_handle.lines.append(_ready_line(5000, "0.0.1", 1))
	_host.tick()
	assert_eq(_host.status_id(), KoharuRuntimeHost.STATUS_UPDATE_REQUIRED)
	assert_eq(old_handle.killed, 1)


func test_hello_protocol_incompatible_event_marks_update_required_and_kills_process() -> void:
	_enable_with_managed_runtime()
	var handle := _spawner.handles.back() as FakeHandle
	handle.lines.append(_ready_line(5000))
	_host.tick()
	_transport.state = FakeTransport.STATE_OPEN
	_host.tick()
	var hello := _last_sent_json()
	_transport.inbox.append(JSON.stringify({"id": hello["id"], "type": "error", "payload": {"code": "protocol_incompatible", "message": "need newer"}}))
	_host.tick()
	assert_eq(_host.status_id(), KoharuRuntimeHost.STATUS_UPDATE_REQUIRED)
	assert_eq(handle.killed, 1)
	assert_eq(_host.process_pid(), 0)


func test_nonexecutable_local_runtime_path_falls_back_to_managed_copy() -> void:
	var bogus := _data_dir.path_join("custom").path_join("not-executable.exe")
	DirAccess.make_dir_recursive_absolute(bogus.get_base_dir())
	var file := FileAccess.open(bogus, FileAccess.WRITE)
	assert_not_null(file)
	file.store_string("not a binary")
	file.close()
	_create_runtime_file(_managed_path("0.1.0"))
	assert_false(KoharuRuntimeHost.is_executable_file(bogus), "text file is rejected before spawning")
	assert_true(KoharuRuntimeHost.is_executable_file(_managed_path("0.1.0")))
	_settings.set_runtime_path(bogus)
	_settings.set_opencode_enabled(true)
	_host.sync_settings()
	assert_eq(_spawner.spawn_calls.size(), 1)
	assert_eq(str((_spawner.spawn_calls[0] as Dictionary)["path"]), _managed_path("0.1.0"), "falls back to managed copy")
	assert_eq(_host.detail_id(), KoharuRuntimeHost.DETAIL_PATH_FALLBACK)


func test_nonexecutable_managed_copy_is_not_installed_and_never_spawned() -> void:
	var managed := _managed_path("0.1.0")
	DirAccess.make_dir_recursive_absolute(managed.get_base_dir())
	var file := FileAccess.open(managed, FileAccess.WRITE)
	assert_not_null(file)
	file.store_string("not a binary")
	file.close()
	_settings.set_opencode_enabled(true)
	_host.sync_settings()
	assert_eq(_host.status_id(), KoharuRuntimeHost.STATUS_NOT_INSTALLED)
	assert_eq(_spawner.spawn_calls.size(), 0, "non-executable managed copy is not spawned")


func test_install_while_enabled_is_picked_up_on_next_settings_sync() -> void:
	_settings.set_opencode_enabled(true)
	_host.sync_settings()
	assert_eq(_host.status_id(), KoharuRuntimeHost.STATUS_NOT_INSTALLED)
	assert_eq(_spawner.spawn_calls.size(), 0)
	_create_runtime_file(_managed_path("0.1.0"))
	_host.sync_settings()
	assert_eq(_spawner.spawn_calls.size(), 1, "once the runtime appears, a settings sync starts it")
	assert_eq(_host.status_id(), KoharuRuntimeHost.STATUS_CONNECTING)
	assert_eq(_host.process_pid(), 100)


func test_enable_during_stop_grace_kills_old_process_before_spawning_new() -> void:
	_spawner.auto_exit_on_stdin = false
	_enable_with_managed_runtime()
	var old_handle := _drive_connect(5000)
	_settings.set_opencode_enabled(false)
	_host.sync_settings()
	assert_eq(old_handle.killed, 0, "stop grace has not expired yet")
	var old_pid := old_handle.pid()
	_settings.set_opencode_enabled(true)
	_host.sync_settings()
	assert_eq(old_handle.killed, 1, "old process is hard-killed instead of leaking")
	assert_eq(_spawner.spawn_calls.size(), 2)
	var new_handle := _spawner.handles.back() as FakeHandle
	assert_ne(new_handle.pid(), old_pid)
	assert_eq(_host.status_id(), KoharuRuntimeHost.STATUS_CONNECTING)
	assert_eq(_host.process_pid(), new_handle.pid())
	_clock[0] += 500
	_host.tick()
	assert_eq(old_handle.killed, 1, "old handle is not touched again after the respawn")


# ---------------------------------------------------------------- shutdown, session & lifecycle

func test_session_from_result_is_exposed_and_reset_on_next_process() -> void:
	_enable_with_managed_runtime()
	_drive_connect(5000)
	var started := _client.dispatch({"anchor_ref": "q-1", "anchor": {"editor": "godot"}, "question": {"text": "为什么"}, "context": {"editor_version": "4.7", "project_name": "Koharu"}, "options": {"mode": "learn", "timeout_ms": 60000}})
	assert_true(bool(started.get("ok", false)))
	var result := JSON.stringify({
		"id": str(started["id"]),
		"type": "result",
		"payload": {"output": {"kind": "hint", "anchor_ref": "q-1", "payload": {"text": "看看"}}, "session": {"id": "ses-1", "message_id": "msg-1"}},
	})
	_transport.inbox.append(result)
	_host.tick()
	assert_eq(_host.current_session(), {"id": "ses-1", "message_id": "msg-1"})
	assert_eq(_host.status_id(), KoharuRuntimeHost.STATUS_CONNECTED)
	_settings.set_opencode_enabled(false)
	_host.sync_settings()
	_settings.set_opencode_enabled(true)
	_host.sync_settings()
	assert_eq(_host.current_session(), {}, "next runtime process starts without cached session")
	assert_eq(_spawner.spawn_calls.size(), 2)


func test_disable_sends_shutdown_and_finishes_when_process_exits_from_stdin_eof() -> void:
	_enable_with_managed_runtime()
	var handle := _drive_connect(5000)
	_settings.set_opencode_enabled(false)
	_host.sync_settings()
	var shutdown := _last_sent_json()
	assert_eq(str(shutdown.get("type", "")), "shutdown")
	assert_false(shutdown.has("id"))
	assert_eq(shutdown["payload"], {})
	assert_eq(_transport.close_clean_calls.size(), 1)
	assert_eq(handle.stdin_closed, 1, "stdin pipe is closed as the --watch-stdin fallback")
	assert_eq(_host.status_id(), KoharuRuntimeHost.STATUS_DISABLED)
	assert_eq(_host.process_pid(), 0)
	assert_eq(handle.killed, 0, "process exited on its own, no hard kill needed")
	var spawns_before := _spawner.spawn_calls.size()
	_clock[0] += 60000
	_host.tick()
	assert_eq(_spawner.spawn_calls.size(), spawns_before, "disabled host does not respawn")


func test_disable_hard_kills_after_one_second_when_process_ignores_shutdown() -> void:
	_spawner.auto_exit_on_stdin = false
	_enable_with_managed_runtime()
	var handle := _drive_connect(5000)
	_settings.set_opencode_enabled(false)
	_host.sync_settings()
	assert_eq(_host.status_id(), KoharuRuntimeHost.STATUS_DISABLED)
	assert_eq(handle.killed, 0, "wait up to one second before hard kill")
	_clock[0] += 999
	_host.tick()
	assert_eq(handle.killed, 0)
	_clock[0] += 1
	_host.tick()
	assert_eq(handle.killed, 1, "hard kill after one second")
	assert_eq(_host.process_pid(), 0)
	assert_eq(_host.status_id(), KoharuRuntimeHost.STATUS_DISABLED)
	_clock[0] += 5000
	_host.tick()
	assert_eq(handle.killed, 1, "no repeated kills")


func test_shutdown_blocking_waits_one_second_using_injected_sleep_then_kills() -> void:
	_spawner.auto_exit_on_stdin = false
	_sleep_exit_after = -1
	_enable_with_managed_runtime()
	var handle := _spawner.handles.back() as FakeHandle
	_host.shutdown_blocking()
	assert_eq(handle.killed, 1, "process that ignores the shutdown request is killed")
	assert_eq(_sleep_calls, 50, "waited 50 x 20ms = 1 second")
	assert_eq(_host.status_id(), KoharuRuntimeHost.STATUS_DISABLED)
	assert_eq(_host.process_pid(), 0)


func test_shutdown_blocking_returns_early_when_process_exits_within_grace() -> void:
	_spawner.auto_exit_on_stdin = false
	_sleep_exit_after = 2
	_enable_with_managed_runtime()
	var handle := _spawner.handles.back() as FakeHandle
	_host.shutdown_blocking()
	assert_eq(handle.killed, 0, "clean exit within 1 second needs no hard kill")
	assert_eq(_sleep_calls, 2)
	assert_eq(handle.stdin_closed, 1)


func test_disable_while_waiting_for_restart_cancels_respawn() -> void:
	_enable_with_managed_runtime()
	_spawner.handles.back().running = false
	_host.tick()
	assert_eq(_host.status_id(), KoharuRuntimeHost.STATUS_NOT_READY)
	_settings.set_opencode_enabled(false)
	_host.sync_settings()
	assert_eq(_host.status_id(), KoharuRuntimeHost.STATUS_DISABLED)
	_clock[0] += 60000
	_host.tick()
	assert_eq(_spawner.spawn_calls.size(), 1, "pending restart is cancelled by disabling")


func test_connected_runtime_that_crashes_returns_to_not_ready_then_reconnects() -> void:
	_enable_with_managed_runtime()
	var handle := _drive_connect(5000)
	handle.running = false
	_host.tick()
	assert_eq(_host.status_id(), KoharuRuntimeHost.STATUS_NOT_READY)
	assert_eq(_host.current_session(), {})
	_clock[0] += 500
	_host.tick()
	assert_eq(_spawner.spawn_calls.size(), 2)
	_drive_connect(5001)
	assert_eq(_host.status_id(), KoharuRuntimeHost.STATUS_CONNECTED)
