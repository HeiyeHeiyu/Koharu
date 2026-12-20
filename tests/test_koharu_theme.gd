extends GutTest

const KoharuTheme := preload("res://addons/koharu/core/koharu_theme.gd")

const DARK_BASE := Color("#252723")
const LIGHT_BASE := Color("#EBE8DF")
const EDITOR_ACCENT := Color("#699CE8")

const REQUIRED_TOKENS := [
	"koharu_ink",
	"koharu_line",
	"koharu_surface",
	"koharu_error",
	"koharu_warn",
	"koharu_info",
	"koharu_accent",
]


func _dark() -> KoharuTheme:
	return KoharuTheme.derive(DARK_BASE, EDITOR_ACCENT)


func _light() -> KoharuTheme:
	return KoharuTheme.derive(LIGHT_BASE, EDITOR_ACCENT)


func test_all_tokens_use_koharu_prefix_and_required_set_exists() -> void:
	var theme := _dark()
	var tokens: Dictionary = theme.to_dict()
	assert_gt(tokens.size(), 0, "theme must expose tokens")
	for token: String in tokens:
		assert_true(token.begins_with("koharu_"), "token must be koharu-prefixed: %s" % token)
	for required: String in REQUIRED_TOKENS:
		assert_true(theme.has_token(required), "missing required token: %s" % required)
	assert_true(theme.has_token("koharu_sakura"), "sakura accent detail token expected")


func test_dark_and_light_themes_detected_from_base_color_luminance() -> void:
	assert_true(_dark().is_dark_theme(), "dark editor base should pick the dark token set")
	assert_false(_light().is_dark_theme(), "light editor base should pick the light token set")


func test_dark_ink_is_bright_neutral_gray_not_pure_white() -> void:
	var ink := _dark().color("koharu_ink")
	var luminance := ink.get_luminance()
	assert_gt(luminance, 0.65, "dark-theme ink must be readable on dark surfaces")
	assert_lt(luminance, 0.99, "ink must not be pure white")
	assert_lt(ink.s, 0.1, "ink is a neutral, not the base hue copied")


func test_light_ink_is_deep_gray_not_pure_black() -> void:
	var ink := _light().color("koharu_ink")
	var luminance := ink.get_luminance()
	assert_lt(luminance, 0.25, "light-theme ink must read on light surfaces")
	assert_gt(luminance, 0.01, "ink must not be pure black")
	assert_lt(ink.s, 0.1, "ink is a neutral, not the base hue copied")


func test_neutral_tokens_follow_base_color_lightness() -> void:
	var dark_a := KoharuTheme.derive(Color("#252723"))
	var dark_b := KoharuTheme.derive(Color("#161A22"))
	for token: String in ["koharu_ink", "koharu_line", "koharu_surface"]:
		assert_ne(dark_a.color(token), dark_b.color(token), "%s should be derived from base_color" % token)
	var dark_ink := dark_a.color("koharu_ink")
	var dark_surface := dark_a.color("koharu_surface")
	var dark_line := dark_a.color("koharu_line")
	assert_gt(dark_ink.get_luminance(), DARK_BASE.get_luminance())
	assert_gt(dark_surface.get_luminance(), DARK_BASE.get_luminance())
	assert_gt(absf(dark_line.get_luminance() - DARK_BASE.get_luminance()), 0.2, "line needs visible contrast")


func test_surface_is_translucent_paper_and_line_contrasts_in_both_themes() -> void:
	var dark := _dark()
	var light := _light()
	assert_almost_eq(dark.color("koharu_surface").a, 0.88, 0.001)
	assert_almost_eq(light.color("koharu_surface").a, 0.88, 0.001)
	assert_gt(dark.color("koharu_surface").get_luminance(), DARK_BASE.get_luminance())
	assert_gt(light.color("koharu_surface").get_luminance(), LIGHT_BASE.get_luminance())
	assert_gt(absf(light.color("koharu_line").get_luminance() - LIGHT_BASE.get_luminance()), 0.2)
	assert_gt(absf(dark.color("koharu_line").get_luminance() - dark.color("koharu_ink").get_luminance()), 0.1)


func test_accent_is_the_sprout_green_pair() -> void:
	assert_eq(_dark().color("koharu_accent").to_html(false), "8fbf7f")
	assert_eq(_light().color("koharu_accent").to_html(false), "6e9e62")


func test_semantic_colors_switch_between_dark_and_light_sets() -> void:
	var dark := _dark()
	var light := _light()
	for token: String in ["koharu_error", "koharu_warn", "koharu_info"]:
		assert_ne(dark.color(token), light.color(token), "%s must have dark/light values" % token)
	assert_eq(dark.color("koharu_sakura"), light.color("koharu_sakura"), "sakura is a fixed character detail")


func test_character_material_tokens_exist_and_are_opaque() -> void:
	var theme := _dark()
	for token: String in [
		"koharu_char_skin",
		"koharu_char_hair",
		"koharu_char_hair_shade",
		"koharu_char_line",
		"koharu_char_cloth",
		"koharu_char_cloth_shade",
		"koharu_char_pad",
	]:
		assert_true(theme.has_token(token), "missing character token: %s" % token)
		assert_almost_eq(theme.color(token).a, 1.0, 0.001)


func test_shadow_token_is_translucent_and_follows_theme() -> void:
	var dark := _dark()
	var light := _light()
	assert_true(dark.has_token("koharu_shadow"))
	assert_true(light.has_token("koharu_shadow"))
	assert_lt(dark.color("koharu_shadow").a, 1.0, "paper shadow stays translucent")
	assert_lt(light.color("koharu_shadow").a, 1.0)
	assert_ne(dark.color("koharu_shadow"), light.color("koharu_shadow"), "shadow derives from base_color per theme")
	var dark_shadow := dark.color("koharu_shadow")
	assert_gt(dark_shadow.r + dark_shadow.g + dark_shadow.b, 0.0, "dark shadow is tinted from base_color, not pure black")
	var other_dark := KoharuTheme.derive(Color("#2A2422"))
	assert_ne(dark_shadow, other_dark.color("koharu_shadow"), "shadow follows base_color lightness")


func test_overrides_apply_only_to_known_prefixed_color_tokens() -> void:
	var override_accent := Color("#3366CC")
	var theme := KoharuTheme.derive(DARK_BASE, EDITOR_ACCENT, {
		"koharu_accent": override_accent,
		"accent": Color("#FF0000"),
		"koharu_unknown": Color("#FF0000"),
		"koharu_ink": "not a color",
	})
	assert_eq(theme.color("koharu_accent"), override_accent)
	assert_eq(theme.color("koharu_ink").to_html(false), _dark().color("koharu_ink").to_html(false))
	assert_false(theme.has_token("koharu_unknown"))
	assert_false(theme.has_token("accent"))


func test_character_modulate_is_a_subtle_tune_derived_from_base_color() -> void:
	var dark := _dark()
	var light := _light()
	var dark_modulate := dark.character_modulate()
	var light_modulate := light.character_modulate()
	assert_eq(dark_modulate, Color.WHITE.lerp(DARK_BASE, 0.15))
	assert_eq(light_modulate, Color.WHITE.lerp(LIGHT_BASE, 0.15))
	assert_lt(dark_modulate.r, 1.0, "dark theme dims the character slightly")
	assert_gt(light_modulate.r, dark_modulate.r, "light theme stays brighter than dark theme")
