# RenoJot CLI v0.2.0 安全与可靠性审计

审计日期：2026-12-26。范围：`cli/`（Go CLI）与为 CLI 最小扩展的 `server/` 部分；不包含 Flutter 客户端 UI 改动。本文区分「本轮已实现/已验证」与「已知残余风险/后续方案」。

## 1. 结论摘要

- 已移除 `--yes` 及所有非交互确认绕过；删除、冲正、作废、审批、结算、整改验收结论必须在真实交互终端人工输入确认短语。
- 已从 CLI 完全移除高风险项目管理与账户销毁入口：项目删除、所有权转让、成员移除、邀请创建/撤销/接受、账户注销；命令树中不存在隐藏入口。
- **P0 已修复**：本地令牌按规范化服务器地址分别保存，`--server` / `RENOJOT_URL` 切换到其他服务器时不会发送已保存的旧服务器令牌。
- 写请求不会因网络错误或超时自动重试；仅 401 在刷新令牌成功后重试一次（鉴权中间件在业务处理前拒绝，401 不代表写入发生）。
- 已提供 `schema`（渐进式机器可读命令/参数定义）、`context`（按服务器保存默认项目）、`--fields`（字段过滤，保留默认 JSON 兼容）与独立 Agent Skill。
- **安全边界声明**：TTY 人工确认只防普通误操作，**不能**防御具备终端控制能力的 Agent 模拟键盘输入；真正隔离需要服务端受限令牌与独立人工审批。服务端认证架构改造属于较大变更，本轮只完成审计与方案设计（见第 5 节），未擅自重构。

## 2. 权限策略落点

| 类别 | 命令 | 执行方式 |
|---|---|---|
| 查询、统计、导出 | list/get/members/invitations/preview-invitation/quota/audit-logs/export/files token/download、budget get、records/items/transactions/contracts/stages/tasks/inspections/issues list | 直接执行 |
| 新增 | records/items/transactions/contracts/changes/candidates/quotes/handoffs/links/tasks/stages/inspections/issues create、import commit、budget set、stages init-defaults、issues update edit/submit_fix、items import preview（只读） | 直接执行 |
| 编辑已有数据 | records/items/candidates/transactions/contracts/stages/tasks/inspections update、items handoff update、issues update edit/submit_fix、records add-attachments | 直接执行（必要处要求乐观锁/修订号） |
| 删除业务数据 | records/attachments、items/candidate/quote/link、transactions、contracts/changes、stages/tasks/inspections/issues 的 delete | 真实 TTY 人工确认（短语 `DELETE`） |
| 重要业务动作 | transactions settle/reverse、contracts void、contracts changes decide/void、issues update verify_pass/verify_fail/accept_with_defect | 真实 TTY 人工确认（`SETTLE`/`REVERSE`/`VOID`/`APPROVE`/`REJECT`/`VERIFY`/`ACCEPT`） |
| 不提供入口 | 项目删除、所有权转让、成员移除、邀请创建/撤销/接受、账户注销 | CLI 命令树中不存在；仅在 Flutter/人工后台操作 |
| 保留账户流程 | auth register/login/logout/password-reset/whoami、health、files token/download | 保留 |

确认实现（`cli/internal/core/confirm.go`）：

- 确认前通过只读 GET 展示目标对象与影响范围（例如记录内容/附件数、流水类型金额、合同标题/变更数、物品/候选/报价、验收/整改状态）；dry-run 不执行 GET 也不要求确认。
- 只有 `--dry-run` 可以省略确认（仅打印将发送的请求，不发送任何写请求）。`--yes` 已删除，传入会作为未知参数报错退出码 2。
- 确认输入只从真实 TTY 的 stdin 读取（`term.IsTerminal` 校验）；管道、stdin 重定向、环境变量、配置文件均不能确认或绕过，非交互环境返回 `confirmation_required`（退出码 2）且不发送写请求。
- 确认必须输入精确短语；不匹配或 EOF 返回 `confirmation_denied`（退出码 2）。

## 3. 凭据与服务端地址绑定（P0）

- 配置文件升级为 v2：`current_server` + `profiles[<normalized-server>]`（令牌、邮箱、用户、过期时间、默认项目）。旧版平铺配置读取时自动迁移；`SaveConfig` 以 `0600` 原子写入并清除旧平铺字段。
- `ensureLoaded` 先用 `--server` > `RENOJOT_URL` > 配置 `current_server` > 默认值解析并规范化服务器地址，然后**只读取该服务器对应 profile** 的令牌。切换到另一服务器而该服务器未登录时，不发送任何请求，返回 `not_logged_in`；显式提供的 `--token`/`RENOJOT_TOKEN` 仅用于当前解析出的服务器（用户显式意图）。
- 服务器地址规范化：补丁/大小写 scheme 与 host 小写、去除尾部 `/`、忽略 query/fragment；绑定按规范化地址进行。
- 配置文件读取时检查权限：非 Windows 平台上若组/其他用户可读写（`mode & 077 != 0`）直接拒绝读取并提示 `chmod 600`；写入始终保持目录 `0700`/文件 `0600`。
- 令牌刷新只写回当前服务器 profile；来自环境变量/参数的令牌不会被持久化。
- 错误脱敏：网络错误中的 URL 查询参数 `token=...`（受保护文件下载使用）替换为 `***`；登录/刷新/whoami 输出不打印令牌；dry-run 对 `password`/`token`/`passwordConfirm` 递归脱敏；CLI 没有调试日志输出请求头或令牌。

## 4. 服务端认证机制审计

- 认证：PocketBase `users` 集合 JWT（邮箱密码 `auth-with-password`；`auth-refresh` 续期）。默认令牌有效期约 5 天，无服务端 logout/吊销端点；客户端通过删除本地会话退出。
- 自定义业务路由统一挂载在 `/api/renovation/v1` 下，受 `apis.RequireAuth("users")` 保护；每个 handler 再通过 `authz` 校验项目成员/角色（owner/family_admin/collaborator/guest），非成员 404、越权 403。敏感集合（财务、合同、采购、成员等）直写由集合规则关闭，必须走专用路由。
- **关键缺口**：普通用户令牌对同一账号的所有客户端等价。Agent 持有用户令牌时，即使 CLI 移除了命令或要求 TTY 确认，仍可直接调用服务端 HTTP API（例如被 CLI 移除的项目删除、成员移除、流水删除/冲正），绕过 CLI 侧全部限制。TTY 确认无法弥补这一层缺口。
- PocketBase 标准令牌不携带客户端类型/受限范围/project 绑定信息；本轮未引入新的认证体系，以避免未经评审的大规模改造。

## 5. Agent 专用受限令牌方案（建议，下阶段实现）

目标：由服务端强制区分「人工会话」与「Agent 会话」，即使 Agent 直接调用 HTTP API 也不能执行破坏性/高权限操作。

建议设计：

1. 新增 `agent_tokens` 集合：`tokenHash`（只存摘要）、`project`（绑定项目）、`scopes`（如 `read`/`write`/`create`/`edit`，不含 destructive）、`label`、`createdBy`、`expiresAt`、`revokedAt`、`lastUsedAt`。令牌明文只在签发时返回一次。
2. 签发入口仅限人工流程：在 Flutter 设置页或需当前用户密码 + 人工确认的服务端接口中签发短有效期令牌；Agent 权限不能创建/提升/延长自身令牌，也不能通过 CLI 现有命令创建。
3. 服务端认证中间件：同时接受用户 JWT 与 Agent 令牌；识别 Agent 令牌后写入受限 auth context（项目范围、能力范围、`actorType=agent`）。对受限令牌直接拒绝：`DELETE /projects/{id}`、所有权转让、成员移除、邀请管理、账户注销、所有 delete/settle/reverse/void/decide 等标记为 human-required 的路由，并返回明确 `agent_scope_denied`。
4. 高风险动作独立审批（可选增强）：服务端生成待审批操作（payload 摘要 + 过期时间），由人工在 Flutter 或独立通道批准后执行；避免 Agent 自己发起并自己批准。
5. 审计日志记录 `actorType`、令牌 id、项目与动作；密钥轮换、吊销即时生效；CLI 支持从环境变量读取 Agent 令牌（不落盘）。
6. 影响面评估：新增集合/迁移、认证中间件与路由注解、令牌签发管理 UI/接口、审批流、CLI 配置（区分 user token 与 agent token）、测试与文档。属于跨客户端/服务端认证架构升级，建议作为独立里程碑评审后实施。

在受限令牌上线前，CLI v0.2.0 的权限收敛与确认机制只能作为**防误操作护栏**，不能作为对抗恶意/失控 Agent 的安全隔离边界。

## 6. 幂等性审计

服务器幂等机制（`clientOpId` 去重/唯一索引）：

| 创建操作 | 幂等键/机制 | 状态 |
|---|---|---|
| 现场记录 create | `clientOpId`（project+createdBy+clientOpId 唯一），重复返回已有记录 | 已有 |
| 记录附件 add-attachments | `clientOpId` 派生附件键；同键幂等 | 已有 |
| 流水 create（支出/退款） | `clientOpId` 唯一，重复返回原流水（200） | 已有 |
| 采购物品 create | 本轮新增 `clientOpId` 字段 + 唯一索引（`idx_items_client_op`），CLI 新增 `--client-op-id`；重复提交返回已有物品（200） | **本轮新增** |
| 记录关联 link create | 相同 record+target 幂等返回已有 | 已有 |
| CSV 导入 commit | 按 `sourceRowId` 判重跳过 | 已有 |
| 物品全款付款（items update `--record-full-payment`） | `paymentClientOpId` 传给流水幂等键 | 已有 |
| 候选/报价/交底 create | 无 `clientOpId` | 缺口 |
| 合同/变更单 create | 无 `clientOpId`；decide 重复提交幂等 | 缺口（create） |
| 阶段/待办/验收/整改 create | 无 `clientOpId`（init-defaults 幂等） | 缺口 |

CLI 侧配套：网络错误/超时不自动重试写请求；Agent Skill 要求超时后先查询再决定是否重试，并复用已有幂等键。已覆盖高频/资金/采购/现场数据创建。

## 7. 并发编辑审计

| 资源 | 并发控制 | 说明 |
|---|---|---|
| 现场记录 records | `expectedRevision`（必填，冲突 409 `revision_conflict`，返回 `details.latest`） | 服务端事务内比较，CLI `--expected-revision` 必填 |
| 采购物品 items | `expectedRevision` | 同上 |
| 候选型号 candidates | `expectedRevision` | 同上；尺寸/安装要求变化触发交底重新确认 |
| 流水 transactions update | 无版本字段，最后写入生效 | 本轮未改服务端并发协议；CLI 仅发送显式参数降低误覆盖范围 |
| 合同 contracts update / 变更单 | 无版本字段 | 同上 |
| 阶段/待办/验收/整改 update | 无版本字段 | 同上；整改状态流转由服务端校验状态机 |

编辑前先读取最新数据、仅提交显式字段是当前 CLI 的约定；高并发协作场景下的交易/合同/现场编辑仍可能覆盖其他客户端刚保存的字段。建议下一阶段为这些更新接口增加可选 `expectedUpdatedAt`（服务端比较 `updated` 时间戳，冲突返回 409）并让 CLI 必填，实现后与 records/items 一致的乐观并发。**本轮未实现，列为已知残余风险。**

## 8. 重试与部分成功

- HTTP 超时/连接中断：不重试任何请求（读写均不重试）；测试验证 POST 在连接中断与超时下仅尝试一次。
- 401：刷新令牌成功后仅重试原请求一次（读和写一致；PocketBase 鉴权中间件在业务 handler 前拒绝，写未发生，重试安全）；刷新失败直接返回 `unauthorized`；超过一次仍 401 返回错误不循环。
- `files download` 两步（先取文件令牌再下载）：若令牌成功但下载失败，错误码 `download_failed`/`network_error` 表明文件令牌已获取但未落盘；重新运行命令即可，不涉及业务数据。下载采用临时文件 + 原子重命名，失败不留下半成品。
- `items update --record-full-payment` 由服务端单事务处理物品更新与流水写入，并接受 `paymentClientOpId` 幂等键；失败不会只写一半。
- CLI 不跨多个命令维护事务。Agent Skill 要求多步流程失败时先查询已完成步骤，报告部分成功状态并从失败步骤恢复；禁止重放已成功步骤（尤其付款）。

## 9. 产品调研数据模型审计

现有结构已覆盖：品牌/型号/规格文本（brand/modelName/specsText）、链接（url）、优缺点（pros/cons）、9 个毫米尺寸字段（机身/最小预留/柜内净空，未知为 null）、安装说明与空间约束（installNotes + 尺寸字段 + 净空校验）、报价与来源/日期（quotes.priceCents/channel/quotedDate/notes）、选定候选/理由（items.selectedCandidateId/selectionReason）。功能特性由 specsText/pros/cons/notes 承载。

缺失并最小扩展：候选信息来源、查询时间、核实状态。本轮在不改变既有字段语义前提下新增：
- `candidates.infoSource`（≤200 字）：信息来源（官网/说明书/门店/评测等）
- `candidates.infoQueriedAt`（≤32 字）：信息查询时间（建议 YYYY-MM-DD 或 RFC3339）
- `candidates.infoVerified`（bool，默认 false）：是否已人工核实

CLI 通过 `--info-source`、`--info-queried-at`、`--info-verified` 读写；DTO 与物品详情返回三个字段。未核实信息默认 `false`，Agent Skill 明确禁止把未核实参数当作确定事实；报价独立保留来源与日期，不进入成交/账本。

## 10. 验证矩阵（本轮）

- CLI 单元/命令测试：核心安全（令牌服务器绑定、非交互确认拒绝、dry-run、字段过滤、无网络写重试、超时不重试、401 刷新重试、token 脱敏、配置权限/迁移）、各命令包确认拒绝/绕过/目标详情/dry-run、schema 生成、context 参数注入与显式覆盖。
- E2E（隔离临时服务端 + 临时数据目录，真实 CLI）：见 `cli/scripts/e2e.py` 与 CI；覆盖认证/上下文/Schema、产品选型、采购录入、施工进度、合同查询、财务录入、确认拒绝与 PTY 人工确认、幂等重复创建、P0 切服务器、输出体积/延迟指标。
- 真实 TTY 测试在 CI 通过 PTY 模拟人类输入；**不提供**任何跳过确认的开关或测试专用环境变量。
