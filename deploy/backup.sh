#!/usr/bin/env bash
set -euo pipefail
umask 077
exec python3 "$(dirname "$0")/snapshot.py" backup "${1:-./server/renojot-data}" "${2:-./backups}"
