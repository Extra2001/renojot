package site

import (
	"net/http"
	"net/url"
	"strings"

	"github.com/Extra2001/renojot/cli/internal/core"
	"github.com/spf13/cobra"
)

// NewInspections builds the inspections command group.
func NewInspections(app *core.App) *cobra.Command {
	cmd := &cobra.Command{
		Use:   "inspections",
		Short: "施工验收与复验记录",
		Long:  "管理施工验收检查项：列出、新增、更新和删除。\n验收结论为 pending / pass / fail / na；可见范围 family / shared。\n复验记录独立新增（isReinspection + parentInspectionId），原验收记录不会被覆盖；删除原记录会解除子记录的父关联。\n列表对成员可见，写操作仅家庭成员。",
	}
	cmd.AddCommand(
		newInspectionsListCmd(app),
		newInspectionsCreateCmd(app),
		newInspectionsUpdateCmd(app),
		newInspectionsDeleteCmd(app),
	)
	return cmd
}

func newInspectionsListCmd(app *core.App) *cobra.Command {
	var stageName, roomName string
	cmd := &cobra.Command{
		Use:   "list <project-id>",
		Short: "列出项目验收记录",
		Long: "列出项目验收记录（外部成员仅返回 shared 记录），按创建时间倒序。\n" +
			"--stage 按阶段名称精确过滤；--room 按房间名称精确过滤。",
		Args: core.ExactArgs(1),
		Example: "  renojot inspections list p_123\n" +
			"  renojot inspections list p_123 --stage 水电 --room 厨房",
		RunE: func(cmd *cobra.Command, args []string) error {
			q := url.Values{}
			if strings.TrimSpace(stageName) != "" {
				q.Set("stageName", strings.TrimSpace(stageName))
			}
			if strings.TrimSpace(roomName) != "" {
				q.Set("roomName", strings.TrimSpace(roomName))
			}
			data, err := app.CallJSON(http.MethodGet, core.APIPath("projects", args[0], "inspections"), nil, &core.CallOptions{Query: q})
			if err != nil {
				return err
			}
			return app.Emit(data)
		},
	}
	cmd.Flags().StringVar(&stageName, "stage", "", "阶段名称 stageName（选填，精确匹配）")
	cmd.Flags().StringVar(&roomName, "room", "", "房间名称 roomName（选填，精确匹配）")
	return cmd
}

func newInspectionsCreateCmd(app *core.App) *cobra.Command {
	var stageName, title, roomName, wallLabel, result, parentInspectionID, recordID, visibility, notes string
	var isReinspection bool
	cmd := &cobra.Command{
		Use:   "create <project-id>",
		Short: "新增验收检查项",
		Long: "新增验收检查项。--stage 与 --title 必填；--result 取值 pending / pass / fail / na（默认 pending）；\n" +
			"--visibility 取值 family / shared（默认 shared）。共享验收项不能关联仅家庭可见的私密记录（会返回 visibility_mismatch）。\n" +
			"提供 --parent-inspection-id 或 --is-reinspection=true 时标记为复验记录。仅家庭成员可调用。",
		Args: core.ExactArgs(1),
		Example: "  renojot inspections create p_123 --stage 水电 --title 水电管线打压测试\n" +
			"  renojot inspections create p_123 --stage 防水 --title 闭水试验复验 --is-reinspection --parent-inspection-id ins_1 --result pass",
		RunE: func(cmd *cobra.Command, args []string) error {
			if err := core.RequireFlags(cmd, "stage", "title"); err != nil {
				return err
			}
			body := map[string]any{
				"stageName": stageName,
				"title":     title,
			}
			core.SetIfChanged(cmd, body, "room", "roomName", roomName)
			core.SetIfChanged(cmd, body, "wall", "wallLabel", wallLabel)
			core.SetIfChanged(cmd, body, "result", "result", result)
			core.SetIfChanged(cmd, body, "is-reinspection", "isReinspection", isReinspection)
			core.SetIfChanged(cmd, body, "parent-inspection-id", "parentInspectionId", parentInspectionID)
			core.SetIfChanged(cmd, body, "record-id", "recordId", recordID)
			core.SetIfChanged(cmd, body, "visibility", "visibility", visibility)
			core.SetIfChanged(cmd, body, "notes", "notes", notes)
			data, err := app.DoJSON(http.MethodPost, core.APIPath("projects", args[0], "inspections"), body)
			if err != nil {
				return err
			}
			return app.Emit(data)
		},
	}
	cmd.Flags().StringVar(&stageName, "stage", "", "阶段名称 stageName（必填）")
	cmd.Flags().StringVar(&title, "title", "", "验收检查项名称（必填）")
	cmd.Flags().StringVar(&roomName, "room", "", "房间名称 roomName（选填）")
	cmd.Flags().StringVar(&wallLabel, "wall", "", "墙面/部位标识 wallLabel（选填）")
	cmd.Flags().StringVar(&result, "result", "", "验收结论：pending / pass / fail / na（选填，默认 pending）")
	cmd.Flags().BoolVar(&isReinspection, "is-reinspection", false, "是否为复验记录（选填，可显式传 false）")
	cmd.Flags().StringVar(&parentInspectionID, "parent-inspection-id", "", "原验收记录 id（选填）")
	cmd.Flags().StringVar(&recordID, "record-id", "", "关联现场记录 id（选填，须属于当前项目）")
	cmd.Flags().StringVar(&visibility, "visibility", "", "可见范围：family / shared（选填，默认 shared）")
	cmd.Flags().StringVar(&notes, "notes", "", "备注（选填）")
	core.EnumFlag(cmd, "result", "pending", "pass", "fail", "na")
	core.EnumFlag(cmd, "visibility", "family", "shared")
	return cmd
}

func newInspectionsUpdateCmd(app *core.App) *cobra.Command {
	var stageName, title, result, recordID, roomName, wallLabel, notes string
	cmd := &cobra.Command{
		Use:   "update <project-id> <inspection-id>",
		Short: "更新验收记录",
		Long: "局部更新验收记录，仅发送显式提供的 flag（PATCH 语义）。\n" +
			"--stage 与 --title 若清空会返回 invalid_input；--result 取值 pending / pass / fail / na；\n" +
			"--record-id 传空串可解除现场记录关联。服务端不支持通过此命令修改 visibility、isReinspection 与 parentInspectionId。仅家庭成员可调用。",
		Args: core.ExactArgs(2),
		Example: "  renojot inspections update p_123 ins_456 --result fail --notes 需重新打胶\n" +
			"  renojot inspections update p_123 ins_456 --record-id rec_789",
		RunE: func(cmd *cobra.Command, args []string) error {
			body := map[string]any{}
			core.SetIfChanged(cmd, body, "stage", "stageName", stageName)
			core.SetIfChanged(cmd, body, "title", "title", title)
			core.SetIfChanged(cmd, body, "result", "result", result)
			core.SetIfChanged(cmd, body, "record-id", "recordId", recordID)
			core.SetIfChanged(cmd, body, "room", "roomName", roomName)
			core.SetIfChanged(cmd, body, "wall", "wallLabel", wallLabel)
			core.SetIfChanged(cmd, body, "notes", "notes", notes)
			data, err := app.DoJSON(http.MethodPatch, core.APIPath("projects", args[0], "inspections", args[1]), body)
			if err != nil {
				return err
			}
			return app.Emit(data)
		},
	}
	cmd.Flags().StringVar(&stageName, "stage", "", "阶段名称 stageName（选填）")
	cmd.Flags().StringVar(&title, "title", "", "验收检查项名称（选填）")
	cmd.Flags().StringVar(&result, "result", "", "验收结论：pending / pass / fail / na（选填）")
	cmd.Flags().StringVar(&recordID, "record-id", "", "关联现场记录 id（选填，空串取消关联）")
	cmd.Flags().StringVar(&roomName, "room", "", "房间名称 roomName（选填）")
	cmd.Flags().StringVar(&wallLabel, "wall", "", "墙面/部位标识 wallLabel（选填）")
	cmd.Flags().StringVar(&notes, "notes", "", "备注（选填，空串可清空）")
	core.EnumFlag(cmd, "result", "pending", "pass", "fail", "na")
	return cmd
}

func newInspectionsDeleteCmd(app *core.App) *cobra.Command {
	cmd := &cobra.Command{
		Use:   "delete <project-id> <inspection-id>",
		Short: "删除验收记录",
		Long: "删除指定验收记录，不可恢复；子复验记录会保留但解除 parentInspectionId。仅家庭成员可调用。\n" +
			"执行前会读取目标验收记录并在交互式终端展示项目、验收 id、阶段、检查项、结论、是否复验与影响，需人工输入确认短语 DELETE；" +
			"非交互环境会直接拒绝，--dry-run 时仅打印请求而不发送且无需确认。",
		Args: core.ExactArgs(2),
		Example: "  renojot inspections delete p_123 ins_456\n" +
			"  renojot inspections delete p_123 ins_456 --dry-run",
		RunE: func(cmd *cobra.Command, args []string) error {
			projectID, inspectionID := args[0], args[1]
			if !app.DryRun {
				inspection, err := fetchTarget(app, projectID, "inspections", inspectionID, "验收记录")
				if err != nil {
					return err
				}
				details := core.SummaryLines(
					detailField("项目", projectID),
					detailField("验收 id", inspectionID),
					detailField("阶段", core.StringValue(inspection, "stageName")),
					detailField("检查项", core.TruncateText(core.StringValue(inspection, "title"), 60)),
					detailField("结论", core.StringValue(inspection, "result")),
					boolDetailField("是否复验", inspection, "isReinspection"),
					"影响: 将永久删除该验收记录，不可恢复；子复验记录保留但解除关联",
				)
				if err := app.RequireHumanConfirm("删除验收记录", "DELETE", details...); err != nil {
					return err
				}
			}
			data, err := app.DoJSON(http.MethodDelete, core.APIPath("projects", projectID, "inspections", inspectionID), nil)
			if err != nil {
				return err
			}
			return app.Emit(data)
		},
	}
	core.MarkHumanConfirm(cmd, "DELETE")
	return cmd
}
