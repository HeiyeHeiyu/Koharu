@tool
class_name KoharuPlaceholder
extends Node3D

## 公开仓库内置的轻量 3D 占位角色「小春」。
##
## 由基础几何体拼出的侧身待机小人 + `AnimationPlayer` 的 `idle` 循环
## （呼吸起伏 + 两次眨眼）。场景里的材质只保留白底与 `resource_name` 映射，
## 颜色全部在运行时由 [method apply_theme] 从主题 token 写入（不重复存色值）。

const _MATERIAL_TOKENS := {
	&"KoharuSkin": KoharuTheme.TOKEN_CHAR_SKIN,
	&"KoharuHair": KoharuTheme.TOKEN_CHAR_HAIR,
	&"KoharuHairShade": KoharuTheme.TOKEN_CHAR_HAIR_SHADE,
	&"KoharuCloth": KoharuTheme.TOKEN_CHAR_CLOTH,
	&"KoharuClothShade": KoharuTheme.TOKEN_CHAR_CLOTH_SHADE,
	&"KoharuPad": KoharuTheme.TOKEN_CHAR_PAD,
	&"KoharuInk": KoharuTheme.TOKEN_CHAR_LINE,
	&"KoharuSakura": KoharuTheme.TOKEN_SAKURA,
	&"KoharuBlush": KoharuTheme.TOKEN_SAKURA,
}

const _MATERIAL_ALPHAS := {
	&"KoharuBlush": 0.55,
}

const IDLE_ANIMATION := &"idle"


func apply_theme(theme: KoharuTheme) -> void:
	if theme == null:
		return
	var seen := {}
	for node: Node in find_children("*", "MeshInstance3D", true, false):
		var mesh_instance := node as MeshInstance3D
		var material := mesh_instance.get_active_material(0) as StandardMaterial3D
		if material == null:
			continue
		var id := material.get_instance_id()
		if seen.has(id):
			continue
		seen[id] = true
		var material_name := StringName(material.resource_name)
		var token: String = _MATERIAL_TOKENS.get(material_name, "")
		if token.is_empty():
			continue
		var color := theme.color(token)
		color.a = _MATERIAL_ALPHAS.get(material_name, color.a)
		material.albedo_color = color
