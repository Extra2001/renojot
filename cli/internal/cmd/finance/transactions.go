package finance

import (
	"fmt"
	"net/http"
	"net/url"
	"strings"

	"github.com/Extra2001/renojot/cli/internal/core"
	"github.com/spf13/cobra"
)

// fetchProjectResource performs a GET for a project-scoped resource list.
func fetchProjectResource(app *core.App, projectID, resource string) (any, error) {
	return app.DoJSON(http.MethodGet, core.APIPath("projects", projectID, resource), nil)
}

// txDetails renders the target transaction fields shown before a confirmation prompt.
func txDetails(projectID, txID string, tx map[string]any) []string {
	lines := []string{
		"项目: " + projectID,
		"流水: " + txID,
	}
	if v := core.StringValue(tx, "txType"); v != "" {
		lines = append(lines, "类型: "+v)
	}
	if amount, ok := core.Int64Value(tx, "amountCents"); ok {
		lines = append(lines, fmt.Sprintf("金额: %d 分", amount))
	}
	if v := core.StringValue(tx, "status"); v != "" {
		lines = append(lines, "状态: "+v)
	}
	if v := core.StringValue(tx, "category"); v != "" {
		lines = append(lines, "分类: "+v)
	}
	if v := core.StringValue(tx, "itemId"); v != "" {
		lines = append(lines, "关联物品: "+v)
	}
	if v := core.StringValue(tx, "contractId"); v != "" {
		lines = append(lines, "关联合同: "+v)
	}
	if v := core.StringValue(tx, "originalTransactionId"); v != "" {
		lines = append(lines, "原流水: "+v)
	}
	if v := core.StringValue(tx, "occurredAt"); v != "" {
		lines = append(lines, "发生时间: "+v)
	}
	return lines
}

// loadTransaction fetches the transaction list and resolves the target transaction.
func loadTransaction(app *core.App, projectID, txID string) (map[string]any, error) {
	data, err := fetchProjectResource(app, projectID, "transactions")
	if err != nil {
		return nil, err
	}
	tx := core.FindByID(data, txID)
	if tx == nil {
		return nil, core.NotFoundError("流水")
	}
	return tx, nil
}

// NewTransactions builds the top-level transactions command group.
func NewTransactions(app *core.App) *cobra.Command {
	cmd := &cobra.Command{
		Use:   "transactions",
		Short: "账本流水：查询、新增、修改、删除、结算与冲正",
		Long: "管理项目账本流水（支出 / 退款）。所有接口要求项目家庭成员（所有者 / 家庭管理员）身份；\n" +
			"金额字段均为人民币整数分（amountCents 等），任何一笔付款只入账一次。",
	}
	cmd.AddCommand(
		newTransactionsListCmd(app),
		newTransactionsCreateCmd(app),
		newTransactionsUpdateCmd(app),
		newTransactionsDeleteCmd(app),
		newTransactionsSettleCmd(app),
		newTransactionsReverseCmd(app),
	)
	return cmd
}

func newTransactionsListCmd(app *core.App) *cobra.Command {
	var category, itemID, contractID, txType string
	cmd := &cobra.Command{
		Use:     "list <project-id>",
		Short:   "列出项目流水（最新 500 条）",
		Long:    "调用 GET /projects/{id}/transactions，返回按发生时间倒序的流水列表。\n可选筛选参数：category、itemId、contractId、txType（expense / refund）。仅项目家庭成员可访问。",
		Args:    core.ExactArgs(1),
		Example: "  renojot transactions list p_123\n  renojot transactions list p_123 --tx-type refund --contract-id c_456",
		RunE: func(cmd *cobra.Command, args []string) error {
			query := url.Values{}
			if v := strings.TrimSpace(category); v != "" {
				query.Set("category", v)
			}
			if v := strings.TrimSpace(itemID); v != "" {
				query.Set("itemId", v)
			}
			if v := strings.TrimSpace(contractID); v != "" {
				query.Set("contractId", v)
			}
			if v := strings.TrimSpace(txType); v != "" {
				query.Set("txType", v)
			}
			data, err := app.CallJSON(http.MethodGet, core.APIPath("projects", args[0], "transactions"), nil,
				&core.CallOptions{Query: query})
			if err != nil {
				return err
			}
			return app.Emit(data)
		},
	}
	cmd.Flags().StringVar(&category, "category", "", "按分类筛选（选填）")
	cmd.Flags().StringVar(&itemID, "item-id", "", "按关联物品 id 筛选（选填）")
	cmd.Flags().StringVar(&contractID, "contract-id", "", "按关联合同 id 筛选（选填）")
	cmd.Flags().StringVar(&txType, "tx-type", "", "按交易类型筛选：expense / refund（选填）")
	core.EnumFlag(cmd, "tx-type", "expense", "refund")
	return cmd
}

// txOptional holds the optional flags shared by `create` and `update`.
type txOptional struct {
	itemID                   string
	contractID               string
	category                 string
	txType                   string
	paymentStage             string
	status                   string
	refundKind               string
	originalTransactionID    string
	adjustItemConfirmedTotal bool
	newConfirmedTotalCents   int64
	occurredAt               string
	note                     string
}

func addTxOptionalFlags(cmd *cobra.Command, f *txOptional, defaultTxType string) {
	fs := cmd.Flags()
	fs.StringVar(&f.itemID, "item-id", "", "关联物品 id（选填，与 --contract-id 二选一）")
	fs.StringVar(&f.contractID, "contract-id", "", "关联合同 id（选填，与 --item-id 二选一）")
	fs.StringVar(&f.category, "category", "", "分类（选填）")
	fs.StringVar(&f.txType, "tx-type", defaultTxType, "交易类型：expense / refund（选填，默认 expense）")
	fs.StringVar(&f.paymentStage, "payment-stage", "", "付款阶段：full / deposit / milestone / balance / install / other（选填，默认 full）")
	fs.StringVar(&f.status, "status", "", "状态：settled / pending_refund（支出必须为 settled；退款默认 settled）")
	fs.StringVar(&f.refundKind, "refund-kind", "", "退款类型：price_drop / rebuy / cancel（仅退款，默认 price_drop）")
	fs.StringVar(&f.originalTransactionID, "original-transaction-id", "", "退款关联的原支出流水 id（退款必填）")
	fs.BoolVar(&f.adjustItemConfirmedTotal, "adjust-item-confirmed-total", false, "是否同步调整物品成交价（仅 price_drop 退款生效；显式 false 表示保留物品原价）")
	fs.Int64Var(&f.newConfirmedTotalCents, "new-confirmed-total-cents", 0, "调整后的物品成交总价，人民币整数分（仅 price_drop 退款生效）")
	fs.StringVar(&f.occurredAt, "occurred-at", "", "发生时间（RFC3339，选填）")
	fs.StringVar(&f.note, "note", "", "备注（选填）")
	core.EnumFlag(cmd, "tx-type", "expense", "refund")
	core.EnumFlag(cmd, "payment-stage", "full", "deposit", "milestone", "balance", "install", "other")
	core.EnumFlag(cmd, "status", "settled", "pending_refund")
	core.EnumFlag(cmd, "refund-kind", "price_drop", "rebuy", "cancel")
}

func applyTxOptionalIfChanged(cmd *cobra.Command, body map[string]any, f *txOptional) {
	core.SetIfChanged(cmd, body, "item-id", "itemId", f.itemID)
	core.SetIfChanged(cmd, body, "contract-id", "contractId", f.contractID)
	core.SetIfChanged(cmd, body, "category", "category", f.category)
	core.SetIfChanged(cmd, body, "tx-type", "txType", f.txType)
	core.SetIfChanged(cmd, body, "payment-stage", "paymentStage", f.paymentStage)
	core.SetIfChanged(cmd, body, "status", "status", f.status)
	core.SetIfChanged(cmd, body, "refund-kind", "refundKind", f.refundKind)
	core.SetIfChanged(cmd, body, "original-transaction-id", "originalTransactionId", f.originalTransactionID)
	if cmd.Flags().Changed("adjust-item-confirmed-total") {
		body["adjustItemConfirmedTotal"] = f.adjustItemConfirmedTotal
	}
	core.SetIfChanged(cmd, body, "new-confirmed-total-cents", "newConfirmedTotalCents", f.newConfirmedTotalCents)
	core.SetIfChanged(cmd, body, "occurred-at", "occurredAt", f.occurredAt)
	core.SetIfChanged(cmd, body, "note", "note", f.note)
}

func newTransactionsCreateCmd(app *core.App) *cobra.Command {
	var amountCents int64
	var clientOpID string
	var opt txOptional
	cmd := &cobra.Command{
		Use:   "create <project-id>",
		Short: "新增一笔流水（支出或退款）",
		Long: "调用 POST /projects/{id}/transactions 记录一笔支出或退款。\n" +
			"amountCents 必填且必须大于 0；itemId 与 contractId 只能二选一；\n" +
			"txType 仅支持 expense / refund，paymentStage 支持 full / deposit / milestone / balance / install / other，\n" +
			"status 支持 settled / pending_refund，退款 refundKind 支持 price_drop / rebuy / cancel。\n" +
			"可选字段仅在显式传入时发送；--adjust-item-confirmed-total 显式传 false 表示保留物品原价。\n" +
			"--client-op-id 为幂等键：同一项目同一用户重复提交相同幂等键时返回原流水（HTTP 200）。\n" +
			"仅项目家庭成员可操作。",
		Args: core.ExactArgs(1),
		Example: "  renojot transactions create p_123 --amount-cents 120000 --item-id i_1 --category 主材 --note 瓷砖货款\n" +
			"  renojot transactions create p_123 --amount-cents 120000 --contract-id c_1 --tx-type expense --payment-stage deposit\n" +
			"  renojot transactions create p_123 --amount-cents 50000 --tx-type refund --original-transaction-id t_1 --refund-kind price_drop --adjust-item-confirmed-total=false --new-confirmed-total-cents 80000 --client-op-id op-001",
		RunE: func(cmd *cobra.Command, args []string) error {
			if err := core.RequireFlags(cmd, "amount-cents"); err != nil {
				return err
			}
			body := map[string]any{"amountCents": amountCents}
			applyTxOptionalIfChanged(cmd, body, &opt)
			core.SetIfChanged(cmd, body, "client-op-id", "clientOpId", clientOpID)
			data, err := app.DoJSON(http.MethodPost, core.APIPath("projects", args[0], "transactions"), body)
			if err != nil {
				return err
			}
			return app.Emit(data)
		},
	}
	cmd.Flags().Int64Var(&amountCents, "amount-cents", 0, "金额，人民币整数分（必填，必须大于 0）")
	addTxOptionalFlags(cmd, &opt, "expense")
	cmd.Flags().StringVar(&clientOpID, "client-op-id", "", "客户端幂等键（选填，重复提交返回原流水）")
	return cmd
}

func newTransactionsUpdateCmd(app *core.App) *cobra.Command {
	var opt txOptional
	cmd := &cobra.Command{
		Use:   "update <project-id> <tx-id>",
		Short: "修改一笔流水（部分更新）",
		Long: "调用 PATCH /projects/{id}/transactions/{txId}，只修改显式传入的字段（全指针语义）。\n" +
			"显式传入空字符串可清空 itemId / contractId / category / note 等字段；\n" +
			"txType 仅支持 expense / refund，paymentStage 支持 full / deposit / milestone / balance / install / other，\n" +
			"status 支持 settled / pending_refund（已冲正流水不能恢复为有效状态）。\n" +
			"--adjust-item-confirmed-total 支持显式 false（保留物品原价）。\n" +
			"不支持修改幂等键 clientOpId。仅项目家庭成员可操作。",
		Args: core.ExactArgs(2),
		Example: "  renojot transactions update p_123 t_1 --amount-cents 150000 --note 补差价\n" +
			"  renojot transactions update p_123 t_1 --category \"\" --item-id \"\"\n" +
			"  renojot transactions update p_123 t_1 --tx-type refund --status pending_refund --adjust-item-confirmed-total=false",
		RunE: func(cmd *cobra.Command, args []string) error {
			body := map[string]any{}
			applyTxOptionalIfChanged(cmd, body, &opt)
			data, err := app.DoJSON(http.MethodPatch, core.APIPath("projects", args[0], "transactions", args[1]), body)
			if err != nil {
				return err
			}
			return app.Emit(data)
		},
	}
	addTxOptionalFlags(cmd, &opt, "")
	return cmd
}

func newTransactionsDeleteCmd(app *core.App) *cobra.Command {
	cmd := &cobra.Command{
		Use:   "delete <project-id> <tx-id>",
		Short: "删除一笔流水",
		Long: "调用 DELETE /projects/{id}/transactions/{txId} 永久删除流水。\n" +
			"支出存在退款记录时会返回 transaction_has_refunds；删除已到账降价退款会恢复物品成交价。\n" +
			"不可撤销：执行前会先读取目标流水，并在交互式终端列出详情与影响，要求输入 DELETE 确认。\n" +
			"--dry-run 仅打印将发送的请求，不读取目标、不确认，也不发送任何请求。仅项目家庭成员可操作。",
		Args: core.ExactArgs(2),
		Example: "  renojot transactions delete p_123 t_1\n" +
			"  renojot transactions delete p_123 t_1 --dry-run",
		RunE: func(cmd *cobra.Command, args []string) error {
			if !app.DryRun {
				tx, err := loadTransaction(app, args[0], args[1])
				if err != nil {
					return err
				}
				details := append(txDetails(args[0], args[1], tx),
					"影响: 永久删除该流水，不可恢复；存在退款时可能被服务端拒绝；删除已到账降价退款会恢复物品成交价")
				if err := app.RequireHumanConfirm("删除流水", "DELETE", details...); err != nil {
					return err
				}
			}
			data, err := app.DoJSON(http.MethodDelete, core.APIPath("projects", args[0], "transactions", args[1]), nil)
			if err != nil {
				return err
			}
			return app.Emit(data)
		},
	}
	core.MarkHumanConfirm(cmd, "DELETE")
	return cmd
}

func newTransactionsSettleCmd(app *core.App) *cobra.Command {
	cmd := &cobra.Command{
		Use:   "settle <project-id> <tx-id>",
		Short: "把待退退款标记为已到账",
		Long: "调用 PATCH /projects/{id}/transactions/{txId}/settle 把 pending_refund 退款标记为 settled。\n" +
			"该操作幂等：已结算的退款再次调用直接返回当前流水；仅退款记录可结算，已冲正的退款会被拒绝。\n" +
			"降价退款（price_drop）结算时会同步调整关联物品成交价（若适用）。\n" +
			"执行前会先读取目标流水，并在交互式终端列出详情与影响，要求输入 SETTLE 确认；\n" +
			"--dry-run 仅打印将发送的请求，不读取目标、不确认，也不发送任何请求。仅项目家庭成员可操作。",
		Args: core.ExactArgs(2),
		Example: "  renojot transactions settle p_123 t_1\n" +
			"  renojot transactions settle p_123 t_1 --dry-run",
		RunE: func(cmd *cobra.Command, args []string) error {
			if !app.DryRun {
				tx, err := loadTransaction(app, args[0], args[1])
				if err != nil {
					return err
				}
				details := append(txDetails(args[0], args[1], tx),
					"影响: 将退款标记为已到账；降价退款会同步调整物品成交价（若适用）")
				if err := app.RequireHumanConfirm("标记退款已到账", "SETTLE", details...); err != nil {
					return err
				}
			}
			data, err := app.DoJSON(http.MethodPatch, core.APIPath("projects", args[0], "transactions", args[1], "settle"), nil)
			if err != nil {
				return err
			}
			return app.Emit(data)
		},
	}
	core.MarkHumanConfirm(cmd, "SETTLE")
	return cmd
}

func newTransactionsReverseCmd(app *core.App) *cobra.Command {
	var reason string
	cmd := &cobra.Command{
		Use:   "reverse <project-id> <tx-id>",
		Short: "冲正一笔流水",
		Long: "调用 PATCH /projects/{id}/transactions/{txId}/reverse 把流水标记为 reversed。\n" +
			"已冲正的流水重复调用保持幂等（直接返回当前记录）；\n" +
			"支出存在未冲正退款时会返回 transaction_has_refunds，请先冲正相关退款；\n" +
			"冲正已到账的降价退款会恢复物品成交价。\n" +
			"可选 --reason 记录原因（不超过 200 字）。执行前会先读取目标流水，并在交互式终端列出详情与影响，\n" +
			"要求输入 REVERSE 确认；--dry-run 仅打印将发送的请求，不读取目标、不确认，也不发送任何请求。\n" +
			"仅项目家庭成员可操作。",
		Args: core.ExactArgs(2),
		Example: "  renojot transactions reverse p_123 t_1\n" +
			"  renojot transactions reverse p_123 t_1 --reason 录入错误\n" +
			"  renojot transactions reverse p_123 t_1 --reason 录入错误 --dry-run",
		RunE: func(cmd *cobra.Command, args []string) error {
			if !app.DryRun {
				tx, err := loadTransaction(app, args[0], args[1])
				if err != nil {
					return err
				}
				details := txDetails(args[0], args[1], tx)
				if r := strings.TrimSpace(reason); r != "" {
					details = append(details, "原因: "+r)
				}
				details = append(details,
					"影响: 冲正后流水标记为 reversed，不再计入账本；已到账降价退款会恢复物品成交价（若适用）")
				if err := app.RequireHumanConfirm("冲正流水", "REVERSE", details...); err != nil {
					return err
				}
			}
			body := map[string]any{}
			core.SetIfChanged(cmd, body, "reason", "reason", reason)
			data, err := app.DoJSON(http.MethodPatch, core.APIPath("projects", args[0], "transactions", args[1], "reverse"), body)
			if err != nil {
				return err
			}
			return app.Emit(data)
		},
	}
	cmd.Flags().StringVar(&reason, "reason", "", "冲正原因（选填，不超过 200 字）")
	core.MarkHumanConfirm(cmd, "REVERSE")
	return cmd
}
