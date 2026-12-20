extends GutTest

const KoharuDiagramKeys := preload("res://addons/koharu/core/koharu_diagram_keys.gd")


func _key(keycode: int, ctrl: bool = false, alt: bool = false, shift: bool = false, pressed: bool = true, echo: bool = false) -> InputEventKey:
	var event := InputEventKey.new()
	event.keycode = keycode
	event.physical_keycode = keycode
	event.ctrl_pressed = ctrl
	event.alt_pressed = alt
	event.shift_pressed = shift
	event.pressed = pressed
	event.echo = echo
	return event


func test_toggle_shortcut_is_ctrl_alt_k_and_works_whether_open_or_closed() -> void:
	var toggle := _key(KEY_K, true, true)
	assert_eq(KoharuDiagramKeys.action_for(toggle, false), "toggle")
	assert_eq(KoharuDiagramKeys.action_for(toggle, true), "toggle")
	assert_eq(KoharuDiagramKeys.toggle_shortcut_label(), "Ctrl+Alt+K")
	assert_eq(KoharuDiagramKeys.action_for(_key(KEY_K), false), "", "plain K must not be hijacked while typing")
	assert_eq(KoharuDiagramKeys.action_for(_key(KEY_K, true, false), false), "")
	assert_eq(KoharuDiagramKeys.action_for(_key(KEY_K, true, true, true), false), "")
	assert_eq(KoharuDiagramKeys.action_for(_key(KEY_K, true, true, false, false), false), "", "key release ignored")
	assert_eq(KoharuDiagramKeys.action_for(_key(KEY_K, true, true, false, true, true), false), "", "key echo ignored")


func test_diagram_keys_only_work_while_diagram_is_open() -> void:
	assert_eq(KoharuDiagramKeys.action_for(_key(KEY_SPACE), false), "")
	assert_eq(KoharuDiagramKeys.action_for(_key(KEY_R), false), "")
	assert_eq(KoharuDiagramKeys.action_for(_key(KEY_ESCAPE), false), "")
	assert_eq(KoharuDiagramKeys.action_for(_key(KEY_SPACE), true), "next")
	assert_eq(KoharuDiagramKeys.action_for(_key(KEY_R), true), "replay")
	assert_eq(KoharuDiagramKeys.action_for(_key(KEY_ESCAPE), true), "collapse")


func test_modified_and_released_keys_do_not_trigger_diagram_actions() -> void:
	assert_eq(KoharuDiagramKeys.action_for(_key(KEY_SPACE, true), true), "", "Ctrl+Space is not next")
	assert_eq(KoharuDiagramKeys.action_for(_key(KEY_R, true), true), "")
	assert_eq(KoharuDiagramKeys.action_for(_key(KEY_ESCAPE, false, true), true), "")
	assert_eq(KoharuDiagramKeys.action_for(_key(KEY_SPACE, false, false, false, false), true), "", "key release ignored")
	assert_eq(KoharuDiagramKeys.action_for(_key(KEY_SPACE, false, false, false, true, true), true), "", "key echo ignored")
	assert_eq(KoharuDiagramKeys.action_for(InputEventMouseButton.new(), true), "")


func test_toggle_ignores_echo_and_key_release() -> void:
	assert_eq(KoharuDiagramKeys.action_for(_key(KEY_K, true, true, false, true, true), true), "")
	assert_eq(KoharuDiagramKeys.action_for(_key(KEY_K, true, true, false, false), true), "")
