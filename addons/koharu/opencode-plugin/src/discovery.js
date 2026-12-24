// 纯函数：桥发现文件路径、规范化与匹配。不 import fs / net，不写盘、不联网。

import { BRIDGE_VERSION } from "./bridge_protocol.js";

export function normalizeProjectDir(input) {
  if (typeof input !== "string") return "";
  const replaced = input.trim().replace(/\\/g, "/");
  if (!replaced) return "";
  const isAbsolute = replaced.startsWith("/");
  const driveRootMatch = /^[A-Za-z]:\//.test(replaced);
  const parts = replaced.split("/");
  const out = [];
  for (const part of parts) {
    if (!part || part === ".") continue;
    if (part === "..") {
      const last = out[out.length - 1];
      if (out.length > 0 && last !== ".." && !/^[A-Za-z]:$/.test(last)) {
        out.pop();
      } else if (!isAbsolute && !driveRootMatch) {
        out.push("..");
      }
      continue;
    }
    out.push(part);
  }
  let result = (isAbsolute ? "/" : "") + out.join("/");
  if (driveRootMatch && out.length === 1 && /^[A-Za-z]:$/.test(result)) {
    result += "/";
  }
  if (!result) return isAbsolute ? "/" : "";
  while (result.length > 1 && result.endsWith("/") && !/^[A-Za-z]:\/$/.test(result)) {
    result = result.slice(0, -1);
  }
  return result;
}

function stripTrailingSlashes(value) {
  let s = value.trim().replace(/\\/g, "/");
  while (s.length > 1 && s.endsWith("/")) s = s.slice(0, -1);
  return s;
}

export function discoveryDirForPlatform(platform, env) {
  const source = env || {};
  if (platform === "win32") {
    const base = typeof source.LOCALAPPDATA === "string" ? source.LOCALAPPDATA.trim() : "";
    if (!base) throw new Error("discovery: LOCALAPPDATA is required on win32");
    return `${stripTrailingSlashes(base)}/koharu/bridge`;
  }
  if (platform === "darwin") {
    const home = typeof source.HOME === "string" ? source.HOME.trim() : "";
    if (!home) throw new Error("discovery: HOME is required on darwin");
    return `${stripTrailingSlashes(home)}/Library/Application Support/koharu/bridge`;
  }
  const xdg = typeof source.XDG_STATE_HOME === "string" ? source.XDG_STATE_HOME.trim() : "";
  if (xdg) return `${stripTrailingSlashes(xdg)}/koharu/bridge`;
  const home = typeof source.HOME === "string" ? source.HOME.trim() : "";
  if (!home) throw new Error("discovery: HOME or XDG_STATE_HOME is required");
  return `${stripTrailingSlashes(home)}/.local/state/koharu/bridge`;
}

export function parseDiscoveryFileName(name) {
  if (typeof name !== "string") return null;
  const m = /^runtime-(\d+)\.json$/.exec(name);
  if (!m) return null;
  const pid = Number(m[1]);
  return Number.isSafeInteger(pid) && pid > 0 ? pid : null;
}

export function projectDirsMatch(a, b, platform) {
  const na = normalizeProjectDir(a);
  const nb = normalizeProjectDir(b);
  if (!na || !nb) return false;
  if (platform === "win32") return na.toLowerCase() === nb.toLowerCase();
  return na === nb;
}

function parseValidEntries(files, projectDir, platform) {
  if (!Array.isArray(files)) return [];
  const out = [];
  for (const item of files) {
    if (!item || typeof item !== "object") continue;
    const filePid = parseDiscoveryFileName(item.name);
    if (filePid === null || typeof item.content !== "string") continue;
    let parsed;
    try {
      parsed = JSON.parse(item.content);
    } catch {
      continue;
    }
    if (!parsed || typeof parsed !== "object" || Array.isArray(parsed)) continue;
    if (!Number.isInteger(parsed.port) || parsed.port < 1 || parsed.port > 65535) continue;
    if (typeof parsed.token !== "string" || parsed.token.length === 0) continue;
    if (parsed.pid !== filePid) continue;
    if (typeof parsed.runtime !== "string" || parsed.runtime.length === 0) continue;
    if (!projectDirsMatch(parsed.project_dir, projectDir, platform)) continue;
    out.push(parsed);
  }
  return out;
}

export function matchDiscoveryFiles(files, projectDir, platform) {
  const byPid = new Map();
  for (const parsed of parseValidEntries(files, projectDir, platform)) {
    if (parsed.bridge !== BRIDGE_VERSION) continue;
    if (!byPid.has(parsed.pid)) {
      byPid.set(parsed.pid, {
        port: parsed.port,
        token: parsed.token,
        bridge: parsed.bridge,
        runtime: parsed.runtime,
        pid: parsed.pid,
        project_dir: normalizeProjectDir(parsed.project_dir),
        fileName: `runtime-${parsed.pid}.json`,
      });
    }
  }
  return [...byPid.values()].sort((a, b) => b.pid - a.pid);
}

// 项目目录匹配且字段有效、但 bridge 协议号不符的发现文件存在（用于区分「版本需更新」与「未就绪」）。
export function hasBridgeVersionMismatch(files, projectDir, platform) {
  for (const parsed of parseValidEntries(files, projectDir, platform)) {
    if (parsed.bridge !== BRIDGE_VERSION) return true;
  }
  return false;
}
