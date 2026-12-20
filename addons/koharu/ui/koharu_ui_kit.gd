@tool
class_name KoharuUiKit
extends RefCounted

## 疑问模式浮层共用的小工具（覆盖层 / 问句卡 / 轻提示）：
## 给 [KoharuTheme] token 颜色调透明度（不引入新颜色），以及构造手写 SystemFont。


## 主题色调透明度：只把 alpha 收进 0–1，颜色分量保持 token 原值。
static func with_alpha(color: Color, alpha: float) -> Color:
	return Color(color.r, color.g, color.b, clampf(alpha, 0.0, 1.0))


## 手写 SystemFont（字体名来自内容数据；为空时退回默认字体）。
static func handwriting_font(font_names: PackedStringArray) -> Font:
	if font_names.is_empty():
		return ThemeDB.fallback_font
	var font := SystemFont.new()
	font.font_names = font_names
	font.allow_system_fallback = true
	return font
