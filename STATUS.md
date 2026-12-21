# 当前进度

## 当前阶段

- **已完成**：**M0（最小可运行工程）、M1（两个人记录同一件事）与 M2（第一版采购与记账）**，已补充 MIT 开源许可证并发布至公开仓库 `Extra2001/renojot`。未提前实现 M3（施工验收与外部协作者）及后续模块。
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

### M0 & M1（已完成并持续回归通过）
- [x] 单仓工程结构、可复现迁移（`1766300001_m0_m1_schema.go`、`1766300002_m2_procurement_finance.go`）、重启持久化、MIT `LICENSE`、隐私与样例隔离（仓库仅保留合成样例 `fixtures/purchases.example.csv`）。
- [x] 双账号注册登录、项目创建与切换、24 小时单次可撤销邀请码、8 并发互斥接受邀请、随手拍（仅图/仅字均可保存）、多图受保护原图/缩略图、断网暂存与 `clientOpId` 幂等重发、乐观并发冲突处理。
- [x] 非成员全方位隔离与移除成员撤权（旧账号、旧文件链接原图/缩略图、已开 SSE 订阅均立即失效）。
- [x] 面向普通业主的官方 MD3 界面：简体中文、跟随系统深浅色与大字号、不展示服务器地址/SSE/同步状态等技术细节。

### M2 第一版采购与记账（已完成并验收通过）
- [x] **物品与候选比选**：支持仅填名称建需求，独立维护来源（自购/装修套餐/定制提供/已有利旧/赠送）、进度（待研究～已验收）与计划（进行中/暂缓/仅预留/取消）；支持按房间筛选、宽屏双栏详情、候选横向对比、独立报价记录（收藏报价绝不记账）与选型理由。
- [x] **乐观并发冲突**：两端同时更改同一物品选定型号或候选尺寸时，服务端原子校验 `expectedRevision` 并返回 `409 revision_conflict` 与最新内容（`TestM2CandidatesConflictRecordLinkDimensionsAndHandoffPrivacy` 通过）。
- [x] **关联已有现场记录**：支持将既有现场记录（如「餐岛 4500」及照片）关联至物品或候选，不复制原照片、不生成支出。
- [x] **毫米尺寸核对与安装交底卡**：统一 mm，未知值保留 `null`；自动判定「待核对 / 某维差 X mm / 净空满足」；生成带版本历史的安装交底卡快照，严格隐藏价格、预算、报价、住址与订单信息；支持手动标记已发/已确认；更换选定型号或变更安装尺寸后，旧交底卡自动标记「需重新确认」且保留历史版本。
- [x] **人民币整数分账本与全部自购必测案例**：全程整数分零浮点，通过 `docs/03-money.md` 全部 7 项自购场景（导入 43,458 基线、定金 500、尾款 4,500、降价退 200 调终价 4,800、已购未填实付、200 元挂架赠送、5,999 全款超支结余 -700），以及重复付款幂等、退款超额拒绝、待退提示、未知预算「估算不完整」提醒、套餐内物品不重复计费（`TestM2BudgetSelfBuyCasesFromDoc03` 通过）。
- [x] **UTF-8 CSV 导入与防公式注入导出**：支持导入前预览映射/行数/重复跳过/合计预算，按 `(project, sourceRowId)` 去重、空价格不补零、不覆盖已有付款；支持采购清单与账本流水 CSV 导出，自动转义 `=`/`+`/`-`/`@` 防止公式执行。
- [x] **五入口完整导航**：窄屏 `NavigationBar`、宽屏 `NavigationRail` 完整开放「首页 / 物品 / 记录 / 账本 / 我的」，首页展示可见预算余额摘要（无数据时不显示空统计卡片）及「随手拍 / 记一笔 / 加物品」快捷入口。
- [x] **新增接口权限矩阵**：非成员访问全部 M2 路由与原生集合（`items`、`candidates`、`quotes`、`handoffs`、`record_links`、`transactions`）均被拒绝（`TestM2CSVExportFormulaSanitizationAndNonMemberAccessControl` 通过）。
- [x] **自动化检查与构建全绿**：
  - 服务端：`gofmt -w .`、`go vet ./...`、`go test -v -race ./...`（7 组完整集成测试全通过，零竞态）、`go build -o renojot-server .` 通过。
  - 客户端：`dart format lib test`、`flutter analyze`（0 issues）、`flutter test`（7/7 通过）、`flutter build web` 构建通过。

## 启动与测试命令

```bash
# 1. 启动服务端（本地隔离目录）
cd server
go run . serve --http=127.0.0.1:8090 --dir=./renojot-data

# 2. 启动 Flutter Web 客户端
cd client
flutter run -d chrome --dart-define=API_BASE_URL=http://127.0.0.1:8090

# 3. 服务端全量检查与测试
cd server && gofmt -w . && go vet ./... && go test -v -race ./...

# 4. 客户端全量检查、测试与 Web 构建
cd client && dart format lib test && flutter analyze && flutter test && flutter build web --dart-define=API_BASE_URL=http://127.0.0.1:8090
```

## 未验证平台与已知缺口

- **Android（APK 构建与真机/模拟器运行）**：未验证。本机缺少 Android SDK `cmdline-tools`，需安装后补跑 `flutter build apk` 与手机拍照/同步实测。
- **iOS / macOS 原生构建**：未验证。本机缺少完整 Xcode 与 CocoaPods。
- **Windows / Linux**：未验证（按计划留在 M4 单独验证）。

## 关键技术决定

1. **三态可空整数存储**：针对金额（未知 `null` vs 免费 `0`）与毫米尺寸（未知 `null`），数据库以规范整数字符串列存储并在 Go API 层严格以 JSON `*int64` 传输，避免 PocketBase `NumberField` 将未填值静默归零导致虚假节省或错误净空结论。
2. **账本单一写入真相**：首页、物品页与账本页的「记一笔」统一调用 `POST /api/renovation/v1/projects/{id}/transactions`，配合 `clientOpId` 唯一索引确保任何一笔付款仅入账一次；「全款付清」在单事务内原子更新物品并写入一笔幂等实付。
3. **交底卡隐私隔离**：服务端生成交底快照时显式白名单构造字段，从数据源头隔离价格、预算、报价、住址与订单信息。
4. **简体中文字体一致性**：全平台 `ThemeData` 显式配置简体中文字体回退（`PingFang SC` / `Hiragino Sans GB` / `Microsoft YaHei` / `Noto Sans CJK SC` / `Noto Sans SC`）与 `zh-Hans-CN` Locale；Web 端设置 `<html lang="zh-CN">` 并在英文系统环境下将语言偏好提示为 `zh-CN`，防止 Flutter Web CanvasKit 在 `en-CN`/`en-US` 系统下混用日文/繁体字形。

## 下一条任务

- 安装 Android `cmdline-tools` 后补跑 Android 真机/模拟器验收；
- 确认 M2 验收满意后，按 `docs/04-plan.md` 进入 **M3（施工验收、整改复验、合同分期变更与外部协作者）**。
