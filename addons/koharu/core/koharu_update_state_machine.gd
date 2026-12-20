@tool
class_name KoharuUpdateStateMachine
extends RefCounted

## 角色 SubViewport 的更新频率状态机（纯逻辑，不依赖场景树）。
##
## 状态 → `render_target_update_mode` / 帧率预算的映射来自角色资源包的
## `update_state_map`：
## - `idle`：`UPDATE_WHEN_VISIBLE` + 10–15fps 低帧（动画按低帧时钟推进）
## - `react`：`UPDATE_ALWAYS`，轻动结束后自动回 `idle`
## - `hidden`：`UPDATE_DISABLED`，完全停止渲染，只能显式解除

const STATE_IDLE := "idle"
const STATE_REACT := "react"
const STATE_HIDDEN := "hidden"
const STATES := [STATE_IDLE, STATE_REACT, STATE_HIDDEN]

const MODE_WHEN_VISIBLE := "when_visible"
const MODE_ALWAYS := "always"
const MODE_DISABLED := "disabled"

const IDLE_FPS_MIN := 10.0
const IDLE_FPS_MAX := 15.0
const REACT_DURATION := 1.25

const DEFAULT_MAP := {
	STATE_IDLE: {"mode": MODE_WHEN_VISIBLE, "max_fps": 12},
	STATE_REACT: {"mode": MODE_ALWAYS, "max_fps": 0},
	STATE_HIDDEN: {"mode": MODE_DISABLED, "max_fps": 0},
}

const _MODE_NAMES := {
	MODE_DISABLED: SubViewport.UPDATE_DISABLED,
	MODE_WHEN_VISIBLE: SubViewport.UPDATE_WHEN_VISIBLE,
	MODE_ALWAYS: SubViewport.UPDATE_ALWAYS,
}

const _TIME_EPSILON := 1e-6

var _map: Dictionary = {}
var _state: String = STATE_IDLE
var _react_remaining: float = 0.0
var _accumulator: float = 0.0


static func mode_from_name(mode_name: String) -> int:
	return _MODE_NAMES.get(mode_name, -1)


static func is_valid_mode_name(mode_name: String) -> bool:
	return _MODE_NAMES.has(mode_name)


## 返回 `update_state_map` 的默认值副本（角色包默认用）。
static func default_map() -> Dictionary:
	return DEFAULT_MAP.duplicate(true)


## 校验 `update_state_map` 契约；空数组表示合法。错误信息为可直接读的中文说明。
static func validate_state_map(state_map: Dictionary) -> PackedStringArray:
	var errors := PackedStringArray()
	for state: String in STATES:
		if not state_map.has(state):
			errors.append("update_state_map 缺少状态 '%s'" % state)
			continue
		var entry: Variant = state_map[state]
		if not entry is Dictionary:
			errors.append("update_state_map['%s'] 必须是字典" % state)
			continue
		var spec: Dictionary = entry
		var mode_name: Variant = spec.get("mode")
		if not mode_name is String or not is_valid_mode_name(mode_name):
			errors.append("update_state_map['%s'].mode 无效：%s" % [state, str(mode_name)])
		var fps: Variant = spec.get("max_fps")
		if not (fps is int or fps is float) or float(fps) < 0.0:
			errors.append("update_state_map['%s'].max_fps 必须是非负数字" % state)

	if not errors.is_empty():
		return errors

	var idle_mode: String = state_map[STATE_IDLE]["mode"]
	var idle_fps: float = float(state_map[STATE_IDLE]["max_fps"])
	if idle_mode != MODE_WHEN_VISIBLE:
		errors.append("idle 必须使用 when_visible 更新模式")
	if idle_fps < IDLE_FPS_MIN or idle_fps > IDLE_FPS_MAX:
		errors.append("idle 低帧需在 %d–%dfps 之间，当前 %.1f" % [int(IDLE_FPS_MIN), int(IDLE_FPS_MAX), idle_fps])

	var react_mode: String = state_map[STATE_REACT]["mode"]
	if react_mode != MODE_ALWAYS:
		errors.append("react 必须使用 always 更新模式，结束后回到 idle")
	if float(state_map[STATE_REACT]["max_fps"]) != 0.0:
		errors.append("react 不设帧率上限（max_fps 应为 0）")

	var hidden_mode: String = state_map[STATE_HIDDEN]["mode"]
	if hidden_mode != MODE_DISABLED:
		errors.append("hidden 必须使用 disabled 更新模式")
	if float(state_map[STATE_HIDDEN]["max_fps"]) != 0.0:
		errors.append("hidden 不推进动画（max_fps 应为 0）")
	return errors


func _init(update_state_map: Dictionary = {}) -> void:
	_map = DEFAULT_MAP.duplicate(true)
	for state: Variant in update_state_map:
		if update_state_map[state] is Dictionary:
			_map[state] = (update_state_map[state] as Dictionary).duplicate(true)
	_state = STATE_IDLE
	_react_remaining = 0.0
	_accumulator = 0.0


func state() -> String:
	return _state


func update_mode() -> int:
	var mode_name: String = str(_map.get(_state, {}).get("mode", MODE_DISABLED))
	var mode := mode_from_name(mode_name)
	return mode if mode >= 0 else SubViewport.UPDATE_DISABLED


func max_fps() -> float:
	return float(_map.get(_state, {}).get("max_fps", 0.0))


func is_visible() -> bool:
	return _state != STATE_HIDDEN


func is_reacting() -> bool:
	return _state == STATE_REACT


func should_repair(actual_mode: int) -> bool:
	return actual_mode != update_mode()


func set_state(next_state: String) -> void:
	if not _map.has(next_state):
		push_error("KoharuUpdateStateMachine: unknown state '%s'" % next_state)
		return
	if next_state == _state:
		return
	_state = next_state
	_react_remaining = 0.0
	_accumulator = 0.0


func set_hidden(hidden: bool) -> void:
	set_state(STATE_HIDDEN if hidden else STATE_IDLE)


## 触发一次轻动；隐藏状态下不抢回渲染。`duration` < 0 时用默认 1.25s。
func start_react(duration: float = -1.0) -> void:
	if _state == STATE_HIDDEN:
		return
	var length := REACT_DURATION if duration < 0.0 else duration
	if length <= 0.0:
		set_state(STATE_IDLE)
		return
	if _state != STATE_REACT:
		set_state(STATE_REACT)
	_react_remaining = length


## 推进轻动计时；到点后自动回 idle。隐藏/idle 状态下无副作用。
func advance(delta: float) -> void:
	if _state != STATE_REACT:
		return
	_react_remaining -= delta
	if _react_remaining <= 0.0:
		set_state(STATE_IDLE)


## 单次动画 tick 前进的秒数：idle 为 1/max_fps，react 为真实帧步长。
func step_seconds(delta: float) -> float:
	var fps := max_fps()
	return delta if fps <= 0.0 else 1.0 / fps


## 当前 process 帧应推进几次动画：idle 按低帧预算累积（0 或多次），
## react 每帧一次，hidden 零次。
func consume_frame(delta: float) -> int:
	if _state == STATE_HIDDEN or delta <= 0.0:
		return 0
	var fps := max_fps()
	if fps <= 0.0:
		return 1
	_accumulator += delta
	var step := 1.0 / fps
	var ticks := int(floor((_accumulator + _TIME_EPSILON) / step))
	if ticks > 0:
		_accumulator = maxf(0.0, _accumulator - float(ticks) * step)
	return ticks
