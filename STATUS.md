# 当前进度

## 当前阶段

- **当前版本**：客户端 `v1.4.2`（生产已部署）、服务端 `0.10.0-m10`（生产已部署）；CLI `v0.2.0` 已发布；默认项目配额保持不变。

## v1.4.2 发布与 Web 静态资源优化（2026-12-26）

- **变动**：新增 [server/internal/app/web.go](server/internal/app/web.go) 自定义静态处理器，替代 `apis.Static`：优先返回预压缩 `.gz` 文件（正确解析 `Accept-Encoding` 的 gzip/`*` 与 `q=0`），回退原始文件；响应统一设置 `Cache-Control: no-cache`、`Vary: Accept-Encoding`、`ETag`（压缩变体带 `-gz` 后缀）并保留 `Last-Modified` / 304 条件请求；隐藏点文件与直接 `.gz` 访问。`server/internal/app/bootstrap.go` 挂载处理器并绑定 `apis.SkipSuccessActivityLog()`。[server/Dockerfile](server/Dockerfile) 的 `with-web` 阶段在镜像内剔除 `canvaskit/webparagraph`、`skwasm*`、`wimp*`、`*.symbols`、`flutter.js.map`，并对 >1KB 的 `.js`/`.wasm`/`.html`/`.json`/`.frag`/`.ttf`/`NOTICES` 预生成 `gzip -9 -n` 文件。新增 [server/web_static_test.go](server/web_static_test.go) 覆盖压缩协商、q=0/通配符、ETag 304、嵌套路径、点文件/直接 `.gz`/缺失文件 404。
- **版本与提交**：客户端升至 `1.4.2+7`、服务端升至 `0.10.0-m10`；提交 `0dc5587`（静态资源压缩与缓存）与 `42dcae1`（版本升级）已推送 `main`，标签 `v1.4.2` 指向 `42dcae1`。
- **验证**：服务端 `gofmt -l .`（无输出）、`go vet ./...`、`go test -count=1 ./...` 全通过；客户端 `flutter analyze`（无问题）、`flutter test`（33 项全通过）。生产部署后 `/api/renovation/v1/health` 返回 `0.10.0-m10`，`/version.json` 返回 `1.4.2` / build `7`；`main.dart.js` 带 `Accept-Encoding: gzip` 传输 1,241,070 字节（原 4,506,139），`canvaskit/chromium/canvaskit.wasm` 传输 2,075,260 字节（原 5,463,539），响应头含 `Content-Encoding: gzip`、`Cache-Control: no-cache`、`ETag`、`Vary: Accept-Encoding`，`If-None-Match` 返回 304 且 0 字节，gzip 解码后与原始 `main.dart.js` SHA-256 一致，`/canvaskit/skwasm.wasm` 返回 404；内置浏览器访问生产站点进入 `#/auth`，资源加载 `main.dart.js` 1212KB、wasm 2027KB、bootstrap 6KB、Roboto 89KB（首屏约 3.4MB，优化前约 10MB），控制台无报错。
- **生产部署**：镜像 `registry.cn-beijing.aliyuncs.com/extra2001/renojot:42dcae11ff41b28ee95de9c40a3f45f49a6f28b4`，部署前备份 `/home/ilab-deploy-backups/20261226T081239Z-607227-predeploy`，健康检查与网关重载完成。
- **发布产物**：`RenoJot-v1.4.2-android.apk` 通用签名包 67.5MB（`versionName=1.4.2`、`versionCode=7`、ABI `arm64-v8a / armeabi-v7a / x86_64`、签名 `CN=RenoJot Android Release`，SHA-256 `757444aa6d4810fe7a91be3c0c538813be91c52cc4dbcad3e81a506341924874`）；`RenoJot-v1.4.2-web.zip` 6.3MB / 27 个文件（SHA-256 `afa12675f108f144a8fe987cc3c1ebbf700e32a869a4baed7e6861082b596596`）；`SHA256SUMS.txt` 校验通过。GitHub Release https://github.com/Extra2001/renojot/releases/tag/v1.4.2 已发布为 Latest。
- **风险与未完成项**：gzip 响应未带 `Content-Length`（Go `ServeContent` 在设置 `Content-Encoding` 时跳过，使用 chunked 传输，浏览器加载正常）；静态资源使用 `Cache-Control: no-cache` 每次重新验证（命中 ETag 返回 304），尚未启用内容哈希永久缓存；仅启用 gzip，未引入 brotli；APK 未真机复测；中文字体仍按需从 `fonts.gstatic.com` 拉取分片。

## v1.4.1 发布（2026-12-26）

- **版本与提交**：客户端升至 `1.4.1+6`，服务端保持 `0.9.0-m9`；提交 `0e01bdb`（瘦身打包脚本与文档）与 `07147a5`（版本升级）已推送 `main`，标签 `v1.4.1` 指向 `07147a5`。
- **生产部署**：经 iLab 部署脚本生成并推送镜像 `registry.cn-beijing.aliyuncs.com/extra2001/renojot:07147a5894e058ea712d5c18c707be7d751f57ad`，部署前备份 `/home/ilab-deploy-backups/20261226T080312Z-599932-predeploy`；健康检查与网关重载完成。上线后 `/api/renovation/v1/health` 返回 `0.9.0-m9`，`/version.json` 返回 `1.4.1` / build `6`，根路径与 `/main.dart.js` 均返回 200。
- **发布产物**：`RenoJot-v1.4.1-android.apk` 通用签名包 67.5MB（`versionName=1.4.1`、`versionCode=6`、ABI `arm64-v8a / armeabi-v7a / x86_64`、签名 `CN=RenoJot Android Release`，SHA-256 `a808d793bcef29ace320a93d10520e0d3113f490e9cb1f782b7ad94f8e7f380a`）；`RenoJot-v1.4.1-web.zip` 瘦身后 6.3MB / 27 个文件（SHA-256 `ed0d16b29431c2bb2c5353ede6ed81f4f9670deac607954392a37d954909c02d`），内含 `version.json` `1.4.1`/`6` 且接口指向生产地址；`SHA256SUMS.txt` 经 `shasum -a 256 -c` 校验通过。GitHub Release https://github.com/Extra2001/renojot/releases/tag/v1.4.1 已发布为 Latest，CLI Release 保持独立非 Latest。
- **风险与未完成项**：部署脚本仍将完整 Web 构建目录（44.33MB，含未剔除的引擎变体与符号）打入生产镜像；线上静态资源仍未启用 gzip/brotli 与缓存头，首屏传输仍约 10MB（`main.dart.js` 4.5MB 与 `chromium/canvaskit.wasm` 5.46MB 均未压缩）；本次 Web 瘦身仅作用于 GitHub Release 的 zip，线上访客下载量需后续压缩优化后才下降；APK 未做真机安装复测；中文字体仍在运行时从 `fonts.gstatic.com` 按需拉取分片。

## Web 发布包瘦身（2026-12-26）

- **变动**：新增 [client/scripts/build-web-release.sh](client/scripts/build-web-release.sh)，固定 `flutter build web --release --no-web-resources-cdn --dart-define=API_BASE_URL=<url>` 并输出到临时目录，按 `flutter_bootstrap.js` 的 `_flutter.buildConfig` 判断构建目标；当前仅 dart2js/canvaskit 时剔除运行时不会加载的 `canvaskit/skwasm*`、`wimp*`、`webparagraph/`、全部 `*.symbols` 与 `flutter.js.map`，校验运行必需文件后生成确定性 zip 并刷新 `SHA256SUMS.txt`（保留同目录已有 APK 条目）。README 增加 Web 发布包构建说明。未改动现有 `client/build/release/v1.4.0/RenoJot-v1.4.0-web.zip`（GitHub Release 已发布版本保持原哈希）。
- **验证**：`sh -n` 通过；以 `https://renojot.lab.buaaer.top` 构建到临时目录，zip 由 14.65MB 降至 6.3MB（55 个文件 → 27 个文件，解压 44.3MB → 19.2MB），`version.json` 为 `1.4.0`/`5`，`useLocalCanvasKit: true`；解压后用本地静态服务在浏览器加载，标题与 `#/auth` 路由正常，仅请求 `canvaskit/chromium/canvaskit.{js,wasm}` 与 `main.dart.js` 等必需文件，控制台零报错、无 404。
- **风险与未完成项**：线上静态资源仍未启用 gzip/brotli 与缓存头，首屏传输未变（后续可做预压缩/nginx 配置）；Web 端字体仍按 Flutter 默认在运行时从 `fonts.gstatic.com` 拉取 Noto Sans SC 分片，国内网络环境需关注可达性；新 zip 未重新发布与上传，生产镜像未重建。
- **下一步**：为静态资源增加预压缩与缓存头；如需彻底去掉运行时字体外链，再评估本地托管 Noto 分片或内嵌中文字体子集。

## Agent 工作区配置（2026-12-26）

- **项目级 Skill 与工作区规则**：新增 [.qoder/skills/renojot-cli/SKILL.md](.qoder/skills/renojot-cli/SKILL.md)，并更新 [AGENTS.md](AGENTS.md) 与 [README.md](README.md) 说明“通过 CLI 操作用户真实项目”与“修改仓库代码”的边界。Agent 打开本仓库工作区后会先读取通用 Skill，检查 `auth whoami` 与 `context show`；未登录时请用户在本地终端输入密码一次，只有一个项目或明确匹配时自动 `context use`，随后直接操作；删除/冲正/审批等仍需真实终端人工确认。
- **本机安装与验证**：从 `cli/build/release/cli-v0.2.0/RenoJot-CLI-v0.2.0-darwin-arm64.tar.gz` 安装 `renojot` v0.2.0 到 `~/.local/bin/renojot`（已在 PATH）；`renojot health` 返回生产 `0.9.0-m9`，`renojot schema --compact` 正常输出 14 个命令组，未登录 `auth whoami` 返回 `not_logged_in` 且不发送请求。登录令牌与默认项目继续只保存在仓库外 `0600` 配置，未写入仓库。
- **未完成/风险**：尚未登录生产账号，因此未设置默认项目，也未在真实项目数据上执行任何写操作；需用户在本机终端一次性执行 `renojot --server https://renojot.lab.buaaer.top auth login <邮箱>`，之后 Agent 可自动列出并选中项目。TTY 人工确认与 CLI 本地权限边界仍按 CLI v0.2.0 约束执行。

## v1.4.0 发布（2026-12-26）

- **更新内容**：验收与整改列表改为紧凑可点击卡片，新增 [inspection_detail_page.dart](client/lib/features/site/inspection_detail_page.dart) 与 [issue_detail_page.dart](client/lib/features/site/issue_detail_page.dart) 展示完整字段、关联现场记录并支持编辑/删除；施工阶段详情页重构添加菜单与汇总，修复未关联记录时的空白留证框；服务端 [site/routes.go](server/internal/site/routes.go) 新增验收/整改编辑接口，[items/routes.go](server/internal/items/routes.go) 增加物品 `clientOpId` 幂等键与候选调研字段，对应迁移 [1766300008_m9_candidate_info_idempotency.go](server/migrations/1766300008_m9_candidate_info_idempotency.go) 已随服务端上线执行。
- **发布前验证**：`dart format --output=none --set-exit-if-changed lib test`（0 改动）、`flutter analyze --no-pub`（无问题）、`flutter test --no-pub`（33 项全通过）、`gofmt -l .`（无输出）、`go vet ./...`、`go test -count=1 ./...`（服务端全通过）；部署脚本再次执行 Go 测试、Flutter analyze/测试与 Web 构建全部通过。
- **生产部署**：版本提交 `4f8c1fc` 单独升级客户端至 `1.4.0+5` 并推送；使用提交 `4f8c1fc7b89bbc979aac26d8571880302da112d4` 构建并推送镜像 `registry.cn-beijing.aliyuncs.com/extra2001/renojot:4f8c1fc7b89bbc979aac26d8571880302da112d4`，部署前备份位于 `/home/ilab-deploy-backups/20261226T053751Z-509765-predeploy`；健康检查与网关重载完成。上线后 `https://renojot.lab.buaaer.top/api/renovation/v1/health` 返回 `{"status":"ok","service":"renojot-server","version":"0.9.0-m9"}`，`/version.json` 返回 `1.4.0` / build `5`，站点根路径与 `/main.dart.js` 均返回 200。
- **Android 产物**：`flutter build apk --release --dart-define=API_BASE_URL=https://renojot.lab.buaaer.top` 生成通用签名包（67.5MB）；`apksigner verify --print-certs` 通过，签名证书 `CN=RenoJot Android Release`；`aapt2 dump badging` 确认 `com.extra2001.renojot`、`versionName=1.4.0`、`versionCode=5`、ABI `arm64-v8a / armeabi-v7a / x86_64`；SHA-256 `ba3ad2f76080aab5527fb0db922c855cb47dd6b44f2ed664d2cfa245ff9da377`。
- **Web 产物与 GitHub Release**：使用独立临时输出目录构建 Web（未覆盖本地开发产物），压缩包根目录包含 `index.html`、`main.dart.js`、`version.json`，已确认接口地址为生产地址；SHA-256 `7cf9af06bf6041d165e1a570ec648b75a31889bc8a3229980b1a8ffaca6b7b09`。已在代码提交 `4f8c1fc` 打标签 `v1.4.0` 并发布 https://github.com/Extra2001/renojot/releases/tag/v1.4.0 （标题「新家记 · RenoJot v1.4.0」，Latest），包含 `RenoJot-v1.4.0-android.apk`、`RenoJot-v1.4.0-web.zip` 与 `SHA256SUMS.txt`；CLI Release `cli-v0.2.0` 保持独立、非 Latest。
- **CI 修复（2026-12-26）**：`RenoJot checks` 的 `cli` 任务 `Isolated server E2E` 在干净检出环境因 `build/e2e-metrics.json` 父目录不存在失败；已在 [cli/scripts/e2e.py](cli/scripts/e2e.py) 写入指标前自动创建父目录，提交 `a593b5d` 后 `main` 的 `server`、`client`、`cli` 三项检查全部通过。修复前提交上的历史失败记录保留。
- **风险与未完成项**：本次服务端迁移由容器启动自动执行，部署前备份已生成但未针对本次迁移单独做生产恢复演练；线上仅完成健康检查、版本与静态资源核验，未在生产数据上执行破坏性流程；APK 未在真机安装复测；本地开发 Web 产物仍为旧版本，需按需重新构建。

## CLI 工具 v0.2.0 — Agent 适配与安全加固（2026-12-26）

- **权限收敛与人工确认**：移除全局 `--yes` 及所有非交互绕过；删除/删除附件/物品/候选/报价/关联/流水/合同/阶段/待办/验收/整改、流水冲正与退款到账、合同作废与变更审批/作废、整改复验/带瑕疵交付等操作必须在真实 TTY 由人工输入确认短语（`DELETE`/`SETTLE`/`REVERSE`/`VOID`/`APPROVE`/`REJECT`/`VERIFY`/`ACCEPT`）；确认前只读查询并展示目标与影响范围；管道/stdin 重定向/环境变量/配置无法确认，非交互返回 `confirmation_required`（退出码 2）；`--dry-run` 仅预览且零请求。实现位于 [confirm.go](cli/internal/core/confirm.go)、各命令包（如 [records.go](cli/internal/cmd/records/records.go)、[finance](cli/internal/cmd/finance)、[site/helpers.go](cli/internal/cmd/site/helpers.go)）。
- **移除高风险入口**：CLI 命令树彻底删除 `auth delete-account`、`projects delete`、`projects transfer`、`projects remove-member`、`projects invite`、`projects revoke-invitation`、`projects accept-invitation`（无隐藏别名）；保留注册/登录/登出/找回密码与只读邀请列表/预览。[API_COVERAGE.md](cli/API_COVERAGE.md) 已标注 7 个不提供入口的服务端接口。
- **P0 令牌与服务器绑定**：配置升级为 v2 多服务器 profile（规范化服务器地址为键，令牌/身份/默认项目按服务器隔离），旧配置自动迁移；`--server`/`RENOJOT_URL` 切换服务器时不会发送其他服务器已保存令牌（返回 `not_logged_in`，零请求）；配置文件权限过宽（组/其他可读写）拒绝读取；网络错误中的 `?token=` 与 dry-run 密码/令牌均脱敏；测试覆盖切换服务器、配置权限、迁移与脱敏。
- **低 Token 发现与查询**：新增 `renojot schema [group|command...]`（从 Cobra 定义生成渐进式 Schema：摘要/描述、参数类型、必填、枚举、默认值、单位 cents/mm、权限级别、确认短语与示例）；新增 `renojot context use|show|clear <project-id>`（按服务器保存默认项目，业务命令可省略第一个 `<project-id>`，显式参数优先）；新增全局 `--fields` 点路径字段过滤（保留默认 JSON 兼容）。独立 Agent Skill 见 [skills/renojot-cli/SKILL.md](skills/renojot-cli/SKILL.md)，不堆砌全部命令文档。
- **可靠性**：写请求在网络错误/超时后不自动重试，仅在 401 刷新成功后重试一次（新增网络中断/超时/401 测试）；新增采购物品 `clientOpId` 幂等键（服务端字段+唯一索引+CLI `--client-op-id`）；审计并记录创建幂等与编辑并发矩阵；`files download` 临时文件原子写入、失败不留半成品；多步流程恢复建议写入 Agent Skill 与审计文档。完整审计及服务端 Agent 受限令牌方案（未实施，需独立评审）见 [cli/SECURITY_AUDIT.md](cli/SECURITY_AUDIT.md)。
- **产品调研数据模型（最小服务端扩展）**：复用现有品牌/型号/规格/链接/优缺点/9 项毫米尺寸/安装说明/净空与报价来源日期字段；新增迁移 [1766300008_m9_candidate_info_idempotency.go](server/migrations/1766300008_m9_candidate_info_idempotency.go) 为候选型号增加 `infoSource`、`infoQueriedAt`、`infoVerified`（默认 false），CLI 增加 `--info-source`、`--info-queried-at`、`--info-verified`，DTO/物品详情返回；未核实信息默认 false，由 Skill 约束不得作为确定事实。服务端版本升至 `0.9.0-m9`；新增 [server/m9_test.go](server/m9_test.go)。
- **持久化 E2E 与 CI**：新增 [cli/scripts/e2e.py](cli/scripts/e2e.py)（自动构建 CLI/服务端，在空闲端口与临时数据目录启动隔离服务端，覆盖认证/上下文/Schema、产品选型、采购录入、合同查询、财务录入、施工进度、导出、非交互拒绝、`--yes`/管道/环境变量/配置篡改绕过、PTY 人工确认与错误短语取消、幂等重复创建、P0 切服务器与密钥泄漏检查），已接入 [.github/workflows/checks.yml](.github/workflows/checks.yml) `cli` 任务与 [.github/workflows/cli-release.yml](.github/workflows/cli-release.yml) 发布前检查。
- **测试证据**：CLI `gofmt -l .` 无输出、`go vet ./...` 通过、`go test -count=1 ./...` 全部通过（11 个测试文件、114 个顶层测试）、`go test -race -count=1 ./...` 全部通过；服务端 `gofmt -l .` 无输出、`go vet ./...` 通过、`go test -count=1 ./...` 全部通过。真实隔离 E2E 通过 172 项检查、77 条 CLI 命令：总 stdout 71,735 字节、stderr 4,600 字节、总耗时约 5.30s（平均 68.82ms/命令）；Schema 输出 root 4,825B / 组 1,908B / 单命令 3,183B；列表查询 pretty 1,684B / compact 1,246B / `--fields` 56B。本轮未修改 Flutter `client/`，未运行 Flutter 平台构建（仅构建 5 个 CLI 目标）。
- **发布构建验证与发布**：[build-release.sh](cli/scripts/build-release.sh) 默认与本地构建 `v0.2.0` 输出 5 个平台包（各含 `renojot`/`renojot.exe`、`README.md`、`API_COVERAGE.md`、`SECURITY_AUDIT.md`、`SKILL.md`、`LICENSE`）与 `SHA256SUMS.txt`；`shasum -a 256 -c` 全部 OK，文件格式核验为 Mach-O x86_64/arm64、静态 ELF x86-64/aarch64、PE32+ x86-64，darwin/arm64 实跑 `--version` 输出 `0.2.0` 且 `schema --compact` 正常输出。已提交 `29beced` 并打标签 `cli-v0.2.0` 推送；工作流 `RenoJot CLI release`（run `51903248104`）约 1m50s 成功发布 GitHub Release https://github.com/Extra2001/renojot/releases/tag/cli-v0.2.0 （标题「新家记 · RenoJot CLI v0.2.0」，`--latest=false`，当时应用 `v1.3.0` 为 Latest，现应用 `v1.4.0` 为 Latest），包含 5 个平台包与 `SHA256SUMS.txt`；已下载 `RenoJot-CLI-v0.2.0-darwin-arm64.tar.gz` 与 `SHA256SUMS.txt`，校验通过、解压运行 `--version` 输出 `0.2.0` 且 `schema --compact` 正常；CI 内包含持久化隔离服务端 E2E。服务端 `0.9.0-m9` 已在 v1.4.0 部署到生产。
- **风险与未完成项**：TTY 确认不能防御可控制终端的 Agent，服务端 Agent 受限令牌与独立审批仅完成方案设计未实施；流水/合同/阶段/待办/验收/整改等编辑接口仍为最后写入生效（审计中提出 `expectedUpdatedAt` 方案，未实施）；服务端 `0.9.0-m9` 已在 v1.4.0 部署到生产，本次迁移未单独做生产恢复演练；CLI 仅 macOS arm64 实跑，其他平台仅交叉编译+格式校验，Windows 交互式终端确认未实测；发布工作流仍使用 `actions/checkout@v4`/`setup-go@v5`（Node 20 弃用注解）。

## CLI 工具 v0.1.0（2026-12-26）

- **新增独立 Go CLI 模块**：`cli/`（`github.com/Extra2001/renojot/cli`，Go `1.27.0`，仅依赖 `spf13/cobra v1.10.2` 与 `golang.org/x/term v0.49.0`），通过现有 HTTP API 操作，不修改服务端进程、数据库或依赖。入口 [cli/main.go](cli/main.go)，核心 [cli/internal/core](cli/internal/core) 提供配置（`0600` 原子写入）、`--server`/`--token`/`--config` 与环境变量解析、PocketBase 登录、401 自动 `auth-refresh` 并重试一次（仅配置来源令牌写回配置）、JSON 请求/错误映射（保留大整数）、multipart 流式上传、流式下载（临时文件原子重命名）、`--dry-run`（敏感字段脱敏、不发请求）、`--yes` 确认拦截、统一 JSON 输出与退出码（0/1/2）。
- **85 个接口逐项映射为 85 个叶子命令**：`auth`（登录/登出/校验/注册/找回密码/注销）、`health`、`projects`（项目、成员、邀请、转让、配额、日志、删除）、`records`（含照片/PDF 上传、追加/删除附件）、`items`（候选型号/报价/交底/记录关联/CSV 导入）、`budget`、`transactions`（幂等创建、更新、删除、到账、冲正）、`contracts`（合同与变更单全流程）、`stages`/`tasks`/`inspections`/`issues`、`export`（xlsx、archive、items/transactions/stage-report CSV）、`files`（文件令牌与受保护附件下载）。每条命令均有中文 `--help` 说明与示例；不可逆操作（删除、冲正、作废、审批、转让、撤销邀请、结算、注销）需 `--yes`，`projects delete` 另需 `--confirm-name`。接口对照清单见 [cli/API_COVERAGE.md](cli/API_COVERAGE.md)，安装/登录/Agent 使用说明见 [cli/README.md](cli/README.md)。SSE `/api/realtime` 未纳入 CLI（按 REST 轮询）。
- **文档与仓库配置**：根 [README.md](README.md) 增加 `cli/` 目录与文档索引；[.gitignore](.gitignore) 忽略 `cli/renojot`、`cli/bin/` 与 `cli/build/`；[.github/workflows/checks.yml](.github/workflows/checks.yml) 的 `cli` 任务新增发布脚本构建验证，并新增 [.github/workflows/cli-release.yml](.github/workflows/cli-release.yml) 在 `cli-v*` 标签时构建并发布 CLI Release（`--latest=false`）。
- **测试与验证**：CLI 目录运行 `gofmt -l .`（无输出）、`go vet ./...`、`go test -count=1 ./...`（9 个测试包、81 个顶层测试全部通过）、`go test -race ./...`（全部通过）、`go build`（通过）。另用隔离临时服务端二进制（`127.0.0.1:18090`、临时数据目录、提高测试限流）跑通真实 E2E 59 组检查：认证/令牌脱敏/刷新、项目成员与邀请/转让/移除、访客 403 与移除后 404 拒绝、记录 JSON 与 multipart/幂等/修订号、物品/候选尺寸清空/报价/交底/关联/CSV 导入（文件与标准输入）、预算、合同与变更单、流水幂等/退款到账与冲正/删除被退款或合同引用拦截（409）、施工阶段/待办/验收/整改全流转、五类导出落盘与 ZIP 结构、附件令牌下载字节一致、账号注销与登出；临时服务端与数据目录在验证后清理。本次未修改 `server/` 与 `client/`（工作区中其他并行改动未触碰）。
- **发布二进制**：新增 [cli/scripts/build-release.sh](cli/scripts/build-release.sh)，固定 `CGO_ENABLED=0`、`-trimpath -buildvcs=false`，通过 `-ldflags -X github.com/Extra2001/renojot/cli/internal/core.Version=<版本>` 写入版本，生成 `darwin/amd64`、`darwin/arm64`、`linux/amd64`、`linux/arm64` 的 `.tar.gz` 与 `windows/amd64` 的 `.zip`（各含 `renojot`/`renojot.exe`、`README.md`、`API_COVERAGE.md`、`LICENSE`）及 `SHA256SUMS.txt`，输出到 `cli/build/release/cli-vX.Y.Z/`（已忽略）；密码隐藏输入改用 `golang.org/x/term`。本地构建 v0.1.0 共 5 个包并验证：`shasum -a 256 -c SHA256SUMS.txt` 全部 OK，归档内容与格式（Mach-O x86_64/arm64、静态 ELF x86-64/aarch64、PE32+ x86-64）校验通过，darwin/arm64 实跑 `--version` 输出 `0.1.0`，ldflags 注入 `9.9.9-test` 生效；`cli/README.md` 补充下载、校验、安装与 `cli-vX.Y.Z` 发布说明。
- **v0.1.0 发布**：提交 `94927be` 打标签 `cli-v0.1.0` 并推送 `main` 与标签；GitHub Release https://github.com/Extra2001/renojot/releases/tag/cli-v0.1.0 （标题「新家记 · RenoJot CLI v0.1.0」，`--latest=false`，应用 `v1.3.0` 仍为 Latest）由工作流 `RenoJot CLI release`（run `51900573171`）约 1m44s 成功发布，资产包含 5 个平台包与 `SHA256SUMS.txt`。已从该 Release 下载 `RenoJot-CLI-v0.1.0-darwin-arm64.tar.gz` 与 `SHA256SUMS.txt`，校验通过且解压运行 `renojot --version` 输出 `0.1.0`。
- 风险：CLI 仅在本机 macOS arm64 实跑；darwin/amd64、linux/amd64、linux/arm64、windows/amd64 仅交叉编译并校验格式与校验和，未在对应系统实机执行；Windows 交互式密码控制台行为未实测（非交互建议 `--password-stdin`/`RENOJOT_PASSWORD`）；令牌保存在 `0600` 配置文件而非系统钥匙串，5 天过期且服务端无吊销端点；`archive_busy`/磁盘满 507、`items update --record-full-payment`、整改 `accept_with_defect` 等组合由单元测试覆盖但未在真实服务端 E2E 触发；E2E 脚本为本次临时验证脚本，未纳入 CI；MCP 封装未提供；发布工作流有 Node.js 20 Actions 弃用注解（`actions/checkout@v4`、`actions/setup-go@v5`），不影响本次构建。

## 验收与整改详情、编辑与删除（2026-12-26）

- **修复空白留证框**：服务端 `loadSafeRecordSummary` 改为返回 `any`，未关联现场记录时序列化为 `null` 而非 `{}`，修复验收/整改列表与详情出现「验收留证 · ·」「整改前证据 · ·」空框的问题。客户端 `EvidenceRecordSummary.hasVisibleContent` 仅在有正文或附件时展示；共享组件 [site_evidence_preview.dart](client/lib/features/site/site_evidence_preview.dart) 统一使用「现场记录 / 整改前记录 / 整改后记录」标题，避免悬空分隔符，并可点击打开关联记录详情。
- **验收/整改列表重做**：[site_page.dart](client/lib/features/site/site_page.dart) 的验收与整改改为紧凑可点击卡片（标题、状态、元信息与说明摘要），移除列表内删除、转整改、提交反馈、复验等行内按钮及关联证据预览；整卡进入详情。阶段详情页中的验收与整改行同步支持点击进入详情。
- **详情页与编辑删除**：新增 [inspection_detail_page.dart](client/lib/features/site/inspection_detail_page.dart) 与 [issue_detail_page.dart](client/lib/features/site/issue_detail_page.dart)，展示完整字段、关联现场记录与操作，AppBar 提供编辑/删除入口；整改详情保留提交整改反馈、复验通过、退回重改、带遗留项交付与处理轨迹。 [site_form_pages.dart](client/lib/features/site/site_form_pages.dart) 的验收/整改表单支持新增与编辑共用，验收可改验收项、阶段、结论、位置、关联记录、说明，整改可改标题、描述、阶段、位置、负责人、期限、整改前记录并补充了阶段选择。
- **服务端接口**：[routes.go](server/internal/site/routes.go) 新增 `PATCH /projects/{id}/inspections/{inspectionId}`，整改编辑通过 `PATCH /projects/{id}/issues/{issueId}` 的 `action=edit` 支持；两者均仅家庭成员可编辑，校验项目边界、必填项、关联记录与可见范围，验收保留原记录人/时间/复验标记，整改保留状态与关联验收并追加「编辑整改」处理轨迹。
- **测试与验证**：新增 [site_edit_test.go](server/site_edit_test.go) 覆盖验收/整改编辑的允许与拒绝矩阵、跨项目隔离、字段更新、可选字段清空、私密记录校验、历史追加与空证据返回 `null`；[widget_test.dart](client/test/widget_test.dart) 新增 3 项测试覆盖紧凑列表、详情入口与操作、验收/整改编辑保存和删除返回。`dart format lib test`（0 改动）、`flutter analyze`（无问题）、`flutter test`（33 项全通过）、`flutter build web --release`、`gofmt -l .`（无输出）、`go test ./...`；本地 API 重启后 `/inspections` 与 `/issues` 空关联记录返回 `null`，内置浏览器 360px 已确认验收列表不再显示空留证框且详情页字段正常。
- **阶段详情页重设计（2026-12-26）**：[stage_detail_page.dart](client/lib/features/site/stage_detail_page.dart) 移除顶部换行的 3 个大胶囊按钮，改为 AppBar 右上角 `+` 添加菜单（新增待办 / 新增验收 / 新增整改）与各分区标题右侧紧凑 `+` 图标；多类信息时顶部展示一行极简汇总（如 `验收 1 · 待整改 1`），整改行补充房间/负责人/期限副标、语义色区分通过/待整改；点击验收与整改行分别进入 [inspection_detail_page.dart](client/lib/features/site/inspection_detail_page.dart) 与 [issue_detail_page.dart](client/lib/features/site/issue_detail_page.dart)。验证通过：`dart format`、`flutter analyze lib/features/site/`（0 问题）、`flutter test`（33/33）、`flutter build web --release`、`gofmt -l .`、`go test ./...`。
- 风险：验收与整改删除仍不可恢复；编辑无并发版本号；旧版客户端对 `{}` 证据仍有防御，但需升级服务端后才会真正消除空框内容。

## v1.3.0 发布（2026-12-26）

- GitHub Release `v1.3.0` 已发布：https://github.com/Extra2001/renojot/releases/tag/v1.3.0 ，包含 `RenoJot-v1.3.0-android.apk`（通用 APK，`versionName=1.3.0`、`versionCode=4`，正式签名证书 `CN=RenoJot Android Release`，ABI `arm64-v8a / armeabi-v7a / x86_64`，SHA-256 `16697745df610cfd50925772aa62d6221945d969b3d2a4463170fca188f8e497`，接口指向 `https://renojot.lab.buaaer.top`）、`RenoJot-v1.3.0-web.zip`（正式 Web 构建，接口指向生产地址，SHA-256 `5ace278e55a9349052bd7f9dd340922aab8652602ca4cadf80df6101885db08e`）和 `SHA256SUMS.txt`。
- 生产后端与 Web 使用提交 `91d9160` 构建镜像 `registry.cn-beijing.aliyuncs.com/extra2001/renojot:91d9160719a99dc0d2604302480eaf5250a38997` 并部署到 iLab；部署脚本完成 Go 模块校验/vet/测试、Flutter analyze/30 项测试与 Web 构建，部署前自动生成 MariaDB、运行时数据与生产 env 备份（`/home/ilab-deploy-backups/20261226T041300Z-456566-predeploy`）。上线后 `/api/renovation/v1/health` 返回版本 `0.8.0-m8`、状态 `ok`，`/version.json` 返回 `1.3.0` / build `4`，站点与 `/main.dart.js` 返回 200，线上脚本已包含「合同详情」「流水详情」「删除合同」等新前端内容。
- 发布前验证通过：`dart format lib test`（0 改动）、`flutter analyze`（无问题）、`flutter test`（30 项全通过）、`gofmt -l .`（无输出）、`go test ./...`；APK 通过 `apksigner` 校验正式签名、`aapt2` 校验包名、版本与通用 ABI，Web 压缩包根目录与生产接口地址复核通过。
- 版本：客户端升级至 `1.3.0+4`，服务端升级至 `0.8.0-m8`。

## 合同详情页与卡片精简（2026-12-26）

- **新增合同详情页**：[contract_detail_page.dart](client/lib/features/finance/contract_detail_page.dart) 作为 [finance_page.dart](client/lib/features/finance/finance_page.dart) 的 part，点击账本合同卡片或变更单入口进入「合同详情」。页面顶部为合同摘要（名称、状态、计入总价、付款进度），下方展示签约方、分类、基础价、内含软装额度、已批准变更差额、已付、待付、作废信息与备注；有效合同提供「记合同付款」「发起变更单」「作废合同」操作，AppBar 提供「编辑合同」「删除合同」图标入口，删除后返回账本；完整变更单列表及审批/拒绝/撤回/作废操作迁移到详情页，页面监听财务状态实时刷新。
- **合同卡片精简**：[contract_card.dart](client/lib/features/finance/contract_card.dart) 移除已作废合同的「由 XX 作废」及作废原因展示，卡片不再内嵌展开变更单，仅保留「变更单 N」入口行与右箭头；整卡可点击进入详情页，并移除卡片右上角三点操作菜单，所有操作统一收口到合同详情页。金额恢复贴齐卡片右侧；进度条包裹 `ExcludeSemantics`，避免读屏把合同卡片识别成进度条。
- **测试与验证**：更新 [widget_test.dart](client/test/widget_test.dart) 窄屏/宽屏、编辑删除与付款拦截用例改为进入合同详情页操作，新增「合同详情页展示完整合同信息与变更单入口」覆盖摘要、字段、操作按钮、变更单与窄屏无溢出。`dart format lib test`（0 改动）、`flutter analyze`（无问题）、`flutter test`（30 项全通过）、`flutter build web --release`；内置浏览器窄屏实测合同卡片不再显示作废操作人与三点菜单、金额居右，点击「整装合同」可进入合同详情并展示摘要、字段与三项操作，已作废合同详情展示作废信息与变更单入口。
- 风险：合同编辑仍沿用现有表单字段，分期计划暂未在详情页单独展示；删除合同仍不可恢复并一并移除变更单。

## 账本流水详情、编辑与删除（2026-12-26）

- **流水详情页**：新增 [transaction_detail_page.dart](client/lib/features/finance/transaction_detail_page.dart)，账本流水行与物品详情付款记录点击后进入「流水详情」，展示类型、状态、金额、完整日期时间、分类/付款类型/退款原因、关联物品/合同/原付款、物品成交价变化、记录人、备注及冲正信息；AppBar 提供编辑与删除图标入口，页内保留「标记已到账」「冲正流水/冲正退款」。页面监听财务状态刷新，编辑或删除后自动同步；删除支出前若存在退款记录（含已冲正）会弹窗阻止并提示先删除退款。冲正确认弹窗抽取到 [reversal_dialog.dart](client/lib/features/finance/reversal_dialog.dart)。
- **记账表单支持编辑**：[add_transaction_page.dart](client/lib/features/finance/add_transaction_page.dart) 支持新增与编辑共用，回填金额、收支类型、付款类型/退款原因、关联物品/合同/原付款、分类、备注及日期时间；编辑时可选修改交易时间（新增流程也提交实际时间），退款模式下切换原付款会自动同步归属；已冲正流水保留冲正状态且不可通过编辑恢复有效，冲正状态隐藏退款到账选择。日期时间解析与完整显示新增 [time_format.dart](client/lib/core/format/time_format.dart) 工具。
- **数据层与服务端**：[finance_repository.dart](client/lib/data/repositories/finance_repository.dart) 与 [finance_controller.dart](client/lib/features/finance/finance_controller.dart) 新增 `updateTransaction` / `deleteTransaction`，操作后同时刷新账本与物品状态；服务端新增 `PATCH /projects/{id}/transactions/{txId}` 与 `DELETE /projects/{id}/transactions/{txId}`（[transaction_edit.go](server/internal/finance/transaction_edit.go)），采用指针字段支持局部更新，校验成员关系与项目边界，预算随金额和归属重算。
- **记账约束**：仍要求成员权限；改归属/改类型或删除支出时若存在退款记录（含已冲正）返回 `transaction_has_refunds`；有效退款累计不得超过原付款（`refund_exceeds_original`），原支出金额不得低于有效退款合计（`expense_below_refunds`）；已冲正流水不能通过编辑变为有效（`reversed_status`），其他字段仍可编辑。降价退款编辑时先恢复旧成交价再应用新调价，若物品成交价已被手工改动返回 `price_changed` 且不改账本；改挂原付款且未显式传归属时自动同步物品/合同并迁移调价；删除已到账降价退款时仅在物品成交价仍等于下调后价格时恢复原价。编辑与删除分别写入 `update_transaction`、`delete_transaction` 操作日志。
- **测试**：新增 [transaction_edit_test.go](server/transaction_edit_test.go) 覆盖编辑/删除权限与项目隔离、家庭成员局部编辑、字段与预算同步、非法参数、退款累计与支出下限、归属与类型变更拦截、已冲正保护、降价退款编辑/待退切换/冲突、改挂原付款与删除恢复物品价、删除支出互斥与审计计数；[widget_test.dart](client/test/widget_test.dart) 新增两项测试覆盖流水详情展示、编辑回填与保存、删除确认、有退款支出删除拦截、退款详情与窄屏无溢出。
- **验证**：`dart format lib test`（0 改动）、`flutter analyze`（无问题）、`flutter test`（26 项全通过）、`gofmt`、`go test ./...`（15.705s）、`flutter build web --release`。内置浏览器 384px 实测：账本流水行与物品详情付款记录均可进入「流水详情」，详情字段与冲正入口布局正常；临时流水可打开编辑页回填并保存备注、详情即时刷新并提示「已保存修改」，确认删除后返回账本、流水移除并提示「已删除流水」；临时测试流水已删除，未改动其他本地数据。
- **账本行内动作收拢**：移除账本流水行内的「冲正流水/冲正退款」「标记已到账」图标按钮及对应传递参数，行内仅保留金额、状态与元信息，点击流水统一进入「流水详情」后再进行冲正、标记到账、编辑或删除；[widget_test.dart](client/test/widget_test.dart) 同步将列表内动作断言改为不存在，保留详情页动作断言。重新验证 `dart format lib test`（0 改动）、`flutter analyze`（无问题）、`flutter test`（28 项全通过）、`flutter build web --release`，内置浏览器窄屏截图确认流水行无多余图标且点击进入详情页后「冲正流水」入口正常。
- **流水行信息精简与详情去重**：[finance_page.dart](client/lib/features/finance/finance_page.dart) 列表流水行不再展示分类、付款类型（如全款/合同分期）及冲正人，普通流水仅显示「记录人 · 时间」与备注，待退/已退/已冲正状态保留在元信息首位；[transaction_detail_page.dart](client/lib/features/finance/transaction_detail_page.dart) 仅在流水实际关联物品（`itemId` 非空）时显示「关联物品」，合同付款不再与「关联合同」重复展示同一名称。[widget_test.dart](client/test/widget_test.dart) 更新列表精简断言并新增合同付款详情去重测试。验证 `dart format lib test`（0 改动）、`flutter analyze`（无问题）、`flutter test`（29 项全通过）、`flutter build web --release`；内置浏览器实测列表行显示为「整装合同 -¥40,000.00 本地业主 · 11:10 首款」，详情页仅保留「关联合同 整装合同」。
- 风险：删除为不可恢复操作，仅通过确认弹窗与操作日志留痕，未提供回收站或撤销；流水编辑无并发版本号，多人同时编辑同一笔以最后写入为准。

## 合同编辑与删除（2026-12-26）

- **服务端接口**：[routes.go](server/internal/finance/routes.go) 新增 `PATCH /projects/{id}/contracts/{contractId}` 与 `DELETE /projects/{id}/contracts/{contractId}`，实现位于 [contract_edit.go](server/internal/finance/contract_edit.go)。编辑采用指针字段支持局部更新，可修改名称、签约方、分类、基础价、内含软装额度、分期与备注，校验成员关系、项目边界、必填与长度、金额非负；保留原作废状态，已作废合同仍可编辑但预算仍按 0 计入。删除合同前检查是否存在任何关联流水（含已冲正），有则返回 `contract_has_transactions` 并提示先删除流水；无流水时在同一事务内移除其全部变更单和合同。编辑与删除分别写入 `update_contract`、`delete_contract` 操作日志，预算随基础价变化重新计算。
- **客户端入口**：[finance_repository.dart](client/lib/data/repositories/finance_repository.dart) 与 [finance_controller.dart](client/lib/features/finance/finance_controller.dart) 新增 `updateContract` / `deleteContract` 并刷新财务状态；[finance_dialogs.dart](client/lib/features/finance/finance_dialogs.dart) 将新增合同表单改为新增/编辑共用的 `_ContractFormPage`，编辑时回填全部字段并默认展开选填区，补充分类与备注输入；[contract_card.dart](client/lib/features/finance/contract_card.dart) 合同操作菜单始终提供「编辑合同」「删除合同」，未作废合同保留记付款、发起变更单与作废合同。删除前若当前项目流水已引用该合同会弹窗阻止；确认弹窗提示不可恢复及变更单一并移除；[ops_repository.dart](client/lib/data/repositories/ops_repository.dart) 补充合同与流水编辑/删除的中文操作日志标签。
- **测试**：新增 [contract_edit_test.go](server/contract_edit_test.go)，覆盖所有者/家庭管理员允许与访客/协作者/外部用户拒绝矩阵、跨项目隔离、局部编辑与预算重算、已批准变更差额保留一次、非法参数、已作废合同编辑、删除级联变更单、存在付款或已冲正流水时阻止删除、删除流水后可删合同、重复删除 404 与审计计数；[widget_test.dart](client/test/widget_test.dart) 新增两项合同测试，覆盖菜单编辑/删除入口、编辑表单回填与保存、删除确认与提示、有付款合同时客户端阻止删除，并同步更新窄屏/宽屏菜单断言。
- **文档与验证**：更新 [docs/03-money.md](docs/03-money.md) 合同编辑/删除规则。`dart format lib test`（0 改动）、`flutter analyze`（无问题）、`flutter test`（28 项全通过）、`gofmt -l .`（无输出）、`go test -count=1 ./...`（17.054s）、`flutter build web --release`。内置浏览器窄屏实测：临时合同操作菜单显示五项操作，打开编辑页正确回填名称/基础价/签约方/分类/备注并默认展开选填区，修改名称和基础价保存后卡片即时刷新并提示「已保存修改」，确认删除后卡片移除并提示「合同已删除」，控制台零报错；临时合同已删除，未改动其他本地数据。
- **卡片主行居右修复**：[contract_card.dart](client/lib/features/finance/contract_card.dart) 原先把金额放在 `Flexible(fit: loose)` 内的 `FittedBox`，flex 分配的空余宽度未被填满，导致金额与菜单在卡片中部而非最右。现改为标题 `Expanded`，金额用 `ConstrainedBox(maxWidth: 45%)` 包裹可按需缩放，金额与菜单整体贴齐卡片右侧；重新验证 `flutter analyze`、`flutter test`（28 项）、`flutter build web --release`，内置浏览器窄屏截图确认已居右。
- 风险：合同编辑与删除无并发版本号，多人同时操作以最后写入为准；删除合同不可恢复，未提供回收站，且会一并物理删除其变更单；变更单本身仍只支持撤回/作废，尚无单独编辑或删除入口。本地开发 API 与 8081 静态服务当前保持运行，继续用带 `no-store` 与入口版本参数的服务方式。

## 合并首页与记录，第 3 个导航改为「施工」（2026-12-26）

- **导航调整**：[app.dart](client/lib/app.dart) 将 `/records` 分支替换为 `/site`（支持 `?tab=0|1|2` 直达，旧 `/records` 重定向至 `/home`）；[app_shell.dart](client/lib/features/shell/app_shell.dart) 第 3 个入口由「记录」改为「施工」（`Icons.construction`）；同步更新 [docs/01-product.md](docs/01-product.md) 与相关文案。
- **首页合并完整现场记录流**：从 [records_page.dart](client/lib/features/records/records_page.dart) 抽出公共组件 `RecordTimelineSection`（完整保留搜索、房间/墙面/阶段/成员筛选、离线待发重发与异常草稿隔离，且单人项目隐藏冗余「全部成员」筛选）；[home_page.dart](client/lib/features/home/home_page.dart) 整合预算概览、待整改提醒、优先待办（最多 4 条）与完整记录流，提供「随手拍」FAB（`heroTag: 'fab_home'`）并移除重复的快捷图标栏，宽屏 ≥960px 支持主从布局。
- **施工页升级为 MD3 `TabBar`**：[site_page.dart](client/lib/features/site/site_page.dart) 支持 `isTabRoot`，顶栏直接展示官方 `TabBar`（`阶段` | `验收` | `整改`）。
- **合并后浏览器实测与筛选芯片加固**：内置浏览器 390×844 实测 [http://localhost:8081/#/home](http://localhost:8081/#/home) 首页完整正常显示（`已付净额`、`现场记录`、搜索框、`次卧 / 南墙 / 拆改` 筛选芯片、记录卡片、底部 `首页 / 物品 / 施工 / 账本 / 我的` 导航栏、右下角 `随手拍`），控制台零报错、50 条请求全成功。针对用户截图中出现的筛选芯片半截褪色裁切异常，为 [horizontal_tag_selector.dart](client/lib/core/widgets/horizontal_tag_selector.dart) 的 `HorizontalTagBar` 包裹 `Align(alignment: Alignment.centerLeft)`（避免 `Column(stretch)` 紧约束传给横向滚动条），并为 [records_page.dart](client/lib/features/records/records_page.dart) 与 `HorizontalTagSelector` 的芯片补齐稳定 `ValueKey` 与 `softWrap: false, maxLines: 1`。
- **施工阶段关联与筛选条精简**：[record_detail_view.dart](client/lib/features/records/record_detail_view.dart)「编辑房间、墙面与阶段」与 [compose_record_page.dart](client/lib/features/records/compose_record_page.dart)「随手拍」的施工阶段改为直接关联 `siteControllerProvider.stages` 下拉选择（无配置阶段时降级为输入框，历史旧阶段名保留显示以防丢失），确保记录与施工页阶段统计对齐；[records_page.dart](client/lib/features/records/records_page.dart) 顶层筛选条移除冗余的「墙面」芯片，仅保留「房间」与「施工阶段」，墙面仍保留在搜索框检索与记录详情中。
- **随手拍文案精简**：[compose_record_page.dart](client/lib/features/records/compose_record_page.dart) 删除底部草稿/断网提示文案、家庭成员顶行冗余状态文字以及共享开关副标，开关标题精简为「施工方与访客可见」。
- **施工阶段详情独立页**：新增 [stage_detail_page.dart](client/lib/features/site/stage_detail_page.dart)，替换 [site_page.dart](client/lib/features/site/site_page.dart) 原先的阶段关联底部抽屉，采用 `rootNavigator: true` 全屏呈现；页内直接切换阶段状态、快速「加待办 / 加验收 / 加整改」（[site_form_pages.dart](client/lib/features/site/site_form_pages.dart) 的验收/整改表单同步支持 `initialStageName` 自动预选阶段），分区展示待办（可勾选/编辑）、现场记录（复用 `RecordSummaryCard` 可进入详情）、验收与整改；无关联时阶段副标精简为「暂无关联」。
- **合同卡片排版重设计**：[contract_card.dart](client/lib/features/finance/contract_card.dart) 移除用 `·` 拼接换行的副标及重复基础价，改为左侧「合同名（最多 2 行）+ 副标（签约方/作废状态/作废人）」与右侧「总价（限宽缩放）+ 默认 48dp 操作菜单」互不挤压；有效合同新增细付款进度条，下方用对齐的 2～3 列小指标展示「已付 / 待付」（含批准变更差额时补「基础价」，作废合同显示「原合同价 / 已付」），软装额度与作废原因单独淡色行展示；变更单折叠区加独立顶部分隔线。
- **验证**：`dart format`、`flutter analyze lib/features/finance/`（0 问题）、`flutter test`（29/29 通过，修复宽屏菜单 48dp 触控区定位与窄屏大字号溢出）、`flutter build web --release`、`gofmt -l .`、`go test ./...`。
- 风险：尚未在真实浏览器/真机里逐页手工点验首页长列表滚动、宽屏主从布局和 `TabBar` 切换体验。

## MD3 官方规范回归、导航栈修复与记录卡片重做（2026-12-26）

- **恢复 Material 3 官方默认值**：移除上一轮在 [app.dart](client/lib/app.dart) 中自定义的无边框灰底 `inputDecorationTheme`、圆角 `cardTheme`、`chipTheme` 与 `expansionTileTheme`，保留 `useMaterial3: true`、`ColorScheme.fromSeed` 与统一的 `OutlineInputBorder()`。
- **修复导航栈与底部抽屉被导航栏遮挡的规范问题**：[app_sheet.dart](client/lib/core/widgets/app_sheet.dart) 的 `showModalBottomSheet` 启用 `useRootNavigator: true`；全库 18 处次级详情页与表单页 `Navigator.of(context).push` 统一改为 `rootNavigator: true`，并给 `items`/`records`/`finance` 三个 `FloatingActionButton.extended` 补充唯一 `heroTag`，修复 `rootNavigator` 下 Hero tag 冲突。
- **固定表单底栏与修正间距**：[app_form_page.dart](client/lib/core/widgets/app_form_page.dart) 将主提交按钮迁至带 `SafeArea` 与顶分隔线的 `bottomNavigationBar`；[item_edit_pages.dart](client/lib/features/items/item_edit_pages.dart)、[add_transaction_page.dart](client/lib/features/finance/add_transaction_page.dart)、[site_form_pages.dart](client/lib/features/site/site_form_pages.dart) 将表单字段间距统一为 `16dp`，并在 `CheckboxListTile` / `SwitchListTile` 前后留出 `8dp` 间距与 `12dp` 圆角，避免贴边与直角灰块高亮。
- **重做记录卡片层级与统一 `Card` 语义**：[records_page.dart](client/lib/features/records/records_page.dart) 的 `RecordSummaryCard` 改为正文/缩略图置顶、底部单行统一淡色（`onSurfaceVariant`）元数据，移除四色杂乱拼接；主摘要卡（首页/账本预算与提醒）用 `Card.filled`，普通列表与分组卡统一用 `Card.outlined(margin: EdgeInsets.zero)`。
- 验证通过：`dart format lib test`（67 个文件无改动）、`flutter analyze`（0 问题）、`flutter test`（24 项，抓出并修复 `rootNavigator` 下 FAB Hero tag 冲突）、`flutter build web --release`、`gofmt -l .`（无输出）、`go test ./...`。
- 风险：本轮仍未在真实浏览器/真机逐页手工点验所有深层表单与软键盘同屏表现；若本地 8081 未重启或缓存了旧脚本需强刷查看。

## UI 全局视觉降噪与表单/层级整改（2026-12-26）

- 针对 12 张截图批注完成系统性 UI 整改：
  - **MD3 主题与共享表单规范**：[app.dart](client/lib/app.dart) 统一采用无硬边框柔和填充卡片（`surfaceContainerLow`）与无默认硬框的轻底色输入框；[app_form_page.dart](client/lib/core/widgets/app_form_page.dart) 新增 `requiredLabel`（红色 `*` 替代 `（必填）/（选填）`）与 `OptionalFormSection`（低频选填默认折叠）。
  - **首页与记录详情**：[home_page.dart](client/lib/features/home/home_page.dart) 删除顶部重复项目名胶囊与成员数行，多项目切换并入 AppBar 标题，预算概览突出单一主数字；[record_detail_view.dart](client/lib/features/records/record_detail_view.dart) 移除 6 个平权 Outlined Chip，改为淡色单行元信息 + 可选位置行，正文与照片回归主体。
  - **账本、合同与流水**：[finance_page.dart](client/lib/features/finance/finance_page.dart) 重建预算主次层级（突出单一主金额 + 设上限入口，合并筛选条），收支流水去除重复分类/标题词并将退款状态精简为「待退/已退」；[contract_card.dart](client/lib/features/finance/contract_card.dart) 主行显示名称/计入总价/更多菜单，变更单默认折叠（有待审项时自动展开）；[finance_dialogs.dart](client/lib/features/finance/finance_dialogs.dart) 精简预算上限弹窗文案，新增合同与发起变更单迁移为独立表单页。
  - **表单精简**：[add_transaction_page.dart](client/lib/features/finance/add_transaction_page.dart) 金额大字号置顶、`SegmentedButton` 切换收支，关联/分类/备注收进默认折叠区（带初始关联时自动展开）；[create_item_page.dart](client/lib/features/items/create_item_page.dart) 去掉冗余副标与示例提示，首屏仅留「物品名称 *」；[item_edit_pages.dart](client/lib/features/items/item_edit_pages.dart) 候选型号首屏仅留「型号 * / 品牌」，优缺点与毫米尺寸（`mm` 后缀）收进折叠分组；同步清理物品分组页卡片边框与其余表单的括号选填文案。
  - **施工阶段与待办**：[site_page.dart](client/lib/features/site/site_page.dart) 阶段列表改为状态圆点 + 实时关联统计（记录/待办/验收/待整改数），点击阶段弹出关联详情抽屉，状态切换为行内轻量菜单，编辑/删除收进「阶段操作」更多菜单；新增/编辑待办迁至独立表单页 [site_form_pages.dart](client/lib/features/site/site_form_pages.dart) `TaskFormPage`，并同步精简验收与整改表单。
- 验证通过：`dart format lib test`、`flutter analyze`（0 问题）、`flutter test`（24 项，同步更新合同菜单/变更单折叠/阶段操作菜单/流水去重断言，并修复 360px 1.5x 大字号首页预算副指标与合同主行溢出）、`flutter build web --release`、`gofmt -l .`（无输出）、`go test ./...`。
- 风险：本轮未在浏览器或真机逐页人工点验所有新表单页与折叠态交互（仅由控件测试与 Web release 构建覆盖）；本地 8081 若未重启带 `no-store` 与版本参数的静态服务，需强刷以加载新构建。

## 物品详情顶部精简与本机缓存排查（2026-12-26）

- 物品详情顶部移除来源、进度、计划状态、房间、类别用中点拼接的一行文本：默认「自购」「进行中」不再展示，进度作为主状态单独一行；房间、类别、数量与非常规来源作为无分隔符的次级信息行；暂缓、仅预留、取消与「不计入计划」等异常计划状态保留在状态行。基本信息与关联现场记录收为 36px 紧凑图标；空分区隐藏 `0` 计数并压缩空态文案。
- 本机页面未更新原因：`flutter build web` 产物与 8081 返回的 `main.dart.js` 均已包含新代码，但普通 `python3 -m http.server` 不返回缓存控制头，浏览器继续复用旧 `main.dart.js`（`transferSize=0`）。改用返回 `Cache-Control: no-store` 且为 `flutter_bootstrap.js` 的 `mainJsPath` 追加 `main.dart.js?v=<mtime>` 的本地静态服务后，页面立即加载新版本。
- 验证通过：`dart format`、`flutter analyze`（0 问题）、`flutter test`（24 项，新增物品详情顶部状态/位置分层、隐藏默认噪声与空计数断言）、`flutter build web --release`、`gofmt -l .`（无输出）、`go test ./...`。内置浏览器窄屏实测顶部仅保留「待研究」状态与「卫生间 家电」位置信息，空态文案与按钮布局正常。
- 风险：本机静态服务当前由后台临时进程提供，重启后需继续使用带 no-store 与入口版本参数的启动方式，否则旧浏览器 HTTP 缓存可能再次出现；本轮未新增仓库内开发服务脚本。

## v1.2.0 发布（2026-12-26）

- GitHub Release `v1.2.0` 已发布：https://github.com/Extra2001/renojot/releases/tag/v1.2.0 ，包含 `RenoJot-v1.2.0-android.apk`（通用 APK，`versionName=1.2.0`、`versionCode=3`，正式签名证书 `CN=RenoJot Android Release`，SHA-256 `9a1a2f3d0d3d5db8e88feec780916412295ceaeef5d82509ad0f15e54bd6db8a`，接口指向 `https://renojot.lab.buaaer.top`）、`RenoJot-v1.2.0-web.zip`（正式 Web 构建，接口已指向生产地址，SHA-256 `229e5e8c6eb237fa2c0cf603e384b6d4c800536c28901a039a4e987ef8b8ffc1`）和 `SHA256SUMS.txt`。
- 生产前端使用提交 `b1f91e9` 构建镜像 `registry.cn-beijing.aliyuncs.com/extra2001/renojot:b1f91e9862336f235aa48e45d42e73f73be0b15f` 并部署到 iLab；部署前自动生成 MariaDB、运行时数据与生产 env 备份。上线后 `/api/renovation/v1/health` 返回版本 `0.7.0-m7`、状态 `ok`，https://renojot.lab.buaaer.top/ 与 `/main.dart.js` 返回 200，线上脚本包含「未分房间」等新前端内容。
- 验证通过：部署脚本执行 Go 模块校验/vet/测试、Flutter analyze/23 项测试与 Web 构建；Android 与 Web 发布产物构建后复核签名（`CN=RenoJot Android Release`）、`aapt2` 版本与通用 ABI（arm64-v8a、armeabi-v7a、x86_64）及 SHA-256。
- 客户端升级至 `1.2.0+3`，服务端代码未变更，版本保持 `0.7.0-m7`。
- **项目命名**：新家记 · RenoJot（GitHub `Extra2001/renojot`，Flutter `renojot`，Android/iOS ID `com.extra2001.renojot`，Go Module `github.com/Extra2001/renojot/server`，服务端程序 `renojot-server`，默认数据目录 `renojot-data`）。

## 施工阶段与待办行重设计（2026-12-26）

- 施工阶段行改为上下分层：编号与阶段名独占首行，状态选择与编辑/删除紧凑图标放在次行，阶段名不再被右侧操作按钮挤压；同步收紧行高，8 个阶段可展示更多内容。
- 待办行去除 `ListTile` 尾部按钮挤压，复选框后标题与操作同排，阶段/截止/可见范围与备注占满整行宽度；删除确认与状态切换逻辑保持不变。
- 验证通过：`dart format`、`flutter analyze`（0 问题）、`flutter test`（23 项，新增 360px 阶段行长名称与待办操作断言）、`flutter build web --release`、`gofmt -l .`（无输出）、`go test ./...`。内置浏览器 384px 实测：8 个阶段与待办行布局正常，阶段名完整显示，状态与编辑/删除分层清晰；未修改本地开发库数据，开发服务已停止。
- 风险：状态选择仍沿用紧凑 `Chip`，行高略高于普通单行文本；未在真机大字号下逐项检查阶段与待办行。

## 账本流水分组重设计（2026-12-26）

- 账本流水按日期分组，每天一张卡片，组头显示日期与笔数；单笔流水去掉挤压文字的 `ListTile` 结构，改为标题与金额同一行、阶段/分类与成员/时间分两行，备注和冲正原因单独成行。
- 冲正与标记到账保留紧凑图标按钮，位于元信息右侧；已冲正流水标题与金额划线弱化并保留冲正原因。
- 验证通过：`dart format`、`flutter analyze`（0 问题）、`flutter test`（22 项，新增 360px 账本分组与长分类/退款操作断言）、`flutter build web --release`、`gofmt -l .`（无输出）、`go test ./...`。内置浏览器 384px 实测：本地账本按日期分组、金额右对齐、长阶段与分类不再挤压换行，冲正流水弱化显示正常；未新增或修改本地开发库数据，开发服务已停止。
- 风险：日期分组直接复用了现有本地时间格式，跨年日期会显示完整年份；未在真机大字号下逐项检查账本行。

## 物品列表分组与排序（2026-12-26）

- 物品列表按房间分组，每个房间一张卡片，组头显示房间名、项目数与预计总额；未分房间归入「未分房间」并排在最后。列表顶部显示当前筛选结果的总项数与预计总额。
- 新增排序方式菜单：按进度（默认，研究到验收顺序）、按金额（预算从高到低）、按名称；已取消或作废条目始终排在每组末尾，排序仅影响组内行顺序。
- 列表行改为紧凑单行层级：名称、进度、预计与已付金额、选中型号及缺价/交底提醒合并展示，点击进入详情；宽屏主从布局保留选中高亮。
- 验证通过：`dart format lib test`、`flutter analyze`（0 问题）、`flutter test`（21 项，新增按房间分组、预计汇总及三种排序断言）、`flutter build web --release`、`gofmt -l .`（无输出）、`go test ./...`。内置浏览器 384px 实测：房间筛选、顶部汇总与排序菜单、分组卡片及组内行布局正常，排序菜单可切换；临时创建的 5 个测试物品已清理，本地开发服务已停止。
- 风险：排序偏好仅保留在当前会话内，重进页面恢复默认按进度；未在真机大字号下逐项检查分组列表与弹出菜单。

## 物品详情信息层级重设计（2026-12-26）

- 物品详情页移除正文重复大标题与状态芯片，AppBar 作为唯一标题；来源、进度、计划、房间、类别、数量合并为一行次要文本，「基本信息」「关联现场记录」收为行内图标。
- 财务区突出主指标「尚需预留」，「状态与价格」「记一笔」就近放置，行预算/成交总价/已付净额降为辅助指标，缺价提示保留在金额下方。
- 操作按内容就位：候选型号标题右侧提供「添加型号」，安装交底卡标题右侧提供「生成安装交底卡」；分区标题缩为「候选型号 / 安装交底卡 / 现场记录 / 付款记录」，计数弱化，无现场记录或付款时隐藏对应分区；物品删除收进 AppBar 更多菜单，宽屏主从布局在详情窗格显示标题与更多菜单。
- 候选卡片去掉大号操作按钮和选中芯片，改为「已选定」小标记与紧凑图标操作（记报价 / 编辑型号与尺寸 / 关联记录 / 删除候选），未选中时保留紧凑「选定」按钮。
- 验证通过：`dart format lib test`（0 改动）、`flutter analyze`（0 问题）、`flutter test`（20 项，补充 360px 窄屏进入物品详情无溢出，以及 1280px 更多菜单与候选型号入口断言）、`flutter build web --release`、`gofmt -l .`（无输出）、`go test ./...`。内置浏览器 384px 实测：无重复标题，状态行、财务主次指标、候选空态及两个添加入口布局正常；临时创建 2 个候选和 1 条报价验证选中态/未选中卡片与图标操作后已清理本地开发库；浏览器控制台仅保留清理临时数据的预期 409 与停服后的实时重连报错。
- 风险：候选卡片图标依赖 tooltip 与语义标签；未在真机大字号逐页检查；宽屏主从布局仅由 1280px 控件测试覆盖，未做浏览器宽屏实测。本轮不涉及提交、推送或发布，生产环境仍为 `v1.1.0`。

## 界面交互统一（2026-12-26）

- 新增共享组件：`HorizontalTagSelector` / `HorizontalTagBar` 统一横向可滑动标签选择，`showAppSheet` / `AppSheetBody` 统一底部抽屉及键盘避让，`AppFormPage` 统一独立表单页。标签选择由分段按钮或换行芯片改为横向滑动：登录/注册、账本收支与分类筛选、记录成员筛选及房间/墙面/阶段、施工页阶段/验收/整改、记账类型、变更单增减项、物品清单房间筛选。
- 大型录入迁移为独立页面：记一笔、导入采购清单、新增物品、物品状态与价格、候选型号与尺寸、新增节点验收、新增整改事项。中等复杂度表单与信息查看迁移为底部抽屉：预算上限、合同与变更单、CSV 导出、记录正文/位置/关联、物品基本信息/报价/关联记录/交底生成与预览、阶段与待办编辑、整改反馈与复验、邀请与建项、找回密码、项目重命名、邀请成员、存储容量、操作记录、隐私说明、导出进度。确认、冲突选择、转让、删除与注销等二次确认仍使用弹窗；业务接口、幂等与乐观并发逻辑未改。
- 验证通过：`dart format lib test`、`flutter analyze`（0 问题）、`flutter test`（20 项）、`flutter build web --release`、`gofmt -l .`（无输出）、`go test ./...`。内置浏览器 384px 实测：记一笔、物品状态与价格、新增节点验收独立页正常返回；横向标签（账本筛选、施工页标签）、预算上限/新增装修合同底部抽屉布局正常；浏览器控制台零报错。
- 风险：底部抽屉在 Web 窄屏与键盘同屏、长内容滚动及真机大字号未逐项实测；新增验收/整改页与物品候选页仅通过静态检查和现有测试，尚未在浏览器逐项点验。本轮不涉及提交、推送或发布，生产环境仍为 `v1.1.0`。

## v1.1.0 发布（2026-12-25）

- GitHub Release `v1.1.0` 已发布：https://github.com/Extra2001/renojot/releases/tag/v1.1.0 ，包含 `RenoJot-v1.1.0-android.apk`（通用 APK，`versionName=1.1.0`、`versionCode=2`，正式签名证书 `CN=RenoJot Android Release`，接口指向 `https://renojot.lab.buaaer.top`）、`RenoJot-v1.1.0-web.zip`（正式 Web 构建，接口已指向生产地址）和 `SHA256SUMS.txt`。
- 生产后端使用提交 `62cb179` 构建镜像 `registry.cn-beijing.aliyuncs.com/extra2001/renojot:62cb179cdb9db33324cd9282191050a863942e4f` 并部署到 iLab；部署前自动生成 MariaDB、运行时数据与生产 env 备份。上线后 `/api/renovation/v1/health` 返回版本 `0.7.0-m7`、状态 `ok`，https://renojot.lab.buaaer.top/ 返回 200。
- 发布前通过 `gofmt`、`go vet ./...`、`go test ./...`、`dart format`、`flutter analyze`、`flutter test`（20 项）、`flutter build web --release` 与正式签名 APK 构建；发布脚本再次执行服务端与客户端检查及 Web 构建。

## 财务冲正（2026-12-25）

- 账本流水不物理删除：新增 `PATCH /projects/{id}/transactions/{txId}/reverse`，将支出或退款标记为 `reversed`，保留原金额、记录人、冲正人、时间和原因并写入 `void_transaction` 操作日志。冲正后不计入已付净额、待退或累计退款上限；重复冲正幂等不重复记日志。未冲正退款存在时拒绝冲正原支出；已冲正支出不能发起退款，已冲正退款不能标记到账。降价退款记录物品调价前后价格，冲正仅在当前物品成交价仍等于调价后价格时恢复原价，历史无快照退款仅冲正账本。
- 合同与变更单沿用状态机并补齐作废：新增 `POST /projects/{id}/contracts/{contractId}/void` 和 `POST /projects/{id}/contracts/{contractId}/changes/{changeId}/void`。合同作废后状态为 `cancelled`，不再计入预计支出，保留既有付款与退款，自动将待审变更单置为 `voided`，作废后拒绝新增付款与变更单；已批准变更单作废后差额不再计入合同总价，待审变更单可撤回，已拒绝不可再作废。作废幂等并写入 `void_contract` / `void_change` 操作日志。
- 迁移 `1766300006_m7_reversal.go` 增加冲正/作废元数据字段、流水 `reversed` 状态、变更单 `voided` 状态与调价前后快照字段；`1766300007_m7_payment_stage.go` 为流水 `paymentStage` 补充 `milestone`（合同分期）选项，修复客户端选择合同后默认“合同分期”被服务端拒绝的问题。CSV 与 XLSX 导出保留冲正行并显示“已冲正”/“已作废”中文状态。
- 客户端账本页、合同卡片和物品详情补齐紧凑图标入口与二次确认：流水「冲正流水」/「冲正退款」、待退「标记已到账」、合同「作废合同」、待审变更「批准变更 / 拒绝变更 / 撤回变更」、已批准变更「作废变更单」；支持填写选填原因，冲正行划线弱化且不再显示操作，已作废合同隐藏记付款与发起变更，物品关联流水同步标注已冲正。新增交易弹窗排除已冲正流水，已作废合同不能新记付款但仍可对既有付款退款；操作记录页补充三类新动作中文标签。
- 新增 `server/reversal_test.go`：覆盖流水冲正预算与幂等、审计次数、已冲正支出退款拦截、降价退款冲正恢复物品总价、待退冲正后禁止到账、累计退款上限排除已冲正退款、有有效退款时禁止冲正原支出、合同/变更单作废预算、自动撤回待审变更、已拒绝不可作废、作废合同后付款/变更拦截与既有付款退款、CSV 状态、跨项目隔离，以及所有者/家庭管理员允许与协作者/访客/非成员拒绝矩阵；`m3_test.go` 合同付款改用 `milestone` 覆盖新选项。
- 验证通过：`gofmt`、`go vet ./...`、`go test -count=1 ./...`、`dart format lib test`、`flutter analyze`（0 问题）、`flutter test`（20 项，含 360px 窄屏账本滚动与作废/冲正图标回归）、`flutter build web --release`。内置浏览器 384px 实测：账本合同卡片显示作废/批准/拒绝/撤回/作废变更图标，流水冲正确认弹窗可提交并刷新为划线“已冲正”，合同作废确认弹窗可提交并刷新为“已作废”及自动撤回待审变更，冲正后副标题不再重复同一人名；控制台零报错，合同分期流水在接口与页面均正常显示。
- 风险：合同作废不自动作废已批准变更单，仅保留记录并从预计总价去除；历史已到账降价退款因无调价前后快照，冲正只恢复账本金额不自动改动物品成交价。冲正与作废操作尚无撤销能力，需按审计记录另建新流水修正。本次浏览器用测试合同验证后仍保留在本地开发库；新增交易弹窗的合同分期提交未通过浏览器表单点验（受内置浏览器表单输入限制），由接口实测和控件测试覆盖。

## 按钮与空状态统一（2026-12-25）

- 分区操作统一收为右侧图标按钮加提示：装修合同、施工阶段、待办、验收、整改的新增动作取消大号文字按钮，预算上限改为行内编辑图标；首页、物品、账本、记录移除与 FAB/顶栏重复的大号空状态按钮，仅保留一句引导文案。
- 物品详情 7 个操作、记录详情 5 个操作、合同卡片「记合同付款 / 发起变更单」、验收「转整改」、整改流转「提交反馈 / 复验通过 / 退回重改 / 带遗留交付」改为紧凑图标；项目引导页退出登录改为图标。
- 验证通过：`dart format lib test`、`flutter analyze`（0 问题）、`flutter test`（20 项，补充合同卡片与物品详情图标入口断言）、`flutter build web --release`，内置浏览器 384px 实测账本、物品与记录详情、施工阶段/待办/验收/整改及空状态无溢出且控制台零报错。
- 风险：图标按钮依赖语义与悬浮提示，触屏无悬浮时依赖图标辨识度；已有合同卡片未在浏览器新建样本，仅由宽屏渲染测试覆盖；验收与整改已有数据流转卡片未在浏览器点验。

## 窄屏适配与文案压缩（2026-12-25）

- 窄屏优先调整：施工页分段标签按宽度缩为短文案并保留提示，阶段状态移入副标题；物品候选卡片由固定 340px 改为窄屏单列、宽屏双列；毫米尺寸改为标签在上、三格等宽；记录附件中 PDF 等文件改为整行卡片，图片保留缩略图网格；合同变更单、待退款流水和首页待发卡片的操作按钮移至内容下方；房间/墙面、品牌/型号、元数据字段在窄屏单列堆叠；弹窗下拉框占满宽度，长弹窗内容可滚动并限制高度。
- 同步压缩登录找回、退出确认、首页引导、邀请、导入、施工验收、物品交底、记录冲突与删除确认、账本预算、成员与隐私说明等过长文案，保留关键约束和不可恢复提示。
- 项目操作改为内联图标按钮：重命名移至对应自有项目行，输入邀请码、新建项目、邀请成员、移除成员和撤销邀请改用图标加提示，项目行点击即切换；正在编辑非当前项目时也会改到该项目本身。
- 首页精简常用操作：移除「邀请家人」和「加入其他项目」（保留在「我的」页），记账、加物品、施工与验收改为紧凑图标按钮，仅「随手拍」保留文字主按钮。
- 主题外观由三段切换改为列表项，右侧下拉框直接显示当前模式，行高随主题视觉密度对齐相邻双行卡片；菜单项统一为 48px 高。内置浏览器实测主题行与账号、项目、成员卡片一致为 72px。
- 验证通过：`dart format lib test`、`flutter analyze`（0 问题）、`flutter test`（20 项，新增 360px 1.5x 主导航与施工页溢出回归）、`flutter build web --release`、内置浏览器尺寸回归、`gofmt`、`go test -count=1 ./...`。
- 风险：窄屏改写已覆盖代码审查、控件测试和内置浏览器 384px 实测，但未在真机逐页检查极端大字号；候选卡片、待退款流水和确认弹窗的窄屏效果仍以现有测试覆盖为主。

## 本地浏览器回归（2026-12-25）

- 使用全新本地开发库（`server/renojot-data`，已忽略）和最新 Web 构建，在内置浏览器中实测本轮编辑与删除入口。登录态通过本地会话注入恢复；项目重命名、物品基本信息编辑及数量/备注回显、报价/候选/物品删除、阶段重命名、待办新增（含备注）/编辑/删除、记录位置与阶段编辑、记录与单个附件删除、验收与整改删除均返回成功并刷新界面。
- 修复两处浏览器实测发现的问题：物品详情删除后原实现因上下文先卸载未能返回列表，停留在「未找到该物品」，现于请求前捕获导航与提示器，删除后回到物品列表并提示；待办行原先使用 `CheckboxListTile` 合并语义，编辑/删除按钮被并入复选框且语义层拦截点击，改为 `ListTile` + `Checkbox` + 独立操作按钮，并为复选框补充待办标题语义标签。
- 验证通过：`dart format lib`（0 改动）、`flutter analyze`（0 问题）、`flutter test`（19 项）、`flutter build web --release`、`gofmt`、`go test -count=1 ./...`。浏览器控制台零报错，接口无失败请求。
- 风险与限制：内置浏览器页面处于隐藏视口，合成点击无法触发系统文件选择器，附件上传改由接口写入后在界面验证删除；登录表单真实键盘输入未完成，登录态恢复使用本地存储验证。尚未在真机或可见 Chrome 窗口复测大字号下的待办新布局。

## 编辑能力补齐（2026-12-25）

- 复用既有服务端更新接口，补齐客户端编辑入口：项目所有者在「我的」页重命名项目；家庭成员在施工页修改阶段名称、编辑待办标题/阶段/期望日期/优先级/可见性/备注；物品详情新增「基本信息」弹窗修改名称、类别、数量、备注；记录详情新增「编辑位置与阶段」修改房间、墙面、施工阶段，并透传 `wallLabel`。
- 状态与价格、候选型号等原有编辑行为保持不变。待办新增时同步支持备注字段，列表副标题展示待办备注，物品数量不为 1 时展示数量标签。
- 新增 [server/edit_test.go](server/edit_test.go)，覆盖项目、阶段、待办、物品基本信息、记录位置与阶段的字段持久化，以及成员、协作者、访客、非成员的允许与拒绝矩阵。
- 验证通过：`gofmt`、`go vet ./...`、`go test ./...`、`dart format lib test`、`flutter analyze`（0 问题）、`flutter test`（19 项）、`flutter build web`。
- 风险：新增编辑弹窗未在浏览器或真机手工点验，也未新增对应 Flutter 控件测试；阶段改名不会自动回写已存在的记录或待办中的阶段文字。阶段排序、阶段可见性与备注编辑未纳入本轮。

## 删除能力补齐（2026-12-25）

- 服务端新增 8 个删除接口：现场记录、单个附件、物品、候选型号、报价、待办、验收、整改事项。记录与附件沿用更新权限，非家庭成员仅能删除自己创建的共享记录；其余对象仅家庭成员可删；非成员返回 404、只读成员返回 403。记录至少保留一句话或一张照片，最后一项附件在正文为空时拒绝删除。
- 删除时手动清理纯文本引用：关联记录（`record_links`）按目标删除、待办 `relatedItemId` 与复验父验收清空；PocketBase 级联删除子对象，并保留账本流水、交底与整改，仅解除其对象关联。删除候选会同步清除已选型号、将已决定进度退回比较中并标记交底待确认。
- 客户端补齐对应删除入口与中文二次确认：记录详情（整条记录及单个附件）、物品详情（物品、候选、单条报价）、现场管理（待办、验收、整改）。删除后更新本地列表或重新加载详情并刷新财务数据。
- 新增 [server/delete_test.go](server/delete_test.go)，覆盖各对象允许与拒绝矩阵、跨项目路径、重复删除 404、级联清理及记录最后附件约束。已验证 `gofmt`、`go vet ./...`、`go build ./...`、`go test ./...`、`go test -race ./...`、`dart format lib`、`flutter analyze`（0 问题）、`flutter test`（19 项）、`flutter build web`。
- 风险：删除入口仅通过静态分析和现有测试验证，未在浏览器或真机手工点验，也未新增 Flutter 控件测试。第 2 项编辑缺口与第 3 项财务冲正后续已分别处理。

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

# 6. CLI 检查、测试与构建
cd cli && gofmt -l . && go vet ./... && go test ./... && go build -o renojot .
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
