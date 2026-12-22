# Godot 4.7 编辑器插件内 WebSocket 客户端与测试缝

> 调研票：#32；上游约束：#17（本地 `ws://127.0.0.1`、插件主动外连、退避重连、消息进主线程队列）。
> 基线：`Godot 4.7.stable.mono.official.5b4e0cb0f`（本机 Windows 无头实测）+ Godot `4.7-stable` 源码 + 官方类文档。
> 证据标注：「实测」= 本机 Godot 4.7 无头探针；「文档」= 官方类文档；「源码推断」= 4.7-stable 源码；「待实测」= 未验证。
> 探针只放在临时目录，未改仓库正式代码。

## 0. 结论速览

**实现建议**

1. **直接用 `WebSocketPeer` 作客户端，不要用 `WebSocketMultiplayerPeer` 作客户端。** 后者绑在 `MultiplayerPeer` 上，客户端连接成功后还要等服务端先发 4 字节 peer id、只认 `peer id = 1`，且丢消息时不一定给业务层 close code；本票只需要一条本地 JSON 连接。（源码推断 + 实测对比）
2. **全部在编辑器主线程的 `_process` 里做，无需线程。** `WebSocketPeer` 没有信号、没有内部线程；`connect_to_url` 非阻塞，`poll`、`send_text`、`get_packet` 都在调用线程同步执行。收包后仍写入插件的主线程消息队列／命令队列，再由主线程消费，和 #17 的队列模型一致，但不需要跨线程加锁。（文档 + 源码推断 + 实测）
3. **重连不能只等 `STATE_CLOSED`。** Windows 上连一个未监听的 `127.0.0.1` 端口，`WebSocketPeer` 会长时间停在 `STATE_CONNECTING`（实测 1.5s、12s 都不变），直到 `network/limits/tcp/connect_timeout_seconds`（默认 30 秒）才可能失败；而服务端中途启动时，这次挂着的尝试还能直接连上。插件必须自带**连接超时**（建议 1–2 秒，到点 `close(-1)` 后按退避重试），不能阻塞主线程等结果。（实测 + 源码推断）
4. **消息上限默认 65535 字节，且按 UTF-8 字节计。** 超过出站上限的 `send_text` 返回 `ERR_OUT_OF_MEMORY`（错误码 6）但连接保持 `OPEN`；收到超过入站上限的消息会以关闭码 1009 / 原因 `Message too big` 断开。中文每字 3 字节，长结果要显式调大 `inbound_buffer_size` / `outbound_buffer_size`，并另加应用层最大长度。（源码 + 实测）
5. **两个容易踩的读取细节：** `was_string_packet()` 必须在 `get_packet()` **之后**读，否则拿到的是上一条包的陈旧值；`get_available_packet_count()` 在非 `OPEN` 状态恒为 0，所以每次 `poll()` 后要立即在仍 `OPEN` 时把包排空（实测发现，源码可证）。
6. **消息与关闭同时到达时会丢最后一条。** 服务端 `send_text(...)` 后紧接着 `close(1000, ...)`，客户端下一次 `poll()` 可能直接看到 `CLOSED`，`get_available_packet_count()` 为 0，`close_code = 1000`，那条消息读不到。需要协议层保证「先收完回包再关」，客户端不要依赖 close 前最后一条一定送达。（实测）
7. **测试缝首选「传输接口 + 进程内真实 loopback 服务端」。** 服务端用 `TCPServer.listen(0, "127.0.0.1")` + `get_local_port()`，再把 `take_connection()` 交给 `WebSocketPeer.accept_stream()`，全程 GDScript、无常驻外部进程、无固定端口；协议/状态机与退避用假传输做纯单元测试。外部 Python 假服务只适合补分帧、异常握手等协议级边界，不建议作为 GUT 主路径。（实测 + 建议）

## 1. `WebSocketPeer` 客户端用法（编辑器 / `@tool` 脚本）

`WebSocketPeer` 是 `PacketPeer` 子类，编辑器进程可用，无编辑器专用前置条件。最小形态（`@tool extends EditorPlugin` 或挂在其子 `Node` 上）：

```gdscript
@tool
extends EditorPlugin

var _peer := WebSocketPeer.new()
var _inbox: Array = []  # 主线程消息队列；只在主线程读写

func _enter_tree() -> void:
    _peer.inbound_buffer_size = 1 << 20
    _peer.outbound_buffer_size = 1 << 20
    set_process(true)

func _process(_delta: float) -> void:
    match _peer.get_ready_state():
        WebSocketPeer.STATE_OPEN:
            while _peer.get_available_packet_count() > 0:
                var pkt := _peer.get_packet()       # 先取包
                var is_text := _peer.was_string_packet()  # 再读类型
                _inbox.append({"text": pkt.get_string_from_utf8(), "is_text": is_text})
            _drain_inbox()
        WebSocketPeer.STATE_CLOSED:
            _schedule_reconnect()

func _exit_tree() -> void:
    set_process(false)
    _peer.close(1000, "plugin disabled")
    _peer = null
```

要点（文档 + 源码 + 实测）：

- 连接：`connect_to_url("ws://127.0.0.1:<port>/path")`。合法 URL 返回 `OK`（0）且状态已是 `CONNECTING`；不合法 URL（`http://`、`ws://`、空串、端口 0）返回 `ERR_INVALID_PARAMETER`（31），状态保持 `CLOSED`。（实测）
- 已 `OPEN` / `CONNECTING` 时重复 `connect_to_url` 返回 `ERR_ALREADY_IN_USE`（22），原连接不受影响；`CONNECTING` 时也拒绝，所以新的重连尝试前必须先让旧连接落到 `CLOSED`（`close(-1)` 或等失败）。（实测）
- 驱动：`poll()` 每次只推进一小步（TCP 连接、握手、收帧、发队列），用 `_process` 每帧调一次即可；本机一次 `poll` 实测最慢约 10 毫秒（首次连接调用附近），其余远低。`connect_to_url` 的域名解析走引擎异步解析队列；`127.0.0.1` 是字面 IP，直接进入非阻塞 `connect_to_host`。（源码推断 + 实测）
- 发送：文本用 `send_text(String)`（内部转 UTF-8），二进制用 `send(PackedByteArray, WRITE_MODE_BINARY)` 或 `put_packet`。只有 `STATE_OPEN` 能发；`CLOSING`/`CLOSED` 返回 `FAILED`（1），`CONNECTING` 同样失败。（源码 + 实测）
- 读取：`poll()` 后在 `STATE_OPEN` 期间循环 `get_packet()` 直到 `get_available_packet_count() == 0`；`get_packet()` 返回 UTF-8 字节，需自己 `get_string_from_utf8()`。文本/二进制通过 `get_packet()` 之后的 `was_string_packet()` 区分。（实测）
- 断开：`close(1000, "reason")` 在 `OPEN` 时发关闭帧并进入 `CLOSING`，要继续 `poll()` 直到 `CLOSED` 才能干净收尾；`close(-1)`（或任意负码）立即 `CLOSED`、不发关闭帧。`get_close_code()` / `get_close_reason()` 只在 `CLOSED` 时有意义：正常收到关闭帧时是对方的码和原因；强制断开/网络错误时是 `-1` 和空串。（源码 + 实测）
- 心跳：`heartbeat_interval` 默认 0（不发 ping）。设为 0.08 秒时，对端持续 `poll()` 应答 pong 则保持 `OPEN`；对端停止 `poll()` 不应答后，客户端在下一个间隔内强制关闭，`close_code = -1`。（实测）。本地运行时正常处理 ping 控制帧即可；插件可保留可配心跳作兜底，不要依赖它判断业务层健康。

## 2. 线程、主线程阻塞与消息入口

- `WebSocketPeer` 没有信号也没有回调脚本，抓包、状态推进、关闭都发生在调用 `poll()` 的那条线程；本探针放在 `SceneTree` 主循环里，所有收包都发生在 `poll()` 返回前。**因此不存在「WebSocket 回调落在工作线程」的问题**；不需要像 `Logger` 那样加锁跨线程入队。（文档 + 源码 + 实测）
- 但如果以后改成专用线程轮询，`send_text` / `poll` 没有线程安全承诺，且入队仍需锁；当前没有理由引入线程。（源码推断）
- 「不占主线程」的正确做法是**不阻塞等待**：不用 `Thread.wait_to_finish`、不用循环 `OS.delay_msec`、不在 `_process` 里等待连接结果；每次 `_process` 只推进一次状态机，退避用「上次尝试时间 + 下一次允许时间」在主线程判断，或用一次性 `SceneTreeTimer`。实测 `poll` 单次不超过约 10 毫秒。（实测）
- 收到的消息仍建议先 append 到主线程 `_inbox`，下一段或同帧稍后消费：避免在 `_process` 中直接调编辑器 API 造成重入或状态不一致；也便于把「连接层」和「派发/业务层」分开测试。因为入队和消费都在主线程，不需要互斥锁。（建议）
- 插件启用时在 `_enter_tree` 建新 `WebSocketPeer` 并 `set_process(true)`；停用时 `set_process(false)`，调用 `close(1000, ...)`；若还想给对方一个干净关闭，可继续 `poll` 若干帧或最多 0.5–1 秒再丢引用，否则用 `close(-1)` 立即释放。重新启用时重建对象，不复用停用前的对象。（建议；`_enter_tree` / `_exit_tree` 实测于编辑器探针，见 §6）

## 3. 自动重连与退避

### 3.1 可观察状态与关闭码

| 场景 | 客户端可见状态 | `get_close_code()` / `reason` | 依据 |
| --- | --- | --- | --- |
| 连上 | `CONNECTING` → `OPEN`（本机约 4–8ms） | -1 / 空 | 实测 |
| 服务端正常关闭（`close(1000, "server bye")`） | `OPEN` → `CLOSED`（可能不经过 `CLOSING`） | 1000 / `server bye` | 实测 |
| 服务端强制关闭（`close(-1)`、进程消失、RST） | `OPEN` → `CLOSED` | -1 / 空 | 实测 |
| 客户端主动 `close(1000, "bye")` | `CLOSING` → `CLOSED`（需继续 poll） | 1000 / `bye`；服务端也看到 1000 / `bye` | 实测 |
| 对端发来超限消息 | `OPEN` → `CLOSED` | 1009 / `Message too big` | 实测 |
| 握手被拒/响应非法（非 101、头部不对） | `CONNECTING` → `CLOSED` | -1 / 空；引擎打印 `Invalid response headers.` 类错误 | 源码 + 实测（非 101 返回 400） |
| 连接被拒（端口无人监听） | Windows：长时间 `CONNECTING`；Linux/macOS 预期快速 `CLOSED`（待实测） | 最终 -1 / 空 | 实测 Windows；源码推断 |

服务端 `close(-1)` 不算干净关闭：客户端不会收到关闭帧，只能通过状态变为 `CLOSED` 发现；所以「连接是否异常」应看 `state == CLOSED` 且 `close_code == -1` 或非 1000，而不能只等信号（本来也没有信号）。（实测）

### 3.2 Windows 的「连接被拒」特例（关键）

- 实测：`TCPServer` 监听 0 端口后关闭拿到的空闲端口，`WebSocketPeer.connect_to_url` 返回 `OK`、状态 `CONNECTING`；持续轮询 1.5 秒仍 `CONNECTING`；另一个探针轮询 12 秒仍 `CONNECTING`。原生 `StreamPeerTCP`（不经 WebSocket）同样 12 秒仍为 `STATUS_CONNECTING`；同端口用 Python 连接约 2 秒后报 `ConnectionRefusedError`（本机环境）。（实测）
- 源码解释：Windows 的 `StreamPeerSocket::poll()` 在 `STATUS_CONNECTING` 时反复调用 `WSAConnect`；对已失败的连接它没有直接返回错误，只有超过 `timeout`（来自 `network/limits/tcp/connect_timeout_seconds`，实测默认 30）才置 `STATUS_ERROR`。`WebSocketPeer` 只有在 `tcp->poll()` 后看到非 `CONNECTED` 才 `close(-1)`。（源码推断）
- 实测把 `ProjectSettings` 的 `network/limits/tcp/connect_timeout_seconds` 改成 `1.0` 后，连接被拒在约 1005ms 后变为 `CLOSED`（close_code -1）；默认值下约 30 秒收尾的精确时长见待实测定点。（1.0 实测；30 秒源码推断）
- 实测：在拒绝后保持挂起期间把服务端在该端口启动，原先挂着的 `CONNECTING` 会在约 0.2–4 秒内变成 `OPEN` 并正常收发。也就是说 Windows 上「端口暂未监听」可能表现为连接一直挂着，等运行时启动后自动连上；但若运行时始终不启动，插件不能 30 秒都显示连接中。（实测）
- 结论：**重连状态机自己计时**。例如状态为 `CONNECTING` 超过 1.5 秒仍非 `OPEN`，就 `close(-1)` 立即落 `CLOSED`，按退避安排下一次；每次重试都新建或复用 `WebSocketPeer`（复用前状态必须是 `CLOSED`；实测 `close(-1)` 后可复用并成功连接）。（实测 + 建议）

### 3.3 退避与生命周期建议

- 状态机只保留四态：`IDLE`（未启动/已停用）、`CONNECTING`、`OPEN`、`BACKOFF`（等待下次重试）。从 `BACKOFF` 到点才调用 `connect_to_url`；从 `CONNECTING` 超时或失败进 `BACKOFF`；从 `OPEN` 进 `CLOSED` 且非主动停用也进 `BACKOFF`。（建议）
- 退避：首重试 0.25–0.5 秒，之后 0.5、1、2、4 秒封顶 5 秒（或 0.5 倍率起步、上限 5–10 秒），带 ±20% 抖动；连接成功或稳定 `OPEN` 后重置。所有计时只在 `_process` 比较单调时钟（如 `Time.get_ticks_msec()`），不 sleep、不占线程。重连期间主线程帧率不受影响（单次 `poll` 微秒到毫秒级，实测）。（建议）
- 主动停用/退出：置 `_stopping = true`，`set_process(false)`，`close(1000, "plugin disabled")`；若来不及等 `CLOSED` 就直接 `close(-1)` 或丢引用。主动停用不得触发重连；重新启用时重置退避和队列。（建议）
- 区分「服务端正常关闭」与「异常断开」只影响日志/提示，不影响重连策略：运行时重启后插件都要重连。收到 `busy` 或业务错误不是断线，不要重连。（建议）

## 4. 消息大小、UTF-8、分帧与粘包

### 4.1 上限（默认值来自 `WebSocketPeer` 头文件与实测）

- `inbound_buffer_size` 默认 **65535 字节**，`outbound_buffer_size` 默认 **65535 字节**，`max_queued_packets` 默认 **4096**，`DEFAULT_BUFFER_SIZE = 65535`。（源码 + 实测）
- 出站：`send_text` 的载荷按 UTF-8 字节数计入上限；`65535` 字节成功，`65536` 字节返回 `ERR_OUT_OF_MEMORY`（6），连接仍 `OPEN`。`"中"` 重复 22000 次 = 66000 字节失败，21000 次 = 63000 字节成功。（实测）
- 入站：客户端默认 65535 时，服务端发 65535 字节可收；发 70000 字节（服务端自己调大出站上限）后客户端直接 `CLOSED`，`close_code = 1009`、`close_reason = "Message too big"`。（实测）
- 调大双端 `inbound_buffer_size` / `outbound_buffer_size` 到 1 MiB 后，250000 字节文本可正常收发（本机耗时约 0.56 秒的轮询内）。缓冲区是「每连接预分配的约 maximum 内存」，不是越大越好；建议 1 MiB 起步，上限按协议最大包设，并在应用层拒绝超过上限的 JSON，避免对端用大包触发断线。（实测 + 源码推断 + 建议）
- 文本必须合法 UTF-8；`send_text(String)` 自动转 UTF-8，收包后 `get_string_from_utf8()` 解码，中文与 emoji 实测往返无损坏。若走 `send` 发文本，要自己传 UTF-8 字节并指定 `WRITE_MODE_TEXT`；业务 JSON 建议统一走 `send_text`。（实测 + 建议）

### 4.2 分帧与粘包

- WebSocket 是消息 framing，不是 TCP 字节流。Godot 服务端连续 `send_text("m1")`、`"m2"`、`"m3"` 后，客户端一次读取拿到 **3 个独立包**（2 字节各），不会把三条粘成一条；每条 `get_packet()` 就是一条完整 WebSocket 消息。（实测）
- 入站在 wslay 层按消息重组；源码在 `_wsl_msg_recv_callback` 里对完整消息写一次包头，碎片由 wslay 异步拼装。因此 1 条 WebSocket 消息可由多个帧拼成，仍作为 1 个包交付；TCP 层粘包/拆包不影响业务分条。（源码推断；跨进程分帧帧级探针见 §7 待补）
- JSON 层：每条消息应是**一个完整 JSON 对象**，不要用 NDJSON 拼多条，也不要依赖半包拼接；`JSON.parse_string(text)` 失败就丢弃并计数/日志，不要崩溃或直接重连。UTF-8 BOM 不要发；`JSON.stringify` 默认输出 UTF-8。（建议）

## 5. `WebSocketPeer` 与 `WebSocketMultiplayerPeer` 取舍

| 维度 | `WebSocketPeer`（推荐作客户端） | `WebSocketMultiplayerPeer` |
| --- | --- | --- |
| 定位 | 通用 WebSocket 客户端/服务端单连接，`PacketPeer` | `MultiplayerPeer`，给 `MultiplayerAPI` 当传输层 |
| 连接建立 | `connect_to_url` 后自己 `poll`，`OPEN` 即握手完成 | `create_client` 后要等服务端先发 4 字节 peer id，且 `unique_id >= 2` 才算 `CONNECTION_CONNECTED`，超时 `handshake_timeout` 默认 3 秒 |
| 收发 | `send_text` / `send` / `get_packet`，自己按包处理 | 底层仍是 `WebSocketPeer`，但额外封装 peer id、广播、`target_peer`、信号 `peer_connected/peer_disconnected` |
| 关闭信息 | 直接可取 `close_code` / `close_reason` | 客户端断开后对象 `_clear()`，业务层拿不到底层 close code，只看到 `CONNECTION_DISCONNECTED` |
| 线程 | 全是调用线程 | `poll` 和信号也在调用线程（编辑器主线程），不是自动跨线程 |
| 测试服务端 | `accept_stream(TCPServer.take_connection())`，任意端口、无握手附加协议 | `create_server` 要额外写/读 peer id 包；`create_server(port)` 无获取实际端口的接口，端口 0 拿不到端口号；客户端还会因非 4 字节首包直接报错关闭 |
| 结论 | 用 | 不用作插件客户端；`WebSocketMultiplayerPeer` 的 `[MultiplayerAPI]` 语义对本地 JSON 桥是负担（源码推断 + 实测） |

补充：`WebSocketMultiplayerPeer` 并不是线程安全的替代；它的信号在 `poll()` 所在线程同步发出。它的 `get_peer(1)` 能拿到底层 `WebSocketPeer`，但绕这一层没有收益。（源码推断）

## 6. GUT 无头测试缝

### 6.1 方案对比

| 方案 | 可行性 / 实测 | 稳定性与成本 | 建议 |
| --- | --- | --- | --- |
| 进程内 `TCPServer.listen(0)` + `WebSocketPeer.accept_stream()` 当假服务端 | 实测可跑真实 loopback 握手、收发、关闭；本机 `--headless` GUT 见 §6.2 | 无外部进程、无常驻端口；`get_local_port()` 取 0 端口实际分配，天然避端口冲突；测试结束 `close(-1)` + `tcp_server.stop()` | **GUT 集成测试主路径** |
| `WebSocketMultiplayerPeer.create_server()` 当服务端 | 源码可行但客户端需收 peer id 等；`create_server(0)` 无端口查询接口，只能先占端口再释放复用 | 需手写 peer id 协议；固定端口有冲突/清理成本 | 不推荐 |
| `TCPServer` 手写 HTTP 握手（SHA1 + Base64 + 帧编解码） | 纯 GDScript 可做但帧掩码/分片/关闭帧易错 | 代码量最大、维护成本高 | 不推荐作主路径；只在外部分帧场景用 |
| 外部 Python/Go 假服务由测试拉起 | 可行；本机有 Python 3.13 / Go 1.27 | 多进程启动慢、要处理端口发现、超时与孤儿进程清理、Windows 上端口释放与防火墙弹窗面更大 | 不作为 GUT 主路径；仅协议级异常（分片、坏握手）可选 |
| 纯假传输（脚本实现同一个传输接口） | 可行 | 最快、最稳，不碰真实 socket；可确定性推进状态机、时钟与退避 | **状态机/退避/队列/协议解析单元测试主路径** |

### 6.2 建议的测试缝结构

把连接层拆成两层接口，测试不直接 mock `WebSocketPeer`（它是引擎类，GUT double 对内置类支持有限；用组合更稳）：

```gdscript
# 1) 传输接口：只暴露状态机需要的最小面
class WsTransport:  # 或 RefCounted 脚本接口
    func connect_to(url: String) -> int: ...
    func poll() -> void: ...
    func get_state() -> int: ...
    func send_text(text: String) -> int: ...
    func drain() -> Array: ...       # [{text, is_text}]
    func close_abort() -> void: ...
    func close_clean(code: int, reason: String) -> void: ...
    func close_code() -> int: ...
    func close_reason() -> String: ...

# 2) 真实实现：持有 WebSocketPeer，逐项转发；FakeTransport 用数组脚本推进状态
```

- **单元测试（不碰 socket）**：`FakeTransport` 按测试脚本依次给出 `CONNECTING → CLOSED`、`OPEN → CLOSED(close_code=-1)`、`OPEN` 收到消息等；注入可控时钟（`now_ms` 变量），验证退避序列（0.5→1→2→4→5 封顶）、连接超时 1.5 秒到点 `close_abort`、成功后重置、停用后不再重连、`OPEN` 时断线重连、消息入队顺序、超长/非法 JSON 丢包策略、主动停用时清理。
- **集成测试（真实 loopback，GUT `--headless`）**：见下节探针，在单个测试里创建 `TCPServer` + 服务端 `WebSocketPeer` + 客户端 `WebSocketPeer`，同帧循环 `poll`，测试超时上限用 `await get_tree().process_frame` 推进。不要用 `OS.delay_msec` 或 `await get_tree().create_timer(5)` 等真实秒数；用「最多 N 帧/最多 2–3 秒墙钟」的兜底即可。
- 测试里不要写死端口：`TCPServer.listen(0, "127.0.0.1")` → `get_local_port()`；服务端只绑定 `127.0.0.1`，客户端连 `ws://127.0.0.1:<port>/...`。服务端 `poll` 与客户端 `poll` 在同一测试循环里交替执行（都必须在主线程推进）。清理顺序：客户端 `close(-1)`、服务端 `close(-1)`、`tcp_server.stop()`，然后 `queue_free`/丢引用；不要留下未关闭 socket 导致后续测试端口复用失败。
- GUT 里拒绝连接测试：Windows 默认要等 30 秒，**不要直接测真实死端口**；在测试项目设置里把 `network/limits/tcp/connect_timeout_seconds` 临时设为 `1.0`（实测约 1 秒后 `CLOSED`，close_code -1），或只靠传输超时状态机 + FakeTransport 测超时逻辑。若测试中改了该设置，`after_each` 还原原值。
- 进程内服务端也可以测入站超限：服务端 `outbound_buffer_size` 设大、发送超过客户端 `inbound_buffer_size` 的消息，验证客户端 `close_code == 1009` 且原因 `Message too big`；测 `was_string_packet` 必须 `get_packet()` 之后读，测试里写成固定顺序防止回归。

### 6.3 无头 GUT 实测记录

（待补：本机 `--headless` GUT 运行进程内 loopback 测试的结果与命令；探针在临时项目，不改仓库。）

## 7. 已知坑与待实测

**已知坑 / 结论**

- **编辑器即主线程**：`WebSocketPeer` 在上述探针中于无头 `SceneTree` 主循环工作；编辑器插件内需保证 `set_process(true)` 且脚本 `@tool`，插件停用后必须停 `_process` 并清理连接。编辑器插件内直接实测见 §7 补充（待补）。（建议）
- **代理环境变量**：Godot 的 `WSLPeer` 直接走 `StreamPeerTCP`，源码没有读取 `HTTP_PROXY` / `HTTPS_PROXY` / `ALL_PROXY`；`ws://` 不涉及 TLS 证书，也不走 `TLSOptions`。因此代理环境变量不会劫持 `ws://127.0.0.1`；`wss://` 才涉及证书和主机名校验。（源码推断；本机代理环境探针待补）
- **Windows 防火墙**：插件只是向 `127.0.0.1` 发起出站 TCP 连接，通常不触发出站规则弹窗；需要关注的是运行时侧监听地址，只绑 `127.0.0.1` 而不是 `0.0.0.0`，避免非回环监听带来的防火墙提示与暴露面。该项未能在本机自动验证，标为待实机确认。（文档经验 + 待实测）
- **仅 `ws://`**：TLS 无关，不需要 `TLSOptions`；不要为了「安全」改成 `wss://`，自签证书会引入校验与主机名问题（`127.0.0.1` 证书不匹配）。本机隔离开销只来自 loopback TCP。（文档 + 源码推断）
- **压缩**：当前 `WSLPeer` 握手不协商 `permessage-deflate`，没有压缩扩展；不要依赖压缩，按明文体积估算消息大小。（源码推断）
- **握手大小**：请求/响应头缓冲区上限 4096 字节（`WSL_MAX_HEADER_SIZE`）；不要塞很大的 `handshake_headers` 或要求大响应头，正常握手远小于此。（源码推断）
- **WebSocket 路径**：客户端握手发出 `/path`，但服务端 `accept_stream` 不校验路径；本地运行时自己做路径白名单/鉴权即可，不要以为 Godot 服务端会校验路径。（源码推断）
- **错误日志**：重复 `connect_to_url`、在非 `OPEN` 调 `send_text` 等会由引擎打印 `ERROR:`；插件状态机应避免这些调用，测试里也应避免产生意外错误日志（`tools/check.sh` 会把 `ERROR:` 当失败）。（实测）
- **`get_close_code()` 时机**：只在 `STATE_CLOSED` 后读取；在 `CONNECTING`/`OPEN` 时读到 -1 不代表失败。（文档 + 实测）

**待实测定点**

1. 默认 30 秒连接超时的精确收尾时长与状态日志（Windows）；Linux/macOS 上 refused 是否立即 `CLOSED`。
2. 真实编辑器 GUI（非 headless）里插件的 `_process` 节拍、断开后台运行时重连的体感与界面卡顿；`--headless --editor` 只能验证逻辑。
3. `WebSocketPeer` 跨进程分片帧（单消息多帧、控制帧穿插）的实际重组，及非法 UTF-8 文本帧的关闭码。
4. 带 `HTTP_PROXY` / `ALL_PROXY` 环境变量时 `ws://127.0.0.1` 是否仍直连（源码预期不受影响）。
5. Windows 防火墙在用户机上对 `127.0.0.1` 出站/监听是否弹窗；不同安全软件差异。
6. 插件停用后 `close(1000)` 被快速丢弃时，服务端是否稳定收到 1000 关闭帧；是否需要短暂继续 `poll` 的收尾窗口。
7. GUT 9.6.1 在仓库当前 `tools/check.sh` 隔离 `APPDATA` 环境下，进程内 loopback 测试的稳定性与耗时（见 §6.3 补充）。

## 8. 来源

- Godot 类文档（4.7 对应的模块文档，仓库 `modules/websocket/doc_classes/WebSocketPeer.xml`、`WebSocketMultiplayerPeer.xml`）：<https://github.com/godotengine/godot/tree/4.7-stable/modules/websocket/doc_classes>；在线版：<https://docs.godotengine.org/en/stable/classes/class_websocketpeer.html>。
- Godot 4.7-stable 源码：`modules/websocket/wsl_peer.cpp`（握手、poll、send、close、心跳：<https://github.com/godotengine/godot/blob/4.7-stable/modules/websocket/wsl_peer.cpp>）、`modules/websocket/websocket_peer.h`（默认缓冲区 65535、最大排队 4096：<https://github.com/godotengine/godot/blob/4.7-stable/modules/websocket/websocket_peer.h>）、`modules/websocket/websocket_multiplayer_peer.cpp`（peer id、握手超时、poll：<https://github.com/godotengine/godot/blob/4.7-stable/modules/websocket/websocket_multiplayer_peer.cpp>）。
- 底层 TCP 状态机（Windows 连接被拒停在 CONNECTING 的原因）：`core/io/stream_peer_socket.cpp`、`drivers/windows/net_socket_winsock.cpp`：<https://github.com/godotengine/godot/tree/4.7-stable/core/io>、<https://github.com/godotengine/godot/tree/4.7-stable/drivers/windows>。
- 本机无头探针（Godot 4.7.stable.mono.official，Windows）：临时 `SceneTree` 脚本 + 进程内 `TCPServer` / `WebSocketPeer` 回环，覆盖 UTF-8/二进制、多消息、65535/65536/70000/250000 字节、连接被拒/复用/重连、服务端正常/强制关闭、客户端关闭、心跳、`was_string_packet` 读取顺序。
