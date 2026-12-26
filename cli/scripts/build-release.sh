#!/bin/sh
set -eu

VERSION="${1:-0.2.0}"
VERSION="${VERSION#v}"
case "$VERSION" in
  '' | *[!0-9A-Za-z.+-]*)
    echo "usage: $0 <version> (e.g. 0.2.0)" >&2
    exit 2
    ;;
esac

SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
CLI_DIR=$(CDPATH= cd -- "$SCRIPT_DIR/.." && pwd)
REPO_DIR=$(CDPATH= cd -- "$CLI_DIR/.." && pwd)
TAG="cli-v$VERSION"
OUT_DIR="$CLI_DIR/build/release/$TAG"

rm -rf "$OUT_DIR"
mkdir -p "$OUT_DIR"

WORK_DIR=$(mktemp -d)
cleanup() {
  rm -rf "$WORK_DIR"
}
trap cleanup EXIT INT TERM

ARCHIVES=""
for target in darwin/amd64 darwin/arm64 linux/amd64 linux/arm64 windows/amd64; do
  os=${target%/*}
  arch=${target#*/}
  bin=renojot
  ext=tar.gz
  if [ "$os" = windows ]; then
    bin=renojot.exe
    ext=zip
  fi
  stage="$WORK_DIR/$os-$arch"
  mkdir -p "$stage"
  (
    cd "$CLI_DIR"
    CGO_ENABLED=0 GOOS="$os" GOARCH="$arch" go build \
      -trimpath -buildvcs=false \
      -ldflags="-s -w -X github.com/Extra2001/renojot/cli/internal/core.Version=$VERSION" \
      -o "$stage/$bin" .
  )
  cp "$CLI_DIR/README.md" "$stage/README.md"
  cp "$CLI_DIR/API_COVERAGE.md" "$stage/API_COVERAGE.md"
  cp "$CLI_DIR/SECURITY_AUDIT.md" "$stage/SECURITY_AUDIT.md"
  cp "$REPO_DIR/skills/renojot-cli/SKILL.md" "$stage/SKILL.md"
  cp "$REPO_DIR/LICENSE" "$stage/LICENSE"
  name="RenoJot-CLI-v$VERSION-$os-$arch"
  if [ "$os" = windows ]; then
    python3 - "$stage" "$OUT_DIR/$name.zip" <<'PY'
import os
import sys
import zipfile

stage, out = sys.argv[1], sys.argv[2]
with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED) as zf:
    for name in sorted(os.listdir(stage)):
        path = os.path.join(stage, name)
        info = zipfile.ZipInfo(name, date_time=(2026, 1, 1, 0, 0, 0))
        info.compress_type = zipfile.ZIP_DEFLATED
        info.external_attr = (0o755 if name.endswith(".exe") else 0o644) << 16
        with open(path, "rb") as f:
            zf.writestr(info, f.read())
PY
  else
    COPYFILE_DISABLE=1 tar -czf "$OUT_DIR/$name.tar.gz" -C "$stage" "$bin" README.md API_COVERAGE.md SECURITY_AUDIT.md SKILL.md LICENSE
  fi
  rm -rf "$stage"
  if [ -z "$ARCHIVES" ]; then
    ARCHIVES="$name.$ext"
  else
    ARCHIVES="$ARCHIVES $name.$ext"
  fi
done

sha256() {
  if command -v shasum >/dev/null 2>&1; then
    shasum -a 256 "$1" | awk '{print $1}'
  else
    sha256sum "$1" | awk '{print $1}'
  fi
}

: > "$OUT_DIR/SHA256SUMS.txt"
for archive in $ARCHIVES; do
  printf '%s  %s\n' "$(sha256 "$OUT_DIR/$archive")" "$archive" >> "$OUT_DIR/SHA256SUMS.txt"
done

echo "Built CLI v$VERSION artifacts in $OUT_DIR"
echo "Suggested release tag: $TAG"
ls -lh "$OUT_DIR"
