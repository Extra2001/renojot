# RenoJot CLI（`renojot`）

面向业主与 AI Agent 的 RenoJot 命令行工具。通过服务端 HTTP API 操作项目、现场记录、采购物品、账本流水、合同与施工验收，默认输出 JSON，便于脚本与 Agent 解析。

- 独立 Go 模块：`cli/`（`github.com/Extra2001/renojot/cli`），只依赖 `cobra` 与 `x/term`，不改变服务端进程与数据层。
- 登录令牌按**服务器地址分别保存**在本地配置文件（`0600`），不会打印到命令输出，也不会因 `--server`/`RENOJOT_URL` 切换而被发送到其他服务器；失效时自动调用 `auth-refresh` 续期并重试一次。
- 所有写接口对应的命令支持 `--dry-run`，只打印将发送的请求（不发送、不落盘，`password` 等敏感字段自动脱敏）。
- 查询、统计、导出、创建、编辑直接执行；**删除、冲正、作废、审批、结算、验收结论**必须在真实交互终端手动输入确认短语（**没有 `--yes`**，非交互环境默认拒绝）。
- 项目删除、所有权转让、成员移除、邀请创建/撤销/接受、账户注销不提供 CLI 入口，仅在 Flutter 客户端或人工管理后台操作。
- 低 Token 发现与查询：`renojot schema`（渐进式命令/参数 Schema）、`renojot context use`（默认项目）、`--compact` 与 `--fields`（字段过滤，默认输出保持兼容）。

完整接口对照见 [API_COVERAGE.md](API_COVERAGE.md)，安全与可靠性审计（含服务端受限令牌方案）见 [SECURITY_AUDIT.md](SECURITY_AUDIT.md)，独立 Agent Skill 见 [skills/renojot-cli/SKILL.md](../skills/renojot-cli/SKILL.md)。

## 构建

```bash
cd cli
go build -o renojot .
./renojot --help
```

要求 Go `1.27.0`（与服务端一致）。仓库已将它加入 `.gitignore` 的 `cli/renojot`、`cli/bin/` 与 `cli/build/`。

> v0.2.0 的采购物品幂等键（`items create --client-op-id`）与候选信息来源字段（`infoSource`/`infoQueriedAt`/`infoVerified`）需要配套服务端 `0.9.0-m9`（迁移 `1766300008_m9_candidate_info_idempotency.go`）。

## 发布构建与发布资产

CLI 使用独立发布 tag `cli-vX.Y.Z`（不会把 GitHub Release 的 Latest 从应用版本抢走）：

```bash
cd cli
./scripts/build-release.sh 0.2.0
```

输出目录 `cli/build/release/cli-v0.2.0/`（已忽略）包含：

- `RenoJot-CLI-v0.2.0-darwin-amd64.tar.gz`、`RenoJot-CLI-v0.2.0-darwin-arm64.tar.gz`
- `RenoJot-CLI-v0.2.0-linux-amd64.tar.gz`、`RenoJot-CLI-v0.2.0-linux-arm64.tar.gz`
- `RenoJot-CLI-v0.2.0-windows-amd64.zip`
- `SHA256SUMS.txt`

每个压缩包内含 `renojot`（Windows 为 `renojot.exe`）、`README.md`、`API_COVERAGE.md`、`SECURITY_AUDIT.md`、`SKILL.md`、`LICENSE`。构建固定 `CGO_ENABLED=0`、`-trimpath -buildvcs=false`，版本通过 `-ldflags "-s -w -X github.com/Extra2001/renojot/cli/internal/core.Version=<版本>"` 写入 `renojot --version`。

校验与安装：

```bash
cd cli/build/release/cli-v0.2.0
shasum -a 256 -c SHA256SUMS.txt   # macOS；Linux 用 sha256sum -c SHA256SUMS.txt
tar -xzf RenoJot-CLI-v0.2.0-darwin-arm64.tar.gz -C /tmp/renojot
/tmp/renojot/renojot --version
```

推送 `cli-vX.Y.Z` 标签后，[.github/workflows/cli-release.yml](../.github/workflows/cli-release.yml) 会运行 CLI 检查、构建上述资产并创建 GitHub Release（`--latest=false`）；也可先本地构建后用 `gh release create cli-v0.2.0 cli/build/release/cli-v0.2.0/*` 手动发布：

```bash
git tag cli-v0.2.0 <commit>
git push origin cli-v0.2.0
```

## 快速开始

```bash
# 1. 启动本地服务端（仓库根目录）
cd server
go run . serve --http=127.0.0.1:8090 --dir=./renojot-data

# 2. 注册与登录（新终端）
cd cli && go build -o renojot .
RENOJOT_PASSWORD='Pass123456!' ./renojot --server http://127.0.0.1:8090 auth login you@example.com
./renojot auth whoami

# 3. 列出项目、设置默认项目并操作
./renojot projects list
./renojot projects create --name 我的新家
./renojot context use <project-id>
./renojot records create --content "开工交底完成" --room 客厅 --stage 拆改
./renojot budget get
```

密码获取方式（按优先级）：`--password`（不推荐，可能留在命令历史）> `--password-stdin` > 环境变量 `RENOJOT_PASSWORD` > 交互式隐藏输入。Agent 推荐使用 stdin 或环境变量：

```bash
printf '%s' "$RENOJOT_PASSWORD" | ./renojot auth login you@example.com --password-stdin
```

生产服务只需在登录或每次调用时指定服务器：

```bash
./renojot --server https://renojot.lab.buaaer.top auth login you@example.com
# 或
export RENOJOT_URL=https://renojot.lab.buaaer.top
```

登录会话按服务器保存：切换到另一个 `--server` 时不会复用旧服务器的令牌，需要在该服务器登录或显式提供 `RENOJOT_TOKEN`。

## 配置与环境变量

配置文件默认位于系统配置目录下的 `renojot/config.json`（macOS 为 `~/Library/Application Support/renojot/config.json`，Linux 通常为 `~/.config/renojot/config.json`），权限强制 `0600`；若检测到组/其他用户可读写会拒绝读取并提示 `chmod 600`。

| 配置/环境变量 | 命令行参数 | 说明 |
|---|---|---|
| `RENOJOT_URL` | `--server` | 服务端地址；优先级：参数 > 环境变量 > 配置 `current_server` > `http://127.0.0.1:8090` |
| `RENOJOT_TOKEN` | `--token` | 当前解析服务器的登录令牌；优先级：参数 > 环境变量 > 该服务器 profile。使用环境变量/参数提供时不会被写回配置文件 |
| `RENOJOT_CONFIG` | `--config` | 配置文件路径；优先级：参数 > 环境变量 > 系统默认路径 |
| `RENOJOT_PASSWORD` | `--password-stdin` / `--password` | `auth login`、`auth register` 的密码来源；不会写入任何文件 |

配置文件格式（v2，多服务器 profile；可手工编辑，注意 `0600` 权限）：

```json
{
  "version": 2,
  "current_server": "http://127.0.0.1:8090",
  "profiles": {
    "http://127.0.0.1:8090": {
      "token": "<PocketBase JWT>",
      "email": "you@example.com",
      "user_id": "...",
      "name": "业主",
      "token_expires": "2026-12-31T08:00:00Z",
      "project_id": "<默认项目 id>",
      "project_name": "我的新家"
    }
  }
}
```

- 旧版 v0.1 平铺配置（`server`/`token`/...）会在读取时自动迁移为对应服务器的 profile。
- 服务端令牌默认约 5 天有效。调用业务接口遇到 `401` 时，CLI 会自动调用 `POST /api/collections/users/auth-refresh` 续期并重试原请求一次；续期失败返回 `unauthorized` 并提示重新 `auth login`。网络错误或超时**不会自动重试**任何写请求。
- `auth logout` 只清除当前服务器的令牌、账号信息与默认项目，保留 `current_server`。服务端没有登出/吊销端点。
- `--dry-run` 不会改动本地配置或写入任何业务数据。

## 全局参数

所有命令都支持以下全局参数（可放在命令任意位置）：

| 参数 | 说明 |
|---|---|
| `--server <url>` | 覆盖服务端地址（令牌按规范化地址从对应 profile 读取，不会跨服务器复用） |
| `--token <jwt>` | 覆盖当前服务器的登录令牌（建议改用 `RENOJOT_TOKEN` 避免进入历史） |
| `--config <path>` | 覆盖配置文件路径 |
| `--dry-run` | 对写请求只打印 `{dryRun, method, url, body}` JSON，不发送；密码/令牌脱敏为 `***`；破坏性操作不要求确认 |
| `--compact` | 输出紧凑单行 JSON（默认缩进 2 空格） |
| `--fields <paths>` | 仅输出指定字段，逗号分隔、支持点路径（如 `items.id,items.name`）；默认输出保持不变 |
| `--timeout <duration>` | HTTP 超时，默认 `60s`（导出大档案可调大，如 `--timeout 10m`） |
| `--help` | 查看当前命令帮助（每个命令都有中文说明与示例） |

## 输出、错误与退出码

- **成功**：JSON 写入 `stdout`，内容与接口数据字段一致（金额为整数分，字段名保持接口 camelCase；大整数不丢精度）。
- **失败**：JSON 写入 `stderr`，`stdout` 不输出残片（文件下载除外，且下载失败不会留下半成品文件）：

```json
{"error":{"code":"invalid_amount","message":"金额必须大于 0","status":400,"details":{"...":"..."}}}
```

`code` 优先取服务端返回的机器码（如 `invalid_amount`、`contract_has_transactions`、`archive_busy`），服务端未提供时为 `http_<status>`；本地错误包括 `usage_error`、`missing_flag`、`invalid_args`、`missing_project`、`confirmation_required`、`confirmation_denied`、`not_logged_in`、`network_error`、`config_error` 等。

| 退出码 | 含义 |
|---|---|
| `0` | 成功（含 `--dry-run`） |
| `1` | API 错误、网络错误、配置/登录错误 |
| `2` | 用法错误、缺少必填参数、非交互/取消确认 |

- **`--dry-run` 输出**：

```json
{
  "dryRun": true,
  "method": "POST",
  "url": "http://127.0.0.1:8090/api/renovation/v1/projects/p1/records",
  "body": {"content": "一句话"}
}
```

multipart 上传的 `body` 为 `{fields, files:[{field,name,path,size}]}`，不会读取/打印文件内容。

- **字段过滤**：`--fields` 对 `stdout` 的成功 JSON 做投影，例如：

```bash
renojot records list --compact --fields items.id,items.content,items.revision
renojot projects get p_123 --compact --fields id,name,currency,timezone
```

## 人工确认与禁止入口

以下操作在真实执行（非 `--dry-run`）前，必须先只读查询目标并向用户展示对象与影响范围，然后在交互式终端输入指定短语确认：

| 操作 | 命令 | 确认短语 |
|---|---|---|
| 删除业务数据 | `records delete`、`records delete-attachment`、`items delete`、`items candidate delete`、`items quote delete`、`items link delete`、`transactions delete`、`contracts delete`、`contracts changes void`、`stages delete`、`tasks delete`、`inspections delete`、`issues delete` | `DELETE`（合同/变更作废为 `VOID`） |
| 冲正/结算 | `transactions reverse`、`transactions settle` | `REVERSE` / `SETTLE` |
| 合同作废/审批 | `contracts void`、`contracts changes decide`、`contracts changes void` | `VOID` / `APPROVE` 或 `REJECT` / `VOID` |
| 整改验收结论 | `issues update --action verify_pass\|verify_fail\|accept_with_defect` | `VERIFY` / `ACCEPT` |

- 不存在 `--yes`，传入会报未知参数。
- 确认只从真实 TTY 读取；管道、`< file`、stdin 重定向、环境变量、配置文件都不能确认或绕过。非交互环境返回退出码 `2` 与 `confirmation_required`，不会发出写请求；输入不匹配返回 `confirmation_denied`。
- `--dry-run` 仅打印请求，不查询目标、不要求确认，也不发送任何写请求。
- **不提供 CLI 入口**的高风险操作：项目删除、所有权转让、成员移除、邀请创建/撤销/接受、账户注销；服务端接口仍保留给 Flutter/人工管理，CLI 命令树中不存在这些命令（也没有隐藏别名）。
- **安全边界说明**：TTY 确认用于防止误操作，不能阻止具备终端控制能力的 Agent 模拟输入；真正的权限隔离需要服务端 Agent 受限令牌与独立审批，详见 [SECURITY_AUDIT.md](SECURITY_AUDIT.md)。

## 命令分组

顶层命令（`renojot <组> <操作> --help` 或 `renojot schema <组> <操作>` 查看全部参数、枚举与示例）：

| 组 | 能力 |
|---|---|
| `auth` | `login`、`logout`、`whoami`、`register`、`password-reset` |
| `health` | 服务端健康检查（无需登录） |
| `context` | `use <project-id>`、`show`、`clear`：按服务器保存/查看/清除默认项目 |
| `schema` | 机器可读命令/参数 Schema：`schema`、`schema <group>`、`schema <group> <action>` |
| `projects` | 项目查询/创建/重命名、成员列表、邀请列表/预览、配额与操作日志（不含删除/转让/成员与邀请变更） |
| `records` | 现场记录列表/详情/创建（支持 `--file` 重复上传照片/PDF）/更新（需 `--expected-revision`）/删除、追加附件、删除单个附件 |
| `items` | 物品增删改查（`create` 支持 `--client-op-id` 幂等）、`candidate create/update/delete`（含 `infoSource`/`infoQueriedAt`/`infoVerified`）、`quote create/delete`、`handoff create/update`、`link create/delete`、`import preview/commit` |
| `budget` | 预算总览与上限设置/清除 |
| `transactions` | 流水列表/创建（支持 `--client-op-id` 幂等）/更新/删除、`settle` 退款到账、`reverse` 冲正 |
| `contracts` | 合同列表/创建/更新/删除/作废，`changes create/decide/void` |
| `stages` | 施工阶段列表/初始化默认 8 阶段/创建/更新/删除 |
| `tasks` | 待办列表/创建/更新/删除 |
| `inspections` | 验收/复验列表/创建/更新/删除 |
| `issues` | 整改列表/创建/更新（`--action edit\|submit_fix\|verify_pass\|verify_fail\|accept_with_defect`）/删除 |
| `export` | 下载 `xlsx`、`archive`（完整 ZIP）、`items-csv`、`transactions-csv`、`stage-report-csv`（`--out` 默认按服务端文件名，支持 `-` 输出到 stdout） |
| `files` | 获取受保护附件短时令牌 `files token`、下载附件 `files download` |

常用示例：

```bash
# 发现与项目上下文
renojot schema --compact
renojot schema items create --compact
renojot projects list --compact
renojot projects get p_123
renojot projects members p_123
renojot context use p_123
renojot context show

# 记录（照片与一句话任选其一；房间/阶段可后补）
renojot records create --file ./wall.jpg --room 客厅 --stage 水电
renojot records list --stage 水电 --limit 20 --compact --fields items.id,items.content,items.revision
renojot records update <record-id> --expected-revision 1 --append-note "复查通过"
# 删除必须在交互终端确认（输入 DELETE）：
renojot records delete <record-id>

# 物品与选型价格（金额单位：分）
renojot items create --name 洗衣机 --room 阳台 --budget-cents 500000 --client-op-id item-washer-1
renojot items candidate create <item-id> --model-name XQG100 --brand 某品牌 \
  --body-width-mm 595 --body-depth-mm 600 --body-height-mm 850 \
  --info-source 官网说明书 --info-queried-at 2026-12-26
renojot items quote create <item-id> <candidate-id> --price-cents 459900 --channel 门店
renojot items handoff create <item-id>

# 合同、变更与流水
renojot contracts create --title 整装合同 --base-amount-cents 12000000 \
  --installments-json '[{"label":"首款","amountCents":4000000,"dueStage":"水电"}]'
renojot transactions create --contract-id <contract-id> --amount-cents 4000000 \
  --tx-type expense --payment-stage milestone --client-op-id pay-20261226-1
renojot transactions create --tx-type refund --original-transaction-id <tx-id> \
  --amount-cents 20000 --refund-kind price_drop
renojot contracts changes create <contract-id> --title 增加储物柜 --delta-cents 150000
# 审批须在交互终端确认（输入 APPROVE 或 REJECT）：
renojot contracts changes decide <contract-id> <change-id> --decision approved

# 施工
renojot stages init-defaults
renojot tasks create --title 水电交底 --stage 水电 --priority 1
renojot inspections create --stage 水电 --title 水电验收
renojot issues update <issue-id> --action submit_fix --feedback-note "已返工"
# 复验结论须在交互终端确认（输入 VERIFY）：
renojot issues update <issue-id> --action verify_pass --reinspection-note 复验合格

# 导出与附件
renojot export archive --out ./renojot-archive.zip --timeout 10m
renojot export stage-report-csv --stage 水电 --out -
renojot files download --collection-id <cid> --record-id <attachment-id> --file-name wall.jpg --out ./wall.jpg
```

> `files download` 的 `--record-id` 对应附件 DTO 的 `id`（附件集合中的记录 id），不是父级现场记录的 `recordId`。

## AI Agent 使用建议

1. **按需发现命令**：先 `renojot schema --compact`，再 `renojot schema <group> --compact`，最后 `renojot schema <group> <action> --compact`；不要在上下文中塞入全部 `--help`。Schema 中包含参数类型、必填、枚举、默认值、单位（cents/mm）、权限级别、确认短语与示例。
2. **非交互登录**：`printf '%s' "$PASSWORD" | renojot auth login <email> --password-stdin`，或直接设置 `RENOJOT_URL` / `RENOJOT_TOKEN` 环境变量；令牌按服务器绑定，不要跨服务器复用。
3. **默认项目上下文**：`renojot context use <project-id>` 后业务命令可省略第一个 `<project-id>`；显式传入时覆盖默认值。`context` 按服务器保存。
4. **始终解析 JSON**：成功读 `stdout`，失败读 `stderr` 的 `error.code` / `error.message` / `error.status`；加 `--compact` 与 `--fields` 减少输出体积。
5. **先查后写**：列表/详情与 schema 可安全预演；更新记录、物品、候选前先用 `get` 取 `revision` 并传 `--expected-revision`，冲突返回 `revision_conflict` 与 `details.latest`。
6. **金额单位是分**：所有 `--*-cents` 参数使用整数分（人民币）；尺寸 `--*-mm` 使用整数毫米，未知值不传（保留 null）。
7. **安全试跑**：任何写操作可先加 `--dry-run --compact` 核对 `url` 与 `body`；破坏性操作的真实执行必须在交互终端人工输入确认短语，Agent 遇到 `confirmation_required` 应停止并请人工执行，不得尝试 `--yes`、管道、环境变量或配置绕过。
8. **幂等键**：`records create`、`items create`、`transactions create` 支持 `--client-op-id`，网络超时/断开后可带同一值安全重试；`items link create` 与 CSV 导入天然幂等；其他创建操作没有幂等键，超时后先查询再决定。
9. **不自动重试写**：网络错误/超时不重试；只有 401 刷新令牌成功后才重试一次原请求。多步流程失败时先查询已完成步骤，避免重复付款或重复创建。
10. **产品信息来源**：候选型号可记录 `--info-source`、`--info-queried-at`；未经人工核实的信息保持 `--info-verified=false`（默认），不得把未核实参数写成确定事实。
11. **权限由服务端校验**：所有请求携带当前用户令牌；家庭成员/协作者/访客可见范围与错误码以服务端为准（`403` / `404` / 业务 code）。CLI 不持有超级管理员身份。
12. **分页与上限**：列表接口无分页参数，部分接口有固定上限（记录默认 50/最多 200、物品 500、合同 100、变更单/流水 500、验收/整改 300、邀请最新 50、审计最新 100）；需要完整数据请用 `export`。
13. **实时同步**：CLI 不实现 SSE `/api/realtime`；Agent 按需重新查询即可。
14. **时间与格式**：`--occurred-at`、`--due-date` 等字符串原样透传；建议使用 RFC3339 或 `YYYY-MM-DD`。图片/PDF 上传单文件 ≤20MB、单次 ≤9 个；CSV 导入 ≤4MiB。

## 错误排查

| 现象 | 处理 |
|---|---|
| `not_logged_in` | 当前服务器未登录：运行 `auth login`，或设置该服务器的 `RENOJOT_TOKEN`；检查 `--server` 是否切换到了未登录的服务器 |
| `unauthorized` / HTTP 401 | 令牌过期或账号被移除，重新登录；若仍失败检查 `--server` |
| `network_error` | 服务端不可达/超时，检查 `server` 与 `--timeout`；写请求不会自动重试，先查询结果再决定 |
| `confirmation_required` | 该操作需在真实交互终端运行并输入确认短语；非交互环境无法执行，先 `--dry-run` 检查请求 |
| `confirmation_denied` | 确认短语不匹配或取消，未执行任何修改 |
| `config_error` / 配置权限 | 检查配置文件权限（`0600`，目录 `0700`）与格式；旧配置会自动迁移为 v2 profile |
| `missing_project` | 显式传入 `<project-id>`，或运行 `renojot context use <project-id>` |
| `archive_busy` (429) | 服务端同时只允许一个归档导出，稍后重试（响应带 `Retry-After`） |
| `revision_conflict` (409) | 重新 `get` 最新数据并携带新 `--expected-revision` 重试 |

## 开发与验证

```bash
cd cli
gofmt -l .
go vet ./...
go test ./...
go build -o renojot .
./scripts/build-release.sh 0.0.0-ci
# 隔离临时服务端真实 CLI E2E（自动构建并在空闲端口启动服务端）：
python3 ./scripts/e2e.py
```

CI（`.github/workflows/checks.yml`）在 `cli` job 中运行 gofmt/vet/test/build/release 构建，并运行持久化的 `cli/scripts/e2e.py` 隔离服务端 E2E 与指标统计。

核心代码在 `internal/core`（配置/令牌绑定、HTTP 客户端、认证刷新、multipart、下载、输出/字段过滤、人工确认、全局 flags），命令按业务模块拆分在 `internal/cmd/*`；`internal/root` 组装命令树并注入默认项目参数；`internal/cmd/schema` 从 Cobra 定义生成 Schema。接口字段以 `server/internal/*` 为准，逐项对照见 [API_COVERAGE.md](API_COVERAGE.md)。

未验证/限制：

- 本机已运行 darwin/arm64 发布二进制；darwin/amd64、linux/amd64、linux/arm64、windows/amd64 已交叉编译并校验文件格式与校验和，但尚未在对应系统实机执行。
- 密码隐藏输入使用 `golang.org/x/term`（Unix 终端与 Windows 控制台）；Windows 交互式终端确认行为未实测，非交互场景优先使用 `--password-stdin` 或 `RENOJOT_PASSWORD`。
- 令牌保存在本地配置文件而非系统钥匙串；请确保配置文件权限为 `0600` 且不要提交到仓库。
- CLI 本地权限策略与 TTY 确认是误操作护栏，不是恶意 Agent 的隔离边界；服务端 Agent 受限令牌与独立审批方案见 [SECURITY_AUDIT.md](SECURITY_AUDIT.md)，尚未实现。
- 流水、合同/变更单、阶段/待办/验收/整改的编辑接口当前没有版本号并发控制；高并发协作场景的覆盖风险与后续 `expectedUpdatedAt` 方案见 [SECURITY_AUDIT.md](SECURITY_AUDIT.md)。
- 不包含 SSO/OAuth、SSE 订阅、服务端管理接口；不替代 Flutter 客户端的离线草稿队列与图片预览。
