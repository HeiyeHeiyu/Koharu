# Koharu 小春

> **Koharu** — your neighbor in the Godot editor. She sits beside you, writes short notes, and points at the next step.
> **小春**——坐在你旁边的编辑器同学，写短注、指下一步，不替你动手。

Koharu 是长在 Godot（4.5+）编辑器里的陪伴式学习 / AI 开发插件：平时安静地待在角落，只在值得的时候轻轻动一下；报错时贴着那一行给你一张分节拍的极简图示；你随手把疑惑记下来，回头还能回到现场重看。学习模式默认只读，工作模式按单次动作授权，所有 AI 写入都经 UndoRedo 可撤销。

## 现在是什么状态

设计与规格已经对齐，代码尚未动工（2026-12-20）：

| 阶段 | 内容 | 状态 |
|---|---|---|
| v1 | 报错时的角落同学（报错图示 · 三档图示主题 · 记下疑惑） | 规格 #1，实现票 #2–#9 · 待实现 |
| v2 | 学习模式补全（疑问模式 · 疑问记录 · 小本子回放） | 规格 #21，实现票 #22–#26 · 待实现 |
| v3 | 本地运行时 + opencode 适配 + 疑问的自由回答 | 决策 #17 / #18 · 待 spec |
| v4 | 表现力包（动作库 · 肉摇 · 口型 · 配音） | 决策 #20 · 待 spec |
| v5 | 工作模式（UndoRedo 可回放操作序列） | 决策 #19 · 待 spec |

路线图与 10 张决策票的地图见 issue #10（已关闭存档）。**目前还没有可安装版本。**

## 不变量（硬规矩）

- **可忽略的在场**：不移动光标、不改选中、不弹模态、不阻塞输入；默认只占角落、不主动说话。
- **出场预算**：只对报错触发；同一条报错 60 秒冷却；图示展开中不打断。
- **结构化锚点为桥**：不截图、不 OCR；拿不到精确语义就诚实标近似并给出降级。
- **默认只读**：学习模式只解释、只留记号；AI 的每一次写入都经 `EditorUndoRedoManager`（可撤销、可回放）。
- **不接管编辑器**：不做「无头 agent 接管编辑器」，不嵌 WebView 当主前端。
- **本地优先**：疑问与记忆只存本地 `EditorPaths.get_data_dir()/koharu/notes.json`，不默认上传；v1–v3 全程静音。

## 仓库结构

```
addons/koharu/          # Godot 插件（GDScript 薄前端）——待实现
character_packs/        # 角色资源包——待实现
protocol/               # JSON Schema 与协议说明（先于代码落地）
runtime/                # 本地 Go 运行时——v3
adapters/               # AgentAdapter——v3（先做 opencode）
docs/
  adr/                  # 决策记录（0001–0007）
  design/               # 六份原始设定的状态索引（已定 / 待定 / 已被取代）
  content/              # v1 报错分类规则与三档主题文案表
  research/             # 调研（在 research/* 分支）
  agents/               # agent 工作约定（issue tracker / triage / domain docs）
Koharu 小春项目启始文档/  # 原始六份设定（只读来源）
prototype/diagram-forms # 一次性原型（分支，不并回 main）
GLOSSARY.md             # 已对齐的领域词汇
```

## 文档地图

- `GLOSSARY.md` — 先看这个；issue、代码、文档共用这一套词
- `docs/adr/0001`–`0007` — 改主意前先看这里
- `docs/design/README.md` — 六份原始设定整理后的可导航索引
- `docs/content/v1-error-copy.md` — v1 五类报错 + 兜底的分类规则与三档（便签 / 漫画 / 对照）4 拍文案
- `protocol/README.md` + `protocol/koharu.schema.json` — 锚点、输出、记忆记录的 JSON Schema
- 规格与票：GitHub issues（v1 `#1` + `#2–#9`，v2 `#21` + `#22–#26`）

## 开发

尚未发布。仓库根同时是 Godot 4.5+ 开发工程，实现落地后可直接用 Godot 打开；测试用 GUT 无头运行（`godot --headless`）。实现约定见 `docs/agents/` 与各票的验收标准。

## 许可证

[MIT](LICENSE) © 2026 HeiyeHeiyu（插件与仓库内现有内容）。本地运行时落地后计划使用 Apache-2.0（届时在 `runtime/` 下补充声明）。
