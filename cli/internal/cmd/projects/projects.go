package projects

import (
	"net/http"

	"github.com/Extra2001/renojot/cli/internal/core"
	"github.com/spf13/cobra"
)

// New builds the projects command group.
func New(app *core.App) *cobra.Command {
	cmd := &cobra.Command{
		Use:   "projects",
		Short: "项目、成员、邀请与配额",
		Long:  "查询与创建装修项目，查看成员、邀请列表与邀请码预览、存储配额和操作日志。",
	}
	cmd.AddCommand(
		newListCmd(app),
		newGetCmd(app),
		newCreateCmd(app),
		newUpdateCmd(app),
		newMembersCmd(app),
		newInvitationsCmd(app),
		newPreviewInvitationCmd(app),
		newQuotaCmd(app),
		newAuditLogsCmd(app),
	)
	return cmd
}

func newListCmd(app *core.App) *cobra.Command {
	return &cobra.Command{
		Use:     "list",
		Short:   "列出当前账号参与的项目",
		Args:    core.ExactArgs(0),
		Example: "  renojot projects list",
		RunE: func(cmd *cobra.Command, args []string) error {
			data, err := app.DoJSON(http.MethodGet, core.APIPath("projects"), nil)
			if err != nil {
				return err
			}
			return app.Emit(data)
		},
	}
}

func newGetCmd(app *core.App) *cobra.Command {
	return &cobra.Command{
		Use:     "get <project-id>",
		Short:   "查看项目详情",
		Args:    core.ExactArgs(1),
		Example: "  renojot projects get p_123",
		RunE: func(cmd *cobra.Command, args []string) error {
			data, err := app.DoJSON(http.MethodGet, core.APIPath("projects", args[0]), nil)
			if err != nil {
				return err
			}
			return app.Emit(data)
		},
	}
}

func newCreateCmd(app *core.App) *cobra.Command {
	var name, currency, timezone string
	cmd := &cobra.Command{
		Use:     "create",
		Short:   "创建项目",
		Long:    "创建装修项目，创建者自动成为所有者。默认币种 CNY、时区 Asia/Shanghai。",
		Args:    core.ExactArgs(0),
		Example: "  renojot projects create --name 我的新家\n  renojot projects create --name 我的新家 --timezone Asia/Shanghai",
		RunE: func(cmd *cobra.Command, args []string) error {
			if err := core.RequireFlags(cmd, "name"); err != nil {
				return err
			}
			body := map[string]any{"name": name}
			core.SetIfChanged(cmd, body, "currency", "currency", currency)
			core.SetIfChanged(cmd, body, "timezone", "timezone", timezone)
			data, err := app.DoJSON(http.MethodPost, core.APIPath("projects"), body)
			if err != nil {
				return err
			}
			return app.Emit(data)
		},
	}
	cmd.Flags().StringVar(&name, "name", "", "项目名称（必填，1-120 字）")
	cmd.Flags().StringVar(&currency, "currency", "", "币种（选填，默认 CNY）")
	cmd.Flags().StringVar(&timezone, "timezone", "", "时区（选填，默认 Asia/Shanghai）")
	return cmd
}

func newUpdateCmd(app *core.App) *cobra.Command {
	var name string
	cmd := &cobra.Command{
		Use:     "update <project-id>",
		Short:   "重命名项目（仅所有者）",
		Args:    core.ExactArgs(1),
		Example: "  renojot projects update p_123 --name 新名称",
		RunE: func(cmd *cobra.Command, args []string) error {
			if err := core.RequireFlags(cmd, "name"); err != nil {
				return err
			}
			data, err := app.DoJSON(http.MethodPatch, core.APIPath("projects", args[0]),
				map[string]any{"name": name})
			if err != nil {
				return err
			}
			return app.Emit(data)
		},
	}
	cmd.Flags().StringVar(&name, "name", "", "新的项目名称（必填，1-120 字）")
	return cmd
}

func newMembersCmd(app *core.App) *cobra.Command {
	return &cobra.Command{
		Use:     "members <project-id>",
		Short:   "列出项目成员",
		Args:    core.ExactArgs(1),
		Example: "  renojot projects members p_123",
		RunE: func(cmd *cobra.Command, args []string) error {
			data, err := app.DoJSON(http.MethodGet, core.APIPath("projects", args[0], "members"), nil)
			if err != nil {
				return err
			}
			return app.Emit(data)
		},
	}
}

func newInvitationsCmd(app *core.App) *cobra.Command {
	return &cobra.Command{
		Use:     "invitations <project-id>",
		Short:   "列出项目邀请（最新 50 条，不含明文邀请码）",
		Args:    core.ExactArgs(1),
		Example: "  renojot projects invitations p_123",
		RunE: func(cmd *cobra.Command, args []string) error {
			data, err := app.DoJSON(http.MethodGet, core.APIPath("projects", args[0], "invitations"), nil)
			if err != nil {
				return err
			}
			return app.Emit(data)
		},
	}
}

func newPreviewInvitationCmd(app *core.App) *cobra.Command {
	var code string
	cmd := &cobra.Command{
		Use:     "preview-invitation",
		Short:   "预览邀请码信息",
		Args:    core.ExactArgs(0),
		Example: "  renojot projects preview-invitation --code ABCD-1234",
		RunE: func(cmd *cobra.Command, args []string) error {
			if err := core.RequireFlags(cmd, "code"); err != nil {
				return err
			}
			data, err := app.DoJSON(http.MethodPost, core.APIPath("invitations", "preview"),
				map[string]any{"code": code})
			if err != nil {
				return err
			}
			return app.Emit(data)
		},
	}
	cmd.Flags().StringVar(&code, "code", "", "邀请码（必填）")
	return cmd
}

func newQuotaCmd(app *core.App) *cobra.Command {
	return &cobra.Command{
		Use:     "quota <project-id>",
		Short:   "查看附件存储配额",
		Args:    core.ExactArgs(1),
		Example: "  renojot projects quota p_123",
		RunE: func(cmd *cobra.Command, args []string) error {
			data, err := app.DoJSON(http.MethodGet, core.APIPath("projects", args[0], "quota"), nil)
			if err != nil {
				return err
			}
			return app.Emit(data)
		},
	}
}

func newAuditLogsCmd(app *core.App) *cobra.Command {
	return &cobra.Command{
		Use:     "audit-logs <project-id>",
		Short:   "查看项目操作日志（最新 100 条）",
		Args:    core.ExactArgs(1),
		Example: "  renojot projects audit-logs p_123",
		RunE: func(cmd *cobra.Command, args []string) error {
			data, err := app.DoJSON(http.MethodGet, core.APIPath("projects", args[0], "audit-logs"), nil)
			if err != nil {
				return err
			}
			return app.Emit(data)
		},
	}
}
