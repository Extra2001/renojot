# 当前进度

## 当前阶段

- **已完成**：**M0（最小可运行工程）与 M1（第一轮交付：两个人记录同一件事）**，已停在第一个可运行版本，未提前开发 M2 及后续模块。
- **项目命名**：新家记 · RenoJot（GitHub `Extra2001/renojot`，Flutter `renojot`，Android/iOS ID `com.extra2001.renojot`，Go Module `github.com/Extra2001/renojot/server`，服务端程序 `renojot-server`，默认数据目录 `renojot-data`）。

## 锁定版本与运行环境

| 组件 | 锁定版本 | 锁文件 |
|---|---|---|
| Go | `1.27.0` (`darwin/arm64`) | `server/go.mod`, `server/go.sum` |
| PocketBase Go Framework | `v0.40.6` | `server/go.mod`, `server/go.sum` |
| Flutter / Dart | Flutter `3.50.3` (stable) / Dart `3.14.3` | `client/pubspec.yaml`, `client/pubspec.lock` |
| PocketBase Dart SDK | `0.26.0` | `client/pubspec.lock` |
| 客户端状态与路由 | `flutter_riverpod 2.6.1`、`go_router 14.8.1`、`material_ui 1.1.0` | `client/pubspec.lock` |

## 已通过的验收项

### M0 工程与基础设施
- [x] 单仓目录结构（`client/`、`server/`、`deploy/`、`docs/`、`fixtures/`）与环境配置示例（`server/.env.example`、`client/.env.example`、`deploy/nginx.example.conf`）。
- [x] 单进程 Go 二进制 `renojot-server` 编译通过，独立隔离目录启动并响应 `GET /api/renovation/v1/health`（200 OK）。
- [x] PocketBase 可复现迁移 `server/migrations/1766300001_m0_m1_schema.go`：`migrate up` 可重复重放，重启后数据不丢失（`TestM0HealthMigrationReplayAndRestartPersistence` 通过）。
- [x] Flutter 客户端遵循官方 MD3（`material_ui` + `ColorScheme.fromSeed`）、简体中文（`zh_CN`）、跟随系统深浅色与系统字号；窄屏底部 `NavigationBar`、宽屏左侧 `NavigationRail`；仅展示 M1 真实可用入口（首页 / 记录 / 我的）。
- [x] API 地址按平台可配（`--dart-define=API_BASE_URL=...`；Android 默认 `10.0.2.2:8090`，未对手机硬编码 `localhost`），面向普通业主的 UI 不展示服务器地址、SSE 连接或同步状态等技术信息。

### M1 协作、同步、隔离与撤权
- [x] 登录、注册、退出、建项目（仅填项目名）、项目切换（按用户隔离记忆上次项目，退出清空会话与缓存）、注册后回到邀请确认页。
- [x] 所有者生成单次 24 小时有效的 `family_admin` 邀请码（服务端仅存 SHA-256 摘要，可撤销、过期失效）；受邀方预览项目名与角色后加入；已是成员不可借重复接受提权。
- [x] 8 并发同时接受同一邀请码严格仅 1 人成功（`TestM1InvitationRevokeExpireAndConcurrentAccept` 通过）。
- [x] 随手拍仅图片或仅文字均可保存，全空拒绝，非法 MIME 拒绝；支持多图/PDF 上传、受保护缩略图与原图查看、追加备注、编辑正文、按记录人筛选、离开保留草稿。
- [x] 乐观并发更新（`expectedRevision` 冲突返回 `409 revision_conflict` 并携带服务端 `latest`，客户端弹窗保留草稿供选择）与 `clientOpId` 幂等去重（断网显示显式「未同步」，重试仅存一份）。
- [x] 双向实时 SSE 同步：乙提交“餐岛 4500”和图片，甲无需手动刷新可见；甲追加备注后乙实时可见（`TestM1TwoUsersSyncRecordsAttachmentsAndConflicts` 通过）。
- [x] 非成员丙隔离与移除乙撤权自动化测试通过（`TestM1NonMemberIsolationAndRevocation`）：覆盖猜 ID、列表、详情、`expand`、写入、用户目录隔离、直接写集合绕过拒绝、受保护原图与缩略图（含移除前旧 file token 立即失效）、SSE 实时流拦截，错误提示不泄漏其他家庭资料。
- [x] 隐私与样例隔离：原 ZIP 与真实采购表留在仓库外（已加入 `.gitignore`），仓库内仅保留合成样例 `fixtures/purchases.example.csv`。
- [x] 自动化检查全绿：
  - 服务端：`gofmt -w .`、`go vet ./...`、`go test -v -race ./...`（4 组完整集成测试全通过，零竞态）。
  - 客户端：`dart format lib test`、`flutter analyze`（0 issues）、`flutter test`（7/7 通过，含 360px 窄屏 + 2.0x 大字号、1280px 宽屏 + 深色模式、角色入口隐藏、无技术术语回归、暂未发出提醒）。
  - Web 构建与真实浏览器 E2E：`flutter build web` 构建通过；在 Chrome 1280x800 与 360x800 视口实测注册、建项目、首页直达、随手拍提交“餐岛 4500”、切记录页与窄宽屏切换全部通过（同步修复了首创项目弹窗与 `GoRouter` 重定向竞态问题并复验通过）。

## 启动与测试命令

```bash
# 1. 启动服务端（本地隔离目录）
cd server
go run . serve --http=127.0.0.1:8090 --dir=./renojot-data

# 2. 启动 Flutter Web 客户端
cd client
flutter run -d chrome --dart-define=API_BASE_URL=http://127.0.0.1:8090

# 3. 服务端测试
cd server && gofmt -w . && go vet ./... && go test -v -race ./...

# 4. 客户端检查、测试与 Web 构建
cd client && dart format lib test && flutter analyze && flutter test && flutter build web --dart-define=API_BASE_URL=http://127.0.0.1:8090
```

双账号 5 分钟演示步骤见 `docs/DEMO-M1.md`。

## 未验证平台与已知缺口

- **Android（APK 构建与真机/模拟器运行）**：未验证。本机缺少 Android SDK `cmdline-tools`（`flutter doctor` 报错），已配置 `applicationId = "com.extra2001.renojot"`、`INTERNET` 权限及局域网联调默认地址策略，需安装 Android SDK 后补跑 `flutter build apk` 与真机/模拟器联调。
- **iOS / macOS 原生构建**：未验证。本机仅安装 Xcode CommandLineTools，缺少完整 Xcode 与 CocoaPods，已配置 `PRODUCT_BUNDLE_IDENTIFIER = com.extra2001.renojot` 与中文相机/相册权限说明，需完整 Xcode 环境后补验。
- **Windows / Linux**：未验证（按计划留在 M4 单独验证）。
- **Web 中文字体回退提示**：浏览器 E2E 中在 CanvasKit 首次字体按需加载瞬间偶现个别生僻字占位符闪烁，后续可评估 Web 中文字体加载策略，但不影响功能。

## 关键技术决定

1. **服务端授权单一真相**：`projects`、`project_members`、`invitations`、`records`、`attachments` 禁止客户端直接通过集合 API 写入，全部敏感与业务写操作走 `/api/renovation/v1` 的 Go 事务路由；移除成员时删除 `project_members` 活跃行并清理 SSE 订阅，配合 `OnRealtimeMessageSend` 与 `OnFileDownloadRequest("attachments")` 钩子在每次推送和文件下载时实时复核数据库成员资格，确保旧文件链接与已建 SSE 连接立即失效。
2. **数据层封装**：PocketBase Dart SDK 严格封装在 `client/lib/data/`（`PbClientHolder` 与三个 Repository），页面与 Riverpod Controller 不直接引用 SDK。
3. **Flutter 3.50 适配**：适配 Flutter 3.50.3 正式包结构，统一使用 `package:material_ui/material_ui.dart` 与 `package:cupertino_ui/cupertino_ui.dart` 提供完整 `zh_CN` 官方本地化。

## 下一条任务

- 补齐 Android 真机/模拟器（装好 Android `cmdline-tools` 后）对拍照、选图与双端同步的实机验收；
- 确认 M1 演示满意后，按 `docs/03-money.md` 与 `docs/04-plan.md` 进入 **M2（第一版采购与记账）**。
