extends GutTest

const KoharuUpdateStateMachine := preload("res://addons/koharu/core/koharu_update_state_machine.gd")

const PACK_MAP := {
	"idle": {"mode": "when_visible", "max_fps": 12},
	"react": {"mode": "always", "max_fps": 0},
	"hidden": {"mode": "disabled", "max_fps": 0},
}


func _machine(map: Dictionary = PACK_MAP) -> KoharuUpdateStateMachine:
	return KoharuUpdateStateMachine.new(map)


func test_idle_defaults_to_when_visible_with_low_frame_budget() -> void:
	var sm := _machine()
	assert_eq(sm.state(), KoharuUpdateStateMachine.STATE_IDLE)
	assert_eq(sm.update_mode(), SubViewport.UPDATE_WHEN_VISIBLE)
	assert_eq(sm.max_fps(), 12.0)
	assert_true(sm.is_visible(), "idle corner is visible")
	assert_between(sm.max_fps(), 10.0, 15.0, "idle low-frame budget must be 10-15fps equivalent")


func test_react_uses_always_and_hidden_uses_disabled() -> void:
	var sm := _machine()
	sm.set_state(KoharuUpdateStateMachine.STATE_REACT)
	assert_eq(sm.update_mode(), SubViewport.UPDATE_ALWAYS)
	assert_eq(sm.max_fps(), 0.0)
	assert_true(sm.is_visible())
	sm.set_state(KoharuUpdateStateMachine.STATE_HIDDEN)
	assert_eq(sm.update_mode(), SubViewport.UPDATE_DISABLED)
	assert_false(sm.is_visible(), "hidden corner must stop rendering")


func test_react_returns_to_idle_after_duration() -> void:
	var sm := _machine()
	sm.start_react()
	assert_eq(sm.state(), KoharuUpdateStateMachine.STATE_REACT)
	assert_true(sm.is_reacting())
	assert_eq(sm.update_mode(), SubViewport.UPDATE_ALWAYS)
	sm.advance(0.6)
	assert_true(sm.is_reacting(), "still reacting before 1.25s")
	sm.advance(0.7)
	assert_false(sm.is_reacting(), "react ends once 1.25s elapsed")
	assert_eq(sm.state(), KoharuUpdateStateMachine.STATE_IDLE)
	assert_eq(sm.update_mode(), SubViewport.UPDATE_WHEN_VISIBLE)


func test_react_duration_is_configurable() -> void:
	var sm := _machine()
	sm.start_react(0.5)
	sm.advance(0.49)
	assert_true(sm.is_reacting())
	sm.advance(0.02)
	assert_eq(sm.state(), KoharuUpdateStateMachine.STATE_IDLE)


func test_hidden_wins_over_react_and_stays_hidden() -> void:
	var sm := _machine()
	sm.start_react()
	sm.set_state(KoharuUpdateStateMachine.STATE_HIDDEN)
	sm.advance(2.0)
	assert_eq(sm.state(), KoharuUpdateStateMachine.STATE_HIDDEN, "unhide must be explicit")
	sm.start_react()
	assert_eq(sm.state(), KoharuUpdateStateMachine.STATE_HIDDEN, "react cannot force a hidden character back")
	sm.set_hidden(false)
	assert_eq(sm.state(), KoharuUpdateStateMachine.STATE_IDLE)
	assert_eq(sm.update_mode(), SubViewport.UPDATE_WHEN_VISIBLE)


func test_idle_consume_frame_throttles_to_10_15_fps_equivalent() -> void:
	var sm := _machine()
	var total_ticks := 0
	var frame := 0
	for i in 60:
		var ticks := sm.consume_frame(1.0 / 60.0)
		if i < 4:
			assert_eq(ticks, 0, "no animation tick before the first low-frame interval elapses")
		if ticks > 0:
			frame += 1
		total_ticks += ticks
	assert_between(total_ticks, 10, 15, "one second at 60fps should yield 10-15 animation ticks")
	assert_eq(total_ticks, 12, "12fps idle budget")
	assert_gt(frame, 0)


func test_react_consumes_every_frame_and_hidden_consumes_none() -> void:
	var sm := _machine()
	sm.start_react()
	for i in 5:
		assert_eq(sm.consume_frame(1.0 / 60.0), 1, "react runs full frame")
	sm.set_state(KoharuUpdateStateMachine.STATE_HIDDEN)
	for i in 5:
		assert_eq(sm.consume_frame(1.0 / 60.0), 0, "hidden advances nothing")


func test_should_repair_detects_reset_update_mode() -> void:
	var sm := _machine()
	assert_false(sm.should_repair(SubViewport.UPDATE_WHEN_VISIBLE))
	assert_true(sm.should_repair(SubViewport.UPDATE_ALWAYS), "external reset must be repaired")
	sm.set_state(KoharuUpdateStateMachine.STATE_HIDDEN)
	assert_false(sm.should_repair(SubViewport.UPDATE_DISABLED))
	assert_true(sm.should_repair(SubViewport.UPDATE_WHEN_VISIBLE))


func test_mode_from_name_maps_viewport_modes() -> void:
	assert_eq(KoharuUpdateStateMachine.mode_from_name("when_visible"), SubViewport.UPDATE_WHEN_VISIBLE)
	assert_eq(KoharuUpdateStateMachine.mode_from_name("always"), SubViewport.UPDATE_ALWAYS)
	assert_eq(KoharuUpdateStateMachine.mode_from_name("disabled"), SubViewport.UPDATE_DISABLED)
	assert_eq(KoharuUpdateStateMachine.mode_from_name("once"), -1, "v1 never needs one-shot updates")
	assert_eq(KoharuUpdateStateMachine.mode_from_name("bogus"), -1)


func test_step_seconds_is_low_frame_step_at_idle_and_real_delta_during_react() -> void:
	var sm := _machine()
	assert_almost_eq(sm.step_seconds(1.0 / 60.0), 1.0 / 12.0, 0.0001, "idle advances by one low-frame step")
	sm.start_react()
	assert_almost_eq(sm.step_seconds(1.0 / 60.0), 1.0 / 60.0, 0.0001, "react advances by the real frame delta")


func test_validate_state_map_accepts_pack_map_and_rejects_broken_maps() -> void:
	assert_eq(KoharuUpdateStateMachine.validate_state_map(PACK_MAP).size(), 0)
	assert_gt(KoharuUpdateStateMachine.validate_state_map({}).size(), 0, "missing states rejected")

	var missing_react := PACK_MAP.duplicate(true)
	missing_react.erase("react")
	assert_gt(KoharuUpdateStateMachine.validate_state_map(missing_react).size(), 0)

	var slow_idle := PACK_MAP.duplicate(true)
	slow_idle["idle"]["max_fps"] = 5
	assert_gt(KoharuUpdateStateMachine.validate_state_map(slow_idle).size(), 0, "idle below 10fps rejected")

	var fast_idle := PACK_MAP.duplicate(true)
	fast_idle["idle"]["max_fps"] = 24
	assert_gt(KoharuUpdateStateMachine.validate_state_map(fast_idle).size(), 0, "idle above 15fps rejected")

	var idle_always := PACK_MAP.duplicate(true)
	idle_always["idle"]["mode"] = "always"
	assert_gt(KoharuUpdateStateMachine.validate_state_map(idle_always).size(), 0)

	var react_disabled := PACK_MAP.duplicate(true)
	react_disabled["react"]["mode"] = "disabled"
	assert_gt(KoharuUpdateStateMachine.validate_state_map(react_disabled).size(), 0)

	var hidden_always := PACK_MAP.duplicate(true)
	hidden_always["hidden"]["mode"] = "always"
	assert_gt(KoharuUpdateStateMachine.validate_state_map(hidden_always).size(), 0)

	var bad_name := PACK_MAP.duplicate(true)
	bad_name["react"]["mode"] = "sometimes"
	assert_gt(KoharuUpdateStateMachine.validate_state_map(bad_name).size(), 0)

	var not_dict := PACK_MAP.duplicate(true)
	not_dict["hidden"] = "disabled"
	assert_gt(KoharuUpdateStateMachine.validate_state_map(not_dict).size(), 0)
