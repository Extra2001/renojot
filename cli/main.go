package main

import (
	"errors"
	"os"

	"github.com/Extra2001/renojot/cli/internal/cmd/auth"
	"github.com/Extra2001/renojot/cli/internal/cmd/export"
	"github.com/Extra2001/renojot/cli/internal/cmd/files"
	"github.com/Extra2001/renojot/cli/internal/cmd/finance"
	"github.com/Extra2001/renojot/cli/internal/cmd/items"
	"github.com/Extra2001/renojot/cli/internal/cmd/projects"
	"github.com/Extra2001/renojot/cli/internal/cmd/records"
	"github.com/Extra2001/renojot/cli/internal/cmd/site"
	"github.com/Extra2001/renojot/cli/internal/core"
	"github.com/spf13/cobra"
)

func newRootCmd(app *core.App) *cobra.Command {
	root := &cobra.Command{
		Use:           "renojot",
		Short:         "新家记 RenoJot 命令行工具（面向业主与 AI Agent）",
		Long:          "通过 RenoJot HTTP API 管理装修项目、现场记录、采购物品、账本合同与施工验收。\n\n所有命令默认输出格式化 JSON；错误以 JSON 写入 stderr 并返回非零退出码。\n写入类命令支持 --dry-run（只打印请求，不发送，密码等敏感字段自动脱敏）；\n删除、冲正、作废、审批等不可逆操作需加 --yes。",
		Version:       core.Version,
		SilenceUsage:  true,
		SilenceErrors: true,
	}
	core.AddGlobalFlags(root, app)

	root.AddCommand(
		auth.New(app),
		auth.NewHealth(app),
		projects.New(app),
		records.New(app),
		items.New(app),
		finance.NewBudget(app),
		finance.NewTransactions(app),
		finance.NewContracts(app),
		site.NewStages(app),
		site.NewTasks(app),
		site.NewInspections(app),
		site.NewIssues(app),
		export.New(app),
		files.New(app),
	)
	return root
}

func main() {
	app := core.NewApp()
	root := newRootCmd(app)
	if err := root.Execute(); err != nil {
		if errors.Is(err, core.ErrDryRun) {
			os.Exit(0)
		}
		os.Exit(core.WriteError(app.Err, err))
	}
}
