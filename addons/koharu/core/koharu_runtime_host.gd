@tool
class_name KoharuRuntimeHost
extends RefCounted

## 本地运行时进程托管（纯逻辑，不依赖场景树与编辑器 API；时间 / 拉起 / 睡眠可注入）。
##
## 启用 `opencode_enabled` 且运行时有效时由插件在编辑器就绪后立刻拉起（不懒启动）：每次拉起生成
## 一次性 32 字节随机 hex 门票走 `KOHARU_RUNTIME_TOKEN`，连同 `KOHARU_PROJECT_DIR` 与系统变量白名单
## 传给子进程；只认 stdout 的 `KOHARU_READY ` 前缀解析端口 / 版本 / 协议（其它行忽略）。协议或版本
## 不匹配提示「运行时需要更新」并停手；5 秒未就绪按退避重启；运行时自己崩按 0.5 / 1 / 2 秒重启，
## 60 秒内最多 3 次后停手等用户点「重启运行时」。停用 / 退出先发 WS 停机并关闭管道（触发
## `--watch-stdin` EOF），等最多 1 秒后硬杀；编辑器退出走阻塞版收尾；绝不触碰 opencode 桌面端。
## 未启用、运行时缺失或路径无效时不 spawn、不弹窗、不打错误、不阻塞（状态只进设置面板）。
## 状态只由 [method tick] / [method disable] / [method request_restart] 推进；插件每帧 tick 并读
## [method status_id] / [method detail_id]。

const STATUS_DISABLED := "disabled"
const STATUS_NOT_INSTALLED := "not_installed"
const STATUS_CONNECTING := "connecting"
const STATUS_CONNECTED := "connected"
const STATUS_NOT_READY := "not_ready"
const STATUS_UPDATE_REQUIRED := "update_required"
const STATUS_RESTART_LIMITED := "restart_limited"

const DETAIL_NONE := ""
const DETAIL_LOCAL_UNVERIFIED := "local_unverified"
const DETAIL_PATH_FALLBACK := "path_fallback"

const READY_PREFIX := "KOHARU_READY "
const READY_TIMEOUT_MS := 5000
const RESTART_BACKOFF_MS := [500, 1000, 2000]
const MAX_RESTARTS_PER_WINDOW := 3
const CRASH_WINDOW_MS := 60000
const SHUTDOWN_WAIT_MS := 1000
const SHUTDOWN_POLL_MS := 20

const RUNTIME_ROOT_DIR := "koharu"
const RUNTIME_SUBDIR := "runtime"
const RUNTIME_BINARY := "koharu-runtime"
const LOGS_SUBDIR := "logs"
const LOG_FILENAME := "runtime.log"
const ENV_WHITELIST := ["SystemRoot", "TEMP", "TMP", "USERPROFILE", "APPDATA", "LOCALAPPDATA", "HOME", "PATH", "XDG_STATE_HOME"]
const ENV_TOKEN := "KOHARU_RUNTIME_TOKEN"
const ENV_PROJECT_DIR := "KOHARU_PROJECT_DIR"
const TOKEN_BYTES := 32

var _settings: KoharuSettings
var _data_dir: String
var _project_dir: String
var _spawner: Object
var _client: KoharuBridgeClient
var _now_fn: Callable
var _sleep_fn: Callable

var _enabled: bool = false
var _status: String = STATUS_DISABLED
var _detail: String = DETAIL_NONE
var _handle: Object = null
var _pid: int = 0
var _token: String = ""
var _spawned_at_ms: int = 0
var _ready: bool = false
var _stopping: bool = false
var _stop_deadline_ms: int = 0
var _waiting_restart: bool = false
var _restart_at_ms: int = 0
var _crash_times: Array = []


func _init(settings: KoharuSettings, data_dir: String, project_dir: String, dependencies: Dictionary = {}) -> void:
	_settings = settings
	_data_dir = data_dir
	_project_dir = normalize_project_dir(project_dir)
	var spawner: Variant = dependencies.get("spawner")
	_spawner = spawner if spawner != null else KoharuRuntimeSpawner.new()
	var client: Variant = dependencies.get("client")
	if client is KoharuBridgeClient:
		_client = client as KoharuBridgeClient
	else:
		_client = KoharuBridgeClient.new()
	var now_fn: Variant = dependencies.get("now_ms")
	_now_fn = Callable(self, "_default_now_ms")
	if now_fn is Callable and (now_fn as Callable).is_valid():
		_now_fn = now_fn as Callable
	var sleep_fn: Variant = dependencies.get("sleep")
	_sleep_fn = Callable(self, "_default_sleep")
	if sleep_fn is Callable and (sleep_fn as Callable).is_valid():
		_sleep_fn = sleep_fn as Callable


func _default_now_ms() -> int:
	return Time.get_ticks_msec()


func _default_sleep(milliseconds: int) -> void:
	OS.delay_msec(milliseconds)


# ---------------------------------------------------------------- public surface

func status_id() -> String:
	return _status


## 状态旁注：本地来源未校验 / 自定义路径无效回退托管 / 无。
func detail_id() -> String:
	return _detail


## 收到 `result.payload.session` 时缓存的「当前项目会话」；未出现时为空字典。
func current_session() -> Dictionary:
	return _client.current_session()


## 当前托管子进程 pid；没有子进程时为 0（真实状态查询，供实机探针核对拉起与退出）。
func process_pid() -> int:
	return _pid


## 面板改设置后调用：按 `opencode_enabled` 同步托管（开 → 拉起，关 → 停机）；已启用但上次因
## 未安装运行时没拉起，装好后这里再解析一次即可接上。
func sync_settings() -> void:
	if _settings == null:
		return
	var wanted := _settings.is_opencode_enabled()
	if wanted and not _enabled:
		enable()
	elif wanted and _enabled and _status == STATUS_NOT_INSTALLED:
		_start_process()
	elif not wanted and _enabled:
		disable()


func enable() -> void:
	if _enabled and _status != STATUS_DISABLED:
		return
	# 上一轮停用还在等 1 秒宽限期时又被启用：先硬杀旧子进程再拉新进程，避免泄漏。
	if _stopping and _handle != null:
		_client.notify_process_exited()
		_clear_client_events()
		_handle.kill()
		_handle = null
		_pid = 0
		_ready = false
	_stopping = false
	_enabled = true
	_waiting_restart = false
	_restart_at_ms = 0
	_crash_times.clear()
	_start_process()


func disable() -> void:
	if not _enabled:
		_set_status(STATUS_DISABLED)
		return
	_enabled = false
	_waiting_restart = false
	_restart_at_ms = 0
	_crash_times.clear()
	if _handle == null:
		_client.notify_process_exited()
		_clear_client_events()
		_ready = false
		_set_status(STATUS_DISABLED)
		return
	var handle := _handle
	_client.stop_graceful()
	handle.close_stdin()
	_ready = false
	if not handle.is_running():
		_finish_stop()
		return
	_stopping = true
	_stop_deadline_ms = _now() + SHUTDOWN_WAIT_MS
	_set_status(STATUS_DISABLED)


## 「重启运行时」：清掉崩溃计数，立刻拉起新进程（仅在反复退出停手态可用）。
func request_restart() -> void:
	if not _enabled or _status != STATUS_RESTART_LIMITED:
		return
	if _handle != null:
		_client.stop_graceful()
		_handle.kill()
		_handle = null
		_pid = 0
	_client.notify_process_exited()
	_clear_client_events()
	_crash_times.clear()
	_waiting_restart = false
	_restart_at_ms = 0
	_stopping = false
	_ready = false
	_start_process()


## 主线程每帧推进：读 stdout 就绪行、超时 / 退避 / 停机计时、客户端 tick 与事件归并。
func tick() -> void:
	if _stopping:
		_advance_stopping()
		return
	if not _enabled or _status == STATUS_UPDATE_REQUIRED or _status == STATUS_RESTART_LIMITED or _status == STATUS_NOT_INSTALLED:
		return
	if _waiting_restart:
		if _now() >= _restart_at_ms:
			_waiting_restart = false
			_start_process()
		return
	if _handle == null:
		return
	_poll_process()
	if _handle == null or not _enabled or _stopping:
		return
	if _status == STATUS_UPDATE_REQUIRED:
		return
	_client.tick()
	_drain_client_events()


## 编辑器退出 / 插件停用时的阻塞收尾：先发 WS 停机并关闭管道，最多等 1 秒，否则硬杀。
func shutdown_blocking() -> void:
	_waiting_restart = false
	_restart_at_ms = 0
	if _handle == null:
		_enabled = false
		_stopping = false
		_set_status(STATUS_DISABLED)
		return
	var handle := _handle
	_client.stop_graceful()
	_clear_client_events()
	handle.close_stdin()
	var waited := 0
	while handle.is_running() and waited < SHUTDOWN_WAIT_MS:
		_sleep_fn.call(SHUTDOWN_POLL_MS)
		waited += SHUTDOWN_POLL_MS
	if handle.is_running():
		handle.kill()
	_handle = null
	_pid = 0
	_ready = false
	_enabled = false
	_stopping = false
	_crash_times.clear()
	_set_status(STATUS_DISABLED)


# ---------------------------------------------------------------- process lifecycle

func _start_process() -> void:
	_detail = DETAIL_NONE
	var custom_path := _settings.runtime_path() if _settings != null else ""
	var resolved := resolve_runtime(_data_dir, custom_path)
	if bool(resolved.get("fallback", false)):
		_detail = DETAIL_PATH_FALLBACK
	elif str(resolved.get("source", "")) == "local":
		_detail = DETAIL_LOCAL_UNVERIFIED
	if not bool(resolved.get("ok", false)):
		_handle = null
		_pid = 0
		_ready = false
		_set_status(STATUS_NOT_INSTALLED)
		return
	_ensure_logs_dir()
	_token = generate_token()
	_client.configure(_token, KoharuBridgeClient.MIN_RUNTIME_VERSION)
	var arguments := PackedStringArray(["--log-file", log_path_for(_data_dir), "--watch-stdin"])
	var env := build_child_env(collect_base_env(), _token, _project_dir)
	var spawned: Dictionary = _spawner.spawn(str(resolved["path"]), arguments, env)
	var handle: Variant = spawned.get("handle")
	if not bool(spawned.get("ok", false)) or handle == null or not (handle is Object):
		_handle = null
		_pid = 0
		_handle_process_failure()
		return
	_handle = handle
	_pid = int(_handle.pid())
	_spawned_at_ms = _now()
	_ready = false
	_stopping = false
	_waiting_restart = false
	_restart_at_ms = 0
	_set_status(STATUS_CONNECTING)


func _poll_process() -> void:
	var handle := _handle
	if handle == null:
		return
	if not handle.is_running():
		_handle_process_exit()
		return
	var lines: Array = handle.read_lines()
	for line: String in lines:
		_consume_stdout_line(line)
		if _handle == null or _status == STATUS_UPDATE_REQUIRED:
			return
	if _ready:
		return
	if _now() - _spawned_at_ms >= READY_TIMEOUT_MS:
		_handle_process_failure()
		return
	if not handle.is_running():
		_handle_process_exit()


func _consume_stdout_line(line: String) -> void:
	if not line.begins_with(READY_PREFIX) or _ready:
		return
	var parsed: Variant = KoharuBridgeClient.parse_json(line.substr(READY_PREFIX.length()))
	if not (parsed is Dictionary):
		return
	var info := parsed as Dictionary
	var port_value: Variant = info.get("port")
	var runtime_value: Variant = info.get("runtime")
	var protocol_value: Variant = info.get("protocol")
	if not (port_value is int or port_value is float) or not (runtime_value is String) or not (protocol_value is int or protocol_value is float):
		return
	var port := int(port_value)
	if port <= 0 or port > 65535:
		return
	var runtime := str(runtime_value)
	if int(protocol_value) != KoharuBridgeClient.PROTOCOL_VERSION or not KoharuBridgeClient.version_at_least(runtime, KoharuBridgeClient.MIN_RUNTIME_VERSION):
		_enter_update_required()
		return
	_ready = true
	_client.begin(port)


func _handle_process_exit() -> void:
	_handle_process_failure()


func _handle_process_failure() -> void:
	var handle := _handle
	_handle = null
	_pid = 0
	_ready = false
	if handle != null:
		handle.kill()
	_client.notify_process_exited()
	_clear_client_events()
	if not _enabled:
		_set_status(STATUS_DISABLED)
		return
	_now_crash_window()
	_crash_times.append(_now())
	var failures := _crash_times.size()
	if failures > MAX_RESTARTS_PER_WINDOW:
		_waiting_restart = false
		_set_status(STATUS_RESTART_LIMITED)
		return
	var delay := int(RESTART_BACKOFF_MS[mini(failures - 1, RESTART_BACKOFF_MS.size() - 1)])
	_restart_at_ms = _now() + delay
	_waiting_restart = true
	_set_status(STATUS_NOT_READY)


func _enter_update_required() -> void:
	var handle := _handle
	_handle = null
	_pid = 0
	_ready = false
	_waiting_restart = false
	_restart_at_ms = 0
	_client.notify_process_exited()
	_clear_client_events()
	if handle != null:
		handle.kill()
	_set_status(STATUS_UPDATE_REQUIRED)


func _advance_stopping() -> void:
	var handle := _handle
	if handle == null:
		_finish_stop()
		return
	if not handle.is_running():
		_finish_stop()
		return
	if _now() >= _stop_deadline_ms:
		handle.kill()
		_finish_stop()


func _finish_stop() -> void:
	var handle := _handle
	_handle = null
	_pid = 0
	_stopping = false
	_ready = false
	if handle != null and handle.is_running():
		handle.kill()
	_clear_client_events()
	_set_status(STATUS_DISABLED)


func _drain_client_events() -> void:
	var events := _client.poll_events()
	for event: Dictionary in events:
		match str(event.get("type", "")):
			"connected":
				_set_status(STATUS_CONNECTED)
			"disconnected":
				if _enabled and not _stopping and _handle != null:
					_set_status(STATUS_NOT_READY)
			"protocol_mismatch":
				_enter_update_required()
				return


func _clear_client_events() -> void:
	_client.poll_events()


func _now_crash_window() -> void:
	var cutoff := _now() - CRASH_WINDOW_MS
	var kept: Array = []
	for timestamp: Variant in _crash_times:
		if int(timestamp) > cutoff:
			kept.append(int(timestamp))
	_crash_times = kept


func _set_status(new_status: String) -> void:
	_status = new_status


func _now() -> int:
	return int(_now_fn.call())


# ---------------------------------------------------------------- helpers / static seams

## 归一化项目根绝对路径：简化路径段、统一正斜杠、去末尾分隔符（保留根目录）。
static func normalize_project_dir(project_dir: String) -> String:
	var normalized := project_dir.strip_edges().simplify_path().replace("\\", "/")
	while normalized.length() > 1 and normalized.ends_with("/") and not normalized.ends_with(":/"):
		normalized = normalized.substr(0, normalized.length() - 1)
	return normalized


static func log_path_for(data_dir: String) -> String:
	return data_dir.path_join(RUNTIME_ROOT_DIR).path_join(LOGS_SUBDIR).path_join(LOG_FILENAME)


static func runtime_root_for(data_dir: String) -> String:
	return data_dir.path_join(RUNTIME_ROOT_DIR).path_join(RUNTIME_SUBDIR)


static func runtime_binary_name() -> String:
	return RUNTIME_BINARY + ".exe" if OS.get_name() == "Windows" else RUNTIME_BINARY


## 可执行文件的最小校验：存在、文件头是 Windows PE / ELF / Mach-O 之一；非 Windows 还要求
## 属主 / 组 / 其它任一执行位。无效 / 不可执行的本地路径按回退托管副本处理，绝不交给
## [method OS.execute_with_pipe]（对非可执行文件它会打印引擎 ERROR）。
static func is_executable_file(path: String) -> bool:
	if path.is_empty() or not FileAccess.file_exists(path):
		return false
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return false
	var head := file.get_buffer(4)
	file.close()
	if not _has_executable_magic(head):
		return false
	if OS.get_name() != "Windows" and (FileAccess.get_unix_permissions(path) & 0x49) == 0:
		return false
	return true


static func _has_executable_magic(head: PackedByteArray) -> bool:
	if head.size() < 2:
		return false
	if head[0] == 0x4d and head[1] == 0x5a:
		return true
	if head.size() < 4:
		return false
	if head[0] == 0x7f and head[1] == 0x45 and head[2] == 0x4c and head[3] == 0x46:
		return true
	var mach_o_magics := [
		[0xfe, 0xed, 0xfa, 0xce], [0xfe, 0xed, 0xfa, 0xcf],
		[0xce, 0xfa, 0xed, 0xfe], [0xcf, 0xfa, 0xed, 0xfe], [0xca, 0xfe, 0xba, 0xbe],
	]
	for magic: Array in mach_o_magics:
		if head[0] == magic[0] and head[1] == magic[1] and head[2] == magic[2] and head[3] == magic[3]:
			return true
	return false


## 解析可用的运行时可执行文件：`runtime_path` 非空且可执行 → 本地来源；否则找用户数据目录下
## 托管副本 `koharu/runtime/<semver>/koharu-runtime(.exe)` 取最高版本；自定义路径无效时标记回退。
static func resolve_runtime(data_dir: String, runtime_path_value: String) -> Dictionary:
	var custom := runtime_path_value.strip_edges()
	var custom_valid := not custom.is_empty() and is_executable_file(custom)
	if custom_valid:
		return {"ok": true, "path": custom, "source": "local", "fallback": false}
	var managed := find_managed_runtime(data_dir)
	if not managed.is_empty():
		return {"ok": true, "path": managed, "source": "managed", "fallback": not custom.is_empty()}
	return {"ok": false, "path": "", "source": "", "fallback": not custom.is_empty()}


static func find_managed_runtime(data_dir: String) -> String:
	var root := runtime_root_for(data_dir)
	if not DirAccess.dir_exists_absolute(root):
		return ""
	var binary := runtime_binary_name()
	var best_path := ""
	var best_version := ""
	for dir_name: String in DirAccess.get_directories_at(root):
		if not KoharuBridgeClient.version_at_least(dir_name, "0.0.0"):
			continue
		var candidate := root.path_join(dir_name).path_join(binary)
		if not is_executable_file(candidate):
			continue
		if best_version.is_empty() or (dir_name != best_version and KoharuBridgeClient.version_at_least(dir_name, best_version)):
			best_version = dir_name
			best_path = candidate
	return best_path


static func generate_token() -> String:
	return Crypto.new().generate_random_bytes(TOKEN_BYTES).hex_encode()


static func collect_base_env() -> Dictionary:
	var env: Dictionary = {}
	for key: String in ENV_WHITELIST:
		var value := OS.get_environment(key)
		if not value.is_empty():
			env[key] = value
	return env


## 子进程环境 = 白名单里编辑器实际有的变量 + `KOHARU_RUNTIME_TOKEN` + `KOHARU_PROJECT_DIR`。
static func build_child_env(base_env: Dictionary, token: String, project_dir: String) -> Dictionary:
	var env: Dictionary = {}
	for key: String in ENV_WHITELIST:
		var value: Variant = base_env.get(key)
		if value is String and not (value as String).is_empty():
			env[key] = value as String
	env[ENV_TOKEN] = token
	env[ENV_PROJECT_DIR] = project_dir
	return env


func _ensure_logs_dir() -> void:
	var logs_dir := log_path_for(_data_dir).get_base_dir()
	if not DirAccess.dir_exists_absolute(logs_dir):
		DirAccess.make_dir_recursive_absolute(logs_dir)
