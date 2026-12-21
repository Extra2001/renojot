# 当前进度

## 当前阶段

- **已完成**：**M0（最小可运行工程）、M1（两个人记录同一件事）、M2（第一版采购与记账）与 M3（施工验收、整改复验、合同分期变更与外部协作者/访客权限隔离）**，已补充 MIT 开源许可证并发布至公开仓库 `Extra2001/renojot`。未提前实现 M4（离线持久队列、XLSX 与上线运维）模块。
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
- [x] 单仓工程结构、可复现迁移（`1766300001`、`1766300002`、`1766300003`）、重启持久化、MIT `LICENSE`、隐私与样例隔离（仓库仅保留合成样例 `fixtures/purchases.example.csv`）。
- [x] 双账号注册登录、项目创建与切换、24 小时单次可撤销邀请码、8 并发互斥接受邀请、随手拍（仅图/仅字均可保存）、多图受保护原图/缩略图、断网暂存与 `clientOpId` 幂等重发、乐观并发冲突处理。
- [x] 非成员全方位隔离与移除成员撤权（旧账号、旧文件链接原图/缩略图、已开 SSE 订阅均立即失效）。
- [x] 面向普通业主的官方 MD3 界面：简体中文、跟随系统深浅色与大字号、不展示服务器地址/SSE/同步状态等技术细节。

### M2 第一版采购与记账（已完成并持续回归通过）
- [x] **物品与候选比选**：支持仅填名称建需求，独立维护来源/进度/计划、按房间筛选、宽屏双栏详情、候选横向对比、独立报价记录与乐观并发冲突（`409 revision_conflict`）。
- [x] **毫米尺寸核对与安装交底卡**：统一 mm，未知值保留 `null`，带版本历史的交底快照严格隐藏价格/预算/报价/住址，更换型号或变更尺寸后自动标记旧交底卡「需重新确认」。
- [x] **人民币整数分账本与全部自购必测案例**：全程整数分零浮点，通过 `docs/03-money.md` 全部自购场景与 UTF-8 CSV 导入（预览去重、空价格不补零）及防公式注入导出。

### M3 施工验收、合同变更与外部协作（已完成并验收通过）
- [x] **可复现迁移与家庭权限加固**：新增 `server/migrations/1766300003_m3_site_contracts_roles.go`，在 `project_members` 新增单字段 `familyUser` 规避 PocketBase 多行反向关联跨行误匹配；新增 `contracts`、`changes`、`stages`、`tasks`、`inspections`、`issues`，`records` 新增 `wallLabel`，`transactions` 新增 `contract` 关联。
- [x] **施工阶段模板与前置待办**：支持一键加载常用 8 阶段（可增删改状态或跳过）、新增与勾选待办、首页优先展示当前节点最优先 4 条待办；更改物品选定型号时服务端自动重开相关已完成前置待办。
- [x] **房间 / 墙面 / 阶段组合检索与验收复验留档**：支持按房间 + 墙面 + 阶段 + 关键词快速查回封槽前原图（如「主卧 → 北墙 → 水电」）；节点验收分次记录不覆盖原记录；整改单独立保存整改前与整改后双批照片，完整记录处理轨迹，支持工长提交整改反馈、家庭成员复验通过/退回重改/带遗留项交付；支持导出按角色过滤的阶段施工报告 CSV。
- [x] **装修合同分期付款与变更单审批**：账本新增合同与变更单管理，支持基础价、内含软装额度（包内不重复计费）、关联合同分期付款与增/减项变更单幂等审批（每笔批准变更只计入一次），通过全屋预算案例（`156,000 + 7,000 + 43,458 = 206,458`，上限 `215,000` 结余 `8,542`）。
- [x] **四角色权限矩阵与外部协作者/访客隔离**：
  - 所有者可邀/管理全部角色；家庭管理员仅可邀/管理外部协作者与访客；
  - 外部协作者（工长/设计师）与访客在客户端导航与路由自动隐藏「物品」「账本」与预算入口，服务端 API、原生集合规则、受保护附件下载、阶段报告导出及实时 SSE 推送全链路隔离家庭私密记录与价格数据；
  - 外部协作者仅可发共享记录、编辑本人记录及反馈指派给自己的整改项；访客严格只读。
- [x] **自动化检查、构建与端到端实测全绿**：
  - 服务端：`gofmt -w .`、`go vet ./...`、`go test -race ./...`（10 组完整集成测试全通过，零竞态）、`go build -o renojot-server .` 通过。
  - 客户端：`dart format lib test`、`flutter analyze`（0 issues）、`flutter test`（9/9 通过）、`flutter build web` 构建通过。
  - 浏览器端到端实测（Chrome 1280×800）：完整跑通业主注册建项、加载 8 阶段、新建共享待办与首页联动、预算上限 `215,000` + 合同 `156,000` + 变更单 `+7,000` 批准后实时联动 `163,000` / 结余 `52,000`、连续随手拍草稿不残留、`主卧 + 北墙 + 水电` 组合筛选，以及邀请工长后验证无物品/账本入口、无预算数据、无家庭私密记录与零控制台报错。

## 启动与测试命令

```bash
# 1. 启动服务端（本地隔离目录）
cd server
go run . serve --http=127.0.0.1:8090 --dir=./renojot-data

# 2. 启动 Flutter Web 客户端
cd client
flutter run -d chrome --dart-define=API_BASE_URL=http://127.0.0.1:8090

# 3. 服务端全量检查与测试
cd server && gofmt -w . && go vet ./... && go test -race ./...

# 4. 客户端全量检查、测试与 Web 构建
cd client && dart format lib test && flutter analyze && flutter test && flutter build web --dart-define=API_BASE_URL=http://127.0.0.1:8090
```

## 未验证平台与已知缺口

- **Android（APK 构建与真机/模拟器运行）**：未验证。本机缺少 Android SDK `cmdline-tools`，需安装后补跑 `flutter build apk` 与手机拍照/同步实测。
- **iOS / macOS 原生构建**：未验证。本机缺少完整 Xcode 与 CocoaPods。
- **Windows / Linux**：未验证（按计划留在 M4 单独验证）。
- **沙盒 Web 字体观察**：离线/受限沙盒浏览器无本地中文字体时，Web CanvasKit 动态拉取 Google Fonts 子集偶见个别字形回退延迟，真机系统字体（PingFang SC / Microsoft YaHei / Noto Sans CJK SC）不受影响。

## 关键技术决定

1. **三态可空整数存储**：针对金额（未知 `null` vs 免费 `0`）与毫米尺寸（未知 `null`），数据库以规范整数字符串列存储并在 Go API 层严格以 JSON `*int64` 传输，避免 PocketBase `NumberField` 将未填值静默归零。
2. **家庭专属规则单字段索引（`project_members.familyUser`）**：PocketBase 集合规则对多行反向关联的复合条件可能跨行误匹配；通过 `familyUser` 单字段仅对 `owner`/`family_admin` 写入 `userId`，确保原生集合规则、SSE 与文件下载在底层零绕过。
3. **账本单一写入真相**：首页、物品页、合同卡与账本页的「记一笔」统一调用 `POST /api/renovation/v1/projects/{id}/transactions`，配合 `clientOpId` 唯一索引确保任何一笔付款仅入账一次；变更单审批在事务内保证幂等且只计入合同总价一次。
4. **交底卡与外部协作隐私隔离**：交底快照与阶段报告 CSV 均由服务端按角色显式白名单构造，从源头隔离价格、预算、报价、住址与家庭私密记录。
5. **简体中文字体一致性**：全平台 `ThemeData` 显式配置简体中文字体回退（`PingFang SC` / `Hiragino Sans GB` / `Microsoft YaHei` / `Noto Sans CJK SC` / `Noto Sans SC`）与 `zh-Hans-CN` Locale。

## 下一条任务

- 安装 Android `cmdline-tools` 后补跑 Android 真机/模拟器验收；
- 确认 M3 验收满意后，按 `docs/04-plan.md` 进入 **M4（离线持久队列、备份恢复、XLSX 导出、跨端补齐与公网部署验收）**。
