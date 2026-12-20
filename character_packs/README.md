# 角色资源包（CharacterPack）

小春的 3D 角色以「角色资源包」形式接入插件。插件只依赖契约字段，不关心模型长什么样。

## 内置占位包

`placeholder/` 是公开仓库自带的轻量占位角色（基础几何体拼出的侧身小人 + `idle` 呼吸/眨眼循环），用于验证渲染链路和当默认替身。**正式模型不进公开仓库。**

## 本地正式包（覆盖内置占位包）

按优先级依次查找，命中合法包即用，否则回退内置占位包：

1. **项目内本机目录**（推荐；在 Godot 导入管线里，可放 `.glb` 等模型；本项目 `.gitignore` 已忽略）：
   ```
   <你的 Godot 工程>/character_packs/koharu/character_pack.tres
   ```
2. **用户数据目录**（不进任何工程仓库；需用 Godot 可直接加载的资源，如 `.tres` / `.tscn` / 已导出的 `.scn`）：
   ```
   <EditorPaths.get_data_dir()>/koharu/character_pack/character_pack.tres
   ```

包文件可以引用同目录下的场景/资源。目录里没有包、或包不符合契约时，插件回退到内置占位包并在日志里提示。

## 契约字段

| 字段 | 说明 |
|---|---|
| `scene` | 角色场景（根节点必须是 `Node3D`）；根脚本可选实现 `apply_theme(theme)` 以跟随编辑器主题 token |
| `subviewport_size` | SubViewport 分辨率（`Vector2i`，建议 256×256 或 512×512） |
| `msaa_level` | MSAA 档位：`2` 或 `4`（SubViewport 不继承根视口抗锯齿） |
| `camera_3d` | 独立相机：`fov`、`position`、`look_at`、`cull_mask`（只渲染角色所在层） |
| `lighting_preset` | 方向光/环境光从主题 `base_color` 低强度派生的参数；`tonemap` 必须为 `linear`（SubViewport 内关闭 tonemap） |
| `theme_token_overrides` | 覆盖任意 `koharu_` 前缀的已知主题 token（值为 `Color`） |
| `update_state_map` | 状态 → 更新模式/帧率预算：`idle` 用 `when_visible` + 10–15fps 低帧、`react` 用 `always`、`hidden` 用 `disabled` |
| `display_scale` | 展示尺寸 = `subviewport_size * display_scale`（缩放只施加在 `TextureRect`，不缩放角色根节点或 `Skeleton3D`） |

可选表现：角色场景里若有 `AnimationPlayer`，优先播放名为 `idle` 的循环动画（没有则取第一个动画）；若还有名为 `react` 的轻动片段（约 1.25 秒，报错第一拍时播放），则第一拍改播 `react` 再回 `idle`，没有 `react` 时直接在 `idle` 上全帧推进；没有任何动画的角色保持静止。

契约校验在 `addons/koharu/core/koharu_character_pack.gd` 的 `validate()`；`placeholder/character_pack.tres` 可直接作为模板复制修改。
