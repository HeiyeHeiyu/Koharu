# 03 · 视觉与渲染

> 来源：`Koharu 小春项目启始文档/2界面.md`（§一 色彩管理、§二 3D 角色渲染、§三 交汇、§四 已知坑、§五 开工建议）、`3图示.md`（颜色与 3D 角色片段）、`0项目脉络.md`（§7 前端放在哪里、§8 主题相关）。
> 状态图例与口径见 [README.md](README.md)。肉摇 / 配音 / 口型见 [05](05-presence-jiggle-voice.md)；图示模板与节拍见 [04](04-diagram-beats-and-memory.md)。

## 1. 色彩管理：三色分层

| 设定 | 状态 | 落点 / 说明 |
| --- | --- | --- |
| 「五颜六色好看但花哨」的解法不是砍掉颜色，而是给颜色分工；颜色从编辑器主题派生，不硬编码一套固定色值 | 已定 | spec #1（三色分层；token 从编辑器主题派生；禁止在绘制代码里硬编码颜色） |
| 中性色约 70%：线框、箭头、手写短注、便签背景负责结构，不参与语义 | 已定 | spec #1（三色分层：中性 70% 承担结构） |
| 手写体不用纯黑纯白：深色主题用暖灰（`#E8E4DC` 附近）、浅色主题用深灰（`#2E2E2E` 附近）；线框用比背景亮/暗 10%–15% 的中性灰 | 已定 | 结构分工与「墨色走 token」已定（spec #1）；具体色值由 token 从 `base_color` 做明度偏移得到（见下） |
| 语义色约 20%：只给有明确类别的东西（错误、警告、提示、成功、步骤序号）；只在元素有明确类别时出现，不是装饰 | 已定 | spec #1（语义 20% 标类别；token `error` / `warn` / `info`） |
| 语义色低饱和、中等亮度；不用纯红 `#FF0000`（用偏暖的砖红或珊瑚），不用纯蓝（用灰蓝） | 已定 | 原则（spec #1 三色分层 / 原型 token）；具体饱和度与亮度数值如下行 |
| 语义色数值起点：深色主题饱和度压到 40%–55%、亮度 65%–75%；浅色主题饱和度类似、亮度 35%–45% | 探索记录 | 实现指引，未进 spec / ADR 的具体数值 |
| 强调色约 10%：**一个**贯穿始终的角色主题色，只用于当前节拍的焦点、角色的小标记、记忆锚点的书签；一张图里出现不超过 2–3 处 | 已定 | spec #1（强调色春芽绿 `#8FBF7F`、浅色 `#6E9E62`；当前拍强调色焦点）；票 #7（春芽绿记忆书签） |
| 强调色候选「比如暖橙或青绿」（`3图示.md`） | 已被取代 | → spec #1。旧：泛泛的「暖橙或青绿」→ 新：春芽绿 `#8FBF7F`（浅色主题 `#6E9E62`）；樱粉 `#E8A0A8` 只用于小春发带、便签折角、腮红 |
| 硬规则：一张图最多 3 种语义色 + 1 强调色 | 已定 | 设计规则；spec #1（三色分层）与原型（三档主题 token）沿用 |
| 硬规则：颜色不单独承载信息（错误红要配图标或文字，这是无障碍的底线） | 已定 | spec #1（User Story 22：颜色不单独承载信息） |
| 硬规则：半透明和描边做层次，不是加更多颜色——便签背景 85% 不透明、线框 1.5px、阴影偏移 2px | 已被取代 | → spec #1。旧：便签背景 **85%** 不透明 → 新：便签纸底 **88%** 不透明；线框 1.5px、阴影偏移 2px 沿用 |
| 硬规则：手写字的「墨色」随节拍变——当前节拍全亮、已读过的节拍降到 60% 透明度、未读的淡入 | 已被取代 | → spec #1 / 票 #4。旧：当前拍中性色全亮、已读 **60%**、未读淡入 → 新：当前拍**强调色焦点**、已读拍 **0.55** 透明度、未读**隐藏** |

## 2. 主题 token：从编辑器主题派生

| 设定 | 状态 | 落点 / 说明 |
| --- | --- | --- |
| 颜色从编辑器主题派生、随深浅主题自动切换，而不是硬编码；任何 `Color("#...")` 写死在绘制代码里都会在用户切换主题时失效 | 已定 | spec #1（token 从 `EditorSettings` 的 `interface/theme/base_color` 与 `accent_color` 派生或按明度切换深浅两套值；禁止硬编码）；票 #2 验收 |
| 早期取色路径：用 `EditorInterface.get_editor_theme()` 取基础色做色相偏移（`0项目脉络.md` §7、`3图示.md`） | 已被取代 | → `2界面.md` §1.2 / spec #1。旧：直接取 `get_editor_theme()` 的某个色值 → 新：读 `EditorSettings` 的 `interface/theme/base_color` 与 `accent_color` 派生 token（「更稳妥的做法是从基础色派生，而不是直接复制某个具体颜色的色值」） |
| 启动时读 `base_color` 的明度，决定当前深色还是浅色主题 | 已定 | spec #1（按明度切换深/浅两套值） |
| 中性色从 `base_color` 做明度偏移，不复制它的色相 | 已定 | 派生原则；spec #1（token `ink` / `line` / `surface`） |
| 语义色在深/浅主题下用两套预定义 token，按主题明度切换 | 已定 | spec #1（token `error` / `warn` / `info`） |
| 强调色优先取 `accent_color` 的色相，降低饱和度和亮度后作为角色主题色 | 已被取代 | → spec #1。旧：从 `accent_color` 派生角色主题色 → 新：强调色定为春芽绿 `#8FBF7F`（浅色 `#6E9E62`） |
| 另两个可参考的 `EditorSettings` 键：`interface/theme/contrast`、`interface/theme/icon_and_font_color` | 探索记录 | `2界面.md` §1.2 提及的参考；spec #1 只点名 `base_color` 与 `accent_color` |
| 主题 token 列表：`--mentor-ink`、`--mentor-line`、`--mentor-surface`、`--mentor-error`、`--mentor-warn`、`--mentor-info`、`--mentor-accent`（CSS 式，可放 `CharacterPack` 或插件设置里覆盖） | 已被取代 | → spec #1 / GLOSSARY。旧：`--mentor-*` 前缀 → 新：token 统一 **`koharu` 前缀**（`ink` / `line` / `surface` / `error` / `warn` / `info` / `accent`）；_Avoid_: mentor |
| token 可被角色资源包覆盖（`theme_token_overrides`） | 已定 | spec #1（`CharacterPack` 契约含 `theme_token_overrides`）；票 #2 |
| 图示的强调色与角色的主题色是同一个 token（「一个配色系统里的两种表达」） | 已定 | spec #1（强调色春芽绿贯穿当前拍焦点、角色小标记、记忆书签；原型同一 accent token） |
| 角色不参与图示的颜色层级：角色自己的材质颜色不进入图示的语义色体系，图示一张图最多 3 语义色 + 1 强调色的配额与角色分开算 | 已定 | 设计规则；spec #1（樱粉只用于发带、便签折角、腮红，不铺面积）；原型 |
| 开工建议里的 `MentorTheme.gd` | 已被取代 | → GLOSSARY / spec #1。旧：`MentorTheme.gd` → 新：命名统一 `koharu`；主题 token 层落地归票 #2（验收：token 统一 `koharu` 前缀） |

## 3. 手写感与字的出现方式

| 设定 | 状态 | 落点 / 说明 |
| --- | --- | --- |
| 图示不是插画、不是动画短片；「一笔一画」逐笔路径动画不是必须的，第一版不做（留到以后，且应预计算缓存或离线生成序列帧） | 已定 | spec #1（GDScript 自绘 + 手写体）；ADR 0007（用 GDScript 自绘重写，不照搬原型 HTML） |
| 手写感首选：静态手写字体 + 逐行「擦除出现」（遮罩从左到右擦一下）；次选逐字/按词落笔；重点词才用预渲染笔迹 | 已定 | 方向（手写体默认 LXGW WenKai、离线退 `KaiTi`、可替换：spec #1）；各效果的具体实现手法归票 #4–#6 |
| 逐字太快像打字机、太慢像卡顿，建议按词或按短句落，而不是按单字 | 探索记录 | 实现指引，未进 spec |
| 手写字体可替换：做成资源包，用户能换自己的字体，甚至换成印刷体 | 已定 | spec #1（手写体可替换）；票 #2 验收 |

## 4. 3D 角色渲染：SubViewport + 透明背景 + 主题融合

| 设定 | 状态 | 落点 / 说明 |
| --- | --- | --- |
| 角色形态：3D 角色以 `SubViewport` 渲染、`TextureRect`（或 `SubViewportContainer`）显示，挂在 `EditorInterface.get_base_control()` 的角落；角色不进入用户场景树、不污染项目 | 已定 | ADR 0005 / spec #1；票 #2 |
| `transparent_bg = true` | 已定 | ADR 0005 / spec #1；票 #2 |
| `own_world_3d = true`（独立 3D 世界，不受用户项目光照/环境/相机影响） | 已定 | ADR 0005 / spec #1；票 #2 |
| `msaa_3d` 必须单独设（SubViewport 不继承根视口抗锯齿），2× 或 4× 足够 | 已定 | spec #1（MSAA 2×/4×）；票 #2 |
| `scaling_3d_mode` 保持默认，不启用 FSR（`transparent_bg` 在 FSR 缩放下会失效） | 已定 | spec #1（不启用 FSR）；票 #2 |
| 鼠标穿透：`TextureRect.mouse_filter = MOUSE_FILTER_IGNORE`；用了 `SubViewportContainer` 也不吃鼠标事件 | 已定 | spec #1（鼠标穿透、不抢焦点）；票 #2 |
| 光照：`DirectionalLight3D` + `WorldEnvironment`（环境光颜色模式，能量 0.2–0.3）；方向光颜色从 `base_color` 做低强度色相偏移，让角色边缘带编辑器 UI 色温；环境光近白、能量 0.25 可作起点 | 已定 | 方向：spec #1（方向光与环境光从主题 `base_color` 低强度派生）；具体能量数值属实现起点（票 #2） |
| SubViewport 内关闭 tonemap（避免双重调色），最终合成只在编辑器主视口发生 | 已定 | spec #1（SubViewport 内关闭 tonemap）；票 #2 |
| `TextureRect.modulate` 做主题微调（深色过亮/浅色过暗时整体调明度，不改材质或灯光） | 已定 | spec #1（`TextureRect.modulate` 做主题微调）；票 #2 |
| 缩放只施加在 `TextureRect` 或 `SubViewportContainer`，不缩放角色根节点或 `Skeleton3D` | 已定 | spec #1（已知坑）；票 #2 验收 |
| 更新频率分级状态机（idle：`UPDATE_WHEN_VISIBLE` + 10–15fps 低帧；轻动 pointing/reacting：`UPDATE_ALWAYS`，动作结束回 idle；隐藏/折叠：`UPDATE_DISABLED`） | 已定 | spec #1（显式设置状态机 + `_process` 兜底）；票 #2 |
| speaking（配音播放中）：`UPDATE_ALWAYS` 或按需 `UPDATE_ONCE` | 已定 | #20 决议：v4 表现力包进预生成配音包与振幅驱动口型；`UPDATE_ALWAYS` / `UPDATE_ONCE` 取哪种属 v4 实现细节；v1–v3 静音、无口型（ADR 0005） |
| 已知陷阱：`render_target_update_mode` 在 4.3/4.4 某些情况会被重置为 `UPDATE_ALWAYS`；不信任 Inspector 里的值，代码显式设置并在 `_process` 兜底 | 已定 | spec #1（已知坑）；票 #2 验收 |
| 肉摇与低帧耦合：idle 低帧晃动幅度偏大，可当作「呼吸感」接受；不要为了肉摇把 idle 设成 `UPDATE_ALWAYS` | 已定 | #20 决议：v4 表现力包进 SpringBone 肉摇，idle 低帧手感差异接受、不做固定步长解耦；v1–v3 无肉摇（ADR 0005）；见 [05](05-presence-jiggle-voice.md) |
| 角色资源包 `CharacterPack` 的渲染字段：`subviewport_size`（建议 256×256 或 512×512）、`msaa_level`（2×/4×）、`camera_3d`（独立相机、`current = true`、`cull_mask` 只渲染角色层）、`lighting_preset`、`theme_token_overrides`、`update_state_map` | 已定 | spec #1（契约字段沿用）；票 #2 验收 |

## 5. 色彩与渲染的交汇

| 设定 | 状态 | 落点 / 说明 |
| --- | --- | --- |
| 角色区域不遮挡图示锚点：「图示贴着被讲的东西」优先于「角色一直在角落里」 | 已定 | 优先级原则：spec #1（图示贴着报错行、不遮住被讲区域）；票 #4 |
| 冲突时角色可以临时降低不透明度或小幅偏移 | 探索记录 | `2界面.md` §三给出的实现手段；spec 未规定具体做法 |
| 深色主题下角色边缘可有一圈主题色描边，避免「贴图感」 | 探索记录 | `3图示.md` 的光照融合建议；spec #1 只定方向光/环境光从 `base_color` 低强度派生 |
| `TextureRect` 用 `expand_mode` + 合适缩放；角色可离屏高分辨率渲染再缩小，抗锯齿更好 | 探索记录 | `3图示.md` 的实现建议；spec #1 只定 `subviewport_size`（256×256 或 512×512）与 MSAA 2×/4× |

## 6. 已知坑与应对清单（`2界面.md` §四）

| 坑 | 状态 | 落点 / 说明 |
| --- | --- | --- |
| 坑 1：`transparent_bg` 在某些缩放下失效（FSR 是已知触发条件） | 已定 | spec #1（Further Notes：`transparent_bg` 在 FSR 缩放下失效） |
| 坑 2：`render_target_update_mode` 被重置 | 已定 | spec #1（显式设置 + `_process` 兜底） |
| 坑 3：SubViewport 不继承抗锯齿 | 已定 | spec #1（`msaa_3d` 单独设） |
| 坑 4：tonemap 双重应用 | 已定 | spec #1（SubViewport 内关闭 tonemap） |
| 坑 5：角色 `Skeleton3D` 被缩放 | 已定 | spec #1（不要缩放 `Skeleton3D`） |
| 坑 6：颜色硬编码 | 已定 | spec #1（颜色不硬编码，走 token） |

## 7. 前端形态与绘制（`0项目脉络.md` §7 中与视觉相关的部分）

| 设定 | 状态 | 落点 / 说明 |
| --- | --- | --- |
| 核心前端在 Godot 插件内部，用 GDScript + Godot 原生 `Control` | 已定 | spec #1（插件薄前端：GDScript；不依赖 C#/mono） |
| 覆盖层/标记：用 `_forward_canvas_draw_over_viewport` / `_forward_3d_draw_over_viewport` 画选区高亮、呼吸点、边线、错误标记 | 已被取代 | → 调研 #11 §8（`research/selection-anchor-apis`，`docs/research/selection-anchor-apis.md` §8）。旧：`_forward_canvas_draw_over_viewport` / `_forward_3d_draw_over_viewport` → 新：非 force 钩子只在 `_handles()` 命中被编辑对象期间触发；通用覆盖层要 `set_force_draw_over_forwarding_enabled()` + `_forward_canvas_force_draw_over_viewport` / `_forward_3d_force_draw_over_viewport` + `update_overlays()`；v2 疑问模式另用临时全窗口透明 overlay Control（#14） |
| 角落同学/卡片：自定义 `Control` 挂 `EditorInterface.get_base_control()`，定位角落/侧边，监听 `size_changed` 或在 `_process` 重算位置 | 已定 | 角色宿主挂 `base_control` 角落：ADR 0005 / spec #1；具体布局重算方式属实现细节（票 #2） |
| 卡片/气泡：非模态 `PanelContainer` + `VBoxContainer` 自绘或 `PopupPanel`；**不用 `AcceptDialog` 等模态弹窗** | 已定 | 禁模态：spec #1（User Story 3）；票 #4 验收（禁止模态弹窗、不抢焦点、不阻塞输入） |
| 图示：`Control` 自绘 + `Tween` / `AnimationPlayer` | 已定 | spec #1（自绘图示层 `Control` 自绘 + `Tween`）；ADR 0007（GDScript 自绘重写）；票 #4 |
| 动画：`VideoStreamPlayer` 播预渲染循环动画 | 已被取代 | → #20 决议 / [05 §2](05-presence-jiggle-voice.md)。旧：用 `VideoStreamPlayer` 播预渲染循环动画 → 新：v4 动作库走 2–4 帧循环（`Tween` / `AnimationPlayer` 片段）+ SubViewport 实时肉摇 / 口型；`VideoStreamPlayer` 路线未见采用（v1–v3 无这些表现力：ADR 0005） |
| 配音：`AudioStreamPlayer` 播配音；无音频设备时降级为静默文字 | 已定 | #20 决议：v4 表现力包进预生成配音 OGG 音频包（`voice_manifest`；无音频设备自动静默降级；整包可替换、可静音）；v1–v3 全程静音（ADR 0005） |
| `RichTextLabel`（BBCode）做说明文字/富文本足够 | 探索记录 | 技术选项，未见票引用 |
| 不嵌 WebView，不引 React/Vue 等 Web 前端栈；不做独立桌面窗口作为主前端 | 已定 | 地图 #10（Out of scope：WebView 主前端、独立桌面窗口主前端） |
| 独立窗口最多用于用户主动触发的「展开大图示 / 长动画」 | 已被取代 | → 地图 #10（Out of scope：独立桌面窗口主前端）/ spec #1（Out of Scope）/ spec #21（Out of Scope）。旧：独立窗口最多用于用户主动触发的「展开大图示 / 长动画」→ 新：不采纳为 v1/v2 的主前端（out of scope）；例外留待以后（无票落点） |

## 8. 开工建议（`2界面.md` §五）

| 建议顺序 | 状态 | 落点 / 说明 |
| --- | --- | --- |
| 1 先做主题 token 层 → 2 SubViewport 透明竖切 → 3 加 `CharacterPack` 渲染字段 → 4 接状态机 → 5 调主题融合 | 探索记录 | 执行顺序建议；v1 已拆票落地：主题 token、角色宿主与状态机归票 #2，图示绘制归票 #4–#6 |
