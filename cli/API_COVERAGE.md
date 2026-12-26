# RenoJot CLI 接口覆盖清单

更新日期：2026-12-26；对照源码：`server/internal/*/routes.go`、`server/internal/ops/ops.go`、`server/internal/export/routes.go` 与 PocketBase 标准认证/文件端点。CLI v0.2.0。

验证方式：`cli/` 下 Go 单元/命令测试（`go test ./...`、`go test -race ./...`）+ 持久化的隔离临时服务端真实 E2E（`cli/scripts/e2e.py`）。`[x]` 表示该接口由对应 CLI 命令在真实服务端跑通并有自动化测试；`[ ]` 表示本 CLI 明确不提供（包括本轮因安全策略移除的高风险权限管理入口，以及仅用于客户端实时推送的 SSE）。

## 系统、认证与文件

| 状态 | 方法与路径 | CLI 命令 | 说明 |
|---|---|---|---|
| [x] | `GET /api/renovation/v1/health` | `renojot health` | 无需登录；返回服务端版本 |
| [x] | `POST /api/collections/users/auth-with-password` | `renojot auth login <email>` | 按服务器保存令牌到 `0600` 配置；令牌不打印 |
| [x] | `POST /api/collections/users/auth-refresh` | `renojot auth whoami`；业务请求 401 自动续期一次 | 仅当前服务器 profile 的令牌写回配置；网络错误/超时不自动重试 |
| [x] | `POST /api/renovation/v1/auth/register` | `renojot auth register --email ...` | 封闭/邀请制由服务端校验 |
| [x] | `POST /api/renovation/v1/auth/password-reset/request` | `renojot auth password-reset --email ...` | 统一防枚举响应 |
| [ ] | `POST /api/renovation/v1/auth/delete-account` | 不提供 | 高风险账户销毁，仅在 Flutter/人工后台操作 |
| [x] | （无服务端接口，本地清除会话） | `renojot auth logout` | 清除当前服务器的令牌、身份与默认项目 |
| [x] | `POST /api/files/token` | `renojot files token` | 受保护附件短时文件令牌 |
| [x] | `GET /api/files/{collectionId}/{recordId}/{fileName}` | `renojot files download --collection-id --record-id --file-name [--thumb] [--out]` | 路径 `recordId` 为附件 DTO 的 `id`（附件集合记录 id），支持 `--out -` |
| [ ] | `GET/POST /api/realtime`（SSE） | 不提供 | 仅客户端实时推送；CLI/Agent 按需重新查询 REST 列表 |

## 项目、成员、邀请与运维

| 状态 | 方法与路径 | CLI 命令 | 说明 |
|---|---|---|---|
| [x] | `GET /api/renovation/v1/projects` | `renojot projects list` | |
| [x] | `POST /api/renovation/v1/projects` | `renojot projects create --name ...` | |
| [x] | `GET /api/renovation/v1/projects/{id}` | `renojot projects get [<project-id>]` | 可用 `context use` 设置默认项目 |
| [x] | `PATCH /api/renovation/v1/projects/{id}` | `renojot projects update [<project-id>] --name ...` | 仅项目所有者 |
| [ ] | `DELETE /api/renovation/v1/projects/{id}` | 不提供 | 项目管理高风险操作，仅在 Flutter/人工后台操作 |
| [x] | `GET /api/renovation/v1/projects/{id}/members` | `renojot projects members [<project-id>]` | 只读 |
| [ ] | `DELETE /api/renovation/v1/projects/{id}/members/{memberId}` | 不提供 | 成员移除属于高风险权限管理 |
| [x] | `GET /api/renovation/v1/projects/{id}/invitations` | `renojot projects invitations [<project-id>]` | 最新 50 条，不含明文邀请码 |
| [ ] | `POST /api/renovation/v1/projects/{id}/invitations` | 不提供 | 邀请创建属于权限管理 |
| [ ] | `POST /api/renovation/v1/projects/{id}/invitations/{invitationId}/revoke` | 不提供 | 邀请撤销属于权限管理 |
| [x] | `POST /api/renovation/v1/invitations/preview` | `renojot projects preview-invitation --code ...` | 只读预览 |
| [ ] | `POST /api/renovation/v1/invitations/accept` | 不提供 | 加入项目属于权限管理，仅在 Flutter 操作 |
| [ ] | `POST /api/renovation/v1/projects/{id}/transfer-ownership` | 不提供 | 项目管理高风险操作 |
| [x] | `GET /api/renovation/v1/projects/{id}/quota` | `renojot projects quota [<project-id>]` | |
| [x] | `GET /api/renovation/v1/projects/{id}/audit-logs` | `renojot projects audit-logs [<project-id>]` | |

## 现场记录（records）

| 状态 | 方法与路径 | CLI 命令 | 说明 |
|---|---|---|---|
| [x] | `GET /api/renovation/v1/projects/{id}/records` | `renojot records list [<project-id>] [--visibility --created-by --room --wall --stage --q --limit]` | 支持 `--fields` 过滤 |
| [x] | `POST /api/renovation/v1/projects/{id}/records` | `renojot records create [<project-id>] [--content --room --wall --stage --visibility --client-op-id --file ...]` | 幂等键 `clientOpId` |
| [x] | `GET /api/renovation/v1/projects/{id}/records/{recordId}` | `renojot records get [<project-id>] <record-id>` | |
| [x] | `PATCH /api/renovation/v1/projects/{id}/records/{recordId}` | `renojot records update [<project-id>] <record-id> --expected-revision N [...]` | 乐观锁 |
| [x] | `DELETE /api/renovation/v1/projects/{id}/records/{recordId}` | `renojot records delete [<project-id>] <record-id>` | 真实 TTY 人工确认（DELETE） |
| [x] | `POST /api/renovation/v1/projects/{id}/records/{recordId}/attachments` | `renojot records add-attachments [<project-id>] <record-id> --file ...` | 直接执行（非破坏性追加） |
| [x] | `DELETE /api/renovation/v1/projects/{id}/records/{recordId}/attachments/{attId}` | `renojot records delete-attachment [<project-id>] <record-id> <attachment-id>` | 真实 TTY 人工确认（DELETE） |

## 采购物品与选型（items）

| 状态 | 方法与路径 | CLI 命令 | 说明 |
|---|---|---|---|
| [x] | `GET /api/renovation/v1/projects/{id}/items` | `renojot items list [<project-id>] [--room --category]` | |
| [x] | `POST /api/renovation/v1/projects/{id}/items` | `renojot items create [<project-id>] --name ... [--client-op-id ...]` | v0.2.0 新增 `clientOpId` 幂等（服务端唯一索引） |
| [x] | `GET /api/renovation/v1/projects/{id}/items/{itemId}` | `renojot items get [<project-id>] <item-id>` | |
| [x] | `PATCH /api/renovation/v1/projects/{id}/items/{itemId}` | `renojot items update [<project-id>] <item-id> --expected-revision N [...]` | 乐观锁；`--record-full-payment` 支持付款幂等键 |
| [x] | `DELETE /api/renovation/v1/projects/{id}/items/{itemId}` | `renojot items delete [<project-id>] <item-id>` | 真实 TTY 人工确认（DELETE） |
| [x] | `POST /api/renovation/v1/projects/{id}/items/{itemId}/candidates` | `renojot items candidate create [<project-id>] <item-id> --model-name ... [...]` | v0.2.0 新增 `--info-source --info-queried-at --info-verified` |
| [x] | `PATCH /api/renovation/v1/projects/{id}/items/{itemId}/candidates/{candId}` | `renojot items candidate update [<project-id>] <item-id> <candidate-id> --expected-revision N [...]` | 乐观锁；来源/核实字段可更新 |
| [x] | `DELETE /api/renovation/v1/projects/{id}/items/{itemId}/candidates/{candId}` | `renojot items candidate delete [<project-id>] <item-id> <candidate-id>` | 真实 TTY 人工确认（DELETE） |
| [x] | `POST /api/renovation/v1/projects/{id}/items/{itemId}/candidates/{candId}/quotes` | `renojot items quote create [<project-id>] <item-id> <candidate-id> --price-cents ...` | |
| [x] | `DELETE /api/renovation/v1/projects/{id}/items/{itemId}/candidates/{candId}/quotes/{quoteId}` | `renojot items quote delete [<project-id>] <item-id> <candidate-id> <quote-id>` | 真实 TTY 人工确认（DELETE） |
| [x] | `POST /api/renovation/v1/projects/{id}/items/{itemId}/handoffs` | `renojot items handoff create [<project-id>] <item-id> [...]` | 交底快照不含价格 |
| [x] | `PATCH /api/renovation/v1/projects/{id}/items/{itemId}/handoffs/{handoffId}` | `renojot items handoff update [<project-id>] <item-id> <handoff-id> --action ...` | |
| [x] | `POST /api/renovation/v1/projects/{id}/record-links` | `renojot items link create [<project-id>] --record-id --target-type --target-id` | 天然幂等 |
| [x] | `DELETE /api/renovation/v1/projects/{id}/record-links/{linkId}` | `renojot items link delete [<project-id>] <link-id>` | 真实 TTY 人工确认（DELETE） |
| [x] | `POST /api/renovation/v1/projects/{id}/items/import-csv/preview` | `renojot items import preview [<project-id>] --file <csv\|->` | 只读预览 |
| [x] | `POST /api/renovation/v1/projects/{id}/items/import-csv/commit` | `renojot items import commit [<project-id>] --file <csv\|->` | 按 `sourceRowId` 判重 |
| [x] | `GET /api/renovation/v1/projects/{id}/export/items.csv` | `renojot export items-csv [<project-id>] [--out <path\|->]` | |

## 预算、流水与合同（finance）

| 状态 | 方法与路径 | CLI 命令 | 说明 |
|---|---|---|---|
| [x] | `GET /api/renovation/v1/projects/{id}/budget` | `renojot budget get [<project-id>]` | |
| [x] | `PATCH /api/renovation/v1/projects/{id}/budget` | `renojot budget set [<project-id>] --budget-cap-cents N \| --clear` | 直接编辑 |
| [x] | `GET /api/renovation/v1/projects/{id}/transactions` | `renojot transactions list [<project-id>] [--category --item-id --contract-id --tx-type]` | |
| [x] | `POST /api/renovation/v1/projects/{id}/transactions` | `renojot transactions create [<project-id>] --amount-cents N [...] --client-op-id ...` | 幂等键 `clientOpId`；每笔付款只入账一次 |
| [x] | `PATCH /api/renovation/v1/projects/{id}/transactions/{txId}` | `renojot transactions update [<project-id>] <tx-id> [...]` | 直接编辑（部分字段更新） |
| [x] | `DELETE /api/renovation/v1/projects/{id}/transactions/{txId}` | `renojot transactions delete [<project-id>] <tx-id>` | 真实 TTY 人工确认（DELETE） |
| [x] | `PATCH /api/renovation/v1/projects/{id}/transactions/{txId}/settle` | `renojot transactions settle [<project-id>] <tx-id>` | 真实 TTY 人工确认（SETTLE） |
| [x] | `PATCH /api/renovation/v1/projects/{id}/transactions/{txId}/reverse` | `renojot transactions reverse [<project-id>] <tx-id> [--reason]` | 真实 TTY 人工确认（REVERSE） |
| [x] | `GET /api/renovation/v1/projects/{id}/export/transactions.csv` | `renojot export transactions-csv [<project-id>] [--out <path\|->]` | |
| [x] | `GET /api/renovation/v1/projects/{id}/contracts` | `renojot contracts list [<project-id>]` | |
| [x] | `POST /api/renovation/v1/projects/{id}/contracts` | `renojot contracts create [<project-id>] --title ... --base-amount-cents N [...]` | |
| [x] | `PATCH /api/renovation/v1/projects/{id}/contracts/{contractId}` | `renojot contracts update [<project-id>] <contract-id> [...]` | 直接编辑 |
| [x] | `DELETE /api/renovation/v1/projects/{id}/contracts/{contractId}` | `renojot contracts delete [<project-id>] <contract-id>` | 真实 TTY 人工确认（DELETE） |
| [x] | `POST /api/renovation/v1/projects/{id}/contracts/{contractId}/void` | `renojot contracts void [<project-id>] <contract-id> [--reason]` | 真实 TTY 人工确认（VOID） |
| [x] | `POST /api/renovation/v1/projects/{id}/contracts/{contractId}/changes` | `renojot contracts changes create [<project-id>] <contract-id> --title ... [...]` | |
| [x] | `POST /api/renovation/v1/projects/{id}/contracts/{contractId}/changes/{changeId}/decide` | `renojot contracts changes decide [<project-id>] <contract-id> <change-id> --decision approved\|rejected` | 真实 TTY 人工确认（APPROVE / REJECT） |
| [x] | `POST /api/renovation/v1/projects/{id}/contracts/{contractId}/changes/{changeId}/void` | `renojot contracts changes void [<project-id>] <contract-id> <change-id> [--reason]` | 真实 TTY 人工确认（VOID） |

## 施工阶段、待办、验收与整改（site）

| 状态 | 方法与路径 | CLI 命令 | 说明 |
|---|---|---|---|
| [x] | `GET /api/renovation/v1/projects/{id}/stages` | `renojot stages list [<project-id>]` | |
| [x] | `POST /api/renovation/v1/projects/{id}/stages/init-defaults` | `renojot stages init-defaults [<project-id>]` | 幂等初始化默认阶段 |
| [x] | `POST /api/renovation/v1/projects/{id}/stages` | `renojot stages create [<project-id>] --name ... [...]` | |
| [x] | `PATCH /api/renovation/v1/projects/{id}/stages/{stageId}` | `renojot stages update [<project-id>] <stage-id> [...]` | 直接编辑 |
| [x] | `DELETE /api/renovation/v1/projects/{id}/stages/{stageId}` | `renojot stages delete [<project-id>] <stage-id>` | 真实 TTY 人工确认（DELETE） |
| [x] | `GET /api/renovation/v1/projects/{id}/tasks` | `renojot tasks list [<project-id>] [--status --top]` | |
| [x] | `POST /api/renovation/v1/projects/{id}/tasks` | `renojot tasks create [<project-id>] --title ... [...]` | |
| [x] | `PATCH /api/renovation/v1/projects/{id}/tasks/{taskId}` | `renojot tasks update [<project-id>] <task-id> [...]` | 直接编辑 |
| [x] | `DELETE /api/renovation/v1/projects/{id}/tasks/{taskId}` | `renojot tasks delete [<project-id>] <task-id>` | 真实 TTY 人工确认（DELETE） |
| [x] | `GET /api/renovation/v1/projects/{id}/inspections` | `renojot inspections list [<project-id>] [--stage --room]` | |
| [x] | `POST /api/renovation/v1/projects/{id}/inspections` | `renojot inspections create [<project-id>] --stage ... --title ... [...]` | |
| [x] | `PATCH /api/renovation/v1/projects/{id}/inspections/{inspectionId}` | `renojot inspections update [<project-id>] <inspection-id> [...]` | 直接编辑 |
| [x] | `DELETE /api/renovation/v1/projects/{id}/inspections/{inspectionId}` | `renojot inspections delete [<project-id>] <inspection-id>` | 真实 TTY 人工确认（DELETE） |
| [x] | `GET /api/renovation/v1/projects/{id}/issues` | `renojot issues list [<project-id>] [--stage]` | |
| [x] | `POST /api/renovation/v1/projects/{id}/issues` | `renojot issues create [<project-id>] --title ... [...]` | |
| [x] | `PATCH /api/renovation/v1/projects/{id}/issues/{issueId}` | `renojot issues update [<project-id>] <issue-id> --action edit\|submit_fix\|verify_pass\|verify_fail\|accept_with_defect [...]` | edit/submit_fix 直接执行；verify_*/accept_with_defect 真实 TTY 人工确认 |
| [x] | `DELETE /api/renovation/v1/projects/{id}/issues/{issueId}` | `renojot issues delete [<project-id>] <issue-id>` | 真实 TTY 人工确认（DELETE） |
| [x] | `GET /api/renovation/v1/projects/{id}/export/stage-report.csv` | `renojot export stage-report-csv [<project-id>] [--stage <name>] [--out <path\|->]` | |

## 导出与归档

| 状态 | 方法与路径 | CLI 命令 | 说明 |
|---|---|---|---|
| [x] | `GET /api/renovation/v1/projects/{id}/export/project.xlsx` | `renojot export xlsx [<project-id>] [--out <path\|->]` | |
| [x] | `GET /api/renovation/v1/projects/{id}/export/archive.zip` | `renojot export archive [<project-id>] [--out <path\|->]` | |

## 本地命令（非服务端接口）

| 命令 | 说明 |
|---|---|
| `renojot schema [group\|command...]` | 从命令定义生成机器可读 Schema（权限级别、参数类型、必填、枚举、默认、单位、示例） |
| `renojot context use <project-id>` / `show` / `clear` | 按服务器保存默认项目；业务命令可省略第一个 `<project-id>`，显式值优先 |

## 统计与安全策略

- 暴露入口：认证/业务/文件/导出接口均有对应 CLI 命令并带测试；7 个高风险权限管理/账户销毁服务端接口（项目删除、所有权转让、成员移除、邀请创建/撤销/接受、账户注销）不提供 CLI 入口；`/api/realtime` SSE 不纳入。
- 删除、冲正、作废、审批、结算、整改验收结论必须真实 TTY 人工确认，无 `--yes`，非交互默认拒绝；`--dry-run` 仅预览不发送。
- 令牌按规范化服务器地址绑定到 profile，切换服务器不会泄漏已保存令牌。
- 完整审计矩阵（幂等、并发、重试、凭据、服务端受限令牌方案）见 [SECURITY_AUDIT.md](SECURITY_AUDIT.md)。
