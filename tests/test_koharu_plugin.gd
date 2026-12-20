extends GutTest

const KoharuPlugin := preload("res://addons/koharu/plugin.gd")
const KoharuTheme := preload("res://addons/koharu/core/koharu_theme.gd")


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


func test_collapsed_message_follows_copy_tone() -> void:
	assert_eq(KoharuPlugin.COLLAPSED_MESSAGE, "我在这儿，需要再叫我。")
	assert_false(KoharuPlugin.COLLAPSED_MESSAGE.contains("！"))
	for banned: String in ["主人", "您", "让我来帮你"]:
		assert_false(KoharuPlugin.COLLAPSED_MESSAGE.contains(banned))
