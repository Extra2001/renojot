package items

import (
	"fmt"
	"net/http"
	"net/url"
	"strings"

	"github.com/Extra2001/renojot/cli/internal/core"
	"github.com/spf13/cobra"
)

// New builds the items command group.
func New(app *core.App) *cobra.Command {
	cmd := &cobra.Command{
		Use:   "items",
		Short: "采购物品、候选型号、报价、交底与导入",
		Long: "管理项目采购物品及其候选型号、报价、安装交底、现场记录关联与 CSV 导入。\n" +
			"全部接口要求家庭成员权限（服务端校验）；金额一律为人民币整数分（cents）。",
	}
	cmd.AddCommand(
		newListCmd(app),
		newGetCmd(app),
		newCreateCmd(app),
		newUpdateCmd(app),
		newDeleteCmd(app),
		newCandidateCmd(app),
		newQuoteCmd(app),
		newHandoffCmd(app),
		newLinkCmd(app),
		newImportCmd(app),
	)
	return cmd
}

func newListCmd(app *core.App) *cobra.Command {
	var room, category string
	cmd := &cobra.Command{
		Use:   "list <project-id>",
		Short: "列出项目采购物品与预算摘要",
		Long:  "列出项目下的采购物品及预算摘要。--room 与 --category 为非空时作为精确匹配查询参数（roomName / category）。",
		Args:  core.ExactArgs(1),
		Example: "  renojot items list p_123\n" +
			"  renojot items list p_123 --room 厨房 --category 电器",
		RunE: func(cmd *cobra.Command, args []string) error {
			query := url.Values{}
			if v := strings.TrimSpace(room); v != "" {
				query.Set("roomName", v)
			}
			if v := strings.TrimSpace(category); v != "" {
				query.Set("category", v)
			}
			data, err := app.CallJSON(http.MethodGet, core.APIPath("projects", args[0], "items"), nil,
				&core.CallOptions{Query: query})
			if err != nil {
				return err
			}
			return app.Emit(data)
		},
	}
	cmd.Flags().StringVar(&room, "room", "", "按房间名称精确筛选（选填，查询参数 roomName）")
	cmd.Flags().StringVar(&category, "category", "", "按类别精确筛选（选填）")
	return cmd
}

func newGetCmd(app *core.App) *cobra.Command {
	return &cobra.Command{
		Use:     "get <project-id> <item-id>",
		Short:   "查看物品详情",
		Long:    "获取单个物品详情，含候选型号、报价、交底记录、关联现场记录与相关流水。",
		Args:    core.ExactArgs(2),
		Example: "  renojot items get p_123 it_456",
		RunE: func(cmd *cobra.Command, args []string) error {
			data, err := app.DoJSON(http.MethodGet, core.APIPath("projects", args[0], "items", args[1]), nil)
			if err != nil {
				return err
			}
			return app.Emit(data)
		},
	}
}

func newCreateCmd(app *core.App) *cobra.Command {
	var name, category, room, source, progress, planStatus, notes, clientOpID string
	var quantity int
	var budgetCents, confirmedTotalCents int64
	var excludeFromPlan bool
	cmd := &cobra.Command{
		Use:   "create <project-id>",
		Short: "新增采购物品",
		Long: "在项目下新增采购物品。金额使用人民币整数分；--budget-cents 0 表示免费（仅显式传入时发送）。\n" +
			"--client-op-id 为客户端幂等操作 id（仅显式传入时发送）；重复提交同一 id 时服务端去重，不会重复创建物品。\n" +
			"来源 --source：self_buy（自购，默认）/ package（装修套餐）/ custom（定制提供）/ existing（已有利旧）/ gift（赠送）；\n" +
			"进度 --progress：researching（待研究，默认）/ comparing（选型中）/ decided（已确定）/ ordered（已下单）/ delivered（已到货）/ installed（已安装）/ accepted（已验收）；\n" +
			"计划状态 --plan-status：active（进行中，默认）/ paused（暂缓）/ reserved（仅预留）/ cancelled（取消）。",
		Args: core.ExactArgs(1),
		Example: "  renojot items create p_123 --name 冰箱 --room 厨房 --category 电器 --budget-cents 500000\n" +
			"  renojot items create p_123 --name 赠品 --budget-cents 0 --exclude-from-plan\n" +
			"  renojot items create p_123 --name 洗碗机 --client-op-id op_123（幂等，重复提交不会重复创建）",
		RunE: func(cmd *cobra.Command, args []string) error {
			if err := core.RequireFlags(cmd, "name"); err != nil {
				return err
			}
			body := map[string]any{"name": name}
			core.SetIfChanged(cmd, body, "category", "category", category)
			core.SetIfChanged(cmd, body, "room", "roomName", room)
			core.SetIfChanged(cmd, body, "source", "source", source)
			core.SetIfChanged(cmd, body, "progress", "progress", progress)
			core.SetIfChanged(cmd, body, "plan-status", "planStatus", planStatus)
			core.SetIfChanged(cmd, body, "quantity", "quantity", quantity)
			core.SetIfChanged(cmd, body, "budget-cents", "budgetCents", budgetCents)
			core.SetIfChanged(cmd, body, "confirmed-total-cents", "confirmedTotalCents", confirmedTotalCents)
			core.SetIfChanged(cmd, body, "exclude-from-plan", "excludeFromPlan", excludeFromPlan)
			core.SetIfChanged(cmd, body, "client-op-id", "clientOpId", clientOpID)
			core.SetIfChanged(cmd, body, "notes", "notes", notes)
			data, err := app.DoJSON(http.MethodPost, core.APIPath("projects", args[0], "items"), body)
			if err != nil {
				return err
			}
			return app.Emit(data)
		},
	}
	cmd.Flags().StringVar(&name, "name", "", "物品名称（必填，1-160 字）")
	cmd.Flags().StringVar(&category, "category", "", "类别（选填）")
	cmd.Flags().StringVar(&room, "room", "", "房间名称（选填，字段 roomName）")
	cmd.Flags().StringVar(&source, "source", "", "来源：self_buy / package / custom / existing / gift（选填，默认 self_buy）")
	cmd.Flags().StringVar(&progress, "progress", "", "采购进度：researching / comparing / decided / ordered / delivered / installed / accepted（选填，默认 researching）")
	cmd.Flags().StringVar(&planStatus, "plan-status", "", "计划状态：active / paused / reserved / cancelled（选填，默认 active）")
	cmd.Flags().IntVar(&quantity, "quantity", 1, "数量（选填，默认 1；仅显式传入时发送）")
	cmd.Flags().Int64Var(&budgetCents, "budget-cents", 0, "预算金额，人民币整数分（选填；0 合法表示免费）")
	cmd.Flags().Int64Var(&confirmedTotalCents, "confirmed-total-cents", 0, "成交总额，人民币整数分（选填）")
	cmd.Flags().BoolVar(&excludeFromPlan, "exclude-from-plan", false, "不计入采购计划（选填）")
	cmd.Flags().StringVar(&clientOpID, "client-op-id", "", "客户端幂等操作 id（选填；重复提交同一 id 时服务端不重复创建）")
	cmd.Flags().StringVar(&notes, "notes", "", "备注（选填）")
	core.EnumFlag(cmd, "source", "self_buy", "package", "custom", "existing", "gift")
	core.EnumFlag(cmd, "progress", "researching", "comparing", "decided", "ordered", "delivered", "installed", "accepted")
	core.EnumFlag(cmd, "plan-status", "active", "paused", "reserved", "cancelled")
	return cmd
}

func newUpdateCmd(app *core.App) *cobra.Command {
	var expectedRevision int64
	var name, category, room, source, progress, planStatus string
	var excludeFromPlan bool
	var quantity int
	var budgetCents int64
	var clearBudget bool
	var confirmedTotalCents int64
	var clearConfirmedTotal bool
	var selectedCandidateID, selectionReason, notes string
	var recordFullPayment bool
	var paymentClientOpID, paymentNote string
	cmd := &cobra.Command{
		Use:   "update <project-id> <item-id>",
		Short: "更新采购物品（乐观锁）",
		Long: "按 --expected-revision 乐观锁更新物品；版本不一致返回 409 revision_conflict。所有可选字段仅在显式传入时发送。\n" +
			"金额为人民币整数分，--budget-cents 0 合法；--clear-budget / --clear-confirmed-total 清空对应金额；\n" +
			"--selected-candidate-id 传空字符串可清空已选型号。\n" +
			"--record-full-payment 会在成交总额大于 0 时写入一笔全款支出流水，并用 --payment-client-op-id 保证同一操作只入账一次（幂等）。\n" +
			"来源 --source：self_buy / package / custom / existing / gift；进度 --progress：researching / comparing / decided / ordered / delivered / installed / accepted；计划状态 --plan-status：active / paused / reserved / cancelled。",
		Args: core.ExactArgs(2),
		Example: "  renojot items update p_123 it_456 --expected-revision 1 --progress ordered\n" +
			"  renojot items update p_123 it_456 --expected-revision 2 --budget-cents 0 --clear-confirmed-total\n" +
			"  renojot items update p_123 it_456 --expected-revision 3 --selected-candidate-id \"\"\n" +
			"  renojot items update p_123 it_456 --expected-revision 4 --confirmed-total-cents 500000 --record-full-payment --payment-client-op-id op_1 --payment-note 全款",
		RunE: func(cmd *cobra.Command, args []string) error {
			if err := core.RequireFlags(cmd, "expected-revision"); err != nil {
				return err
			}
			body := map[string]any{"expectedRevision": expectedRevision}
			core.SetIfChanged(cmd, body, "name", "name", name)
			core.SetIfChanged(cmd, body, "category", "category", category)
			core.SetIfChanged(cmd, body, "room", "roomName", room)
			core.SetIfChanged(cmd, body, "source", "source", source)
			core.SetIfChanged(cmd, body, "progress", "progress", progress)
			core.SetIfChanged(cmd, body, "plan-status", "planStatus", planStatus)
			core.SetIfChanged(cmd, body, "exclude-from-plan", "excludeFromPlan", excludeFromPlan)
			core.SetIfChanged(cmd, body, "quantity", "quantity", quantity)
			core.SetIfChanged(cmd, body, "budget-cents", "budgetCents", budgetCents)
			core.SetIfChanged(cmd, body, "clear-budget", "clearBudget", clearBudget)
			core.SetIfChanged(cmd, body, "confirmed-total-cents", "confirmedTotalCents", confirmedTotalCents)
			core.SetIfChanged(cmd, body, "clear-confirmed-total", "clearConfirmedTotal", clearConfirmedTotal)
			core.SetIfChanged(cmd, body, "selected-candidate-id", "selectedCandidateId", selectedCandidateID)
			core.SetIfChanged(cmd, body, "selection-reason", "selectionReason", selectionReason)
			core.SetIfChanged(cmd, body, "notes", "notes", notes)
			core.SetIfChanged(cmd, body, "record-full-payment", "recordFullPayment", recordFullPayment)
			core.SetIfChanged(cmd, body, "payment-client-op-id", "paymentClientOpId", paymentClientOpID)
			core.SetIfChanged(cmd, body, "payment-note", "paymentNote", paymentNote)
			data, err := app.DoJSON(http.MethodPatch, core.APIPath("projects", args[0], "items", args[1]), body)
			if err != nil {
				return err
			}
			return app.Emit(data)
		},
	}
	cmd.Flags().Int64Var(&expectedRevision, "expected-revision", 0, "当前物品版本号 revision（必填）")
	cmd.Flags().StringVar(&name, "name", "", "物品名称（选填，1-160 字）")
	cmd.Flags().StringVar(&category, "category", "", "类别（选填）")
	cmd.Flags().StringVar(&room, "room", "", "房间名称（选填，字段 roomName）")
	cmd.Flags().StringVar(&source, "source", "", "来源：self_buy / package / custom / existing / gift（选填）")
	cmd.Flags().StringVar(&progress, "progress", "", "采购进度：researching / comparing / decided / ordered / delivered / installed / accepted（选填）")
	cmd.Flags().StringVar(&planStatus, "plan-status", "", "计划状态：active / paused / reserved / cancelled（选填）")
	cmd.Flags().BoolVar(&excludeFromPlan, "exclude-from-plan", false, "不计入采购计划（选填）")
	cmd.Flags().IntVar(&quantity, "quantity", 0, "数量（选填，须大于 0）")
	cmd.Flags().Int64Var(&budgetCents, "budget-cents", 0, "预算金额，人民币整数分（选填；0 合法表示免费）")
	cmd.Flags().BoolVar(&clearBudget, "clear-budget", false, "清空预算金额（选填）")
	cmd.Flags().Int64Var(&confirmedTotalCents, "confirmed-total-cents", 0, "成交总额，人民币整数分（选填）")
	cmd.Flags().BoolVar(&clearConfirmedTotal, "clear-confirmed-total", false, "清空成交总额（选填）")
	cmd.Flags().StringVar(&selectedCandidateID, "selected-candidate-id", "", "选定候选型号 id（选填，显式传空串可清空）")
	cmd.Flags().StringVar(&selectionReason, "selection-reason", "", "选定理由（选填）")
	cmd.Flags().StringVar(&notes, "notes", "", "备注（选填）")
	cmd.Flags().BoolVar(&recordFullPayment, "record-full-payment", false, "按成交总额记录一笔全款支出（选填，需成交总额大于 0）")
	cmd.Flags().StringVar(&paymentClientOpID, "payment-client-op-id", "", "付款幂等操作 id（选填，与 --record-full-payment 配合避免重复入账）")
	cmd.Flags().StringVar(&paymentNote, "payment-note", "", "付款备注（选填）")
	core.EnumFlag(cmd, "source", "self_buy", "package", "custom", "existing", "gift")
	core.EnumFlag(cmd, "progress", "researching", "comparing", "decided", "ordered", "delivered", "installed", "accepted")
	core.EnumFlag(cmd, "plan-status", "active", "paused", "reserved", "cancelled")
	return cmd
}

func newDeleteCmd(app *core.App) *cobra.Command {
	cmd := &cobra.Command{
		Use:   "delete <project-id> <item-id>",
		Short: "删除采购物品",
		Long: "永久删除物品及其候选型号、报价、交底与关联记录，不可恢复。\n" +
			"执行前会在交互式终端展示将删除的物品详情并要求输入 DELETE 确认；" +
			"--dry-run 仅预览将发送的删除请求，不访问详情、不执行删除且无需确认。",
		Args: core.ExactArgs(2),
		Example: "  renojot items delete p_123 it_456\n" +
			"  renojot items delete p_123 it_456 --dry-run",
		RunE: func(cmd *cobra.Command, args []string) error {
			projectID, itemID := args[0], args[1]
			if !app.DryRun {
				detail, err := app.DoJSON(http.MethodGet, core.APIPath("projects", projectID, "items", itemID), nil)
				if err != nil {
					return err
				}
				detailMap, _ := detail.(map[string]any)
				if detailMap == nil {
					detailMap = map[string]any{}
				}
				details := []string{
					"项目: " + projectID,
					"物品: " + itemLabel(detailMap, itemID),
				}
				if room := core.StringValue(detailMap, "roomName"); room != "" {
					details = append(details, "房间: "+room)
				}
				if category := core.StringValue(detailMap, "category"); category != "" {
					details = append(details, "类别: "+category)
				}
				candidates, _ := countListField(detailMap, "candidates")
				handoffs, _ := countListField(detailMap, "handoffs")
				linkedRecords, _ := countListField(detailMap, "linkedRecords")
				details = append(details,
					fmt.Sprintf("候选型号: %d 个", candidates),
					fmt.Sprintf("交底记录: %d 条", handoffs),
					fmt.Sprintf("关联记录: %d 条", linkedRecords),
				)
				if transactions, ok := countListField(detailMap, "transactions"); ok {
					details = append(details, fmt.Sprintf("流水记录: %d 条", transactions))
				}
				details = append(details, "影响: 将永久删除该物品及其候选型号、报价、交底、关联记录，不可恢复")
				if err := app.RequireHumanConfirm("删除物品", "DELETE", details...); err != nil {
					return err
				}
			}
			data, err := app.DoJSON(http.MethodDelete, core.APIPath("projects", projectID, "items", itemID), nil)
			if err != nil {
				return err
			}
			return app.Emit(data)
		},
	}
	core.MarkHumanConfirm(cmd, "DELETE")
	return cmd
}

// countListField returns the length of an array-valued JSON field and whether it was present.
func countListField(m map[string]any, key string) (int, bool) {
	v, ok := m[key]
	if !ok || v == nil {
		return 0, false
	}
	arr, ok := v.([]any)
	if !ok {
		return 0, false
	}
	return len(arr), true
}

// itemLabel renders an item name with a parenthesized id for confirmation details.
func itemLabel(m map[string]any, fallbackID string) string {
	name := core.StringValue(m, "name")
	if name == "" {
		return fallbackID
	}
	if fallbackID == "" {
		return name
	}
	return fmt.Sprintf("%s (%s)", name, fallbackID)
}

// candidateLabel renders a candidate brand/model with a parenthesized id for confirmation details.
func candidateLabel(m map[string]any, fallbackID string) string {
	brand := core.StringValue(m, "brand")
	model := core.StringValue(m, "modelName")
	label := strings.TrimSpace(brand + " " + model)
	if label == "" {
		return fallbackID
	}
	if fallbackID == "" {
		return label
	}
	return fmt.Sprintf("%s (%s)", label, fallbackID)
}
