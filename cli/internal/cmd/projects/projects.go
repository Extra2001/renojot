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
		Long:  "查询与创建装修项目，管理成员、邀请码、所有权转让、存储配额和操作日志。",
	}
	cmd.AddCommand(
		newListCmd(app),
		newGetCmd(app),
		newCreateCmd(app),
		newUpdateCmd(app),
		newDeleteCmd(app),
		newMembersCmd(app),
		newRemoveMemberCmd(app),
		newInvitationsCmd(app),
		newInviteCmd(app),
		newRevokeInvitationCmd(app),
		newPreviewInvitationCmd(app),
		newAcceptInvitationCmd(app),
		newTransferCmd(app),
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

func newDeleteCmd(app *core.App) *cobra.Command {
	var confirmName string
	cmd := &cobra.Command{
		Use:   "delete <project-id>",
		Short: "永久删除项目（仅所有者）",
		Long:  "需要 --confirm-name 与项目当前名称完全一致，并加 --yes 确认。删除会级联移除项目下全部数据，不可恢复。",
		Args:  core.ExactArgs(1),
		Example: "  renojot projects delete p_123 --confirm-name 我的新家 --yes\n" +
			"  renojot projects delete p_123 --confirm-name 我的新家 --dry-run",
		RunE: func(cmd *cobra.Command, args []string) error {
			if err := core.RequireFlags(cmd, "confirm-name"); err != nil {
				return err
			}
			if err := app.RequireConfirm("永久删除项目"); err != nil {
				return err
			}
			data, err := app.CallJSON(http.MethodDelete, core.APIPath("projects", args[0]),
				map[string]any{"confirmName": confirmName}, nil)
			if err != nil {
				return err
			}
			return app.Emit(data)
		},
	}
	cmd.Flags().StringVar(&confirmName, "confirm-name", "", "重复输入项目名称以确认（必填）")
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

func newRemoveMemberCmd(app *core.App) *cobra.Command {
	return &cobra.Command{
		Use:     "remove-member <project-id> <member-id>",
		Short:   "移除项目成员（所有者或家庭管理员）",
		Long:    "移除成员会立即撤销其权限；不可移除所有者。需要 --yes 确认。",
		Args:    core.ExactArgs(2),
		Example: "  renojot projects remove-member p_123 m_456 --yes",
		RunE: func(cmd *cobra.Command, args []string) error {
			if err := app.RequireConfirm("移除项目成员"); err != nil {
				return err
			}
			data, err := app.DoJSON(http.MethodDelete, core.APIPath("projects", args[0], "members", args[1]), nil)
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

func newInviteCmd(app *core.App) *cobra.Command {
	var role string
	var ttlHours int
	cmd := &cobra.Command{
		Use:   "invite <project-id>",
		Short: "创建邀请码",
		Long:  "创建一次性邀请码，明文 code 仅在本次响应中返回一次。默认角色 family_admin、有效期 24 小时（最长 168）。",
		Args:  core.ExactArgs(1),
		Example: "  renojot projects invite p_123\n" +
			"  renojot projects invite p_123 --role collaborator --ttl-hours 48",
		RunE: func(cmd *cobra.Command, args []string) error {
			body := map[string]any{}
			core.SetIfChanged(cmd, body, "role", "role", role)
			core.SetIfChanged(cmd, body, "ttl-hours", "ttlHours", ttlHours)
			data, err := app.DoJSON(http.MethodPost, core.APIPath("projects", args[0], "invitations"), body)
			if err != nil {
				return err
			}
			return app.Emit(data)
		},
	}
	cmd.Flags().StringVar(&role, "role", "", "邀请角色：family_admin / collaborator / guest（选填，默认 family_admin）")
	cmd.Flags().IntVar(&ttlHours, "ttl-hours", 0, "有效期小时数（选填，默认 24，最大 168）")
	return cmd
}

func newRevokeInvitationCmd(app *core.App) *cobra.Command {
	return &cobra.Command{
		Use:     "revoke-invitation <project-id> <invitation-id>",
		Short:   "撤销邀请码",
		Long:    "撤销未使用的邀请码；已使用会返回 invitation_used。需要 --yes 确认。",
		Args:    core.ExactArgs(2),
		Example: "  renojot projects revoke-invitation p_123 inv_456 --yes",
		RunE: func(cmd *cobra.Command, args []string) error {
			if err := app.RequireConfirm("撤销邀请码"); err != nil {
				return err
			}
			data, err := app.DoJSON(http.MethodPost, core.APIPath("projects", args[0], "invitations", args[1], "revoke"), nil)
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

func newAcceptInvitationCmd(app *core.App) *cobra.Command {
	var code string
	cmd := &cobra.Command{
		Use:     "accept-invitation",
		Short:   "接受邀请加入项目",
		Long:    "使用邀请码加入项目；已是活跃成员会返回 already_member。加入后请用 projects list 查看项目。",
		Args:    core.ExactArgs(0),
		Example: "  renojot projects accept-invitation --code ABCD-1234",
		RunE: func(cmd *cobra.Command, args []string) error {
			if err := core.RequireFlags(cmd, "code"); err != nil {
				return err
			}
			data, err := app.DoJSON(http.MethodPost, core.APIPath("invitations", "accept"),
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

func newTransferCmd(app *core.App) *cobra.Command {
	var targetMemberID string
	cmd := &cobra.Command{
		Use:     "transfer <project-id>",
		Short:   "转让项目所有权（仅所有者）",
		Long:    "把所有权转让给指定家庭管理员（成员记录 id，不是用户 id）。需要 --yes 确认。",
		Args:    core.ExactArgs(1),
		Example: "  renojot projects transfer p_123 --target-member-id m_456 --yes",
		RunE: func(cmd *cobra.Command, args []string) error {
			if err := core.RequireFlags(cmd, "target-member-id"); err != nil {
				return err
			}
			if err := app.RequireConfirm("转让项目所有权"); err != nil {
				return err
			}
			data, err := app.DoJSON(http.MethodPost, core.APIPath("projects", args[0], "transfer-ownership"),
				map[string]any{"targetMemberId": targetMemberID})
			if err != nil {
				return err
			}
			return app.Emit(data)
		},
	}
	cmd.Flags().StringVar(&targetMemberID, "target-member-id", "", "目标成员的成员记录 id（必填，须为活跃 family_admin）")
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
