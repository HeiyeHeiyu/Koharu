# 08 · 跨编辑器与开源姿态

> 来源：`Koharu 小春项目启始文档/0项目脉络.md`（§8 开源结构 / 许可证、§12 开源社区参考、§13 跨应用 / 跨编辑器、§14 隐私·角色资源与开源姿态、§15 落地顺序 7）、`1Koharu 小春.md`（目录结构、README 一句话）、`4肉摇.md` / `2界面.md`（成文时提议的 docs 文件名）。
> 状态图例与口径见 [README.md](README.md)。参考来源的技术性结论（GodotPrompter）见 [06 §6](06-runtime-agent-and-work-mode.md)。

## 1. 跨编辑器

| 设定 | 状态 | 落点 / 说明 |
| --- | --- | --- |
| 最终成熟后可用于学习 Blender、Unity、UE 这类复杂编辑器 | 待定 | 地图 #10 雾（「跨编辑器适配器（Blender / Unity / UE）与 snow-draw-engine C ABI 嫁接的时机与边界」）；地图 #10（Out of scope：一开始做跨编辑器实现） |
| 不要做一个通用屏幕覆盖层，那会退化成 Wisbox | 已定 | 地图 #10（Out of scope：通用屏幕覆盖层）；见 [01 §4](01-positioning-and-principles.md) |
| 正确的抽象：核心层定义统一的「选区→语义对象」协议；Godot 插件实现一个适配器，Blender Python 插件、Unity/UE 各提供各的；视觉覆盖层和 LLM 交互层共享，只有「如何从各自编辑器提取选区元数据」是 per-editor 的 | 已定 | 架构方向：#14（`AnchorCollector` 契约、`anchor.editor` 标明采集器，v2 只实现 Godot 版）；跨编辑器实现挂地图 #10 雾 |
| 协议里先留 `editor` 字段和「锚点采集器」接口；Godot 第一个实现；跨编辑器先别做 | 已定 | #14 决议；GLOSSARY「锚点采集器」；spec #1（`editor: "godot"`）；地图 #10（Out of scope） |
| 工作重心始终在编辑器内部 API 的熟悉度上，而不是屏幕像素上 | 已定 | ADR 0001 |
| 窗口贴合识别的手感（悬停高亮 → 确认选中 → 锚定上下文），但实现走 Godot `Control.get_global_rect()` 反向映射而不是 OS 窗口检测；将来跨 Blender/Unity/UE 时外部窗口识别可作为适配器参考 | 探索记录 | 交互手感参考；v2 疑问模式手势已定为 #12 / #14（overlay 框选 / 点选） |
| snow-draw-engine（Apache-2.0，C 头文件 + 静态库，为跨 UI 工具包复用设计）：长期若声明式渲染不够用，可考虑 C ABI + GDExtension 嫁接；短期不引入 Rust 工具链 | 待定 | 地图 #10 雾（「跨编辑器适配器与 snow-draw-engine C ABI 嫁接的时机与边界」） |

## 2. 开源社区参考：借什么、不借什么

| 参考 | 状态 | 落点 / 说明 |
| --- | --- | --- |
| Wisbox.ai：借交互模式（框选区域 → 给针对当前任务的步骤指导），不借代码（外部覆盖层、不带编辑器内部元数据、开源状态模糊） | 探索记录 | 产品参考，非代码基础（见 [01 §4](01-positioning-and-principles.md)：不做通用屏幕覆盖层） |
| Lattice：借知识库数据模型与设计哲学（共用工作台、可见可退、不抢视线、注意力归学习者），不整套搬 | 探索记录 | 设计参照；对应 [06 §5](06-runtime-agent-and-work-mode.md) 与 [07 §1](07-knowledge-and-privacy.md) |
| ScaffoldUI：借学习模型（coach 在用户手操时提供上下文脚手架、把 UI 元素和领域概念连接起来）；目前没有可用开源实现，是 HCI 研究概念 | 探索记录 | 参考 |
| codetutor / nvim-tour-axi：借「编辑器集成只负责收集上下文，教学后端负责引导」的边界划分；不能跨语言复用代码 | 探索记录 | 参考（与「插件做薄、运行时做哑」同向） |
| GodotPrompter Mentor Mode：借输出协议模板（五段式、把教学拆成固定节拍）；「mentor mode 改变答案的形状，不改变事实来源」 | 探索记录 | 参考；#17 决议已采用五段式 payload 模板（`explain` / `steps` 用 GodotPrompter 五段式，解析失败降级 `hint`），详见 [06 §6](06-runtime-agent-and-work-mode.md) |
| snow-shot / pixpin（C++/Qt + Rust，GPL-3.0）：**不能直接复制代码，有传染性风险；不要把它嵌进 Godot 编辑器** | 已定 | 地图 #10（Out of scope：复制或嵌入 snow-shot（GPL）） |
| snow-shot 值得借：**声明式标注数据模型**（箭头、矩形、马赛克、文字作为独立图层，支持透明度、边框、圆角、阴影，可保存 JSON 预设）；插件端用 GDScript 渲染声明式场景描述，而不是引入整个引擎 | 探索记录 | 借鉴方向；v1 落地为 GDScript 自绘的模板（ADR 0007 / spec #1），是否引入声明式标注数据未定 |
| snow-shot 值得借：MCP 工具列表作为能力划分参考；不复用其 Rust `rmcp` 代码 | 探索记录 | 参考 |
| snow-shot 值得借：插件系统与模块化边界哲学——核心能力（采集、绘制）和扩展能力（OCR、翻译、AI）分开 | 探索记录 | 参考（与 ADR 0003 的薄 facade 同向） |

## 3. 仓库结构、目录与文档

| 设定 | 状态 | 落点 / 说明 |
| --- | --- | --- |
| monorepo：一个仓库装插件、运行时、协议、适配器 | 已定 | 事实：仓库根同时是 Godot 4.5+ 开发工程（spec #1）；`protocol/` 归 v1，`runtime/`、`adapters/` 见下 |
| 原始目录草案：`addons/mentor/`（GDScript 插件）、`character_packs/koharu/`（角色资源包）、`runtime/`、`protocol/`、`adapters/`、`docs/`、`README.md` | 探索记录 | 原始草案整体；逐项落点见下 7 行 |
| `addons/mentor/`（GDScript 插件） | 已被取代 | → spec #1 / GLOSSARY。旧：`addons/mentor/`（含 `theme/koharu_theme.gd`、`overlay/`、`character/`、`memory/` 子目录）→ 新：插件目录 **`addons/koharu/`**，代码与标识符统一 `koharu`（_Avoid_: mentor）；子模块（主题 token、覆盖层、角色宿主、记忆存档）落点保留，文件拆分归票 #2、#7 |
| `character_packs/koharu/`（正式 3D 模型 `model/`、`animations/`、`jiggle_config.tres`、`pack.tres`，见 `1Koharu 小春.md`） | 已被取代 | → spec #1 / 地图 #10 Notes（charting）/ #20 决议。旧：公开仓库放正式 `character_packs/koharu/`（你的 3D 模型）→ 新：**正式 koharu 模型不进公开仓库**；公开库只带一个满足 `CharacterPack` 契约的轻量占位 3D 角色（含 idle 呼吸/眨眼），正式模型放本地目录即可加载；`JiggleConfig`（肉摇预设）与语音包归 v4 表现力包（#20 决议） |
| `runtime/`（Go 本地运行时） | 已定 | 阶段归属：v3 = 本地 Go 运行时 + opencode 适配器（地图 #10 Notes，charting）；协议与职责边界见 #17 决议（本地 WebSocket 仅 127.0.0.1、信封与归一化）；目录落地随 v3 |
| `protocol/`（JSON schema + 文档） | 已定 | spec #1 / 票 #4（最小 JSON schema v0 与字段说明） |
| `adapters/`（agent CLI 适配） | 已定 | 阶段归属：v3 = 本地 Go 运行时 + opencode 适配器（地图 #10 Notes，charting：唯一先行 = opencode）；#17 决议（`opencode run --format json --agent plan`、prompt 走 stdin、不加 `--auto`、运行时可配可执行路径）；目录落地随 v3 |
| `examples/` | 待定 | 尚不存在：原始目录草案列出，现行票与地图 #10 雾均未提；仓库现无此目录 |
| `docs/` 里提议的 `design.md`、`jiggle-character.md`、`visual-theme-and-character-render.md` | 已被取代 | → 现行文档布局。旧：三份单文件设计文档 → 新：根 `GLOSSARY.md` + `docs/adr/` + `docs/agents/` + `docs/design/`（本目录，#13）+ `docs/research/`（调研分支）；原提议文件名未采用 |
| `README.md` | 已定 | 票 #9（v1 验收与 README：一句话定位、v1 能力、安装、键位、不变量、隐私、角色资源包替换说明） |
| 发布与安装：GitHub Releases 为主（插件 zip + 将来 Go 单二进制）；仓库根可直开为 Godot 开发工程；AssetLib 后置 | 已定 | 地图 #10 Notes（charting 2026-12-20）；AssetLib / 发布流程细节 / CI / 贡献指南 → 待定（地图 #10 雾） |
| 许可证：插件 MIT + 运行时 Apache 2.0（对商用友好） | 已定 | 根 `LICENSE` 用 MIT（已定，随 2026-12-20 文档收尾落地；本分支快照里尚未出现该文件）；运行时 Apache-2.0 待 `runtime/` 落地时在 `runtime/` 下补（已定为计划；`runtime/` 属 v3，地图 #10 Notes charting：本地 Go 运行时） |

## 4. 角色资源与开源姿态

| 设定 | 状态 | 落点 / 说明 |
| --- | --- | --- |
| 角色形象 / 配音 / 动画做成**可替换资源包**（`CharacterPack`）；别人可以换自己的角色，不会一上来背表演负担 | 已定 | GLOSSARY「角色资源包」/ ADR 0005 / spec #1（契约字段见 [03 §4](03-visual-and-rendering.md)） |
| 默认静音、默认只占角落 | 已定 | ADR 0005 / spec #1（v1 全程静音；默认占角落可忽略） |
| 别人换自己的 3D 角色只需提供契约内容（模型、动作库、`JiggleConfig`、渲染配置、口型映射等）；插件只依赖契约，不关心模型长什么样 | 已定 | GLOSSARY「角色资源包」；v1 契约字段见 spec #1（不含 `JiggleConfig` 与口型映射，二者随 v4 表现力包落地：#20 决议） |
| 正式 koharu 模型放本地目录、不进公开仓库；公开库只带占位角色 | 已定 | spec #1（User Story 24、25；Out of Scope：把正式 koharu 3D 模型开源进仓库）/ 地图 #10 Notes（charting） |
