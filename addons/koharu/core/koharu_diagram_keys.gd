@tool
class_name KoharuDiagramKeys
extends RefCounted

## 图示键盘路由（纯逻辑）：把输入事件映射成图示动作，插件只负责执行。
## 默认键位（#8 会做成编辑器设置可改）：
## - 展开/收起切换：Ctrl+Alt+K（不开图时也不抢普通打字键）
## - 图示展开时：空格 = 下一拍，R = 重播，Esc = 收起

const ACTION_TOGGLE := "toggle"
const ACTION_NEXT := "next"
const ACTION_REPLAY := "replay"
const ACTION_COLLAPSE := "collapse"
const ACTION_NONE := ""

const TOGGLE_KEY := KEY_K
const TOGGLE_CTRL := true
const TOGGLE_ALT := true
const TOGGLE_SHIFT := false


static func toggle_shortcut_label() -> String:
	var parts := PackedStringArray()
	if TOGGLE_CTRL:
		parts.append("Ctrl")
	if TOGGLE_ALT:
		parts.append("Alt")
	if TOGGLE_SHIFT:
		parts.append("Shift")
	parts.append(OS.get_keycode_string(TOGGLE_KEY))
	return "+".join(parts)


static func action_for(event: InputEvent, diagram_open: bool) -> String:
	if not event is InputEventKey:
		return ACTION_NONE
	var key_event := event as InputEventKey
	if not key_event.pressed or key_event.echo:
		return ACTION_NONE
	var key := key_event.keycode if key_event.keycode != KEY_NONE else key_event.physical_keycode
	if key == TOGGLE_KEY and _modifiers_match(key_event, TOGGLE_CTRL, TOGGLE_ALT, TOGGLE_SHIFT):
		return ACTION_TOGGLE
	if not diagram_open:
		return ACTION_NONE
	if _modifiers_match(key_event, false, false, false):
		if key == KEY_SPACE:
			return ACTION_NEXT
		if key == KEY_R:
			return ACTION_REPLAY
		if key == KEY_ESCAPE:
			return ACTION_COLLAPSE
	return ACTION_NONE


static func _modifiers_match(event: InputEventKey, ctrl: bool, alt: bool, shift: bool) -> bool:
	return event.ctrl_pressed == ctrl \
		and event.alt_pressed == alt \
		and event.shift_pressed == shift \
		and not event.meta_pressed
