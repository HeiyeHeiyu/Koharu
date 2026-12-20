@tool
class_name KoharuTheme
extends RefCounted

## Koharu 的编辑器主题 token 层。
##
## 所有界面与角色颜色都以 `koharu_` 前缀的 token 暴露，绘制/渲染代码只从
## [method color] 取值，不写死颜色。中性色（ink / line / surface）从编辑器
## `interface/theme/base_color` 做明度偏移派生；语义色、强调色与角色材质色按
## 主题明度切换深/浅两套预定义值（见 docs/design/03-visual-and-rendering.md）。
## 角色资源包可以用 `theme_token_overrides` 覆盖任意已定义 token。

const PREFIX := "koharu_"

const TOKEN_INK := "koharu_ink"
const TOKEN_LINE := "koharu_line"
const TOKEN_SURFACE := "koharu_surface"
const TOKEN_ERROR := "koharu_error"
const TOKEN_WARN := "koharu_warn"
const TOKEN_INFO := "koharu_info"
const TOKEN_ACCENT := "koharu_accent"
const TOKEN_SAKURA := "koharu_sakura"
const TOKEN_SHADOW := "koharu_shadow"

const TOKEN_CHAR_SKIN := "koharu_char_skin"
const TOKEN_CHAR_HAIR := "koharu_char_hair"
const TOKEN_CHAR_HAIR_SHADE := "koharu_char_hair_shade"
const TOKEN_CHAR_LINE := "koharu_char_line"
const TOKEN_CHAR_CLOTH := "koharu_char_cloth"
const TOKEN_CHAR_CLOTH_SHADE := "koharu_char_cloth_shade"
const TOKEN_CHAR_PAD := "koharu_char_pad"

## 便签纸底不透明度（spec #1：88%）。
const SURFACE_ALPHA := 0.88

## 深色主题的语义色预定义值（低饱和、中等亮度；见原型 token）。
const _DARK_SEMANTIC := {
	TOKEN_ERROR: Color(0.796078, 0.505882, 0.439216),  # #CB8170 暖砖红
	TOKEN_WARN: Color(0.831373, 0.682353, 0.423529),   # #D4AE6C 暖琥珀
	TOKEN_INFO: Color(0.541176, 0.647059, 0.709804),   # #8AA5B5 灰蓝
	TOKEN_ACCENT: Color(0.560784, 0.749020, 0.498039), # #8FBF7F 春芽绿
	TOKEN_SAKURA: Color(0.909804, 0.627451, 0.658824), # #E8A0A8 樱粉（只做小细节）
}

## 浅色主题的语义色预定义值。
const _LIGHT_SEMANTIC := {
	TOKEN_ERROR: Color(0.674510, 0.356863, 0.294118),  # #AC5B4B
	TOKEN_WARN: Color(0.643137, 0.494118, 0.243137),   # #A47E3E
	TOKEN_INFO: Color(0.368627, 0.498039, 0.576471),   # #5E7F93
	TOKEN_ACCENT: Color(0.431373, 0.619608, 0.384314), # #6E9E62
	TOKEN_SAKURA: Color(0.909804, 0.627451, 0.658824), # #E8A0A8
}

## 角色材质色（不进入图示语义配额，深浅主题共用一套）。
const _CHARACTER_PALETTE := {
	TOKEN_CHAR_SKIN: Color(0.941176, 0.839216, 0.768627),       # #F0D6C4
	TOKEN_CHAR_HAIR: Color(0.341176, 0.282353, 0.247059),       # #57483F
	TOKEN_CHAR_HAIR_SHADE: Color(0.439216, 0.364706, 0.321569), # #705D52
	TOKEN_CHAR_LINE: Color(0.262745, 0.211765, 0.184314),       # #43362F
	TOKEN_CHAR_CLOTH: Color(0.788235, 0.760784, 0.686275),      # #C9C2AF
	TOKEN_CHAR_CLOTH_SHADE: Color(0.670588, 0.643137, 0.568627),# #ABA491
	TOKEN_CHAR_PAD: Color(0.949020, 0.917647, 0.843137),        # #F2EAD7
}

## 编辑器读不到 `base_color` / `accent_color` 时的回退值（Godot 默认深色主题）。
const FALLBACK_BASE := Color(0.145098, 0.152941, 0.137255)
const FALLBACK_LIGHT_BASE := Color(0.921569, 0.909804, 0.874510)
const FALLBACK_ACCENT := Color(0.411765, 0.611765, 0.909804)

const _LUMINANCE_SPLIT := 0.5
const _CHARACTER_MODULATE_MIX := 0.15

var _is_dark: bool = true
var _base_color: Color = FALLBACK_BASE
var _colors: Dictionary = {}


static func derive(
		base_color: Color,
		accent_color: Color = Color(0, 0, 0, 0),
		overrides: Dictionary = {}) -> KoharuTheme:
	var theme := KoharuTheme.new()
	theme._build(base_color, accent_color, overrides)
	return theme


func _build(base_color: Color, accent_color: Color, overrides: Dictionary) -> void:
	_base_color = base_color
	_is_dark = base_color.get_luminance() < _LUMINANCE_SPLIT

	if _is_dark:
		var ink := _desaturate(base_color.lightened(0.88), 0.35)
		_colors[TOKEN_INK] = ink
		_colors[TOKEN_LINE] = _desaturate(base_color.lerp(ink, 0.5), 0.2)
		_colors[TOKEN_SURFACE] = Color(base_color.lightened(0.10), SURFACE_ALPHA)
		_colors[TOKEN_SHADOW] = Color(base_color.darkened(0.55), 0.42)
		_colors.merge(_DARK_SEMANTIC, true)
	else:
		var ink := _desaturate(base_color.darkened(0.80), 0.35)
		_colors[TOKEN_INK] = ink
		_colors[TOKEN_LINE] = _desaturate(base_color.lerp(ink, 0.55), 0.2)
		_colors[TOKEN_SURFACE] = Color(base_color.lightened(0.50), SURFACE_ALPHA)
		_colors[TOKEN_SHADOW] = Color(base_color.darkened(0.55), 0.22)
		_colors.merge(_LIGHT_SEMANTIC, true)

	_colors.merge(_CHARACTER_PALETTE, true)
	_apply_overrides(overrides)


static func is_known_token(token: String) -> bool:
	if token in [TOKEN_INK, TOKEN_LINE, TOKEN_SURFACE, TOKEN_SHADOW]:
		return true
	return _DARK_SEMANTIC.has(token) or _CHARACTER_PALETTE.has(token)


static func _desaturate(color: Color, amount: float) -> Color:
	var gray := color.get_luminance()
	return color.lerp(Color(gray, gray, gray, color.a), amount)


func _apply_overrides(overrides: Dictionary) -> void:
	for key: Variant in overrides:
		if not key is String or not (key as String).begins_with(PREFIX):
			continue
		if not _colors.has(key):
			continue
		var value: Variant = overrides[key]
		if value is Color:
			_colors[key] = value


func is_dark_theme() -> bool:
	return _is_dark


func base_color() -> Color:
	return _base_color


func has_token(token: String) -> bool:
	return _colors.has(token)


func color(token: String) -> Color:
	if not _colors.has(token):
		push_error("KoharuTheme: unknown token '%s'" % token)
		return Color(0, 0, 0, 0)
	return _colors[token]


func to_dict() -> Dictionary:
	return _colors.duplicate(true)


## `TextureRect.modulate` 的主题微调：深色略压、浅色几乎保持原样，不改材质或灯光。
func character_modulate() -> Color:
	return Color.WHITE.lerp(_base_color, _CHARACTER_MODULATE_MIX)
