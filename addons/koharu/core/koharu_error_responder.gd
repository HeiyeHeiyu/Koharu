@tool
class_name KoharuErrorResponder
extends RefCounted

## 报错 → 第一拍 的纯逻辑编排：归一化锚点 → 分类 → 出场预算 → 通知第一拍。
## 不依赖 EditorPlugin 或场景树；插件只负责把 [KoharuErrorBridge] 的事件喂进来，
## 收到 [signal first_beat_triggered] 后让 [KoharuCorner] 轻动并露出短句。

signal first_beat_triggered(anchor: Dictionary)

const _LOGGER_ERROR_TYPE_WARNING := 1

var classifier: KoharuErrorClassifier
var budget: KoharuPresenceBudget


func _init(
		p_classifier: KoharuErrorClassifier = null,
		p_budget: KoharuPresenceBudget = null) -> void:
	classifier = p_classifier if p_classifier != null else KoharuErrorClassifier.new()
	budget = p_budget if p_budget != null else KoharuPresenceBudget.new()


func first_beat_text() -> String:
	return classifier.first_beat_text()


func first_beat_duration() -> float:
	return classifier.first_beat_duration()


## 处理一条 Logger 原始事件：warning 忽略；通过预算时返回锚点并发出第一拍信号，否则返回空字典。
func handle_raw_event(raw_event: Dictionary, now_seconds: float) -> Dictionary:
	if int(raw_event.get("error_type", 0)) == _LOGGER_ERROR_TYPE_WARNING:
		return {}
	var anchor := KoharuErrorAnchor.from_logger_event(raw_event, classifier)
	if not admit(anchor, now_seconds):
		return {}
	first_beat_triggered.emit(anchor)
	return anchor


## 预算判定：锚点必须带分类（warning 无分类）且通过出场预算。
func admit(anchor: Dictionary, now_seconds: float) -> bool:
	var error: Variant = anchor.get("error")
	if not error is Dictionary:
		return false
	if str((error as Dictionary).get("category", "")).is_empty():
		return false
	return budget.try_acquire(anchor, now_seconds)
