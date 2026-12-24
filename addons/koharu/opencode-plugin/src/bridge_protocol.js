// 纯函数：bridge: 1 消息构造 / 解析、退避与错误码、finish 映射。不碰网络、文件或定时器。

import pkg from "../package.json" with { type: "json" };

export const BRIDGE_VERSION = 1;
export const PLUGIN_VERSION = pkg.version;
export const BRIDGE_AGENT = "plan";

export function buildHello({ token, desktopVersion, id } = {}) {
  const payload = {
    token: typeof token === "string" ? token : "",
    bridge: BRIDGE_VERSION,
    plugin_version: PLUGIN_VERSION,
  };
  if (typeof desktopVersion === "string" && desktopVersion !== "") payload.desktop_version = desktopVersion;
  const env = { type: "hello", payload };
  if (typeof id === "string" && id !== "") env.id = id;
  return env;
}

export function buildAnswer({ requestId, text, finish, sessionId, messageId } = {}) {
  const payload = {
    request_id: String(requestId ?? ""),
    text: typeof text === "string" ? text : "",
    session_id: typeof sessionId === "string" ? sessionId : "",
  };
  if (typeof finish === "string" && finish !== "") payload.finish = finish;
  if (typeof messageId === "string" && messageId !== "") payload.message_id = messageId;
  return { type: "answer", payload };
}

export function buildBridgeError({ requestId, code, message } = {}) {
  const payload = { code: String(code || "agent_failed") };
  if (typeof requestId === "string" && requestId !== "") payload.request_id = requestId;
  if (typeof message === "string" && message !== "") payload.message = message;
  return { type: "error", payload };
}

export function buildPong() {
  return { type: "pong", payload: {} };
}

export function buildSessionChanged(projectDir, sessionId) {
  return { type: "session_changed", payload: { project_dir: projectDir, session_id: sessionId } };
}

export function decodeBridgeMessage(raw) {
  let obj = raw;
  if (typeof raw === "string") {
    try {
      obj = JSON.parse(raw);
    } catch {
      return null;
    }
  }
  if (!obj || typeof obj !== "object" || Array.isArray(obj)) return null;
  if (typeof obj.type !== "string" || obj.type === "") return null;
  if (obj.payload !== undefined && (obj.payload === null || typeof obj.payload !== "object" || Array.isArray(obj.payload))) {
    return null;
  }
  return {
    type: obj.type,
    id: typeof obj.id === "string" ? obj.id : "",
    payload: obj.payload ?? {},
  };
}

export function isExpectedHelloOk(msg) {
  return Boolean(msg && msg.type === "hello_ok" && msg.payload && msg.payload.bridge === BRIDGE_VERSION);
}

export function backoffMs(attempt, { baseMs = 250, maxMs = 5000 } = {}) {
  const n = Number.isFinite(attempt) && attempt > 0 ? Math.floor(attempt) : 0;
  return Math.min(maxMs, baseMs * 2 ** n);
}

export function mapFinishReason(finish) {
  if (finish === undefined || finish === null || finish === "") return undefined;
  if (finish === "stop") return "stop";
  if (finish === "length") return "length";
  return "other";
}

function errorSignals(input, depth = 0) {
  if (!input || depth > 2) return { text: "", status: undefined };
  if (typeof input === "string") return { text: input.toLowerCase(), status: undefined };
  if (typeof input !== "object") return { text: "", status: undefined };
  const status = typeof input.status === "number" ? input.status : undefined;
  const parts = [];
  for (const key of ["code", "name", "type", "message"]) {
    const v = input[key];
    if (typeof v === "string") parts.push(v.toLowerCase());
  }
  const nested = errorSignals(input.error, depth + 1);
  if (nested.text) parts.push(nested.text);
  return { text: parts.join(" "), status: status ?? nested.status };
}

export function isSessionNotFoundError(input) {
  const { text, status } = errorSignals(input);
  if (/session[_\s-]*not[_\s-]*found/.test(text) || /sessionnotfound/.test(text)) return true;
  if (/session/.test(text) && (/does not exist/.test(text) || /not found/.test(text) || /no such session/.test(text) || /session expired/.test(text))) {
    return true;
  }
  return status === 404 && /session/.test(text);
}

// opencode 内部错误码：runtime 只把 exact "unavailable" 当桥未连接；opencode 报错（含网络/连接失败、未登录、额度）
// 一律不能返回 "unavailable"，否则 Godot 会误收 unavailable 而非 agent_failed。
export function mapOpencodeError(input) {
  if (isSessionNotFoundError(input)) return "session_not_found";
  const { text, status } = errorSignals(input);
  if (status === 429 || /quota_exceeded|insufficient_quota|rate_limit|ratelimit|\bquota\b/.test(text)) return "quota_exceeded";
  if (
    status === 401 ||
    status === 403 ||
    /unauthorized|unauthenticated|not logged in|please log in|auth_required|invalid api key|no api key/.test(text)
  ) {
    return "unauthorized";
  }
  return "agent_failed";
}
