# 新家记 · RenoJot 公开试用前运维、安全与演练手册（M4）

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

演练脚本会在 `/tmp/renojot-restore-drill-*` 临时目录验证：
1. 压缩包 SHA-256 校验一致；
2. 新版本 `renojot-server` 迁移重放幂等通过、健康检查 `200 OK`；
3. 数据库与受保护附件均保持可读完整（自动化集成测试 `TestM4BackupRestoreAndUpgradeDrill` 亦已验证原图字节 SHA-256 还原一致）。

## 4. 升级流程建议

1. 升级前先在生产数据目录执行 `./deploy/backup.sh`；
2. 使用新版二进制在副本上运行 `./deploy/restore-drill.sh` 验证迁移无报错；
3. 停机替换单二进制 `renojot-server` 并启动，核对 `/api/renovation/v1/health` 返回版本号与状态；
4. 若遇异常，立即回退旧二进制并从步骤 1 的备份恢复。
