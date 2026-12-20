# AGENTS.md

Koharu（小春）— Godot 4.x 编辑器内的陪伴式学习 / AI 开发插件。设计文档在 `Koharu 小春项目启始文档/`。

## Agent skills

### Issue tracker

Issues and specs live as GitHub issues in `HeiyeHeiyu/Koharu`, via the `gh` CLI. See `docs/agents/issue-tracker.md`.

### Triage labels

Default five-role vocabulary: `needs-triage`, `needs-info`, `ready-for-agent`, `ready-for-human`, `wontfix`. See `docs/agents/triage-labels.md`.

### Domain docs

Single-context: root `GLOSSARY.md` + `docs/adr/`. See `docs/agents/domain.md`.

## Dev checks

Run `bash tools/check.sh` before every commit (import + GDScript parse-check + full GUT; it fails on silently skipped tests, which GUT alone reports as passing). Godot 4.7 console path, API traps, and the headless-editor / render smoke recipes: `docs/agents/godot-env.md`. Reviewer judgement rules: `CODING_STANDARDS.md`.

## 个人手写测试空间

- `node_3d/` 是维护者的手写测试场景（故意改坏脚本试报错），已加入 `.gitignore`，**不入库、不要删改**；`tools/check.sh` 的 import 步骤只对 `node_3d/` 下的语法错宽容，插件与测试目录仍严格。
- 编辑器自动改写的 `project.godot` 不入库：`git add` 时只加自己改的文件，别把 `project.godot` 带进提交。
