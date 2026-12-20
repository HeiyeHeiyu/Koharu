extends GutTest

const KoharuPresenceBudget := preload("res://addons/koharu/core/koharu_presence_budget.gd")


func _anchor(file: String = "res://scripts/pot.gd", line: int = 42, error_type: String = "script") -> Dictionary:
	return {
		"editor": "godot",
		"error": {
			"file": file,
			"line": line,
			"error_type": error_type,
			"message": "Parse Error: Expected parameter name.",
			"category": "parse_syntax",
		},
	}


func test_default_cooldown_is_60_seconds() -> void:
	assert_eq(KoharuPresenceBudget.DEFAULT_COOLDOWN_SECONDS, 60.0)
	assert_eq(KoharuPresenceBudget.new().cooldown_seconds, 60.0)


func test_same_error_is_rejected_within_cooldown_and_allowed_after() -> void:
	var budget := KoharuPresenceBudget.new()
	assert_true(budget.try_acquire(_anchor(), 100.0), "first sighting triggers")
	assert_false(budget.try_acquire(_anchor(), 100.5), "immediate repeat is rejected")
	assert_false(budget.try_acquire(_anchor(), 159.9), "still cooling down at 59.9s")
	assert_true(budget.try_acquire(_anchor(), 160.0), "allowed again at exactly 60s")
	assert_false(budget.try_acquire(_anchor(), 200.0), "new cooldown window starts")


func test_different_errors_are_independent() -> void:
	var budget := KoharuPresenceBudget.new()
	assert_true(budget.try_acquire(_anchor("res://a.gd", 10), 0.0))
	assert_true(budget.try_acquire(_anchor("res://b.gd", 10), 1.0), "different file is a different error")
	assert_true(budget.try_acquire(_anchor("res://a.gd", 11), 2.0), "different line is a different error")
	assert_true(budget.try_acquire(_anchor("res://a.gd", 10, "error"), 3.0), "different error_type is a different error")
	assert_false(budget.try_acquire(_anchor("res://a.gd", 10), 4.0), "same key still cooling down")
	assert_false(budget.try_acquire(_anchor("res://b.gd", 10), 5.0))


func test_key_is_file_error_type_and_line() -> void:
	var key_a := KoharuPresenceBudget.key_for(_anchor("res://a.gd", 10, "script"))
	var key_b := KoharuPresenceBudget.key_for(_anchor("res://a.gd", 10, "script"))
	var key_c := KoharuPresenceBudget.key_for(_anchor("res://a.gd", 10, "error"))
	assert_eq(key_a, key_b)
	assert_ne(key_a, key_c)
	assert_string_contains(key_a, "res://a.gd")
	assert_string_contains(key_a, "script")
	assert_string_contains(key_a, "10")


func test_warning_never_triggers_and_does_not_consume_cooldown() -> void:
	var budget := KoharuPresenceBudget.new()
	var warning := _anchor("res://a.gd", 10, "warning")
	assert_false(budget.try_acquire(warning, 0.0), "warnings never show")
	assert_false(budget.try_acquire(warning, 1.0))
	var error_same_place := _anchor("res://a.gd", 10, "script")
	assert_true(budget.try_acquire(error_same_place, 2.0), "warning must not poison the error key")


func test_cooldown_is_configurable() -> void:
	var budget := KoharuPresenceBudget.new(5.0)
	assert_true(budget.try_acquire(_anchor(), 10.0))
	assert_false(budget.try_acquire(_anchor(), 14.5))
	assert_true(budget.try_acquire(_anchor(), 15.0))


func test_cooldown_remaining_and_reset() -> void:
	var budget := KoharuPresenceBudget.new(60.0)
	var anchor := _anchor()
	assert_almost_eq(budget.cooldown_remaining(anchor, 0.0), 0.0, 0.001)
	assert_true(budget.try_acquire(anchor, 10.0))
	assert_almost_eq(budget.cooldown_remaining(anchor, 25.0), 45.0, 0.001)
	assert_almost_eq(budget.cooldown_remaining(anchor, 80.0), 0.0, 0.001)
	budget.reset()
	assert_true(budget.try_acquire(anchor, 11.0), "reset clears cooldown history")


func test_malformed_anchor_never_triggers() -> void:
	var budget := KoharuPresenceBudget.new()
	assert_false(budget.try_acquire({}, 0.0))
	assert_false(budget.try_acquire({"error": "nope"}, 0.0))


func test_changing_cooldown_at_runtime_takes_effect_immediately() -> void:
	var budget := KoharuPresenceBudget.new(60.0)
	var anchor := _anchor()
	assert_true(budget.try_acquire(anchor, 10.0))
	assert_false(budget.try_acquire(anchor, 20.0), "still inside the 60s default window")
	budget.cooldown_seconds = 5.0
	assert_true(budget.try_acquire(anchor, 20.0), "lowering the cooldown lets the same error through immediately")
	budget.cooldown_seconds = 120.0
	assert_false(budget.try_acquire(anchor, 30.0), "raising the cooldown extends the window immediately")
	assert_almost_eq(budget.cooldown_remaining(anchor, 30.0), 110.0, 0.001)
