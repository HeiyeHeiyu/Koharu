// 一次 ask 的会话解析、plan 发问与回合提取（只调用注入的公开 session API，纯逻辑可内存单测）。

import { BRIDGE_AGENT, mapOpencodeError, isSessionNotFoundError } from "./bridge_protocol.js";
import { chooseSessionCandidate, extractTurnResult, latestSessionFromList } from "./session.js";

function unwrapObject(res) {
  if (res && typeof res === "object" && !Array.isArray(res) && res.data && typeof res.data === "object" && "id" in res.data) {
    return res.data;
  }
  return res;
}

function asArray(res) {
  if (Array.isArray(res)) return res;
  if (Array.isArray(res?.data)) return res.data;
  return [];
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
  const latestId = latestSessionFromList(listed, projectDir, platform);
  const choice = chooseSessionCandidate({
    requestedSessionId: "",
    existingSession: null,
    latestSession: latestId ? { id: latestId, location: { directory: projectDir }, time: {} } : null,
    projectDir,
    platform,
  });
  if (choice.mode === "latest") return choice.sessionId;
  return createPlanSession(session, projectDir);
}

// runAsk 成功回 {ok:true, text, finish?, sessionId, messageId}；失败回 {ok:false, code}；取消回 {cancelled:true}。
// 取消时不在这里 interrupt：中断动作统一由 connection.js 持有（避免双份 interrupt），迟到回复也不外发。
export async function runAsk(ask, deps) {
  const { session, waitTurn, projectDir, platform, isCancelled = () => false } = deps;
  const onSessionResolved = typeof deps.onSessionResolved === "function" ? deps.onSessionResolved : () => {};

  let sessionId = "";
  try {
    sessionId = await resolveInitialSession(session, ask.session_id || "", projectDir, platform);
    onSessionResolved(sessionId);
  } catch (err) {
    return { ok: false, code: mapOpencodeError(err) };
  }

  for (let attempt = 0; attempt < 2; attempt++) {
    if (isCancelled()) return { cancelled: true };
    try {
      await session.switchAgent({ sessionID: sessionId, agent: BRIDGE_AGENT });
      const beforeList = asArray(await session.context({ sessionID: sessionId }));
      const beforeIds = beforeList.map((m) => m && m.id).filter(Boolean);
      await session.prompt({ sessionID: sessionId, text: typeof ask.prompt === "string" ? ask.prompt : "" });
      if (isCancelled()) return { cancelled: true };
      const terminal = await waitTurn(sessionId, { signal: deps.signal });
      if (isCancelled() || (terminal && (terminal.outcome === "cancelled" || terminal.outcome === "interrupted"))) {
        return { cancelled: true };
      }
      if (terminal && terminal.outcome === "failed") {
        const e = new Error("turn failed");
        const cause = terminal.error || {};
        e.code = cause.type || cause.code;
        e.type = cause.type;
        e.status = cause.status;
        e.message = cause.message || "";
        throw e;
      }
      const afterList = asArray(await session.context({ sessionID: sessionId }));
      const extracted = extractTurnResult(afterList, beforeIds);
      if (!extracted.ok) {
        return { ok: false, code: extracted.code === "session_not_found" ? "agent_failed" : extracted.code };
      }
      return { ok: true, text: extracted.text, finish: extracted.finish, sessionId, messageId: extracted.messageId };
    } catch (err) {
      if (isCancelled()) return { cancelled: true };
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
    }
  }
  return { ok: false, code: "agent_failed" };
}
