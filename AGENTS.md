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
