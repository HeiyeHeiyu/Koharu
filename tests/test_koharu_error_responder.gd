extends GutTest

const KoharuErrorClassifier := preload("res://addons/koharu/core/koharu_error_classifier.gd")
const KoharuPresenceBudget := preload("res://addons/koharu/core/koharu_presence_budget.gd")
const KoharuErrorBridge := preload("res://addons/koharu/core/koharu_error_bridge.gd")
const KoharuErrorResponder := preload("res://addons/koharu/core/koharu_error_responder.gd")

var _bridge: KoharuErrorBridge
var _responder: KoharuErrorResponder
var _backtraces: Array[ScriptBacktrace] = []


func before_each() -> void:
	_bridge = KoharuErrorBridge.new()
	_responder = KoharuErrorResponder.new(KoharuErrorClassifier.new(), KoharuPresenceBudget.new(60.0))


func _raw(file: String = "res://broken.gd", line: int = 3, error_type: int = 2, code: String = "Parse Error: Expected parameter name.") -> Dictionary:
	return {
		"function": "GDScript::reload",
		"file": file,
		"line": line,
		"code": code,
		"rationale": "",
		"error_type": error_type,
		"stack": "",
	}


func test_bridge_ignores_warnings_and_queues_errors() -> void:
	_bridge._log_error("push_error", "core/x.cpp", 10, "real error", "", false, 0, _backtraces)
	_bridge._log_error("push_warning", "core/x.cpp", 11, "just a warning", "", false, 1, _backtraces)
	_bridge._log_error("GDScript::reload", "res://a.gd", 2, "Parse Error: Something", "", false, 2, _backtraces)
	assert_eq(_bridge.pending_count(), 2, "warning is dropped at the Logger boundary")
	var events := _bridge.drain()
	assert_eq(events.size(), 2)
	assert_eq(events[0]["code"], "real error")
	assert_eq(events[0]["error_type"], 0)
	assert_eq(events[1]["file"], "res://a.gd")
	assert_eq(events[1]["error_type"], 2)
	assert_eq(_bridge.pending_count(), 0, "drain empties the queue")
	assert_eq(_bridge.drain().size(), 0)


func test_bridge_ignores_plain_log_messages() -> void:
	_bridge._log_message("hello", false)
	_bridge._log_message("hello error flag", true)
	assert_eq(_bridge.pending_count(), 0)
	assert_eq(_bridge.drain().size(), 0)


func test_bridge_keeps_all_non_warning_error_types() -> void:
	_bridge._log_error("f", "res://s.gd", 1, "shader issue", "", false, 3, _backtraces)
	_bridge._log_error("f", "res://s.gd", 2, "script issue", "", false, 2, _backtraces)
	var events := _bridge.drain()
	assert_eq(events.size(), 2)
	assert_eq(events[0]["error_type"], 3)
	assert_eq(events[1]["error_type"], 2)


func test_responder_triggers_first_beat_for_error() -> void:
	watch_signals(_responder)
	var anchor := _responder.handle_raw_event(_raw(), 100.0)
	assert_false(anchor.is_empty(), "first error is admitted")
	assert_eq(anchor["editor"], "godot")
	assert_eq(anchor["error"]["category"], "parse_syntax")
	assert_eq(anchor["error"]["file"], "res://broken.gd")
	assert_signal_emitted_with_parameters(_responder, "first_beat_triggered", [anchor])
	assert_signal_emit_count(_responder, "first_beat_triggered", 1)
	assert_eq(_responder.first_beat_text(), "别急，这个我见过。")
	assert_almost_eq(_responder.first_beat_duration(), 1.25, 0.001)


func test_responder_enforces_60s_cooldown_per_error_key() -> void:
	watch_signals(_responder)
	assert_false(_responder.handle_raw_event(_raw(), 100.0).is_empty())
	assert_true(_responder.handle_raw_event(_raw(), 100.2).is_empty(), "same error inside 60s is rejected")
	assert_true(_responder.handle_raw_event(_raw(), 159.9).is_empty())
	assert_false(_responder.handle_raw_event(_raw(), 160.0).is_empty(), "same error after 60s triggers again")
	assert_signal_emit_count(_responder, "first_beat_triggered", 2)


func test_responder_keeps_different_errors_independent() -> void:
	assert_false(_responder.handle_raw_event(_raw("res://a.gd", 3), 10.0).is_empty())
	assert_false(_responder.handle_raw_event(_raw("res://b.gd", 3), 10.1).is_empty(), "other file triggers")
	assert_false(_responder.handle_raw_event(_raw("res://a.gd", 4), 10.2).is_empty(), "other line triggers")
	assert_false(_responder.handle_raw_event(_raw("res://a.gd", 3, 0), 10.3).is_empty(), "other error_type triggers")
	assert_true(_responder.handle_raw_event(_raw("res://a.gd", 3), 11.0).is_empty())
	assert_true(_responder.handle_raw_event(_raw("res://b.gd", 3), 11.0).is_empty())


func test_responder_ignores_warnings_and_keeps_budget_clean() -> void:
	watch_signals(_responder)
	assert_true(_responder.handle_raw_event(_raw("res://a.gd", 1, 1), 5.0).is_empty(), "warning never triggers")
	assert_signal_not_emitted(_responder, "first_beat_triggered")
	assert_false(_responder.handle_raw_event(_raw("res://a.gd", 1, 2), 5.1).is_empty(), "warning did not consume the key")


func test_responder_uses_fallback_category_and_triggers_too() -> void:
	var anchor := _responder.handle_raw_event(_raw("res://weird.gd", 9, 0, "Some surprising engine condition"), 1.0)
	assert_false(anchor.is_empty())
	assert_eq(anchor["error"]["category"], "fallback")
	assert_eq(anchor["error"]["error_type"], "error")


func test_bridge_to_responder_end_to_end() -> void:
	var accepted: Array[Dictionary] = []
	_bridge._log_error("push_warning", "core/x.cpp", 1, "warning text", "", false, 1, _backtraces)
	_bridge._log_error("GDScript::reload", "res://broken.gd", 3, "Parse Error: Expected parameter name.", "", false, 2, _backtraces)
	_bridge._log_error("GDScript::reload", "res://other.gd", 8, 'Identifier "Pot" not declared in the current scope.', "", false, 2, _backtraces)
	var now := 1000.0
	for raw: Dictionary in _bridge.drain():
		now += 0.1
		var anchor := _responder.handle_raw_event(raw, now)
		if not anchor.is_empty():
			accepted.append(anchor)
	assert_eq(accepted.size(), 2)
	assert_eq(accepted[0]["error"]["category"], "parse_syntax")
	assert_eq(accepted[1]["error"]["category"], "undeclared_missing_member")


func test_new_error_while_diagram_open_is_marked_and_deferred_without_touching_budget() -> void:
	watch_signals(_responder)
	var anchor := _responder.defer_raw_event(_raw("res://new.gd", 7))
	assert_false(anchor.is_empty(), "valid error is deferred while diagram is open")
	assert_eq(anchor["error"]["category"], "parse_syntax")
	assert_signal_emitted(_responder, "new_error_marked")
	assert_signal_emit_count(_responder, "new_error_marked", 1)
	assert_signal_not_emitted(_responder, "first_beat_triggered")
	var duplicate := _responder.defer_raw_event(_raw("res://new.gd", 7))
	assert_true(duplicate.is_empty(), "same error is queued once")
	assert_signal_emit_count(_responder, "new_error_marked", 1)
	assert_true(_responder.defer_raw_event(_raw("res://new.gd", 7, 1)).is_empty(), "warning is ignored even while open")
	assert_signal_emit_count(_responder, "new_error_marked", 1)


func test_reconsider_after_collapse_admits_pending_error_and_emits_first_beat() -> void:
	watch_signals(_responder)
	var anchor := _responder.defer_raw_event(_raw("res://new.gd", 7))
	assert_eq(_responder.reconsider_pending(50.0), 1)
	assert_signal_emitted_with_parameters(_responder, "first_beat_triggered", [anchor])
	assert_signal_emit_count(_responder, "first_beat_triggered", 1)
	assert_eq(_responder.reconsider_pending(50.1), 0, "pending queue is cleared after re-evaluation")
	assert_signal_emit_count(_responder, "first_beat_triggered", 1)


func test_reconsider_respects_cooldown_for_error_already_shown() -> void:
	watch_signals(_responder)
	assert_false(_responder.handle_raw_event(_raw("res://same.gd", 3), 100.0).is_empty())
	_responder.defer_raw_event(_raw("res://same.gd", 3))
	assert_eq(_responder.reconsider_pending(120.0), 0, "still inside 60s cooldown: suppressed, no first beat")
	assert_signal_emit_count(_responder, "first_beat_triggered", 1)
	_responder.defer_raw_event(_raw("res://same.gd", 3))
	assert_eq(_responder.reconsider_pending(160.0), 1, "after cooldown the new error triggers again")
	assert_signal_emit_count(_responder, "first_beat_triggered", 2)


func test_reconsider_evaluates_each_pending_error_independently() -> void:
	watch_signals(_responder)
	_responder.defer_raw_event(_raw("res://a.gd", 1))
	_responder.defer_raw_event(_raw("res://b.gd", 1))
	var emitted: Array = []
	_responder.first_beat_triggered.connect(func(anchor: Dictionary) -> void: emitted.append(anchor))
	assert_eq(_responder.reconsider_pending(10.0), 2, "distinct errors are independent")
	assert_signal_emit_count(_responder, "first_beat_triggered", 2)
	assert_eq(emitted.size(), 2)
	assert_eq(emitted[0]["error"]["file"], "res://a.gd")
	assert_eq(emitted[1]["error"]["file"], "res://b.gd")


func test_discard_pending_drops_errors_without_consuming_budget() -> void:
	watch_signals(_responder)
	_responder.defer_raw_event(_raw("res://new.gd", 7))
	_responder.discard_pending()
	assert_eq(_responder.reconsider_pending(10.0), 0)
	assert_signal_not_emitted(_responder, "first_beat_triggered")
	assert_false(_responder.handle_raw_event(_raw("res://new.gd", 7), 10.5).is_empty(), "discarded error did not consume the cooldown")
