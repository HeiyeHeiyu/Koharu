extends GutTest

const KoharuTheme := preload("res://addons/koharu/core/koharu_theme.gd")
const BUNDLED_SCENE_PATH := "res://character_packs/placeholder/koharu_placeholder.tscn"
const BUNDLED_PACK_PATH := "res://character_packs/placeholder/character_pack.tres"

var _tmp_root: String = ""


func before_each() -> void:
	_tmp_root = OS.get_cache_dir().path_join("koharu_pack_test_%d_%d" % [OS.get_process_id(), randi()])
	DirAccess.make_dir_recursive_absolute(_tmp_root)


func after_each() -> void:
	_cleanup_dir(_tmp_root)


func _valid_pack() -> KoharuCharacterPack:
	var pack := KoharuCharacterPack.new()
	pack.display_name = "测试角色包"
	pack.scene = load(BUNDLED_SCENE_PATH)
	return pack


func _cleanup_dir(root: String) -> void:
	var pack_dir := KoharuCharacterPackLoader.local_pack_dir(root)
	for file_name: String in ["character_pack.tres", "character_pack.tres.uid"]:
		var file_path := pack_dir.path_join(file_name)
		if FileAccess.file_exists(file_path):
			DirAccess.remove_absolute(file_path)
	if DirAccess.dir_exists_absolute(pack_dir):
		DirAccess.remove_absolute(pack_dir)
	var koharu_dir := root.path_join(KoharuCharacterPackLoader.LOCAL_DIR)
	if DirAccess.dir_exists_absolute(koharu_dir):
		DirAccess.remove_absolute(koharu_dir)
	if DirAccess.dir_exists_absolute(root):
		DirAccess.remove_absolute(root)


func test_valid_pack_passes_contract_validation() -> void:
	var pack := _valid_pack()
	assert_eq(pack.validate().size(), 0, "default contract fields should be valid")
	assert_true(pack.is_valid())


func test_bundled_placeholder_pack_satisfies_contract() -> void:
	var pack := load(BUNDLED_PACK_PATH) as KoharuCharacterPack
	assert_not_null(pack, "bundled placeholder pack must load as KoharuCharacterPack")
	if pack == null:
		return
	assert_eq(pack.validate().size(), 0, "bundled placeholder pack must satisfy the contract: %s" % str(pack.validate()))
	assert_ne(pack.display_name, "")
	assert_not_null(pack.scene)
	assert_true(pack.subviewport_size in [Vector2i(256, 256), Vector2i(512, 512)])
	assert_true(pack.msaa_level in [2, 4])
	for key: String in ["subviewport_size", "msaa_level", "camera_3d", "lighting_preset", "theme_token_overrides", "update_state_map"]:
		assert_true(pack.get(key) != null, "contract field missing: %s" % key)
	# 契约字段在资源文本里显式存在，方便用户复制改成本地包。
	var source := FileAccess.get_file_as_string(BUNDLED_PACK_PATH)
	for key: String in ["subviewport_size", "msaa_level", "camera_3d", "lighting_preset", "theme_token_overrides", "update_state_map"]:
		assert_string_contains(source, key, "bundled .tres should spell out %s" % key)


func test_missing_scene_is_rejected() -> void:
	var pack := _valid_pack()
	pack.scene = null
	var errors := pack.validate()
	assert_gt(errors.size(), 0)
	assert_false(pack.is_valid())


func test_scene_root_must_be_node3d() -> void:
	var root := Node.new()
	root.name = "NotATree3D"
	var packed := PackedScene.new()
	assert_eq(packed.pack(root), OK)
	root.free()
	var pack := _valid_pack()
	pack.scene = packed
	var errors := pack.validate()
	assert_gt(errors.size(), 0, "non-Node3D scene root must fail validation")


func test_invalid_subviewport_size_and_msaa_are_rejected() -> void:
	var pack := _valid_pack()
	pack.subviewport_size = Vector2i(32, 32)
	assert_gt(pack.validate().size(), 0, "too-small subviewport rejected")
	pack = _valid_pack()
	pack.subviewport_size = Vector2i(256, 2048)
	assert_gt(pack.validate().size(), 0, "too-large subviewport rejected")
	pack = _valid_pack()
	pack.msaa_level = 3
	assert_gt(pack.validate().size(), 0, "msaa only 2x or 4x")
	pack = _valid_pack()
	pack.msaa_level = 8
	assert_gt(pack.validate().size(), 0)
	pack = _valid_pack()
	pack.display_scale = 0.0
	assert_gt(pack.validate().size(), 0)


func test_broken_camera_contract_is_rejected() -> void:
	var pack := _valid_pack()
	pack.camera_3d = {"position": Vector3(0, 1, 3), "look_at": Vector3.ZERO, "cull_mask": 2}
	assert_gt(pack.validate().size(), 0, "missing fov rejected")
	pack = _valid_pack()
	pack.camera_3d = {"fov": 32.0, "position": Vector3(0, 1, 3), "look_at": Vector3(0, 1, 3), "cull_mask": 2}
	assert_gt(pack.validate().size(), 0, "coincident position/look_at rejected")
	pack = _valid_pack()
	pack.camera_3d = {"fov": 32.0, "position": Vector3(0, 1, 3), "look_at": Vector3.ZERO, "cull_mask": 0}
	assert_gt(pack.validate().size(), 0, "zero cull_mask rejected")
	pack = _valid_pack()
	pack.camera_3d = {}
	assert_gt(pack.validate().size(), 0, "empty camera_3d rejected")


func test_lighting_preset_requires_tonemap_off_and_ranges() -> void:
	var pack := _valid_pack()
	pack.lighting_preset = (pack.lighting_preset as Dictionary).duplicate(true)
	pack.lighting_preset["tonemap"] = "filmic"
	assert_gt(pack.validate().size(), 0, "tonemap must stay linear inside SubViewport")
	pack = _valid_pack()
	pack.lighting_preset = (pack.lighting_preset as Dictionary).duplicate(true)
	pack.lighting_preset["ambient_energy"] = 5.0
	assert_gt(pack.validate().size(), 0)
	pack = _valid_pack()
	pack.lighting_preset = (pack.lighting_preset as Dictionary).duplicate(true)
	pack.lighting_preset["key_tint"] = 1.5
	assert_gt(pack.validate().size(), 0)


func test_token_overrides_must_be_known_prefixed_colors() -> void:
	var pack := _valid_pack()
	pack.theme_token_overrides = {"koharu_accent": Color("#3366CC")}
	assert_eq(pack.validate().size(), 0, "prefixed known token override accepted")
	pack.theme_token_overrides = {"accent": Color("#3366CC")}
	assert_gt(pack.validate().size(), 0, "unprefixed token rejected")
	pack.theme_token_overrides = {"koharu_missing": Color("#3366CC")}
	assert_gt(pack.validate().size(), 0, "unknown token rejected")
	pack.theme_token_overrides = {"koharu_accent": "green"}
	assert_gt(pack.validate().size(), 0, "non-color override rejected")


func test_broken_update_state_map_is_rejected() -> void:
	var pack := _valid_pack()
	pack.update_state_map = {"idle": {"mode": "when_visible", "max_fps": 12}}
	assert_gt(pack.validate().size(), 0)
	pack = _valid_pack()
	pack.update_state_map = {
		"idle": {"mode": "always", "max_fps": 12},
		"react": {"mode": "always", "max_fps": 0},
		"hidden": {"mode": "disabled", "max_fps": 0},
	}
	assert_gt(pack.validate().size(), 0)


func test_placeholder_scene_has_idle_breath_and_blink_animation() -> void:
	var pack := load(BUNDLED_PACK_PATH) as KoharuCharacterPack
	assert_not_null(pack.scene)
	var character := pack.scene.instantiate()
	add_child_autofree(character)
	assert_true(character.has_method("apply_theme"), "placeholder should accept theme tokens")
	var player := character.get_node_or_null("AnimationPlayer") as AnimationPlayer
	assert_not_null(player, "placeholder needs an AnimationPlayer")
	if player == null:
		return
	assert_true(player.has_animation("idle"), "idle animation expected")
	var idle := player.get_animation("idle")
	assert_eq(idle.loop_mode, Animation.LOOP_LINEAR)
	assert_gt(idle.length, 1.0)
	var paths: Array[String] = []
	for i in idle.get_track_count():
		paths.append(str(idle.track_get_path(i)))
	assert_true(paths.has("BodyGroup:scale"), "breathing track expected, got %s" % str(paths))
	assert_true(paths.has("BodyGroup/HeadGroup:position"), "head breathing track expected")
	assert_true(paths.has("BodyGroup/HeadGroup/EyeL:scale"), "left eye blink track expected")
	assert_true(paths.has("BodyGroup/HeadGroup/EyeR:scale"), "right eye blink track expected")
	var eye_track := paths.find("BodyGroup/HeadGroup/EyeL:scale")
	var min_eye_y := 1.0
	for k in idle.track_get_key_count(eye_track):
		var value: Vector3 = idle.track_get_key_value(eye_track, k)
		min_eye_y = minf(min_eye_y, value.y)
	assert_lt(min_eye_y, 0.2, "blink should squash the eyes nearly shut")


func test_placeholder_apply_theme_uses_theme_tokens() -> void:
	var pack := load(BUNDLED_PACK_PATH) as KoharuCharacterPack
	var character := pack.scene.instantiate()
	add_child_autofree(character)
	var override := Color(0.1, 0.2, 0.3)
	var theme := KoharuTheme.derive(Color("#252723"), Color("#699CE8"), {"koharu_char_skin": override})
	character.apply_theme(theme)
	var head := character.find_child("Head", true, false) as MeshInstance3D
	assert_not_null(head)
	var material := head.get_active_material(0) as StandardMaterial3D
	assert_not_null(material)
	assert_eq(material.albedo_color, override, "placeholder material colors come from koharu tokens")


func test_loader_paths_live_under_editor_data_dir() -> void:
	var root := "userdata_root"
	assert_eq(KoharuCharacterPackLoader.local_pack_dir(root), "userdata_root/koharu/character_pack")
	assert_eq(KoharuCharacterPackLoader.local_pack_path(root), "userdata_root/koharu/character_pack/character_pack.tres")


func _project_pack_path() -> String:
	return _tmp_root.path_join("project_pack.tres")


func test_loader_falls_back_to_bundled_when_no_local_pack() -> void:
	var bundled := load(BUNDLED_PACK_PATH) as KoharuCharacterPack
	var resolved := KoharuCharacterPackLoader.resolve(_tmp_root, _project_pack_path())
	assert_not_null(resolved)
	assert_eq(resolved.display_name, bundled.display_name, "missing local pack -> bundled placeholder")


func test_loader_prefers_valid_local_pack() -> void:
	var local_pack := _valid_pack()
	local_pack.display_name = "本地正式模型"
	local_pack.subviewport_size = Vector2i(512, 512)
	local_pack.msaa_level = 4
	var local_path := KoharuCharacterPackLoader.local_pack_path(_tmp_root)
	DirAccess.make_dir_recursive_absolute(local_path.get_base_dir())
	var err := ResourceSaver.save(local_pack, local_path)
	assert_eq(err, OK, "test should be able to write local pack fixture")
	var resolved := KoharuCharacterPackLoader.resolve(_tmp_root, _project_pack_path())
	assert_eq(resolved.display_name, "本地正式模型", "valid local pack takes precedence over bundled")
	assert_eq(resolved.subviewport_size, Vector2i(512, 512))
	assert_eq(resolved.msaa_level, 4)


func test_loader_falls_back_when_local_pack_is_invalid() -> void:
	var local_pack := _valid_pack()
	local_pack.display_name = "坏包"
	local_pack.msaa_level = 3
	var local_path := KoharuCharacterPackLoader.local_pack_path(_tmp_root)
	DirAccess.make_dir_recursive_absolute(local_path.get_base_dir())
	var err := ResourceSaver.save(local_pack, local_path)
	assert_eq(err, OK)
	var bundled := load(BUNDLED_PACK_PATH) as KoharuCharacterPack
	var resolved := KoharuCharacterPackLoader.resolve(_tmp_root, _project_pack_path())
	assert_eq(resolved.display_name, bundled.display_name, "invalid local pack falls back to bundled")
	assert_eq(resolved.validate().size(), 0)


func test_loader_prefers_project_local_pack_over_user_data_dir() -> void:
	var project_pack := _valid_pack()
	project_pack.display_name = "项目内本机包"
	assert_eq(ResourceSaver.save(project_pack, _project_pack_path()), OK)
	var user_pack := _valid_pack()
	user_pack.display_name = "用户目录包"
	var user_path := KoharuCharacterPackLoader.local_pack_path(_tmp_root)
	DirAccess.make_dir_recursive_absolute(user_path.get_base_dir())
	assert_eq(ResourceSaver.save(user_pack, user_path), OK)
	var resolved := KoharuCharacterPackLoader.resolve(_tmp_root, _project_pack_path())
	assert_eq(resolved.display_name, "项目内本机包")


func test_loader_skips_invalid_project_local_pack_and_uses_user_data_dir() -> void:
	var project_pack := _valid_pack()
	project_pack.msaa_level = 3
	assert_eq(ResourceSaver.save(project_pack, _project_pack_path()), OK)
	var user_pack := _valid_pack()
	user_pack.display_name = "用户目录包"
	var user_path := KoharuCharacterPackLoader.local_pack_path(_tmp_root)
	DirAccess.make_dir_recursive_absolute(user_path.get_base_dir())
	assert_eq(ResourceSaver.save(user_pack, user_path), OK)
	var resolved := KoharuCharacterPackLoader.resolve(_tmp_root, _project_pack_path())
	assert_eq(resolved.display_name, "用户目录包")


func test_placeholder_scene_has_react_nudge_animation() -> void:
	var pack := load(BUNDLED_PACK_PATH) as KoharuCharacterPack
	var character := pack.scene.instantiate()
	add_child_autofree(character)
	var player := character.get_node_or_null("AnimationPlayer") as AnimationPlayer
	assert_not_null(player)
	assert_true(player.has_animation("react"), "react nudge clip expected")
	var react := player.get_animation("react")
	assert_almost_eq(react.length, 1.25, 0.01, "react nudge lasts about 1.25s")
	var paths: Array[String] = []
	for i in react.get_track_count():
		paths.append(str(react.track_get_path(i)))
	assert_true(paths.has("BodyGroup:position"), "nudge lifts the body")
	assert_true(paths.has("BodyGroup:rotation_degrees"), "nudge sways the body")
	assert_true(paths.has("BodyGroup/HeadGroup:rotation_degrees"), "nudge tilts the head")
	var pos_track := paths.find("BodyGroup:position")
	assert_gte(pos_track, 0, "react animation must have a BodyGroup:position track")
	if pos_track < 0:
		return
	var peak_y := 0.0
	var last_key: Vector3 = Vector3.ZERO
	for k in react.track_get_key_count(pos_track):
		var value: Vector3 = react.track_get_key_value(pos_track, k)
		peak_y = maxf(peak_y, value.y)
		last_key = value
	assert_gt(peak_y, 0.02, "body actually moves during the nudge")
	assert_almost_eq(last_key.y, 0.0, 0.0001, "nudge ends neutral")
	var idle := player.get_animation("idle")
	var idle_paths: Array[String] = []
	for i in idle.get_track_count():
		idle_paths.append(str(idle.track_get_path(i)))
	for reset_path: String in ["BodyGroup:position", "BodyGroup:rotation_degrees", "BodyGroup/HeadGroup:rotation_degrees"]:
		assert_true(idle_paths.has(reset_path), "idle owns neutral reset track %s" % reset_path)
