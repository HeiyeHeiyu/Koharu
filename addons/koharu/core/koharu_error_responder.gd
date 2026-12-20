@tool
class_name KoharuErrorResponder
extends RefCounted

## 报错 → 第一拍 的纯逻辑编排：归一化锚点 → 分类 → 出场预算 → 通知第一拍。
## 不依赖 EditorPlugin 或场景树；插件只负责把 [KoharuErrorBridge] 的事件喂进来，
## 收到 [signal first_beat_triggered] 后让 [KoharuCorner] 轻动并露出短句。
## 图示展开期间插件改调 [method defer_raw_event]：新报错不打断当前节拍，只发
## [signal new_error_marked] 让小春标成「有新报错」，收起后再经 [method reconsider_pending]
## 按当时冷却重新评估（被压下的不触发）。

signal first_beat_triggered(anchor: Dictionary)
signal new_error_marked

var classifier: KoharuErrorClassifier
var budget: KoharuPresenceBudget

var _pending: Array[Dictionary] = []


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
	var anchor := KoharuErrorAnchor.from_logger_event(raw_event, classifier)
	if not admit(anchor, now_seconds):
		return {}
	first_beat_triggered.emit(anchor)
	return anchor


## 预算判定：锚点必须带 error 与分类（warning 无分类，直接落空）且通过出场预算。
func admit(anchor: Dictionary, now_seconds: float) -> bool:
	if not _is_admissible_anchor(anchor):
		return false
	return budget.try_acquire(anchor, now_seconds)


## 图示展开期间收到原始事件：不打断当前节拍、不占出场预算，只把合法 error 记入待定队列并发
## [signal new_error_marked]（同一条报错只记一次、只标一次）。warning/无效锚点返回空字典。
func defer_raw_event(raw_event: Dictionary) -> Dictionary:
	var anchor := KoharuErrorAnchor.from_logger_event(raw_event, classifier)
	if not _is_admissible_anchor(anchor):
		return {}
	var key := KoharuPresenceBudget.key_for(anchor)
	for pending: Dictionary in _pending:
		if KoharuPresenceBudget.key_for(pending) == key:
			return {}
	_pending.append(anchor)
	new_error_marked.emit()
	return anchor


## 图示收起后按 `now_seconds` 重新评估待定新报错：通过冷却的逐条发出 [signal first_beat_triggered]，
## 返回放行的条数；被冷却压下的丢弃、不触发。评估后待定队列清空。
func reconsider_pending(now_seconds: float) -> int:
	var pending := _pending
	_pending = []
	var admitted := 0
	for anchor: Dictionary in pending:
		if admit(anchor, now_seconds):
			first_beat_triggered.emit(anchor)
			admitted += 1
	return admitted


## 丢弃待定新报错（例如小春被隐藏时）：不补放旧内容，也不占出场预算。
func discard_pending() -> void:
	_pending.clear()


static func _is_admissible_anchor(anchor: Dictionary) -> bool:
	if KoharuPresenceBudget.key_for(anchor).is_empty():
		return false
	var error: Variant = anchor.get("error")
	if not error is Dictionary:
		return false
	return not str((error as Dictionary).get("category", "")).is_empty()
