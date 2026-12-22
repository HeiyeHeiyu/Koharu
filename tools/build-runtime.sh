#!/usr/bin/env bash
# 构建 koharu-runtime 六平台发布包（zip + CHECKSUMS.txt）到 runtime/build/（已 gitignore）。
# 用法：bash tools/build-runtime.sh [version]
#   缺省版本取 runtime/internal/version/version.go 的 Version；Windows 目标带 -H=windowsgui 不弹控制台。
# 依赖：go >= 1.26；打包优先 zip 命令，否则用 python3/python 的 zipfile 兜底。

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
RUNTIME_DIR="$ROOT/runtime"
OUT_DIR="$RUNTIME_DIR/build"

if ! command -v go >/dev/null 2>&1; then
  echo "build-runtime: go not found; install Go >= 1.26" >&2
  exit 1
fi
GO_VERSION="$(go env GOVERSION)"
GO_MINOR="$(printf '%s' "$GO_VERSION" | sed -nE 's/^go1\.([0-9]+).*/\1/p')"
if [ -z "$GO_MINOR" ] || [ "$GO_MINOR" -lt 26 ]; then
  echo "build-runtime: Go >= 1.26 required (found ${GO_VERSION:-unknown})" >&2
  exit 1
fi

VERSION="${1:-$(sed -nE 's/^var Version = "([^"]+)"/\1/p' "$RUNTIME_DIR/internal/version/version.go")}"
if [ -z "$VERSION" ]; then
  echo "build-runtime: cannot determine version" >&2
  exit 1
fi
if ! printf '%s' "$VERSION" | grep -qE '^[0-9]+\.[0-9]+\.[0-9]+([.-][0-9A-Za-z.-]+)?$'; then
  echo "build-runtime: invalid semver: $VERSION" >&2
  exit 1
fi

mkdir -p "$OUT_DIR"
rm -f "$OUT_DIR"/koharu-runtime_"${VERSION}"_*.zip "$OUT_DIR/CHECKSUMS.txt"

STAGE_ROOT="$(mktemp -d)"
trap 'rm -rf "$STAGE_ROOT"' EXIT

TARGETS=("windows amd64" "windows arm64" "linux amd64" "linux arm64" "darwin amd64" "darwin arm64")

make_zip() {
  local src_dir="$1" out_zip="$2"
  if command -v zip >/dev/null 2>&1; then
    (cd "$src_dir" && zip -q -r "$out_zip" .)
  elif command -v python3 >/dev/null 2>&1 || command -v python >/dev/null 2>&1; then
    local py="python3"
    if ! command -v python3 >/dev/null 2>&1; then
      py="python"
    fi
    "$py" - "$src_dir" "$out_zip" <<'PYEOF'
import os
import sys
import zipfile

src, out = sys.argv[1], sys.argv[2]
with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED) as archive:
    for name in sorted(os.listdir(src)):
        archive.write(os.path.join(src, name), arcname=name)
PYEOF
  else
    echo "build-runtime: need 'zip' or python3 to package archives" >&2
    exit 1
  fi
}

for target in "${TARGETS[@]}"; do
  read -r goos goarch <<< "$target"
  stage="$STAGE_ROOT/${goos}_${goarch}"
  mkdir -p "$stage"
  ext=""
  if [ "$goos" = "windows" ]; then
    ext=".exe"
  fi
  bin_name="koharu-runtime${ext}"
  ldflags="-s -w"
  if [ "$goos" = "windows" ]; then
    ldflags="$ldflags -H=windowsgui"
  fi
  ldflags="$ldflags -X github.com/HeiyeHeiyu/koharu/runtime/internal/version.Version=${VERSION}"
  echo "building ${goos}/${goarch} ..."
  (
    cd "$RUNTIME_DIR"
    CGO_ENABLED=0 GOOS="$goos" GOARCH="$goarch" GOFLAGS=-mod=vendor GOTOOLCHAIN=local GOPROXY=off \
      go build -trimpath -ldflags "$ldflags" -o "$stage/$bin_name" ./cmd/koharu-runtime
  )
  cp "$RUNTIME_DIR/LICENSE" "$RUNTIME_DIR/THIRD_PARTY_NOTICES.md" "$RUNTIME_DIR/README.md" "$stage/"
  make_zip "$stage" "$OUT_DIR/koharu-runtime_${VERSION}_${goos}_${goarch}.zip"
done

(
  cd "$OUT_DIR"
  sha256sum koharu-runtime_"${VERSION}"_*.zip > CHECKSUMS.txt
)
echo "built ${#TARGETS[@]} targets in $OUT_DIR"
cat "$OUT_DIR/CHECKSUMS.txt"
