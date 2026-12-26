package root

import (
	"fmt"
	"strings"

	"github.com/Extra2001/renojot/cli/internal/cmd/auth"
	contextcmd "github.com/Extra2001/renojot/cli/internal/cmd/context"
	"github.com/Extra2001/renojot/cli/internal/cmd/export"
	"github.com/Extra2001/renojot/cli/internal/cmd/files"
	"github.com/Extra2001/renojot/cli/internal/cmd/finance"
	"github.com/Extra2001/renojot/cli/internal/cmd/items"
	"github.com/Extra2001/renojot/cli/internal/cmd/projects"
	"github.com/Extra2001/renojot/cli/internal/cmd/records"
	"github.com/Extra2001/renojot/cli/internal/cmd/schema"
	"github.com/Extra2001/renojot/cli/internal/cmd/site"
	"github.com/Extra2001/renojot/cli/internal/core"
	"github.com/spf13/cobra"
)

// Build assembles the full command tree, schema introspection, and default-project argument support.
func Build(app *core.App) *cobra.Command {
	root := &cobra.Command{
		Use:           "renojot",
		Short:         "新家记 RenoJot 命令行工具（面向业主与 AI Agent）",
		Long:          "通过 RenoJot HTTP API 管理装修项目、现场记录、采购物品、账本合同与施工验收。\n\n所有命令默认输出格式化 JSON；错误以 JSON 写入 stderr 并返回非零退出码。\n写入类命令支持 --dry-run（只打印请求，不发送，敏感字段自动脱敏）；\n删除、冲正、作废、审批、结算等操作必须在真实交互终端人工确认（不支持 --yes）。",
		Version:       core.Version,
		SilenceUsage:  true,
		SilenceErrors: true,
	}
	core.AddGlobalFlags(root, app)
	root.AddCommand(
		auth.New(app),
		auth.NewHealth(app),
		contextcmd.New(app),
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
	root.AddCommand(schema.New(app, root))
	wrapProjectArgs(app, root)
	return root
}

func wrapProjectArgs(app *core.App, root *cobra.Command) {
	for _, cmd := range root.Commands() {
		wrapCommandTree(app, cmd)
	}
}

func wrapCommandTree(app *core.App, cmd *cobra.Command) {
	for _, child := range cmd.Commands() {
		wrapCommandTree(app, child)
	}
	if cmd.RunE == nil {
		return
	}
	placeholders := usePlaceholders(cmd.Use)
	if len(placeholders) == 0 || placeholders[0] != "project-id" {
		return
	}
	n := len(placeholders)
	origArgs := cmd.Args
	origRunE := cmd.RunE
	cmd.Args = func(c *cobra.Command, args []string) error {
		resolved, err := resolveProjectArgs(app, c, args, n)
		if err != nil {
			return err
		}
		if origArgs != nil {
			return origArgs(c, resolved)
		}
		return nil
	}
	cmd.RunE = func(c *cobra.Command, args []string) error {
		resolved, err := resolveProjectArgs(app, c, args, n)
		if err != nil {
			return err
		}
		return origRunE(c, resolved)
	}
}

func usePlaceholders(use string) []string {
	fields := strings.Fields(use)
	out := make([]string, 0, len(fields))
	for _, f := range fields {
		if strings.HasPrefix(f, "<") && strings.HasSuffix(f, ">") {
			out = append(out, strings.TrimSuffix(strings.TrimPrefix(f, "<"), ">"))
		}
	}
	return out
}

func resolveProjectArgs(app *core.App, cmd *cobra.Command, args []string, n int) ([]string, error) {
	if len(args) == n {
		return args, nil
	}
	if len(args) == n-1 {
		projectID, err := app.ContextProjectID()
		if err != nil {
			return nil, err
		}
		if projectID == "" {
			return nil, core.UsageError("missing_project", fmt.Sprintf("缺少 <project-id>：请显式传入项目 id，或先运行 renojot context use <project-id> 设置默认项目。用法: %s", cmd.UseLine()))
		}
		resolved := make([]string, 0, n)
		resolved = append(resolved, projectID)
		resolved = append(resolved, args...)
		return resolved, nil
	}
	return nil, core.UsageError("invalid_args", fmt.Sprintf("需要 %d 个位置参数（已设置默认项目时可省略第一个项目参数），实际 %d 个。用法: %s", n, len(args), cmd.UseLine()))
}
