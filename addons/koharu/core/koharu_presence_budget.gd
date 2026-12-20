@tool
class_name KoharuPresenceBudget
extends RefCounted

## 出场预算（纯逻辑）：只对 error 触发；同一条报错（同文件 + 同错误类型 + 同报错行）
## 在冷却窗口内只出场一次；不同报错各自独立。时间由调用方传入（秒），便于无头测试。

const DEFAULT_COOLDOWN_SECONDS := 60.0
const ERROR_TYPE_WARNING := "warning"

var cooldown_seconds: float = DEFAULT_COOLDOWN_SECONDS

var _last_shown_at: Dictionary = {}


func _init(p_cooldown_seconds: float = DEFAULT_COOLDOWN_SECONDS) -> void:
	cooldown_seconds = maxf(p_cooldown_seconds, 0.0)


## 判重键：同文件 + 同错误类型 + 同报错行（错误类型取协议锚点的 error.error_type，
## 即 Logger 的 error / script / shader）。
static func key_for(anchor: Dictionary) -> String:
	var error := _error_of(anchor)
	if error.is_empty():
		return ""
	return "%s|%s|%s" % [
		str(error.get("file", "")),
		str(error.get("error_type", "")),
		str(error.get("line", "")),
	]


## 尝试占用一次出场机会：允许则记录本次时间并返回 true，冷却中/无效锚点/warning 返回 false。
func try_acquire(anchor: Dictionary, now_seconds: float) -> bool:
	var error := _error_of(anchor)
	if error.is_empty():
		return false
	if str(error.get("error_type", "")) == ERROR_TYPE_WARNING:
		return false
	var key := key_for(anchor)
	if _last_shown_at.has(key):
		var elapsed := now_seconds - float(_last_shown_at[key])
		if elapsed < cooldown_seconds:
			return false
	_last_shown_at[key] = now_seconds
	return true


## 距离下次可出场还剩多少秒；未在冷却中返回 0。
func cooldown_remaining(anchor: Dictionary, now_seconds: float) -> float:
	var key := key_for(anchor)
	if key.is_empty() or not _last_shown_at.has(key):
		return 0.0
	var elapsed := now_seconds - float(_last_shown_at[key])
	return clampf(cooldown_seconds - elapsed, 0.0, cooldown_seconds)


func reset() -> void:
	_last_shown_at.clear()


static func _error_of(anchor: Dictionary) -> Dictionary:
	var error: Variant = anchor.get("error")
	if error is Dictionary:
		return error as Dictionary
	return {}
