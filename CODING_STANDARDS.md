# CODING_STANDARDS.md

> 给**代码审查**（Standards 轴）读的判断标准，不放进实现者的默认上下文。
> 机械可查的项（语法/类型、GUT、`Color("` 字面量）由 `bash tools/check.sh` 兜底；下面这些是审查时要盯的判断项。
> 领域词汇以 `GLOSSARY.md` 为准，设计依据见 `docs/adr/` 与 `docs/design/`。

1. **文案与模板进内容数据，不进 UI 代码。**
   面向用户的文字（第一拍短句、收起句、控制条标签、类别中文名、节拍文案、提示语）放在 `addons/koharu/content/*.json`，由 `KoharuErrorClassifier` / `KoharuDiagramBuilder` / 主题层读出来。控制台日志（`push_warning` / `push_error` 里的说明）不算面向用户文案。
   - 审查动作：在 `addons/koharu/ui/` 或 `core/` 看到中文字符串字面量被显示到界面，要求移进内容数据；新增同类文案优先加内容键。
   - 文案语气：不用感叹号，不用「主人」「您」「让我来帮你」，一句尽量短（见 `docs/content/v1-error-copy.md`）。

2. **颜色只从 `KoharuTheme` token 来。**
   调色板、深/浅两套语义色、角色材质色、从 `base_color` 派生的中性色/阴影，都只住在 `addons/koharu/core/koharu_theme.gd`；UI 与渲染代码只取 `theme.color(KoharuTheme.TOKEN_*)`。主题里也不要纯黑纯白（阴影同样从 `base_color` 派生）。`Color.WHITE` 做 `modulate` 基线、`_with_alpha` 调透明度不算硬编码色。
   - 审查动作：theme 之外出现 `Color(r, g, b)` 字面量或十六进制色值即要求收回 theme；新增 token 必须 `koharu_` 前缀并被 `is_known_token` 覆盖（可被角色包 `theme_token_overrides` 覆盖）。

3. **状态只有一个主人，默认值只有一份。**
   - `render_target_update_mode` 只由 `KoharuCorner` / `KoharuUpdateStateMachine` 写，`KoharuCharacterStage` 只负责怎么渲染。
   - 节拍索引与自动播放时钟只归 `KoharuBeatPlayer`；重复键与冷却只归 `KoharuPresenceBudget`；分类规则只在内容数据。
   - 默认映射/预设/字体列表不要在多个文件各抄一份：共享常量或共用数据源。
   - 审查动作：同一属性两处赋值、默认值两处维护、看起来像「顺手再兜一次」的分叉逻辑，要求合并到唯一归属。

4. **隐藏 = 彻底安静，不补放旧内容。**
   `koharu/character_visible = false` 时：停止渲染（`UPDATE_DISABLED`）、清掉轻动姿态、事件丢弃且不占用出场预算、图示收起、不在解除隐藏后重放隐藏期间的第一拍/旧短句。只有隐藏前已经展示且仍然有效的状态可以在解除隐藏后回来。新报错命中第一拍时作废旧图示缓存，下次展开从第 1 拍讲新报错。角落常驻入口（如小本子小丸）与角落短句一起隐藏；用户主动唤出的浮层/窗口（问句卡、小本子面板、回放、轻提示、小春设置窗口）不随隐藏消失，对应快捷键仍可用。

5. **协议严格按 schema 输出。**
   v1 锚点/输出字段必须是 `protocol/koharu.schema.json` 已声明的子集；缺省可选字段不写；reserved 字段（`undoable_actions`、`hint`、`steps`、`explain`，以及未实现的锚点对象）只在 schema 里声明，**不写入 v1 输出**；`error.category` 只取分类器定义的 5 类 + `fallback`；占位符 `{name}` / `{expected}` / `{actual}` 必须被填掉（拿不到填「这个」）。

6. **浮层要有礼貌（非模态、不抢焦点、不阻塞无关输入）。**
   自绘控件（`KoharuCorner` / `KoharuDiagramView`）不允许 `AcceptDialog` / `Popup` / `Window` / 可聚焦子控件；`focus_mode = NONE`；鼠标只在自身可见矩形内 `STOP`，其余 `IGNORE`；键盘快捷键只在图示展开时拦截下一拍 / 重播 / 收起（默认 `Space` / `R` / `Esc`），展开/收起切换与自动播放默认用带修饰键的组合（`Ctrl+Alt+K` / `Ctrl+Alt+P`）避免抢普通打字键，键位均在「项目 → 工具 → 小春设置…」窗口里录制修改（清空即停用该键）；图示贴着报错行展开且不遮住那一行，定位不可得才退到角落小春旁。

7. **只加被用到的 API（不要投机抽象）。**
   公开方法/信号/常量以生产路径或同票验收契约为由存在；仅测试使用的访问器必须是真的布局/状态查询（例如 `get_control_rect`、`beat_state`、`tag_rect`），不是内部细节镜像（把自绘控件私有文本字段原样返回的 getter 不算）。审查时直接指出：没有调用方的 getter、没人连的信号、未用常量、为未来主题预埋的通用参数——删掉，等真正需要时再加。票面验收明确要求留给后续票的最小接口（例如 #24 `replay_plan.has_beats` 留给 #25 节拍回放）不算投机：只在注释与评审说明里指向后续票，不提前扩形状。

8. **内容目录完整、可迭代。**
   五类报错 + 兜底在每档主题下都要产出完整 4 拍（每拍有非空文案与合法 `focus`，关键拍有 `code_ref`）；分类规则改动必须同时看 `docs/content/v1-error-copy.md` 的样例与优先级；测试要遍历全部类别而不是只测一类。

9. **浮层像素度量不写死（缩放不变量）。**
   图示与角落短句的所有像素度量（字号、内边距、圆角、偏移、半径、曲线控制点、书签 / 提示行 / 收束句几何）都来自随 `_ui_scale` 重排的度量（`BASE_*` 基数 + 运行时缩放变量，或经 `_ui_scale` 换算）；`_draw_*` / `_layout_*` 里不写死像素数，否则非 1.0 缩放下会错位（#29 曾漏掉书签丝带、收束句圆点、漫画曲线与对照高亮）。
   - 审查动作：在 `koharu_diagram_view.gd` / `koharu_corner.gd` / 小本子浮层等绘制或布局函数里看到裸像素字面量（比例系数如 `* 0.5`、角度、循环次数、透明度除外），要求改走缩放度量并补 1.5× 的布局断言或截图核对；即使写成 `40.0 * _ui_scale` 这样的缩放算式，基数也要先命名常量（如 `MIN_LIST_HEIGHT`、`LINE_END_MARGIN`）。

## Go 运行时（`runtime/`）判断项

> Go 代码的机械项（`gofmt`、`go vet`、`go test`）由 `tools/check.sh` 第 5 步兜底；以下交给审查判断（环境事实与测试先例见 `docs/agents/go-env.md`）：

10. **协议终态不依赖 adapter 配合。** 超时 / 取消 / 连接关闭由运行时的 ctx 与状态机驱动，adapter 只当可被放弃的 goroutine：到点先回终态并释放单飞，adapter 迟到的结果只记元数据日志（`response_ignored`）。不要同步等 adapter 返回后才检查 `ctx.Err()`，也不要在调用 `cancel()` 之后才读 `ctx.Err()`。
11. **日志、错误与诊断永不带用户内容。** 只记 request id、耗时、错误码、生命周期等元数据；token、问句、回答、锚点 / 代码片段、会话正文、凭证不传给日志。`error.payload.message` 只取 `protocol.ErrorCode.DefaultMessage()` 的安全文案，不拼原始 err 文本。
12. **同一事实只有一份来源。** 协议版本号、缺省程序名、错误码集合与安全文案、Go 版本下限校验等只在所属包或公共脚本定义一次；不要在 `version`、`protocol`、`server`、`check.sh`、`build-runtime.sh` 各维护一份。
