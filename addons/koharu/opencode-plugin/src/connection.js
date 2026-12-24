// /bridge 单连接状态机：hello → hello_ok 就绪后才处理桥消息；ask 配对、cancel 中断与迟到忽略。

import {
  buildAnswer,
  buildBridgeError,
  buildHello,
  buildPong,
  buildSessionChanged,
  decodeBridgeMessage,
  isExpectedHelloOk,
} from "./bridge_protocol.js";
import { sessionChangedFromEvent } from "./session.js";
import { createRequestTracker } from "./tracker.js";
import { runAsk } from "./ask_runner.js";

export function createBridgeConnection({
  token,
  desktopVersion,
  session,
  projectDir,
  platform,
  waitTurn,
  sendRaw,
  close,
  onReady,
  onHandshakeFailure,
  onSession,
  log,
  turnBudgetMs,
  timers,
}) {
  const tracker = createRequestTracker();
  const controllers = new Map(); // request_id -> { ctrl, sessionId, interrupted }
  const pending = new Set();
  let helloOk = false;
  let disposed = false;

  function safeSend(obj) {
    if (disposed) return;
    try {
      sendRaw(obj);
    } catch {
      // 发送失败（连接将关闭）不影响 server 事件循环。
    }
  }

  function safeLog(event, fields) {
    if (typeof log !== "function") return;
    try {
      log(event, fields);
    } catch {
      // ignore
    }
  }

  function interruptQuietly(sessionId) {
    if (!sessionId || !session || typeof session.interrupt !== "function") return;
    try {
      Promise.resolve(session.interrupt({ sessionID: sessionId, resume: false })).catch(() => {});
    } catch {
      // ignore
    }
  }

  // 每个 ask 槽位最多 interrupt 一次：cancel、会话解析晚到与断连清理共用同一幂等入口。
  function interruptSlot(slot) {
    if (!slot || slot.interrupted || !slot.sessionId) return;
    slot.interrupted = true;
    interruptQuietly(slot.sessionId);
  }

  function spawn(promise) {
    pending.add(promise);
    promise.finally(() => pending.delete(promise)).catch(() => {});
  }

  async function handleAsk(payload, envelopeId) {
    const requestId = typeof payload.request_id === "string" && payload.request_id !== "" ? payload.request_id : envelopeId;
    if (!requestId || typeof payload.prompt !== "string") return;
    const tokenId = tracker.begin(requestId);
    if (tokenId === null) return; // 重复 request_id 忽略
    const startedAt = Date.now();
    const ctrl = new AbortController();
    const slot = { ctrl, sessionId: "", interrupted: false };
    controllers.set(requestId, slot);

    try {
      const result = await runAsk(payload, {
        session,
        waitTurn,
        projectDir,
        platform,
        signal: ctrl.signal,
        isCancelled: () => ctrl.signal.aborted || disposed,
        turnBudgetMs,
        timers,
        onSessionResolved: (sid) => {
          slot.sessionId = sid;
          tracker.attachSession(requestId, tokenId, sid);
          try {
            onSession?.(sid);
          } catch {
            // ignore
          }
          // 若在 resolveSessionId 期间收到了 cancel，此时补齐中断。
          if (ctrl.signal.aborted) interruptSlot(slot);
        },
      });
      // 只有首个终态认领成功（未被 cancel / 未断开 / 未重复）才回包；迟到结果一律丢弃。
      if (!tracker.finish(requestId, tokenId)) return;
      controllers.delete(requestId);
      if (result.cancelled) return;
      const durationMs = Date.now() - startedAt;
      if (result.ok) {
        safeSend(buildAnswer({
          requestId,
          text: result.text,
          finish: result.finish,
          sessionId: result.sessionId,
          messageId: result.messageId,
        }));
        safeLog("ask_end", {
          request_id: requestId,
          duration_ms: durationMs,
          text_length: result.text.length,
          session_id: result.sessionId,
        });
      } else {
        const code = result.code || "agent_failed";
        safeSend(buildBridgeError({ requestId, code, message: code }));
        safeLog("ask_end", {
          request_id: requestId,
          duration_ms: durationMs,
          text_length: 0,
          code,
          ...(result.sessionId || slot.sessionId ? { session_id: result.sessionId || slot.sessionId } : {}),
        });
      }
    } catch {
      if (tracker.finish(requestId, tokenId)) {
        controllers.delete(requestId);
        safeSend(buildBridgeError({ requestId, code: "agent_failed" }));
        safeLog("ask_end", { request_id: requestId, duration_ms: Date.now() - startedAt, text_length: 0, code: "agent_failed" });
      }
    } finally {
      controllers.delete(requestId);
    }
  }

  function failHandshake(reason) {
    if (disposed) return;
    disposed = true;
    safeLog("bridge_handshake_failed", { code: reason === "update_required" ? "protocol_incompatible" : "rejected" });
    try {
      onHandshakeFailure?.(reason);
    } catch {
      // ignore
    }
    try {
      close?.();
    } catch {
      // ignore
    }
  }

  return {
    open() {
      if (disposed) return;
      safeSend(buildHello({ token, desktopVersion }));
    },
    isReady() {
      return helloOk && !disposed;
    },
    handleRaw(raw) {
      if (disposed) return;
      const msg = decodeBridgeMessage(raw);
      if (!msg) return;

      if (!helloOk) {
        if (isExpectedHelloOk(msg)) {
          helloOk = true;
          try {
            onReady?.();
          } catch {
            // 忽略状态回调异常
          }
          return;
        }
        if (msg.type === "hello_ok") {
          // hello_ok 但 bridge 协议号不符：按协议拒连并提示更新（不等握手超时）。
          failHandshake("update_required");
          return;
        }
        if (msg.type === "error") {
          const code = msg.payload.code;
          failHandshake(code === "protocol_incompatible" ? "update_required" : "retry");
        }
        return;
      }

      switch (msg.type) {
        case "ping":
          safeSend(buildPong());
          break;
        case "ask":
          spawn(handleAsk(msg.payload, msg.id));
          break;
        case "cancel": {
          const requestId = typeof msg.payload.request_id === "string" && msg.payload.request_id !== "" ? msg.payload.request_id : msg.id;
          const cancelled = tracker.cancel(requestId);
          const slot = controllers.get(requestId);
          controllers.delete(requestId);
          if (!cancelled) break; // 已完成 / 已取消 / 未知 id：忽略，不重复 interrupt
          if (slot) {
            slot.ctrl.abort();
            if (!slot.sessionId && cancelled.sessionId) slot.sessionId = cancelled.sessionId;
            interruptSlot(slot);
          } else if (cancelled.sessionId) {
            interruptQuietly(cancelled.sessionId);
          }
          break;
        }
        default:
          // 宽容读：忽略未知类型
          break;
      }
    },
    emitSessionCreated(event) {
      if (disposed || !helloOk) return;
      const change = sessionChangedFromEvent(event, projectDir, platform);
      if (change) safeSend(buildSessionChanged(change.project_dir, change.session_id));
    },
    async idle() {
      while (pending.size > 0) {
        await Promise.all([...pending]);
      }
    },
    shutdown() {
      if (disposed) return;
      disposed = true;
      helloOk = false;
      for (const slot of controllers.values()) {
        slot.ctrl.abort();
        interruptSlot(slot);
      }
      controllers.clear();
    },
  };
}
