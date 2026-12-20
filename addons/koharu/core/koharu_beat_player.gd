@tool
class_name KoharuBeatPlayer
extends RefCounted

## 图示节拍播放器（纯逻辑）：4 拍手动推进 + 自动播放（每拍 2.4 秒、末拍自停）。
## 三态由 [method visual_state] / [method visual_alpha] 给出：当前拍强调色焦点、
## 已读拍 0.55 透明、未读拍隐藏。

signal beat_changed(index: int)
signal auto_changed(playing: bool)

const AUTO_BEAT_SECONDS := 2.4
const PAST_OPACITY := 0.55
const FUTURE_OPACITY := 0.0
const CURRENT_OPACITY := 1.0

var total_beats: int
var beat_seconds: float
var beat_index: int = 0
var auto_playing: bool = false

var _elapsed: float = 0.0


func _init(p_total_beats: int = 4, p_beat_seconds: float = AUTO_BEAT_SECONDS) -> void:
	total_beats = maxi(p_total_beats, 1)
	beat_seconds = maxf(p_beat_seconds, 0.001)


## 展开/重开时重置到第 1 拍并停止自动播放。
func open() -> void:
	_elapsed = 0.0
	_set_beat(0)
	_set_auto(false)


## 下一拍；已在末拍返回 false。
func next() -> bool:
	if beat_index >= total_beats - 1:
		return false
	_elapsed = 0.0
	_set_beat(beat_index + 1)
	return true


## 上一拍；已在首拍返回 false。
func prev() -> bool:
	if beat_index <= 0:
		return false
	_elapsed = 0.0
	_set_beat(beat_index - 1)
	return true


func go_to(index: int) -> bool:
	var clamped := clampi(index, 0, total_beats - 1)
	if clamped == beat_index:
		return false
	_elapsed = 0.0
	_set_beat(clamped)
	return true


## 重播：回第 1 拍并停止自动播放。
func replay() -> bool:
	var changed := false
	_elapsed = 0.0
	changed = _set_beat(0) or changed
	changed = _set_auto(false) or changed
	return changed


## 暂停自动播放（不改变当前拍）。
func pause_auto() -> void:
	if auto_playing:
		_set_auto(false)


## 切换自动播放；在末拍开启时从第 1 拍重新开始。返回切换后的状态。
func toggle_auto() -> bool:
	if auto_playing:
		_set_auto(false)
		return false
	_elapsed = 0.0
	if beat_index >= total_beats - 1:
		_set_beat(0)
	_set_auto(true)
	return true


## 自动播放时钟：每拍 2.4 秒推进，到末拍自停。返回本帧节拍是否变化。
func tick(delta: float) -> bool:
	if not auto_playing or delta <= 0.0:
		return false
	_elapsed += delta
	var changed := false
	while auto_playing and _elapsed >= beat_seconds:
		_elapsed -= beat_seconds
		if beat_index < total_beats - 1:
			_set_beat(beat_index + 1)
			changed = true
		if beat_index >= total_beats - 1:
			_set_auto(false)
			_elapsed = 0.0
			break
	return changed


static func visual_state(index: int, current: int) -> String:
	if index < current:
		return "past"
	if index == current:
		return "current"
	return "future"


static func visual_alpha(index: int, current: int) -> float:
	if index < current:
		return PAST_OPACITY
	if index == current:
		return CURRENT_OPACITY
	return FUTURE_OPACITY


func _set_beat(index: int) -> bool:
	if index == beat_index:
		return false
	beat_index = index
	beat_changed.emit(beat_index)
	return true


func _set_auto(playing: bool) -> bool:
	if playing == auto_playing:
		return false
	auto_playing = playing
	if playing:
		_elapsed = 0.0
	auto_changed.emit(auto_playing)
	return true
