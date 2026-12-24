# AGENTS.md

Koharu（小春）— Godot 4.x 编辑器内的陪伴式学习 / AI 开发插件。设计文档：已对齐口径在 `docs/design/`（配合 `GLOSSARY.md` 与 `docs/adr/`），原始启始在 `Koharu 小春项目启始文档/`。

## 开工流程

1. 先读票（`gh issue view <n>`）确认 blocked-by 已清；流程拿不准先用 `/ask-matt` 路由。
2. 加载 `/implement`（args `#<票号>`）：在纯逻辑接缝用 `/tdd` 先红后绿；全量 `bash tools/check.sh` + 实机验证通过后，调用 `/code-review` 双轴（Standards + Spec，两个带 `name` 的独立子代理，diff 固定点为开工前 HEAD）；子代理只审实现清单里的改动文件，并明确排除本地改写的 `project.godot`（否则会把维护者的本地编辑器改写误报成本次改动）。
3. 审查发现修完（新 commit，不 amend）再全量复验，之后才 `git push origin main` 并关闭 issue；不要跳过审查直接提交、推远端、关 issue。
4. 写规格（`/to-spec`）与 `/code-review` 的 Spec 轴时逐字段对账：落盘或展示的字段必须在 `protocol/` 或 schema 里有 producer 与载体。
5. 做 `/wayfinder` / 方向类访谈时，给推荐选项前先用一句话复述维护者的产品愿景并请其确认；任何把核心能力后置 / 降级的推荐必须写明首版会因此失去什么（例如「首版零 AI 只会匹配已收录条目与固定文案」）。愿景确认前「全按推荐」不算定案。

## Agent skills

### Issue tracker

Issues and specs live as GitHub issues in `HeiyeHeiyu/Koharu`, via the `gh` CLI. See `docs/agents/issue-tracker.md`.

### Triage labels

Default five-role vocabulary: `needs-triage`, `needs-info`, `ready-for-agent`, `ready-for-human`, `wontfix`. See `docs/agents/triage-labels.md`.

### Domain docs

Single-context: root `GLOSSARY.md` + `docs/adr/`. See `docs/agents/domain.md`.

## Dev checks

Run `bash tools/check.sh` before every commit (import + GDScript parse-check + static guard + full GUT + Go runtime vet/test + opencode plugin `node --test`; it fails on silently skipped tests, which GUT alone reports as passing). The static guard catches hardcoded colors, mentor names, and garbled-text characters (U+FFFD, unused scripts, control chars) in tracked text; protocol schema parse / `$ref` integrity is guarded by a GUT test. Step 5 runs `go vet` and `go test` in `runtime/` offline with vendored deps and hard-fails when Go is missing or older than 1.26. Step 6 runs `node --test` on `tests/opencode-plugin/*.test.mjs` and hard-fails when Node is missing or older than 20 (`tools/node-version.sh`). The zero-build ESM opencode plugin lives at `addons/koharu/opencode-plugin/` (zero `dependencies`; host injects `@opencode/plugin`; pure modules under `src/` separate from `server.js`). Godot 4.7 console path, API traps, and the headless-editor / render smoke recipes: `docs/agents/godot-env.md`. Go runtime dev facts (toolchain, vendored offline commands, coder/websocket pitfalls, process / WS test seams): `docs/agents/go-env.md`. Real-editor GUI e2e (temp copy + isolated APPDATA + probe plugin, dark/light screenshots): `docs/agents/editor-e2e.md`. Reviewer judgement rules: `CODING_STANDARDS.md`. New `.gd` files get a companion `.gd.uid` from `--import`; commit both.

## 个人手写测试空间

- `node_3d/` 是维护者的手写测试场景（故意改坏脚本试报错），已加入 `.gitignore`，**不入库、不要删改**；`tools/check.sh` 的 import 步骤只对 `node_3d/` 下的语法错宽容，插件与测试目录仍严格。
- 编辑器自动改写的 `project.godot` 不入库：`git add` 时只加自己改的文件，别把 `project.godot` 带进提交。

## 协作与可见性约定（维护者，2026-12-22）

维护者会因会话额度切换 WorkBuddy 账户，但始终是同一个项目 / 同一份仓库，所以以下约定同时写进受版本控制的 `AGENTS.md` 和本地项目记忆 `.workbuddy/memory/MEMORY.md`：

- **源码改动走 Write / Edit 工具**：新建或修改 `.gd` 等源码用 Write / Edit，让界面能显示文件变更卡片供维护者查看；不要把源码写入藏进 Bash heredoc / Python 批量脚本里。确需脚本批量修改时先说明，并在完成后列出所有改动文件。
- **派发子代理必须显式命名**：每次调用 Agent 都传 `name`（如 `review-standards-23`、`implementer-24`）；不要派匿名 / 一次性未命名 Agent，否则维护者看不到内部过程、只能干等。
- **长任务保持可见**：额度允许时在主会话直接实现；用子代理时优先后台 + 定期同步阶段进度（先读票、TDD 红绿、测试结果、审查与修复），不要让维护者对着无输出干等。
- **子代理失败必须报告降级**：派发被限流（429）、超时或出错时，立刻告知维护者，并在主会话降级继续或缩小任务重试；不要静默结束回合让维护者干等。
- **子代理流异常先验产物**：子代理实时输出出现乱码 / 疑似中断时，先核对交付物（分支、commit、`bash tools/check-text.sh <doc>`、关键引用抽查）再决定是否重派，不要直接丢弃重跑；研究子代理回报附检查结果。
- **写完长文要核对**：中文文档 / JSON 写入后回读关键段落；仓库受控文件跑 `bash tools/check.sh` 第 3 步，`.workbuddy/` 存档、交接文档、票面 / 评论草稿等任意文本跑 `bash tools/check-text.sh <file...>`（同一套 U+FFFD / 异常文字脚本 / 控制字符规则；夹带的英文错词仍需回读）；发布 issue 评论优先用 `bash tools/post-issue-comment.sh <n> <file>`（先扫 → 发表 → 回读核对）。
- **提交与推送分开**：`git commit` 与 `git push` 分两次命令调用；push 后用 `git ls-remote origin refs/heads/main` 核对远端。任何命令在退出码 0 或输出显示成功时，工具附加的「安全策略拦截」文案可能是假警报：以退出码、实际输出或远端状态为准，先核对事实再决定是否告知维护者，别据此让维护者重跑或改流程。
- **并行会话各用自己的 worktree**：同一工作区同一时刻只跑一个实现 / 提交会话；并行票各自 `git worktree add ../Koharu-<票号> -b ticket-<票号>`，在各自 worktree 跑 `bash tools/check.sh` 与提交，不共用 `main` 工作区；推送前先 `git fetch origin`，被拒（non-fast-forward）就 `git pull --rebase --autostash origin main` → 重跑 `bash tools/check.sh` → 再推；关票后 `git worktree remove <路径>` 并删除已合并的 `ticket-*` 分支；调研分支推送并核对后，worktree 干净可一并 `git worktree remove`，保留原因记 daily log。
