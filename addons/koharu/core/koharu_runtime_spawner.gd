@tool
class_name KoharuRuntimeSpawner
extends RefCounted

## 拉起本地运行时子进程的真实现（[method spawn]）；GUT 用脚本化假 spawner / 假句柄替换。
##
## Godot 4.7 的 [method OS.execute_with_pipe] / [method OS.create_process] 不接受按子进程传入的
## 环境字典，只能经 [method OS.set_environment] 写进当前进程再由子进程继承：这里在拉起前写入
## 白名单变量与 `KOHARU_RUNTIME_TOKEN` / `KOHARU_PROJECT_DIR`，拉起成功后恢复编辑器原有的同名变量
## （token 不留在编辑器进程环境里）。编辑器进程自身的其余环境变量仍由引擎随子进程继承，
## 这一点受引擎 API 限制，运行时侧不读取它们。
## stdout 是非阻塞管道（[FileAccess]）：只在子进程仍存活时读可用字节，避免 Windows 管道断开后
## `PeekNamedPipe` 打印引擎错误。


## 返回 `{"ok": bool, "handle": 句柄或 null}`。`handle` 提供 `pid()`、`read_lines()`、
## `is_running()`、`close_stdin()`、`kill()`。
func spawn(program_path: String, arguments: PackedStringArray, env: Dictionary) -> Dictionary:
	var previous: Dictionary = {}
	for key: String in env.keys():
		previous[key] = OS.get_environment(key)
	for key: String in env.keys():
		OS.set_environment(key, str(env[key]))
	var result: Variant = OS.execute_with_pipe(program_path, arguments, false)
	for key: String in previous.keys():
		var old_value := str(previous[key])
		if old_value.is_empty():
			OS.unset_environment(key)
		else:
			OS.set_environment(key, old_value)
	if not (result is Dictionary):
		return {"ok": false, "handle": null}
	var info := result as Dictionary
	var stdio: Variant = info.get("stdio")
	var pid := int(info.get("pid", -1))
	if not (stdio is FileAccess) or pid <= 0:
		return {"ok": false, "handle": null}
	return {"ok": true, "handle": PipeHandle.new(pid, stdio as FileAccess)}


## 管道子进程句柄：非阻塞读 stdout 行、存活检测、关闭管道（触发 `--watch-stdin` EOF）与硬杀。
class PipeHandle:
	extends RefCounted

	const STDOUT_BUFFER_LIMIT := 65536

	var _pid: int
	var _stdio: FileAccess
	var _buffer: String = ""
	var _closed: bool = false
	var _exited: bool = false

	func _init(pid_value: int, stdio: FileAccess) -> void:
		_pid = pid_value
		_stdio = stdio

	func pid() -> int:
		return _pid

	func is_running() -> bool:
		if _exited:
			return false
		if not OS.is_process_running(_pid):
			_exited = true
			return false
		return true

	## 读取 stdout 上已到达的完整行（去掉行尾空白）；未就绪或已退出返回空数组。
	func read_lines() -> Array:
		var lines: Array = []
		if _stdio == null or _closed or _exited:
			return lines
		if not OS.is_process_running(_pid):
			_exited = true
			return lines
		var available := _stdio.get_length()
		if available <= 0:
			return lines
		var chunk := _stdio.get_buffer(mini(available, STDOUT_BUFFER_LIMIT))
		_buffer += chunk.get_string_from_utf8()
		if _buffer.length() > STDOUT_BUFFER_LIMIT:
			# 子进程往 stdout 灌无换行的垃圾时不在内存里无限攒。
			_buffer = _buffer.substr(_buffer.length() - STDOUT_BUFFER_LIMIT)
		while true:
			var newline := _buffer.find("\n")
			if newline < 0:
				break
			var line := _buffer.substr(0, newline).strip_edges()
			_buffer = _buffer.substr(newline + 1)
			if not line.is_empty():
				lines.append(line)
		return lines

	## 关闭管道两端：stdin 写端关闭让 `--watch-stdin` 的运行时收到 EOF 自行退出。
	func close_stdin() -> void:
		if _closed:
			return
		_closed = true
		if _stdio != null:
			_stdio.close()
			_stdio = null

	func kill() -> void:
		if not _exited and OS.is_process_running(_pid):
			OS.kill(_pid)
		close_stdin()
