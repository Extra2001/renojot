#!/usr/bin/env bash
set -euo pipefail
umask 077
exec python3 "$(dirname "$0")/snapshot.py" drill "${1:?请指定备份包}" "${2:-./server/renojot-server}"
