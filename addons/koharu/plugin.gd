@tool
extends EditorPlugin

## Koharu（小春）编辑器插件入口（薄前端）。
##
## 启用后：读取编辑器主题 token 与角色资源包（本机用户数据目录优先，其次内置
## 占位包），在 `EditorInterface.get_base_control()` 的右下角挂上 [KoharuCorner]，
## 并通过 [KoharuErrorBridge]（Logger）捕获编辑器进程内 error 级错误：
## - 命中出场预算时小春轻动一下并在角落露出第一拍短句（不自动展开图示）；图示展开期间
##   来了新报错不打断当前节拍，只在角落标「有新报错」，收起后按冷却重新评估；
## - 按快捷键（默认 Ctrl+Alt+K，可在「项目 → 工具 → 小春设置…」里改）在报错行旁展开 4 拍图示
##   （主题、浮层大小、出场冷却、显示/隐藏小春都在小春设置窗口里，见 [KoharuSettings]），
##   空格/点击下一拍，Ctrl+Alt+P 自动播放或暂停，R 重播，Esc 收起；定位不到报错行时退到角落小春旁；
##   图示里「✎ 记下这个疑惑」把当前锚点/主题/节拍写成一条记忆锚点，落盘到用户编辑器
##   数据目录的 `koharu/notes.json`（[KoharuNotesStore]，不写项目目录），成功后视图切「✓ 已记下」，
##   收起时角落文案显示「已记下 N 条」。
## - 按疑问模式快捷键（默认 Ctrl+Alt+Q，可在「小春设置」里改）进入疑问模式：在编辑器 base control
##   最上层临时挂全窗口透明 [KoharuQuestionOverlay]（`mouse_filter = STOP`、不抢焦点），拖拽画选区框
##   或点选一处；松手后覆盖层隐藏恢复鼠标穿透，弹出非模态 [KoharuQuestionCard]（自动聚焦手写输入框 +
##   3 个常用问句快捷条，Enter 保存 / Esc 取消）；保存写一条 `type: question` 记录进同一个
##   `koharu/notes.json`（[KoharuMemoryStore] 接口；锚点按「精确语义优先、区域近似兜底」采集，
##   见 [KoharuGodotAnchorCollector] / [KoharuAnchorCollector]，自动带 `anchor_type`），
##   成功后出现底部轻提示「这个我记下来了，回头一起看。」；取消 / 保存失败不留半条记录。
##   疑问模式与轻提示是用户主动动作，不依赖出场预算，也不受小春显示 / 隐藏影响。
## - 小本子：小春旁可忽略的入口（或快捷键，默认 Ctrl+Alt+N，可在「小春设置」里改）打开非模态列表：
##   列出当前项目的疑问 / 记忆锚点（时间倒序），点一条逐字段重校验（[KoharuAnchorCollector.revalidate]）
##   并在编辑器里重定位 + 呼吸高亮（[KoharuNotebookLocator] / [KoharuAnchorHighlight]）：
##   located / partial 用强调色 + 形状 + 文字标签，stale 显示锚点摘要 + 问句并提示「原位置已变化」；
##   带 `beats` 的记录（含 v1 旧记录）只读回放保存的节拍快照（[KoharuDiagramView.set_read_only]，
##   逐拍 / 自动播放末拍自停 / 重播 / 收起，不显示「记下」也不写记录；收起时角落沿用 v1 收起句）；
##   无节拍记录显示锚点摘要 + 问句；不抢焦点、不弹模态。
## 停用时：移除 Logger 钩子、小春设置入口与窗口、图示、疑问模式覆盖层 / 问句卡 / 轻提示、小本子入口 /
## 列表 / 高亮 / 回放与角落控件、断开设置监听，不留残留（设置保存在本地 `koharu/settings.cfg`，重新启用恢复）。

const EDITOR_BASE_KEY := "interface/theme/base_color"
const EDITOR_ACCENT_KEY := "interface/theme/accent_color"
const FINDER_INPUT_TOP_OFFSET := 56.0
const FINDER_PLACE_MARGIN := 16.0
const FINDER_PLACE_GAP := 12.0

var _corner: KoharuCorner
var _pack: KoharuCharacterPack
var _settings: EditorSettings
var _config: KoharuSettings

var _bridge: KoharuErrorBridge
var _responder: KoharuErrorResponder

var _diagram_builder: KoharuDiagramBuilder
## 记忆存储的本地 JSON 实现；#22 契约是 [KoharuMemoryStore] 接口，记录写入经接口类型调用，
## 静态路径 / 项目上下文助手取自本实现。
var _notes_store: KoharuNotesStore
var _diagram: KoharuDiagramView
var _diagram_base: Control
var _diagram_loaded_key: String = ""
var _last_anchor: Dictionary = {}
var _settings_panel: KoharuSettingsPanel

var _question_copy: KoharuQuestionCopy
var _question_overlay: KoharuQuestionOverlay
var _question_card: KoharuQuestionCard
var _question_toast: KoharuQuestionToast
var _anchor_collector: KoharuGodotAnchorCollector
var _question_anchor: Dictionary = {}
var _question_selection: Rect2 = Rect2()

var _notebook_copy: KoharuNotebookCopy
var _notebook_entry: KoharuNotebookEntry
var _notebook_panel: KoharuNotebookPanel
var _notebook_highlight: KoharuAnchorHighlight
var _notebook_request_id: int = 0
var _replay_diagram: KoharuDiagramView
var _replay_anchor_rect: Rect2 = Rect2()
var _runtime_host: KoharuRuntimeHost
var _runtime_status_key: String = ""

var _finder_copy: Dictionary = {}
var _finder_entries: Array = []
var _finder_card: KoharuFinderCard
var _finder_explain_card: KoharuFinderExplainCard
var _finder_highlight: KoharuAnchorHighlight
var _finder_navigator: KoharuGodotFinderNavigator
var _finder_last_query: String = ""


func _enter_tree() -> void:
	_settings = EditorInterface.get_editor_settings()
	if _settings == null:
		push_warning("Koharu: 编辑器设置不可用，跳过插件启动")
		return
	_diagram_builder = KoharuDiagramBuilder.new()
	_notes_store = KoharuNotesStore.new(_editor_data_dir())
	_question_copy = KoharuQuestionCopy.new()
	_notebook_copy = KoharuNotebookCopy.new()
	_finder_copy = KoharuFinderCatalog.load_copy()
	_finder_navigator = KoharuGodotFinderNavigator.new()
	_anchor_collector = KoharuGodotAnchorCollector.new()
	_config = KoharuSettings.new(_editor_data_dir())
	_config.migrate_from_editor_settings(_settings)
	_start_error_capture()
	_mount_corner()
	var base_control := EditorInterface.get_base_control()
	if base_control != null and not base_control.resized.is_connected(_on_editor_resized):
		base_control.resized.connect(_on_editor_resized)
	add_tool_menu_item(_config.copy("menu_item"), _open_settings_panel)
	if not _settings.settings_changed.is_connected(_on_settings_changed):
		_settings.settings_changed.connect(_on_settings_changed)
	_runtime_host = KoharuRuntimeHost.new(_config, _editor_data_dir(), ProjectSettings.globalize_path("res://"))
	_runtime_host.sync_settings()


func _exit_tree() -> void:
	_stop_error_capture()
	if _config != null:
		remove_tool_menu_item(_config.copy("menu_item"))
	if _settings != null and _settings.settings_changed.is_connected(_on_settings_changed):
		_settings.settings_changed.disconnect(_on_settings_changed)
	_free_settings_panel()
	if _runtime_host != null:
		_runtime_host.shutdown_blocking()
		_runtime_host = null
	_runtime_status_key = ""
	_close_question_mode()
	_unmount_question_toast()
	_close_notebook()
	_unmount_replay_diagram()
	_unmount_finder_nodes()
	_settings = null
	_unmount_diagram()
	var base_control := EditorInterface.get_base_control()
	if base_control != null and base_control.resized.is_connected(_on_editor_resized):
		base_control.resized.disconnect(_on_editor_resized)
	_unmount_corner()
	_diagram_builder = null
	_notes_store = null
	_question_copy = null
	_notebook_copy = null
	_anchor_collector = null
	_config = null
	_last_anchor = {}


## 从编辑器设置派生主题 token；测试可传入带 `has_setting` / `get_setting` 的替身。
## `base_color` 明度决定深/浅套；`base_color` 缺失时用 `accent_color` 明度挑回退底色的深浅。
## 强调色 token 本身按 spec 固定为春芽绿两套值（不跟 `accent_color` 色相走）。
static func derive_theme(settings: Object, overrides: Dictionary = {}) -> KoharuTheme:
	var base := KoharuTheme.FALLBACK_BASE
	var accent := KoharuTheme.FALLBACK_ACCENT
	if settings != null:
		var accent_value: Variant = _read_setting(settings, EDITOR_ACCENT_KEY)
		var accent_present := accent_value is Color
		if accent_present:
			accent = accent_value
		var base_value: Variant = _read_setting(settings, EDITOR_BASE_KEY)
		if base_value is Color:
			base = base_value
		elif accent_present and accent.get_luminance() >= 0.5:
			base = KoharuTheme.FALLBACK_LIGHT_BASE
	return KoharuTheme.derive(base, accent, overrides)


static func _read_setting(settings: Object, setting_name: String) -> Variant:
	if not settings.has_setting(setting_name):
		return null
	return settings.get_setting(setting_name)


func _diagram_theme_id() -> String:
	if _diagram_builder == null or _config == null:
		return KoharuDiagramBuilder.DEFAULT_THEME
	return _config.diagram_theme_id(_diagram_builder.theme_ids())


## 当前生效的图示快捷键绑定（动作 → InputEventKey 数组）：读本地设置，
## 已清除的动作给空数组（停用），缺省用默认键位。
func _diagram_bindings() -> Dictionary:
	if _config == null:
		return {}
	return _config.shortcut_bindings_for_input()


static func _editor_data_dir() -> String:
	var editor_paths := EditorInterface.get_editor_paths()
	return editor_paths.get_data_dir() if editor_paths != null else OS.get_user_data_dir()


func _mount_corner() -> void:
	if _corner != null and is_instance_valid(_corner):
		return
	var base_control := EditorInterface.get_base_control()
	if base_control == null:
		push_warning("Koharu: 编辑器基础控件不可用，无法挂载角落角色")
		return
	_pack = KoharuCharacterPackLoader.resolve(_editor_data_dir())
	if _pack == null:
		return
	_corner = KoharuCorner.new()
	_corner.name = "KoharuCorner"
	base_control.add_child(_corner)
	_corner.setup(_pack, derive_theme(_settings, _pack.theme_token_overrides), _font_names(), _overlay_ui_scale())
	_corner.set_hidden(not _config.is_character_visible())
	_mount_notebook_entry(base_control)


func _unmount_corner() -> void:
	_unmount_notebook_entry()
	if _corner != null:
		if is_instance_valid(_corner):
			var parent := _corner.get_parent()
			if parent != null:
				parent.remove_child(_corner)
			_corner.queue_free()
		_corner = null
	_pack = null


func _font_names() -> PackedStringArray:
	if _responder != null:
		return _responder.classifier.first_beat_font_names()
	return PackedStringArray()


func _start_error_capture() -> void:
	if _bridge != null:
		return
	var cooldown := _config.cooldown_seconds() if _config != null else KoharuPresenceBudget.DEFAULT_COOLDOWN_SECONDS
	_responder = KoharuErrorResponder.new(KoharuErrorClassifier.new(), KoharuPresenceBudget.new(cooldown))
	_responder.first_beat_triggered.connect(_on_first_beat_triggered)
	_responder.new_error_marked.connect(_on_new_error_marked)
	_bridge = KoharuErrorBridge.new()
	OS.add_logger(_bridge)
	set_process(true)


func _stop_error_capture() -> void:
	set_process(false)
	if _responder != null:
		if _responder.first_beat_triggered.is_connected(_on_first_beat_triggered):
			_responder.first_beat_triggered.disconnect(_on_first_beat_triggered)
		if _responder.new_error_marked.is_connected(_on_new_error_marked):
			_responder.new_error_marked.disconnect(_on_new_error_marked)
		_responder = null
	if _bridge != null:
		OS.remove_logger(_bridge)
		_bridge = null


func _process(_delta: float) -> void:
	if _runtime_host != null:
		_runtime_host.tick()
		_refresh_runtime_status()
	if _bridge == null or _responder == null:
		return
	var events := _bridge.drain()
	if events.is_empty():
		return
	# 隐藏小春时保持彻底安静：事件直接丢弃，也不占用出场预算。
	if not _can_present_first_beat():
		return
	var diagram_open := _diagram != null and is_instance_valid(_diagram) and _diagram.visible
	var now := _now_seconds()
	for raw_event: Dictionary in events:
		if diagram_open:
			# 图示展开期间不打断当前节拍：新报错记为待定，收起后再按冷却重新评估。
			_responder.defer_raw_event(raw_event)
		else:
			_responder.handle_raw_event(raw_event, now)


func _on_first_beat_triggered(anchor: Dictionary) -> void:
	if not _can_present_first_beat() or _responder == null:
		return
	if _diagram != null and is_instance_valid(_diagram) and _diagram.visible:
		# 图示展开时新报错先走 defer_raw_event，不打断当前节拍；这里只兜底不覆盖当前图示。
		return
	_last_anchor = anchor.duplicate(true)
	# 新报错命中第一拍：旧图示缓存作废，下次展开从第 1 拍重新讲这条报错。
	_diagram_loaded_key = ""
	_corner.present_first_beat(_responder.first_beat_text(), _responder.first_beat_duration())


## 图示展开期间来了新报错：只在角落标「有新报错」，不动当前图示与节拍。
func _on_new_error_marked() -> void:
	if not _can_present_first_beat() or _responder == null:
		return
	_corner.show_new_error_marker(_responder.classifier.new_error_marker_text())


func _can_present_first_beat() -> bool:
	return _corner != null and is_instance_valid(_corner) and not _corner.is_hidden()


func _input(event: InputEvent) -> void:
	if not event is InputEventKey or _config == null:
		return
	# 小春设置窗口正在录制快捷键时让出按键，避免同一次按键既被录制又触发图示动作。
	if _settings_panel != null and is_instance_valid(_settings_panel) and _settings_panel.is_recording():
		return
	var key_event := event as InputEventKey
	# 找功能输入 / 候选卡、讲解卡 Esc 优先于问句卡 / 覆盖层 / 回放 / 小本子 / 图示（分层纯函数给顺序）。
	if _is_plain_escape(key_event):
		match KoharuFinderPlanner.escape_layer(_finder_card_open(), _finder_explain_open()):
			"input":
				_close_finder_card(true)
				get_viewport().set_input_as_handled()
				return
			"explain":
				_close_finder_explain()
				get_viewport().set_input_as_handled()
				return
	# 找功能快捷键在问句卡 / 疑问覆盖层早退之前处理：互斥收起问句卡 / 覆盖层再开输入卡（US27）。
	if KoharuDiagramKeys.action_for_bindings(key_event, _active_diagram_view() != null, _diagram_bindings()) == KoharuDiagramKeys.ACTION_FINDER:
		_trigger_finder_shortcut()
		get_viewport().set_input_as_handled()
		return
	if _finder_card_open():
		return
	# 问句卡自己处理 Enter / Esc（输入框有焦点）；卡打开期间不触发图示与疑问快捷键。
	if _question_card_active():
		return
	# 疑问模式等待选区：只响应 Esc 退出，其余按键不拦。
	if _question_overlay_active():
		if _is_plain_escape(key_event):
			_close_question_mode()
			get_viewport().set_input_as_handled()
		return
	# 回放图示打开时 Esc 先收起回放（保留小本子列表与详情）；下一次 Esc 收起小本子。
	if _replay_diagram_visible() and _is_plain_escape(event as InputEventKey):
		_collapse_replay()
		get_viewport().set_input_as_handled()
		return
	# 小本子打开时 Esc 收起它（连同回放）。
	if _notebook_panel_visible() and _is_plain_escape(event as InputEventKey):
		_close_notebook()
		get_viewport().set_input_as_handled()
		return
	var active_view := _active_diagram_view()
	var action := KoharuDiagramKeys.action_for_bindings(event, active_view != null, _diagram_bindings())
	match action:
		KoharuDiagramKeys.ACTION_QUESTION:
			if _start_question_mode():
				get_viewport().set_input_as_handled()
		KoharuDiagramKeys.ACTION_NOTEBOOK:
			if _toggle_notebook():
				get_viewport().set_input_as_handled()
		KoharuDiagramKeys.ACTION_TOGGLE:
			if _last_anchor.is_empty():
				return
			_toggle_diagram()
			get_viewport().set_input_as_handled()
		KoharuDiagramKeys.ACTION_NEXT:
			if active_view != null:
				active_view.next_beat()
			get_viewport().set_input_as_handled()
		KoharuDiagramKeys.ACTION_REPLAY:
			if active_view != null:
				active_view.replay()
			get_viewport().set_input_as_handled()
		KoharuDiagramKeys.ACTION_AUTO:
			if active_view != null:
				active_view.toggle_auto()
			get_viewport().set_input_as_handled()
		KoharuDiagramKeys.ACTION_COLLAPSE:
			_collapse_active_diagram()
			get_viewport().set_input_as_handled()


static func _is_plain_escape(key_event: InputEventKey) -> bool:
	if not key_event.pressed or key_event.echo:
		return false
	if key_event.ctrl_pressed or key_event.alt_pressed or key_event.shift_pressed or key_event.meta_pressed:
		return false
	var key := key_event.keycode if key_event.keycode != KEY_NONE else key_event.physical_keycode
	return key == KEY_ESCAPE


# ---------------------------------------------------------------- question mode

func _question_overlay_active() -> bool:
	return _question_overlay != null and is_instance_valid(_question_overlay) and _question_overlay.visible


func _question_card_active() -> bool:
	return _question_card != null and is_instance_valid(_question_card) and _question_card.visible


func _ui_theme() -> KoharuTheme:
	return derive_theme(_settings, _pack.theme_token_overrides if _pack != null else {})

## 进入疑问模式：在编辑器 base control 最上层临时挂全窗口透明覆盖层（只在选区手势期间存在）。
## 用户主动动作：小春被隐藏时也能进入。
func _start_question_mode() -> bool:
	if _config == null or _question_copy == null:
		return false
	if _question_overlay_active() or _question_card_active():
		return false
	var base_control := EditorInterface.get_base_control()
	if base_control == null:
		return false
	_close_notebook()
	_unmount_question_overlay()
	_unmount_question_card()
	_question_anchor = {}
	_question_selection = Rect2()
	var overlay := KoharuQuestionOverlay.new()
	overlay.name = "KoharuQuestionOverlay"
	base_control.add_child(overlay)
	overlay.setup(_ui_theme(), _overlay_ui_scale())
	overlay.selection_made.connect(_on_question_selection_made)
	_question_overlay = overlay
	return true


## 选区完成（覆盖层已自行隐藏并恢复鼠标穿透）：按选区中心命中区域并卸载覆盖层，
## 交给 Godot 锚点采集器按「精确语义优先、区域近似兜底」采成 v2 锚点，随后弹问句卡。
func _on_question_selection_made(rect: Rect2) -> void:
	_question_selection = rect
	var base_control := EditorInterface.get_base_control()
	if base_control == null:
		_close_question_mode()
		return
	var skip: Array = [_question_overlay, _question_card, _question_toast, _diagram, _corner]
	var center_global := base_control.get_global_transform() * rect.get_center()
	var snapshot := KoharuQuestionRegion.snapshot_at(base_control, center_global, skip)
	var hit_control := KoharuQuestionRegion.control_at_point(base_control, center_global, skip)
	_unmount_question_overlay()
	if _anchor_collector == null:
		_close_question_mode()
		return
	_question_anchor = _anchor_collector.collect({
		"region_name": str(snapshot.get("region_name", KoharuQuestionAnchor.REGION_UNKNOWN)),
		"control_class": str(snapshot.get("control_class", "")),
		"control_path": str(snapshot.get("control_path", "")),
		"rect": rect,
		"hit_control": hit_control,
	})
	_show_question_card(base_control)


func _show_question_card(base_control: Control) -> void:
	_unmount_question_card()
	var card := KoharuQuestionCard.new()
	card.name = "KoharuQuestionCard"
	base_control.add_child(card)
	card.setup(_ui_theme(), _question_copy, _font_names(), _overlay_ui_scale(), EditorInterface.get_editor_theme())
	card.submitted.connect(_on_question_submitted)
	card.cancelled.connect(_close_question_mode)
	_question_card = card
	_position_question_card()
	card.open()


## 问句卡贴着选区放下（点选按 1×1 落点处理）；放不下时由放置算法夹回编辑器范围内。
func _position_question_card() -> void:
	if _question_card == null or not is_instance_valid(_question_card):
		return
	var base_control := EditorInterface.get_base_control()
	if base_control == null:
		return
	var card_size := _question_card.get_combined_minimum_size()
	_question_card.size = card_size
	var ui_scale := _overlay_ui_scale()
	var anchor_rect := _question_selection
	if anchor_rect.size.x <= 0.0 or anchor_rect.size.y <= 0.0:
		anchor_rect = Rect2(anchor_rect.position, Vector2.ONE)
	var placement := KoharuDiagramPlacement.place(
		card_size,
		true,
		anchor_rect,
		_corner_rect_in_base(base_control),
		Rect2(Vector2.ZERO, base_control.size),
		KoharuDiagramPlacement.GAP * ui_scale,
		KoharuDiagramPlacement.MARGIN * ui_scale)
	var rect: Rect2 = placement["rect"]
	_question_card.position = rect.position


## 保存疑问：写成功才关卡片并轻提示；写失败（返回空）卡片保持打开、提示可重试，不留半条记录。
func _on_question_submitted(question: String) -> void:
	if _notes_store == null:
		_show_question_save_failed()
		return
	var store: KoharuMemoryStore = _notes_store
	var record := store.add_question(
		question,
		_question_anchor,
		KoharuAnchor.anchor_type_for(_question_anchor),
		KoharuNotesStore.project_context())
	if record.is_empty():
		_show_question_save_failed()
		return
	_close_question_mode()
	_show_question_toast()


func _show_question_save_failed() -> void:
	if _question_card != null and is_instance_valid(_question_card) and _question_copy != null:
		_question_card.show_save_error(_question_copy.save_failed())


## 退出疑问模式并移除覆盖层与问句卡（取消、Esc、保存成功都走这里）。
func _close_question_mode() -> void:
	_unmount_question_card()
	_unmount_question_overlay()
	_question_anchor = {}
	_question_selection = Rect2()


func _unmount_question_overlay() -> void:
	if _question_overlay == null:
		return
	if is_instance_valid(_question_overlay):
		if _question_overlay.selection_made.is_connected(_on_question_selection_made):
			_question_overlay.selection_made.disconnect(_on_question_selection_made)
		var parent := _question_overlay.get_parent()
		if parent != null:
			parent.remove_child(_question_overlay)
		_question_overlay.queue_free()
	_question_overlay = null


func _unmount_question_card() -> void:
	if _question_card == null:
		return
	if is_instance_valid(_question_card):
		if _question_card.visible:
			_question_card.close()
		if _question_card.submitted.is_connected(_on_question_submitted):
			_question_card.submitted.disconnect(_on_question_submitted)
		if _question_card.cancelled.is_connected(_close_question_mode):
			_question_card.cancelled.disconnect(_close_question_mode)
		var parent := _question_card.get_parent()
		if parent != null:
			parent.remove_child(_question_card)
		_question_card.queue_free()
	_question_card = null


## 保存成功的轻提示：底部居中的一行手写短句（自绘、鼠标穿透、自动淡出）。
func _show_question_toast() -> void:
	if _question_copy == null:
		return
	var base_control := EditorInterface.get_base_control()
	if base_control == null:
		return
	if _question_toast == null or not is_instance_valid(_question_toast):
		_question_toast = KoharuQuestionToast.new()
		_question_toast.name = "KoharuQuestionToast"
		base_control.add_child(_question_toast)
		_question_toast.setup(_ui_theme(), _font_names(), _overlay_ui_scale())
	_question_toast.show_message(_question_copy.saved_toast(), Rect2(Vector2.ZERO, base_control.size))
	_question_toast.move_to_front()


## 编辑器尺寸变化 / 设置即时应用时，把可见的轻提示重新居中到编辑器底部。
func _update_question_toast_bounds() -> void:
	if _question_toast == null or not is_instance_valid(_question_toast) or not _question_toast.visible:
		return
	var base_control := EditorInterface.get_base_control()
	if base_control != null:
		_question_toast.set_bounds(Rect2(Vector2.ZERO, base_control.size))


func _unmount_question_toast() -> void:
	if _question_toast == null:
		return
	if is_instance_valid(_question_toast):
		var parent := _question_toast.get_parent()
		if parent != null:
			parent.remove_child(_question_toast)
		_question_toast.queue_free()
	_question_toast = null


# ---------------------------------------------------------------- notebook

func _notebook_panel_visible() -> bool:
	return _notebook_panel != null and is_instance_valid(_notebook_panel) and _notebook_panel.visible


func _notebook_shortcut_label() -> String:
	if _config == null:
		return ""
	return _config.shortcut_label(KoharuDiagramKeys.ACTION_NOTEBOOK)


func _mount_notebook_entry(base_control: Control) -> void:
	if _notebook_entry != null and is_instance_valid(_notebook_entry):
		return
	if _notebook_copy == null or base_control == null:
		return
	_notebook_entry = KoharuNotebookEntry.new()
	_notebook_entry.name = "KoharuNotebookEntry"
	base_control.add_child(_notebook_entry)
	_notebook_entry.setup(_ui_theme(), _notebook_copy, _font_names(), _overlay_ui_scale(), _notebook_shortcut_label())
	_notebook_entry.pressed.connect(_on_notebook_entry_pressed)
	_sync_notebook_entry()
	call_deferred("_position_notebook_entry")


func _unmount_notebook_entry() -> void:
	if _notebook_entry == null:
		return
	if is_instance_valid(_notebook_entry):
		if _notebook_entry.pressed.is_connected(_on_notebook_entry_pressed):
			_notebook_entry.pressed.disconnect(_on_notebook_entry_pressed)
		var parent := _notebook_entry.get_parent()
		if parent != null:
			parent.remove_child(_notebook_entry)
		_notebook_entry.queue_free()
	_notebook_entry = null


func _on_notebook_entry_pressed() -> void:
	if _question_card_active() or _question_overlay_active():
		return
	_toggle_notebook()


## 同步入口的快捷键提示、随「显示小春」的显隐与位置（主题 / 缩放由设置刷新路径另加）。
func _sync_notebook_entry() -> void:
	if _notebook_entry == null or not is_instance_valid(_notebook_entry):
		return
	if _notebook_copy != null:
		_notebook_entry.set_shortcut_label(_notebook_shortcut_label())
	_notebook_entry.set_hidden(_config == null or not _config.is_character_visible())
	_position_notebook_entry()


func _position_notebook_entry() -> void:
	if _notebook_entry == null or not is_instance_valid(_notebook_entry):
		return
	var base_control := EditorInterface.get_base_control()
	if base_control == null:
		return
	var corner_rect := _corner_rect_in_base(base_control)
	if corner_rect.size.x <= 0.0 or corner_rect.size.y <= 0.0:
		return
	_notebook_entry.place(corner_rect, Rect2(Vector2.ZERO, base_control.size))


## 打开 / 收起小本子；返回是否成功切换（快捷键据此决定是否消费按键）。
func _toggle_notebook() -> bool:
	if _notebook_panel_visible():
		_close_notebook()
		return true
	return _open_notebook()


## 打开小本子：重新从存档层按当前项目读列表（时间倒序），挂非模态列表（不抢焦点、不弹模态）。
func _open_notebook() -> bool:
	if _notes_store == null or _notebook_copy == null:
		return false
	var base_control := EditorInterface.get_base_control()
	if base_control == null:
		return false
	_close_notebook()
	var panel := KoharuNotebookPanel.new()
	panel.name = "KoharuNotebookPanel"
	base_control.add_child(panel)
	panel.setup(_ui_theme(), _notebook_copy, _font_names(), _overlay_ui_scale(), EditorInterface.get_editor_theme())
	panel.record_selected.connect(_on_notebook_record_selected)
	panel.close_requested.connect(_close_notebook)
	_notebook_panel = panel
	_notebook_request_id += 1
	var records: Array[Dictionary] = _notes_store.list_by_project(KoharuNotesStore.project_context())
	panel.open(KoharuNotebookPlan.build_list(records, _notebook_copy))
	_layout_notebook_panel()
	panel.move_to_front()
	return true


func _close_notebook() -> void:
	_notebook_request_id += 1
	_close_replay()
	_unmount_notebook_panel()
	_unmount_notebook_highlight()
	_position_finder_explain_card()


func _unmount_notebook_panel() -> void:
	if _notebook_panel == null:
		return
	if is_instance_valid(_notebook_panel):
		if _notebook_panel.visible:
			_notebook_panel.close()
		if _notebook_panel.record_selected.is_connected(_on_notebook_record_selected):
			_notebook_panel.record_selected.disconnect(_on_notebook_record_selected)
		if _notebook_panel.close_requested.is_connected(_close_notebook):
			_notebook_panel.close_requested.disconnect(_close_notebook)
		var parent := _notebook_panel.get_parent()
		if parent != null:
			parent.remove_child(_notebook_panel)
		_notebook_panel.queue_free()
	_notebook_panel = null


func _layout_notebook_panel() -> void:
	if _notebook_panel == null or not is_instance_valid(_notebook_panel):
		return
	var base_control := EditorInterface.get_base_control()
	if base_control == null:
		return
	_notebook_panel.set_bounds(Rect2(Vector2.ZERO, base_control.size))
	_position_notebook_panel()


func _position_notebook_panel() -> void:
	if _notebook_panel == null or not is_instance_valid(_notebook_panel):
		return
	var base_control := EditorInterface.get_base_control()
	if base_control == null:
		return
	if not _notebook_panel.visible:
		return
	var bounds := Rect2(Vector2.ZERO, base_control.size)
	var ui_scale := _overlay_ui_scale()
	var placement := KoharuDiagramPlacement.place(
		_notebook_panel.size,
		false,
		Rect2(),
		_corner_rect_in_base(base_control),
		bounds,
		KoharuDiagramPlacement.GAP * ui_scale,
		KoharuDiagramPlacement.MARGIN * ui_scale)
	var rect: Rect2 = placement["rect"]
	_notebook_panel.position = rect.position
	_position_finder_explain_card()


func _ensure_notebook_highlight(base_control: Control) -> KoharuAnchorHighlight:
	if _notebook_highlight != null and is_instance_valid(_notebook_highlight):
		return _notebook_highlight
	var highlight := KoharuAnchorHighlight.new()
	highlight.name = "KoharuAnchorHighlight"
	base_control.add_child(highlight)
	highlight.setup(_ui_theme(), _font_names(), _overlay_ui_scale())
	_notebook_highlight = highlight
	return highlight


func _unmount_notebook_highlight() -> void:
	if _notebook_highlight == null:
		return
	if is_instance_valid(_notebook_highlight):
		_notebook_highlight.hide_highlight()
		var parent := _notebook_highlight.get_parent()
		if parent != null:
			parent.remove_child(_notebook_highlight)
		_notebook_highlight.queue_free()
	_notebook_highlight = null


## 点击小本子里的一条：逐字段重校验 → 详情区显示状态 / 摘要 / 问句 → 编辑器重定位 → 呼吸高亮；
## 原位置已变化（stale）时只降级显示摘要 + 问句，不定位、不高亮、不回放；
## 其余状态且记录带节拍快照时，额外打开只读节拍回放（不新建图示、不写记录）。
## 异步等待编辑器落点期间若列表已收起或又点了别的记录，本次结果直接丢弃，避免高亮错位。
func _on_notebook_record_selected(record: Dictionary) -> void:
	_notebook_request_id += 1
	var request_id := _notebook_request_id
	_close_replay()
	if _notebook_highlight != null and is_instance_valid(_notebook_highlight):
		_notebook_highlight.hide_highlight()
	if _notebook_copy == null:
		return
	var anchor_value: Variant = record.get("anchor", {})
	var anchor: Dictionary = anchor_value if anchor_value is Dictionary else {}
	var resolution: Dictionary = {}
	if _anchor_collector != null:
		resolution = _anchor_collector.revalidate(anchor)
	var plan := KoharuNotebookPlan.replay_plan(record, resolution, _notebook_copy)
	if _notebook_panel != null and is_instance_valid(_notebook_panel):
		_notebook_panel.show_detail(plan)
		_layout_notebook_panel()
	var status := str(plan.get("status", KoharuAnchorCollector.STATUS_STALE))
	if status == KoharuAnchorCollector.STATUS_STALE:
		return
	var base_control := EditorInterface.get_base_control()
	if base_control == null:
		return
	var located_rect := Rect2()
	var targets_value: Variant = plan.get("targets", [])
	if targets_value is Array:
		for target_value: Variant in (targets_value as Array):
			if request_id != _notebook_request_id:
				return
			if _notebook_panel == null or not is_instance_valid(_notebook_panel) or not _notebook_panel.visible:
				return
			if not target_value is Dictionary:
				continue
			var result: Dictionary = await KoharuNotebookLocator.locate(anchor, target_value as Dictionary, base_control)
			if request_id != _notebook_request_id:
				return
			if _notebook_panel == null or not is_instance_valid(_notebook_panel) or not _notebook_panel.visible:
				return
			if not bool(result.get("found", false)):
				continue
			var rect_value: Variant = result.get("rect", Rect2())
			if not rect_value is Rect2:
				continue
			var rect := rect_value as Rect2
			if rect.size.x <= 0.0 or rect.size.y <= 0.0:
				continue
			var style := KoharuNotebookPlan.highlight_tag(record, status, bool(result.get("exact", false)), _notebook_copy)
			if style.is_empty():
				break
			var highlight := _ensure_notebook_highlight(base_control)
			if highlight != null:
				highlight.show_at(rect, str(style.get("text", "")), bool(style.get("partial", false)))
				highlight.move_to_front()
			located_rect = rect
			break
	if bool(plan.get("has_beats", false)):
		_open_replay(record, located_rect)


# ---------------------------------------------------------------- replay (#25)

func _replay_diagram_visible() -> bool:
	return _replay_diagram != null and is_instance_valid(_replay_diagram) and _replay_diagram.visible


## 当前响应逐拍 / 重播 / 自动 / 收起快捷键的视图：报错图示优先，其次小本子的只读节拍回放。
func _active_diagram_view() -> KoharuDiagramView:
	if _diagram != null and is_instance_valid(_diagram) and _diagram.visible:
		return _diagram
	if _replay_diagram_visible():
		return _replay_diagram
	return null


func _collapse_active_diagram() -> void:
	if _diagram != null and is_instance_valid(_diagram) and _diagram.visible:
		_collapse_diagram()
	elif _replay_diagram_visible():
		_collapse_replay()


## 只读节拍回放视图（非模态、不抢焦点、只保留逐拍 / 自动 / 重播 / 收起，没有「记下」控件）。
func _ensure_replay_diagram() -> KoharuDiagramView:
	if _replay_diagram != null and is_instance_valid(_replay_diagram):
		return _replay_diagram
	var base_control := EditorInterface.get_base_control()
	if base_control == null:
		return null
	var view := KoharuDiagramView.new()
	view.name = "KoharuReplayDiagram"
	view.visible = false
	base_control.add_child(view)
	view.setup(_ui_theme(), _font_names())
	view.set_ui_scale(_overlay_ui_scale())
	view.set_read_only(true)
	view.collapse_requested.connect(_collapse_replay)
	_replay_diagram = view
	return view


func _unmount_replay_diagram() -> void:
	if _replay_diagram == null:
		return
	if is_instance_valid(_replay_diagram):
		if _replay_diagram.collapse_requested.is_connected(_collapse_replay):
			_replay_diagram.collapse_requested.disconnect(_collapse_replay)
		var parent := _replay_diagram.get_parent()
		if parent != null:
			parent.remove_child(_replay_diagram)
		_replay_diagram.queue_free()
	_replay_diagram = null
	_replay_anchor_rect = Rect2()


## 打开只读节拍回放：用记录里保存的节拍快照（[method KoharuDiagramBuilder.build_replay_output]）
## 装入只读视图，贴着刚定位到的目标摆放并避开小本子面板；不调存档写方法、不改记录。
func _open_replay(record: Dictionary, anchor_rect: Rect2) -> void:
	if _diagram_builder == null:
		return
	var replay := _diagram_builder.build_replay_output(record)
	if replay.is_empty():
		_close_replay()
		return
	if _diagram != null and is_instance_valid(_diagram) and _diagram.visible:
		_collapse_diagram()
	var view := _ensure_replay_diagram()
	if view == null:
		return
	_replay_anchor_rect = anchor_rect
	view.load_output(
		replay["output"],
		replay["kickers"],
		replay["controls"],
		replay["labels"])
	_position_replay_diagram()
	view.open()
	view.move_to_front()
	if _corner != null and is_instance_valid(_corner):
		_corner.clear_corner_message()
	if _notebook_highlight != null and is_instance_valid(_notebook_highlight) and _notebook_highlight.is_active():
		_notebook_highlight.move_to_front()


## 收起回放图示（小本子与详情保留）：角落按 v1 语气显示收起句；再点该记录即可重新唤出。
func _collapse_replay() -> void:
	if _replay_diagram != null and is_instance_valid(_replay_diagram):
		_replay_diagram.close()
	_replay_anchor_rect = Rect2()
	_show_collapsed_corner_message()


## 静默关闭回放（换选记录 / 关闭小本子 / 打开报错图示时用，不写角落文案）。
func _close_replay() -> void:
	_replay_anchor_rect = Rect2()
	if _replay_diagram != null and is_instance_valid(_replay_diagram) and _replay_diagram.visible:
		_replay_diagram.close()


## 回放图示落点：重定位到目标矩形时贴其旁（不遮目标），否则退到角落；小本子面板在右侧时
## 把面板左边留作可用范围，回放图示不盖住列表与详情。
func _position_replay_diagram() -> void:
	if _replay_diagram == null or not is_instance_valid(_replay_diagram):
		return
	var base_control := EditorInterface.get_base_control()
	if base_control == null:
		return
	var ui_scale := _overlay_ui_scale()
	var bounds := _replay_placement_bounds(base_control)
	var anchor_rect := _replay_anchor_rect
	var place_known := anchor_rect.size.x > 0.0 and anchor_rect.size.y > 0.0 and bounds.encloses(anchor_rect)
	_place_diagram_view(
		_replay_diagram,
		place_known,
		anchor_rect,
		bounds,
		KoharuDiagramPlacement.GAP * ui_scale,
		KoharuDiagramPlacement.MARGIN * ui_scale)


func _replay_placement_bounds(base_control: Control) -> Rect2:
	var bounds := Rect2(Vector2.ZERO, base_control.size)
	if _notebook_panel == null or not is_instance_valid(_notebook_panel) or not _notebook_panel.visible:
		return bounds
	var panel_left := _notebook_panel.position.x
	if panel_left > 0.0 and panel_left < bounds.size.x:
		bounds.size.x = panel_left
	return bounds


func _toggle_diagram() -> void:
	if _diagram != null and is_instance_valid(_diagram) and _diagram.visible:
		_collapse_diagram()
	else:
		_close_replay()
		_open_diagram()


func _ensure_diagram_view() -> KoharuDiagramView:
	if _diagram != null and is_instance_valid(_diagram):
		return _diagram
	var base_control := EditorInterface.get_base_control()
	if base_control == null:
		return null
	var theme := derive_theme(_settings, _pack.theme_token_overrides if _pack != null else {})
	_diagram = KoharuDiagramView.new()
	_diagram.name = "KoharuDiagram"
	_diagram.visible = false
	_diagram_base = base_control
	base_control.add_child(_diagram)
	_diagram.setup(theme, _font_names())
	_diagram.set_ui_scale(_overlay_ui_scale())
	_diagram.collapse_requested.connect(_collapse_diagram)
	_diagram.note_requested.connect(_on_note_requested)
	if not _diagram_base.resized.is_connected(_on_editor_resized):
		_diagram_base.resized.connect(_on_editor_resized)
	return _diagram


## 视图请求记下当前疑惑：把锚点快照 + 主题 + 节拍 + 项目上下文交给存档层原子落盘；
## 只有写成功（或同一条已存在）才切到「✓ 已记下」，失败保持可重试；去重由 store 负责。
func _on_note_requested() -> void:
	if _diagram == null or not is_instance_valid(_diagram) or _diagram_builder == null or _notes_store == null:
		return
	if _last_anchor.is_empty():
		return
	var output := _diagram_builder.build_output(_last_anchor, _diagram_theme_id())
	var payload: Variant = output.get("payload")
	if not payload is Dictionary:
		return
	var payload_dict: Dictionary = payload
	var theme_id := str(payload_dict.get("theme", ""))
	var raw_beats: Variant = payload_dict.get("beats", [])
	var beats: Array = raw_beats if raw_beats is Array else []
	var store: KoharuMemoryStore = _notes_store
	var record := store.add_memory_anchor(
		_last_anchor,
		theme_id,
		beats,
		KoharuNotesStore.project_context())
	if record.is_empty():
		return
	_diagram.mark_noted()


func _open_diagram() -> void:
	if _last_anchor.is_empty() or _settings == null or _diagram_builder == null or _config == null:
		return
	if not _config.is_character_visible():
		return
	var view := _ensure_diagram_view()
	if view == null:
		return
	var theme_id := _diagram_theme_id()
	if _diagram_loaded_key != _diagram_cache_key(theme_id):
		_reload_diagram(view, theme_id, -1)
	else:
		# 缓存命中也要重新落点：收起期间可能改过浮层大小或编辑器窗口尺寸。
		_position_diagram()
	view.open()
	if _corner != null and is_instance_valid(_corner):
		_corner.clear_corner_message()


func _load_diagram_output(view: KoharuDiagramView, theme_id: String) -> void:
	if _diagram_builder == null:
		return
	var output := _diagram_builder.build_output(_last_anchor, theme_id)
	var resolved := str(output["payload"]["theme"])
	view.load_output(
		output,
		_diagram_builder.kickers(resolved),
		_diagram_builder.controls(resolved),
		_diagram_builder.beat_labels(_last_anchor, resolved))


## 图示内容缓存键 = 锚点引用 + 主题；任一变化都要重建并重新落点。
func _diagram_cache_key(theme_id: String) -> String:
	return "%s|%s" % [KoharuDiagramBuilder.anchor_ref_for(_last_anchor), theme_id]


func _reload_diagram(view: KoharuDiagramView, theme_id: String, keep_beat: int) -> void:
	_load_diagram_output(view, theme_id)
	if keep_beat > 0:
		view.go_to_beat(keep_beat)
	_diagram_loaded_key = _diagram_cache_key(theme_id)
	_position_diagram()


## 图示展开期间设置变了：主题切换时按新主题重建（保留当前拍）并重新落点；
## 其他设置（如编辑器深浅主题）只重新落点。
func _refresh_open_diagram() -> void:
	if _diagram == null or not is_instance_valid(_diagram) or not _diagram.visible or _diagram_builder == null:
		return
	var theme_id := _diagram_theme_id()
	if _diagram_loaded_key != _diagram_cache_key(theme_id):
		_reload_diagram(_diagram, theme_id, _diagram.beat_index())
	else:
		_position_diagram()


func _collapse_diagram() -> void:
	if _diagram != null and is_instance_valid(_diagram):
		_diagram.close()
	if _corner != null and is_instance_valid(_corner):
		_corner.clear_new_error_marker()
	# 收起后按当前冷却重新评估展开期间攒下的新报错；被冷却压下的不触发。
	# 小春被隐藏时直接丢弃待定报错（不补放旧内容、不占预算）。
	var admitted := 0
	if _responder != null:
		if _can_present_first_beat():
			admitted = _responder.reconsider_pending(_now_seconds())
		else:
			_responder.discard_pending()
	if admitted > 0:
		# 新报错通过冷却并触发了第一拍，角落已换成第一拍短句，不再覆盖成收起句。
		return
	_show_collapsed_corner_message()


## 角落显示 v1 收起句（无记录时「我在这儿，需要再叫我。」；已有记录时带「已记下 N 条」）：
## 报错图示与节拍回放共用同一份文案与计数（条数只问存档层），小春隐藏时不写。
func _show_collapsed_corner_message() -> void:
	if not _can_present_first_beat() or _responder == null:
		return
	var count := _notes_store.list_by_project(KoharuNotesStore.project_context()).size() if _notes_store != null else 0
	var message := _responder.classifier.collapsed_noted_message(count) if count > 0 else _responder.classifier.collapsed_message()
	if not message.is_empty():
		_corner.set_corner_message(message)


func _position_diagram() -> void:
	if _diagram == null or not is_instance_valid(_diagram):
		return
	var base_control := EditorInterface.get_base_control()
	if base_control == null:
		return
	var location := KoharuScriptLineLocator.locate(_last_anchor, base_control)
	var line_rect: Rect2 = location.get("rect", Rect2())
	var line_area: Rect2 = location.get("editor_rect", Rect2())
	_place_diagram_view(
		_diagram,
		bool(location.get("found", false)),
		line_rect,
		Rect2(Vector2.ZERO, base_control.size),
		KoharuDiagramPlacement.GAP,
		KoharuDiagramPlacement.MARGIN,
		line_area)


## 按落点算法摆好图示 / 回放视图并同步尺寸、朝向与指向锚点的小箭头（报错图示与回放共用）。
func _place_diagram_view(
		view: KoharuDiagramView,
		anchor_known: bool,
		anchor_rect: Rect2,
		bounds: Rect2,
		gap: float,
		margin: float,
		line_area: Rect2 = Rect2()) -> void:
	if view == null or not is_instance_valid(view):
		return
	var base_control := EditorInterface.get_base_control()
	if base_control == null:
		return
	var placement := KoharuDiagramPlacement.place(
		view.get_diagram_size(),
		anchor_known,
		anchor_rect,
		_corner_rect_in_base(base_control),
		bounds,
		gap,
		margin,
		line_area)
	var rect: Rect2 = placement["rect"]
	var side := str(placement["side"])
	view.size = view.get_diagram_size()
	view.position = rect.position
	view.set_placement_side(side)
	if anchor_known:
		view.set_anchor_pointer(_anchor_pointer_in_view(anchor_rect, rect, side), true)
	else:
		view.set_anchor_pointer(Vector2.ZERO, false)


## 报错行在视图本地坐标里的箭头落点。
static func _anchor_pointer_in_view(line_rect: Rect2, view_rect: Rect2, side: String) -> Vector2:
	match side:
		"right":
			return Vector2(line_rect.end.x - view_rect.position.x, line_rect.position.y + line_rect.size.y * 0.5 - view_rect.position.y)
		"left":
			return Vector2(line_rect.position.x - view_rect.position.x, line_rect.position.y + line_rect.size.y * 0.5 - view_rect.position.y)
		"below":
			return Vector2(line_rect.position.x + minf(line_rect.size.x, 120.0) * 0.5 - view_rect.position.x, line_rect.end.y - view_rect.position.y)
		"above":
			return Vector2(line_rect.position.x + minf(line_rect.size.x, 120.0) * 0.5 - view_rect.position.x, line_rect.position.y - view_rect.position.y)
	return Vector2.ZERO


func _corner_rect_in_base(base_control: Control) -> Rect2:
	if _corner == null or not is_instance_valid(_corner):
		return Rect2()
	var to_base := base_control.get_global_transform().affine_inverse()
	return to_base * (_corner.get_global_transform() * Rect2(Vector2.ZERO, _corner.size))


func _on_editor_resized() -> void:
	if _diagram != null and is_instance_valid(_diagram) and _diagram.visible:
		_position_diagram()
	_position_question_card()
	_update_question_toast_bounds()
	_position_notebook_entry()
	_layout_notebook_panel()
	if _replay_diagram_visible():
		_position_replay_diagram()
	if _notebook_highlight != null and is_instance_valid(_notebook_highlight):
		_notebook_highlight.hide_highlight()
	_hide_finder_highlight()
	if _finder_card_open():
		_position_finder_card()
	if _finder_explain_open():
		_position_finder_explain_card()


func _unmount_diagram() -> void:
	if _diagram_base != null and is_instance_valid(_diagram_base):
		if _diagram_base.resized.is_connected(_on_editor_resized):
			_diagram_base.resized.disconnect(_on_editor_resized)
	if _diagram != null:
		if is_instance_valid(_diagram):
			var parent := _diagram.get_parent()
			if parent != null:
				parent.remove_child(_diagram)
			_diagram.queue_free()
		_diagram = null
	_diagram_base = null
	_diagram_loaded_key = ""


static func _now_seconds() -> float:
	return float(Time.get_ticks_msec()) / 1000.0


## 编辑器级设置变化（编辑器深浅主题、显示缩放等）：重新派生主题后应用；
## 小春自己的设置变化走 [method _on_panel_changed]。
func _on_settings_changed() -> void:
	if _settings == null or _config == null:
		return
	var theme: Variant = derive_theme(_settings, _pack.theme_token_overrides if _pack != null else {})
	_apply_settings_live(theme)


## 小春设置窗口改了设置：即时应用（主题未变，不重新派生编辑器主题）；opencode 接入开关同步托管。
func _on_panel_changed() -> void:
	_apply_settings_live(null)
	if _runtime_host != null:
		_runtime_host.sync_settings()
	_refresh_runtime_status(true)


func _on_restart_runtime_requested() -> void:
	if _runtime_host != null:
		_runtime_host.request_restart()
	_refresh_runtime_status(true)


## 运行时状态 / 当前项目会话变化时只刷新打开着的小春设置窗口；未打开时不触碰任何界面。
func _refresh_runtime_status(force: bool = false) -> void:
	if _runtime_host == null:
		return
	var session := _runtime_host.current_session()
	var key := "%s|%s|%s" % [_runtime_host.status_id(), _runtime_host.detail_id(), str(session.get("id", ""))]
	if not force and key == _runtime_status_key:
		return
	_runtime_status_key = key
	_apply_opencode_status_to_panel()


func _apply_opencode_status_to_panel() -> void:
	if _settings_panel == null or not is_instance_valid(_settings_panel) or _config == null or _runtime_host == null:
		return
	var status_id := _runtime_host.status_id()
	var detail_id := _runtime_host.detail_id()
	var detail_text := "" if detail_id.is_empty() else _config.copy("opencode_" + detail_id)
	var session := _runtime_host.current_session()
	_settings_panel.set_opencode_status(
		_config.copy("opencode_status_" + status_id),
		detail_text,
		status_id == KoharuRuntimeHost.STATUS_RESTART_LIMITED,
		str(session.get("id", ""))
	)


## 把当前设置应用到出场预算、角落与图示；`theme` 为 [KoharuTheme] 时同时刷新配色。
func _apply_settings_live(theme: Variant) -> void:
	if _config == null:
		return
	if _responder != null:
		_responder.budget.cooldown_seconds = _config.cooldown_seconds()
	var character_visible := _config.is_character_visible()
	var ui_scale := _overlay_ui_scale()
	_apply_question_settings_live(theme, ui_scale)
	_apply_notebook_settings_live(theme, ui_scale)
	_apply_finder_settings_live(theme, ui_scale)
	if _pack == null or _corner == null or not is_instance_valid(_corner):
		return
	if theme is KoharuTheme:
		_corner.apply_theme(theme)
	_corner.set_ui_scale(ui_scale)
	_corner.set_hidden(not character_visible)
	if _diagram != null and is_instance_valid(_diagram):
		if theme is KoharuTheme:
			_diagram.apply_theme(theme)
		_diagram.set_ui_scale(ui_scale)
		if not character_visible and _diagram.visible:
			_collapse_diagram()
		elif _diagram.visible:
			_refresh_open_diagram()


## 疑问模式的界面跟随设置：主题 / 浮层缩放即时应用（与是否显示小春无关）。
func _apply_question_settings_live(theme: Variant, ui_scale: float) -> void:
	if _question_overlay != null and is_instance_valid(_question_overlay):
		if theme is KoharuTheme:
			_question_overlay.apply_theme(theme)
		_question_overlay.set_ui_scale(ui_scale)
	if _question_card != null and is_instance_valid(_question_card):
		if theme is KoharuTheme:
			_question_card.apply_theme(theme)
		_question_card.set_ui_scale(ui_scale)
		_position_question_card()
	if _question_toast != null and is_instance_valid(_question_toast):
		if theme is KoharuTheme:
			_question_toast.apply_theme(theme)
		_question_toast.set_ui_scale(ui_scale)
	_update_question_toast_bounds()


## 小本子界面跟随设置：入口、列表面板与呼吸高亮即时应用主题 / 缩放；入口显隐跟随「显示小春」。
func _apply_notebook_settings_live(theme: Variant, ui_scale: float) -> void:
	if _notebook_entry != null and is_instance_valid(_notebook_entry):
		if theme is KoharuTheme:
			_notebook_entry.apply_theme(theme)
		_notebook_entry.set_ui_scale(ui_scale)
		_sync_notebook_entry()
	if _notebook_panel != null and is_instance_valid(_notebook_panel):
		if theme is KoharuTheme:
			_notebook_panel.apply_theme(theme)
		_notebook_panel.set_ui_scale(ui_scale)
		_layout_notebook_panel()
	if _notebook_highlight != null and is_instance_valid(_notebook_highlight):
		if theme is KoharuTheme:
			_notebook_highlight.apply_theme(theme)
		_notebook_highlight.set_ui_scale(ui_scale)
	if _replay_diagram != null and is_instance_valid(_replay_diagram):
		if theme is KoharuTheme:
			_replay_diagram.apply_theme(theme)
		_replay_diagram.set_ui_scale(ui_scale)
		if _replay_diagram.visible:
			_position_replay_diagram()


func _open_settings_panel() -> void:
	if _config == null or _diagram_builder == null:
		return
	var base_control := EditorInterface.get_base_control()
	if base_control == null:
		return
	if _settings_panel == null or not is_instance_valid(_settings_panel):
		_settings_panel = KoharuSettingsPanel.new()
		_settings_panel.name = "KoharuSettingsPanel"
		base_control.add_child(_settings_panel)
		_settings_panel.setup(_config, _diagram_builder, _settings, EditorInterface.get_editor_theme())
		_settings_panel.changed.connect(_on_panel_changed)
		_settings_panel.restart_runtime_requested.connect(_on_restart_runtime_requested)
		_settings_panel.close_requested.connect(_settings_panel.hide)
	_apply_opencode_status_to_panel()
	_settings_panel.set_notes_text(_notes_summary())
	_settings_panel.refresh()
	_settings_panel.popup_centered(KoharuSettingsPanel.PANEL_SIZE)


func _free_settings_panel() -> void:
	if _settings_panel != null:
		if is_instance_valid(_settings_panel):
			var parent := _settings_panel.get_parent()
			if parent != null:
				parent.remove_child(_settings_panel)
			_settings_panel.queue_free()
		_settings_panel = null


func _notes_summary() -> String:
	if _config == null or _notes_store == null:
		return ""
	var count := _notes_store.list_by_project(KoharuNotesStore.project_context()).size()
	return _config.notes_summary(count, KoharuNotesStore.notes_path_for(_editor_data_dir()))


## 浮层视觉缩放：跟随编辑器显示缩放（设置里改显示缩放即时跟随）乘上档位倍率。
func _overlay_ui_scale() -> float:
	if _config == null:
		return 1.0
	return KoharuSettings.overlay_scale(EditorInterface.get_editor_scale(), _config.overlay_size_id())


# ---------------------------------------------------------------- finder (#75)

func _finder_card_open() -> bool:
	return _finder_card != null and is_instance_valid(_finder_card) and _finder_card.visible


func _finder_explain_open() -> bool:
	return _finder_explain_card != null and is_instance_valid(_finder_explain_card) and _finder_explain_card.visible


func _trigger_finder_shortcut() -> void:
	if _finder_card_open():
		_close_finder_card(true)
		return
	if _finder_explain_open():
		_close_finder_explain()
		_open_finder_card(_finder_last_query, true)
		return
	_open_finder_card("", false)


## 打开找功能输入卡（单次授权只到选定候选为止）：收起图示 / 回放 / 问句 / 已开讲解卡，
## 小本子保持打开；主动唤出的找功能卡不受「显示小春」开关影响；不写 notes.json / settings.cfg。
func _open_finder_card(text: String, select_all_text: bool = false) -> void:
	var base_control := EditorInterface.get_base_control()
	if base_control == null or _config == null:
		return
	_collapse_finder_other_layers()
	_close_finder_explain()
	_hide_finder_highlight()

	var card := _ensure_finder_card(base_control)
	card.move_to_front()
	card.open_input(text, select_all_text)
	_position_finder_card()


func _collapse_finder_other_layers() -> void:
	if _diagram != null and is_instance_valid(_diagram) and _diagram.visible:
		_diagram.close()
	_close_replay()
	if _question_overlay_active() or _question_card_active():
		_close_question_mode()


func _close_finder_card(restore_focus: bool = true) -> void:
	if _finder_card != null and is_instance_valid(_finder_card):
		_finder_card.close(restore_focus)


func _close_finder_explain() -> void:
	if _finder_explain_card != null and is_instance_valid(_finder_explain_card):
		_finder_explain_card.close()
	_hide_finder_highlight()


func _hide_finder_highlight() -> void:
	if _finder_highlight != null and is_instance_valid(_finder_highlight):
		_finder_highlight.hide_highlight()


func _ensure_finder_card(base_control: Control) -> KoharuFinderCard:
	if _finder_card != null and is_instance_valid(_finder_card):
		return _finder_card
	var card := KoharuFinderCard.new()
	card.name = "KoharuFinderCard"
	base_control.add_child(card)
	card.setup(_finder_copy, _ui_theme(), _font_names(), _overlay_ui_scale(), EditorInterface.get_editor_theme())
	card.search_requested.connect(_on_finder_search)
	card.candidate_chosen.connect(_on_finder_candidate_chosen)
	_finder_card = card
	return card


func _ensure_finder_explain_card(base_control: Control) -> KoharuFinderExplainCard:
	if _finder_explain_card != null and is_instance_valid(_finder_explain_card):
		return _finder_explain_card
	var card := KoharuFinderExplainCard.new()
	card.name = "KoharuFinderExplainCard"
	base_control.add_child(card)
	card.setup(_ui_theme(), _font_names(), _overlay_ui_scale(), EditorInterface.get_editor_theme())
	card.retry_requested.connect(_on_finder_retry)
	card.close_requested.connect(_close_finder_explain)
	_finder_explain_card = card
	return card


func _ensure_finder_highlight(base_control: Control) -> KoharuAnchorHighlight:
	if _finder_highlight != null and is_instance_valid(_finder_highlight):
		return _finder_highlight
	var highlight := KoharuAnchorHighlight.new()
	highlight.name = "KoharuFinderHighlight"
	base_control.add_child(highlight)
	highlight.setup(_ui_theme(), _font_names(), _overlay_ui_scale())
	_finder_highlight = highlight
	return highlight


func _position_finder_card() -> void:
	if not _finder_card_open():
		return
	var base_control := EditorInterface.get_base_control()
	if base_control == null:
		return
	var ui := _overlay_ui_scale()
	_finder_card.size = _finder_card.get_combined_minimum_size()
	_finder_card.position = KoharuFinderPlanner.input_card_position(
		_finder_card.size, base_control.size, FINDER_INPUT_TOP_OFFSET * ui, FINDER_PLACE_MARGIN * ui)


func _position_finder_explain_card() -> void:
	if not _finder_explain_open():
		return
	var base_control := EditorInterface.get_base_control()
	if base_control == null:
		return
	var corner_rect := _corner_rect_in_base(base_control) if (_corner != null and is_instance_valid(_corner) and _corner.visible) else Rect2()
	var nb_rect := Rect2()
	if _notebook_panel_visible():
		nb_rect = Rect2(_notebook_panel.position, _notebook_panel.size)
	_finder_explain_card.size = _finder_explain_card.get_combined_minimum_size()
	var ui := _overlay_ui_scale()
	_finder_explain_card.position = KoharuFinderPlanner.explain_card_position(
		_finder_explain_card.size, base_control.size, corner_rect, nb_rect, FINDER_PLACE_MARGIN * ui, FINDER_PLACE_GAP * ui)


func _on_finder_search(query: String) -> void:
	if _config == null:
		return
	_finder_last_query = query
	if _finder_entries.is_empty():
		_finder_entries = (KoharuFinderCatalog.load_catalog() as Dictionary).get("entries", [])
	var matches := KoharuFinderCatalog.match_catalog(_finder_entries, query)
	var base_control := EditorInterface.get_base_control()
	if base_control == null:
		return
	var card := _ensure_finder_card(base_control)
	card.show_candidates(matches, true)
	_position_finder_card()
	card.move_to_front()


func _on_finder_candidate_chosen(entry: Dictionary) -> void:
	# 选定候选 = 一次显式授权（仅本次、仅这一条本地目录 recipe）。
	_close_finder_card(true)
	var actions_value: Variant = entry.get("actions", [])
	var actions: Array = actions_value if actions_value is Array else []
	var state := _finder_navigator.preflight_state(actions) if _finder_navigator != null else {}
	var version_str := str(Engine.get_version_info().get("string", ""))
	var plan_data := KoharuFinderPlanner.plan(entry, version_str, state)
	var exec_result := KoharuFinderPlanner.execute_plan(plan_data, _finder_navigator)
	_show_finder_result(entry, exec_result)


func _show_finder_result(entry: Dictionary, exec_result: Dictionary) -> void:
	var base_control := EditorInterface.get_base_control()
	if base_control == null:
		return
	var highlighted := false
	var targets := KoharuFinderPlanner.highlight_targets(exec_result, entry)
	for target: Dictionary in targets:
		var rect := _finder_navigator.highlight_rect_for(target, base_control) if _finder_navigator != null else Rect2()
		if rect.size.x > 0.0 and rect.size.y > 0.0:
			var hl := _ensure_finder_highlight(base_control)
			var label := str(entry.get("name_zh", ""))
			hl.show_at(rect, label, false)
			hl.move_to_front()
			highlighted = true
			break
	if not highlighted:
		_hide_finder_highlight()

	var view := KoharuFinderPlanner.explain_view(entry, exec_result, _finder_copy)
	var explain := _ensure_finder_explain_card(base_control)
	explain.show_view(view)
	explain.move_to_front()
	_position_finder_explain_card()


func _on_finder_retry() -> void:
	_close_finder_explain()
	_open_finder_card(_finder_last_query, true)


func _apply_finder_settings_live(theme: Variant, ui_scale: float) -> void:
	if _finder_card != null and is_instance_valid(_finder_card):
		if theme is KoharuTheme:
			_finder_card.apply_theme(theme)
		_finder_card.set_ui_scale(ui_scale)
		_position_finder_card()
	if _finder_explain_card != null and is_instance_valid(_finder_explain_card):
		if theme is KoharuTheme:
			_finder_explain_card.apply_theme(theme)
		_finder_explain_card.set_ui_scale(ui_scale)
		_position_finder_explain_card()
	if _finder_highlight != null and is_instance_valid(_finder_highlight):
		if theme is KoharuTheme:
			_finder_highlight.apply_theme(theme)
		_finder_highlight.set_ui_scale(ui_scale)


func _unmount_finder_nodes() -> void:
	_finder_last_query = ""
	_finder_entries = []
	if _finder_card != null:
		if is_instance_valid(_finder_card):
			_finder_card.close(false)
			if _finder_card.search_requested.is_connected(_on_finder_search):
				_finder_card.search_requested.disconnect(_on_finder_search)
			if _finder_card.candidate_chosen.is_connected(_on_finder_candidate_chosen):
				_finder_card.candidate_chosen.disconnect(_on_finder_candidate_chosen)
			var p1 := _finder_card.get_parent()
			if p1 != null:
				p1.remove_child(_finder_card)
			_finder_card.queue_free()
		_finder_card = null
	if _finder_explain_card != null:
		if is_instance_valid(_finder_explain_card):
			_finder_explain_card.close()
			if _finder_explain_card.retry_requested.is_connected(_on_finder_retry):
				_finder_explain_card.retry_requested.disconnect(_on_finder_retry)
			var p2 := _finder_explain_card.get_parent()
			if p2 != null:
				p2.remove_child(_finder_explain_card)
			_finder_explain_card.queue_free()
		_finder_explain_card = null
	if _finder_highlight != null:
		if is_instance_valid(_finder_highlight):
			_finder_highlight.hide_highlight()
			var p3 := _finder_highlight.get_parent()
			if p3 != null:
				p3.remove_child(_finder_highlight)
			_finder_highlight.queue_free()
		_finder_highlight = null
	_finder_navigator = null
	_finder_copy = {}
