#!/usr/bin/env bash
# Koharu 本地检查闸门：
#   1) --import（刷新 class_name 缓存；新增 class_name 脚本后必须先跑；用隔离 APPDATA 运行，
#      不碰用户真实编辑器设置；只对个人手写测试空间 `node_3d/` 下的脚本报错宽容，其余目录仍严格）
#   2) 对所有 GDScript 做 --check-only 语法/类型校验（失败退出码 1）
#   3) 机械红线 grep（addons/koharu 里禁止 Color("...") 字面量；代码与数据里禁止 mentor 前缀标识符；
#      文本卫生：受控文本禁止 U+FFFD、仓库不用的文字脚本与控制字符，拦写入乱码。协议 schema 由 GUT 守卫）
#   4) 全量 GUT（无头），并拦截 GUT 会「静默跳过解析失败测试却仍报 All tests passed」的坑
#   5) Go 运行时：go vet + go test（离线 vendor；缺 go 或低于 1.26 硬失败并给安装提示）
#   6) opencode 插件 JS 单测：node --test tests/opencode-plugin/（缺 node 或低于 20 硬失败并给安装提示）
#
# 用法：bash tools/check.sh [额外的 GUT 参数，例如 -gselect=test_koharu_theme -gunit_test_name=xxx]
# 引擎路径可用环境变量覆盖：GODOT=/path/to/godot_console bash tools/check.sh

set -u

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT" || exit 1

# shellcheck source=tools/text-pattern.sh
source "$ROOT/tools/text-pattern.sh"

GODOT="${GODOT:-D:/GodotHub/Godot_v4.7-stable_mono_win64/Godot_v4.7-stable_mono_win64_console.exe}"
if [ ! -f "$GODOT" ]; then
  echo "check: FAIL - Godot console binary not found: $GODOT" >&2
  echo "check: set GODOT=/path/to/Godot_*_console.exe and retry" >&2
  exit 2
fi

fail() {
  echo "check: FAIL - $*" >&2
  exit 1
}

mkdir -p "$ROOT/.godot"
IMPORT_LOG="$ROOT/.godot/check-import.log"
GUT_LOG="$ROOT/.godot/check-gut.log"

# 过滤掉只属于个人手写测试空间 node_3d/ 的脚本报错（连同它的 at: 行），其余报错原样保留。
filter_node3d_errors() {
  awk '
    { lines[NR] = $0 }
    END {
      for (i = 1; i <= NR; i++) {
        line = lines[i]
        if (line ~ /^[[:space:]]*at: /) {
          if (line ~ /(res:\/\/)?node_3d\//) { lines[i] = "" }
          continue
        }
        if (line ~ /(SCRIPT ERROR|Parse Error|Failed to load script|^ERROR:)/) {
          if (line ~ /(res:\/\/)?node_3d\// || (i < NR && lines[i+1] ~ /^[[:space:]]*at: .*(res:\/\/)?node_3d\//)) {
            lines[i] = ""
            if (i < NR && lines[i+1] ~ /^[[:space:]]*at: /) { lines[i+1] = "" }
          }
        }
      }
      for (i = 1; i <= NR; i++) if (lines[i] != "") print lines[i]
    }
  ' "$1"
}

echo "== 1/6 import =="
# --import 会加载编辑器插件：把用户数据目录指到 .godot/ 下的隔离目录，避免改写真实编辑器设置或触发迁移。
CHECK_APPDATA="$ROOT/.godot/check-appdata"
mkdir -p "$CHECK_APPDATA"
APPDATA="$CHECK_APPDATA" XDG_DATA_HOME="$CHECK_APPDATA" "$GODOT" --headless --path "$ROOT" --import >"$IMPORT_LOG" 2>&1
IMPORT_STATUS=$?
if [ "$IMPORT_STATUS" -ne 0 ]; then
  tail -n 30 "$IMPORT_LOG" >&2
  fail "--import exited with $IMPORT_STATUS"
fi
IMPORT_REPORT="$(filter_node3d_errors "$IMPORT_LOG")"
if printf '%s\n' "$IMPORT_REPORT" | grep -nE "SCRIPT ERROR|Parse Error|Failed to load script|^ERROR:" >/dev/null 2>&1; then
  printf '%s\n' "$IMPORT_REPORT" | grep -nE "SCRIPT ERROR|Parse Error|Failed to load script|^ERROR:" | head -20 >&2
  fail "--import reported errors"
fi
echo "  import OK"

echo "== 2/6 parse check =="
GD_LIST="$(find addons/koharu character_packs tests -name '*.gd' -type f | sort)"
GD_COUNT="$(printf '%s\n' "$GD_LIST" | grep -c '.')"
PARSE_TMP=".godot/check-parse"
if [ -d "$PARSE_TMP" ]; then
  find "$PARSE_TMP" -mindepth 1 -delete 2>/dev/null || true
fi
mkdir -p "$PARSE_TMP"
RUNNING=0
IDX=0
while IFS= read -r file; do
  [ -n "$file" ] || continue
  IDX=$((IDX + 1))
  (
    parse_output="$("$GODOT" --headless --path "$ROOT" --check-only -s "$file" 2>&1)"
    parse_status=$?
    if [ "$parse_status" -ne 0 ] || printf '%s\n' "$parse_output" | grep -qE "Parse Error|SCRIPT ERROR|Failed to load script"; then
      {
        echo "  parse error: $file"
        printf '%s\n' "$parse_output" | grep -E "Parse Error|SCRIPT ERROR|Failed to load script|at:" | head -6
      } > "$PARSE_TMP/$IDX.fail"
    fi
  ) &
  RUNNING=$((RUNNING + 1))
  if [ "$RUNNING" -ge 4 ]; then
    wait
    RUNNING=0
  fi
done <<< "$GD_LIST"
wait
if ls "$PARSE_TMP"/*.fail >/dev/null 2>&1; then
  cat "$PARSE_TMP"/*.fail >&2
  find "$PARSE_TMP" -mindepth 1 -delete 2>/dev/null || true
  rmdir "$PARSE_TMP" 2>/dev/null || true
  fail "parse check found broken scripts"
fi
find "$PARSE_TMP" -mindepth 1 -delete 2>/dev/null || true
rmdir "$PARSE_TMP" 2>/dev/null || true
echo "  $GD_COUNT scripts OK"

echo "== 3/6 static guard =="
if grep -rn 'Color("' addons/koharu --include='*.gd' >/dev/null 2>&1; then
  grep -rn 'Color("' addons/koharu --include='*.gd' >&2
  fail 'hardcoded Color("...") in addons/koharu; use KoharuTheme tokens'
fi
if grep -rniE '\bmentor' addons/koharu character_packs tests protocol --include='*.gd' --include='*.json' --include='*.tres' --include='*.tscn' --include='*.cfg' >/dev/null 2>&1; then
  grep -rniE '\bmentor' addons/koharu character_packs tests protocol --include='*.gd' --include='*.json' --include='*.tres' --include='*.tscn' --include='*.cfg' >&2
  fail 'mentor-prefixed name found in code or data; use koharu naming'
fi
# 文本卫生：受控文本禁止替换符、仓库未使用的文字脚本（阿拉伯 / 天城文 / 西里尔 / 希伯来 / 泰 / 韩）与控制字符；
# 排除三方 addons/gut 与个人 node_3d/。夹带的英文错词扫描兜不住，仍需回读。每批 20 个文件喂 grep，
# 避免 xargs 在 Windows 大环境下 "environment is too large for exec" 静默漏检（也不要改成 xargs）。
TEXT_FILES="$(git ls-files --cached --others --exclude-standard -- '*.md' '*.gd' '*.json' '*.sh' '*.cfg' '*.tscn' '*.tres' '*.txt' '*.yml' '*.yaml' '*.gdshader' '*.uid' 2>/dev/null | grep -v '^addons/gut/' | grep -v '^node_3d/' || true)"
GARBLED=""
if [ -n "$TEXT_FILES" ]; then
  TEXT_BATCH=()
  flush_text_batch() {
    if [ "${#TEXT_BATCH[@]}" -gt 0 ]; then
      GARBLED="$GARBLED$(grep -nHP "$GARBLE_PATTERN" "${TEXT_BATCH[@]}" 2>/dev/null || true)"$'\n'
      TEXT_BATCH=()
    fi
  }
  while IFS= read -r text_file; do
    [ -n "$text_file" ] || continue
    TEXT_BATCH+=("$text_file")
    if [ "${#TEXT_BATCH[@]}" -ge 20 ]; then flush_text_batch; fi
  done <<< "$TEXT_FILES"
  flush_text_batch
  if printf '%s' "$GARBLED" | grep -q .; then
    printf '%s\n' "$GARBLED" | head -30 >&2
    fail 'garbled text found (replacement char / unexpected script / control char); rewrite the affected lines'
  fi
fi
echo "  no hardcoded color literals, mentor identifiers, or garbled text"

echo "== 4/6 GUT =="
"$GODOT" --headless --path "$ROOT" -s addons/gut/gut_cmdln.gd -gexit "$@" >"$GUT_LOG" 2>&1
GUT_STATUS=$?
if grep -nE "Ignoring script|Parse Error|SCRIPT ERROR|Failed to load script|Unexpected Errors|^ERROR:" "$GUT_LOG" >/dev/null 2>&1; then
  grep -nE "Ignoring script|Parse Error|SCRIPT ERROR|Failed to load script|Unexpected Errors|^ERROR:" "$GUT_LOG" | head -20 >&2
  fail "GUT log contains errors or silently ignored test scripts"
fi
tail -n 18 "$GUT_LOG"
if [ "$GUT_STATUS" -ne 0 ]; then
  fail "GUT exited with $GUT_STATUS"
fi
if ! grep -q "All tests passed!" "$GUT_LOG"; then
  fail "GUT did not report 'All tests passed!'"
fi

echo "== 5/6 go vet + go test =="
# shellcheck source=tools/go-version.sh
source "$ROOT/tools/go-version.sh"
if ! require_go_126; then
  fail "go >= 1.26 is required to run runtime checks"
fi
GO_VET_LOG="$ROOT/.godot/check-go-vet.log"
GO_TEST_LOG="$ROOT/.godot/check-go-test.log"
if ! (cd "$ROOT/runtime" && GOFLAGS=-mod=vendor GOTOOLCHAIN=local GOPROXY=off go vet ./... >"$GO_VET_LOG" 2>&1); then
  tail -n 30 "$GO_VET_LOG" >&2
  fail "go vet failed"
fi
if ! (cd "$ROOT/runtime" && GOFLAGS=-mod=vendor GOTOOLCHAIN=local GOPROXY=off go test -count=1 ./... >"$GO_TEST_LOG" 2>&1); then
  tail -n 40 "$GO_TEST_LOG" >&2
  fail "go test failed"
fi
cat "$GO_TEST_LOG"

echo "== 6/6 opencode plugin node:test =="
# shellcheck source=tools/node-version.sh
source "$ROOT/tools/node-version.sh"
if ! require_node_20; then
  fail "node >= 20 is required to run opencode plugin checks (https://nodejs.org/)"
fi
NODE_TEST_LOG="$ROOT/.godot/check-node-test.log"
if ! node --test --test-timeout=10000 tests/opencode-plugin/*.test.mjs >"$NODE_TEST_LOG" 2>&1; then
  tail -n 40 "$NODE_TEST_LOG" >&2
  fail "node --test failed"
fi
tail -n 12 "$NODE_TEST_LOG"

echo "check: OK"
