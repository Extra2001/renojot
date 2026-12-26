#!/bin/sh
set -eu

# 用法: scripts/build-web-release.sh <API_BASE_URL> [输出目录]
# 构建使用本地 CanvasKit 的生产 Web 包，并剔除当前 dart2js 构建不会加载的
# 引擎变体（skwasm/wimp/webparagraph）、调试符号与 source map 后再打包。

if [ "$#" -lt 1 ] || [ -z "$1" ]; then
  echo "usage: $0 <API_BASE_URL> [output_dir]" >&2
  exit 2
fi
API_BASE_URL="$1"

SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
CLIENT_DIR=$(CDPATH= cd -- "$SCRIPT_DIR/.." && pwd)

VERSION_LINE=$(sed -n 's/^version:[[:space:]]*//p' "$CLIENT_DIR/pubspec.yaml" | head -n 1)
VERSION=${VERSION_LINE%%+*}
case "$VERSION" in
  '' | *[!0-9A-Za-z.+-]*)
    echo "invalid pubspec.yaml version: $VERSION_LINE" >&2
    exit 2
    ;;
esac

OUT_DIR=${2:-"$CLIENT_DIR/build/release/v$VERSION"}
mkdir -p "$OUT_DIR"
OUT_DIR=$(CDPATH= cd -- "$OUT_DIR" && pwd)
ARTIFACT="$OUT_DIR/RenoJot-v$VERSION-web.zip"

WORK_DIR=$(mktemp -d)
cleanup() {
  rm -rf "$WORK_DIR"
}
trap cleanup EXIT INT TERM
BUILD_DIR="$WORK_DIR/web"

(
  cd "$CLIENT_DIR"
  flutter build web \
    --release \
    --no-web-resources-cdn \
    --dart-define=API_BASE_URL="$API_BASE_URL" \
    --output "$BUILD_DIR"
)

python3 - "$BUILD_DIR" "$ARTIFACT" <<'PY'
import json
import os
import re
import shutil
import sys
import zipfile

root, out_zip = sys.argv[1], sys.argv[2]
bootstrap = os.path.join(root, "flutter_bootstrap.js")
with open(bootstrap, encoding="utf-8") as f:
    source = f.read()
match = re.search(r"_flutter\.buildConfig\s*=\s*(\{.*?\});", source, re.S)
if not match:
    sys.exit("flutter_bootstrap.js 缺少 buildConfig")
build_config = json.loads(match.group(1))
targets = {
    build.get("compileTarget")
    for build in build_config.get("builds", [])
    if isinstance(build, dict)
}

def remove(path):
    if os.path.isdir(path):
        shutil.rmtree(path)
    elif os.path.exists(path):
        os.remove(path)

canvaskit = os.path.join(root, "canvaskit")
for dirpath, _, filenames in os.walk(canvaskit):
    for name in filenames:
        if name.endswith(".symbols"):
            os.remove(os.path.join(dirpath, name))
remove(os.path.join(root, "flutter.js.map"))

if "dart2wasm" not in targets:
    for name in sorted(os.listdir(canvaskit)):
        if name.startswith("skwasm") or name.startswith("wimp"):
            remove(os.path.join(canvaskit, name))
    remove(os.path.join(canvaskit, "webparagraph"))

required = [
    "index.html",
    "main.dart.js",
    "flutter_bootstrap.js",
    "canvaskit/canvaskit.js",
    "canvaskit/canvaskit.wasm",
    "canvaskit/chromium/canvaskit.js",
    "canvaskit/chromium/canvaskit.wasm",
]
for rel in required:
    if not os.path.isfile(os.path.join(root, rel)):
        sys.exit(f"缺少 Web 运行必需文件: {rel}")

files = []
for dirpath, dirnames, filenames in os.walk(root):
    dirnames.sort()
    for name in sorted(filenames):
        full = os.path.join(dirpath, name)
        files.append(os.path.relpath(full, root).replace(os.sep, "/"))

with zipfile.ZipFile(out_zip, "w", zipfile.ZIP_DEFLATED, compresslevel=9) as zf:
    for rel in sorted(files):
        info = zipfile.ZipInfo(rel, date_time=(2026, 1, 1, 0, 0, 0))
        info.compress_type = zipfile.ZIP_DEFLATED
        info.external_attr = 0o644 << 16
        with open(os.path.join(root, rel), "rb") as f:
            zf.writestr(info, f.read())
PY

sha256() {
  if command -v shasum >/dev/null 2>&1; then
    shasum -a 256 "$1" | awk '{print $1}'
  else
    sha256sum "$1" | awk '{print $1}'
  fi
}

: > "$OUT_DIR/SHA256SUMS.txt"
for artifact in "$OUT_DIR"/RenoJot-v"$VERSION"-*; do
  [ -f "$artifact" ] || continue
  printf '%s  %s\n' "$(sha256 "$artifact")" "$(basename "$artifact")" >> "$OUT_DIR/SHA256SUMS.txt"
done

echo "Built Web v$VERSION artifact: $ARTIFACT"
ls -lh "$ARTIFACT"
cat "$OUT_DIR/SHA256SUMS.txt"
