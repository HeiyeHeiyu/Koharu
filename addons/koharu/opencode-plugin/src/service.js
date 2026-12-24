// 桥服务外层生命周期：发现文件扫描匹配、按候选连接 /bridge、握手后退避重连、共享事件订阅泵。
// 只通过注入的 session / eventSource / WebSocketCtor / readCandidates / timers 工作，本身不 import fs/net。

import { backoffMs } from "./bridge_protocol.js";
import { hasBridgeVersionMismatch, matchDiscoveryFiles } from "./discovery.js";
import { createBridgeConnection } from "./connection.js";
import { createTurnRouter } from "./turn_router.js";

// 全部为 opencode v2.6.7 ServerDefinitions 里的公开 session 事件（均经过源码核实）。
export const PUBLIC_SESSION_EVENT_TYPES = [
  "session.created",
  "session.execution.succeeded",
  "session.execution.failed",
  "session.execution.interrupted",
  "session.status",
  "session.idle",
];

export function startKoharuService(options) {
  const {
    projectDir,
    platform = "linux",
    session,
    eventSource,
    readCandidates,
    WebSocketCtor,
    handshakeTimeoutMs = 5000,
    reconnectBaseMs = 250,
    reconnectMaxMs = 5000,
    turnBudgetMs,
    log,
    desktopVersion,
  } = options;

  const timers = options.timers || { setTimeout: (fn, ms) => setTimeout(fn, ms), clearTimeout: (id) => clearTimeout(id) };
  const turnRouter = createTurnRouter();
  const eventAbort = new AbortController();
  const sleepers = new Set(); // 每个并发退避等待各自独立的取消函数（绝不共享 timer 句柄）

  let stopped = false;
  let attempt = 0;
  let currentWs = null;
  let activeConn = null;
  let loopPromise = null;
  let eventsPromise = null;
  let status = "disconnected";
  let lastSessionId = "";
  let resumeSignal = null; // update_required 时停住主循环，等 reconnect() 或 stop() 唤醒

  function safeLog(event, fields = {}) {
    if (typeof log !== "function") return;
    try {
      log(event, fields);
    } catch {
      // 日志异常绝不外溢
    }
  }

  function closeCurrentSocket() {
    if (!currentWs) return;
    try {
      currentWs.close();
    } catch {
      // ignore
    }
  }

  // 独立 timer + 独立 resolve：与 eventLoop 同时退避也不会互相覆盖句柄。
  function waitDelay(ms) {
    if (stopped) return Promise.resolve();
    return new Promise((resolve) => {
      let done = false;
      const finish = () => {
        if (done) return;
        done = true;
        timers.clearTimeout(timerId);
        sleepers.delete(finish);
        resolve();
      };
      const timerId = timers.setTimeout(finish, ms);
      sleepers.add(finish);
    });
  }

  function connectCandidate(rec) {
    return new Promise((resolve) => {
      if (stopped || typeof WebSocketCtor !== "function") {
        resolve({ becameReady: false, reason: "stopped" });
        return;
      }
      const url = `ws://127.0.0.1:${rec.port}/bridge`;
      let ws;
      try {
        ws = new WebSocketCtor(url);
      } catch {
        resolve({ becameReady: false, reason: "open_failed" });
        return;
      }
      currentWs = ws;
      const openState = typeof WebSocketCtor.OPEN === "number" ? WebSocketCtor.OPEN : 1;
      let becameReady = false;
      let settled = false;
      let hsTimer = null;

      const closeSocket = () => {
        try {
          ws.close();
        } catch {
          // ignore
        }
      };
      const finish = (overrideReason) => {
        if (settled) return;
        settled = true;
        if (hsTimer !== null) timers.clearTimeout(hsTimer);
        hsTimer = null;
        if (currentWs === ws) currentWs = null;
        if (activeConn === conn) activeConn = null;
        conn.shutdown();
        closeSocket();
        resolve({ becameReady, reason: overrideReason || "closed" });
      };
      const conn = createBridgeConnection({
        token: rec.token,
        desktopVersion,
        session,
        projectDir,
        platform,
        waitTurn: (sessionId, wopts) => turnRouter.waitTurn(sessionId, wopts),
        sendRaw: (obj) => {
          if (ws.readyState === openState) ws.send(JSON.stringify(obj));
        },
        close: closeSocket,
        onReady: () => {
          becameReady = true;
          status = "connected";
          if (hsTimer !== null) timers.clearTimeout(hsTimer);
          hsTimer = null;
          activeConn = conn;
          safeLog("bridge_ready", {});
        },
        onHandshakeFailure: (reason) => {
          finish(reason);
        },
        onSession: (sid) => {
          lastSessionId = sid;
        },
        log: safeLog,
        turnBudgetMs,
        timers,
      });

      hsTimer = timers.setTimeout(() => {
        finish("handshake_timeout");
      }, handshakeTimeoutMs);

      try {
        ws.onopen = () => {
          if (settled || stopped) return;
          try {
            conn.open();
          } catch {
            finish("open_failed");
          }
        };
        ws.onmessage = (ev) => {
          if (settled || stopped) return;
          conn.handleRaw(ev?.data);
        };
        ws.onerror = () => {
          // 交给 onclose / 超时收尾，不读不写错误详情（避免夹带敏感内容进日志）
        };
        ws.onclose = () => {
          finish();
        };
      } catch {
        finish("setup_failed");
      }
    });
  }

  function newResumeSignal() {
    let resolve;
    const promise = new Promise((r) => {
      resolve = r;
    });
    return { promise, resolve };
  }

  async function mainLoop() {
    while (!stopped) {
      let rawFiles = [];
      try {
        rawFiles = readCandidates?.() || [];
      } catch {
        rawFiles = [];
      }
      const candidates = matchDiscoveryFiles(rawFiles, projectDir, platform);
      if (status !== "update_required") status = "connecting";

      let reconnectedAfterReady = false;
      let skipBackoff = false;
      for (const rec of candidates) {
        if (stopped) break;
        const result = await connectCandidate(rec);
        if (stopped) break;
        if (result.reason === "update_required") {
          // 协议 / 插件版本不符：停住自动重连，避免无限重试刷日志；由 reconnect()（#57 设置页入口）或重启恢复。
          status = "update_required";
          safeLog("bridge_status", { status: "update_required" });
          const gate = newResumeSignal();
          resumeSignal = gate;
          await gate.promise;
          if (resumeSignal === gate) resumeSignal = null;
          attempt = 0;
          skipBackoff = true;
          break;
        }
        if (result.becameReady) {
          reconnectedAfterReady = true;
          attempt = 0;
          break; // 曾就绪的桥断开：立即重扫发现文件（runtime 可能重启换了端口 / 文件）
        }
        // 未就绪失败的候选直接换列表中的下一个（跳过残留文件），全部失败再统一退避
      }

      if (stopped) break;
      if (reconnectedAfterReady || skipBackoff) continue;
      if (candidates.length === 0 && hasBridgeVersionMismatch(rawFiles, projectDir, platform)) {
        // 发现文件协议号与插件不符：标记需更新，但不连，按退避低频重扫等 runtime 升级恢复。
        if (status !== "update_required") safeLog("bridge_status", { status: "update_required" });
        status = "update_required";
      } else {
        status = "disconnected";
        safeLog("bridge_status", { status: "disconnected" });
      }
      const delayMs = backoffMs(attempt++, { baseMs: reconnectBaseMs, maxMs: reconnectMaxMs });
      await waitDelay(delayMs);
    }
  }

  function handlePublicEvent(ev) {
    try {
      turnRouter.handleEvent(ev);
      if (ev?.type === "session.created" && activeConn) activeConn.emitSessionCreated(ev);
    } catch {
      // 单条事件异常不影响后续事件
    }
  }

  async function eventLoop() {
    if (!eventSource || typeof eventSource.subscribe !== "function") return;
    let failures = 0;
    while (!stopped) {
      try {
        const stream = eventSource.subscribe({ types: PUBLIC_SESSION_EVENT_TYPES, signal: eventAbort.signal });
        for await (const ev of stream) {
          if (stopped) return;
          failures = 0;
          handlePublicEvent(ev);
        }
        if (stopped) return;
        throw new Error("event stream ended");
      } catch {
        if (stopped || eventAbort.signal.aborted) return;
        failures += 1;
        safeLog("event_stream_retry", { attempt: failures });
        await waitDelay(Math.min(5000, 500 * failures));
      }
    }
  }

  return {
    start() {
      if (loopPromise) return;
      loopPromise = mainLoop().catch(() => {});
      eventsPromise = eventLoop().catch(() => {});
    },
    getStatus() {
      return { status, sessionId: lastSessionId };
    },
    reconnect() {
      if (stopped) return;
      for (const finish of [...sleepers]) finish();
      closeCurrentSocket();
      if (resumeSignal) resumeSignal.resolve();
    },
    async stop() {
      stopped = true;
      try {
        eventAbort.abort();
      } catch {
        // ignore
      }
      for (const finish of [...sleepers]) finish();
      if (resumeSignal) {
        const gate = resumeSignal;
        resumeSignal = null;
        gate.resolve();
      }
      closeCurrentSocket();
      activeConn?.shutdown();
      await Promise.allSettled([loopPromise, eventsPromise]);
    },
  };
}
