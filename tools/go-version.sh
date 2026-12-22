#!/usr/bin/env bash
# 供 tools/check.sh 与 tools/build-runtime.sh source：校验 Go 工具链版本 >= 1.26。
# 成功返回 0；失败把原因写到 stderr 并返回 1。

require_go_126() {
  if ! command -v go >/dev/null 2>&1; then
    echo "go not found; install Go >= 1.26 and retry" >&2
    return 1
  fi
  local full minor
  full="$(go env GOVERSION 2>/dev/null || true)"
  minor="$(printf '%s' "$full" | sed -nE 's/^go1\.([0-9]+).*/\1/p')"
  if [ -z "$minor" ] || [ "$minor" -lt 26 ]; then
    echo "go >= 1.26 is required (found: ${full:-unknown}); install it and retry" >&2
    return 1
  fi
  return 0
}
