#!/usr/bin/env bash
# 文本卫生检查：扫描任意文本文件（或 stdin）里的替换符 / 非预期文字脚本 / 控制字符。
# 供 .workbuddy 本地存档、交接文档、issue 评论正文等不受 tools/check.sh 覆盖的文本使用。
# 用法：bash tools/check-text.sh <file...|->

set -u

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=tools/text-pattern.sh
source "$ROOT/tools/text-pattern.sh"

if [ "$#" -lt 1 ]; then
  echo "usage: check-text.sh <file...|->" >&2
  exit 2
fi

fail=0
for target in "$@"; do
  if [ "$target" = "-" ]; then
    findings="$(cat | grep -nHP "$GARBLE_PATTERN" 2>/dev/null || true)"
    if [ -n "$findings" ]; then
      echo "check-text: garbled text on stdin" >&2
      printf '%s\n' "$findings" | head -30 >&2
      fail=1
    fi
    continue
  fi
  if [ ! -f "$target" ]; then
    echo "check-text: not a file: $target" >&2
    fail=1
    continue
  fi
  findings="$(grep -nHP "$GARBLE_PATTERN" "$target" 2>/dev/null || true)"
  if [ -n "$findings" ]; then
    echo "check-text: garbled text in $target" >&2
    printf '%s\n' "$findings" | head -30 >&2
    fail=1
  fi
done

if [ "$fail" -ne 0 ]; then
  exit 1
fi
echo "check-text: OK"
