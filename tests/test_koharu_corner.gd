extends GutTest

const KoharuTheme := preload("res://addons/koharu/core/koharu_theme.gd")
const KoharuCorner := preload("res://addons/koharu/ui/koharu_corner.gd")
const BUNDLED_PACK_PATH := "res://character_packs/placeholder/character_pack.tres"
const DARK_BASE := Color("#252723")
const LIGHT_BASE := Color("#EBE8DF")
const EDITOR_ACCENT := Color("#699CE8")

var _pack: KoharuCharacterPack
var _dark: KoharuTheme
var _base: Control


func before_each() -> void:
	_pack = load(BUNDLED_PACK_PATH) as KoharuCharacterPack
	_dark = KoharuTheme.derive(DARK_BASE, EDITOR_ACCENT, _pack.theme_token_overrides)
	_base = Control.new()
	_base.size = Vector2(1280, 720)
	add_child_autofree(_base)


func _mount(pack: KoharuCharacterPack = null, theme: KoharuTheme = null) -> KoharuCorner:
	var corner := KoharuCorner.new()
	_base.add_child(corner)
	corner.setup(pack if pack != null else _pack, theme if theme != null else _dark)
	return corner


func _tick_frames(corner: KoharuCorner, frames: int, delta: float = 1.0 / 60.0) -> void:
	for i in frames:
		corner.tick(delta)


func _idle_player(corner: KoharuCorner) -> AnimationPlayer:
	return corner.get_stage().character.find_child("AnimationPlayer", true, false) as AnimationPlayer


func test_corner_mounts_passthrough_texture_rect_in_bottom_right() -> void:
	var corner := _mount()
	assert_true(corner.visible)
	assert_eq(corner.mouse_filter, Control.MOUSE_FILTER_IGNORE, "character area must pass mouse events through")
	assert_eq(corner.focus_mode, Control.FOCUS_NONE, "corner must never steal keyboard focus")
	assert_eq(corner.expand_mode, TextureRect.EXPAND_IGNORE_SIZE)
	assert_eq(corner.stretch_mode, TextureRect.STRETCH_KEEP_ASPECT_CENTERED)
	assert_almost_eq(corner.anchor_left, 1.0, 0.0001)
	assert_almost_eq(corner.anchor_right, 1.0, 0.0001)
	assert_almost_eq(corner.anchor_top, 1.0, 0.0001)
	assert_almost_eq(corner.anchor_bottom, 1.0, 0.0001)
	assert_almost_eq(corner.offset_right, -KoharuCorner.CORNER_MARGIN, 0.001)
	assert_almost_eq(corner.offset_bottom, -KoharuCorner.CORNER_MARGIN, 0.001)
	var expected_size := Vector2(_pack.subviewport_size) * _pack.display_scale
	assert_eq(corner.size, expected_size, "display size is derived from pack viewport * display_scale")
	assert_eq(corner.get_child_count(), 2, "corner mounts only the character stage and the first-beat note")
	assert_eq(corner.find_children("*", "AcceptDialog", true, false).size(), 0, "no modal dialogs")
	assert_eq(corner.find_children("*", "Window", true, false).size(), 0, "no extra windows")


func test_stage_builds_transparent_own_world_subviewport_from_pack() -> void:
	var corner := _mount()
	var stage := corner.get_stage()
	assert_not_null(stage)
	assert_not_null(corner.texture)
	assert_eq(corner.texture, stage.get_texture(), "TextureRect shows the SubViewport texture")
	assert_true(stage.transparent_bg, "transparent background required")
	assert_true(stage.own_world_3d, "character lives in its own 3D world")
	assert_eq(stage.msaa_3d, Viewport.MSAA_2X, "MSAA must be set on the SubViewport itself")
	assert_eq(stage.scaling_3d_mode, Viewport.SCALING_3D_MODE_BILINEAR, "no FSR scaling on the character viewport")
	assert_true(stage.gui_disable_input, "SubViewport must not receive GUI input")
	assert_false(stage.physics_object_picking)
	assert_eq(stage.size, _pack.subviewport_size)
	assert_eq(stage.render_target_update_mode, SubViewport.UPDATE_WHEN_VISIBLE, "idle starts in when-visible mode")
	assert_not_null(stage.world_environment)
	assert_not_null(stage.camera)
	assert_not_null(stage.key_light)


func test_stage_lighting_and_camera_follow_theme_and_pack_contract() -> void:
	var corner := _mount()
	var stage := corner.get_stage()
	var env := stage.world_environment.environment
	assert_eq(env.background_mode, Environment.BG_CLEAR_COLOR)
	assert_eq(env.ambient_light_source, Environment.AMBIENT_SOURCE_COLOR)
	assert_eq(env.tonemap_mode, Environment.TONE_MAPPER_LINEAR, "tonemap stays off inside the SubViewport")
	assert_almost_eq(env.ambient_light_energy, float(_pack.lighting_preset["ambient_energy"]), 0.0001)
	var expected_ambient := DARK_BASE.lerp(Color.WHITE, float(_pack.lighting_preset["ambient_tint"]))
	assert_eq(env.ambient_light_color, expected_ambient, "ambient color derives from editor base_color")
	assert_almost_eq(stage.key_light.light_energy, float(_pack.lighting_preset["key_energy"]), 0.0001)
	var expected_key := DARK_BASE.lerp(Color.WHITE, float(_pack.lighting_preset["key_tint"]))
	assert_eq(stage.key_light.light_color, expected_key, "key light color derives from editor base_color")
	assert_false(stage.key_light.shadow_enabled, "placeholder idle lighting stays cheap")
	var cam := stage.camera
	assert_true(cam.current)
	assert_almost_eq(cam.fov, float(_pack.camera_3d["fov"]), 0.001)
	assert_eq(cam.cull_mask, int(_pack.camera_3d["cull_mask"]))
	var mask := int(_pack.camera_3d["cull_mask"])
	assert_eq(stage.key_light.layers, mask, "key light must illuminate the character-only layer")
	for node: Node in stage.find_children("*", "GeometryInstance3D", true, false):
		assert_eq((node as GeometryInstance3D).layers, mask, "character geometry is on the camera's character-only layer")


func test_stage_configuration_is_driven_by_pack_fields() -> void:
	var custom: KoharuCharacterPack = _pack.duplicate(true)
	custom.msaa_level = 4
	custom.subviewport_size = Vector2i(512, 512)
	custom.display_scale = 0.25
	var corner := _mount(custom)
	var stage := corner.get_stage()
	assert_eq(stage.msaa_3d, Viewport.MSAA_4X)
	assert_eq(stage.size, Vector2i(512, 512))
	assert_eq(corner.size, Vector2(128, 128), "display size still only scales the TextureRect")


func test_theme_modulate_and_lighting_update_when_editor_theme_changes() -> void:
	var corner := _mount()
	assert_eq(corner.modulate, _dark.character_modulate(), "TextureRect.modulate tunes to the dark editor theme")
	var light_override := Color(0.2, 0.3, 0.4)
	var light := KoharuTheme.derive(LIGHT_BASE, EDITOR_ACCENT, {"koharu_char_skin": light_override})
	corner.apply_theme(light)
	assert_eq(corner.modulate, light.character_modulate())
	var stage := corner.get_stage()
	var expected_key := LIGHT_BASE.lerp(Color.WHITE, float(_pack.lighting_preset["key_tint"]))
	assert_eq(stage.key_light.light_color, expected_key, "lighting follows the new editor theme")
	var head := stage.character.find_child("Head", true, false) as MeshInstance3D
	var material := head.get_active_material(0) as StandardMaterial3D
	assert_eq(material.albedo_color, light_override, "character materials refresh from new theme tokens")


func test_scale_is_applied_to_texture_rect_never_to_skeleton() -> void:
	var root := Node3D.new()
	root.name = "SkeletonPackRoot"
	var skeleton := Skeleton3D.new()
	skeleton.name = "Skeleton3D"
	root.add_child(skeleton)
	skeleton.owner = root
	var packed := PackedScene.new()
	assert_eq(packed.pack(root), OK)
	root.free()
	var custom: KoharuCharacterPack = _pack.duplicate(true)
	custom.scene = packed
	var corner := _mount(custom)
	var found_skeleton := corner.get_stage().find_child("Skeleton3D", true, false) as Skeleton3D
	assert_not_null(found_skeleton)
	assert_eq(found_skeleton.scale, Vector3.ONE, "Skeleton3D must never be scaled")
	var character_root := corner.get_stage().character
	assert_eq(character_root.scale, Vector3.ONE, "character root must not be scaled either")
	assert_eq(corner.size, Vector2(_pack.subviewport_size) * _pack.display_scale, "only the TextureRect is scaled")


func test_idle_advances_animation_on_10_15_fps_clock() -> void:
	var corner := _mount()
	var player := _idle_player(corner)
	assert_not_null(player)
	assert_true(player.has_animation("idle"))
	assert_eq(player.current_animation, "idle", "idle animation should be selected on mount")
	_tick_frames(corner, 4)
	assert_almost_eq(player.current_animation_position, 0.0, 0.001, "no animation step inside the first low-frame interval")
	corner.tick(1.0 / 60.0)
	assert_almost_eq(player.current_animation_position, 1.0 / 12.0, 0.001, "12fps low-frame step at idle")
	_tick_frames(corner, 55)
	assert_almost_eq(player.current_animation_position, 1.0, 0.05, "one second of editor frames yields ~12 low-frame steps")


func test_process_guard_repairs_reset_render_target_update_mode() -> void:
	var corner := _mount()
	var stage := corner.get_stage()
	stage.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	corner.tick(1.0 / 60.0)
	assert_eq(stage.render_target_update_mode, SubViewport.UPDATE_WHEN_VISIBLE, "guard restores idle update mode")
	corner.react()
	assert_eq(stage.render_target_update_mode, SubViewport.UPDATE_ALWAYS)
	stage.render_target_update_mode = SubViewport.UPDATE_WHEN_VISIBLE
	corner.tick(1.0 / 60.0)
	assert_eq(stage.render_target_update_mode, SubViewport.UPDATE_ALWAYS, "guard keeps react mode while reacting")
	corner.set_hidden(true)
	assert_eq(stage.render_target_update_mode, SubViewport.UPDATE_DISABLED)
	stage.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	corner.tick(1.0 / 60.0)
	assert_eq(stage.render_target_update_mode, SubViewport.UPDATE_DISABLED, "guard restores disabled mode when hidden")


func test_react_runs_full_frame_then_returns_to_idle() -> void:
	var corner := _mount()
	var stage := corner.get_stage()
	var player := _idle_player(corner)
	corner.react()
	assert_eq(corner.get_state(), KoharuUpdateStateMachine.STATE_REACT)
	assert_eq(stage.render_target_update_mode, SubViewport.UPDATE_ALWAYS)
	corner.tick(1.0 / 60.0)
	assert_almost_eq(player.current_animation_position, 1.0 / 60.0, 0.002, "react advances every frame")
	_tick_frames(corner, 73)
	assert_eq(corner.get_state(), KoharuUpdateStateMachine.STATE_REACT, "still reacting just before 1.25s")
	_tick_frames(corner, 2)
	assert_eq(corner.get_state(), KoharuUpdateStateMachine.STATE_IDLE, "react ends at ~1.25s")
	assert_eq(stage.render_target_update_mode, SubViewport.UPDATE_WHEN_VISIBLE, "idle low-frame mode resumes")


func test_hidden_stops_rendering_and_animation_until_unhidden() -> void:
	var corner := _mount()
	var stage := corner.get_stage()
	var player := _idle_player(corner)
	_tick_frames(corner, 12)
	var position_before := player.current_animation_position
	assert_gt(position_before, 0.0, "animation advanced before hiding")
	corner.set_hidden(true)
	assert_true(corner.is_hidden())
	assert_false(corner.visible, "hidden corner disappears from editor UI")
	assert_eq(stage.render_target_update_mode, SubViewport.UPDATE_DISABLED)
	_tick_frames(corner, 120)
	assert_almost_eq(player.current_animation_position, position_before, 0.0001, "no animation while hidden")
	corner.set_hidden(false)
	assert_false(corner.is_hidden())
	assert_true(corner.visible)
	assert_eq(stage.render_target_update_mode, SubViewport.UPDATE_WHEN_VISIBLE)
	_tick_frames(corner, 12)
	assert_gt(player.current_animation_position, position_before, "animation resumes after unhide")


func test_unmount_removes_corner_stage_and_render_resources() -> void:
	var corner := _mount()
	var stage := corner.get_stage()
	var character := stage.character
	assert_not_null(character)
	_base.remove_child(corner)
	assert_eq(stage.render_target_update_mode, SubViewport.UPDATE_DISABLED, "leaving the tree stops rendering")
	corner.free()
	assert_false(is_instance_valid(stage), "SubViewport freed with the corner")
	assert_false(is_instance_valid(character), "character scene freed with the corner")
	assert_eq(_base.get_child_count(), 0, "no leftover controls on the editor base control")


func test_first_beat_note_is_hidden_until_presented() -> void:
	var corner := _mount()
	assert_false(corner.is_first_beat_visible(), "no first beat before an error")
	assert_eq(corner.first_beat_text(), "")
	corner.present_first_beat("别急，这个我见过。")
	assert_true(corner.is_first_beat_visible(), "first beat line shows up")
	assert_eq(corner.first_beat_text(), "别急，这个我见过。")
	assert_eq(corner.get_state(), KoharuUpdateStateMachine.STATE_REACT, "first beat also nudges Koharu")
	assert_eq(corner.get_stage().render_target_update_mode, SubViewport.UPDATE_ALWAYS)
	var note := corner.get_node_or_null("KoharuFirstBeatNote") as Control
	assert_not_null(note, "handwriting note control expected")
	assert_eq(note.mouse_filter, Control.MOUSE_FILTER_IGNORE, "note never blocks the editor mouse")
	assert_eq(note.focus_mode, Control.FOCUS_NONE, "note never steals focus")
	assert_lt(note.position.x, 0.0, "note sits to the left of the corner character")
	var label := note.find_child("Text", true, false) as Label
	assert_not_null(label)
	assert_eq(label.text, "别急，这个我见过。")
	assert_eq(label.mouse_filter, Control.MOUSE_FILTER_IGNORE)
	var font := label.get_theme_font("font")
	assert_true(font is SystemFont, "handwriting font is a replaceable system font resource")
	if font is SystemFont:
		var names: PackedStringArray = (font as SystemFont).font_names
		assert_true(names.has("LXGW WenKai"), "prefers LXGW WenKai")
		assert_true(names.has("KaiTi"), "falls back to KaiTi offline")
	assert_eq(label.get_theme_color("font_color"), _dark.color("koharu_ink"))
	var dot := note.find_child("Dot", true, false) as Panel
	assert_not_null(dot)
	var dot_style := dot.get_theme_stylebox("panel") as StyleBoxFlat
	assert_not_null(dot_style)
	assert_eq(dot_style.bg_color, _dark.color("koharu_accent"), "accent tick dot uses the shared accent token")
	_tick_frames(corner, 80)
	assert_eq(corner.get_state(), KoharuUpdateStateMachine.STATE_IDLE, "nudge ends after ~1.25s")
	assert_true(corner.is_first_beat_visible(), "the first-beat line stays visible after the nudge")


func test_first_beat_note_follows_theme_and_hidden_setting() -> void:
	var corner := _mount()
	corner.present_first_beat("别急，这个我见过。")
	var note := corner.get_node("KoharuFirstBeatNote") as Control
	var label := note.find_child("Text", true, false) as Label
	var dot := note.find_child("Dot", true, false) as Panel
	var light := KoharuTheme.derive(LIGHT_BASE, EDITOR_ACCENT, {
		"koharu_ink": Color(0.2, 0.2, 0.2),
		"koharu_accent": Color(0.3, 0.5, 0.3),
	})
	corner.apply_theme(light)
	assert_eq(label.get_theme_color("font_color"), Color(0.2, 0.2, 0.2), "ink token follows editor theme")
	assert_eq((dot.get_theme_stylebox("panel") as StyleBoxFlat).bg_color, Color(0.3, 0.5, 0.3), "accent follows theme")
	corner.set_hidden(true)
	assert_false(corner.is_first_beat_visible(), "hidden corner shows no first-beat line")
	corner.set_hidden(false)
	assert_true(corner.is_first_beat_visible(), "unhiding brings the active first-beat line back")
	assert_eq(corner.first_beat_text(), "别急，这个我见过。")
	var quiet_corner := _mount()
	quiet_corner.set_hidden(true)
	quiet_corner.present_first_beat("别急，这个我见过。")
	assert_false(quiet_corner.is_first_beat_visible(), "hidden corner stays quiet even when presented")
	assert_eq(quiet_corner.get_state(), KoharuUpdateStateMachine.STATE_HIDDEN, "hidden corner does not start a nudge")
	quiet_corner.set_hidden(false)
	assert_false(quiet_corner.is_first_beat_visible(), "presentation while hidden is dropped, not replayed later")


func test_corner_message_api_shows_and_clears_without_reacting() -> void:
	var corner := _mount()
	corner.set_corner_message("我在这儿，需要再叫我。")
	assert_true(corner.is_first_beat_visible())
	assert_eq(corner.first_beat_text(), "我在这儿，需要再叫我。")
	assert_eq(corner.get_state(), KoharuUpdateStateMachine.STATE_IDLE, "collapsed message must not nudge")
	assert_eq(corner.get_stage().render_target_update_mode, SubViewport.UPDATE_WHEN_VISIBLE)
	corner.clear_corner_message()
	assert_false(corner.is_first_beat_visible())
	corner.set_hidden(true)
	corner.set_corner_message("我在这儿，需要再叫我。")
	assert_false(corner.is_first_beat_visible(), "hidden corner keeps messages hidden")
	corner.set_hidden(false)
	assert_true(corner.is_first_beat_visible())


func test_first_beat_font_names_can_be_replaced() -> void:
	var corner := KoharuCorner.new()
	_base.add_child(corner)
	corner.setup(_pack, _dark, PackedStringArray(["My Hand Font", "KaiTi"]))
	corner.present_first_beat("别急，这个我见过。")
	var label := corner.get_node("KoharuFirstBeatNote").find_child("Text", true, false) as Label
	var font := label.get_theme_font("font") as SystemFont
	assert_not_null(font)
	assert_true(font.font_names.has("My Hand Font"), "content data can replace the handwriting font list")


func test_character_without_react_clip_keeps_idle_animation_running_continuously() -> void:
	var root := Node3D.new()
	root.name = "NoReactRoot"
	var player := AnimationPlayer.new()
	player.name = "AnimationPlayer"
	player.root_node = NodePath("..")
	var library := AnimationLibrary.new()
	var idle := Animation.new()
	idle.length = 10.0
	idle.loop_mode = Animation.LOOP_LINEAR
	library.add_animation(&"idle", idle)
	player.add_animation_library(&"", library)
	root.add_child(player)
	player.owner = root
	var packed := PackedScene.new()
	assert_eq(packed.pack(root), OK)
	root.free()
	var custom: KoharuCharacterPack = _pack.duplicate(true)
	custom.scene = packed
	var corner := _mount(custom)
	var anim_player := corner.get_stage().character.find_child("AnimationPlayer", true, false) as AnimationPlayer
	_tick_frames(corner, 60)
	var before := anim_player.current_animation_position
	assert_almost_eq(before, 1.0, 0.06, "idle advanced about one second")
	corner.react()
	corner.tick(0.2)
	assert_eq(corner.get_state(), KoharuUpdateStateMachine.STATE_REACT)
	assert_eq(anim_player.current_animation, "idle", "no react clip: keep idle selected")
	assert_almost_eq(anim_player.current_animation_position, before + 0.2, 0.06, "react continues idle seamlessly without resetting")
	corner.tick(1.1)
	assert_eq(corner.get_state(), KoharuUpdateStateMachine.STATE_IDLE)
	assert_almost_eq(anim_player.current_animation_position, before + 1.3, 0.08, "no jump back when react ends")


func test_react_plays_nudge_animation_then_returns_to_idle_pose() -> void:
	var corner := _mount()
	var player := _idle_player(corner)
	assert_not_null(player)
	assert_true(player.has_animation("react"), "placeholder ships a react nudge clip")
	var body_group := corner.get_stage().character.find_child("BodyGroup", true, false) as Node3D
	var head_group := body_group.find_child("HeadGroup", true, false) as Node3D
	corner.react()
	assert_eq(player.current_animation, "react", "react switches to the nudge clip")
	corner.tick(0.2)
	assert_gt(body_group.position.y, 0.01, "nudge lifts the body slightly")
	assert_ne(body_group.rotation_degrees.z, 0.0, "nudge sways the body")
	assert_almost_eq(player.current_animation_position, 0.2, 0.01)
	corner.tick(1.1)
	assert_eq(corner.get_state(), KoharuUpdateStateMachine.STATE_IDLE, "react ends after 1.25s")
	assert_eq(player.current_animation, "idle", "returns to the idle loop")
	assert_almost_eq(body_group.position.y, 0.0, 0.001, "idle pose resets the nudge offset")
	assert_almost_eq(body_group.rotation_degrees.z, 0.0, 0.001)
	assert_almost_eq(head_group.rotation_degrees.z, 0.0, 0.001)
	assert_eq(corner.get_stage().render_target_update_mode, SubViewport.UPDATE_WHEN_VISIBLE)


func test_hiding_mid_react_clears_nudge_pose_and_stops_rendering() -> void:
	var corner := _mount()
	var player := _idle_player(corner)
	var body_group := corner.get_stage().character.find_child("BodyGroup", true, false) as Node3D
	corner.react()
	corner.tick(0.2)
	assert_gt(body_group.position.y, 0.01)
	corner.set_hidden(true)
	corner.tick(1.0 / 60.0)
	assert_eq(player.current_animation, "idle")
	assert_almost_eq(body_group.position.y, 0.0, 0.001, "hiding mid-nudge returns to neutral pose")
	assert_eq(corner.get_stage().render_target_update_mode, SubViewport.UPDATE_DISABLED)


func test_new_error_marker_shows_without_reacting_and_clears_cleanly() -> void:
	var corner := _mount()
	corner.show_new_error_marker("有新报错")
	assert_true(corner.is_new_error_marker_visible())
	assert_true(corner.is_first_beat_visible())
	assert_eq(corner.first_beat_text(), "有新报错")
	assert_eq(corner.get_state(), KoharuUpdateStateMachine.STATE_IDLE, "marker must not nudge")
	corner.clear_new_error_marker()
	assert_false(corner.is_new_error_marker_visible())
	assert_false(corner.is_first_beat_visible())
	corner.show_new_error_marker("有新报错")
	corner.set_corner_message("我在这儿，需要再叫我。")
	assert_false(corner.is_new_error_marker_visible(), "a normal corner message replaces the marker")
	assert_eq(corner.first_beat_text(), "我在这儿，需要再叫我。")
	corner.show_new_error_marker("有新报错")
	corner.present_first_beat("别急，这个我见过。")
	assert_false(corner.is_new_error_marker_visible(), "first beat replaces the marker")
	assert_eq(corner.first_beat_text(), "别急，这个我见过。")
	corner.show_new_error_marker("有新报错")
	corner.clear_corner_message()
	assert_false(corner.is_new_error_marker_visible(), "clearing the corner message also clears the marker")
	assert_false(corner.is_first_beat_visible())


func test_new_error_marker_is_dropped_while_hidden_and_never_replayed_later() -> void:
	var corner := _mount()
	corner.set_hidden(true)
	corner.show_new_error_marker("有新报错")
	assert_false(corner.is_new_error_marker_visible(), "hidden corner shows no marker")
	corner.set_hidden(false)
	assert_false(corner.is_new_error_marker_visible(), "marker presented while hidden is dropped, not replayed later")


func test_ui_scale_grows_character_and_first_beat_note_together() -> void:
	var base := _mount()
	var base_size := base.size
	assert_eq(base_size, Vector2(_pack.subviewport_size) * _pack.display_scale)
	base.present_first_beat("别急，这个我见过。")
	var base_note := base.get_node("KoharuFirstBeatNote") as Control
	var base_label := base_note.find_child("Text", true, false) as Label
	assert_eq(base_label.get_theme_font_size("font_size"), KoharuCorner.FIRST_BEAT_FONT_SIZE)
	var scaled := KoharuCorner.new()
	_base.add_child(scaled)
	scaled.setup(_pack, _dark, PackedStringArray(), 1.5)
	assert_eq(scaled.size, base_size * 1.5, "character display size grows with ui scale")
	scaled.present_first_beat("别急，这个我见过。")
	var scaled_note := scaled.get_node("KoharuFirstBeatNote") as Control
	var scaled_label := scaled_note.find_child("Text", true, false) as Label
	var scaled_dot := scaled_note.find_child("Dot", true, false) as Panel
	assert_eq(scaled_label.get_theme_font_size("font_size"), int(round(float(KoharuCorner.FIRST_BEAT_FONT_SIZE) * 1.5)))
	assert_almost_eq(scaled_dot.custom_minimum_size.x, KoharuCorner.FIRST_BEAT_DOT_SIZE * 1.5, 0.001)
	assert_gt(scaled_note.size.x, base_note.size.x, "note grows with the character")
	scaled.set_ui_scale(2.0)
	assert_eq(scaled.size, base_size * 2.0, "runtime scale updates the character size")
	assert_eq(scaled_label.get_theme_font_size("font_size"), KoharuCorner.FIRST_BEAT_FONT_SIZE * 2)
	assert_true(scaled.is_first_beat_visible(), "scaling keeps the note visible")
