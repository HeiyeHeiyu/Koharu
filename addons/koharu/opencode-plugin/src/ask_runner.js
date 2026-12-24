// 一次 ask 的会话解析、plan 发问与回合提取（只调用注入的公开 session API，纯逻辑可内存单测）。
// 取消 / 中断动作统一由 connection.js 执行；runAsk 只根据 signal 与 isCancelled 决定不外发迟到结果。

import { BRIDGE_AGENT, mapOpencodeError, isSessionNotFoundError } from "./bridge_protocol.js";
import { chooseSessionCandidate, extractTurnResult, latestSessionItemFromList, unwrapArray } from "./session.js";

function unwrapObject(res) {
  if (res && typeof res === "object" && !Array.isArray(res) && res.data && typeof res.data === "object" && "id" in res.data) {
    return res.data;
  }
  return res;
}

// raceWithAbort：signal 先触发则 resolve {aborted:true}；promise 后续成败仍被 then 吞住，绝不产生未处理 rejection。
function raceWithAbort(promise, signal) {
  if (signal?.aborted) return Promise.resolve({ aborted: true });
  return new Promise((resolve, reject) => {
    let settled = false;
    const cleanup = () => signal?.removeEventListener?.("abort", onAbort);
    const onAbort = () => {
      if (settled) return;
      settled = true;
      cleanup();
      resolve({ aborted: true });
    };
    signal?.addEventListener?.("abort", onAbort, { once: true });
    Promise.resolve(promise).then(
      (value) => {
        if (settled) return;
        settled = true;
        cleanup();
        resolve({ aborted: false, value });
      },
      (err) => {
        if (settled) return;
        settled = true;
        cleanup();
        reject(err);
      },
    );
    if (signal?.aborted) onAbort();
  });
}

async function createPlanSession(session, projectDir) {
  const created = unwrapObject(await session.create({ agent: BRIDGE_AGENT, title: "Koharu", location: { directory: projectDir } }));
  if (!created || typeof created.id !== "string" || !created.id) {
    throw Object.assign(new Error("session create failed"), { code: "agent_failed" });
  }
  return created.id;
}

async function resolveInitialSession(session, requestedId, projectDir, platform) {
  let existingSession = null;
  if (typeof requestedId === "string" && requestedId !== "") {
    try {
      existingSession = unwrapObject(await session.get({ sessionID: requestedId }));
    } catch {
      existingSession = null;
    }
  }
  const withGiven = chooseSessionCandidate({ requestedSessionId: requestedId || "", existingSession, latestSession: null, projectDir, platform });
  if (withGiven.mode === "given") return withGiven.sessionId;

  const listed = await session.list({ directory: projectDir, order: "desc", limit: 50 });
  const latestItem = latestSessionItemFromList(listed, projectDir, platform);
  const choice = chooseSessionCandidate({ requestedSessionId: "", existingSession: null, latestSession: latestItem, projectDir, platform });
  if (choice.mode === "latest") return choice.sessionId;
  return createPlanSession(session, projectDir);
}

// 单次终态等待：超时计时到点用子 controller 取消 waitTurn（trigger turnRouter 摘除 listener），不残留悬挂监听。
function waitTurnOnce(waitTurn, sessionId, parentSignal, budgetMs, timers) {
  return new Promise((resolve) => {
    const wCtrl = new AbortController();
    let timedOut = false;
    const onParentAbort = () => wCtrl.abort();
    parentSignal?.addEventListener?.("abort", onParentAbort, { once: true });
    const timerId = timers.setTimeout(() => {
      timedOut = true;
      wCtrl.abort();
    }, budgetMs);
    if (parentSignal?.aborted) wCtrl.abort();

    Promise.resolve(waitTurn(sessionId, { signal: wCtrl.signal })).then(
      (value) => {
        timers.clearTimeout(timerId);
        parentSignal?.removeEventListener?.("abort", onParentAbort);
        wCtrl.abort();
        if (timedOut && !parentSignal?.aborted) resolve({ timedOut: true });
        else resolve({ value: value || { outcome: "idle" } });
      },
      () => {
        timers.clearTimeout(timerId);
        parentSignal?.removeEventListener?.("abort", onParentAbort);
        wCtrl.abort();
        resolve({ value: { outcome: "failed", error: { type: "agent_failed" } } });
      },
    );
  });
}

// runAsk 成功回 {ok:true, text, finish?, sessionId, messageId}；失败回 {ok:false, code}；被本端取消回 {cancelled:true}。
export async function runAsk(ask, deps) {
  const { session, waitTurn, projectDir, platform, isCancelled = () => false } = deps;
  const timers = deps.timers || { setTimeout: (fn, ms) => setTimeout(fn, ms), clearTimeout: (id) => clearTimeout(id) };
  const budgetMs = deps.turnBudgetMs && deps.turnBudgetMs > 0 ? deps.turnBudgetMs : 55000;
  const outerSignal = deps.signal;
  const cancelledNow = () => isCancelled() || outerSignal?.aborted === true;
  const onSessionResolved = typeof deps.onSessionResolved === "function" ? deps.onSessionResolved : () => {};

  let sessionId = "";
  try {
    sessionId = await resolveInitialSession(session, ask.session_id || "", projectDir, platform);
    onSessionResolved(sessionId);
  } catch (err) {
    if (cancelledNow()) return { cancelled: true };
    const code = mapOpencodeError(err);
    return { ok: false, code: code === "session_not_found" ? "agent_failed" : code };
  }

  for (let attempt = 0; attempt < 2; attempt++) {
    if (cancelledNow()) return { cancelled: true };
    const attemptCtrl = new AbortController();
    const onOuterAbort = () => attemptCtrl.abort();
    outerSignal?.addEventListener?.("abort", onOuterAbort, { once: true });
    const asignal = attemptCtrl.signal;
    const deadline = Date.now() + budgetMs;

    try {
      const sw = await raceWithAbort(session.switchAgent({ sessionID: sessionId, agent: BRIDGE_AGENT }), asignal);
      if (sw.aborted || cancelledNow()) return { cancelled: true };

      const beforeRes = await raceWithAbort(session.context({ sessionID: sessionId }), asignal);
      if (beforeRes.aborted || cancelledNow()) return { cancelled: true };
      const beforeList = unwrapArray(beforeRes.value);
      const beforeSet = new Set(beforeList.map((m) => m && m.id).filter(Boolean));
      const beforeIds = [...beforeSet];

      // 先注册终态监听再发 prompt：极快回合在 prompt 返回前就发终态也绝不漏接。
      let pendingTurn = waitTurn(sessionId, { signal: asignal });
      Promise.resolve(pendingTurn).catch(() => {});

      const pr = await raceWithAbort(session.prompt({ sessionID: sessionId, text: typeof ask.prompt === "string" ? ask.prompt : "" }), asignal);
      if (pr.aborted || cancelledNow()) return { cancelled: true };

      while (!cancelledNow()) {
        const remaining = deadline - Date.now();
        if (remaining <= 0) return { ok: false, code: "agent_failed" };
        const waited = await waitTurnOnce(() => pendingTurn, sessionId, asignal, remaining, timers);
        if (waited.timedOut || cancelledNow()) {
          return cancelledNow() ? { cancelled: true } : { ok: false, code: "agent_failed" };
        }
        const terminal = waited.value || { outcome: "idle" };

        if (terminal.outcome === "failed") {
          const cause = terminal.error || {};
          const e = new Error("turn failed");
          e.code = cause.type || cause.code;
          e.type = cause.type;
          e.status = cause.status;
          throw e;
        }

        const afterList = unwrapArray(await session.context({ sessionID: sessionId }));
        if (cancelledNow()) return { cancelled: true };
        const extracted = extractTurnResult(afterList, beforeIds);
        if (extracted.ok) {
          return { ok: true, text: extracted.text, finish: extracted.finish, sessionId, messageId: extracted.messageId };
        }
        if (terminal.outcome === "interrupted") {
          // 用户在 Desktop 手动中断（非本端 cancel）：给 Godot 回失败终态，避免它空等超时。
          return { ok: false, code: "agent_failed" };
        }
        const hasNewUserOrMessage = afterList.some((m) => m && !beforeSet.has(m.id) && (m.type === "user" || m.type === "assistant"));
        if (hasNewUserOrMessage) {
          // 本轮已完整跑完但确实无正文（空回答）：按 agent_failed 报错，不发空白 answer。
          return { ok: false, code: extracted.code === "session_not_found" ? "agent_failed" : extracted.code };
        }
        // 收到的是上一轮残留的 idle / 终态事件（本轮还没有新消息落盘）：重挂监听继续等本轮。
        if (cancelledNow()) return { cancelled: true };
        pendingTurn = waitTurn(sessionId, { signal: asignal });
        Promise.resolve(pendingTurn).catch(() => {});
      }
      return { cancelled: true };
    } catch (err) {
      if (cancelledNow() || asignal.aborted) return { cancelled: true };
      if (attempt === 0 && isSessionNotFoundError(err)) {
        try {
          sessionId = await createPlanSession(session, projectDir);
          onSessionResolved(sessionId);
        } catch {
          return { ok: false, code: "agent_failed" };
        }
        continue;
      }
      const code = mapOpencodeError(err);
      return { ok: false, code: code === "session_not_found" ? "agent_failed" : code };
    } finally {
      outerSignal?.removeEventListener?.("abort", onOuterAbort);
      attemptCtrl.abort();
    }
  }
  return { ok: false, code: "agent_failed" };
}
