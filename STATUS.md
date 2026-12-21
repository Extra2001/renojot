# 当前进度

## 当前阶段

- **已完成**：**M0（最小可运行工程）、M1（两个人记录同一件事）、M2（第一版采购与记账）、M3（施工验收与外部协作）与 M4（持久离线队列、XLSX 与完整档案导出、公开服务安全/配额/限流、项目与账号生命周期及备份恢复演练）**，M0～M4 已全部验收通过并发布至公开仓库 `Extra2001/renojot`。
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

### M0 ～ M3（已完成并持续全量回归通过）
- [x] 单仓工程结构、可复现迁移（`1766300001` ～ `1766300004`）、重启持久化、MIT `LICENSE`、隐私与样例隔离（仓库仅保留合成样例 `fixtures/purchases.example.csv`）。
- [x] 双账号/四角色协作：24 小时单次可撤销邀请码、8 并发互斥接受、随手拍（仅图/仅字均可保存）、多图受保护原图/缩略图、乐观并发冲突处理、移除成员即刻撤权（旧账号/旧文件链接/SSE 全失效）。
- [x] 采购比选、毫米尺寸核对与隐价格交底卡、人民币整数分账本（通过 `docs/03-money.md` 全部自购与全屋合同案例）、施工 8 阶段模板、前置待办（首页最优先 4 条）、房间/墙面/阶段组合检索、双批照片整改复验与合同变更单幂等审批。
- [x] 外部协作者（工长/设计师）与访客全链路隔离（API、原生集合、受保护附件、导出、SSE、客户端导航与路由均零家庭价格泄漏）。

### M4 公开试用前核心能力（已完成并验收通过）
- [x] **持久草稿与离线操作队列**：基于已锁定 `shared_preferences` 实现按 `userId` 分隔的 [offline_queue_store.dart](client/lib/data/local/offline_queue_store.dart)（兼容 Web 与移动端，零额外重型存储依赖），自动持久化未提交随手拍草稿与断网待发记录队列（含稳定 `clientOpId` 与附件安全上限保护），页面刷新或重启后自动恢复，支持单条与「全部重发」幂等去重；退出登录或注销账号自动彻底清理本地私有缓存。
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

- **Android（APK 构建与真机/模拟器运行）**：未验证。本机缺少 Android SDK `cmdline-tools`，需安装后补跑 `flutter build apk` 与真机拍照/同步/离线队列实测。
- **iOS / macOS 原生构建**：未验证。本机缺少完整 Xcode 与 CocoaPods。
- **Windows / Linux 原生构建**：未验证（当前开发机为 macOS arm64，需在对应系统单独构建并验证登录、文件操作、同步及布局）。
- **真机邮件发信（SMTP 找回密码）**：当前本地演练未接入外部 SMTP 服务器；接口已预留标准流程与防枚举提示，公网部署前需配置实际 SMTP 并端到端实测发信。

## 关键技术决定

1. **三态可空整数存储**：针对金额（未知 `null` vs 免费 `0`）与毫米尺寸（未知 `null`），数据库以规范整数字符串列存储并在 Go API 层以 JSON `*int64` 传输，避免未填值静默归零。
2. **家庭专属规则单字段索引（`project_members.familyUser`）**：规避 PocketBase 多行反向关联跨行误匹配，确保底层集合规则、SSE 与受保护文件下载零越权。
3. **零重型依赖的 OpenXML XLSX 与 SHA-256 完整档案**：服务端仅用 Go 标准库 `archive/zip`、`encoding/xml`、`crypto/sha256` 生成 `.xlsx` 和含完整原图校验清单的 `.zip`，客户端采用 `dart:js_interop` 实现 Web 原生文件下载，继续保持单进程与精简锁文件。
4. **按账号隔离的跨平台持久草稿与待发队列**：以 `userId` 为命名空间持久化草稿与离线待发记录（含单量/总量字节保护），退出或注销时彻底清理，杜绝同设备串号。

## 下一条任务

- 在具备完整移动/桌面构建环境的机器上补齐 Android / iOS / Windows / macOS 真机构建与同步验证；
- 公开服务前完成实际域名 HTTPS 证书、SMTP 邮件找回实测与生产主机首次恢复演练；
- 后续按需规划 M4 之后扩展项（照片标注、视频、系统分享入口、保修提醒等）。
