# RenoJot CLI 接口覆盖清单

盘点日期：2026-12-26；对照源码：`server/internal/*/routes.go`、`server/internal/ops/ops.go`、`server/internal/export/routes.go` 与 PocketBase 标准认证/文件端点。

验证方式：`cli/` 下 Go 单元/命令测试（81 项顶层测试，`go test -count=1 ./...` 与 `go test -race ./...` 全通过）+ 隔离临时服务端真实 E2E（端口 `127.0.0.1:18090`，临时数据目录，59 组检查，全部通过）。`[x]` 表示该接口已由对应 CLI 命令在真实服务端跑通，且命令包有单元测试覆盖；`[ ]` 表示本 CLI 明确不提供。

## 系统、认证与文件

| 状态 | 方法与路径 | CLI 命令 | 说明 |
|---|---|---|---|
| [x] | `GET /api/renovation/v1/health` | `renojot health` | 无需登录；返回服务端版本 |
| [x] | `POST /api/collections/users/auth-with-password` | `renojot auth login <email>` | 保存令牌到 `0600` 配置；令牌不打印 |
| [x] | `POST /api/collections/users/auth-refresh` | `renojot auth whoami`；业务请求 401 自动续期 | 仅配置来源的令牌写回配置，环境变量/参数令牌不落盘 |
| [x] | `POST /api/renovation/v1/auth/register` | `renojot auth register --email ...` | 封闭/邀请制由服务端校验 |
| [x] | `POST /api/renovation/v1/auth/password-reset/request` | `renojot auth password-reset --email ...` | 统一防枚举响应 |
| [x] | `POST /api/renovation/v1/auth/delete-account` | `renojot auth delete-account --password-stdin --yes` | 成功后清除本地会话 |
| [x] | （无服务端接口，本地清除会话） | `renojot auth logout` | 保留服务器地址 |
| [x] | `POST /api/files/token` | `renojot files token` | 受保护附件短时文件令牌 |
| [x] | `GET /api/files/{collectionId}/{recordId}/{fileName}` | `renojot files download --collection-id --record-id --file-name [--thumb] [--out]` | 路径 `recordId` 为附件 DTO 的 `id`（附件集合记录 id），支持 `--out -` |
| [ ] | `GET/POST /api/realtime`（SSE） | 不提供 | 仅客户端实时推送；CLI/Agent 按需重新查询 REST 列表（已有约定说明） |

## 项目、成员、邀请与运维

| 状态 | 方法与路径 | CLI 命令 |
|---|---|---|
| [x] | `GET /api/renovation/v1/projects` | `renojot projects list` |
| [x] | `POST /api/renovation/v1/projects` | `renojot projects create --name ...` |
| [x] | `GET /api/renovation/v1/projects/{id}` | `renojot projects get <project-id>` |
| [x] | `PATCH /api/renovation/v1/projects/{id}` | `renojot projects update <project-id> --name ...` |
| [x] | `DELETE /api/renovation/v1/projects/{id}` | `renojot projects delete <project-id> --confirm-name ... --yes` |
| [x] | `GET /api/renovation/v1/projects/{id}/members` | `renojot projects members <project-id>` |
| [x] | `DELETE /api/renovation/v1/projects/{id}/members/{memberId}` | `renojot projects remove-member <project-id> <member-id> --yes` |
| [x] | `GET /api/renovation/v1/projects/{id}/invitations` | `renojot projects invitations <project-id>` |
| [x] | `POST /api/renovation/v1/projects/{id}/invitations` | `renojot projects invite <project-id> [--role] [--ttl-hours]` |
| [x] | `POST /api/renovation/v1/projects/{id}/invitations/{invitationId}/revoke` | `renojot projects revoke-invitation <project-id> <invitation-id> --yes` |
| [x] | `POST /api/renovation/v1/invitations/preview` | `renojot projects preview-invitation --code ...` |
| [x] | `POST /api/renovation/v1/invitations/accept` | `renojot projects accept-invitation --code ...` |
| [x] | `POST /api/renovation/v1/projects/{id}/transfer-ownership` | `renojot projects transfer <project-id> --target-member-id ... --yes` |
| [x] | `GET /api/renovation/v1/projects/{id}/quota` | `renojot projects quota <project-id>` |
| [x] | `GET /api/renovation/v1/projects/{id}/audit-logs` | `renojot projects audit-logs <project-id>` |

## 现场记录（records）

| 状态 | 方法与路径 | CLI 命令 |
|---|---|---|
| [x] | `GET /api/renovation/v1/projects/{id}/records` | `renojot records list <project-id> [--visibility --created-by --room --wall --stage --q --limit]` |
| [x] | `POST /api/renovation/v1/projects/{id}/records` | `renojot records create <project-id> [--content --room --wall --stage --visibility --client-op-id --file ...]` |
| [x] | `GET /api/renovation/v1/projects/{id}/records/{recordId}` | `renojot records get <project-id> <record-id>` |
| [x] | `PATCH /api/renovation/v1/projects/{id}/records/{recordId}` | `renojot records update <project-id> <record-id> --expected-revision N [...]` |
| [x] | `DELETE /api/renovation/v1/projects/{id}/records/{recordId}` | `renojot records delete <project-id> <record-id> --yes` |
| [x] | `POST /api/renovation/v1/projects/{id}/records/{recordId}/attachments` | `renojot records add-attachments <project-id> <record-id> --file ...` |
| [x] | `DELETE /api/renovation/v1/projects/{id}/records/{recordId}/attachments/{attId}` | `renojot records delete-attachment <project-id> <record-id> <attachment-id> --yes` |

## 采购物品与选型（items）

| 状态 | 方法与路径 | CLI 命令 |
|---|---|---|
| [x] | `GET /api/renovation/v1/projects/{id}/items` | `renojot items list <project-id> [--room --category]` |
| [x] | `POST /api/renovation/v1/projects/{id}/items` | `renojot items create <project-id> --name ... [...]` |
| [x] | `GET /api/renovation/v1/projects/{id}/items/{itemId}` | `renojot items get <project-id> <item-id>` |
| [x] | `PATCH /api/renovation/v1/projects/{id}/items/{itemId}` | `renojot items update <project-id> <item-id> --expected-revision N [...]` |
| [x] | `DELETE /api/renovation/v1/projects/{id}/items/{itemId}` | `renojot items delete <project-id> <item-id> --yes` |
| [x] | `POST /api/renovation/v1/projects/{id}/items/{itemId}/candidates` | `renojot items candidate create <project-id> <item-id> --model-name ... [...]` |
| [x] | `PATCH /api/renovation/v1/projects/{id}/items/{itemId}/candidates/{candId}` | `renojot items candidate update <project-id> <item-id> <candidate-id> --expected-revision N [...]` |
| [x] | `DELETE /api/renovation/v1/projects/{id}/items/{itemId}/candidates/{candId}` | `renojot items candidate delete <project-id> <item-id> <candidate-id> --yes` |
| [x] | `POST /api/renovation/v1/projects/{id}/items/{itemId}/candidates/{candId}/quotes` | `renojot items quote create <project-id> <item-id> <candidate-id> --price-cents ...` |
| [x] | `DELETE /api/renovation/v1/projects/{id}/items/{itemId}/candidates/{candId}/quotes/{quoteId}` | `renojot items quote delete <project-id> <item-id> <candidate-id> <quote-id> --yes` |
| [x] | `POST /api/renovation/v1/projects/{id}/items/{itemId}/handoffs` | `renojot items handoff create <project-id> <item-id> [...]` |
| [x] | `PATCH /api/renovation/v1/projects/{id}/items/{itemId}/handoffs/{handoffId}` | `renojot items handoff update <project-id> <item-id> <handoff-id> --action ...` |
| [x] | `POST /api/renovation/v1/projects/{id}/record-links` | `renojot items link create <project-id> --record-id --target-type --target-id` |
| [x] | `DELETE /api/renovation/v1/projects/{id}/record-links/{linkId}` | `renojot items link delete <project-id> <link-id> --yes` |
| [x] | `POST /api/renovation/v1/projects/{id}/items/import-csv/preview` | `renojot items import preview <project-id> --file <csv\|->` |
| [x] | `POST /api/renovation/v1/projects/{id}/items/import-csv/commit` | `renojot items import commit <project-id> --file <csv\|->` |
| [x] | `GET /api/renovation/v1/projects/{id}/export/items.csv` | `renojot export items-csv <project-id> [--out <path\|->]` |

## 预算、流水与合同（finance）

| 状态 | 方法与路径 | CLI 命令 |
|---|---|---|
| [x] | `GET /api/renovation/v1/projects/{id}/budget` | `renojot budget get <project-id>` |
| [x] | `PATCH /api/renovation/v1/projects/{id}/budget` | `renojot budget set <project-id> --budget-cap-cents N \| --clear` |
| [x] | `GET /api/renovation/v1/projects/{id}/transactions` | `renojot transactions list <project-id> [--category --item-id --contract-id --tx-type]` |
| [x] | `POST /api/renovation/v1/projects/{id}/transactions` | `renojot transactions create <project-id> --amount-cents N [...]` |
| [x] | `PATCH /api/renovation/v1/projects/{id}/transactions/{txId}` | `renojot transactions update <project-id> <tx-id> [...]` |
| [x] | `DELETE /api/renovation/v1/projects/{id}/transactions/{txId}` | `renojot transactions delete <project-id> <tx-id> --yes` |
| [x] | `PATCH /api/renovation/v1/projects/{id}/transactions/{txId}/settle` | `renojot transactions settle <project-id> <tx-id> --yes` |
| [x] | `PATCH /api/renovation/v1/projects/{id}/transactions/{txId}/reverse` | `renojot transactions reverse <project-id> <tx-id> [--reason] --yes` |
| [x] | `GET /api/renovation/v1/projects/{id}/export/transactions.csv` | `renojot export transactions-csv <project-id> [--out <path\|->]` |
| [x] | `GET /api/renovation/v1/projects/{id}/contracts` | `renojot contracts list <project-id>` |
| [x] | `POST /api/renovation/v1/projects/{id}/contracts` | `renojot contracts create <project-id> --title ... --base-amount-cents N [...]` |
| [x] | `PATCH /api/renovation/v1/projects/{id}/contracts/{contractId}` | `renojot contracts update <project-id> <contract-id> [...]` |
| [x] | `DELETE /api/renovation/v1/projects/{id}/contracts/{contractId}` | `renojot contracts delete <project-id> <contract-id> --yes` |
| [x] | `POST /api/renovation/v1/projects/{id}/contracts/{contractId}/void` | `renojot contracts void <project-id> <contract-id> [--reason] --yes` |
| [x] | `POST /api/renovation/v1/projects/{id}/contracts/{contractId}/changes` | `renojot contracts changes create <project-id> <contract-id> --title ... [...]` |
| [x] | `POST /api/renovation/v1/projects/{id}/contracts/{contractId}/changes/{changeId}/decide` | `renojot contracts changes decide <project-id> <contract-id> <change-id> --decision approved\|rejected --yes` |
| [x] | `POST /api/renovation/v1/projects/{id}/contracts/{contractId}/changes/{changeId}/void` | `renojot contracts changes void <project-id> <contract-id> <change-id> [--reason] --yes` |

## 施工阶段、待办、验收与整改（site）

| 状态 | 方法与路径 | CLI 命令 |
|---|---|---|
| [x] | `GET /api/renovation/v1/projects/{id}/stages` | `renojot stages list <project-id>` |
| [x] | `POST /api/renovation/v1/projects/{id}/stages/init-defaults` | `renojot stages init-defaults <project-id>` |
| [x] | `POST /api/renovation/v1/projects/{id}/stages` | `renojot stages create <project-id> --name ... [...]` |
| [x] | `PATCH /api/renovation/v1/projects/{id}/stages/{stageId}` | `renojot stages update <project-id> <stage-id> [...]` |
| [x] | `DELETE /api/renovation/v1/projects/{id}/stages/{stageId}` | `renojot stages delete <project-id> <stage-id> --yes` |
| [x] | `GET /api/renovation/v1/projects/{id}/tasks` | `renojot tasks list <project-id> [--status --top]` |
| [x] | `POST /api/renovation/v1/projects/{id}/tasks` | `renojot tasks create <project-id> --title ... [...]` |
| [x] | `PATCH /api/renovation/v1/projects/{id}/tasks/{taskId}` | `renojot tasks update <project-id> <task-id> [...]` |
| [x] | `DELETE /api/renovation/v1/projects/{id}/tasks/{taskId}` | `renojot tasks delete <project-id> <task-id> --yes` |
| [x] | `GET /api/renovation/v1/projects/{id}/inspections` | `renojot inspections list <project-id> [--stage --room]` |
| [x] | `POST /api/renovation/v1/projects/{id}/inspections` | `renojot inspections create <project-id> --stage ... --title ... [...]` |
| [x] | `PATCH /api/renovation/v1/projects/{id}/inspections/{inspectionId}` | `renojot inspections update <project-id> <inspection-id> [...]` |
| [x] | `DELETE /api/renovation/v1/projects/{id}/inspections/{inspectionId}` | `renojot inspections delete <project-id> <inspection-id> --yes` |
| [x] | `GET /api/renovation/v1/projects/{id}/issues` | `renojot issues list <project-id> [--stage]` |
| [x] | `POST /api/renovation/v1/projects/{id}/issues` | `renojot issues create <project-id> --title ... [...]` |
| [x] | `PATCH /api/renovation/v1/projects/{id}/issues/{issueId}` | `renojot issues update <project-id> <issue-id> --action edit\|submit_fix\|verify_pass\|verify_fail\|accept_with_defect [...]` |
| [x] | `DELETE /api/renovation/v1/projects/{id}/issues/{issueId}` | `renojot issues delete <project-id> <issue-id> --yes` |
| [x] | `GET /api/renovation/v1/projects/{id}/export/stage-report.csv` | `renojot export stage-report-csv <project-id> [--stage <name>] [--out <path\|->]` |

## 导出与归档

| 状态 | 方法与路径 | CLI 命令 |
|---|---|---|
| [x] | `GET /api/renovation/v1/projects/{id}/export/project.xlsx` | `renojot export xlsx <project-id> [--out <path\|->]` |
| [x] | `GET /api/renovation/v1/projects/{id}/export/archive.zip` | `renojot export archive <project-id> [--out <path\|->]` |

## 统计

- 业务/认证/文件接口：85 项映射到 85 个 CLI 叶子命令，已全部 `[x]`。
- 未纳入：`/api/realtime` SSE（2 个方法），理由见上；SSE 只是实时通知加速，权限仍以 REST 查询校验为准。
- 服务端自定义业务路由 + PocketBase 认证/文件端点均已逐条对照注册代码，CLI 没有新增或修改任何服务端接口。
