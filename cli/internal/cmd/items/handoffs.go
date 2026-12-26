package items

import (
	"net/http"

	"github.com/Extra2001/renojot/cli/internal/core"
	"github.com/spf13/cobra"
)

func newHandoffCmd(app *core.App) *cobra.Command {
	cmd := &cobra.Command{
		Use:   "handoff",
		Short: "安装交底卡管理",
		Long:  "生成安装交底卡快照并更新交底状态。交底卡仅包含安装所需参数，不包含价格、预算、住址、订单或付款信息。",
	}
	cmd.AddCommand(
		newHandoffCreateCmd(app),
		newHandoffUpdateCmd(app),
	)
	return cmd
}

func newHandoffCreateCmd(app *core.App) *cobra.Command {
	var candidateID, paramSource, recipientName string
	cmd := &cobra.Command{
		Use:   "create <project-id> <item-id>",
		Short: "生成安装交底卡",
		Long: "为物品生成一版安装交底卡快照（版本号递增）。无可选字段时发送空对象 {}；\n" +
			"--candidate-id 不传时使用物品当前选定型号；--param-source 默认“厂家参数与定制核对”。",
		Args: core.ExactArgs(2),
		Example: "  renojot items handoff create p_123 it_456\n" +
			"  renojot items handoff create p_123 it_456 --candidate-id c_789 --recipient-name 王工 --param-source 厂家手册",
		RunE: func(cmd *cobra.Command, args []string) error {
			body := map[string]any{}
			core.SetIfChanged(cmd, body, "candidate-id", "candidateId", candidateID)
			core.SetIfChanged(cmd, body, "param-source", "paramSource", paramSource)
			core.SetIfChanged(cmd, body, "recipient-name", "recipientName", recipientName)
			data, err := app.DoJSON(http.MethodPost, core.APIPath("projects", args[0], "items", args[1], "handoffs"), body)
			if err != nil {
				return err
			}
			return app.Emit(data)
		},
	}
	cmd.Flags().StringVar(&candidateID, "candidate-id", "", "候选型号 id（选填，默认物品已选型号）")
	cmd.Flags().StringVar(&paramSource, "param-source", "", "参数来源说明（选填）")
	cmd.Flags().StringVar(&recipientName, "recipient-name", "", "接收人姓名（选填）")
	return cmd
}

func newHandoffUpdateCmd(app *core.App) *cobra.Command {
	var action, recipientName string
	cmd := &cobra.Command{
		Use:   "update <project-id> <item-id> <handoff-id>",
		Short: "更新交底卡状态",
		Long: "把交底卡标记为已发送或已确认。--action 仅支持 mark_sent / mark_confirmed；\n" +
			"mark_confirmed 时若尚未发送会自动补记发送时间。",
		Args: core.ExactArgs(3),
		Example: "  renojot items handoff update p_123 it_456 h_789 --action mark_sent --recipient-name 王工\n" +
			"  renojot items handoff update p_123 it_456 h_789 --action mark_confirmed",
		RunE: func(cmd *cobra.Command, args []string) error {
			if err := core.RequireFlags(cmd, "action"); err != nil {
				return err
			}
			body := map[string]any{"action": action}
			core.SetIfChanged(cmd, body, "recipient-name", "recipientName", recipientName)
			data, err := app.DoJSON(http.MethodPatch, core.APIPath("projects", args[0], "items", args[1], "handoffs", args[2]), body)
			if err != nil {
				return err
			}
			return app.Emit(data)
		},
	}
	cmd.Flags().StringVar(&action, "action", "", "状态动作：mark_sent / mark_confirmed（必填）")
	cmd.Flags().StringVar(&recipientName, "recipient-name", "", "接收人姓名（选填，仅显式传入时发送）")
	core.EnumFlag(cmd, "action", "mark_sent", "mark_confirmed")
	return cmd
}

func newLinkCmd(app *core.App) *cobra.Command {
	cmd := &cobra.Command{
		Use:   "link",
		Short: "现场记录与物品/候选关联",
		Long:  "创建或删除现场记录到物品（item）或候选型号（candidate）的关联。记录与目标须同属当前项目；重复创建同一关联为幂等操作。",
	}
	cmd.AddCommand(
		newLinkCreateCmd(app),
		newLinkDeleteCmd(app),
	)
	return cmd
}

func newLinkCreateCmd(app *core.App) *cobra.Command {
	var recordID, targetType, targetID string
	cmd := &cobra.Command{
		Use:   "create <project-id>",
		Short: "创建记录关联（幂等）",
		Long: "把现场记录关联到物品或候选型号。--target-type 仅支持 item / candidate；\n" +
			"同一记录与同一目标重复关联时服务端幂等返回已有结果。",
		Args: core.ExactArgs(1),
		Example: "  renojot items link create p_123 --record-id r_456 --target-type item --target-id it_789\n" +
			"  renojot items link create p_123 --record-id r_456 --target-type candidate --target-id c_789",
		RunE: func(cmd *cobra.Command, args []string) error {
			if err := core.RequireFlags(cmd, "record-id", "target-type", "target-id"); err != nil {
				return err
			}
			body := map[string]any{
				"recordId":   recordID,
				"targetType": targetType,
				"targetId":   targetID,
			}
			data, err := app.DoJSON(http.MethodPost, core.APIPath("projects", args[0], "record-links"), body)
			if err != nil {
				return err
			}
			return app.Emit(data)
		},
	}
	cmd.Flags().StringVar(&recordID, "record-id", "", "现场记录 id（必填）")
	cmd.Flags().StringVar(&targetType, "target-type", "", "关联目标类型：item / candidate（必填）")
	cmd.Flags().StringVar(&targetID, "target-id", "", "关联目标 id（必填）")
	core.EnumFlag(cmd, "target-type", "item", "candidate")
	return cmd
}

func newLinkDeleteCmd(app *core.App) *cobra.Command {
	cmd := &cobra.Command{
		Use:   "delete <project-id> <link-id>",
		Short: "删除记录关联",
		Long: "取消现场记录与物品或候选型号的关联，不可恢复。\n" +
			"执行前会在交互式终端展示将删除的关联并要求输入 DELETE 确认；" +
			"--dry-run 仅预览将发送的删除请求，不执行删除且无需确认。",
		Args: core.ExactArgs(2),
		Example: "  renojot items link delete p_123 l_456\n" +
			"  renojot items link delete p_123 l_456 --dry-run",
		RunE: func(cmd *cobra.Command, args []string) error {
			projectID, linkID := args[0], args[1]
			if !app.DryRun {
				details := []string{
					"项目: " + projectID,
					"关联: " + linkID,
					"影响: 将删除现场记录与物品或候选型号的关联，不可恢复",
				}
				if err := app.RequireHumanConfirm("删除记录关联", "DELETE", details...); err != nil {
					return err
				}
			}
			data, err := app.DoJSON(http.MethodDelete, core.APIPath("projects", projectID, "record-links", linkID), nil)
			if err != nil {
				return err
			}
			return app.Emit(data)
		},
	}
	core.MarkHumanConfirm(cmd, "DELETE")
	return cmd
}
