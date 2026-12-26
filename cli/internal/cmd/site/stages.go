package site

import (
	"net/http"

	"github.com/Extra2001/renojot/cli/internal/core"
	"github.com/spf13/cobra"
)

// NewStages builds the stages command group.
func NewStages(app *core.App) *cobra.Command {
	cmd := &cobra.Command{
		Use:   "stages",
		Short: "施工阶段管理",
		Long:  "管理装修项目的施工阶段：列出、初始化默认模板、新增、更新和删除。\n阶段按 sortOrder 排序；状态为 pending / in_progress / done / skipped；可见范围为 family（仅家庭）或 shared（共享给协作者/工长）。\n写操作需要家庭成员权限；外部成员仅能看到 shared 阶段。",
	}
	cmd.AddCommand(
		newStagesListCmd(app),
		newStagesInitDefaultsCmd(app),
		newStagesCreateCmd(app),
		newStagesUpdateCmd(app),
		newStagesDeleteCmd(app),
	)
	return cmd
}

func newStagesListCmd(app *core.App) *cobra.Command {
	return &cobra.Command{
		Use:     "list <project-id>",
		Short:   "列出项目施工阶段",
		Long:    "列出项目下全部施工阶段（外部成员仅返回共享阶段），按 sortOrder、created 排序。",
		Args:    core.ExactArgs(1),
		Example: "  renojot stages list p_123",
		RunE: func(cmd *cobra.Command, args []string) error {
			data, err := app.DoJSON(http.MethodGet, core.APIPath("projects", args[0], "stages"), nil)
			if err != nil {
				return err
			}
			return app.Emit(data)
		},
	}
}

func newStagesInitDefaultsCmd(app *core.App) *cobra.Command {
	return &cobra.Command{
		Use:   "init-defaults <project-id>",
		Short: "初始化默认施工阶段模板",
		Long: "为尚无任何阶段的项目创建默认阶段模板（原状与拆除、水电、防水、瓦工、木工、油工、定制、安装与竣工），默认 shared、pending。\n" +
			"若项目已存在阶段则不做修改，直接返回当前阶段列表。仅家庭成员可调用。",
		Args:    core.ExactArgs(1),
		Example: "  renojot stages init-defaults p_123",
		RunE: func(cmd *cobra.Command, args []string) error {
			data, err := app.DoJSON(http.MethodPost, core.APIPath("projects", args[0], "stages", "init-defaults"), nil)
			if err != nil {
				return err
			}
			return app.Emit(data)
		},
	}
}

func newStagesCreateCmd(app *core.App) *cobra.Command {
	var name, status, visibility, notes string
	var sortOrder int
	cmd := &cobra.Command{
		Use:   "create <project-id>",
		Short: "新增施工阶段",
		Long: "新增施工阶段。--name 必填；--sort-order 默认 10；--status 取值 pending / in_progress / done / skipped（默认 pending）；\n" +
			"--visibility 取值 family / shared（默认 shared）。仅家庭成员可调用。",
		Args: core.ExactArgs(1),
		Example: "  renojot stages create p_123 --name 水电 --sort-order 2\n" +
			"  renojot stages create p_123 --name 验收 --status in_progress --visibility family",
		RunE: func(cmd *cobra.Command, args []string) error {
			if err := core.RequireFlags(cmd, "name"); err != nil {
				return err
			}
			body := map[string]any{"name": name}
			core.SetIfChanged(cmd, body, "sort-order", "sortOrder", sortOrder)
			core.SetIfChanged(cmd, body, "status", "status", status)
			core.SetIfChanged(cmd, body, "visibility", "visibility", visibility)
			core.SetIfChanged(cmd, body, "notes", "notes", notes)
			data, err := app.DoJSON(http.MethodPost, core.APIPath("projects", args[0], "stages"), body)
			if err != nil {
				return err
			}
			return app.Emit(data)
		},
	}
	cmd.Flags().StringVar(&name, "name", "", "阶段名称（必填）")
	cmd.Flags().IntVar(&sortOrder, "sort-order", 0, "排序值（选填，默认 10）")
	cmd.Flags().StringVar(&status, "status", "", "状态：pending / in_progress / done / skipped（选填，默认 pending）")
	cmd.Flags().StringVar(&visibility, "visibility", "", "可见范围：family / shared（选填，默认 shared）")
	cmd.Flags().StringVar(&notes, "notes", "", "备注（选填）")
	core.EnumFlag(cmd, "status", "pending", "in_progress", "done", "skipped")
	core.EnumFlag(cmd, "visibility", "family", "shared")
	return cmd
}

func newStagesUpdateCmd(app *core.App) *cobra.Command {
	var name, status, visibility, notes string
	var sortOrder int
	cmd := &cobra.Command{
		Use:   "update <project-id> <stage-id>",
		Short: "更新施工阶段",
		Long: "局部更新施工阶段，仅发送显式提供的 flag（PATCH 语义）。\n" +
			"服务端会忽略空名称；--status 取值 pending / in_progress / done / skipped；--visibility 取值 family / shared；--notes 传空串可清空备注。仅家庭成员可调用。",
		Args: core.ExactArgs(2),
		Example: "  renojot stages update p_123 st_456 --status done\n" +
			"  renojot stages update p_123 st_456 --name 水电改造 --notes ''",
		RunE: func(cmd *cobra.Command, args []string) error {
			body := map[string]any{}
			core.SetIfChanged(cmd, body, "name", "name", name)
			core.SetIfChanged(cmd, body, "sort-order", "sortOrder", sortOrder)
			core.SetIfChanged(cmd, body, "status", "status", status)
			core.SetIfChanged(cmd, body, "visibility", "visibility", visibility)
			core.SetIfChanged(cmd, body, "notes", "notes", notes)
			data, err := app.DoJSON(http.MethodPatch, core.APIPath("projects", args[0], "stages", args[1]), body)
			if err != nil {
				return err
			}
			return app.Emit(data)
		},
	}
	cmd.Flags().StringVar(&name, "name", "", "新的阶段名称（选填，空值会被服务端忽略）")
	cmd.Flags().IntVar(&sortOrder, "sort-order", 0, "新的排序值（选填）")
	cmd.Flags().StringVar(&status, "status", "", "状态：pending / in_progress / done / skipped（选填）")
	cmd.Flags().StringVar(&visibility, "visibility", "", "可见范围：family / shared（选填）")
	cmd.Flags().StringVar(&notes, "notes", "", "备注（选填，空串可清空）")
	core.EnumFlag(cmd, "status", "pending", "in_progress", "done", "skipped")
	core.EnumFlag(cmd, "visibility", "family", "shared")
	return cmd
}

func newStagesDeleteCmd(app *core.App) *cobra.Command {
	cmd := &cobra.Command{
		Use:   "delete <project-id> <stage-id>",
		Short: "删除施工阶段",
		Long: "删除指定施工阶段，不可恢复。仅家庭成员可调用。\n" +
			"执行前会读取目标阶段并在交互式终端展示项目、阶段 id、名称、排序、状态与影响，需人工输入确认短语 DELETE；" +
			"非交互环境会直接拒绝，--dry-run 时仅打印请求而不发送且无需确认。",
		Args: core.ExactArgs(2),
		Example: "  renojot stages delete p_123 st_456\n" +
			"  renojot stages delete p_123 st_456 --dry-run",
		RunE: func(cmd *cobra.Command, args []string) error {
			projectID, stageID := args[0], args[1]
			if !app.DryRun {
				stage, err := fetchTarget(app, projectID, "stages", stageID, "施工阶段")
				if err != nil {
					return err
				}
				details := core.SummaryLines(
					detailField("项目", projectID),
					detailField("阶段 id", stageID),
					detailField("名称", core.TruncateText(core.StringValue(stage, "name"), 60)),
					intDetailField("排序", stage, "sortOrder"),
					detailField("状态", core.StringValue(stage, "status")),
					"影响: 将永久删除该施工阶段，不可恢复",
				)
				if err := app.RequireHumanConfirm("删除施工阶段", "DELETE", details...); err != nil {
					return err
				}
			}
			data, err := app.DoJSON(http.MethodDelete, core.APIPath("projects", projectID, "stages", stageID), nil)
			if err != nil {
				return err
			}
			return app.Emit(data)
		},
	}
	core.MarkHumanConfirm(cmd, "DELETE")
	return cmd
}
