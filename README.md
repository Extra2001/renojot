# 新家记 · RenoJot

> 从一间空房，到一个家。

新家记，一款为装修业主打造的开源协作应用。管理预算、采购、施工记录和验收资料，与家人一起记录新家的诞生。

An open-source, cross-platform home renovation planner for budgeting, shopping, site records and family collaboration. Built with Flutter and PocketBase.

## 项目标识与仓库信息

| 项目 | 值 |
|---|---|
| 中文名 / 英文名 | 新家记 / RenoJot |
| GitHub | `Extra2001/renojot` |
| Flutter 工程名 | `renojot`（位于 `client/`） |
| Android Application ID | `com.extra2001.renojot` |
| iOS Bundle ID | `com.extra2001.renojot` |
| Go Module | `github.com/Extra2001/renojot/server`（位于 `server/`） |
| 服务端程序 / 数据目录 | `renojot-server` / `renojot-data` |

## 技术栈与锁定版本（M0 ～ M5）

- **客户端**：Flutter `3.50.3`（stable）、Dart `3.14.3`、官方 Material Design 3（`material_ui`）、`flutter_riverpod 2.6.1`、`go_router 14.8.1`、`pocketbase 0.26.0`
- **服务端**：Go `1.27.0`、PocketBase Framework `v0.40.6`、内置 SQLite 与受保护本地附件（单二进制，无外部数据库/对象存储/消息队列）
- **开源协议**：[MIT License](LICENSE)

## 目录结构

```text
renojot/
├── client/          # Flutter 客户端（renojot）
├── server/          # Go + PocketBase 服务端（renojot-server）与迁移
├── cli/             # Go 命令行工具（renojot），面向业主与 AI Agent
├── skills/          # 独立 Agent Skill（renojot-cli）
├── deploy/          # 生产反向代理参考配置（nginx.example.conf）
├── docs/            # 需求、工程设计、预算口径、开发计划与演示指南
├── fixtures/        # 测试样例数据（勿作为新用户默认数据）
├── AGENTS.md        # 开发约束
├── START.md         # 阶段开工说明
└── STATUS.md        # 当前阶段进度、验收证据与未验证缺口
```

## 快速启动（本地隔离环境）

### 1. 启动服务端（`renojot-server`）

```bash
cd server
# 方式一：直接运行（首次自动执行迁移并在 ./renojot-data 初始化 SQLite 与附件目录）
go run . serve --http=127.0.0.1:8090 --dir=./renojot-data

# 方式二：编译单二进制运行（局域网手机联调可将 --http 改为 0.0.0.0:8090）
go build -o renojot-server .
./renojot-server serve --http=127.0.0.1:8090 --dir=./renojot-data
```

验证健康检查：

```bash
curl http://127.0.0.1:8090/api/renovation/v1/health
```

### 2. 启动 Flutter 客户端（Web / 移动端）

```bash
cd client
flutter pub get

# Web 端运行（Chrome）
flutter run -d chrome --dart-define=API_BASE_URL=http://127.0.0.1:8090

# Android 模拟器运行（默认使用 10.0.2.2:8090，不硬编码 localhost）
flutter run --dart-define=API_BASE_URL=http://10.0.2.2:8090

# 手机真机局域网联调（替换为本机局域网 IP，服务端需监听 0.0.0.0:8090）
flutter run --dart-define=API_BASE_URL=http://<你的局域网IP>:8090
```

> 服务端地址统一通过构建/运行参数 `--dart-define=API_BASE_URL=...` 配置（Android 模拟器默认 `http://10.0.2.2:8090`），普通业主界面不展示服务器配置或同步技术细节。
>
> 仓库中的 `fixtures/purchases.example.csv` 为合成测试样例；真实采购表、原压缩包与家庭数据均保留在仓库外（已加入 `.gitignore`）。

### 3. Android 构建

调试包的 ID 以 `.debug` 结尾，可与正式包共存。只有调试包允许本地 HTTP。正式包要求 HTTPS 和独立签名。将签名配置放到仓库外，用 `RENOJOT_SIGNING_PROPERTIES` 指向该文件的绝对路径，或使用已忽略的 `client/android/key.properties`。配置中须包含 `storeFile`（密钥库绝对路径）、`storePassword`、`keyAlias`、`keyPassword`。妥善保管发布密钥，不要提交配置或密钥库。

```bash
cd client
flutter build apk --debug --target-platform android-arm64
flutter build apk --release --dart-define=API_BASE_URL=https://your-server.example
```

本机草稿和待发记录按账号、项目隔离。原生端在应用私有目录保存附件原件并用 SQLite 管理引用，Web 使用 IndexedDB。首次读取时迁移旧版本仍保存的内容。主动退出登录会清除全部本机草稿和待发记录，请先完成重发。浏览器清除站点数据或卸载应用也会清除本机副本。

### 4. Web 发布包构建

```bash
cd client
./scripts/build-web-release.sh https://your-server.example
```

脚本执行 `flutter build web --release --no-web-resources-cdn`（使用本地 CanvasKit，不依赖 gstatic），并按 `flutter_bootstrap.js` 中的构建配置剔除当前 dart2js 构建不会加载的 `skwasm`/`wimp`/`webparagraph` 引擎变体、`*.symbols` 调试符号与 `flutter.js.map`，输出 `build/release/v<version>/RenoJot-v<version>-web.zip` 并刷新该目录 `SHA256SUMS.txt`（保留同目录已有 APK 条目）。

### 5. Agent 工作区（Qoder）

仓库内置项目级 Skill [.qoder/skills/renojot-cli/SKILL.md](.qoder/skills/renojot-cli/SKILL.md) 与 [AGENTS.md](AGENTS.md) 操作约定。将本仓库作为工作区打开后，Agent 可通过已安装的 `renojot` CLI 直接查询、创建和编辑你的装修项目数据，自动检查登录与默认项目，遇到删除/冲正/审批等高风险操作会停下来请你在终端确认。

本机安装与一次性登录（密码输入不会进入聊天、命令历史或仓库）：

```bash
cd cli && go build -o renojot . && install -m 755 renojot ~/.local/bin/renojot
renojot --server https://renojot.lab.buaaer.top auth login <你的邮箱>
```

登录后可在工作区直接对 Agent 说“查看我的项目记录”“记一笔今天的流水”等；Agent 会读取项目级技能并在只有一个项目时自动 `context use`。令牌只保存在仓库外的本地 CLI 配置（`0600`），完整命令与安全规则见 [skills/renojot-cli/SKILL.md](skills/renojot-cli/SKILL.md)。

## 静态检查与自动化测试

```bash
# 服务端格式化、静态检查与完整集成测试（含权限隔离、撤权、旧链接失效、SSE、并发邀请）
cd server
gofmt -w .
go vet ./...
go test -v -race ./...

# 客户端格式化、静态分析、测试与 Web 构建
cd client
dart format lib test
flutter analyze
flutter test
flutter build web --dart-define=API_BASE_URL=http://127.0.0.1:8090
```

## 5 分钟双账号演示步骤

完整可复现的双账号协同与撤权演示请见 [docs/DEMO-M1.md](docs/DEMO-M1.md)。

## 文档索引

| 文件 | 用途 |
|---|---|
| [START.md](START.md) | 阶段开工要求 |
| [AGENTS.md](AGENTS.md) | 每次开发必须遵守的工程约束 |
| [STATUS.md](STATUS.md) | 当前阶段、通过项、未验证平台与下一步 |
| [cli/README.md](cli/README.md) | 命令行工具安装、登录、JSON 输出约定与 AI Agent 使用说明（v0.2.0 安全确认、Schema、上下文与字段过滤） |
| [cli/API_COVERAGE.md](cli/API_COVERAGE.md) | 服务端接口与 CLI 命令逐项对照及验证清单 |
| [cli/SECURITY_AUDIT.md](cli/SECURITY_AUDIT.md) | CLI 安全与可靠性审计（令牌绑定、确认边界、幂等/并发、受限令牌方案） |
| [skills/renojot-cli/SKILL.md](skills/renojot-cli/SKILL.md) | 独立的 RenoJot CLI Agent Skill（按需加载，不拷贝完整命令文档） |
| [docs/DEMO-M1.md](docs/DEMO-M1.md) | 5 分钟双账号实时同步与撤权演示手册 |
| [docs/OPS-M4.md](docs/OPS-M4.md) | 公开试用前安全配置、热备与恢复演练手册 |
| [docs/01-product.md](docs/01-product.md) | 业主端产品需求 |
| [docs/02-engineering.md](docs/02-engineering.md) | 工程设计与权限契约 |
| [docs/03-money.md](docs/03-money.md) | 预算规则与验收样例（M2） |
| [docs/04-plan.md](docs/04-plan.md) | 里程碑、验收标准与上线门槛 |
