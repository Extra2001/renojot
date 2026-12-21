#!/bin/sh
set -eu
cd "$(dirname "$0")/../.."
dest=${1:?pass a fresh work directory outside the checkout}
mkdir -p "$dest"
dest=$(cd "$dest" && pwd)
src=$(mktemp -d "$dest/src.XXXXXX")
trap 'rm -rf "$src"' EXIT
git archive 9b5919c server > "$src/base.tar"
tar xf "$src/base.tar" -C "$src"
arch=$(docker info --format '{{.Architecture}}')
case "$arch" in
 aarch64|arm64) arch=arm64;;
 amd64|x86_64) arch=amd64;;
 *) echo "unsupported Docker architecture: $arch" >&2; exit 1;;
esac
build() {
 python3 -c 'import json,sys;print(json.dumps({"Replace":{sys.argv[1]+"/m6probe.go":sys.argv[2]}}))' "$1" "$PWD/deploy/perf/probe.go" > "$src/overlay.json"
 (cd "$1" && CGO_ENABLED=0 GOOS=linux GOARCH=$arch go build -trimpath -ldflags="-s -w" -overlay "$src/overlay.json" -o "$dest/$2" .)
}
build "$src/server" before
build "$PWD/server" after
