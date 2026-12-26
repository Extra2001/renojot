package finance

import (
	"net/http"

	"github.com/Extra2001/renojot/cli/internal/core"
	"github.com/spf13/cobra"
)

// NewContracts builds the top-level contracts command group.
func NewContracts(app *core.App) *cobra.Command {
	cmd := &cobra.Command{
		Use:   "contracts",
		Short: "合同及其变更单：查询、创建、修改、删除、作废与审批",
		Long: "管理项目合同与变更单。所有接口要求项目家庭成员（所有者 / 家庭管理员）身份，\n" +
			"金额字段均为人民币整数分（baseAmountCents、deltaCents 等）。",
	}
	cmd.AddCommand(
		newContractsListCmd(app),
		newContractsCreateCmd(app),
		newContractsUpdateCmd(app),
		newContractsDeleteCmd(app),
		newContractsVoidCmd(app),
		newContractChangesCmd(app),
	)
	return cmd
}

// parseInstallmentsFlag parses --installments-json and requires a JSON array.
func parseInstallmentsFlag(raw string) ([]any, error) {
	v, err := core.ParseJSONFlag("installments-json", raw)
	if err != nil {
		return nil, err
	}
	arr, ok := v.([]any)
	if !ok {
		return nil, core.UsageError("invalid_json", "--installments-json 必须是 JSON 数组")
	}
	return arr, nil
}

// setInstallmentsIfChanged sends "installments" only when --installments-json was provided.
func setInstallmentsIfChanged(cmd *cobra.Command, body map[string]any, raw string) error {
	if !cmd.Flags().Changed("installments-json") {
		return nil
	}
	arr, err := parseInstallmentsFlag(raw)
	if err != nil {
		return err
	}
	body["installments"] = arr
	return nil
}

func newContractsListCmd(app *core.App) *cobra.Command {
	return &cobra.Command{
		Use:     "list <project-id>",
		Short:   "列出项目合同与变更单",
		Long:    "调用 GET /projects/{id}/contracts，返回合同列表（含每张合同的变更单与核算行汇总）以及项目预算汇总。仅项目家庭成员可访问。",
		Args:    core.ExactArgs(1),
		Example: "  renojot contracts list p_123",
		RunE: func(cmd *cobra.Command, args []string) error {
			data, err := app.DoJSON(http.MethodGet, core.APIPath("projects", args[0], "contracts"), nil)
			if err != nil {
				return err
			}
			return app.Emit(data)
		},
	}
}

func newContractsCreateCmd(app *core.App) *cobra.Command {
	var title, vendor, category, installmentsJSON, notes string
	var baseAmountCents, softFurnishingAllowanceCents int64
	cmd := &cobra.Command{
		Use:   "create <project-id>",
		Short: "创建合同",
		Long: "调用 POST /projects/{id}/contracts 创建合同。\n" +
			"--title 与 --base-amount-cents 必填（基础价 0 合法）；服务端强制 status=active。\n" +
			"--installments-json 为 JSON 数组字符串，元素字段 {label, amountCents, dueStage}；\n" +
			"软装额度仅作记录，不重复计入合同预计总额。可选字段仅在显式传入时发送；仅项目家庭成员可操作。",
		Args: core.ExactArgs(1),
		Example: "  renojot contracts create p_123 --title 装修合同 --base-amount-cents 10000000 --vendor 某装饰公司 --category 施工\n" +
			"  renojot contracts create p_123 --title 全包合同 --base-amount-cents 20000000 --installments-json '[{\"label\":\"首款\",\"amountCents\":100000,\"dueStage\":\"水电\"}]'",
		RunE: func(cmd *cobra.Command, args []string) error {
			if err := core.RequireFlags(cmd, "title", "base-amount-cents"); err != nil {
				return err
			}
			body := map[string]any{
				"title":           title,
				"baseAmountCents": baseAmountCents,
			}
			core.SetIfChanged(cmd, body, "vendor", "vendorName", vendor)
			core.SetIfChanged(cmd, body, "category", "category", category)
			core.SetIfChanged(cmd, body, "soft-furnishing-allowance-cents", "softFurnishingAllowanceCents", softFurnishingAllowanceCents)
			if err := setInstallmentsIfChanged(cmd, body, installmentsJSON); err != nil {
				return err
			}
			core.SetIfChanged(cmd, body, "notes", "notes", notes)
			data, err := app.DoJSON(http.MethodPost, core.APIPath("projects", args[0], "contracts"), body)
			if err != nil {
				return err
			}
			return app.Emit(data)
		},
	}
	fs := cmd.Flags()
	fs.StringVar(&title, "title", "", "合同名称（必填，1-120 字）")
	fs.Int64Var(&baseAmountCents, "base-amount-cents", 0, "基础价，人民币整数分（必填，允许 0）")
	fs.StringVar(&vendor, "vendor", "", "签约方（选填）")
	fs.StringVar(&category, "category", "", "合同分类（选填）")
	fs.Int64Var(&softFurnishingAllowanceCents, "soft-furnishing-allowance-cents", 0, "软装额度，人民币整数分（选填）")
	fs.StringVar(&installmentsJSON, "installments-json", "", "分期 JSON 数组，元素字段 {label, amountCents, dueStage}（选填）")
	fs.StringVar(&notes, "notes", "", "备注（选填）")
	return cmd
}

func newContractsUpdateCmd(app *core.App) *cobra.Command {
	var title, vendor, category, installmentsJSON, notes string
	var baseAmountCents, softFurnishingAllowanceCents int64
	cmd := &cobra.Command{
		Use:   "update <project-id> <contract-id>",
		Short: "修改合同（部分更新）",
		Long: "调用 PATCH /projects/{id}/contracts/{contractId}，只修改显式传入的字段（全指针语义）。\n" +
			"显式传入空字符串可清空 vendor / category / notes；--installments-json '[]' 清空分期。\n" +
			"作废状态不变；可选字段仅在显式传入时发送；仅项目家庭成员可操作。",
		Args: core.ExactArgs(2),
		Example: "  renojot contracts update p_123 c_1 --title 新合同名称 --notes 补充说明\n" +
			"  renojot contracts update p_123 c_1 --vendor \"\" --installments-json '[]'\n" +
			"  renojot contracts update p_123 c_1 --base-amount-cents 12000000 --soft-furnishing-allowance-cents 50000",
		RunE: func(cmd *cobra.Command, args []string) error {
			body := map[string]any{}
			core.SetIfChanged(cmd, body, "title", "title", title)
			core.SetIfChanged(cmd, body, "vendor", "vendorName", vendor)
			core.SetIfChanged(cmd, body, "category", "category", category)
			core.SetIfChanged(cmd, body, "base-amount-cents", "baseAmountCents", baseAmountCents)
			core.SetIfChanged(cmd, body, "soft-furnishing-allowance-cents", "softFurnishingAllowanceCents", softFurnishingAllowanceCents)
			if err := setInstallmentsIfChanged(cmd, body, installmentsJSON); err != nil {
				return err
			}
			core.SetIfChanged(cmd, body, "notes", "notes", notes)
			data, err := app.DoJSON(http.MethodPatch, core.APIPath("projects", args[0], "contracts", args[1]), body)
			if err != nil {
				return err
			}
			return app.Emit(data)
		},
	}
	fs := cmd.Flags()
	fs.StringVar(&title, "title", "", "合同名称（选填，1-120 字）")
	fs.StringVar(&vendor, "vendor", "", "签约方（选填，空字符串清空）")
	fs.StringVar(&category, "category", "", "合同分类（选填，空字符串清空）")
	fs.Int64Var(&baseAmountCents, "base-amount-cents", 0, "基础价，人民币整数分（选填，允许 0）")
	fs.Int64Var(&softFurnishingAllowanceCents, "soft-furnishing-allowance-cents", 0, "软装额度，人民币整数分（选填）")
	fs.StringVar(&installmentsJSON, "installments-json", "", "分期 JSON 数组，传 '[]' 清空分期（选填）")
	fs.StringVar(&notes, "notes", "", "备注（选填，空字符串清空）")
	return cmd
}

func newContractsDeleteCmd(app *core.App) *cobra.Command {
	return &cobra.Command{
		Use:   "delete <project-id> <contract-id>",
		Short: "删除合同及其变更单",
		Long: "调用 DELETE /projects/{id}/contracts/{contractId} 删除合同并一并删除其变更单。\n" +
			"合同存在流水（付款或退款）时会返回 contract_has_transactions，请先删除相关流水。\n" +
			"不可撤销，需要 --yes 确认；仅项目家庭成员可操作。",
		Args: core.ExactArgs(2),
		Example: "  renojot contracts delete p_123 c_1 --yes\n" +
			"  renojot contracts delete p_123 c_1 --dry-run",
		RunE: func(cmd *cobra.Command, args []string) error {
			if err := app.RequireConfirm("删除合同"); err != nil {
				return err
			}
			data, err := app.DoJSON(http.MethodDelete, core.APIPath("projects", args[0], "contracts", args[1]), nil)
			if err != nil {
				return err
			}
			return app.Emit(data)
		},
	}
}

func newContractsVoidCmd(app *core.App) *cobra.Command {
	var reason string
	cmd := &cobra.Command{
		Use:   "void <project-id> <contract-id>",
		Short: "作废合同",
		Long: "调用 POST /projects/{id}/contracts/{contractId}/void 把合同标记为 cancelled，并自动撤回待审变更单。\n" +
			"已作废合同重复调用保持幂等；可选 --reason 记录原因（不超过 200 字）。\n" +
			"需要 --yes 确认；仅项目家庭成员可操作。",
		Args: core.ExactArgs(2),
		Example: "  renojot contracts void p_123 c_1 --yes\n" +
			"  renojot contracts void p_123 c_1 --reason 更换施工队 --yes",
		RunE: func(cmd *cobra.Command, args []string) error {
			if err := app.RequireConfirm("作废合同"); err != nil {
				return err
			}
			body := map[string]any{}
			core.SetIfChanged(cmd, body, "reason", "reason", reason)
			data, err := app.DoJSON(http.MethodPost, core.APIPath("projects", args[0], "contracts", args[1], "void"), body)
			if err != nil {
				return err
			}
			return app.Emit(data)
		},
	}
	cmd.Flags().StringVar(&reason, "reason", "", "作废原因（选填，不超过 200 字）")
	return cmd
}

func newContractChangesCmd(app *core.App) *cobra.Command {
	cmd := &cobra.Command{
		Use:   "changes",
		Short: "合同变更单：发起、审批与作废",
		Long:  "管理合同的增减项变更单。变更单状态为 pending / approved / rejected / voided；已批准变更的增减额只计入合同总额一次。",
	}
	cmd.AddCommand(
		newChangeCreateCmd(app),
		newChangeDecideCmd(app),
		newChangeVoidCmd(app),
	)
	return cmd
}

func newChangeCreateCmd(app *core.App) *cobra.Command {
	var title, originalPlan, proposedPlan, reason, recordID string
	var deltaCents int64
	cmd := &cobra.Command{
		Use:   "create <project-id> <contract-id>",
		Short: "发起合同变更单",
		Long: "调用 POST /projects/{id}/contracts/{contractId}/changes 创建待审变更单（status=pending）。\n" +
			"--title 必填；--delta-cents 为合同总额增减额，人民币整数分，可为负数。\n" +
			"已作废合同会返回 contract_cancelled；--record-id 须为当前项目内的有效记录。\n" +
			"可选字段仅在显式传入时发送；仅项目家庭成员可操作。",
		Args: core.ExactArgs(2),
		Example: "  renojot contracts changes create p_123 c_1 --title 加做阳台柜 --delta-cents 350000\n" +
			"  renojot contracts changes create p_123 c_1 --title 减项 --original-plan 做吊顶 --proposed-plan 取消吊顶 --reason 预算调整 --delta-cents -120000",
		RunE: func(cmd *cobra.Command, args []string) error {
			if err := core.RequireFlags(cmd, "title"); err != nil {
				return err
			}
			body := map[string]any{"title": title}
			core.SetIfChanged(cmd, body, "original-plan", "originalPlan", originalPlan)
			core.SetIfChanged(cmd, body, "proposed-plan", "proposedPlan", proposedPlan)
			core.SetIfChanged(cmd, body, "reason", "reason", reason)
			core.SetIfChanged(cmd, body, "delta-cents", "deltaCents", deltaCents)
			core.SetIfChanged(cmd, body, "record-id", "recordId", recordID)
			data, err := app.DoJSON(http.MethodPost, core.APIPath("projects", args[0], "contracts", args[1], "changes"), body)
			if err != nil {
				return err
			}
			return app.Emit(data)
		},
	}
	fs := cmd.Flags()
	fs.StringVar(&title, "title", "", "变更事项标题（必填）")
	fs.StringVar(&originalPlan, "original-plan", "", "原方案（选填）")
	fs.StringVar(&proposedPlan, "proposed-plan", "", "新方案（选填）")
	fs.StringVar(&reason, "reason", "", "变更原因（选填）")
	fs.Int64Var(&deltaCents, "delta-cents", 0, "合同总额增减额，人民币整数分，可为负（选填，仅显式传入时发送）")
	fs.StringVar(&recordID, "record-id", "", "关联现场记录 id（选填）")
	return cmd
}

func newChangeDecideCmd(app *core.App) *cobra.Command {
	var decision string
	cmd := &cobra.Command{
		Use:   "decide <project-id> <contract-id> <change-id>",
		Short: "审批合同变更单",
		Long: "调用 POST /projects/{id}/contracts/{contractId}/changes/{changeId}/decide 审批变更单，\n" +
			"--decision 必填，仅支持 approved / rejected。\n" +
			"重复提交相同结论保持幂等（不重复计入差额）；已处理为另一结论时返回 already_decided；\n" +
			"合同已作废返回 contract_cancelled；响应顶层含最新 budget 汇总。\n" +
			"需要 --yes 确认；仅项目家庭成员可操作。",
		Args: core.ExactArgs(3),
		Example: "  renojot contracts changes decide p_123 c_1 ch_1 --decision approved --yes\n" +
			"  renojot contracts changes decide p_123 c_1 ch_1 --decision rejected --yes",
		RunE: func(cmd *cobra.Command, args []string) error {
			if err := core.RequireFlags(cmd, "decision"); err != nil {
				return err
			}
			if err := app.RequireConfirm("审批变更单"); err != nil {
				return err
			}
			body := map[string]any{"decision": decision}
			data, err := app.DoJSON(http.MethodPost,
				core.APIPath("projects", args[0], "contracts", args[1], "changes", args[2], "decide"), body)
			if err != nil {
				return err
			}
			return app.Emit(data)
		},
	}
	cmd.Flags().StringVar(&decision, "decision", "", "审批结论：approved / rejected（必填）")
	return cmd
}

func newChangeVoidCmd(app *core.App) *cobra.Command {
	var reason string
	cmd := &cobra.Command{
		Use:   "void <project-id> <contract-id> <change-id>",
		Short: "作废或撤回变更单",
		Long: "调用 POST /projects/{id}/contracts/{contractId}/changes/{changeId}/void 作废变更单（pending 为撤回、approved 为作废）。\n" +
			"已作废变更单重复调用保持幂等；已拒绝的变更单不可作废，会返回 change_rejected。\n" +
			"可选 --reason 记录原因（不超过 200 字）。需要 --yes 确认；仅项目家庭成员可操作。",
		Args: core.ExactArgs(3),
		Example: "  renojot contracts changes void p_123 c_1 ch_1 --yes\n" +
			"  renojot contracts changes void p_123 c_1 ch_1 --reason 业主取消 --yes",
		RunE: func(cmd *cobra.Command, args []string) error {
			if err := app.RequireConfirm("作废变更单"); err != nil {
				return err
			}
			body := map[string]any{}
			core.SetIfChanged(cmd, body, "reason", "reason", reason)
			data, err := app.DoJSON(http.MethodPost,
				core.APIPath("projects", args[0], "contracts", args[1], "changes", args[2], "void"), body)
			if err != nil {
				return err
			}
			return app.Emit(data)
		},
	}
	cmd.Flags().StringVar(&reason, "reason", "", "作废原因（选填，不超过 200 字）")
	return cmd
}
