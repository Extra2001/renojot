---
name: renojot-cli
description: Operate the user's RenoJot home-renovation project from this workspace through the installed `renojot` CLI — query and update records, procurement items, budget, transactions, contracts, site stages, inspections, issues and exports, and stop for human TTY confirmation before destructive actions. Use whenever the user asks to check, record, plan or update their own RenoJot project data rather than change this repository's code.
---

# 在当前工作区操作 RenoJot 项目

本工作区已安装 `renojot` v0.2.0（`~/.local/bin/renojot`，在 PATH 中）。操作真实装修项目时，直接使用该 CLI，不要自己拼 HTTP 请求、不要修改仓库代码。

开始前先完整阅读仓库中的通用操作手册 `skills/renojot-cli/SKILL.md`，并遵循其中的命令发现、输出字段、幂等、并发与安全规则。

## 工作区默认约定

- 生产服务端：`https://renojot.lab.buaaer.top`
- 登录令牌与默认项目只保存在仓库外的本地 CLI 配置中（权限 `0600`）。绝不读取、打印、提交配置文件或令牌；不要向用户索要密码。
- 操作前先检查状态：

```bash
renojot --server https://renojot.lab.buaaer.top health --compact
renojot --server https://renojot.lab.buaaer.top auth whoami --compact
renojot --server https://renojot.lab.buaaer.top context show --compact
```

## 未登录时

如果返回 `not_logged_in` / `unauthorized`，不要继续业务操作，也不要尝试绕过。请用户在本机终端一次性运行并交互输入密码（密码不会进入聊天或仓库）：

```bash
renojot --server https://renojot.lab.buaaer.top auth login <用户的邮箱>
```

登录成功后，继续后续步骤。

## 默认项目

如果 `context show` 没有默认项目：

1. 运行 `renojot --server https://renojot.lab.buaaer.top projects list --compact --fields items.id,items.name,items.role`。
2. 只有一个项目，或能从用户描述中明确匹配一个项目时，自动执行 `renojot --server https://renojot.lab.buaaer.top context use <project-id>`，无需再问用户。
3. 有多个且无法判断时，列出项目名称并请用户选择。

设置后，业务命令可省略第一个 `<project-id>`；用户明确给出其他项目时以显式参数为准。

## 日常操作方式

- 先查后写；更新前读取 `revision` 并传 `--expected-revision`。
- 使用 `--compact` 和 `--fields` 减少输出；不要一次拉取无关大字段。
- 查询、创建、编辑、关联、导入、导出可直接执行；写操作可先用 `--dry-run --compact` 核对。
- 删除、删除附件、冲正、到账、作废、审批、结算、复验/带瑕疵交付必须在真实交互终端由人工输入确认短语。遇到 `confirmation_required` / `confirmation_denied` 立即停止，把具体命令告诉用户请其到终端执行；禁止模拟终端输入，禁止使用不存在的 `--yes` 或管道绕过。
- 项目删除、所有权转让、移除成员、邀请管理、账号注销没有 CLI 入口，不要尝试调用后台或 HTTP 替代。
- 金额一律整数分（`--*-cents`），尺寸一律整数毫米（`--*-mm`），未知字段不要编造；候选型号未核实信息保持 `infoVerified=false`。
- 付款/记录/物品创建使用稳定且唯一的 `--client-op-id`；网络超时后不要盲目重试，先查询现状。
- 不修改本仓库文件（除非用户明确要求开发代码）；操作结束后简洁汇报项目、对象 id、关键结果和未完成项。
