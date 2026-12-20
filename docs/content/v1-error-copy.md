# v1 报错分类规则与三档图示文案表

> 用途：v1「报错时的角落同学」的规则/模板取材（对应票 #3–#6）。分类器按 §1 把 `Logger` 收到的编辑器进程内 error 归到 5 类 + 通用兜底；#4–#6 用 §3 的文案作三档图示主题（便签 / 漫画 / 对照）各 4 拍的默认内容。
> 文案气质：邻家同学轻声说话。**不用感叹号，不用「您」「主人」「让我来帮你」**；一句尽量短（≤ 18 字）；先指路、不责备、不劝。
> 花括号 `{name}`、`{expected}`、`{actual}` 等是占位符，实现时从报错文本/分类器提取填充；拿不到就换成「这个」或省略。本表是默认口径，实现时可按真实报错样本微调措辞，但不改拍数与语气规矩。

## 1. 分类规则（按优先级自上而下匹配，命中即停）

输入取 `Logger._log_error` 的 `code` / `rationale`（或 `error.message`）拼成文本，**不区分大小写**匹配。`error_type = warning` 不进入分类（v1 不主动触发 warning）。

| 优先级 | `category` | 中文名 | 匹配线索（正则 / 关键词） | 三个可能方向（给「路径感」用） |
|---|---|---|---|---|
| 1 | `parse_syntax` | 解析 / 语法错误 | `parse error`、`unexpected token`、`unexpected "`、`expected .*(found\|end)`、`unclosed`、`unmatched` | ① 括号 / 引号没配对 ② 上一行结尾漏了符号（报错常落在下一行） ③ 字符串或缩进把语句切断了 |
| 2 | `undeclared_missing_member` | 未声明标识符 / 找不到成员 | `not declared in the current scope`、`not found in base`、`has no member`、`cannot find member`、`invalid access to property or key`、`nonexistent function`、`could not find type`、`not found in the current scope` | ① 名字拼错（大小写 / 下划线） ② 还没声明就用了（变量 / 函数 / 信号） ③ 不在作用域里（别的函数里 / 需要 `self.` 或 `$` 路径） |
| 3 | `type_mismatch` | 类型不匹配 | `cannot assign a value of type`、`cannot pass a value of type`、`cannot return value of type`、`cannot convert`、`type mismatch`、`is not a valid type` | ① 值和变量类型对不上 ② 函数参数 / 返回值类型对不上 ③ 要显式转换（`str()` / `int()` / `as`）或换类型 |
| 4 | `call_argument` | 参数 / 调用错误 | `too many arguments`、`too few arguments`、`expected at most`、`expected at least`、`invalid argument`、`cannot call non-callable`、`invalid call` | ① 参数个数不对 ② 参数的顺序或类型不对 ③ 调用的不是函数（或对象为空） |
| 5 | `resource_engine` | 资源加载 / 引擎错误 | `failed loading resource`、`cannot open file`、`can't open file`、`error opening file`、`failed to load`、`no loader found`、`does not exist`（且含 `res://`） | ① 路径拼错 / 大小写不对 / 文件被移走 ② 资源格式不对或导入失败 ③ 依赖的脚本或资源缺失 |
| 兜底 | `fallback` | 通用兜底 | 未命中以上任何一类 | ① 先看报错指出的文件和行 ② 再看这一行和它上一行在做什么 ③ 把报错完整记下来，回头一起看 |

**编辑器内可复现样例（实现时做冒烟 / 测试样例）**

| 类别 | 样例（GDScript / 报错文本） |
|---|---|
| `parse_syntax` | `func _ready(:` → `Parse Error: Expected end of statement, found ":"` |
| `undeclared_missing_member` | `func _ready(): Pot.get_child(0)` → `Identifier "Pot" not declared in the current scope.` |
| `type_mismatch` | `var hp: int = "十"` → `Cannot assign a value of type "String" to variable of type "int".` |
| `call_argument` | `heal(5, 3)`（定义 `func heal(n):`）→ `Too many arguments for "heal()" call. Expected at most 1 but received 2.` |
| `resource_engine` | `load("res://textures/Leaf.png")`（实际文件 `leaf.png`）→ `Failed loading resource: res://textures/Leaf.png` |
| `fallback` | 任意未命中上述模式的其他 error |

> 说明：原型里的 `Invalid call. Nonexistent function 'get_child' in base 'Nil'` 属于**运行期**报错，`Logger` 捕不到，只作视觉与语气参照，不进 v1 样例。

## 2. 三档图示主题的 4 拍骨架（三档共享）

| 拍 | 便签（`note`，默认） | 漫画（`comic`） | 对照（`contrast`） |
|---|---|---|---|
| 1 | 箭头指报错 token + 便签「先看这里」 | 第 ① 格（起点 / 现场） | 左卡「✕ 现在这样」 |
| 2 | 第二张便签：关键线索 | 第 ② 格（发生了什么） | 右卡「✓ 应该这样」 |
| 3 | 第三张便签：「所以 …」根因 / 方向 | 第 ③ 格（所以卡住）+ 长曲线锚回报错行 | 中间「差在这」+ diff 行强调高亮 |
| 4 | 无纸手写收束句 | 强调框回第 ① 格 + 收束句 | 收束句 |

当前拍 = 强调色焦点，已读拍 0.55 透明度，未读隐藏。`focus` 建议取值：便签 `code_token` / `sticky_2` / `sticky_3` / `freehand`；漫画 `panel_1` / `panel_2` / `panel_3` / `panel_1`；对照 `card_left` / `card_right` / `diff` / `freehand`。

> 漫画的格标题取各类别「（三格：① … ② … ③ …）」里的三个词；两格之间另有 2–4 字的格间小字（如「读到这儿」「对不上」）。两者都不进协议输出，与各拍文案一起落在 `addons/koharu/content/diagram_templates.json` 的 `panel` / `gap` 字段。
> 对照的三个标签（`✕ 现在这样` / `✓ 应该这样` / `差在这`）在主题的 `chips` 里；左右卡的代码行与第 3 拍要高亮的差异片段落在各类别模板的 `code` / `mark` 字段，同样不进协议输出（`KoharuDiagramBuilder.beat_labels()` 按类别取出）。

## 3. 文案表（5 类 + 兜底 × 三档，每档 4 拍）

### 3.1 `parse_syntax` 解析 / 语法错误

**便签**
1. 先看这里。解析器读到这儿，读不下去了。
2. 它说：这行本来到这儿该结束了，却多出来一个符号。
3. 多半是括号或引号没配对，或者上一行漏了个符号。
4. 先回上一行，把括号和引号补齐。

**漫画**（三格：① 这行代码 ② 读到意外符号 ③ 配不上对）
1. 第 ① 格：这行看着挺正常。
2. 第 ② 格：它读到一个不该出现的符号。
3. 第 ③ 格 + 曲线锚回报错行：配不上对，所以卡在这儿了。
4. 回第 ① 格：先看这一行的括号和引号。

**对照**
1. 左卡 `✕ 现在这样`：`func _ready(:`（脚注：括号没配好）
2. 右卡 `✓ 应该这样`：`func _ready():`（脚注：括号成对出现）
3. 差在这：一个括号没闭上（高亮 `(:` → `():`）
4. 先把这一行的括号数一遍。

### 3.2 `undeclared_missing_member` 未声明标识符 / 找不到成员

**便签**
1. 先看这里。它不认识这个名字。
2. 它去找「{name}」，可在当前作用域里没找到。
3. 多半是拼错了，或者还没声明就用了。
4. 先把名字拼对，或者先声明它。

**漫画**（三格：① 这个名字 ② 去作用域里找 ③ 没找着）
1. 第 ① 格：你写下的名字。
2. 第 ② 格：它去作用域里找了一圈，没有同名的。
3. 第 ③ 格 + 曲线锚回报错行：找不到，所以停在这行。
4. 回第 ① 格：先看这个名字有没有拼对。

**对照**
1. 左卡 `✕ 现在这样`：`Pot.get_child(0)`（脚注：没有叫 Pot 的东西）
2. 右卡 `✓ 应该这样`：`$Pot_01.get_child(0)`（脚注：名字对上场景里的节点）
3. 差在这：名字没对上
4. 先对名字，再看它在不在作用域里。

### 3.3 `type_mismatch` 类型不匹配

**便签**
1. 先看这里。它说两边的类型对不上。
2. 左边要的是「{expected}」，右边给的是「{actual}」。
3. 要么换值，要么换类型，要么显式转换一下。
4. 先看等号两边的类型。

**漫画**（三格：① 这个值 ② 这儿要的 ③ 对不上）
1. 第 ① 格：这个值是 {actual}。
2. 第 ② 格：这个位置要的是 {expected}。
3. 第 ③ 格 + 曲线锚回报错行：类型对不上，所以报错。
4. 回第 ① 格：先看这个值是哪种类型。

**对照**
1. 左卡 `✕ 现在这样`：`var hp: int = "十"`（脚注：字符串塞进了 int）
2. 右卡 `✓ 应该这样`：`var hp: int = 10`（脚注：类型对上了）
3. 差在这：类型不一样
4. 先对齐两边的类型。

### 3.4 `call_argument` 参数 / 调用错误

**便签**
1. 先看这里。它在说这次调用对不上。
2. 它要的参数，和你给的对不上：个数或类型。
3. 先把调用和函数定义放一起对一遍。
4. 对一下定义要几个、是什么类型。

**漫画**（三格：① 定义 ② 调用 ③ 对不上）
1. 第 ① 格：函数定义写着要几个参数。
2. 第 ② 格：你这次传了几个。
3. 第 ③ 格 + 曲线锚回报错行：数目对不上，所以报错。
4. 回第 ① 格：先数一下定义要几个。

**对照**
1. 左卡 `✕ 现在这样`：`heal(5, 3)`（脚注：多给了一个）
2. 右卡 `✓ 应该这样`：`heal(5)`（脚注：刚好对上定义）
3. 差在这：参数个数不对
4. 先数参数，再对类型。

### 3.5 `resource_engine` 资源加载 / 引擎错误

**便签**
1. 先看这里。它在找这个文件，没找到或读不了。
2. 先核对路径：拼写、大小写、后缀、在不在 `res://` 里。
3. 路径没问题的话，看它是不是导入失败了。
4. 先确认文件在不在，再看导入。

**漫画**（三格：① 报错里的路径 ② 去文件系统找 ③ 没找到 / 读不了）
1. 第 ① 格：报错里写的路径。
2. 第 ② 格：去文件系统里一找，没有，或者打不开。
3. 第 ③ 格 + 曲线锚回报错行：资源没加载上，所以报错。
4. 回第 ① 格：先看路径的拼写和大小写。

**对照**
1. 左卡 `✕ 现在这样`：`res://textures/Leaf.png`（脚注：大小写和文件不一致）
2. 右卡 `✓ 应该这样`：`res://textures/leaf.png`（脚注：和文件完全一致）
3. 差在这：大小写不一样
4. 先把路径对到文件上。

### 3.6 `fallback` 通用兜底

**便签**
1. 先看这里。它把这处标出来了。
2. 读一遍这句报错：说的是哪个文件、哪一行。
3. 再看这一行和它上一行在做什么。
4. 先把这条记下来，回头一起看。

**漫画**（三格：① 哪一行 ② 它在说什么 ③ 先从这里查）
1. 第 ① 格：报错指到的位置。
2. 第 ② 格：把报错原句摆出来。
3. 第 ③ 格 + 曲线锚回报错行：先从这里查起。
4. 回第 ① 格：先看这一行。

**对照**
1. 左卡 `✕ 现在这样`：报错现场（脚注：这一行现在这样）
2. 右卡 `✓ 应该这样`：可以先去核对的两处（脚注：逐条对过去）
3. 差在这：哪一处对不上
4. 一条一条核过去。
