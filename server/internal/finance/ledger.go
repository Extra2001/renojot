package finance

import (
	"strconv"
	"strings"
)

// ItemBudgetInput captures the exact integer-cent inputs needed to compute a row's budget status.
type ItemBudgetInput struct {
	ID                  string
	Name                string
	Category            string
	Source              string // self_buy, package, custom, existing, gift
	PlanStatus          string // active, paused, reserved, cancelled
	ExcludeFromPlan     bool
	BudgetCents         *int64 // nil = 未知，0 = 确认免费
	ConfirmedTotalCents *int64 // nil = 未定价
}

// TxInput captures a single ledger transaction in integer cents.
type TxInput struct {
	ID          string
	ItemID      string // empty for unlinked / category-less project expense
	TxType      string // expense, refund
	Status      string // settled, pending_refund
	AmountCents int64
}

// RowBudgetSummary represents per-item budget calculation in integer cents.
type RowBudgetSummary struct {
	ItemID                string `json:"itemId"`
	NetPaidCents          int64  `json:"netPaidCents"`
	PendingRefundCents    int64  `json:"pendingRefundCents"`
	ExpectedTotalCents    *int64 `json:"expectedTotalCents"`
	RemainingReserveCents int64  `json:"remainingReserveCents"`
	EstimateIncomplete    bool   `json:"estimateIncomplete"`
}

// ProjectBudgetSummary represents the complete project budget calculation strictly following docs/03-money.md.
type ProjectBudgetSummary struct {
	BudgetCapCents           *int64                      `json:"budgetCapCents"`
	NetPaidCents             int64                       `json:"netPaidCents"`
	PendingRefundCents       int64                       `json:"pendingRefundCents"`
	AvailableBalanceCents    *int64                      `json:"availableBalanceCents"`
	RemainingReserveCents    int64                       `json:"remainingReserveCents"`
	ProjectedFinalSpendCents int64                       `json:"projectedFinalSpendCents"`
	ProjectedBalanceCents    *int64                      `json:"projectedBalanceCents"`
	EstimateIncompleteCount  int                         `json:"estimateIncompleteCount"`
	EstimateIncomplete       bool                        `json:"estimateIncomplete"`
	Rows                     map[string]RowBudgetSummary `json:"rows"`
}

// ComputeProjectBudget computes all 6 canonical formulas in integer cents with zero floating point.
//
// Formulas (docs/03-money.md):
//   - 已付净额 = 有效支出之和 - 已到账退款之和（待退仅提示）
//   - 可用余额 = 预算上限 - 已付净额
//   - 每行预计总额：已确认最终含税成交总额优先；未定价自购取行预算；
//     仅预留/赠送/利旧/套餐或定制已含且无单独成交价默认 0；取消无剩余义务归 0；暂缓若显式移出计划归 0；
//     自购进行中若无成交价且无行预算，则标为「估算不完整」。
//   - 每行尚需预留 = max(0, 预计总额 - 该行已付净额)
//   - 预计最终支出 = 已付净额 + 全部尚需预留
//   - 预计结余 = 预算上限 - 预计最终支出（负数表示超支，不截成零）
func ComputeProjectBudget(budgetCapCents *int64, items []ItemBudgetInput, txs []TxInput) ProjectBudgetSummary {
	var totalNetPaid int64
	var totalPendingRefund int64
	paidByItem := make(map[string]int64, len(items))
	pendingRefundByItem := make(map[string]int64, len(items))

	for _, tx := range txs {
		switch tx.TxType {
		case "expense":
			if tx.Status == "settled" {
				totalNetPaid += tx.AmountCents
				if tx.ItemID != "" {
					paidByItem[tx.ItemID] += tx.AmountCents
				}
			}
		case "refund":
			if tx.Status == "settled" {
				totalNetPaid -= tx.AmountCents
				if tx.ItemID != "" {
					paidByItem[tx.ItemID] -= tx.AmountCents
				}
			} else if tx.Status == "pending_refund" {
				totalPendingRefund += tx.AmountCents
				if tx.ItemID != "" {
					pendingRefundByItem[tx.ItemID] += tx.AmountCents
				}
			}
		}
	}

	rows := make(map[string]RowBudgetSummary, len(items))
	var totalRemainingReserve int64
	var incompleteCount int

	for _, item := range items {
		rowPaid := paidByItem[item.ID]
		rowPendingRefund := pendingRefundByItem[item.ID]

		expected, incomplete := resolveRowExpected(item)
		var remaining int64
		if expected != nil {
			diff := *expected - rowPaid
			if diff > 0 {
				remaining = diff
			}
		}
		if incomplete {
			incompleteCount++
		}
		totalRemainingReserve += remaining

		rows[item.ID] = RowBudgetSummary{
			ItemID:                item.ID,
			NetPaidCents:          rowPaid,
			PendingRefundCents:    rowPendingRefund,
			ExpectedTotalCents:    expected,
			RemainingReserveCents: remaining,
			EstimateIncomplete:    incomplete,
		}
	}

	projectedFinal := totalNetPaid + totalRemainingReserve

	var availableBalance *int64
	var projectedBalance *int64
	if budgetCapCents != nil {
		avail := *budgetCapCents - totalNetPaid
		projBal := *budgetCapCents - projectedFinal
		availableBalance = &avail
		projectedBalance = &projBal
	}

	return ProjectBudgetSummary{
		BudgetCapCents:           budgetCapCents,
		NetPaidCents:             totalNetPaid,
		PendingRefundCents:       totalPendingRefund,
		AvailableBalanceCents:    availableBalance,
		RemainingReserveCents:    totalRemainingReserve,
		ProjectedFinalSpendCents: projectedFinal,
		ProjectedBalanceCents:    projectedBalance,
		EstimateIncompleteCount:  incompleteCount,
		EstimateIncomplete:       incompleteCount > 0,
		Rows:                     rows,
	}
}

func resolveRowExpected(item ItemBudgetInput) (*int64, bool) {
	zero := int64(0)

	// 取消且无剩余义务时预留归零（已实际支付且未退回的金额仍在账上）
	if item.PlanStatus == "cancelled" {
		return &zero, false
	}
	// 仅预留默认无新增支出
	if item.PlanStatus == "reserved" {
		return &zero, false
	}
	// 暂缓项默认保留预算，显式移出当前计划时归零
	if item.PlanStatus == "paused" && item.ExcludeFromPlan {
		return &zero, false
	}
	// 赠送、利旧、套餐/定制已含默认无新增支出（除非显式填写了额外自付成交额）
	switch item.Source {
	case "gift", "existing":
		return &zero, false
	case "package", "custom":
		if item.ConfirmedTotalCents != nil {
			v := *item.ConfirmedTotalCents
			return &v, false
		}
		return &zero, false
	}

	// 自购（含未填来源的默认自购）：已确认最终含税成交总额优先，其次取行预算
	if item.ConfirmedTotalCents != nil {
		v := *item.ConfirmedTotalCents
		return &v, false
	}
	if item.BudgetCents != nil {
		v := *item.BudgetCents
		return &v, false
	}

	// 未知预算且无报价 -> 估算不完整，不按 0 制造虚假节省
	return nil, true
}

// ParseOptionalInt64 parses a nullable integer stored as string ("" => nil).
func ParseOptionalInt64(raw string) *int64 {
	trimmed := strings.TrimSpace(raw)
	if trimmed == "" {
		return nil
	}
	v, err := strconv.ParseInt(trimmed, 10, 64)
	if err != nil {
		return nil
	}
	return &v
}

// FormatOptionalInt64 formats *int64 to canonical string (nil => "").
func FormatOptionalInt64(v *int64) string {
	if v == nil {
		return ""
	}
	return strconv.FormatInt(*v, 10)
}
