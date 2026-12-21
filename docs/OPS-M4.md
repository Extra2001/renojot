# 新家记 · RenoJot 公开试用前运维、安全与演练手册（M5）

本文档说明将单进程 `renojot-server` 投入家庭长期试用或受控公开试用前的安全配置、数据备份与恢复演练流程。**在完成至少一次完整恢复演练前，不建议接收真实家庭装修资料。**

## 1. 关键环境变量

| 变量名 | 默认值 | 说明 |
|---|---|---|
| `RENOJOT_REGISTRATION_MODE` | `open` | 注册策略：`open`（开放注册）、`invite_only`（仅持有效邀请码注册）、`closed`（关闭新注册） |
| `RENOJOT_MAX_PROJECT_STORAGE_MB` | `500` | 单项目受保护附件空间配额（MB），超额时返回 `413` 并拒绝上传 |
| `RENOJOT_MAX_UPLOAD_BYTES` | `20971520` | 单个附件大小上限（字节，默认 20 MB） |
| `RENOJOT_AUTH_RATE_LIMIT_PER_MIN` | `60` | 认证、注册、密码重置接口每 IP 每分钟最大请求数（超限返回 `429`） |

## 2. 运维端与权限隔离检查

- 客户端普通用户（含项目所有者、家庭管理员、外部协作者、访客）均属于 `users` 认证集合，**绝不持有** PocketBase `_superusers` 凭据。
- 所有运维 API（`/api/backups`、`/api/settings`、`/api/logs`、`/api/collections`）与后台 Dashboard（`/_/`）均禁止普通账号访问；生产 Nginx 须按 [deploy/nginx.example.conf](../deploy/nginx.example.conf) 限制 `/_/` 仅允许内网或运维跳板机来源。
- 业务审计日志保存在系统集合 `audit_logs` 中（客户端不可直接读写），家庭成员可通过「我的 → 关键操作记录」查看本项目邀请、转让、导出等操作轨迹。

## 3. 备份与恢复演练步骤

### 3.1 执行热备份（SQLite + 受保护本地附件）

两个脚本与同目录的 `snapshot.py` 一起部署。需要 Bash 和带 SQLite 的 Python 3.9+。备份进程须有源目录读写权限，以便 SQLite 管理 WAL 共享内存。只打开现有数据库，使用 SQLite 在线备份接口。缺失或空的主库、数据库错误、缺少业务表、附件缺失或大小不符都会中止。附件复制期间发生并发删除时，需检查源数据后重新备份。

```bash
chmod +x deploy/backup.sh deploy/restore-drill.sh
./deploy/backup.sh ./server/renojot-data ./backups
```

建议配合系统 cron 每日自动备份，并将生成的 `.tar.gz` 与 `.sha256` 异地同步至独立磁盘或加密网盘。

### 3.2 隔离目录恢复与升级演练

```bash
cd server && go build -o renojot-server . && cd ..
./deploy/restore-drill.sh ./backups/renojot-backup-<时间戳>.tar.gz ./server/renojot-server
```

只演练来自可信来源的备份。必须同时保留包内 `manifest.json` 和包旁的 `.sha256`，校验和用于发现损坏，不提供来源认证。M4 旧包没有业务清单，不能直接通过新脚本验收。请在升级前用新脚本重新备份，并用当前版本服务端验证。

1. 核对指定压缩包本身的 SHA-256，在全新临时目录中解包。
2. 检查主库及可选辅助库的 SQLite 完整性和外键，核对 19 张业务表的行数与内容摘要。按数据库引用逐一检查原始附件的路径、长度、SHA-256。
3. 用可用的本机端口启动指定服务端，验证健康响应，停止实例并再次核对数据。允许新增字段。若升级会删除原字段或改变已有业务数据，脚本会报告差异，需审核迁移后再决定是否升级。
4. 可在仓库根目录运行 `python3 deploy/test_backup.py ./server/renojot-server` 验证正常与异常路径。测试仅使用临时合成数据。

## 4. 升级流程建议

1. 升级前先在生产数据目录执行 `./deploy/backup.sh`；
2. 使用新版二进制在副本上运行 `./deploy/restore-drill.sh` 验证迁移无报错；
3. 停机替换单二进制 `renojot-server` 并启动，核对 `/api/renovation/v1/health` 返回版本号与状态；
4. 若遇异常，立即回退旧二进制并从步骤 1 的备份恢复。
