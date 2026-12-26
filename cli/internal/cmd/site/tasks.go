package site

import (
	"net/http"
	"net/url"
	"strconv"
	"strings"

	"github.com/Extra2001/renojot/cli/internal/core"
	"github.com/spf13/cobra"
)

// NewTasks builds the tasks command group.
func NewTasks(app *core.App) *cobra.Command {
	cmd := &cobra.Command{
		Use:   "tasks",
		Short: "前置待办与任务管理",
		Long:  "管理装修项目的前置待办与当前节点优先任务：列出、新增、更新和删除。\n待办状态为 open / done；优先级 1-3（1 最高，默认 2）；可见范围 family / shared。\n列表与创建/更新/删除需要成员权限（写操作仅家庭成员）。",
	}
	cmd.AddCommand(
		newTasksListCmd(app),
		newTasksCreateCmd(app),
		newTasksUpdateCmd(app),
		newTasksDeleteCmd(app),
	)
	return cmd
}

func newTasksListCmd(app *core.App) *cobra.Command {
	var status string
	var top int
	cmd := &cobra.Command{
		Use:   "list <project-id>",
		Short: "列出项目待办",
		Long: "列出项目待办（外部成员仅返回 shared 待办）。\n" +
			"--status 仅接受 open / done；--top 大于 0 时取前 N 条（服务端上限 20）。默认按状态、优先级、截止日期排序。",
		Args: core.ExactArgs(1),
		Example: "  renojot tasks list p_123\n" +
			"  renojot tasks list p_123 --status open --top 5",
		RunE: func(cmd *cobra.Command, args []string) error {
			q := url.Values{}
			if strings.TrimSpace(status) != "" {
				q.Set("status", strings.TrimSpace(status))
			}
			if cmd.Flags().Changed("top") && top > 0 {
				q.Set("top", strconv.Itoa(top))
			}
			data, err := app.CallJSON(http.MethodGet, core.APIPath("projects", args[0], "tasks"), nil, &core.CallOptions{Query: q})
			if err != nil {
				return err
			}
			return app.Emit(data)
		},
	}
	cmd.Flags().StringVar(&status, "status", "", "状态过滤：open / done（选填）")
	cmd.Flags().IntVar(&top, "top", 0, "仅返回最靠前的 N 条，最大 20（选填）")
	core.EnumFlag(cmd, "status", "open", "done")
	return cmd
}

func newTasksCreateCmd(app *core.App) *cobra.Command {
	var title, stageName, dueDate, visibility, assigneeID, relatedItemID, notes string
	var priority int
	cmd := &cobra.Command{
		Use:   "create <project-id>",
		Short: "新增待办",
		Long: "新增待办。--title 必填；--priority 取值 1-3（默认 2）；--visibility 取值 family / shared（默认 family）；\n" +
			"--assignee-id 为项目活跃成员的用户 id；--related-item-id 为当前项目的物品 id。仅家庭成员可调用。",
		Args: core.ExactArgs(1),
		Example: "  renojot tasks create p_123 --title 预约水电改造\n" +
			"  renojot tasks create p_123 --title 购买地漏 --stage 瓦工 --due-date 2025-06-01 --priority 1 --visibility shared",
		RunE: func(cmd *cobra.Command, args []string) error {
			if err := core.RequireFlags(cmd, "title"); err != nil {
				return err
			}
			body := map[string]any{"title": title}
			core.SetIfChanged(cmd, body, "stage", "stageName", stageName)
			core.SetIfChanged(cmd, body, "due-date", "dueDate", dueDate)
			core.SetIfChanged(cmd, body, "priority", "priority", priority)
			core.SetIfChanged(cmd, body, "visibility", "visibility", visibility)
			core.SetIfChanged(cmd, body, "assignee-id", "assigneeId", assigneeID)
			core.SetIfChanged(cmd, body, "related-item-id", "relatedItemId", relatedItemID)
			core.SetIfChanged(cmd, body, "notes", "notes", notes)
			data, err := app.DoJSON(http.MethodPost, core.APIPath("projects", args[0], "tasks"), body)
			if err != nil {
				return err
			}
			return app.Emit(data)
		},
	}
	cmd.Flags().StringVar(&title, "title", "", "待办标题（必填）")
	cmd.Flags().StringVar(&stageName, "stage", "", "所属阶段名称 stageName（选填）")
	cmd.Flags().StringVar(&dueDate, "due-date", "", "截止日期 dueDate，如 2025-06-01（选填）")
	cmd.Flags().IntVar(&priority, "priority", 0, "优先级 1-3，1 最高（选填，默认 2）")
	cmd.Flags().StringVar(&visibility, "visibility", "", "可见范围：family / shared（选填，默认 family）")
	cmd.Flags().StringVar(&assigneeID, "assignee-id", "", "责任人用户 id（选填，须为项目活跃成员）")
	cmd.Flags().StringVar(&relatedItemID, "related-item-id", "", "关联物品 id（选填，须属于当前项目）")
	cmd.Flags().StringVar(&notes, "notes", "", "备注（选填）")
	core.EnumFlag(cmd, "visibility", "family", "shared")
	return cmd
}

func newTasksUpdateCmd(app *core.App) *cobra.Command {
	var title, stageName, dueDate, status, visibility, notes string
	var priority int
	cmd := &cobra.Command{
		Use:   "update <project-id> <task-id>",
		Short: "更新待办",
		Long: "局部更新待办，仅发送显式提供的 flag（PATCH 语义）。\n" +
			"--title 为空时服务端忽略；--status 取值 open / done；--priority 取值 1-3；--visibility 取值 family / shared。\n" +
			"不可通过此命令修改 assignee 与 relatedItemId。仅家庭成员可调用。",
		Args: core.ExactArgs(2),
		Example: "  renojot tasks update p_123 t_456 --status done\n" +
			"  renojot tasks update p_123 t_456 --priority 1 --due-date 2025-06-15",
		RunE: func(cmd *cobra.Command, args []string) error {
			body := map[string]any{}
			core.SetIfChanged(cmd, body, "title", "title", title)
			core.SetIfChanged(cmd, body, "stage", "stageName", stageName)
			core.SetIfChanged(cmd, body, "due-date", "dueDate", dueDate)
			core.SetIfChanged(cmd, body, "priority", "priority", priority)
			core.SetIfChanged(cmd, body, "status", "status", status)
			core.SetIfChanged(cmd, body, "visibility", "visibility", visibility)
			core.SetIfChanged(cmd, body, "notes", "notes", notes)
			data, err := app.DoJSON(http.MethodPatch, core.APIPath("projects", args[0], "tasks", args[1]), body)
			if err != nil {
				return err
			}
			return app.Emit(data)
		},
	}
	cmd.Flags().StringVar(&title, "title", "", "新的待办标题（选填，空值会被服务端忽略）")
	cmd.Flags().StringVar(&stageName, "stage", "", "所属阶段名称 stageName（选填）")
	cmd.Flags().StringVar(&dueDate, "due-date", "", "截止日期 dueDate（选填）")
	cmd.Flags().IntVar(&priority, "priority", 0, "优先级 1-3（选填）")
	cmd.Flags().StringVar(&status, "status", "", "状态：open / done（选填）")
	cmd.Flags().StringVar(&visibility, "visibility", "", "可见范围：family / shared（选填）")
	cmd.Flags().StringVar(&notes, "notes", "", "备注（选填，空串可清空）")
	core.EnumFlag(cmd, "status", "open", "done")
	core.EnumFlag(cmd, "visibility", "family", "shared")
	return cmd
}

func newTasksDeleteCmd(app *core.App) *cobra.Command {
	cmd := &cobra.Command{
		Use:   "delete <project-id> <task-id>",
		Short: "删除待办",
		Long: "删除指定待办，不可恢复。仅家庭成员可调用。\n" +
			"执行前会读取目标待办并在交互式终端展示项目、待办 id、标题、状态、所属阶段、截止日期与影响，需人工输入确认短语 DELETE；" +
			"非交互环境会直接拒绝，--dry-run 时仅打印请求而不发送且无需确认。",
		Args: core.ExactArgs(2),
		Example: "  renojot tasks delete p_123 t_456\n" +
			"  renojot tasks delete p_123 t_456 --dry-run",
		RunE: func(cmd *cobra.Command, args []string) error {
			projectID, taskID := args[0], args[1]
			if !app.DryRun {
				task, err := fetchTarget(app, projectID, "tasks", taskID, "待办")
				if err != nil {
					return err
				}
				details := core.SummaryLines(
					detailField("项目", projectID),
					detailField("待办 id", taskID),
					detailField("标题", core.TruncateText(core.StringValue(task, "title"), 60)),
					detailField("状态", core.StringValue(task, "status")),
					detailField("所属阶段", core.StringValue(task, "stageName")),
					detailField("截止日期", core.StringValue(task, "dueDate")),
					"影响: 将永久删除该待办，不可恢复",
				)
				if err := app.RequireHumanConfirm("删除待办", "DELETE", details...); err != nil {
					return err
				}
			}
			data, err := app.DoJSON(http.MethodDelete, core.APIPath("projects", projectID, "tasks", taskID), nil)
			if err != nil {
				return err
			}
			return app.Emit(data)
		},
	}
	core.MarkHumanConfirm(cmd, "DELETE")
	return cmd
}
