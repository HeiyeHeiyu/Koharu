extends GutTest

const KoharuPlugin := preload("res://addons/koharu/plugin.gd")
const KoharuTheme := preload("res://addons/koharu/core/koharu_theme.gd")
const KoharuDiagramBuilder := preload("res://addons/koharu/core/koharu_diagram_builder.gd")


class FakeSettings:
	extends RefCounted
	var values: Dictionary = {}

	func has_setting(setting_name: String) -> bool:
		return values.has(setting_name)

	func get_setting(setting_name: String) -> Variant:
		return values.get(setting_name)


func test_plugin_manifest_exists_and_points_to_editor_plugin_script() -> void:
	var manifest_path := "res://addons/koharu/plugin.cfg"
	assert_true(FileAccess.file_exists(manifest_path))
	var cfg := ConfigFile.new()
	assert_eq(cfg.load(manifest_path), OK)
	assert_eq(cfg.get_value("plugin", "name"), "Koharu 小春")
	var script_path := "res://addons/koharu/".path_join(str(cfg.get_value("plugin", "script")))
	assert_true(ResourceLoader.exists(script_path), "plugin script must exist: %s" % script_path)
	var script: Script = load(script_path)
	assert_eq(script.get_instance_base_type(), "EditorPlugin")


func test_repo_project_loads_with_koharu_plugin_enabled() -> void:
	var cfg := ConfigFile.new()
	assert_eq(cfg.load("res://project.godot"), OK)
	var enabled: PackedStringArray = cfg.get_value("editor_plugins", "enabled", PackedStringArray())
	assert_true(enabled.has("res://addons/koharu/plugin.cfg"), "opening the repo should enable the plugin")


func test_derive_theme_reads_editor_settings_dark_and_light() -> void:
	var dark_settings := FakeSettings.new()
	dark_settings.values = {
		KoharuPlugin.EDITOR_BASE_KEY: Color("#252723"),
		KoharuPlugin.EDITOR_ACCENT_KEY: Color("#699CE8"),
	}
	var dark := KoharuPlugin.derive_theme(dark_settings)
	assert_true(dark.is_dark_theme())
	var light_settings := FakeSettings.new()
	light_settings.values = {
		KoharuPlugin.EDITOR_BASE_KEY: Color("#EBE8DF"),
		KoharuPlugin.EDITOR_ACCENT_KEY: Color("#699CE8"),
	}
	var light := KoharuPlugin.derive_theme(light_settings)
	assert_false(light.is_dark_theme())
	assert_ne(dark.color("koharu_ink"), light.color("koharu_ink"))


func test_derive_theme_applies_pack_token_overrides() -> void:
	var settings := FakeSettings.new()
	settings.values = {KoharuPlugin.EDITOR_BASE_KEY: Color("#252723")}
	var override := Color("#123456")
	var theme := KoharuPlugin.derive_theme(settings, {"koharu_accent": override})
	assert_eq(theme.color("koharu_accent"), override)


func test_derive_theme_falls_back_to_defaults_when_settings_unavailable() -> void:
	var theme := KoharuPlugin.derive_theme(FakeSettings.new())
	assert_not_null(theme)
	assert_true(theme.is_dark_theme())
	var empty := KoharuPlugin.derive_theme(null)
	assert_not_null(empty)
	assert_eq(empty.color("koharu_accent"), KoharuTheme.derive(KoharuTheme.FALLBACK_BASE, KoharuTheme.FALLBACK_ACCENT).color("koharu_accent"))


func test_derive_theme_uses_accent_color_luminance_when_base_color_is_missing() -> void:
	var light_accent := FakeSettings.new()
	light_accent.values = {KoharuPlugin.EDITOR_ACCENT_KEY: Color("#E8A0A8")}
	var theme := KoharuPlugin.derive_theme(light_accent)
	assert_false(theme.is_dark_theme(), "light accent falls back to the light editor base")
	var dark_accent := FakeSettings.new()
	dark_accent.values = {KoharuPlugin.EDITOR_ACCENT_KEY: Color("#3A4A5A")}
	assert_true(KoharuPlugin.derive_theme(dark_accent).is_dark_theme())


func test_character_visibility_defaults_on_and_respects_setting() -> void:
	assert_true(KoharuPlugin.is_character_visible(FakeSettings.new()))
	var settings := FakeSettings.new()
	settings.values = {KoharuPlugin.SETTING_VISIBLE: false}
	assert_false(KoharuPlugin.is_character_visible(settings))
	settings.values = {KoharuPlugin.SETTING_VISIBLE: true}
	assert_true(KoharuPlugin.is_character_visible(settings))
	assert_true(KoharuPlugin.is_character_visible(null))


func test_setting_key_uses_koharu_prefix() -> void:
	assert_true(KoharuPlugin.SETTING_VISIBLE.begins_with("koharu/"), "editor setting keys are koharu-prefixed")
	assert_true(KoharuPlugin.SETTING_DIAGRAM_THEME.begins_with("koharu/"), "editor setting keys are koharu-prefixed")
	assert_eq(KoharuPlugin.DEFAULT_DIAGRAM_THEME, "note", "diagram theme defaults to note (便签)")
	assert_eq(KoharuPlugin.SETTING_DIAGRAM_THEME, "koharu/diagram_theme")


func test_diagram_theme_resolves_index_to_available_theme_ids() -> void:
	var available := PackedStringArray(["note", "comic", "contrast"])
	var settings := FakeSettings.new()
	assert_eq(KoharuPlugin.diagram_theme(settings, available), "note", "missing setting defaults to note")
	settings.values = {KoharuPlugin.SETTING_DIAGRAM_THEME: 0}
	assert_eq(KoharuPlugin.diagram_theme(settings, available), "note")
	settings.values = {KoharuPlugin.SETTING_DIAGRAM_THEME: 1}
	assert_eq(KoharuPlugin.diagram_theme(settings, available), "comic", "index 1 selects the comic theme")
	settings.values = {KoharuPlugin.SETTING_DIAGRAM_THEME: 2}
	assert_eq(KoharuPlugin.diagram_theme(settings, available), "contrast", "index 2 selects the contrast theme")
	settings.values = {KoharuPlugin.SETTING_DIAGRAM_THEME: 3}
	assert_eq(KoharuPlugin.diagram_theme(settings, available), "note", "out-of-range index falls back to note")
	settings.values = {KoharuPlugin.SETTING_DIAGRAM_THEME: -1}
	assert_eq(KoharuPlugin.diagram_theme(settings, available), "note")
	settings.values = {KoharuPlugin.SETTING_DIAGRAM_THEME: "contrast"}
	assert_eq(KoharuPlugin.diagram_theme(settings, available), "note", "non-integer stored value falls back to note")
	assert_eq(KoharuPlugin.diagram_theme(null, available), "note")
	settings.values = {KoharuPlugin.SETTING_DIAGRAM_THEME: 1}
	assert_eq(KoharuPlugin.diagram_theme(settings, PackedStringArray()), "note", "no available themes falls back to note")
	var two_themes := PackedStringArray(["note", "comic"])
	settings.values = {KoharuPlugin.SETTING_DIAGRAM_THEME: 2}
	assert_eq(KoharuPlugin.diagram_theme(settings, two_themes), "note", "index beyond available themes falls back to note")


func test_theme_option_labels_cover_all_three_themes_in_dropdown_order() -> void:
	var builder := KoharuDiagramBuilder.new()
	var ids := builder.theme_ids()
	var labels := PackedStringArray()
	for theme_id: String in ids:
		labels.append(builder.theme_label(theme_id))
	assert_eq(ids, PackedStringArray(["note", "comic", "contrast"]), "new themes append after existing ones so saved indices stay stable")
	assert_eq(",".join(labels), "便签,漫画,对照", "dropdown hint string lists all three theme labels")
	assert_eq(KoharuPlugin.diagram_theme(FakeSettings.new(), ids), "note", "default stays note with three themes available")


func test_cooldown_setting_defaults_to_60_seconds_and_accepts_float_or_int() -> void:
	assert_eq(KoharuPlugin.SETTING_COOLDOWN, "koharu/cooldown_seconds")
	assert_true(KoharuPlugin.SETTING_COOLDOWN.begins_with("koharu/"))
	assert_almost_eq(KoharuPlugin.cooldown_seconds(FakeSettings.new()), 60.0, 0.001)
	assert_almost_eq(KoharuPlugin.cooldown_seconds(null), 60.0, 0.001)
	var settings := FakeSettings.new()
	settings.values = {KoharuPlugin.SETTING_COOLDOWN: 12.5}
	assert_almost_eq(KoharuPlugin.cooldown_seconds(settings), 12.5, 0.001)
	settings.values = {KoharuPlugin.SETTING_COOLDOWN: 0}
	assert_almost_eq(KoharuPlugin.cooldown_seconds(settings), 0.0, 0.001)
	settings.values = {KoharuPlugin.SETTING_COOLDOWN: -5.0}
	assert_almost_eq(KoharuPlugin.cooldown_seconds(settings), 0.0, 0.001, "negative cooldown clamps to 0")
	settings.values = {KoharuPlugin.SETTING_COOLDOWN: "soon"}
	assert_almost_eq(KoharuPlugin.cooldown_seconds(settings), 60.0, 0.001, "invalid type falls back to default")
	settings.values = {KoharuPlugin.SETTING_COOLDOWN: NAN}
	assert_almost_eq(KoharuPlugin.cooldown_seconds(settings), 60.0, 0.001, "non-finite value falls back to default")


func test_overlay_size_setting_maps_index_to_tier_and_defaults_to_follow() -> void:
	assert_eq(KoharuPlugin.SETTING_OVERLAY_SIZE, "koharu/overlay_size")
	assert_true(KoharuPlugin.SETTING_OVERLAY_SIZE.begins_with("koharu/"))
	assert_eq(KoharuPlugin.OVERLAY_SIZE_IDS, ["follow", "small", "normal", "large"])
	assert_eq(KoharuPlugin.overlay_size_id(FakeSettings.new()), "follow")
	assert_eq(KoharuPlugin.overlay_size_id(null), "follow")
	var settings := FakeSettings.new()
	settings.values = {KoharuPlugin.SETTING_OVERLAY_SIZE: 1}
	assert_eq(KoharuPlugin.overlay_size_id(settings), "small")
	settings.values = {KoharuPlugin.SETTING_OVERLAY_SIZE: 3}
	assert_eq(KoharuPlugin.overlay_size_id(settings), "large")
	settings.values = {KoharuPlugin.SETTING_OVERLAY_SIZE: 9}
	assert_eq(KoharuPlugin.overlay_size_id(settings), "follow", "out-of-range index falls back to follow")
	settings.values = {KoharuPlugin.SETTING_OVERLAY_SIZE: "large"}
	assert_eq(KoharuPlugin.overlay_size_id(settings), "follow", "non-integer value falls back to follow")


func test_overlay_scale_follows_editor_scale_times_tier_multiplier() -> void:
	assert_almost_eq(KoharuPlugin.overlay_scale(1.0), 1.0, 0.0001, "follow tier equals the editor scale")
	assert_almost_eq(KoharuPlugin.overlay_scale(1.5), 1.5, 0.0001)
	assert_almost_eq(KoharuPlugin.overlay_scale(1.5, "small"), 1.35, 0.0001)
	assert_almost_eq(KoharuPlugin.overlay_scale(1.5, "normal"), 1.5, 0.0001)
	assert_almost_eq(KoharuPlugin.overlay_scale(1.5, "large"), 1.725, 0.0001)
	assert_almost_eq(KoharuPlugin.overlay_scale(0.0), 1.0, 0.0001, "invalid editor scale falls back to 1.0")
	assert_almost_eq(KoharuPlugin.overlay_scale(NAN, "large"), 1.15, 0.0001)
	assert_almost_eq(KoharuPlugin.overlay_scale(1.5, "bogus"), 1.5, 0.0001, "unknown tier falls back to 1.0 multiplier")
