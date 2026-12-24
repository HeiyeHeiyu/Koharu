// 请求配对与迟到忽略（纯内存状态）：同一 request_id 只受理一次，终态只发一次。

export function createRequestTracker({ maxSettled = 256 } = {}) {
  const active = new Map();
  const settled = new Set();
  const settledOrder = [];
  let seq = 0;

  function markSettled(requestId) {
    settled.add(requestId);
    settledOrder.push(requestId);
    while (settledOrder.length > maxSettled) {
      settled.delete(settledOrder.shift());
    }
  }

  return {
    begin(requestId) {
      if (typeof requestId !== "string" || !requestId || active.has(requestId) || settled.has(requestId)) return null;
      seq += 1;
      active.set(requestId, { token: seq, sessionId: "" });
      return seq;
    },
    attachSession(requestId, token, sessionId) {
      const entry = active.get(requestId);
      if (entry && entry.token === token && typeof sessionId === "string") entry.sessionId = sessionId;
    },
    finish(requestId, token) {
      const entry = active.get(requestId);
      if (!entry || entry.token !== token) return false;
      active.delete(requestId);
      markSettled(requestId);
      return true;
    },
    cancel(requestId) {
      const entry = active.get(requestId);
      if (!entry) return null;
      active.delete(requestId);
      markSettled(requestId);
      return { sessionId: entry.sessionId };
    },
    activeCount() {
      return active.size;
    },
  };
}
