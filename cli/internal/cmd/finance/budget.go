package finance

import (
	"net/http"

	"github.com/Extra2001/renojot/cli/internal/core"
	"github.com/spf13/cobra"
)

// NewBudget builds the top-level budget command group.
func NewBudget(app *core.App) *cobra.Command {
	cmd := &cobra.Command{
		Use:   "budget",
		Short: "项目预算汇总与预算上限",
		Long:  "查看项目预算汇总（已付净额、可用余额、预计最终支出等），以及设置或清除项目预算上限。\n所有接口仅项目家庭成员（所有者 / 家庭管理员）可访问，金额字段均为人民币整数分。",
	}
	cmd.AddCommand(newBudgetGetCmd(app), newBudgetSetCmd(app))
	return cmd
}

func newBudgetGetCmd(app *core.App) *cobra.Command {
	return &cobra.Command{
		Use:     "get <project-id>",
		Short:   "查看项目预算汇总",
		Long:    "调用 GET /projects/{id}/budget，返回预算上限、已付净额、待退金额、可用余额、预计最终支出与各核算行汇总。仅项目家庭成员可访问。",
		Args:    core.ExactArgs(1),
		Example: "  renojot budget get p_123",
		RunE: func(cmd *cobra.Command, args []string) error {
			data, err := app.DoJSON(http.MethodGet, core.APIPath("projects", args[0], "budget"), nil)
			if err != nil {
				return err
			}
			return app.Emit(data)
		},
	}
}

func newBudgetSetCmd(app *core.App) *cobra.Command {
	var budgetCapCents int64
	var clear bool
	cmd := &cobra.Command{
		Use:   "set <project-id>",
		Short: "设置或清除项目预算上限",
		Long: "设置项目预算上限（人民币整数分，允许 0；负数由服务端返回 invalid_budget）。\n" +
			"--budget-cap-cents 与 --clear 必须且只能提供其中一个：\n" +
			"--clear 发送 {\"budgetCapCents\": null}，表示清除上限（缺省/null 即无预算上限）。\n" +
			"调用 PATCH /projects/{id}/budget，仅项目家庭成员可操作。",
		Args: core.ExactArgs(1),
		Example: "  renojot budget set p_123 --budget-cap-cents 20000000\n" +
			"  renojot budget set p_123 --clear\n" +
			"  renojot budget set p_123 --budget-cap-cents 20000000 --dry-run",
		RunE: func(cmd *cobra.Command, args []string) error {
			capSet := cmd.Flags().Changed("budget-cap-cents")
			clearSet := cmd.Flags().Changed("clear") && clear
			if capSet && clearSet {
				return core.UsageError("conflicting_flags", "--budget-cap-cents 与 --clear 只能提供其中一个")
			}
			if !capSet && !clearSet {
				return core.UsageError("missing_flag", "必须提供 --budget-cap-cents 或 --clear 之一")
			}
			body := map[string]any{}
			if clearSet {
				body["budgetCapCents"] = nil
			} else {
				body["budgetCapCents"] = budgetCapCents
			}
			data, err := app.DoJSON(http.MethodPatch, core.APIPath("projects", args[0], "budget"), body)
			if err != nil {
				return err
			}
			return app.Emit(data)
		},
	}
	cmd.Flags().Int64Var(&budgetCapCents, "budget-cap-cents", 0, "预算上限，人民币整数分（与 --clear 二选一，允许 0）")
	cmd.Flags().BoolVar(&clear, "clear", false, "清除预算上限，发送 null（与 --budget-cap-cents 二选一）")
	return cmd
}
