# RenoJot CLI（`renojot`）

面向业主与 AI Agent 的 RenoJot 命令行工具。通过服务端 HTTP API 操作项目、现场记录、采购物品、账本流水、合同与施工验收，默认输出 JSON，便于脚本与 Agent 解析。

- 独立 Go 模块：`cli/`（`github.com/Extra2001/renojot/cli`），只依赖 `cobra` 与 `x/term`，不改变服务端进程与数据层。
- 登录令牌保存在本地配置文件（`0600`），不会打印到命令输出；失效时自动调用 `auth-refresh` 续期并重试一次。
- 所有写接口对应的命令支持 `--dry-run`，只打印将发送的请求（不发送、不落盘，`password` 等敏感字段自动脱敏）。
- 删除、冲正、作废、审批、转让等不可逆操作必须显式加 `--yes`，避免 Agent 误操作。

完整接口对照与验证状态见 [API_COVERAGE.md](API_COVERAGE.md)。

## 构建

```bash
cd cli
go build -o renojot .
./renojot --help
```

要求 Go `1.27.0`（与服务端一致）。仓库已将它加入 `.gitignore` 的 `cli/renojot`、`cli/bin/` 与 `cli/build/`。

## 发布构建与发布资产

CLI 使用独立发布 tag `cli-vX.Y.Z`（不会把 GitHub Release 的 Latest 从应用版本抢走）：

```bash
cd cli
./scripts/build-release.sh 0.1.0
```

输出目录 `cli/build/release/cli-v0.1.0/`（已忽略）包含：

- `RenoJot-CLI-v0.1.0-darwin-amd64.tar.gz`、`RenoJot-CLI-v0.1.0-darwin-arm64.tar.gz`
- `RenoJot-CLI-v0.1.0-linux-amd64.tar.gz`、`RenoJot-CLI-v0.1.0-linux-arm64.tar.gz`
- `RenoJot-CLI-v0.1.0-windows-amd64.zip`
- `SHA256SUMS.txt`

每个压缩包内含 `renojot`（Windows 为 `renojot.exe`）、`README.md`、`API_COVERAGE.md`、`LICENSE`。构建固定 `CGO_ENABLED=0`、`-trimpath -buildvcs=false`，版本通过 `-ldflags "-s -w -X github.com/Extra2001/renojot/cli/internal/core.Version=<版本>"` 写入 `renojot --version`。

校验与安装：

```bash
cd cli/build/release/cli-v0.1.0
shasum -a 256 -c SHA256SUMS.txt   # macOS；Linux 用 sha256sum -c SHA256SUMS.txt
tar -xzf RenoJot-CLI-v0.1.0-darwin-arm64.tar.gz -C /tmp/renojot
/tmp/renojot/renojot --version
```

推送 `cli-vX.Y.Z` 标签后，[.github/workflows/cli-release.yml](../.github/workflows/cli-release.yml) 会运行 CLI 检查、构建上述资产并创建 GitHub Release（`--latest=false`）；也可先本地构建后用 `gh release create cli-v0.1.0 cli/build/release/cli-v0.1.0/*` 手动发布：

```bash
git tag cli-v0.1.0 <commit>
git push origin cli-v0.1.0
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

# 3. 列出项目并操作（默认读写本地配置文件中的服务器与令牌）
./renojot projects list
./renojot projects create --name 我的新家
./renojot records create <project-id> --content "开工交底完成" --room 客厅 --stage 拆改
./renojot budget get <project-id>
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

## 配置与环境变量

配置文件默认位于系统配置目录下的 `renojot/config.json`（macOS 为 `~/Library/Application Support/renojot/config.json`，Linux 通常为 `~/.config/renojot/config.json`），权限强制 `0600`。

| 配置/环境变量 | 命令行参数 | 说明 |
|---|---|---|
| `RENOJOT_URL` | `--server` | 服务端地址；优先级：参数 > 环境变量 > 配置文件 > `http://127.0.0.1:8090` |
| `RENOJOT_TOKEN` | `--token` | 登录令牌；优先级：参数 > 环境变量 > 配置文件。使用环境变量/参数提供时不会被写回配置文件 |
| `RENOJOT_CONFIG` | `--config` | 配置文件路径；优先级：参数 > 环境变量 > 系统默认路径 |
| `RENOJOT_PASSWORD` | `--password-stdin` / `--password` | `auth login`、`auth register`、`auth delete-account` 的密码来源；不会写入任何文件 |

配置文件格式（可手工编辑，注意 `0600` 权限）：

```json
{
  "server": "http://127.0.0.1:8090",
  "token": "<PocketBase JWT>",
  "email": "you@example.com",
  "user_id": "...",
  "name": "业主",
  "token_expires": "2026-12-31T08:00:00Z"
}
```

- 服务端令牌默认约 5 天有效。调用业务接口遇到 `401` 时，CLI 会自动调用 `POST /api/collections/users/auth-refresh` 续期并重试原请求一次；续期失败返回 `unauthorized` 并提示重新 `auth login`。
- `auth logout` 只清除本地令牌与账号信息，保留服务器地址。服务端没有登出/吊销端点。
- `--dry-run` 不会改动本地配置或写入任何业务数据。

## 全局参数

所有命令都支持以下全局参数（可放在命令任意位置）：

| 参数 | 说明 |
|---|---|
| `--server <url>` | 覆盖服务端地址 |
| `--token <jwt>` | 覆盖登录令牌（建议改用 `RENOJOT_TOKEN` 避免进入历史） |
| `--config <path>` | 覆盖配置文件路径 |
| `--dry-run` | 对写请求只打印 `{dryRun, method, url, body}` JSON，不发送；密码/令牌脱敏为 `***` |
| `--yes` | 确认执行不可逆操作（见下） |
| `--compact` | 输出紧凑单行 JSON（默认缩进 2 空格） |
| `--timeout <duration>` | HTTP 超时，默认 `60s`（导出大档案可调大，如 `--timeout 10m`） |
| `--help` | 查看当前命令帮助（每个命令都有中文说明与示例） |

## 输出、错误与退出码

- **成功**：JSON 写入 `stdout`，内容与接口数据字段一致（金额为整数分，字段名保持接口 camelCase；大整数不丢精度）。
- **失败**：JSON 写入 `stderr`，`stdout` 不输出残片（文件下载除外，且下载失败不会留下半成品文件）：

```json
{"error":{"code":"invalid_amount","message":"金额必须大于 0","status":400,"details":{"...":"..."}}}
```

`code` 优先取服务端返回的机器码（如 `invalid_amount`、`contract_has_transactions`、`archive_busy`），服务端未提供时为 `http_<status>`；本地错误包括 `usage_error`、`missing_flag`、`invalid_args`、`confirmation_required`、`not_logged_in`、`network_error`、`config_error` 等。

| 退出码 | 含义 |
|---|---|
| `0` | 成功（含 `--dry-run`） |
| `1` | API 错误、网络错误、配置/登录错误 |
| `2` | 用法错误、缺少必填参数、缺少 `--yes` 确认 |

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

### 不可逆操作：`--yes`

以下命令在真实执行前必须加 `--yes`（加 `--dry-run` 时只打印请求，不需要 `--yes`）：

- 所有 `delete` 子命令：项目、成员移除、撤销邀请、记录/附件、物品/候选/报价/关联、流水、合同/变更单、施工阶段/待办/验收/整改；
- `projects delete` 还需 `--confirm-name <项目当前名称>`；
- `transactions settle` / `transactions reverse`；
- `contracts void`、`contracts changes decide`、`contracts changes void`；
- `projects revoke-invitation`、`projects transfer`；
- `auth delete-account`。

缺少 `--yes` 返回退出码 `2` 与 `confirmation_required`，不会发出任何请求。

## 命令分组

顶层命令（`renojot <组> <操作> --help` 查看全部 flags、枚举与示例）：

| 组 | 能力 |
|---|---|
| `auth` | `login`、`logout`、`whoami`、`register`、`password-reset`、`delete-account` |
| `health` | 服务端健康检查（无需登录） |
| `projects` | 项目增删改查、成员列表/移除、邀请创建/列表/撤销/预览/接受、所有权转让、配额、操作日志、永久删除 |
| `records` | 现场记录列表/详情/创建（支持 `--file` 重复上传照片/PDF）/更新（需 `--expected-revision`）/删除、追加附件、删除单个附件 |
| `items` | 物品增删改查、`candidate create/update/delete`、`quote create/delete`、`handoff create/update`、`link create/delete`、`import preview/commit`（采购清单 CSV） |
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
# 项目与上下文
renojot projects list --compact
renojot projects get <project-id>
renojot projects members <project-id>

# 记录（照片与一句话任选其一；房间/阶段可后补）
renojot records create <project-id> --file ./wall.jpg --room 客厅 --stage 水电
renojot records list <project-id> --stage 水电 --limit 20
renojot records update <project-id> <record-id> --expected-revision 1 --append-note "复查通过"
renojot records delete <project-id> <record-id> --yes

# 物品与选型价格（金额单位：分）
renojot items create <project-id> --name 洗衣机 --room 阳台 --budget-cents 500000
renojot items candidate create <project-id> <item-id> --model-name XQG100 --brand 某品牌 \
  --body-width-mm 595 --body-depth-mm 600 --body-height-mm 850
renojot items quote create <project-id> <item-id> <candidate-id> --price-cents 459900 --channel 门店
renojot items handoff create <project-id> <item-id>

# 合同、变更与流水
renojot contracts create <project-id> --title 整装合同 --base-amount-cents 12000000 \
  --installments-json '[{"label":"首款","amountCents":4000000,"dueStage":"水电"}]'
renojot transactions create <project-id> --contract-id <contract-id> --amount-cents 4000000 \
  --tx-type expense --payment-stage milestone --client-op-id pay-20261226-1
renojot transactions create <project-id> --tx-type refund --original-transaction-id <tx-id> \
  --amount-cents 20000 --refund-kind price_drop
renojot contracts changes create <project-id> <contract-id> --title 增加储物柜 --delta-cents 150000
renojot contracts changes decide <project-id> <contract-id> <change-id> --decision approved --yes

# 施工
renojot stages init-defaults <project-id>
renojot tasks create <project-id> --title 水电交底 --stage 水电 --priority 1
renojot inspections create <project-id> --stage 水电 --title 水电验收
renojot issues update <project-id> <issue-id> --action submit_fix --feedback-note "已返工"

# 导出与附件
renojot export archive <project-id> --out ./renojot-archive.zip --timeout 10m
renojot export stage-report-csv <project-id> --stage 水电 --out -
renojot files download --collection-id <cid> --record-id <attachment-id> --file-name wall.jpg --out ./wall.jpg
```

> `files download` 的 `--record-id` 对应附件 DTO 的 `id`（附件集合中的记录 id），不是父级现场记录的 `recordId`。

## AI Agent 使用建议

1. **非交互登录**：`printf '%s' "$PASSWORD" | renojot auth login <email> --password-stdin`，或直接设置 `RENOJOT_URL` / `RENOJOT_TOKEN` 环境变量；命令永远不等待交互确认（不可逆操作缺少 `--yes` 会直接报错退出）。
2. **始终解析 JSON**：成功读 `stdout`，失败读 `stderr` 的 `error.code` / `error.message` / `error.status`；加 `--compact` 减少输出体积。
3. **先查后写**：先用 `projects list` 获取项目 id；更新记录、物品、候选前先用对应 `get` 取 `revision`，再传 `--expected-revision`，冲突会返回 `revision_conflict` 与 `details.latest`。
4. **金额单位是分**：所有 `--*-cents` 参数使用整数分（人民币），避免浮点；`0` 表示免费，未传表示未知/不修改（更新时仅发送显式传入的 flag）。
5. **安全试跑**：任何写操作先加 `--dry-run --compact` 核对 `url` 与 `body`；确认无误再加 `--yes`（仅不可逆操作需要）。
6. **幂等键**：`records create` 与 `transactions create` 支持 `--client-op-id`，网络超时可带同一值重试；`transactions create` 重复提交返回原记录。
7. **权限由服务端校验**：所有请求都携带当前用户令牌；家庭成员/协作者/访客可见范围与错误码以服务端为准（`403` / `404` / 业务 code）。CLI 不会持有超级管理员身份。
8. **分页与上限**：列表接口无分页参数，部分接口有固定上限（记录默认 50/最多 200、物品 500、合同 100、变更单/流水 500、验收/整改 300、邀请最新 50、审计最新 100）；需要完整数据请用 `export`。
9. **实时同步**：CLI 不实现 SSE `/api/realtime`（该端点用于客户端实时推送）；Agent 按需重新查询命令即可。
10. **时间与格式**：`--occurred-at`、`--due-date` 等字符串原样透传；建议使用 RFC3339 或 `YYYY-MM-DD`（与接口约定一致）。图片/PDF 上传单文件 ≤20MB、单次 ≤9 个；CSV 导入 ≤4MiB。

## 错误排查

| 现象 | 处理 |
|---|---|
| `not_logged_in` | 运行 `auth login`，或设置 `RENOJOT_TOKEN` |
| `unauthorized` / HTTP 401 | 令牌过期或账号被移除，重新登录；若仍失败检查 `--server` |
| `network_error` | 服务端不可达/超时，检查 `server` 与 `--timeout` |
| `confirmation_required` | 不可逆命令补 `--yes`；先用 `--dry-run` 检查请求 |
| `config_write_failed` | 检查 `--config` 路径目录权限（CLI 会以 `0700` 创建目录、`0600` 写文件） |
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
```

核心代码在 `internal/core`（配置、HTTP 客户端、认证续期、multipart、下载、输出/错误、全局 flags），命令按业务模块拆分在 `internal/cmd/*`。接口字段以 `server/internal/*` 为准，逐项对照见 [API_COVERAGE.md](API_COVERAGE.md)。

未验证/限制：

- 本机已运行 darwin/arm64 发布二进制；darwin/amd64、linux/amd64、linux/arm64、windows/amd64 已交叉编译并校验文件格式与校验和，但尚未在对应系统实机执行。
- 密码隐藏输入使用 `golang.org/x/term`（Unix 终端与 Windows 控制台）；Windows 交互式控制台行为未实测，非交互场景优先使用 `--password-stdin` 或 `RENOJOT_PASSWORD`。
- 令牌保存在本地配置文件而非系统钥匙串；请确保配置文件权限为 `0600` 且不要提交到仓库。
- 不包含 SSO/OAuth、SSE 订阅、服务端管理接口；不替代 Flutter 客户端的离线草稿队列与图片预览。
