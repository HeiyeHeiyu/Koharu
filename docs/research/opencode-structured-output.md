# opencode 的机器可读输出与稳定五段式解析契约调研（票 #35）

> **本目录用途**：`docs/research/` 收纳支撑 ADR 与实现决策的一手来源调研笔记，不承载已裁决的规范；结论在被对应票据裁决前只作参考。本文对应 wayfinder 研究票 #35（<https://github.com/HeiyeHeiyu/Koharu/issues/35>），服务于 #17 协议决议的落地票（#38 payload schema、#42 opencode 适配器契约）与实测票 #36。
>
> **调研日期**：2026-12-23。**基线版本**：OpenCode v2.6.7（GitHub Release `v2.6.7`，2026-12-22 发布；前一日基线 `v2.6.6` 见 #16 调研）。**源码定位**：固定在 `dev` 提交 `3e1fc6144d7259b9b1e4669fd8cc4b202b88d537`（2026-12-22 抓取）。
>
> **来源限定**：只采用 opencode.ai 官方文档、`github.com/anomalyco/opencode` 源码 / Issue / Release Notes，以及本仓库既有的设计文档与协议 schema。**本机未安装 / 未调用 opencode，未做真实模型实测**；凡需要真实模型或真实二进制验证的点都标注「待实测」（归 #36）。
>
> **不重复的部分**：#16 已查清的 CLI 参数表、stdin 语义、退出码、无内置超时、权限与只读姿态、Windows 差异、后台服务与凭证，见 `research/opencode-cli` 分支 `docs/research/opencode-cli.md`；本文只引用其结论，并把这里的发现直接写成对归一化契约的要求。

## 0. 给 Koharu 运行时的结论（TL;DR）

1. **最终回答怎么拿**：`--format json` 的 `text` 是增量（delta），按 `(messageID, 到达顺序)` 分桶累积最稳；`part.id` 在实时流与收尾补偿（reconcile）之间**不稳定**（实时 `prt_<事件id>`，补偿 `prt_<消息id>_text-<序号>`，`noninteractive.ts#L701-L707`），不要把它当全局去重键。最终答案 ≈「最后一次 `tool_use` 之后、未被 `retry` 作废的 assistant 消息的 `text` 拼起来」。
2. **不要把所有 `text` 当答案**：工具调用前的说明也是 `text`；流式失败重试会先把失败草稿输出出来（#70764，open）；输出上限续写会把同一个答案拆到多条 assistant 消息；空回复会自动续写。截断与失败靠 `step_finish.part.reason`、`error` 事件、退出码一起判断。`--format default` 只适合人工看（每个增量都 `trim()` 后补换行，缩进、空行、代码块会被破坏），程序解析一律走 `--format json`。
3. **V2 目前没有可用的结构化输出**：V1 SDK 曾有 `format: {type:"json_schema"}`（`StructuredOutput` 工具 + 校验重试）；V2 的 session prompt 输入只有 `{text, files?, agents?, skills?}`，`opencode run` 没有 schema / max-tokens / temperature 参数；#65530 是 open 的功能请求。所以只能「prompt 约束 + 客户端解析兜底」。
4. **输出约束唯一稳定的落点是提示词**：内置 `plan` agent 的 system prompt 不可改；自定义 agent 的 `system` 才能在 V2 替换基础提示词，但它需要注入配置（能否临时注入由 #34 扩展调研定）。在 #34 定论前，五段式与「只输出一个 JSON 对象」的约束要写在运行时经 stdin 送入的 prompt 里。
5. **五段式建议用 JSON 字段承载**（不是「JSON 里塞 Markdown 再二次解析」）：`explain` / `steps` 共用五个字段，`kind` 区分侧重；`beats` 作为可选字段（模型给得好就用，缺失/畸形由运行时从五段压缩补齐）；`hint` 承载降级纯文本。字段定名与 `hint` 的具体 payload 形状归 #38 拍板。
6. **解析契约必须有分级兜底**：严格 JSON → 提取唯一 JSON 对象 → Markdown 五段识别 → `hint` 纯文本。宁可降级成 `hint` 也不能丢答案；截断（`reason == "length"`）且 JSON 解析失败时直接降 `hint`，不要在残缺 JSON 上硬补。
7. **多一步让模型修正不建议进 60s 热路径**：另起一次 `run` 要再付冷启动 + 模型延迟 + 可能再挂起；`--continue` 会把草稿带进上下文；opencode 自身已有输出上限 / 空回复两类自动续写（各最多 2 次），已经会拉长单次调用。解析失败直接降级 `hint` 更可控。
8. **可靠性仍要外部超时 + 杀进程树**：`--format json` 的最终文本可能由收尾 `reconcile` 在会话 idle 之后补发；#72070 已由 v2.6.7 的 2 秒收件箱宽限修复（closed 2026-12-21），但 #66885（后台任务无限等）、#62681（首个 SSE 被缓冲时挂起）、#65887（stdin 为打开管道时挂起）、#71929（`steps` 上限最后一步无文本）仍 open。退出码 0 不等于一定有 `text`，空回答也要按契约降级。

---

## 1. 基线、来源与版本

| 事实 | 来源 |
| --- | --- |
| 基线 `v2.6.7`（2026-12-22T10:06Z 发布）；Release Notes 明确修复「`opencode run` 在未唤醒的排队输入上挂起（2 秒宽限）」。 | <https://github.com/anomalyco/opencode/releases/tag/v2.6.7> |
| 源码固定在 `dev` 提交 `3e1fc6144d7259b9b1e4669fd8cc4b202b88d537`（2026-12-22T16:10Z）。下文所有 `path#L…` 链接均指该提交。 | `gh api repos/anomalyco/opencode/commits/dev` |
| V2 `run` 与输出相关的参数只有 `--format default\|json`、`--thinking`（「Show thinking blocks」）、`--agent`、`-m`、`--archived` 等；没有 `--schema` / `--max-tokens` / `--background`。 | <https://github.com/anomalyco/opencode/blob/3e1fc6144d7259b9b1e4669fd8cc4b202b88d537/packages/cli/src/commands/commands.ts#L452-L470>；<https://opencode.ai/docs/cli/commands/> |
| V2 文档索引里没有任何「structured output / JSON schema 输出」页面（V1 文档才有，见 §3.1）。 | <https://opencode.ai/docs/llms.txt> |

---

## 2. `opencode run --format json`：最终回答怎么可靠拿到

事件类型、字段与退出码见 #16 调研 §3.2 / §3.3（`step_start`、`step_finish`、`text`、`reasoning`、`tool_use`、`retry`、`background_wait`、`error`）。本节只补「文本如何拼、边界在哪、哪些事件会污染答案」。

### 2.1 `text` 增量的语义（源码）

- CLI 渲染器为每个逻辑文本块维护累计快照与已打印长度：key 为 `(kind, messageID, ordinal)`，`part.text` 是**累计文本**，CLI 自己取 `delta = part.text.slice(previous.length)` 再输出（<https://github.com/anomalyco/opencode/blob/3e1fc6144d7259b9b1e4669fd8cc4b202b88d537/packages/cli/src/run/noninteractive.ts#L408-L441>，见 [L420-L425](https://github.com/anomalyco/opencode/blob/3e1fc6144d7259b9b1e4669fd8cc4b202b88d537/packages/cli/src/run/noninteractive.ts#L420-L425)）。若新快照与上次相同、或**不是上次文本的前缀扩展**，该事件被直接跳过（不重发、不纠正）。
- 因此：**把流里的 `text` 增量按到达顺序拼起来，等于 CLI 最后看到的累计文本**；模型/服务把已输出文本改写成非前缀内容时，流里会缺这一段新内容（属于理论边界，待实测）。
- `part.id` 有两套来源：实时事件用 `partID(event.id)` → `prt_<去掉 evt_ 的事件 id>`；收尾投影用 `projectedPartID(message.id, "text-<ordinal>")` → `prt_<去掉 msg_ 的消息 id>_text-<序号>`（[L701-L707](https://github.com/anomalyco/opencode/blob/3e1fc6144d7259b9b1e4669fd8cc4b202b88d537/packages/cli/src/run/noninteractive.ts#L701-L707)）。**同一个逻辑文本块的实时部分与补偿尾段可能换 `part.id`**。
- 收尾补偿：会话 idle 后、退出前调用 `render.reconcile(settled.messages)`（[L330](https://github.com/anomalyco/opencode/blob/3e1fc6144d7259b9b1e4669fd8cc4b202b88d537/packages/cli/src/run/noninteractive.ts#L330)），按会话消息投影补发实时流漏掉的 `step_start` / `step_finish` / `tool_use` / `text`（[L629-L687](https://github.com/anomalyco/opencode/blob/3e1fc6144d7259b9b1e4669fd8cc4b202b88d537/packages/cli/src/run/noninteractive.ts#L629)）。所以：**`text` 可能出现在会话 idle 之后**，且「迟到的补偿」通常排在所有实时事件之后；不要假设严格时序、也不要假设每个 step 的 `step_finish` 一定在流里出现（#50514、#53207 / #54661 / #59652 均已 closed，修复即此机制）。

### 2.2 跨 step、多消息与「什么才算最终回答」

| 情形 | 流里的样子（源码 / issue 依据） | 对拼答案的影响 |
| --- | --- | --- |
| 一次工具回合（常态） | 每条 assistant 消息有独立 `messageID`；第 1 步 `text`（「我先看一下…」）+ `tool_use`；第 2 步新的 `messageID` + 最终回答。 | **不能把全部 `text` 当答案**；取最后一次 `tool_use` 之后的消息。 |
| 同一条消息里多个文本块 | 内容数组可交错 `text` / `tool` / `reasoning`；`ordinal` 只统计同类块（[message-updater.ts](https://github.com/anomalyco/opencode/blob/3e1fc6144d7259b9b1e4669fd8cc4b202b88d537/packages/core/src/session/message-updater.ts#L309-L316)）。流里没有 `ordinal` 字段，只能按到达顺序。 | 按 `messageID` 桶内到达顺序追加即可；不要按 `part.id` 重排。 |
| 流式失败后重试 | `Outcome.Retry({ freshAssistant: true })`（[step.ts#L405](https://github.com/anomalyco/opencode/blob/3e1fc6144d7259b9b1e4669fd8cc4b202b88d537/packages/core/src/session/runner/step.ts#L405)）：先发 `retry` 事件（`messageID` = 失败尝试的消息），随后换**新的** `assistantMessageID` 重来。 | 先输出的失败草稿（`text`）与成功回答会同时在流里（#70764，open，2026-12-13）。**收到 `retry` 后，把该 `messageID` 桶标为作废**。 |
| 输出上限续写 | `step_finish.reason == "length"` → 运行器发合成续写提示并换新 `assistantMessageID` 继续（[llm.ts#L478-L507](https://github.com/anomalyco/opencode/blob/3e1fc6144d7259b9b1e4669fd8cc4b202b88d537/packages/core/src/session/runner/llm.ts#L478-L507)），最多 2 次；仍超限 → 以 `output-limit` 失败结束。 | 同一答案可能分在 2–3 条消息里，**需要拼接**；最后一步 `reason == "length"` / 错误类型 `output-limit` 视为截断。 |
| 空回复自动续写 | `finish == "stop"` 且无可见输出 → 合成续写，最多 2 次；仍空 → 以 `empty-response` 失败（[llm.ts#L509-L528](https://github.com/anomalyco/opencode/blob/3e1fc6144d7259b9b1e4669fd8cc4b202b88d537/packages/core/src/session/runner/llm.ts#L509-L520)，[step.ts#L423](https://github.com/anomalyco/opencode/blob/3e1fc6144d7259b9b1e4669fd8cc4b202b88d537/packages/core/src/session/runner/step.ts#L423)）。「可见输出」包括 `tool` 调用。 | 空消息桶没有 `text`，跳过即可；仍空时是 `error` 事件（exit 1），不是 exit 0。 |
| 子代理 / 后台任务 | `--format json` 不含子代理事件（#62380，open）、缺后台完成通知与 compaction 事件（#64851，open）；`background_wait` 只有 `jobs[{id,kind,title}]`。 | 子代理期间根会话可能长时间没有 `text`；只能等，或靠外部超时。 |
| 自动压缩（历史） | 压缩摘要与合成续写提示一度以普通 `text` 事件出现（#42238，2026-10-19 closed）。 | V2.6.7 未再复现的报告；仍建议**忽略非 assistant 消息来源的文本**（无法从 JSON 判定时，至少不把它当唯一答案）。 |
| `reasoning` | 只有加 `--thinking` 才发 `reasoning` 事件（[L420](https://github.com/anomalyco/opencode/blob/3e1fc6144d7259b9b1e4669fd8cc4b202b88d537/packages/cli/src/run/noninteractive.ts#L420)）；类型是 `reasoning`，不混入 `text`。 | 永远不要把 `reasoning` 拼进答案。个别推理模型会把回复藏进 reasoning 或把思考泄漏进 text（#54861、#54599，open）→ 属于「空回答 / 脏文本」降级场景（待实测）。 |

### 2.3 建议的提取算法（给 #42 的参考实现）

```
drafts = set()                 # 收到 retry 的 messageID
buckets = OrderedMap<messageID, string>   # 按首次出现顺序，桶内按到达顺序追加 part.text
lastToolMsg = null             # 最后一个 tool_use 的 part.messageID
lastFinishReason = null        # 最后一个 step_finish.part.reason
runError = null

for event in NDJSON(stdout):   # 忽略空行与未知 type；行缓冲用大上限（#16 §8）
  case step_finish: lastFinishReason = event.part.reason
  case text:        if event.part.type == "text": buckets[event.part.messageID] += event.part.text
  case tool_use:    lastToolMsg = event.part.messageID
  case retry:       drafts.add(event.messageID)
  case error:       runError = event.error

valid = [m for m in buckets if m not in drafts]
answerMsgs = [m in valid 且 m 首次出现晚于 lastToolMsg（若 lastToolMsg 为空则取全部）]
answer = concat(buckets[m] for m in answerMsgs).strip()
if not answer: answer = 最后一个非空 valid 桶        # 应对「最后一条消息只有工具/为空」(#56281)
truncated = (lastFinishReason == "length") or (runError?.type == "output-limit")
```

- 退出码 / `error` / 超时 / `background_wait` 的判定沿用 #16：`0` 成功、`1` 失败、`130/143` 取消、外部超时独立归一化；**只有 `exitCode == 0` 且无 `error` 事件才进入解析**。
- `answer == ""` 且 `exitCode == 0` 是合法结果（模型只调工具、被 `steps` 上限卡住而没有文本等，#71929 open；#56281 报告的「最后一条消息无 text」），要按空回答降级，不能当异常崩溃。

### 2.4 `--format default` 与 `--format json` 的取舍

| 维度 | `--format default` | `--format json` |
| --- | --- | --- |
| stdout 内容 | 只有模型文本增量；非 TTY 时每段 `trim()` 后写 `trimmed + EOL`（[L436-L440](https://github.com/anomalyco/opencode/blob/3e1fc6144d7259b9b1e4669fd8cc4b202b88d537/packages/cli/src/run/noninteractive.ts#L436-L440)）；空白增量被丢弃；`--thinking` 时加入 `Thinking: …` 行。 | NDJSON 事件；`text` 是未 trim 的增量，附带 `messageID`、`part.id`、时间；含 `step_start/step_finish/tool_use/retry/error/background_wait`。 |
| 格式保真 | 差：逐段 trim + 补换行，会吃掉代码块缩进、行内换行与空行（代码示例尤其明显）。 | 好：运行时自己拼接，保留原始空白。 |
| 可观测性 | 只有最终文本；截断、重试草稿、空回复、工具调用都看不出来（诊断信息在 stderr）。 | 有 `step_finish.reason`、`tokens/cost`、`error`、`retry`、`tool_use`。 |
| 结论 | 只用于人工调试。 | **运行时唯一选项**（与 #16 一致）。 |

---

## 3. opencode V2 能不能约束输出

### 3.1 结构化输出：V1 有，V2 没有

| 版本 | 能力 | 依据 |
| --- | --- | --- |
| V1（≤1.x） | SDK `session.prompt` 接受 `format: {type:"json_schema", schema, retryCount?}`，模型通过 `StructuredOutput` 工具返回经校验的 JSON；失败重试（默认 2 次）后返回 `StructuredOutputError`。 | V1 文档 <https://github.com/anomalyco/opencode/blob/3e1fc6144d7259b9b1e4669fd8cc4b202b88d537/services/site/src/docs/v1/content/sdk.mdx>（Structured Output 节）；V1 schema `OutputFormatJsonSchema` / `Format` / `StructuredOutputError` 见 [v1/session.ts#L44](https://github.com/anomalyco/opencode/blob/3e1fc6144d7259b9b1e4669fd8cc4b202b88d537/packages/schema/src/v1/session.ts#L44)、[#L65-L79](https://github.com/anomalyco/opencode/blob/3e1fc6144d7259b9b1e4669fd8cc4b202b88d537/packages/schema/src/v1/session.ts#L65-L79)、[#L338](https://github.com/anomalyco/opencode/blob/3e1fc6144d7259b9b1e4669fd8cc4b202b88d537/packages/schema/src/v1/session.ts#L338)。 |
| V2（2.x，含 2.6.7） | **未暴露**。session prompt 输入只有 `{text, files?, agents?, skills?, metadata?, delivery?}`（[session/prompt.ts#L20-L28](https://github.com/anomalyco/opencode/blob/3e1fc6144d7259b9b1e4669fd8cc4b202b88d537/packages/core/src/session/prompt.ts#L20-L28)、[prompt-input.ts#L28-L33](https://github.com/anomalyco/opencode/blob/3e1fc6144d7259b9b1e4669fd8cc4b202b88d537/packages/schema/src/prompt-input.ts#L28-L33)）；`opencode run` 的 `--format` 只是事件流格式，不是模型输出格式；V2 schema 里没有任何 `format` / `response_format` 字段。 | #65530（`[FEATURE]: Add JSON Schema structured output to V2 Session API`，2026-11-22，open，原文确认「V1 SDK supported `format: { type: "json_schema" }`, but … not exposed by the new V2 Session API」）；`packages/core/src/session/runner/llm.ts` 请求构造里无 `response_format`。 |
| `@opencode/ai` 层 | 能力表里有 `structuredOutput?: boolean`，只是「该端点是否接受结构化输出」的兼容性描述，不是对会话或 CLI 开放的功能。 | [packages/ai/src/schema/options.ts#L415](https://github.com/anomalyco/opencode/blob/3e1fc6144d7259b9b1e4669fd8cc4b202b88d537/packages/ai/src/schema/options.ts#L415) |

> V1 的结构化输出本身也脆弱：#46735（closed）记录它强制 `tool_choice:"required"`，较新的 Anthropic 模型直接 400；#67717（closed）记录 Code Mode 下的 schema 调用失败。这说明「模型侧强制 JSON」在 opencode 里一直是高维护特性，V2 不暴露并不意外。

### 3.2 V2 现有可调项（agent / 模型）

`opencode run --agent <id>` 可以指定内置 `plan` / `build` 或用户配置的自定义 agent。V2 agent 的字段见 [schema/agent.ts#L27-L43](https://github.com/anomalyco/opencode/blob/3e1fc6144d7259b9b1e4669fd8cc4b202b88d537/packages/schema/src/agent.ts#L27-L43) 与官方文档 <https://opencode.ai/docs/agents/>：

| 字段 | 实际作用 | 对输出约束的用处 |
| --- | --- | --- |
| `system`（Markdown agent 的正文） | 非空时**替换**该 agent 的 provider 基础提示词；项目指令、skills、references 等仍会追加。 | 唯一能改 system prompt 的稳定位置；放五段式 + JSON 输出契约最合适。需要注入自定义 agent 配置（见 #34）。 |
| `instructions` | 选中该 agent 期间追加到默认提示词（不替换），可写 `{selected, unselected}`。 | 可放输出格式提示，不改基础提示词；V2.6.7 已有字段。 |
| `steps` | 正数，限制一次用户输入内的模型步数；最后一步提示「tools won't run」并拒绝对话中途的工具调用（[step.ts#L130-L131](https://github.com/anomalyco/opencode/blob/3e1fc6144d7259b9b1e4669fd8cc4b202b88d537/packages/core/src/session/runner/step.ts#L130-L131)）。 | 设为 `1` 可近似「不调工具、直接回答」，但 #71929（open）报告最后一步模型仍可能调工具 → 被拒 → 以**无文本的成功**结束；且 `plan` agent 不该被架空。不建议依赖。 |
| `request.{headers, body}` | 配置层会合并（[config/plugin/agent.ts#L91-L93](https://github.com/anomalyco/opencode/blob/3e1fc6144d7259b9b1e4669fd8cc4b202b88d537/packages/core/src/config/plugin/agent.ts#L91-L93)），**但文档明确警告 V2 会话运行器尚未把它们发给模型**；源码里也未见读取点。 | 不能用来塞 `response_format` / `temperature`。 |
| 旧字段 `temperature` / `top_p` / `prompt` / `permission` / `tools` / `disable` / `maxSteps` | V2 忽略并在迁移时警告（#16 已记）。 | 不可用。 |
| 模型 `variants` / provider `request.body` | 生成参数（如 `reasoningEffort`、`thinking`、`temperature`、`text`）挂在 provider / model / variant 配置上，不是每次 `run` 可传的参数。 | 运行时不要改用户配置；`-m provider/model#variant` 只能选已有 variant。 |

**输出长度**（无 `--max-tokens` 类参数）：

- 每次主步骤的 `maxTokens` 由运行时自动算：`min(模型 limit.output 或 32000, 256000)`，再按上下文窗口减去 prompt 占用后的余量收紧，下限 1024（[model-request.ts#L61-L69](https://github.com/anomalyco/opencode/blob/3e1fc6144d7259b9b1e4669fd8cc4b202b88d537/packages/core/src/session/model-request.ts#L61-L69)、[#L104-L116](https://github.com/anomalyco/opencode/blob/3e1fc6144d7259b9b1e4669fd8cc4b202b88d537/packages/core/src/session/model-request.ts#L104-L116)、[#L508-L514](https://github.com/anomalyco/opencode/blob/3e1fc6144d7259b9b1e4669fd8cc4b202b88d537/packages/core/src/session/model-request.ts#L508-L514)）。
- 用户可在 `opencode.jsonc` 的 provider/model 上配 `limit.output`（[config/provider.ts](https://github.com/anomalyco/opencode/blob/3e1fc6144d7259b9b1e4669fd8cc4b202b88d537/packages/schema/src/config/provider.ts#L54-L57)），但运行时不应替用户改配置；单次调用能否收短只能靠 prompt 里要求「简短」，以及客户端截断。**模型实际输出长度分布待实测**。
- `--thinking` 只影响 CLI 显示：`reasoning` 事件在 `!input.thinking` 时直接不输出（[L420](https://github.com/anomalyco/opencode/blob/3e1fc6144d7259b9b1e4669fd8cc4b202b88d537/packages/cli/src/run/noninteractive.ts#L420)）；`thinking` 不进任何请求，模型是否思考由模型 / variant 决定。它**不改变 `text` 内容**，只多出 `reasoning` 事件（可能很长：#70356 报告单步 reasoning 持续 17 分钟，open）。结论：运行时**不加 `--thinking`**。

### 3.3 只靠 prompt 要求「只输出一个 JSON 对象」的可靠性

没有任何一手来源给出通过率；这只能标「待实测」（#36）。但常见失败形态与可观测信号是明确的：

| 失败形态 | 在文本里长什么样 | 客户端能否识别 | 依据 |
| --- | --- | --- | --- |
| 代码围栏包裹 | ` ```json … ``` ` | 能（去围栏） | LLM 常见行为；V1 文档为此提供 `retryCount` 校验重试 |
| 前后说明文字 | 「好的，下面是 JSON：{…} 希望有帮助」 | 能（提取首个平衡对象） | 同上 |
| 多个 JSON 对象 / 多个方案 | 两个 `{…}` 或示例 + 正解 | 只能部分识别（取第一个有风险） | 协议票需定义：多对象视为失败还是取首个 |
| 截断 | 未闭合的花括号 / 字符串 | 能（配合 `step_finish.reason == "length"` 或 `output-limit`） | [llm.ts#L478-L507](https://github.com/anomalyco/opencode/blob/3e1fc6144d7259b9b1e4669fd8cc4b202b88d537/packages/core/src/session/runner/llm.ts#L478-L507) |
| 拒答 / 只调工具 / 空回复 | 没有任何 `text` | 能（`answer == ""`） | 空回复续写后仍空 → `empty-response` 错误；但 `steps` 上限的无文本成功仍可能（#71929） |
| 用 Markdown 五段代替 JSON | 五个标题 / 编号段 | 能（L3 分段识别） | 设计文档五段式本身就是 Markdown 友好结构 |
| 思考泄漏进 `text` / 回复藏进 reasoning | 文本含「The user wants…」或为空 | 部分（空可判，泄漏难判） | #54861、#54599（open） |
| 语法有效但字段缺失 / 类型不对 | `{"concept": 123}` 或缺段 | 能（schema 校验） | — |

### 3.4 「多一步让模型修正」可行吗

- **opencode 自带的续写不是修正**：输出上限与空回复的续写只是让模型接着写，不做 JSON 校验（V2 没有可供校验的 schema）。（[llm.ts#L478-L528](https://github.com/anomalyco/opencode/blob/3e1fc6144d7259b9b1e4669fd8cc4b202b88d537/packages/core/src/session/runner/llm.ts#L478-L528)）
- **运行时再起一次 `run`（修正提示：把失败文本 + 格式要求发回去）**：技术上可行（`opencode run` 无状态、每次新会话；或 `--continue` / `-s` 续用同会话）。代价与风险：
  - 延迟翻倍：一次调用已有冷启动/模型时间，可能在 60s 预算内把「先回答后修正」挤爆（#17 默认 60s 单飞）；单次 `run` 延迟分布「待实测」。
  - 失败可能复现：同一模型对同一约束的服从度稳定，第二次仍可能带围栏或再截断。
  - `--continue` 会把第一次的完整输出放进上下文（超 4k 上下文预算、增加 token 费用；`step_finish.cost/tokens` 可核算）。
  - 仍受挂起 / 重试 / 后台等待影响（§6）。
- **建议**：不在首版契约里做第二跳；解析失败直接降级 `hint`（#17 已定「解析失败降级 `hint` 纯文本」），把失败原因记进诊断日志。若以后要加，只作为可配置的离线增强，并受与首跳同一个总截止时间约束。

---

## 4. 五段式和 `explain` / `steps` / `hint` 怎么接

### 4.1 五段式与节拍的既定口径（本仓库）

- 五段式：① 概念定位（Godot 概念 + 为什么是这个节点）→ ② 编辑器位置（在哪设置 / 点什么）→ ③ 操作步骤 / 带注释的代码 → ④ 运行后要验证什么 → ⑤ 一个建议的下一步（`docs/design/06-runtime-agent-and-work-mode.md` §6）。
- `explain` / `steps` 的 `payload` 采用五段式；解析失败降级 `kind: hint` 纯文本（#17 决议）；v3 自由回答把五段式当节拍文案骨架（#18 决议）。
- 既有 schema：`output = {kind, anchor_ref, payload, undoable_actions?}`；`beat = {id, text, focus?, code_ref?}`（`additionalProperties: false`）；`beats[].text` 定义为「当前拍的手写短注文案（单句短句）」；`code_ref` 是「指向报错/锚定代码位置的引用」（`protocol/koharu.schema.json`）。
- 节拍现状：v1 三档主题每档固定 **4 拍**，文案是 12–30 个汉字左右的单句（`addons/koharu/content/diagram_templates.json`；`docs/design/04-diagram-beats-and-memory.md`）。视图自动换行、无硬截断；漫画样式显示前 3 拍 + 收尾 1 拍（`addons/koharu/ui/koharu_diagram_view.gd` 的 `COMIC_PANEL_COUNT = 3`）。

### 4.2 用 JSON 字段承载，而不是「JSON 套 Markdown」

建议模型只输出一个 JSON 对象，运行时校验后直接映射为 `payload`。五段式本身是文本段落，不适合再塞一次 Markdown 给客户端二次解析（多一层解析失败面）。给 #38 的候选形状（字段名待 #38 定）：

```json
{
  "kind": "explain",
  "anchor_ref": "…由运行时回填，不让模型生成…",
  "payload": {
    "concept": "概念定位：这个节点 / 报错是什么，为什么是它",
    "where": "编辑器位置：在哪个面板、点哪里、改哪个属性",
    "how": "操作步骤或代码：可多行文本；代码放围栏里",
    "verify": "运行后要验证什么：看到什么算成功",
    "next": "一个建议的下一步",
    "beats": [
      { "id": "b1", "text": "先看这里：…", "code_ref": "res://player.gd:12" },
      { "id": "b2", "text": "…" }
    ]
  }
}
```

- `kind`：`explain` 以概念 + 原理为主，五段齐全但第 3 段可以很短；`steps` 以第 2 / 3 段（在哪里点、按顺序做什么）为主，第 1 段压缩成一两句。两者共用同一套字段，**建议由运行时按请求期望决定最终 `kind`，不要完全信任模型自报**（模型自报只用于一致性检查，不符按解析失败处理或按期望覆盖，#38 定）。
- `beats`：建议 3–5 拍，每拍一句短句（参考 v1 的 12–30 汉字量级）；五段每段压成一拍最自然（可把 ① 合并进 ①，或将 ③ 拆成两拍）。**把 `beats` 设计为可选**：模型给了且合格就用，缺失/超长/畸形由运行时从五段各取首句合成，并对每拍做长度上限截断（例如 40 字）。
- `code_ref`：只在运行时能拿锚点校验（与 `anchor.script` 的行号 / 路径一致）时保留，否则丢弃，避免悬空引用。
- `hint`：降级载荷建议 `payload = {text: <去围栏/去围栏外的清洁纯文本>}`，`kind: "hint"`；`anchor_ref` 永远由运行时回填。具体错误码与 `hint` 形状归 #38。
- 理由：单一 JSON 少了「先解析 JSON 再解析 Markdown」的两级失败；`beats` 独立字段让节拍可播放、可截断而不破坏五段正文；`explain` / `steps` 同构让模型只学一种输出形状。

---

## 5. 扩展点、上下文预算与长度（不重复 #34）

- **自定义 agent / skills / commands / plugins 全貌见 #34 调研**（`research/opencode-extension-points`）。从输出约束角度看，只有三件事相关：
  1. 自定义 agent 的 `system` / `instructions` 能把输出契约放进 system 层（比塞在 user prompt 里更稳）；但 agent 定义要从全局 `~/.config/opencode/agents/`、项目 `.opencode/agents/` 或 `opencode.jsonc` 的 `agents` 注入 —— 能否用临时配置目录 / 环境变量注入而不污染用户配置，由 #34 回答。
  2. skills 到每个模型步骤只把「有 description 且未禁用的技能」的 id / name / description 列给模型，正文由模型调用 `skill` 工具加载（<https://opencode.ai/docs/skills/>）。也就是说技能会**额外占上下文**，且是否加载由模型决定；五段式约束不应依赖模型自愿去读某个技能。
  3. 插件可以通过 `session.model.request` 等 hook 观察/改写请求（`packages/plugin/src/effect/session.ts#L85-L92`），但这属于「改 opencode 行为」，与 #34 的维护 / 安全结论绑定，本文不建议作为解析契约的依赖。
- **上下文 ≤4k 是运行时送出的上限，不是整次调用的上限**：opencode 还会叠加自己的基础 system prompt（`packages/core/src/session/runner/prompt/system.txt`）、工具 schema、项目指令（`AGENTS.md` 等 instructions 来源）与技能描述。自定义 agent 的 `system` 只替换基础提示词，项目指令等仍追加（<https://opencode.ai/docs/agents/>）。没有 flag 能关掉这些；运行时能做的是**把自己的 prompt 写短**（锚点摘要 + 问题 + 输出契约，契约本身控制在几行以内）。
- **prompt 长度**：长 prompt 走 stdin（#16）；Windows argv 约 32K 上限，五段式 + 输出契约远小于此，但仍建议统一 stdin。
- **`--thinking`**：见 §3.2，只影响 `reasoning` 事件显示，不影响输出文本与模型行为。

---

## 6. 延迟 / 可靠性：已知问题对归一化契约的要求

| 问题 | 状态（2026-12-23） | 对契约的含义 | 来源 |
| --- | --- | --- | --- |
| `run` 收尾挂起：`background()` 返回空数组被当真值 | **closed 2026-12-21**；v2.6.7 对未唤醒的排队输入加 2 秒宽限（`INBOX_GRACE_MS = 2000`） | 仍必须外部超时；把「超时」归一化为独立结果（#17：`error: timeout`） | <https://github.com/anomalyco/opencode/issues/72070>；<https://github.com/anomalyco/opencode/releases/tag/v2.6.7>；`noninteractive.ts#L56` |
| 后台任务无限等待：模型起的常驻 job 让 `run` 永不退出，且无「不等」开关 | **open**（2026-11-27；提议 `--background wait\|detach\|kill`，v2.6.7 的 run 参数表里没有） | 读学习模式不加 `--auto`，模型基本不会起后台 shell；但仍要外部超时；收到 `background_wait` 后最终文本可能已在流里 → 超时且已有可用文本时，运行时可选择按「已得答案 + 诊断」降级还是报错（#17 / #38 定） | <https://github.com/anomalyco/opencode/issues/66885>；<https://github.com/anomalyco/opencode/releases/tag/v2.2.6> |
| stdin 是打开管道时挂起（即使带了 message 参数） | **open**（2026-11-23，v2.1.3 报告） | 运行时 `cmd.Stdin` 要么给 `nil`、要么写 prompt 后立刻关闭；不能留一个不关闭的管道 | <https://github.com/anomalyco/opencode/issues/65887> |
| 首个 SSE 事件被缓冲时 `run` 在建会话前挂起，无输出 | **open**（2026-11-08，2.2.6 报告） | 启动阶段无事件也可能挂起；超时计时从进程启动算起，不依赖「已收到 step_start」 | <https://github.com/anomalyco/opencode/issues/62681> |
| 429 `retry-after` 很长时静默等待（有 13 小时例子） | closed（2026-10-19），模型重试机制存在 | 超时前可能只有 `retry` 事件、没有 `text`；`retry` 不能当作进度重置超时 | <https://github.com/anomalyco/opencode/issues/57049>；`noninteractive.ts` 的 `retry` 事件 |
| MCP 启动固定等 2 秒，`timeout.startup` 不延长 | open（2026-11-11） | 冷启动延迟要多估；`--agent plan` 下加载的 MCP 会拖慢 | <https://github.com/anomalyco/opencode/issues/63310> |
| 重试时失败草稿先写入输出 | **open**（2026-12-13，dev） | 必须按 `retry` 事件的 `messageID` 丢弃草稿桶；否则答案会变成「草稿 + 正解」 | <https://github.com/anomalyco/opencode/issues/70764> |
| 最终 `step_finish` / 最后文本偶尔缺失 | closed（2026-10-04 / 10-12 / 10-30）；v2.6.7 由 `reconcile` 补发 | 不要假设 `step_finish` 一定存在；截断判定在缺失时退化为「解析失败 / 长度超限」 | <https://github.com/anomalyco/opencode/issues/50514>、<https://github.com/anomalyco/opencode/issues/59652> |
| `run --format json` 间歇性 exit 0 但无输出 | closed（2026-10-11，修复即 reconcile） | 旧版本（< v2.1.x）仍可能；运行时不要仅凭 exit 0 认为有答案 | <https://github.com/anomalyco/opencode/issues/50514> |
| 最后一条 assistant 消息没有 text（本轮正文在更早的消息里） | open（2026-10-17，TUI `/copy` 场景） | 最终答案提取要有「最后一桶为空 → 回退到最后一个非空有效桶」的兜底 | <https://github.com/anomalyco/opencode/issues/56281> |
| agent `steps` 上限：最后一步仍发工具，模型调工具被拒后以**无文本的成功**结束 | open（2026-12-17，dev） | exit 0 且 `answer == ""` 是可能的；不要用 `steps` 作为输出格式保证 | <https://github.com/anomalyco/opencode/issues/71929> |
| `--format json` 缺子代理事件 / 后台完成通知 / compaction 事件 | open（#62380、#64851） | 只承诺根会话级进度；子代理期间的等待只能用 `background_wait` + 外部超时 | <https://github.com/anomalyco/opencode/issues/62380>、<https://github.com/anomalyco/opencode/issues/64851> |
| 推理模型把回复藏进 reasoning 或把思考写进 text | open（#54861、#54599；#73101） | 「空回答」与「掺思考的文本」都按解析失败 / 降级 `hint` 处理，不尝试猜 | <https://github.com/anomalyco/opencode/issues/54861>、<https://github.com/anomalyco/opencode/issues/54599> |
| 面向外部消费者缺少「回合边界」与稳定 token 导出 | open（#60278） | 回合边界由运行时自己按 `retry` / `tool_use` / `step_finish` / `messageID` 推导（§2.3），不能依赖单一「终态事件」 | <https://github.com/anomalyco/opencode/issues/60278> |
| 事件负载无上限（2.0 issue） | open（#36441） | 行长度设上限并截断保存，防止内存暴涨（#16 R12） | <https://github.com/anomalyco/opencode/issues/36441> |

**对归一化契约的硬性要求（汇总）**：① 每次 dispatch 外部计时（默认 60s 可配，从进程启动算起），到点杀进程树；② 超时 / 取消 / 非零退出 / `error` 事件 → 协议错误，不进入解析；③ 退出码 0 且无错误 → 一定产出 `explain` / `steps` / `hint` 之一，**最差也是 `hint`**；④ 空文本 → `hint`（通用兜底文案或空文本标记，由 #38 定）；⑤ 截断标记可诊断（`reason == "length"` / `output-limit`）；⑥ 只读 `stdout` 的 NDJSON，`stderr` 只做诊断。

---

## 7. 建议的解析 / 降级契约（给 #38、#42，不代替拍板）

分层、单向降级；每一层都产出**清洁文本**供下一层与 `hint` 使用。

| 层 | 触发 / 输入 | 动作 | 成功条件 | 风险 |
| --- | --- | --- | --- | --- |
| L0 运行层 | 子进程结束 | 按 §6 判定错误 / 超时 / 截断；提取最终回答文本（§2.3） | `exit == 0` 且无 `error` 事件 | 旧版空输出、`steps` 上限无文本 → 落到 L4 |
| L1 严格 JSON | 整段答案 `trim()` 后 | 直接 `json.Unmarshal` 为单个对象；要求全文无尾随非空白；校验：五段字段均为非空字符串、`beats` 若存在为 1–6 项且每项 `text` 非空、可选 `code_ref` 为字符串、`kind` 若存在 ∈ {explain, steps} | 全部满足 → 生成 `payload`，按期望定 `kind` | 模型额外字段：忽略未知字段（向前兼容）还是拒绝，由 #38 定 |
| L2 提取 JSON | L1 失败 | ① 整段被**单个**围栏块包住（可带 `json` 标签）→ 取块内再跑 L1；② 否则从首个 `{` 起做字符串感知的括号配对，若恰好只有一个顶层对象且其后无第二个 `{` 开头的候选 → 取其子串跑 L1 | 提取到的对象通过 L1 校验 | 正文里带花括号的代码示例可能被误抓 → 要求「恰好一个候选」；多于一个候选按失败处理，不猜 |
| L3 Markdown 五段 | L1 / L2 均失败 | 按编号或标题关键词（概念 / 位置 / 步骤·代码 / 验证 / 下一步）切 5 段；要求 5 段齐全且非空 | 可映射成 `payload`；`beats` 由运行时各段取首句合成 | 标题词不固定、代码块里出现同名标题 → 需要只认行首标记；**此层可观测性最差，建议 #38 评估是否保留** |
| L4 `hint` 降级 | 以上均失败，或截断且 JSON 无效，或空回答 | `kind: "hint"`；`payload.text` = 答案原文（去围栏、去首尾空白、去掉 `reasoning`，按上限截断） | 总能成功（除 L0 错误） | 丢失五段结构；截断的残缺 JSON 直接作为纯文本展示可能难看 → 截断时优先展示已可读的前文 |

补充规则（建议）：

- **截断优先降级**：`truncated == true` 且 L1/L2 失败 → 直接 L4，不去 L3（半截 Markdown 同样不可靠）；若截断但 JSON 完整通过校验，可用但记诊断。
- **不信任模型给的 `anchor_ref` / 路径**：`anchor_ref` 一律运行时回填；`code_ref` 与锚点不符时删除。
- **长度护栏**：`payload` 各段、每拍文案、`hint` 文本都设上限（例如每拍 ≤ 40 字、`hint` ≤ 2000 字），超长截断加省略号并记诊断。
- **诊断信息**（不进协议 `output`，进运行时日志）：退出码、是否截断、`retry` 次数、`step_finish.tokens/cost`、走了哪一层、原始答案长度。取证不必保留全文（隐私）。
- **prompt 侧的输出契约**（运行时拼进 stdin prompt 的固定尾巴，建议 ≤ 8 行）：只输出一个 JSON 对象、不要围栏、不要额外文字、键名固定、每段控制长度、不知道就写「不确定」而不是编造；若 #34 允许注入自定义 agent，把同一段放进 `system` 并保留 prompt 内短提示做双保险。
- **`lint` 风险**：L1 的「全文即 JSON」要求对推理型模型偏严；如果 #36 实测发现它们总带围栏或前后语，可以不改分层，干脆默认 L2（提取）优先，但记录降级原因供观察。

---

## 8. 给下游票的衔接点

- **#38（协议 schema）**：定义 `explain_payload` / `steps_payload` / `hint_payload`（五段字段名、`beats` 是否必填、`hint` 的 `payload.text`、长度约束、错误码里「解析失败」是否独立于「运行失败」）。本文 §4.2 / §7 是候选。
- **#42（适配器契约）**：采用 §2.3 的累积算法与 §7 的分层；超时 / 取消 / 错误的归一化沿用 #16；诊断记录 `finish reason`、`retry`、`tokens/cost`、降级层级。
- **#36（实测）**：验证 §9 清单，尤其是真实模型的 JSON 服从率、截断表现、重试草稿与补偿尾段的实际形状。

---

## 9. 待实测清单（交 #36）

- [ ] 真实模型（至少 2–3 家 / 有无推理）对「只输出一个 JSON 对象」的服从率与典型偏离：围栏、前后语、多对象、Markdown 五段、拒答。
- [ ] `--agent plan --format json` 在典型报错 / 选区疑问上的实际事件序列：是否调工具、`step_start/step_finish` 次数、token / 耗时分布（对 60s 预算）。
- [ ] `text` 是否经常只由 `reconcile` 在 idle 后补发；`part.id` 是否出现「实时 + 投影」两套；是否存在非前缀改写的丢字。
- [ ] 流式失败重试（#70764）在真实 provider 断连下的流形状：`retry.messageID` 与草稿桶、成功桶的 `messageID` 对应关系。
- [ ] 截断场景：超长输出触发 1–2 次续写时的消息拼接；两次后仍超限时的 `error.type` / 退出码 / 是否已有部分 `text`。
- [ ] `steps: 1` 的自定义 agent 是否稳定产出「无工具文本」，还是复现 #71929（最后一步无文本成功）。
- [ ] 自定义 agent 的 `request.body` 是否确实未下发（文档说法 vs 实际抓包）。
- [ ] `--thinking` 下 `reasoning` 事件体积与耗时；推理模型（DeepSeek / Gemini 等）是否出现回复藏在 reasoning 或思考泄漏进 `text`。
- [ ] 后台任务 / 挂起类问题在 Windows 与 v2.6.7 下的复现：#66885、#65887、#62681、#57049（429 长等待）。
- [ ] `AGENTS.md` / 项目指令 / skills 在只读学习目录里给单次调用额外增加多少 token（验证「≤4k 只是我方输入」的影响量级）。

---

## 10. 来源索引

官方文档（访问日期 2026-12-23；Markdown 版在 URL 后加 `.md`）：

- <https://opencode.ai/docs/llms.txt> — V2 文档索引（无 structured output 页面）。
- <https://opencode.ai/docs/agents/> — 自定义 agent：`system` 替换基础提示词、`instructions`、`steps`、`request.body` 暂不下发的警告、V1 旧字段弃用。
- <https://opencode.ai/docs/skills/> — 技能列表只给 id/name/description，正文由 `skill` 工具加载。
- <https://opencode.ai/docs/commands/> — 命令模板（未作为本次候选，仅参考）。
- <https://opencode.ai/docs/cli/commands/> — `run` 命令参考。
- <https://opencode.ai/docs/migrate-v1/> — V1 字段弃用清单（`temperature`、`top_p`、`prompt`、`tools`、`disable`、`maxSteps` 等）。

源码（`anomalyco/opencode` @ `3e1fc6144d7259b9b1e4669fd8cc4b202b88d537`）：

- `packages/cli/src/run/noninteractive.ts` — `text()` 累计快照与增量（#L408-L441）、`emit`（#L396）、`reconcile`（#L629）、`partID` / `projectedPartID`（#L701-L707）、`finalError`（#L343）、`background()` 与 `INBOX_GRACE_MS`（#L56、#L192）、`retry` / `background_wait` / `error` 事件发射。
- `packages/cli/src/commands/commands.ts#L452-L470` — `run` 的 `--format`、`--thinking`（「Show thinking blocks」）。
- `packages/cli/src/run/run.ts` — `run` 输入组装（`thinking` 只传给渲染器）。
- `packages/core/src/session/runner/llm.ts` — 步上限提示、`CONTINUE_AFTER_OUTPUT_LIMIT` / `CONTINUE_AFTER_EMPTY_RESPONSE`、`OutputLimit` / `EmptyResponse` 续写（#L478-L528）、`freshAssistant` 换消息（#L462-L477）。
- `packages/core/src/session/runner/step.ts#L405`、`#L423` — 重试换新 assistant 消息；`finish=="stop"` 且无可见输出 → `EmptyResponse`；最后一步拒绝工具（#L130-L131）。
- `packages/core/src/session/model-request.ts#L61-L69`、`#L104-L116`、`#L508-L514` — 输出上限默认值（32k / 256k / 下限 1024）与 `maxTokens` 计算。
- `packages/core/src/session/prompt.ts#L20-L28`、`packages/schema/src/prompt-input.ts#L28-L33` — V2 prompt 输入字段（无 `format`）。
- `packages/schema/src/agent.ts#L27-L43`、`packages/schema/src/config/agent.ts` — V2 agent 字段。
- `packages/core/src/config/plugin/agent.ts#L91-L93` — `request` 仅合并，未见下发点。
- `packages/schema/src/v1/session.ts#L44`、`#L65-L79`、`#L338`；`services/site/src/docs/v1/content/sdk.mdx` — V1 结构化输出（`format: {type:"json_schema"}`、`StructuredOutput` 工具、`StructuredOutputError`）。
- `packages/ai/src/schema/options.ts#L415` — `structuredOutput?: boolean` 是端点兼容性描述。
- `packages/plugin/src/effect/session.ts#L85-L92` — `session.model.request` hook（扩展面，详见 #34）。
- `packages/core/src/session/message-updater.ts#L309-L316` — 文本块按消息追加 / 更新。

本仓库：

- `docs/design/06-runtime-agent-and-work-mode.md` §3 / §6 — #17 决议、五段式、归一化降级 `hint`、上下文 ≤4k。
- `docs/design/04-diagram-beats-and-memory.md` — 节拍交互与 v1 固定 4 拍。
- `protocol/koharu.schema.json`、`protocol/README.md` — `output` / `beat` / `diagram_payload` 与版本表。
- `addons/koharu/content/diagram_templates.json`、`addons/koharu/ui/koharu_diagram_view.gd` — v1 节拍文案量级与渲染约束。

Release Notes / Issue：

- <https://github.com/anomalyco/opencode/releases/tag/v2.6.7> — 2 秒收件箱宽限，修复 `run` 在未唤醒排队输入上挂起。
- <https://github.com/anomalyco/opencode/releases/tag/v2.2.6> — 后台任务等待无时限、`--archived`、SIGTERM→143。
- <https://github.com/anomalyco/opencode/issues/65530> — V2 Session API 结构化输出功能请求（open）。
- <https://github.com/anomalyco/opencode/issues/70764> — 重试时失败草稿写入输出（open）。
- <https://github.com/anomalyco/opencode/issues/71929> — `steps` 上限最后一步仍发工具、可能无回复（open）。
- <https://github.com/anomalyco/opencode/issues/66885> — 后台任务无限等待（open）。
- <https://github.com/anomalyco/opencode/issues/65887> — stdin 打开管道导致挂起（open）。
- <https://github.com/anomalyco/opencode/issues/62681> — 首个 SSE 被缓冲时挂起（open）。
- <https://github.com/anomalyco/opencode/issues/72070> — 空数组当真值导致收尾挂起（closed 2026-12-21）。
- <https://github.com/anomalyco/opencode/issues/62380>、<https://github.com/anomalyco/opencode/issues/64851> — JSON 流缺子代理 / 后台完成 / compaction 事件（open）。
- <https://github.com/anomalyco/opencode/issues/56281> — 最后一条 assistant 消息无 text（open）。
- <https://github.com/anomalyco/opencode/issues/50514>、<https://github.com/anomalyco/opencode/issues/59652> — 空输出 / 缺最终 `step_finish`（closed）。
- <https://github.com/anomalyco/opencode/issues/42238> — 压缩内部文本混入 `text` 事件（closed 2026-10-19）。
- <https://github.com/anomalyco/opencode/issues/57049>、<https://github.com/anomalyco/opencode/issues/63310> — 重试等待 / MCP 启动等待（前 closed，后 open）。
- <https://github.com/anomalyco/opencode/issues/46735>、<https://github.com/anomalyco/opencode/issues/67717> — V1 结构化输出的已知脆弱点（closed）。
- <https://github.com/anomalyco/opencode/issues/54861>、<https://github.com/anomalyco/opencode/issues/54599>、<https://github.com/anomalyco/opencode/issues/73101> — reasoning 与 text 混淆（open）。
- <https://github.com/anomalyco/opencode/issues/60278>、<https://github.com/anomalyco/opencode/issues/36441>、<https://github.com/anomalyco/opencode/issues/70356> — 回合边界 / 负载边界 / 超长 reasoning（open）。
