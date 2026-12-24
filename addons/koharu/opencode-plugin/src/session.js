// 纯函数：会话解析优先级、session_changed 事件映射、回合终态判断与回答文本提取。

import { mapFinishReason, mapOpencodeError } from "./bridge_protocol.js";
import { normalizeProjectDir, projectDirsMatch } from "./discovery.js";

export function unwrapArray(res) {
  if (Array.isArray(res)) return res;
  if (Array.isArray(res?.data)) return res.data;
  return [];
}

function isUsableRootSession(session, projectDir, platform) {
  if (!session || typeof session !== "object") return false;
  if (typeof session.id !== "string" || session.id === "") return false;
  if (session.parentID) return false;
  if (session.time && session.time.archived !== undefined && session.time.archived !== null) return false;
  const dir = session.location && session.location.directory;
  if (typeof dir === "string" && dir !== "") return projectDirsMatch(dir, projectDir, platform);
  return true;
}

export function chooseSessionCandidate({ requestedSessionId, existingSession, latestSession, projectDir, platform } = {}) {
  if (
    typeof requestedSessionId === "string" &&
    requestedSessionId !== "" &&
    isUsableRootSession(existingSession, projectDir, platform) &&
    existingSession.id === requestedSessionId
  ) {
    return { mode: "given", sessionId: requestedSessionId };
  }
  if (isUsableRootSession(latestSession, projectDir, platform)) {
    return { mode: "latest", sessionId: latestSession.id };
  }
  return { mode: "create" };
}

export function latestSessionItemFromList(listResult, projectDir, platform) {
  const items = unwrapArray(listResult);
  for (const item of items) {
    if (isUsableRootSession(item, projectDir, platform)) return item;
  }
  return null;
}

export function sessionChangedFromEvent(event, projectDir, platform) {
  if (!event || typeof event !== "object" || event.type !== "session.created") return null;
  const data = event.data;
  if (!data || typeof data !== "object") return null;
  if (typeof data.sessionID !== "string" || data.sessionID === "") return null;
  if (data.parentID) return null;
  const dir = data.location && data.location.directory;
  if (typeof dir !== "string" || !projectDirsMatch(dir, projectDir, platform)) return null;
  return { project_dir: normalizeProjectDir(projectDir), session_id: data.sessionID };
}

export function isTurnTerminalEvent(event, sessionId) {
  if (!event || typeof event !== "object" || typeof sessionId !== "string" || !sessionId) return null;
  const data = event.data;
  if (!data || typeof data !== "object" || data.sessionID !== sessionId) return null;
  switch (event.type) {
    case "session.execution.succeeded":
      return { outcome: "succeeded" };
    case "session.execution.failed":
      return { outcome: "failed", error: data.error };
    case "session.execution.interrupted":
      return { outcome: "interrupted" };
    case "session.idle":
      return { outcome: "idle" };
    case "session.status":
      if (data.status && data.status.type === "idle") return { outcome: "idle" };
      return null;
    default:
      return null;
  }
}

export function extractTurnResult(messages, beforeIds) {
  const before = beforeIds instanceof Set ? beforeIds : new Set(beforeIds || []);
  const list = Array.isArray(messages) ? messages : [];
  const fresh = list.filter((m) => m && typeof m === "object" && !before.has(m.id));
  const assistants = fresh.filter((m) => m.type === "assistant");
  if (assistants.length === 0) return { ok: false, code: "agent_failed" };

  const parts = [];
  for (const m of assistants) {
    if (Array.isArray(m.content)) {
      for (const c of m.content) {
        if (c && c.type === "text" && typeof c.text === "string" && c.text !== "") parts.push(c.text);
      }
    }
  }
  const text = parts.join("\n").trim();
  if (!text) {
    for (const m of assistants) {
      if (m.error) return { ok: false, code: mapOpencodeError(m.error) };
    }
    return { ok: false, code: "agent_failed" };
  }
  const last = assistants[assistants.length - 1];
  const result = { ok: true, text, messageId: last.id };
  const finish = mapFinishReason(last.finish);
  if (finish !== undefined) result.finish = finish;
  return result;
}
