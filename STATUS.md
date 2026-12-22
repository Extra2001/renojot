# 当前进度

## 当前阶段

- **M6 低资源部署** 已完成服务端隔离实测及客户端流式导出，服务端 `0.6.0-m6`。已部署到 iLab，默认项目配额保持不变。
- **项目命名**：新家记 · RenoJot（GitHub `Extra2001/renojot`，Flutter `renojot`，Android/iOS ID `com.extra2001.renojot`，Go Module `github.com/Extra2001/renojot/server`，服务端程序 `renojot-server`，默认数据目录 `renojot-data`）。

## iLab 部署接入（2026-12-22）

- 服务端镜像增加可选 `with-web` 构建目标，指定 `--build-context flutterweb=<Flutter Web 构建目录>` 后由同一 Go 进程提供静态资源。默认镜像仍只提供 API。配套配置、发布脚本和恢复说明在 `ilab-deploy` 仓库。
- `renojot.lab.buaaer.top` 复用网关证书，单容器仅连接网关网络，默认关闭注册。使用独立 SQLite 和原件目录，配额 500 MiB。容器限制为 128 MiB、0.25 核、`GOMEMLIMIT=80MiB` 和 `GOMAXPROCS=1`。
- 本地通过 gofmt、Go 全量测试、go vet、模块校验、Dart 格式检查、Flutter 分析和 19 项测试，构建 Web 与两种 Linux amd64 镜像。临时证书下验证了 HTTPS 首页、登录、SSE、未授权拒绝、管理入口隔离、上传及归档。Docker 实际限制为 134217728 字节和 250000000 NanoCPUs。
- 在线快照核对两个数据库、19 张业务表与附件，使用临时密钥加密并恢复。重建后原测试账号可登录，归档内 PNG 逐字节匹配。部署仓库的配置校验和本地模拟网盘备份回归通过。
- 生产使用私有 ACR 中基于 `c8c46c4` 的 Web 一体镜像。DNS 和网关通配符证书验证通过，公网 HTTPS 首页、脚本及健康检查返回 200，未登录项目请求返回 401，管理入口返回 404。首位家庭用户仍需按部署仓库说明隔离初始化。
- `ilab-deploy` 使用服务器独立的北航网盘授权，配置为每天北京时间 03:20 加密备份。日常和升级前备份合计保留最近 7 份，上传后逐文件回读校验。密钥须单独离线保管。

## M6 客户端流式导出（2026-12-22）

- 基于 `6460d99`，ZIP 和 XLSX 使用鉴权流式请求，复用 128 KiB 缓冲并保留 22 字节尾部。每次写完再继续读取，支持进度和取消。检查响应状态、类型、可用的长度和当前服务端无注释 ZIP 的首尾标志，失败时中止保存。
- Android 直接写入系统所选文档，iOS 先写私有临时文件再由系统拷贝，macOS 使用同卷临时目录。Web 需要安全上下文及系统文件保存 API，推荐 HTTPS 下的桌面 Chrome 或 Edge。缺少支持时在下载前提示。
- Android 15 arm64 模拟器、Debug APK、本机隔离服务及合成照片，仅临时提高测试配额。点击系统保存至观察到完整 ZIP（2,147,513,101 字节）约 12.9 秒。进程 RSS 导出前 514.7 MiB，约每 0.4 秒采样的峰值 586.2 MiB（增加 71.5 MiB），写完两秒后 531.5 MiB。进程历史高水位 598.1 MiB。该样本包含页面与调试开销。
- 导出后独立核对 105 个清单条目的大小和 SHA-256，103 张原图全部匹配上传值。写入约 349 MiB 后取消、断开服务后发起下载均未残留半成品。XLSX 保存和解压检查通过。
- 本地格式检查、静态分析、19 项 Flutter 测试、9 项 Chrome 测试、Web 和 Android arm64 Debug 构建通过。Chrome 测试替换选址窗口，使用真实浏览器文件流验证中止后保留旧文件。iOS 与 macOS 仅做 Swift 语法检查。提高配额前应在低内存真机复测，检查页面基础内存、磁盘余量和系统强制终止时的文件状态。

## M6 低资源部署（2026-12-22）

- 记录与追加附件使用 2 MiB 表单文件内存阈值，读取文件头后流式保存，配额在事务内按去重后的新增量计算。CSV 上传逐行读取。两处附件请求上限统一至 181 MiB。归档写入临时磁盘，完成校验后再发送，全局同时仅允许一个任务。
- [实测报告](docs/PERFORMANCE-M6.md) 和 [122 行原始汇总](docs/PERFORMANCE-M6.csv) 覆盖四组 Docker cgroup v2 限制与两次单独复测。128 MiB 与 256 MiB 在 0.25 核下均完成 2 GiB 归档。新版 0 次 OOM、951/951 次原件校验匹配、临时目录无残留。旧版出现 13 次 OOM 终止。
- [部署示例](deploy/compose.yaml) 默认 256 MiB、0.25 核、GOMEMLIMIT=160MiB。目标组静置 10 分钟后 RSS 13.80 MiB，日常 P95 为 76.27 ms，两人各传 20 MiB 的峰值 RSS 46.34 MiB。并发上传比基线多用 641 ms。大归档时文件缓存可触及容器上限，需预留临时磁盘并错峰运行。
- 本轮通过 gofmt、go vet、17 组 Go 测试、单独竞态检测、正式构建和备份恢复演练。验证 Compose 健康检查、限额与重建持久性、Nginx 语法、128 MiB 下 9 × 20 MiB 上传、磁盘不足返回 507。未在真实 2C2G 共用主机验证其他业务延迟或多日运行。

## M5 离线收尾（2026-12-21）

- 以 [b24ec5c 的 CI](https://github.com/Extra2001/renojot/actions/runs/50831581817) 为基线。旧版空记录、损坏的草稿和无效元数据按条保留，可在记录页确认后单独放弃。新草稿不会覆盖异常原件。整库无法读取时继续阻止写入。
- 打开项目只恢复正在编辑的草稿和待发摘要。重发时逐条读取原件并校验 SHA-256，失败项留在本机，其他记录可继续发送。原生端在后台 isolate 处理存储和哈希，Web 升级到 IndexedDB v2 并使用 Web Crypto。上传时锁定正文、房间、墙面、阶段和附件，选择文件时禁止提交。
- 本地验证通过，`dart format lib test`、`flutter analyze`（0 问题）、`flutter test`（16 项）、Chrome 离线测试（4 项）、Web 和 Android arm64 Debug 构建。覆盖 IndexedDB v1 升级、旧版混合队列、缺失和同长度篡改、隔离后重启、提交失败恢复编辑。
- 本轮未重复真机试拍。Web 照片校验需要 HTTPS 或本机安全上下文。旧版从未保存的照片无法恢复，试用前仍需单独备份重要原图。后续用真机验证积压多条大照片时的内存和交互表现。

## M5 变动

- 随手拍原件在原生端写入应用私有目录，SQLite 保存引用，Web 使用 IndexedDB。草稿转待发时原子更新记录，按账号与项目隔离。保存失败留在编辑页，整库读取失败阻止覆盖，旧版本仍保留的数据按需迁移。登录过期保留待发内容，主动退出会提示清理。
- 迁移 `1766300005` 保存退款调价选择。直接退款和确认到账共用调价逻辑，事务内重复确认只生效一次。旧版待到账的降价退款默认同步调低已知成交价。此前已到账的历史交易未自动改写，需核对当时是否手动调过价格。
- 补齐项目、成员、候选、报价、交底、关联、合同、变更单的订阅，重连后重新核对权限与数据。预算字段在原生集合及事件中隐藏，家庭客户端从受控接口重新读取。定向撤权通知不含项目数据。
- [运维脚本](docs/OPS-M4.md) 使用 Python 3.9+ 标准库执行 SQLite 在线备份，保留两个 Shell 入口。强制校验压缩包、数据库、业务行与原始附件。旧包缺清单时拒绝报告成功。
- Android 调试包采用独立包名，Release 强制提供 HTTPS 地址和独立签名。非 Web 导出使用系统保存对话框。拆分个人中心、账本、记录状态和服务端财务路由，修复窄屏标题截断与账号信息换行。新增 [GitHub Actions 工作流](.github/workflows/checks.yml)，每次推送和拉取请求的验证结果见 [RenoJot checks](https://github.com/Extra2001/renojot/actions/workflows/checks.yml)。

## M5 本地验证（2026-12-21）

- 服务端运行 `gofmt`、`go vet ./...`、`go test ./...`、`go test -race ./...` 和 `go build`，15 组测试通过。5,000 元实付、200 元待退到账后净付 4,800 元，重复确认不再调价，洗衣机无多余尾款。
- 客户端运行 `dart format lib test`、`flutter analyze`（0 问题）、`flutter test`（13 通过）、`flutter test --platform chrome test/offline_test.dart`（2 通过）。Web、Android arm64 Debug 与临时签名 Release APK 构建通过。`apksigner` 验证签名不同，`aapt` 核对 Release 禁用明文 HTTP，缺少签名配置时 `:app:preReleaseBuild` 按预期失败。
- Android 17 真机 PKX110 与 Mac Chrome 使用独立家庭账号和隔离服务。验证双向同步、修改预算 52,345 → 63,200 元自动刷新、移除成员时从编辑页退出项目。首次撤权暴露 SDK 监听列表迭代异常，延后清理订阅后重装复验，未再出现该异常。
- 仅使用合成 PNG（5,310,041 字节）。手机断开本应用的 USB 端口转发，分别提交纯文字和仅图片记录，恢复连接并强停、重启后重发。Chrome 模拟断网，仅图片记录刷新后重发。两份服务端原图均与原件 SHA-256 一致。手机系统文件选择器实存 XLSX 和 ZIP，拉回检查结构与原图。测试包及手机临时文件已清理。
- `python3 deploy/test_backup.py ./server/renojot-server` 通过。实测 M5 热备和还原核对 19 张表、3 份原件。另用 M4 数据库、付款和附件演练升级至 M5。缺库、缺原件、同长度篡改附件、修改记录、损坏数据库及缺校验文件均未报告成功。

## 锁定版本与运行环境

| 组件 | 锁定版本 | 锁文件 |
|---|---|---|
| Go | `1.27.0` (`darwin/arm64`) | `server/go.mod`, `server/go.sum` |
| PocketBase Go Framework | `v0.40.6` | `server/go.mod`, `server/go.sum` |
| Flutter / Dart | Flutter `3.50.3` (stable) / Dart `3.14.3` | `client/pubspec.yaml`, `client/pubspec.lock` |
| PocketBase Dart SDK | `0.26.0` | `client/pubspec.lock` |
| 客户端状态与路由 | `flutter_riverpod 2.6.1`、`go_router 14.8.1`、`material_ui 1.1.0` | `client/pubspec.lock` |

## 历史里程碑（以下为原有记录，以 M5 复验为准）

### M0 ～ M3（已完成并持续全量回归通过）
- [x] 单仓工程结构、可复现迁移（`1766300001` ～ `1766300004`）、重启持久化、MIT `LICENSE`、隐私与样例隔离（仓库仅保留合成样例 `fixtures/purchases.example.csv`）。
- [x] 双账号/四角色协作：24 小时单次可撤销邀请码、8 并发互斥接受、随手拍（仅图/仅字均可保存）、多图受保护原图/缩略图、乐观并发冲突处理、移除成员即刻撤权（旧账号/旧文件链接/SSE 全失效）。
- [x] 采购比选、毫米尺寸核对与隐价格交底卡、人民币整数分账本（通过 `docs/03-money.md` 全部自购与全屋合同案例）、施工 8 阶段模板、前置待办（首页最优先 4 条）、房间/墙面/阶段组合检索、双批照片整改复验与合同变更单幂等审批。
- [x] 外部协作者（工长/设计师）与访客全链路隔离（API、原生集合、受保护附件、导出、SSE、客户端导航与路由均零家庭价格泄漏）。

### M4 公开试用前核心能力
- [x] 草稿与待发队列首版。其附件超限丢失问题已在 M5 修复，旧版已经丢弃的字节无法恢复。
- [x] **真 XLSX 与完整项目档案（ZIP）导出**：纯 Go 标准库实现 OpenXML `.xlsx` 工作簿（4 张工作表：预算总览、采购清单、账本流水、施工验收与整改，自动防公式注入）与 `.zip` 完整档案（含 `project.xlsx`、`data/snapshot.json`、全部受保护原图/PDF 原始字节与含 SHA-256 校验和的 `manifest.json`）；Web 端支持一键触发浏览器真实文件下载；工长/访客/非成员均禁止导出。
- [x] **公开服务防护、配额、恢复、注销与运维隔离**：
  - 附件空间配额（`RENOJOT_MAX_PROJECT_STORAGE_MB` / `_BYTES`），超额返回 `413 storage_quota_exceeded`，前端支持查看容量进度条；
  - 可配置注册策略（`RENOJOT_REGISTRATION_MODE` 支持 `open` / `invite_only` / `closed`）与内置认证/注册/找回密码滑动窗口限流（`429 rate_limited`）；
  - 找回密码申请入口（统一不枚举邮箱）、隐私与数据说明、项目关键操作审计日志（`audit_logs`，仅家庭成员可通过受控路由查看）；
  - 所有者专属项目转让（事务内保证单所有者不变量）与输入项目名二次确认永久删除；账号注销需校验密码，名下仍有负责项目时拦截并提示先转让或删除；
  - 严格验证普通用户（含所有者/管理员/工长）均无法访问 PocketBase 运维端点（`/api/backups`、`/api/settings`、`/api/logs`、`/api/collections` 返回 401/403）。
- [x] **备份、恢复与升级演练**：提供 [deploy/backup.sh](deploy/backup.sh)、[deploy/restore-drill.sh](deploy/restore-drill.sh)、升级版 [deploy/nginx.example.conf](deploy/nginx.example.conf) 与 [docs/OPS-M4.md](docs/OPS-M4.md)，并已实测跑通热备 → SHA-256 校验 → 隔离目录还原 → 迁移重放与健康检查（`0.4.0-m4`），以及自动化集成测试验证还原后原图字节 SHA-256 100% 一致。
- [x] **全量自动化检查、构建与浏览器 E2E 验收全绿**：
  - 服务端：`gofmt -w .`、`go vet ./...`、`go test -race ./...`（**14 组全量 M0～M4 集成测试全通过，零竞态**）、`go build -o renojot-server .` 通过。
  - 客户端：`dart format lib test`、`flutter analyze`（0 issues）、`flutter test`（**12/12 通过**）、`flutter build web --dart-define=API_BASE_URL=http://127.0.0.1:8090` 通过。
  - 浏览器端到端实测（Chrome 1280×800）：完整跑通忘记密码、注册建项、随手拍持久草稿整页刷新后恢复并保存、XLSX 与 ZIP 档案下载（HTTP 200）、附件存储容量弹窗、关键操作审计记录、隐私与数据说明、所有者注销拦截（HTTP 409）与项目永久删除，零控制台报错。

## 启动与测试命令

```bash
# 1. 启动服务端（本地隔离目录）
cd server
go run . serve --http=127.0.0.1:8090 --dir=./renojot-data

# 2. 启动 Flutter Web 客户端
cd client
flutter run -d chrome --dart-define=API_BASE_URL=http://127.0.0.1:8090

# 3. 服务端全量检查与测试
cd server && gofmt -w . && go vet ./... && go test -race ./... && go build -o renojot-server .

# 4. 客户端全量检查、测试与 Web 构建
cd client && dart format lib test && flutter analyze && flutter test && flutter build web --dart-define=API_BASE_URL=http://127.0.0.1:8090

# 5. 本地热备与恢复演练
./deploy/backup.sh ./server/renojot-data ./backups
./deploy/restore-drill.sh ./backups/<backup>.tar.gz ./server/renojot-server
```

## 未验证平台与已知缺口

> 按 `docs/04-plan.md` 约束，未实际构建和运行的平台绝不标为已支持。

- **Android** 已验证一台真机与 Web 协作。未使用第二台手机，未调用真实相机拍摄，未验证拍摄途中系统回收进程、完全离线冷启动和生产 HTTPS 环境。Release 验签使用临时密钥和 `https://renojot.invalid`，不可分发。当前 `file_picker` 仍触发 Flutter 的 Kotlin Gradle 插件兼容性预警。
- **本机存储** 浏览器清理站点数据、卸载应用或主动退出账号会删除本机草稿和未发内容。重要原图仍应另行备份。
- **iOS / macOS 原生构建**：未验证。本机缺少完整 Xcode 与 CocoaPods。
- **Windows / Linux 原生构建**：未验证（当前开发机为 macOS arm64，需在对应系统单独构建并验证登录、文件操作、同步及布局）。
- **真机邮件发信（SMTP 找回密码）**：当前本地演练未接入外部 SMTP 服务器；接口已预留标准流程与防枚举提示，公网部署前需配置实际 SMTP 并端到端实测发信。

## 关键技术决定

1. **三态可空整数存储**：针对金额（未知 `null` vs 免费 `0`）与毫米尺寸（未知 `null`），数据库以规范整数字符串列存储并在 Go API 层以 JSON `*int64` 传输，避免未填值静默归零。
2. **家庭专属规则单字段索引（`project_members.familyUser`）**：规避 PocketBase 多行反向关联跨行误匹配，确保底层集合规则、SSE 与受保护文件下载零越权。
3. **零重型依赖的 OpenXML XLSX 与 SHA-256 完整档案**：服务端仅用 Go 标准库 `archive/zip`、`encoding/xml`、`crypto/sha256` 生成 `.xlsx` 和含完整原图校验清单的 `.zip`，客户端采用 `dart:js_interop` 实现 Web 原生文件下载，继续保持单进程与精简锁文件。
4. **离线存储** 使用 SQLite 与私有原件文件或 IndexedDB。SharedPreferences 仅作为旧版草稿迁移来源。

## 下一条任务

- 在同规格隔离环境核对共享磁盘压力、同机业务 P95、端到端大包下载和多日运行表现。

- 使用正式服务域名、长期签名配置与 SMTP 完成发布前验证，在生产主机做首次隔离恢复演练。
- 补充真实相机拍照、进程回收和其他原生平台验证。
