package contextcmd

import (
	"net/http"

	"github.com/Extra2001/renojot/cli/internal/core"
	"github.com/spf13/cobra"
)

// New builds the local default-project context command group.
func New(app *core.App) *cobra.Command {
	cmd := &cobra.Command{
		Use:   "context",
		Short: "默认项目上下文（按服务器保存）",
		Long:  "保存当前服务器的默认项目 id。设置后，所有以 <project-id> 开头的业务命令都可以省略第一个项目参数，显式传入项目 id 时仍以显式值为准。",
	}
	cmd.AddCommand(newUseCmd(app), newShowCmd(app), newClearCmd(app))
	return cmd
}

func newUseCmd(app *core.App) *cobra.Command {
	cmd := &cobra.Command{
		Use:     "use <project-id>",
		Short:   "设置当前服务器的默认项目",
		Long:    "校验当前账号可访问该项目后，把项目 id 与名称保存到当前服务器对应的本地配置。",
		Args:    core.ExactArgs(1),
		Example: "  renojot context use p_123\n  renojot context show\n  renojot records list --limit 10",
		RunE: func(cmd *cobra.Command, args []string) error {
			server, err := app.ServerURL()
			if err != nil {
				return err
			}
			data, err := app.DoJSON(http.MethodGet, core.APIPath("projects", args[0]), nil)
			if err != nil {
				return err
			}
			projectName := ""
			if m, ok := data.(map[string]any); ok {
				projectName = core.StringValue(m, "name")
			}
			if app.DryRun {
				return app.Emit(map[string]any{
					"dryRun":      true,
					"server":      server,
					"projectId":   args[0],
					"projectName": projectName,
				})
			}
			if err := app.SetProjectContext(args[0], projectName); err != nil {
				return err
			}
			return app.Emit(map[string]any{
				"server":      server,
				"projectId":   args[0],
				"projectName": projectName,
				"configPath":  app.ConfigFilePath(),
			})
		},
	}
	core.MarkPermission(cmd, "local")
	return cmd
}

func newShowCmd(app *core.App) *cobra.Command {
	cmd := &cobra.Command{
		Use:     "show",
		Short:   "查看当前服务器的默认项目",
		Args:    core.ExactArgs(0),
		Example: "  renojot context show",
		RunE: func(cmd *cobra.Command, args []string) error {
			server, err := app.ServerURL()
			if err != nil {
				return err
			}
			p, err := app.ActiveProfile()
			if err != nil {
				return err
			}
			return app.Emit(map[string]any{
				"server":      server,
				"projectId":   p.ProjectID,
				"projectName": p.ProjectName,
				"hasContext":  p.ProjectID != "",
				"configPath":  app.ConfigFilePath(),
			})
		},
	}
	core.MarkPermission(cmd, "read")
	return cmd
}

func newClearCmd(app *core.App) *cobra.Command {
	cmd := &cobra.Command{
		Use:     "clear",
		Short:   "清除当前服务器的默认项目",
		Args:    core.ExactArgs(0),
		Example: "  renojot context clear",
		RunE: func(cmd *cobra.Command, args []string) error {
			server, err := app.ServerURL()
			if err != nil {
				return err
			}
			if app.DryRun {
				return app.Emit(map[string]any{"dryRun": true, "cleared": true, "server": server})
			}
			if err := app.ClearProjectContext(); err != nil {
				return err
			}
			return app.Emit(map[string]any{"cleared": true, "server": server, "configPath": app.ConfigFilePath()})
		},
	}
	core.MarkPermission(cmd, "local")
	return cmd
}
