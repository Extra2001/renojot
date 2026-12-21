#!/usr/bin/env bash
set -euo pipefail

# 新家记 · RenoJot 生产热备份脚本（同时覆盖 SQLite 数据库与本地受保护附件，并输出 SHA-256 校验清单）
# 用法：./deploy/backup.sh [DATA_DIR] [BACKUP_ROOT]

DATA_DIR="${1:-./server/renojot-data}"
BACKUP_ROOT="${2:-./backups}"
STAMP="$(date -u +%Y%m%dT%H%M%SZ)"
OUT_DIR="${BACKUP_ROOT}/renojot-backup-${STAMP}"

if [[ ! -d "${DATA_DIR}" ]]; then
  echo "数据目录不存在: ${DATA_DIR}" >&2
  exit 1
fi

mkdir -p "${OUT_DIR}"

# 若系统有 sqlite3，优先使用在线 .backup 热备，避免复制正在写入的 WAL 半截页；否则回退复制
if command -v sqlite3 >/dev/null 2>&1 && [[ -f "${DATA_DIR}/data.db" ]]; then
  sqlite3 "${DATA_DIR}/data.db" ".backup '${OUT_DIR}/data.db'"
  if [[ -f "${DATA_DIR}/auxiliary.db" ]]; then
    sqlite3 "${DATA_DIR}/auxiliary.db" ".backup '${OUT_DIR}/auxiliary.db'"
  fi
else
  cp -p "${DATA_DIR}"/*.db* "${OUT_DIR}/" 2>/dev/null || true
fi

# 同步受保护本地附件目录
if [[ -d "${DATA_DIR}/storage" ]]; then
  cp -R "${DATA_DIR}/storage" "${OUT_DIR}/storage"
fi

ARCHIVE_PATH="${BACKUP_ROOT}/renojot-backup-${STAMP}.tar.gz"
tar -czf "${ARCHIVE_PATH}" -C "${OUT_DIR}" .
rm -rf "${OUT_DIR}"

if command -v shasum >/dev/null 2>&1; then
  shasum -a 256 "${ARCHIVE_PATH}" > "${ARCHIVE_PATH}.sha256"
elif command -v sha256sum >/dev/null 2>&1; then
  sha256sum "${ARCHIVE_PATH}" > "${ARCHIVE_PATH}.sha256"
fi

echo "备份完成: ${ARCHIVE_PATH}"
echo "校验文件: ${ARCHIVE_PATH}.sha256"
