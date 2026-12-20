# 05 · 角色表现力：肉摇、配音、口型、动作库

> 来源：`Koharu 小春项目启始文档/4肉摇.md`（整篇）、`3图示.md`（配音、角色小动画、肉摇与口型片段）、`1Koharu 小春.md`（动作库、配音）、`2界面.md`（speaking 状态与更新模式）。
> 状态图例与口径见 [README.md](README.md)。角色渲染宿主与更新状态机见 [03](03-visual-and-rendering.md)；角色人设与文案见 [02](02-character-and-copy.md)。

**总口径**：v1–v3 全程静音、不含肉摇与口型（ADR 0005；spec #1 Out of Scope），v1 只做 3D SubViewport 待机（idle 呼吸/眨眼）。**#20 决议（声音与角色表现力的交付顺序）**：阶段归属 **v4 = 表现力包、v5 = 工作模式**；v4 四件全进——动作库（2–4 帧循环）+ SpringBone 肉摇（`JiggleConfig` / 碰撞体）+ 振幅驱动口型 + 预生成配音 OGG 音频包（含静默降级），票内实现顺序建议 动作库 → 配音包 → 口型 → 肉摇。配音随 `CharacterPack` 语音包 + `voice_manifest`（`id → 文件 / 文案 / 时长 / 来源与许可`），节拍按 `text_id` 查表，整包可替换、可静音；默认包不内置受限音色。配音路线口径：预生成音频缓存为主 + 本地 TTS 可选（xiaoxiao-tts 类作可选用户自配音源，不随包分发）+ 无音频设备静默降级（地图 #10 Notes，charting；#20 决议）。

## 1. 总原则

| 设定 | 状态 | 落点 / 说明 |
| --- | --- | --- |
| 「美少女在场」是产品情感核心；3D 角色早验早安心 | 已定 | ADR 0005（v1 即上 3D `SubViewport` 待机） |
| 克制的是出场频率，不是陪伴质量 | 已定 | 原则（GLOSSARY「出场预算」/ ADR 0005） |
| 角色是陪伴不是表演：默认姿态侧身安静，只在报错、节拍推进、用户主动交互时做动作；不正面盯着、不频繁切动作、不自动播长动画 | 已定 | ADR 0005 / spec #1 / GLOSSARY「可忽略的在场」 |
| v1 不含肉摇、口型、配音；SpringBone 肉摇、振幅驱动口型、配音延后到 v1.1 | 已定 | ADR 0005 / spec #1（Out of Scope）；#20 决议：阶段归属 v4 = 表现力包（四件全进）、v5 = 工作模式，v1–v3 全程静音；阶段顺序 v1 → v2 → v3 → v4 → v5（地图 #10 Notes） |
| 每个 SubViewport 都是一次完整的额外渲染，表现力必须受更新频率分级约束 | 已定 | spec #1（idle 低帧状态机；ADR 0005）；见 [03 §4](03-visual-and-rendering.md) |

## 2. 动作库

| 设定 | 状态 | 落点 / 说明 |
| --- | --- | --- |
| 角色小动画用几帧循环，不做骨骼动画：每个动作 2–4 帧的 `Tween` 或 `AnimationPlayer` 片段 | 已定 | #20 决议：v4 表现力包动作库（2–4 帧循环：侧身写字 / 点头 / 指向 / 歪头 / 眨眼 / 呼吸）；v1 只做 idle 呼吸/眨眼（ADR 0005 / 票 #2） |
| 动作列表（原始）：呼吸、眨眼、轻点头、指向、思考时歪头、侧身写字 | 已定 | #20 决议：v4 动作库含这些动作（2–4 帧循环）；呼吸、眨眼已在 v1 落地（ADR 0005 / 票 #2） |
| 动作系统用 `AnimationPlayer` / `AnimationTree` 做状态机 | 探索记录 | 技术方案草稿：#20 决议只定 v4 动作库为 2–4 帧循环，未指定用 `AnimationPlayer` / `AnimationTree` 还是 `Tween`；v1 的 idle 状态机归票 #2 |
| 动作状态接口建议：`play("idle")`、`play("point")`、`play("think")`、`set_speaking(true/false)` | 探索记录 | 原始设定的接口草稿；v1 只需 idle（票 #2），speaking 归 #20 |
| 角色动作与配音/节拍对齐（读某句时做一个轻指向或点头） | 已定 | #20 决议：v4 动作库与配音包同进表现力包（节拍按 `text_id` 查 `voice_manifest`）；逐拍动作编排细节未见单独决议；v1–v3 静音（ADR 0005） |

## 3. 肉摇（`4肉摇.md`）

| 设定 | 状态 | 落点 / 说明 |
| --- | --- | --- |
| 选型主路径：`SpringBoneSimulator3D`（Godot 4.4+ 原生，`SkeletonModifier3D` 子类，面向 hair / cloth / tails 的骨骼链惯性摆动；模拟后会尝试把骨骼拉回原始姿势） | 已定 | #20 决议：v4 表现力包进 SpringBone 肉摇（`JiggleConfig` 沿用 `4肉摇.md` 契约）；v1–v3 不做（ADR 0005）；选型理由标注为技术方案草稿。注：仓库最低 Godot 版本为 4.5+（spec #1 / ADR 0006），4.4+ 的表述按现行口径读 |
| 备选：`PhysicalBone3D`（真正的刚体碰撞反馈，只在需要「被 UI 撞到反弹」这类需求时引入，编辑器陪伴场景优先级很低） | 探索记录 | 备选方案，原始设定自评优先级低 |
| 不用 `SoftBody3D`（对象是绑定在骨骼上的蒙皮网格，直接驱动骨骼链更贴合蒙皮管线，也便于编辑器内低频更新） | 探索记录 | 选型理由 |
| `SpringBoneSimulator3D` 挂在 `Skeleton3D` 下，以 root bone 和 end bone 定义骨骼链；**不支持 Y 形分支链**，左右对称的头发/裙摆要拆成多条独立 root→end 链 | 已定 | #20 决议：v4 肉摇 `JiggleConfig` 沿用 `4肉摇.md` 契约（root/end 骨等）；Y 形分支不支持是引擎约束，建模时拆成多条独立 root→end 链 |
| 核心参数：Stiffness（刚度，回归初始姿势的速度）、Drag（阻尼，抑制晃动）、Gravity（重力，下垂感与回弹方向） | 已定 | #20 决议：v4 肉摇 `JiggleConfig` 沿用 `4肉摇.md` 契约（stiffness / drag / gravity 曲线优先） |
| 调参起点：头发 Stiffness 5.0 / Damping 0.5 / Gravity 1.0；僵硬的天线/呆毛类可拉到 Stiffness 15+；肉摇部位（胸部、臀部）更软：Stiffness 3–5、Drag 0.4–0.6 | 探索记录 | 社区经验起点，可作 `CharacterPack` 默认 preset 的草稿；#20 已定 v4 的 `JiggleConfig` 沿用 `4肉摇.md` 契约，参数起点留待 v4 验证 |
| 曲线与逐关节：用 `Curve` 沿链缩放参数；逐关节精调用 `set_individual_config(true)`；第一版先用曲线跑通 | 探索记录 | 实现手法建议 |
| 旋转轴与铰链模式：`RotationAxis` 让骨骼只绕特定轴转动（裙摆各链按径向对齐可减少「塌成一团」） | 探索记录 | 实现手法建议 |
| 末端骨骼延伸：glTF 常丢失末端 tail，用 `set_extend_end_bone()` 补出，否则末端不参与晃动 | 探索记录 | 实现手法建议 |
| 碰撞体：`SpringBoneCollision3D`（独立于 `PhysicsServer3D`）；`SpringBoneCollisionPlane3D`（地面/桌面基准）、`Sphere3D`（头、躯干）、`Capsule3D`（四肢/细长部位）；每个角色 2–4 个足够；必须是 `SpringBoneSimulator3D` 的子节点；「inside」选项在编辑器场景慎用 | 已定 | #20 决议：v4 进碰撞体（`4肉摇.md` 契约：2–4 碰撞体） |
| 性能：idle 用 `UPDATE_WHEN_VISIBLE` + 低帧（10–15fps）；交互/报错轻动切 `UPDATE_ALWAYS`；不给 idle 设 `UPDATE_ALWAYS` | 已定 | 更新模式分级：spec #1（idle 低帧、轻动全帧后回 idle）；speaking 状态见 [03 §4](03-visual-and-rendering.md)（挂 #20） |
| 帧率依赖：`SpringBoneSimulator3D` 的模拟与帧率相关，低帧下晃动幅度偏大；第一版接受「编辑器 idle 手感略不同」（反而像呼吸感），固定时间步解耦第一版不做到 | 已定 | #20 决议：v4 肉摇接受 idle 低帧手感差异，不做固定步长解耦；v1–v3 无肉摇（ADR 0005） |
| `mutable_bone_axes` 保持默认关闭（缓存 rest pose 骨骼轴；除非肉摇没跟随上层动画变形才开启） | 探索记录 | 性能取舍建议 |
| 若肉摇在编辑器里太重，可做「编辑器简化版」骨骼配置、运行时全开，资源包放两套配置 | 探索记录 | 备选手法（`3图示.md` / `4肉摇.md` 提及） |
| `CharacterPack` 里放独立的 `JiggleConfig` 子资源：每条链的 `root_bone` / `end_bone`、`stiffness` / `drag` / `gravity` 曲线或逐关节预设、`rotation_axis`、碰撞体列表（形状、相对位置、半径/高度）、`extend_end_bone` 开关、`preset_name`（如 `hair_soft`、`chest_jiggle`、`skirt_radial`） | 已定 | #20 决议：v4 落地 `JiggleConfig`，沿用 `4肉摇.md` 契约（root/end 骨、stiffness/drag/gravity 曲线优先、rotation_axis、2–4 碰撞体、`extend_end_bone`、`preset_name`；`mutable_bone_axes` 默认关）；v1–v3 的 `CharacterPack` 契约不含它（spec #1） |
| 肉摇参数是角色资源包的一部分，不是插件全局写死的；换角色只需提供骨骼名称映射 + 一套 `JiggleConfig` preset | 已定 | 归属原则：GLOSSARY「角色资源包」（含模型、动作库、肉摇预设与主题 token 覆盖）；spec #1（`JiggleConfig` 留待 v1.1） |
| 肉摇文档里的已知坑：缩放（缩放施加在 `TextureRect` / `SubViewportContainer`）、Y 形分支、帧率依赖、碰撞体过多、口型与肉摇同跑时别反复切 `render_target_update_mode`（用统一状态机） | 已定 | 缩放与统一状态机：spec #1（已知坑 / 显式状态机）；Y 形分支、帧率依赖、碰撞体数量按 #20 决议归入 v4（见上对应行） |

## 4. 口型同步

| 设定 | 状态 | 落点 / 说明 |
| --- | --- | --- |
| 口型：音频振幅驱动 blend shape 或骨骼；取 `AudioStreamPlayer.get_playback_position()` 或实时振幅，映射到口型 blend shape 权重或下颌骨骼；不需要精确音素对齐，振幅 + 简单包络就够 | 已定 | #20 决议：v4 表现力包进振幅驱动口型；v1–v3 无口型（ADR 0005） |
| 角色资源包里的「口型映射」字段 | 已定 | #20 决议：v4 表现力包含振幅驱动口型（随 `CharacterPack` 交付）；字段形态未见单列；v1–v3 的 `CharacterPack` 契约不含口型映射（spec #1） |

## 5. 配音

| 设定 | 状态 | 落点 / 说明 |
| --- | --- | --- |
| 配音路线：预生成音频缓存为主 + 本地 TTS 可选 + 无音频设备静默降级 | 已定 | 地图 #10 Notes（charting 2026-12-20 口径）；#20 决议：v4 配音随 `CharacterPack` 语音包 + `voice_manifest`（`id → 文件 / 文案 / 时长 / 来源与许可`），OGG Vorbis，节拍按 `text_id` 查表，无音频设备自动静默降级，整包可替换、可静音 |
| 配音不是旁白朗读全文，而是读当前节拍那一句；声音只读最关键一句，不抢注意力 | 已定 | 信息通道优先级：`0项目脉络.md` §2（见 [01 §2](01-positioning-and-principles.md)）；#20 决议：v4 预生成配音包（节拍短句）；v1–v3 静音（ADR 0005） |
| TTS 可以预生成缓存，也可以本地 TTS 实时合成 | 已定 | 地图 #10 Notes；#20 决议：默认包不内置受限音色（自录或明确可再分发/可商用的开源 TTS 预生成，`voice_manifest` 标注来源与许可）；xiaoxiao-tts 这类本地 TTS 作可选用户自配音源，不随包分发 |
| 配音样例台词（「这里哦」「先看这个」「我记下来了」「别急，就三步」）与「轻柔、日常、短句、不读长文、不卖萌过载」的语气 | 探索记录 | 语气参考；v1 静音（ADR 0005） |
| 配音与节拍同步（每拍一句，读完停半秒下一拍；用户可按空格跳过） | 已定 | #20 决议：v4 节拍按 `text_id` 查 `voice_manifest` 重放配音；v1–v3 静音 |
| 静音开关 | 已定 | #20 决议：v4 配音整包可静音；v1–v3 全程静音、无需开关（ADR 0005 / spec #1 User Story 26） |

## 6. 已知坑与开工建议（`4肉摇.md` §六、§七）

| 设定 | 状态 | 落点 / 说明 |
| --- | --- | --- |
| 已知坑 1–5（缩放、Y 形分支、帧率依赖、碰撞体过多、口型与肉摇同跑） | 已定 | 其中「缩放只施加在 `TextureRect` / `SubViewportContainer`」与「统一状态机、不反复切 `render_target_update_mode`」两条已进 spec #1（见 [03](03-visual-and-rendering.md)）；Y 形分支、帧率依赖、碰撞体数量按 #20 决议归入 v4（见 §3 对应行） |
| 开工建议顺序：先在编辑器外验证肉摇手感 → 跑通 SubViewport 竖切 → 加 `JiggleConfig` 资源 → 接入出场预算状态机 → 再调逐关节曲线与碰撞体 | 探索记录 | 执行顺序建议；v1 未采纳为票（ADR 0005 不做肉摇）；#20 决议票内实现顺序建议：动作库 → 配音包 → 口型 → 肉摇 |
