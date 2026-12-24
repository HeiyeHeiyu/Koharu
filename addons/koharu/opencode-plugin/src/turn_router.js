// 回合终态等待路由：共享一条事件流，把终态事件分发给对应 session 的在等 ask；完结即摘 listener。

import { isTurnTerminalEvent } from "./session.js";

export function createTurnRouter() {
  const bySession = new Map();

  return {
    waitTurn(sessionId, { signal } = {}) {
      if (signal?.aborted) return Promise.resolve({ outcome: "cancelled" });
      return new Promise((resolve) => {
        let done = false;
        let entry = null;
        const cleanup = () => {
          const set = bySession.get(sessionId);
          if (set) {
            set.delete(entry);
            if (set.size === 0) bySession.delete(sessionId);
          }
          signal?.removeEventListener?.("abort", onAbort);
        };
        const settle = (outcome) => {
          if (done) return;
          done = true;
          cleanup();
          resolve(outcome);
        };
        entry = settle;
        const onAbort = () => settle({ outcome: "cancelled" });
        if (!bySession.has(sessionId)) bySession.set(sessionId, new Set());
        bySession.get(sessionId).add(entry);
        signal?.addEventListener?.("abort", onAbort, { once: true });
        if (signal?.aborted) onAbort();
      });
    },
    handleEvent(event) {
      if (!event || typeof event !== "object") return;
      const sid = event.data && event.data.sessionID;
      if (typeof sid !== "string") return;
      const set = bySession.get(sid);
      if (!set || set.size === 0) return;
      const terminal = isTurnTerminalEvent(event, sid);
      if (!terminal) return;
      for (const resolve of [...set]) resolve(terminal);
    },
    pendingCount() {
      let n = 0;
      for (const set of bySession.values()) n += set.size;
      return n;
    },
  };
}
