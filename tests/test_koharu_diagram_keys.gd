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


func _action(event: InputEvent, diagram_open: bool) -> String:
	return KoharuDiagramKeys.action_for_bindings(event, diagram_open, {})


func test_default_toggle_is_ctrl_alt_k_and_works_whether_open_or_closed() -> void:
	var toggle := _key(KEY_K, true, true)
	assert_eq(_action(toggle, false), "toggle")
	assert_eq(_action(toggle, true), "toggle")
	var default_toggle := KoharuDiagramKeys.default_events(KoharuDiagramKeys.ACTION_TOGGLE)[0] as InputEventKey
	assert_eq(default_toggle.keycode, KEY_K)
	assert_true(default_toggle.ctrl_pressed)
	assert_true(default_toggle.alt_pressed)
	assert_false(default_toggle.shift_pressed)
	assert_eq(_action(_key(KEY_K), false), "", "plain K must not be hijacked while typing")
	assert_eq(_action(_key(KEY_K, true, false), false), "")
	assert_eq(_action(_key(KEY_K, true, true, true), false), "")
	assert_eq(_action(_key(KEY_K, true, true, false, false), false), "", "key release ignored")
	assert_eq(_action(_key(KEY_K, true, true, false, true, true), false), "", "key echo ignored")


func test_finder_default_binding_is_ctrl_alt_f_and_always_active() -> void:
	assert_eq(_action(_key(KEY_F, true, true), false), "finder")
	assert_eq(_action(_key(KEY_F, true, true), true), "finder")
	var events := KoharuDiagramKeys.default_events("finder")
	assert_eq(events.size(), 1)
	var e := events[0] as InputEventKey
	assert_eq(e.keycode, KEY_F)
	assert_true(e.ctrl_pressed and e.alt_pressed)
	assert_false(e.shift_pressed or e.meta_pressed)
	assert_eq(_action(_key(KEY_F), false), "", "plain F must not hijack typing")
	assert_eq(_action(_key(KEY_F, true, false), false), "")
	assert_eq(_action(_key(KEY_F, true, true, true), false), "", "Ctrl+Alt+Shift+F is not the default finder key")


func test_diagram_keys_only_work_while_diagram_is_open() -> void:
	assert_eq(_action(_key(KEY_SPACE), false), "")
	assert_eq(_action(_key(KEY_R), false), "")
	assert_eq(_action(_key(KEY_ESCAPE), false), "")
	assert_eq(_action(_key(KEY_SPACE), true), "next")
	assert_eq(_action(_key(KEY_R), true), "replay")
	assert_eq(_action(_key(KEY_ESCAPE), true), "collapse")


func test_modified_and_released_keys_do_not_trigger_diagram_actions() -> void:
	assert_eq(_action(_key(KEY_SPACE, true), true), "", "Ctrl+Space is not next")
	assert_eq(_action(_key(KEY_R, true), true), "")
	assert_eq(_action(_key(KEY_ESCAPE, false, true), true), "")
	assert_eq(_action(_key(KEY_SPACE, false, false, false, false), true), "", "key release ignored")
	assert_eq(_action(_key(KEY_SPACE, false, false, false, true, true), true), "", "key echo ignored")
	assert_eq(_action(InputEventMouseButton.new(), true), "")


func test_toggle_ignores_echo_and_key_release() -> void:
	assert_eq(_action(_key(KEY_K, true, true, false, true, true), true), "")
	assert_eq(_action(_key(KEY_K, true, true, false, false), true), "")


func test_default_bindings_cover_all_actions_and_paths_are_koharu_prefixed() -> void:
	assert_eq(KoharuDiagramKeys.ACTIONS, ["toggle", "next", "replay", "collapse", "auto", "question", "notebook", "finder"])
	for action: String in KoharuDiagramKeys.ACTIONS:
		var events := KoharuDiagramKeys.default_events(action)
		assert_eq(events.size(), 1, "%s has a default key" % action)
		assert_true(events[0] is InputEventKey)
	for action: String in ["toggle", "next", "replay", "collapse", "auto", "question"]:
		assert_true(str(KoharuDiagramKeys.SHORTCUT_PATHS.get(action, "")).begins_with("koharu/"), "%s shortcut path uses koharu prefix" % action)
	assert_eq(KoharuDiagramKeys.SHORTCUT_PATHS.size(), 6, "only legacy actions keep EditorSettings migration paths")
	assert_false(KoharuDiagramKeys.SHORTCUT_PATHS.has("notebook"), "new v2 notebook action never touched legacy EditorSettings")


func test_auto_play_shortcut_is_a_modified_combo_only_while_diagram_is_open() -> void:
	var auto_combo := _key(KEY_P, true, true)
	assert_eq(_action(auto_combo, false), "", "auto shortcut stays inactive while closed")
	assert_eq(_action(auto_combo, true), "auto")
	assert_eq(_action(_key(KEY_P), true), "", "plain P is never hijacked while typing")
	assert_eq(_action(_key(KEY_A), true), "", "plain A is never hijacked while typing")
	assert_eq(_action(_key(KEY_P, true), true), "", "modified keys must match exactly")


func test_custom_bindings_replace_defaults_and_support_multiple_events() -> void:
	var bindings := {
		"toggle": [_key(KEY_J, true, true)],
		"next": [_key(KEY_D, false, false, true), _key(KEY_RIGHT)],
	}
	assert_eq(KoharuDiagramKeys.action_for_bindings(_key(KEY_J, true, true), false, bindings), "toggle")
	assert_eq(KoharuDiagramKeys.action_for_bindings(_key(KEY_K, true, true), false, bindings), "", "old default stops matching once rebound")
	assert_eq(KoharuDiagramKeys.action_for_bindings(_key(KEY_D, false, false, true), true, bindings), "next")
	assert_eq(KoharuDiagramKeys.action_for_bindings(_key(KEY_RIGHT), true, bindings), "next", "second binding event also matches")
	assert_eq(KoharuDiagramKeys.action_for_bindings(_key(KEY_SPACE), true, bindings), "", "rebound action no longer answers to its old default")
	assert_eq(KoharuDiagramKeys.action_for_bindings(_key(KEY_R), true, bindings), "replay", "actions without custom binding keep defaults")
	assert_eq(KoharuDiagramKeys.action_for_bindings(_key(KEY_P, true, true), true, bindings), "auto")
	assert_eq(KoharuDiagramKeys.action_for_bindings(_key(KEY_ESCAPE), false, bindings), "", "open-only actions stay inactive while closed")


func test_cleared_binding_disables_the_action_instead_of_falling_back() -> void:
	var bindings := {"next": [], "replay": []}
	assert_eq(KoharuDiagramKeys.action_for_bindings(_key(KEY_SPACE), true, bindings), "", "a cleared shortcut no longer fires")
	assert_eq(KoharuDiagramKeys.action_for_bindings(_key(KEY_R), true, bindings), "", "a cleared replay shortcut no longer fires")
	assert_eq(KoharuDiagramKeys.action_for_bindings(_key(KEY_ESCAPE), true, bindings), "collapse", "other actions keep their defaults")


func test_binding_dict_roundtrips_events_and_formats_labels() -> void:
	var event := _key(KEY_J, true, true, true)
	var binding := KoharuDiagramKeys.event_to_binding(event)
	assert_eq(binding, {"keycode": KEY_J, "ctrl": true, "alt": true, "shift": true, "meta": false})
	var restored := KoharuDiagramKeys.binding_to_event(binding)
	assert_not_null(restored)
	assert_true(restored.is_match(event))
	assert_eq(KoharuDiagramKeys.binding_label(binding), "Ctrl+Alt+Shift+J")
	assert_eq(KoharuDiagramKeys.binding_label({}), "", "cleared binding has no label")
	assert_null(KoharuDiagramKeys.binding_to_event({}), "cleared binding maps to no event")
	assert_eq(KoharuDiagramKeys.default_binding("toggle"), {"keycode": KEY_K, "ctrl": true, "alt": true, "shift": false, "meta": false})
	assert_eq(KoharuDiagramKeys.binding_label(KoharuDiagramKeys.default_binding("next")), "Space")


func test_question_shortcut_is_ctrl_alt_q_and_works_whether_diagram_is_open() -> void:
	var combo := _key(KEY_Q, true, true)
	assert_eq(_action(combo, false), "question")
	assert_eq(_action(combo, true), "question")
	assert_eq(_action(_key(KEY_Q), false), "", "plain Q must not be hijacked while typing")
	assert_eq(_action(_key(KEY_Q, true), false), "", "modified keys must match exactly")
	assert_eq(KoharuDiagramKeys.default_binding("question"), {"keycode": KEY_Q, "ctrl": true, "alt": true, "shift": false, "meta": false})


func test_notebook_shortcut_is_ctrl_alt_n_and_works_whether_diagram_is_open() -> void:
	var combo := _key(KEY_N, true, true)
	assert_eq(_action(combo, false), "notebook")
	assert_eq(_action(combo, true), "notebook")
	assert_eq(_action(_key(KEY_N), false), "", "plain N must not be hijacked while typing")
	assert_eq(_action(_key(KEY_N, true), false), "", "modified keys must match exactly")
	assert_eq(KoharuDiagramKeys.default_binding("notebook"), {"keycode": KEY_N, "ctrl": true, "alt": true, "shift": false, "meta": false})
	assert_false(KoharuDiagramKeys.SHORTCUT_PATHS.has("notebook"))
