@tool
class_name KoharuErrorBridge
extends Logger

## 编辑器进程内的 Logger 桥（Godot 4.5+）：只收 error 级日志，warning 在边界丢弃。
##
## Logger 回调可能来自其他线程，回调内只做加锁入队，不打印、不发信号；
## 主线程在插件 `_process` 里调用 [method drain] 取走批次。

var _mutex := Mutex.new()
var _pending: Array[Dictionary] = []


func _log_error(
		function_name: String,
		file: String,
		line: int,
		code: String,
		rationale: String,
		editor_notify: bool,
		error_type: int,
		script_backtraces: Array[ScriptBacktrace]) -> void:
	if error_type == Logger.ERROR_TYPE_WARNING:
		return
	var stacks := PackedStringArray()
	for backtrace: ScriptBacktrace in script_backtraces:
		if backtrace == null:
			continue
		var formatted := backtrace.format()
		if not formatted.is_empty():
			stacks.append(formatted)
	record({
		"function": function_name,
		"file": file,
		"line": line,
		"code": code,
		"rationale": rationale,
		"editor_notify": editor_notify,
		"error_type": error_type,
		"stack": "\n".join(stacks),
	})


func _log_message(_message: String, _error: bool) -> void:
	pass


## 线程安全入队（[method _log_error] 与测试共用）。
func record(raw_event: Dictionary) -> void:
	_mutex.lock()
	_pending.append(raw_event)
	_mutex.unlock()


## 主线程取走并清空队列。
func drain() -> Array[Dictionary]:
	_mutex.lock()
	var batch: Array[Dictionary] = []
	batch.assign(_pending)
	_pending.clear()
	_mutex.unlock()
	return batch


func pending_count() -> int:
	_mutex.lock()
	var count := _pending.size()
	_mutex.unlock()
	return count
