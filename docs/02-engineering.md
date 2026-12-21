# 02　技术选型与实现边界

## 技术决策

| 范围 | 决策 |
|---|---|
| 客户端 | Flutter + Dart，统一官方 Material 3，按窗口宽度自适应。优先 Android 和 Web，两者先验证真实同步。后续 iOS、Windows、macOS，Linux 按需 |
| 客户端建议 | Riverpod、go_router、官方 PocketBase Dart SDK。使用系统相机、照片和文件选择能力。只在出现实际需求时增加依赖 |
| 服务端 | Go 应用内嵌 PocketBase Framework，单二进制。普通业务走受规则控制的 SDK 或自定义接口，敏感写入使用 Go 路由和事务 |
| 数据与附件 | PocketBase SQLite 和本地文件驱动。文件经受控 API 读写，按键引用。无需 MinIO、外部 S3、Redis、独立文件进程 |
| 同步 | 内置 SSE 订阅通知，客户端拉取权威数据。先保证在线一致、可重试、断线补拉，完整离线写入后置 |
| 运维 | 开发用本地隔离目录。生产单实例持久卷，复用 Nginx 提供 HTTPS。后台 Dashboard 仅限受控运维使用 |

建议单仓 client/、server/、docs/、fixtures/、deploy/。客户端按功能组织，页面 → 状态与业务逻辑 → Repository → SDK/文件适配。服务端按 projects、records、items、finance、site 组织，迁移与集成测试随代码提交。避免为单一实现额外生成多层空接口。

启动时查官方文档与兼容版本，锁定 go.mod、go.sum、pubspec.lock 和 Flutter 版本。PocketBase 1.0 前可能有破坏性变更，勿照搬旧教程的模块路径。升级前在数据副本上跑迁移、回归和恢复测试。应用不直接改 PocketBase 内部表。

## 项目边界和角色

以项目为授权边界，家庭共享由成员关系表达。项目所有者只管理自己的项目，绝不拥有平台管理员凭据。建议默认角色如下，工长和访客在 M3 启用，M1 只开放所有者与家庭管理员。

| 操作 | 所有者 | 家庭管理员 | 外部协作者 | 访客 |
|---|---|---|---|---|
| 家庭笔记、采购比选、合同、费用 | 读写 | 读写 | 无 | 无 |
| 明确共享的施工资料 | 读写 | 读写 | 读及追加本人记录 | 只读 |
| 处理整改 | 全部 | 全部 | 仅反馈分配给自己的事项 | 无 |
| 邀请和管理普通成员 | 可以 | 仅协作者、访客 | 无 | 无 |
| 任免管理员、转让或删除项目 | 可以 | 无 | 无 | 无 |

项目默认私有。禁止通过客户端改 project、owner、role、作者和确认人绕过限制。系统级操作单独审计。运营后台若有需要再自建，普通用户始终使用 Flutter 的项目管理页。

## 数据模型建议

按阶段建集合。各业务记录含 id、project、createdBy、created、updated，需并发编辑的记录增加 revision。时间按 UTC 存储，按项目时区显示。跨表关联必须属于同一项目。

| 集合 | 关键字段与不变量 |
|---|---|
| users、projects | 普通认证账号。项目名、币种、时区、预算上限、状态 |
| project_members | project + user 唯一，role、status。有效所有者恰好一人，转让须事务完成 |
| invitations | project、角色、创建者、令牌摘要、过期、使用与撤销时间。默认单次有效，建议 24 小时，可撤销 |
| records、attachments | 记录含正文、房间、阶段、可见性。附件存受保护文件、MIME、大小与所属记录。继承父级访问范围，孤立上传仅本人短期可见 |
| rooms、stages、tasks | 可选房间、阶段顺序及状态，待办含负责人、日期或前置阶段、关联对象 |
| items、candidates、quotes | 来源、计划、进度、数量、预算、选定候选、规格、链接。报价独立保留日期与渠道，选定关系约束在当前物品内 |
| handoffs、record_links | 交底版本、参数快照、附件、接收者、确认状态。关联记录只存关系，读取时再校验目标权限 |
| contracts、orders、transactions | 合同基础价、订单总价、归属预算行、付款类型、金额分、发生时间、幂等键、退款原单 |
| inspections、issues、changes | 验收与复验分次保存，问题含责任人和处理轨迹，批准的变更与合同调整一一对应 |

## 实现契约

- 使用 PocketBase 普通用户认证。首版建议邮箱密码，预留重置与验证。客户端不记录密码。用户目录禁止全量公开。
- 推荐自定义接口前缀 /api/renovation/v1。POST /projects 在同一事务内创建项目和所有者。POST /projects/{id}/invitations 生成链接或邀请码。POST /invitations/accept 在事务内校验身份、角色、有效期和使用状态，加入一次。已是成员时不得借重复接受提升权限。支持撤销邀请、移除成员。注册后能回到邀请确认页。
- 普通操作优先复用集合 API。邀请、成员、财务、授权变更等禁止绕过专用路由直接写集合。Go 自定义路由必须显式校验当前用户和项目权限，不依赖前端隐藏按钮。对列表、详情、关联展开、订阅、文件和导出使用一致授权。关联 ID 不等同于访问许可。
- 上传必须使用 Protected 字段和受限 View 规则。原图、缩略图、PDF 同等保护。不映射公开静态目录，不记录令牌。确认类型、大小和配额，清理失败上传。家庭记录不可因关联到共享记录扩大权限。已导出的文件无法远程收回。
- 收到 SSE 后按 id 和 revision 刷新。重连、前台恢复、换项目时重新核对成员和数据。第一版允许按项目全量刷新。撤权要中止订阅、清理缓存并核验旧链接。若内置事件不能满足隔离，改用按用户通知并重新授权拉取。
- 更新带 expectedRevision，服务端原子比较。冲突返回 409，保留本地草稿，展示最新内容后让用户选择。新增、上传、支付使用客户端操作 ID 去重。M1 保留失败草稿及手动重试，M4 再增加持久队列。严禁把本地保存显示成已同步。
- 统一错误反馈，区分未登录、无权限、冲突、超额和网络失败。首页旧内容可读，失败记录显示重试入口。退出与换账号清除或分隔本地私有缓存。
- 公网前启用 HTTPS、限流、邀请和注册防滥用、附件配额、账号恢复与注销、隐私说明、操作日志和故障告警。备份同时覆盖数据库与本地附件，定期复制至隔离位置，验证还原和文件可读性。恢复演练完成前不收真实用户资料。

## 官方参考

[Flutter 自适应布局](https://docs.flutter.dev/ui/adaptive-responsive/best-practices)　[Material 3](https://m3.material.io/)　[Go 框架](https://pocketbase.io/docs/go-overview/)　[Dart SDK](https://pub.dev/packages/pocketbase)　[路由](https://pocketbase.io/docs/go-routing/)　[数据库事务](https://pocketbase.io/docs/go-database/)　[权限](https://pocketbase.io/docs/api-rules-and-filters/)　[文件](https://pocketbase.io/docs/files-handling/)　[生产部署](https://pocketbase.io/docs/going-to-production/)
