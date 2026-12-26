package site

import (
	"net/http"
	"net/url"
	"strings"

	"github.com/Extra2001/renojot/cli/internal/core"
	"github.com/spf13/cobra"
)

// NewIssues builds the issues command group.
func NewIssues(app *core.App) *cobra.Command {
	cmd := &cobra.Command{
		Use:   "issues",
		Short: "整改事项与复验轨迹",
		Long: "管理施工整改事项：列出、创建、流转（编辑/提交整改/复验）和删除。\n" +
			"整改保留整改前 beforeRecord 与整改后 afterRecord 两批照片，历史记录追加不覆盖；关联验收项在复验时会自动追加新的复验记录。\n" +
			"列表对成员可见（外部成员仅 shared），创建/删除仅家庭成员；流转按 action 校验角色：edit 与 verify_pass/verify_fail/accept_with_defect 仅家庭成员，submit_fix 允许被分配的外部成员反馈自己的事项。",
	}
	cmd.AddCommand(
		newIssuesListCmd(app),
		newIssuesCreateCmd(app),
		newIssuesUpdateCmd(app),
		newIssuesDeleteCmd(app),
	)
	return cmd
}

func newIssuesListCmd(app *core.App) *cobra.Command {
	var stageName string
	cmd := &cobra.Command{
		Use:   "list <project-id>",
		Short: "列出项目整改事项",
		Long: "列出项目整改事项（外部成员仅返回 shared 事项）与未解决数量 unresolvedCount，按创建时间倒序。\n" +
			"--stage 按阶段名称精确过滤。",
		Args: core.ExactArgs(1),
		Example: "  renojot issues list p_123\n" +
			"  renojot issues list p_123 --stage 水电",
		RunE: func(cmd *cobra.Command, args []string) error {
			q := url.Values{}
			if strings.TrimSpace(stageName) != "" {
				q.Set("stageName", strings.TrimSpace(stageName))
			}
			data, err := app.CallJSON(http.MethodGet, core.APIPath("projects", args[0], "issues"), nil, &core.CallOptions{Query: q})
			if err != nil {
				return err
			}
			return app.Emit(data)
		},
	}
	cmd.Flags().StringVar(&stageName, "stage", "", "阶段名称 stageName（选填，精确匹配）")
	return cmd
}

func newIssuesCreateCmd(app *core.App) *cobra.Command {
	var title, inspectionID, stageName, roomName, wallLabel, description, assigneeID, dueDate, beforeRecordID, visibility string
	cmd := &cobra.Command{
		Use:   "create <project-id>",
		Short: "创建整改事项",
		Long: "创建整改事项（初始状态 open）。--title 必填；--visibility 取值 family / shared（默认 shared）；\n" +
			"--assignee-id 必须是项目活跃成员的用户 id；--before-record-id 为整改前照片记录（共享整改项不能关联家庭私密记录）。\n" +
			"仅家庭成员可调用。",
		Args: core.ExactArgs(1),
		Example: "  renojot issues create p_123 --title 厨房墙砖空鼓 --stage 瓦工 --room 厨房\n" +
			"  renojot issues create p_123 --title 地漏坡度不足 --assignee-id u_1 --due-date 2025-06-20 --visibility shared",
		RunE: func(cmd *cobra.Command, args []string) error {
			if err := core.RequireFlags(cmd, "title"); err != nil {
				return err
			}
			body := map[string]any{"title": title}
			core.SetIfChanged(cmd, body, "inspection-id", "inspectionId", inspectionID)
			core.SetIfChanged(cmd, body, "stage", "stageName", stageName)
			core.SetIfChanged(cmd, body, "room", "roomName", roomName)
			core.SetIfChanged(cmd, body, "wall", "wallLabel", wallLabel)
			core.SetIfChanged(cmd, body, "description", "description", description)
			core.SetIfChanged(cmd, body, "assignee-id", "assigneeId", assigneeID)
			core.SetIfChanged(cmd, body, "due-date", "dueDate", dueDate)
			core.SetIfChanged(cmd, body, "before-record-id", "beforeRecordId", beforeRecordID)
			core.SetIfChanged(cmd, body, "visibility", "visibility", visibility)
			data, err := app.DoJSON(http.MethodPost, core.APIPath("projects", args[0], "issues"), body)
			if err != nil {
				return err
			}
			return app.Emit(data)
		},
	}
	cmd.Flags().StringVar(&title, "title", "", "整改事项标题（必填）")
	cmd.Flags().StringVar(&inspectionID, "inspection-id", "", "关联验收记录 id（选填）")
	cmd.Flags().StringVar(&stageName, "stage", "", "阶段名称 stageName（选填）")
	cmd.Flags().StringVar(&roomName, "room", "", "房间名称 roomName（选填）")
	cmd.Flags().StringVar(&wallLabel, "wall", "", "墙面/部位标识 wallLabel（选填）")
	cmd.Flags().StringVar(&description, "description", "", "问题描述（选填）")
	cmd.Flags().StringVar(&assigneeID, "assignee-id", "", "责任人用户 id（选填，须为项目活跃成员）")
	cmd.Flags().StringVar(&dueDate, "due-date", "", "整改期限 dueDate，如 2025-06-20（选填）")
	cmd.Flags().StringVar(&beforeRecordID, "before-record-id", "", "整改前照片记录 id（选填，须属于当前项目）")
	cmd.Flags().StringVar(&visibility, "visibility", "", "可见范围：family / shared（选填，默认 shared）")
	core.EnumFlag(cmd, "visibility", "family", "shared")
	return cmd
}

func newIssuesUpdateCmd(app *core.App) *cobra.Command {
	var action, afterRecordID, feedbackNote, reinspectionNote string
	var title, description, stageName, roomName, wallLabel, assigneeID, dueDate, beforeRecordID string
	cmd := &cobra.Command{
		Use:   "update <project-id> <issue-id>",
		Short: "更新整改信息或流转整改状态",
		Long: "对整改事项执行一次动作（--action 必填），除 --action 外仅发送显式提供的 flag（PATCH 语义）。\n\n" +
			"动作语义与角色限制（由服务端校验）：\n" +
			"  edit                  仅家庭成员可编辑 title / description / stage / room / wall / assignee-id / due-date / before-record-id。\n" +
			"                        --assignee-id \"\" 可清除责任人；空 --title 返回 invalid_title。\n" +
			"  submit_fix            提交整改：可附带 --after-record-id 与 --feedback-note，状态变为 fixed_pending_verify。\n" +
			"                        外部成员仅可提交反馈分配给自己的共享事项（未分配也可）；未分配事项不可越权。\n" +
			"  verify_pass           家庭成员确认复验通过，状态变为 verified，可附带 --reinspection-note。\n" +
			"  verify_fail           家庭成员判定复验不通过，状态回到 open，可附带 --reinspection-note。\n" +
			"  accept_with_defect    家庭成员带遗留项交付确认，状态变为 accepted_with_defect，可附带 --reinspection-note。\n\n" +
			"人工确认：verify_pass / verify_fail（确认短语 VERIFY）与 accept_with_defect（确认短语 ACCEPT）属于验收与交付结论操作，\n" +
			"非 --dry-run 时会先读取该整改事项并在交互式终端展示项目、整改 id、标题、当前状态、动作、复验说明与影响，需人工输入确认短语；\n" +
			"非交互环境会直接拒绝。edit 与 submit_fix 直接写入，无需人工确认。\n\n" +
			"访客不可调用；外部成员不可 see 家庭私密事项（返回 404）。verify_* / accept_with_defect 会为关联验收项自动追加新的复验记录，原记录不被覆盖。",
		Args: core.ExactArgs(2),
		Example: "  renojot issues update p_123 iss_1 --action edit --due-date 2025-06-30 --assignee-id ''\n" +
			"  renojot issues update p_123 iss_1 --action submit_fix --after-record-id rec_2 --feedback-note 已重新铺贴\n" +
			"  renojot issues update p_123 iss_1 --action verify_pass --reinspection-note 复验合格",
		RunE: func(cmd *cobra.Command, args []string) error {
			if err := core.RequireFlags(cmd, "action"); err != nil {
				return err
			}
			if title, phrase, impact, ok := issueConfirmMeta(action); ok && !app.DryRun {
				projectID, issueID := args[0], args[1]
				issue, err := fetchTarget(app, projectID, "issues", issueID, "整改事项")
				if err != nil {
					return err
				}
				details := []string{
					detailField("项目", projectID),
					detailField("整改 id", issueID),
					detailField("标题", core.TruncateText(core.StringValue(issue, "title"), 60)),
					detailField("当前状态", core.StringValue(issue, "status")),
					detailField("动作", action),
				}
				if note := strings.TrimSpace(reinspectionNote); note != "" {
					details = append(details, detailField("复验说明", core.TruncateText(note, 60)))
				}
				if note := strings.TrimSpace(feedbackNote); note != "" {
					details = append(details, detailField("反馈说明", core.TruncateText(note, 60)))
				}
				details = core.SummaryLines(append(details, "影响: "+impact)...)
				if err := app.RequireHumanConfirm(title, phrase, details...); err != nil {
					return err
				}
			}
			body := map[string]any{"action": action}
			core.SetIfChanged(cmd, body, "after-record-id", "afterRecordId", afterRecordID)
			core.SetIfChanged(cmd, body, "feedback-note", "feedbackNote", feedbackNote)
			core.SetIfChanged(cmd, body, "reinspection-note", "reinspectionNote", reinspectionNote)
			core.SetIfChanged(cmd, body, "title", "title", title)
			core.SetIfChanged(cmd, body, "description", "description", description)
			core.SetIfChanged(cmd, body, "stage", "stageName", stageName)
			core.SetIfChanged(cmd, body, "room", "roomName", roomName)
			core.SetIfChanged(cmd, body, "wall", "wallLabel", wallLabel)
			core.SetIfChanged(cmd, body, "assignee-id", "assigneeId", assigneeID)
			core.SetIfChanged(cmd, body, "due-date", "dueDate", dueDate)
			core.SetIfChanged(cmd, body, "before-record-id", "beforeRecordId", beforeRecordID)
			data, err := app.DoJSON(http.MethodPatch, core.APIPath("projects", args[0], "issues", args[1]), body)
			if err != nil {
				return err
			}
			return app.Emit(data)
		},
	}
	cmd.Flags().StringVar(&action, "action", "", "动作：edit / submit_fix / verify_pass / verify_fail / accept_with_defect（必填）")
	cmd.Flags().StringVar(&afterRecordID, "after-record-id", "", "整改后照片记录 id（选填，submit_fix 使用）")
	cmd.Flags().StringVar(&feedbackNote, "feedback-note", "", "整改反馈说明（选填，submit_fix 使用）")
	cmd.Flags().StringVar(&reinspectionNote, "reinspection-note", "", "复验说明（选填，verify_pass / verify_fail / accept_with_defect 使用）")
	cmd.Flags().StringVar(&title, "title", "", "整改标题（选填，edit 使用）")
	cmd.Flags().StringVar(&description, "description", "", "问题描述（选填，edit 使用）")
	cmd.Flags().StringVar(&stageName, "stage", "", "阶段名称 stageName（选填，edit 使用）")
	cmd.Flags().StringVar(&roomName, "room", "", "房间名称 roomName（选填，edit 使用）")
	cmd.Flags().StringVar(&wallLabel, "wall", "", "墙面/部位标识 wallLabel（选填，edit 使用）")
	cmd.Flags().StringVar(&assigneeID, "assignee-id", "", "责任人用户 id（选填，edit 使用；传空串清除责任人）")
	cmd.Flags().StringVar(&dueDate, "due-date", "", "整改期限 dueDate（选填，edit 使用）")
	cmd.Flags().StringVar(&beforeRecordID, "before-record-id", "", "整改前照片记录 id（选填，edit 使用）")
	core.EnumFlag(cmd, "action", "edit", "submit_fix", "verify_pass", "verify_fail", "accept_with_defect")
	return cmd
}

func issueConfirmMeta(action string) (title, phrase, impact string, ok bool) {
	switch action {
	case "verify_pass":
		return "复验整改事项", "VERIFY", "标记复验通过并关闭", true
	case "verify_fail":
		return "复验整改事项", "VERIFY", "标记复验不通过并退回整改", true
	case "accept_with_defect":
		return "接受瑕疵并关闭整改", "ACCEPT", "接受瑕疵并关闭", true
	default:
		return "", "", "", false
	}
}

func newIssuesDeleteCmd(app *core.App) *cobra.Command {
	cmd := &cobra.Command{
		Use:   "delete <project-id> <issue-id>",
		Short: "删除整改事项",
		Long: "删除指定整改事项及其处理轨迹，不可恢复。仅家庭成员可调用。\n" +
			"执行前会读取目标整改事项并在交互式终端展示项目、整改 id、标题、状态、阶段、责任人与影响，需人工输入确认短语 DELETE；" +
			"非交互环境会直接拒绝，--dry-run 时仅打印请求而不发送且无需确认。",
		Args: core.ExactArgs(2),
		Example: "  renojot issues delete p_123 iss_456\n" +
			"  renojot issues delete p_123 iss_456 --dry-run",
		RunE: func(cmd *cobra.Command, args []string) error {
			projectID, issueID := args[0], args[1]
			if !app.DryRun {
				issue, err := fetchTarget(app, projectID, "issues", issueID, "整改事项")
				if err != nil {
					return err
				}
				assignee := core.StringValue(issue, "assigneeName")
				if assignee == "" {
					assignee = core.StringValue(issue, "assigneeId")
				}
				details := core.SummaryLines(
					detailField("项目", projectID),
					detailField("整改 id", issueID),
					detailField("标题", core.TruncateText(core.StringValue(issue, "title"), 60)),
					detailField("状态", core.StringValue(issue, "status")),
					detailField("阶段", core.StringValue(issue, "stageName")),
					detailField("责任人", assignee),
					detailField("期限", core.StringValue(issue, "dueDate")),
					"影响: 将永久删除该整改事项及其处理轨迹，不可恢复",
				)
				if err := app.RequireHumanConfirm("删除整改事项", "DELETE", details...); err != nil {
					return err
				}
			}
			data, err := app.DoJSON(http.MethodDelete, core.APIPath("projects", projectID, "issues", issueID), nil)
			if err != nil {
				return err
			}
			return app.Emit(data)
		},
	}
	core.MarkHumanConfirm(cmd, "DELETE")
	return cmd
}
