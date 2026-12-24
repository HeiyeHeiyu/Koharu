@tool
class_name KoharuDiagramKeys
extends RefCounted

## 小春快捷键路由（纯逻辑）：把输入事件映射成图示 / 疑问模式 / 小本子动作，插件只负责执行。
## 默认键位（在「小春设置」窗口里录制修改；[constant SHORTCUT_PATHS] 是旧版编辑器设置注册路径，仅用于迁移）：
## - 展开/收起切换：Ctrl+Alt+K（不开图时也不抢普通打字键）
## - 进入疑问模式：Ctrl+Alt+Q（带修饰键组合，不依赖当前是否开着图示）
## - 打开/收起小本子：Ctrl+Alt+N（带修饰键组合，不依赖当前是否开着图示）
## - 自动播放/暂停：Ctrl+Alt+P（带修饰键组合，不抢普通打字键）
## - 图示展开时：空格 = 下一拍，R = 重播，Esc = 收起

const ACTION_TOGGLE := "toggle"
const ACTION_NEXT := "next"
const ACTION_REPLAY := "replay"
const ACTION_COLLAPSE := "collapse"
const ACTION_AUTO := "auto"
const ACTION_QUESTION := "question"
const ACTION_NOTEBOOK := "notebook"
const ACTION_FINDER := "finder"
const ACTION_NONE := ""

## 判定顺序：toggle / question / notebook / finder 开图与否都生效；其余动作只在图示展开时生效。
const ACTIONS := [ACTION_TOGGLE, ACTION_NEXT, ACTION_REPLAY, ACTION_COLLAPSE, ACTION_AUTO, ACTION_QUESTION, ACTION_NOTEBOOK, ACTION_FINDER]
const ALWAYS_ACTIVE_ACTIONS := [ACTION_TOGGLE, ACTION_QUESTION, ACTION_NOTEBOOK, ACTION_FINDER]

## 旧版在编辑器设置（快捷键页）里注册的路径；现在只用于从旧版迁移快捷键绑定并清理旧注册。
const SHORTCUT_PATHS := {
	ACTION_TOGGLE: "koharu/toggle_diagram",
	ACTION_NEXT: "koharu/next_beat",
	ACTION_REPLAY: "koharu/replay",
	ACTION_COLLAPSE: "koharu/collapse",
	ACTION_AUTO: "koharu/toggle_auto",
	ACTION_QUESTION: "koharu/question_mode",
}

## 默认键位（按键 + 修饰键）。
const DEFAULT_KEY_BINDINGS := {
	ACTION_TOGGLE: {"keycode": KEY_K, "ctrl": true, "alt": true, "shift": false},
	ACTION_NEXT: {"keycode": KEY_SPACE, "ctrl": false, "alt": false, "shift": false},
	ACTION_REPLAY: {"keycode": KEY_R, "ctrl": false, "alt": false, "shift": false},
	ACTION_COLLAPSE: {"keycode": KEY_ESCAPE, "ctrl": false, "alt": false, "shift": false},
	ACTION_AUTO: {"keycode": KEY_P, "ctrl": true, "alt": true, "shift": false},
	ACTION_QUESTION: {"keycode": KEY_Q, "ctrl": true, "alt": true, "shift": false},
	ACTION_NOTEBOOK: {"keycode": KEY_N, "ctrl": true, "alt": true, "shift": false},
	ACTION_FINDER: {"keycode": KEY_F, "ctrl": true, "alt": true, "shift": false},
}


## 某个动作的默认按键事件（供默认绑定与测试对照）。
static func default_events(action: String) -> Array:
	var binding: Variant = DEFAULT_KEY_BINDINGS.get(action)
	if not binding is Dictionary:
		return []
	var keys: Dictionary = binding
	return [_make_event(int(keys["keycode"]), bool(keys["ctrl"]), bool(keys["alt"]), bool(keys["shift"]))]


## 某个动作的默认绑定字典（供设置存储与对照）。
static func default_binding(action: String) -> Dictionary:
	var events := default_events(action)
	if events.is_empty():
		return {}
	return event_to_binding(events[0] as InputEventKey)


## 按键事件 → 可存储的绑定字典（keycode + 修饰键）。
static func event_to_binding(event: InputEventKey) -> Dictionary:
	return {
		"keycode": _event_key(event),
		"ctrl": event.ctrl_pressed,
		"alt": event.alt_pressed,
		"shift": event.shift_pressed,
		"meta": event.meta_pressed,
	}


## 绑定字典 → 按键事件；空字典（已停用）或无效键码返回 null。
static func binding_to_event(binding: Dictionary) -> InputEventKey:
	if binding.is_empty():
		return null
	var keycode := int(binding.get("keycode", KEY_NONE))
	if keycode == KEY_NONE:
		return null
	var event := _make_event(keycode, bool(binding.get("ctrl", false)), bool(binding.get("alt", false)), bool(binding.get("shift", false)))
	event.meta_pressed = bool(binding.get("meta", false))
	return event


## 绑定字典的显示名（如 `Ctrl+Alt+K`）；空字典（已停用）或无效键码返回空串。
static func binding_label(binding: Dictionary) -> String:
	if binding.is_empty():
		return ""
	var keycode := int(binding.get("keycode", KEY_NONE))
	if keycode == KEY_NONE:
		return ""
	var parts := PackedStringArray()
	if bool(binding.get("ctrl", false)):
		parts.append("Ctrl")
	if bool(binding.get("alt", false)):
		parts.append("Alt")
	if bool(binding.get("shift", false)):
		parts.append("Shift")
	if bool(binding.get("meta", false)):
		parts.append("Meta")
	parts.append(OS.get_keycode_string(keycode))
	return "+".join(parts)


## 按给定绑定（动作 → InputEventKey 数组）判定动作：
## - 绑定里没有该动作（或缺省字典）→ 用该动作默认键位；
## - 绑定里显式给了空数组 → 该动作被用户清空，不响应任何按键。
static func action_for_bindings(event: InputEvent, diagram_open: bool, bindings: Dictionary) -> String:
	if not event is InputEventKey:
		return ACTION_NONE
	var key_event := event as InputEventKey
	if not key_event.pressed or key_event.echo:
		return ACTION_NONE
	var key := _event_key(key_event)
	for action: String in ACTIONS:
		if not ALWAYS_ACTIVE_ACTIONS.has(action) and not diagram_open:
			continue
		if _matches_any(key_event, key, _binding_events(bindings, action)):
			return action
	return ACTION_NONE


static func _binding_events(bindings: Dictionary, action: String) -> Array:
	if bindings.has(action):
		var events: Variant = bindings[action]
		return events if events is Array else []
	return default_events(action)


static func _matches_any(event: InputEventKey, key: int, events: Array) -> bool:
	for binding: Variant in events:
		if not binding is InputEventKey:
			continue
		var binding_event := binding as InputEventKey
		if _event_key(binding_event) != key:
			continue
		if _modifiers_match(event, binding_event.ctrl_pressed, binding_event.alt_pressed, binding_event.shift_pressed, binding_event.meta_pressed):
			return true
	return false


static func _event_key(event: InputEventKey) -> int:
	return event.keycode if event.keycode != KEY_NONE else event.physical_keycode


static func _make_event(keycode: int, ctrl: bool, alt: bool, shift: bool) -> InputEventKey:
	var event := InputEventKey.new()
	event.keycode = keycode
	event.physical_keycode = keycode
	event.ctrl_pressed = ctrl
	event.alt_pressed = alt
	event.shift_pressed = shift
	return event


static func _modifiers_match(event: InputEventKey, ctrl: bool, alt: bool, shift: bool, meta: bool) -> bool:
	return event.ctrl_pressed == ctrl \
		and event.alt_pressed == alt \
		and event.shift_pressed == shift \
		and event.meta_pressed == meta
