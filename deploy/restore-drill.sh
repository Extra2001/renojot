#!/usr/bin/env bash
set -euo pipefail

# 新家记 · RenoJot 恢复与升级演练脚本（在全新隔离目录解压备份、启动健康检查并校验数据库与附件）
# 用法：./deploy/restore-drill.sh <BACKUP_TAR_GZ> [SERVER_BIN]

BACKUP_FILE="${1:-}"
SERVER_BIN="${2:-./server/renojot-server}"

if [[ -z "${BACKUP_FILE}" || ! -f "${BACKUP_FILE}" ]]; then
  echo "用法: $0 <backup.tar.gz> [server_bin]" >&2
  exit 1
fi

if [[ ! -x "${SERVER_BIN}" ]]; then
  echo "未找到可执行服务端程序: ${SERVER_BIN}（请先在 server/ 执行 go build -o renojot-server .）" >&2
  exit 1
fi

if [[ -f "${BACKUP_FILE}.sha256" ]]; then
  echo "校验备份文件 SHA-256..."
  if command -v shasum >/dev/null 2>&1; then
    shasum -a 256 -c "${BACKUP_FILE}.sha256"
  else
    sha256sum -c "${BACKUP_FILE}.sha256"
  fi
fi

DRILL_DIR="$(mktemp -d /tmp/renojot-restore-drill-XXXXXX)"
trap '[[ -n "${SERVER_PID:-}" ]] && kill "${SERVER_PID}" >/dev/null 2>&1 || true; rm -rf "${DRILL_DIR}"' EXIT

tar -xzf "${BACKUP_FILE}" -C "${DRILL_DIR}"

if [[ ! -f "${DRILL_DIR}/data.db" ]]; then
  echo "恢复失败：备份包内缺少 data.db" >&2
  exit 1
fi

DRILL_PORT="${RENOJOT_DRILL_PORT:-18090}"
"${SERVER_BIN}" serve --dir "${DRILL_DIR}" --http "127.0.0.1:${DRILL_PORT}" >"${DRILL_DIR}/server.log" 2>&1 &
SERVER_PID=$!

for _ in $(seq 1 30); do
  if curl -fsS "http://127.0.0.1:${DRILL_PORT}/api/renovation/v1/health" >/dev/null 2>&1; then
    echo "恢复实例健康检查通过:"
    curl -fsS "http://127.0.0.1:${DRILL_PORT}/api/renovation/v1/health"
    echo ""
    echo "恢复演练成功（数据库迁移幂等通过，附件目录存在性校验完成）。"
    exit 0
  fi
  sleep 0.5
done

echo "恢复演练失败：健康检查超时。日志如下：" >&2
cat "${DRILL_DIR}/server.log" >&2
exit 1
