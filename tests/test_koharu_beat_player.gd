extends GutTest

const KoharuBeatPlayer := preload("res://addons/koharu/core/koharu_beat_player.gd")


func test_auto_beat_interval_is_2_4_seconds() -> void:
	assert_eq(KoharuBeatPlayer.AUTO_BEAT_SECONDS, 2.4)
	var player := KoharuBeatPlayer.new(4)
	assert_eq(player.beat_seconds, 2.4)
	assert_eq(player.total_beats, 4)
	assert_eq(player.beat_index, 0)
	assert_false(player.auto_playing)


func test_open_resets_to_first_beat_and_pauses_autoplay() -> void:
	var player := KoharuBeatPlayer.new(4)
	player.go_to(2)
	player.toggle_auto()
	player.open()
	assert_eq(player.beat_index, 0)
	assert_false(player.auto_playing)


func test_next_and_prev_walk_beats_and_clamp() -> void:
	var player := KoharuBeatPlayer.new(4)
	assert_false(player.prev(), "already at first beat")
	assert_true(player.next())
	assert_eq(player.beat_index, 1)
	assert_true(player.next())
	assert_true(player.next())
	assert_eq(player.beat_index, 3)
	assert_false(player.next(), "cannot advance past the last beat")
	assert_eq(player.beat_index, 3)
	assert_true(player.prev())
	assert_eq(player.beat_index, 2)
	player.go_to(99)
	assert_eq(player.beat_index, 3, "go_to clamps to last beat")
	player.go_to(-5)
	assert_eq(player.beat_index, 0, "go_to clamps to first beat")
	player.go_to(2)
	assert_eq(player.beat_index, 2)


func test_replay_returns_to_first_beat_and_stops_autoplay() -> void:
	var player := KoharuBeatPlayer.new(4)
	player.go_to(3)
	player.toggle_auto()
	player.replay()
	assert_eq(player.beat_index, 0)
	assert_false(player.auto_playing)


func test_auto_advances_every_2_4_seconds_and_stops_at_last_beat() -> void:
	var player := KoharuBeatPlayer.new(4)
	player.toggle_auto()
	assert_true(player.auto_playing)
	assert_false(player.tick(2.3), "not yet 2.4s")
	assert_eq(player.beat_index, 0)
	assert_true(player.tick(0.11), "crosses 2.4s")
	assert_eq(player.beat_index, 1)
	assert_true(player.auto_playing)
	assert_true(player.tick(2.4))
	assert_eq(player.beat_index, 2)
	assert_true(player.tick(2.4))
	assert_eq(player.beat_index, 3)
	assert_false(player.auto_playing, "autoplay stops at the last beat")
	assert_false(player.tick(10.0), "stopped autoplay does not advance")
	assert_eq(player.beat_index, 3)


func test_manual_beat_change_restarts_auto_timer() -> void:
	var player := KoharuBeatPlayer.new(4)
	player.toggle_auto()
	player.tick(2.0)
	player.next()
	assert_eq(player.beat_index, 1)
	assert_false(player.tick(2.3), "manual advance restarts the 2.4s clock")
	assert_eq(player.beat_index, 1)
	assert_true(player.tick(0.11))
	assert_eq(player.beat_index, 2)


func test_toggling_auto_at_last_beat_restarts_from_first() -> void:
	var player := KoharuBeatPlayer.new(4)
	player.go_to(3)
	player.toggle_auto()
	assert_eq(player.beat_index, 0, "auto from last beat restarts from the beginning")
	assert_true(player.auto_playing)
	player.toggle_auto()
	assert_false(player.auto_playing, "second toggle pauses")
	player.tick(5.0)
	assert_eq(player.beat_index, 0, "paused autoplay does not advance")


func test_beat_and_auto_signals_fire_on_changes() -> void:
	var player := KoharuBeatPlayer.new(4)
	watch_signals(player)
	player.next()
	assert_signal_emitted_with_parameters(player, "beat_changed", [1])
	player.next()
	assert_signal_emit_count(player, "beat_changed", 2)
	player.toggle_auto()
	assert_signal_emitted_with_parameters(player, "auto_changed", [true])
	player.toggle_auto()
	assert_signal_emitted_with_parameters(player, "auto_changed", [false])


func test_visual_states_current_past_and_future() -> void:
	assert_eq(KoharuBeatPlayer.visual_state(0, 2), "past")
	assert_eq(KoharuBeatPlayer.visual_state(1, 2), "past")
	assert_eq(KoharuBeatPlayer.visual_state(2, 2), "current")
	assert_eq(KoharuBeatPlayer.visual_state(3, 2), "future")
	assert_almost_eq(KoharuBeatPlayer.visual_alpha(0, 2), 0.55, 0.001, "past beats dim to 0.55")
	assert_almost_eq(KoharuBeatPlayer.visual_alpha(1, 2), 0.55, 0.001)
	assert_almost_eq(KoharuBeatPlayer.visual_alpha(2, 2), 1.0, 0.001, "current beat is full strength")
	assert_almost_eq(KoharuBeatPlayer.visual_alpha(3, 2), 0.0, 0.001, "future beats are hidden")
	assert_eq(KoharuBeatPlayer.PAST_OPACITY, 0.55)
