#!/usr/bin/env bash
# 供 tools/check.sh source：校验 Node.js 版本 >= 20。
# 成功返回 0；失败把原因写到 stderr 并返回 1。

require_node_20() {
  if ! command -v node >/dev/null 2>&1; then
    echo "node not found; install Node.js >= 20 from https://nodejs.org/ and retry" >&2
    return 1
  fi
  local full major
  full="$(node --version 2>/dev/null || true)"
  major="$(printf '%s' "$full" | sed -nE 's/^v([0-9]+)\..*/\1/p')"
  if [ -z "$major" ] || [ "$major" -lt 20 ]; then
    echo "node >= 20 is required (found: ${full:-unknown}); install Node.js >= 20 from https://nodejs.org/ and retry" >&2
    return 1
  fi
  return 0
}
