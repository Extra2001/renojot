# 开发约定

- 先读 STATUS.md，仅加载当前里程碑涉及的文档和代码。小步完成可运行流程，避免每次重读全库。已有测试通过后再扩展。
- 产品为简体中文、普通业主使用。创建记录时照片和一句话任有其一即可，房间与阶段均可后补。保留系统字号、语义标记、返回和撤销。
- 使用 Flutter 官方 MD3 控件与主题默认值。用 ColorScheme、TextTheme 和内置交互状态。无逐页配色、装饰渐变、嵌套卡片、欢迎横幅、自制基础控件或重复设计系统。只抽取确实重复的业务组件。
- 客户端和业务数据通过 Repository 交互。PocketBase SDK 保留在数据层。服务端一个 Go 进程，禁止引入独立数据库、外置对象存储、缓存服务和消息队列。
- 任何项目数据都要校验成员关系。预算、支付、合同、候选价格和家庭记录默认私密。禁止客户端持有超级管理员身份。新增接口同时添加允许与拒绝用例。
- 人民币整数分，任何一笔付款只入账一次。尺寸统一毫米，未知值保留空值。原始照片、标注和业务实体分开保存。
- 数据变更用可复现迁移。禁止提交密钥、令牌、真实住址、用户附件、生产数据库及备份。未经授权不发布、不执行破坏性操作。
- 修改后在相关目录运行 dart format、flutter analyze、flutter test、gofmt、go test ./...。按实际可用平台构建，记录证据。更新 STATUS.md，仅汇报变动、验证、风险和下一步。

## 通过 CLI 操作用户的 RenoJot 项目

当任务是通过 `renojot` CLI 读取或更新用户真实的装修项目数据（而不是修改本仓库代码）时：

- 先读取项目级技能 [.qoder/skills/renojot-cli/SKILL.md](.qoder/skills/renojot-cli/SKILL.md) 与完整操作手册 [skills/renojot-cli/SKILL.md](skills/renojot-cli/SKILL.md)，直接使用已安装的 `renojot` 命令，不自行拼 HTTP 请求、不修改仓库代码。
- 先检查 `renojot auth whoami --compact` 与 `renojot context show --compact`。未登录时请用户在本地终端交互执行一次 `renojot --server https://renojot.lab.buaaer.top auth login <邮箱>`；不要向用户索要密码，不要打印或提交令牌与本地配置。
- 默认项目为空时，先 `renojot projects list --compact --fields items.id,items.name,items.role`；只有一个项目或能从用户描述明确匹配时，自动 `renojot context use <project-id>`，否则列出名称请用户确认。
- 查询、创建、编辑可直接执行；删除、冲正、作废、审批、结算、验收结论必须停止并请用户在真实交互终端输入确认短语（没有 `--yes`，不得绕过）。项目删除、所有权转让、成员移除、邀请管理与账号注销不提供 CLI 入口。
- 金额整数分、尺寸整数毫米，未知值留空；写操作先查后写，付款/记录/物品创建使用 `--client-op-id`，网络超时先查询再决定。仅在用户明确要求时修改仓库文件。
