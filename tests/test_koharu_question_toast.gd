extends GutTest

const KoharuTheme := preload("res://addons/koharu/core/koharu_theme.gd")
const KoharuQuestionToast := preload("res://addons/koharu/ui/koharu_question_toast.gd")

const SAVED_TOAST := "这个我记下来了，回头一起看。"

var _theme: KoharuTheme
var _base: Control
var _bounds := Rect2(0, 0, 1280, 720)


func before_each() -> void:
	_theme = KoharuTheme.derive(Color("#252723"), Color("#699CE8"))
	_base = Control.new()
	_base.size = Vector2(1280, 720)
	add_child_autofree(_base)


func _mount(ui_scale: float = 1.0) -> KoharuQuestionToast:
	var toast := KoharuQuestionToast.new()
	_base.add_child(toast)
	toast.setup(_theme, PackedStringArray(["KaiTi"]), ui_scale)
	return toast


func test_toast_is_passthrough_and_starts_hidden() -> void:
	var toast := _mount()
	assert_false(toast.visible)
	assert_eq(toast.mouse_filter, Control.MOUSE_FILTER_IGNORE, "toast never blocks editor input")
	assert_eq(toast.focus_mode, Control.FOCUS_NONE, "toast never steals keyboard focus")
	assert_eq(toast.find_children("*", "Window", true, false).size(), 0)
	assert_eq(toast.find_children("*", "AcceptDialog", true, false).size(), 0)


func test_show_message_centers_toast_at_bottom_inside_bounds_and_queries_text() -> void:
	var toast := _mount()
	toast.show_message(SAVED_TOAST, _bounds)
	assert_true(toast.visible)
	assert_eq(toast.message_text(), SAVED_TOAST)
	assert_gt(toast.size.x, 0.0)
	assert_gt(toast.size.y, 0.0)
	assert_almost_eq(toast.position.x + toast.size.x * 0.5, _bounds.size.x * 0.5, 0.6, "toast is horizontally centered")
	assert_true(toast.position.y + toast.size.y <= _bounds.size.y, "toast stays inside bounds")
	assert_gt(toast.position.y, _bounds.size.y * 0.5, "toast sits near the bottom")


func test_toast_auto_fades_and_hides_after_duration() -> void:
	var toast := _mount()
	toast.show_message(SAVED_TOAST, _bounds)
	toast.tick(KoharuQuestionToast.BASE_DURATION)
	assert_true(toast.visible)
	assert_almost_eq(toast.modulate.a, 1.0, 0.001, "fully visible before fading")
	toast.tick(KoharuQuestionToast.BASE_FADE * 0.5)
	assert_true(toast.visible)
	assert_lt(toast.modulate.a, 1.0, "toast fades out")
	assert_gt(toast.modulate.a, 0.0)
	toast.tick(KoharuQuestionToast.BASE_FADE)
	assert_false(toast.visible, "toast hides itself after fading")


func test_new_message_resets_fade_and_scale_relayouts_toast() -> void:
	var toast := _mount(1.0)
	toast.show_message(SAVED_TOAST, _bounds)
	var small_size := toast.size
	toast.tick(KoharuQuestionToast.BASE_DURATION + KoharuQuestionToast.BASE_FADE * 0.6)
	assert_lt(toast.modulate.a, 1.0)
	toast.show_message(SAVED_TOAST, _bounds)
	assert_almost_eq(toast.modulate.a, 1.0, 0.001, "a new message resets the fade timer")

	var scaled := _mount(1.5)
	scaled.show_message(SAVED_TOAST, _bounds)
	assert_gt(scaled.size.x, small_size.x * 1.3, "toast width grows with ui scale")
	assert_almost_eq(scaled.size.x / small_size.x, 1.5, 0.12)
	assert_almost_eq(scaled.size.y / small_size.y, 1.5, 0.2)
	scaled.set_bounds(Rect2(0, 0, 1920, 1000))
	assert_almost_eq(scaled.position.x + scaled.size.x * 0.5, 960.0, 0.6, "set_bounds re-centers a visible toast")
	scaled.set_ui_scale(1.0)
	assert_almost_eq(scaled.size.x, small_size.x, 1.0, "runtime scale change relayouts the toast")
