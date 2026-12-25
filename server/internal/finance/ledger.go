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

// ContractBudgetInput captures a single renovation/demolition contract and its approved change deltas.
type ContractBudgetInput struct {
	ID                           string
	Title                        string
	Status                       string // active, completed, cancelled
	BaseAmountCents              int64
	SoftFurnishingAllowanceCents int64
	ApprovedChangeDeltaCents     int64
}

// TxInput captures a single ledger transaction in integer cents.
type TxInput struct {
	ID          string
	ItemID      string // empty if not linked to an item
	ContractID  string // empty if not linked to a contract
	TxType      string // expense, refund
	Status      string // settled, pending_refund, reversed
	AmountCents int64
}

// RowBudgetSummary represents per-item or per-contract budget calculation in integer cents.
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
	ContractRows             map[string]RowBudgetSummary `json:"contractRows"`
}

// ComputeProjectBudget computes all 6 canonical formulas across self-buy items AND contracts in integer cents.
//
// Formulas (docs/03-money.md):
//   - 已付净额 = 有效支出之和 - 已到账退款之和（待退仅提示）
//   - 可用余额 = 预算上限 - 已付净额
//   - 每行预计总额：自购优先取成交总额，其次行预算；合同取基础价 + 已批准变更增减额（软装额度内不重复计费）
//   - 每行尚需预留 = max(0, 预计总额 - 该行已付净额)
//   - 预计最终支出 = 已付净额 + 全部尚需预留
//   - 预计结余 = 预算上限 - 预计最终支出（负数表示超支，不截成零）
func ComputeProjectBudget(budgetCapCents *int64, items []ItemBudgetInput, txs []TxInput, contracts ...ContractBudgetInput) ProjectBudgetSummary {
	var totalNetPaid int64
	var totalPendingRefund int64
	paidByItem := make(map[string]int64, len(items))
	pendingRefundByItem := make(map[string]int64, len(items))
	paidByContract := make(map[string]int64, len(contracts))
	pendingRefundByContract := make(map[string]int64, len(contracts))

	for _, tx := range txs {
		switch tx.TxType {
		case "expense":
			if tx.Status == "settled" {
				totalNetPaid += tx.AmountCents
				if tx.ItemID != "" {
					paidByItem[tx.ItemID] += tx.AmountCents
				}
				if tx.ContractID != "" {
					paidByContract[tx.ContractID] += tx.AmountCents
				}
			}
		case "refund":
			if tx.Status == "settled" {
				totalNetPaid -= tx.AmountCents
				if tx.ItemID != "" {
					paidByItem[tx.ItemID] -= tx.AmountCents
				}
				if tx.ContractID != "" {
					paidByContract[tx.ContractID] -= tx.AmountCents
				}
			} else if tx.Status == "pending_refund" {
				totalPendingRefund += tx.AmountCents
				if tx.ItemID != "" {
					pendingRefundByItem[tx.ItemID] += tx.AmountCents
				}
				if tx.ContractID != "" {
					pendingRefundByContract[tx.ContractID] += tx.AmountCents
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

	// 合同核算行：基础价 + 已批准变更单增减额（每笔变更仅计入一次，软装额度已含在基础价中不重复计费）
	contractRows := make(map[string]RowBudgetSummary, len(contracts))
	for _, c := range contracts {
		cPaid := paidByContract[c.ID]
		cPendingRefund := pendingRefundByContract[c.ID]

		var expected int64
		if c.Status != "cancelled" {
			expected = c.BaseAmountCents + c.ApprovedChangeDeltaCents
			if expected < 0 {
				expected = 0
			}
		}
		var remaining int64
		if diff := expected - cPaid; diff > 0 {
			remaining = diff
		}
		totalRemainingReserve += remaining

		expCopy := expected
		contractRows[c.ID] = RowBudgetSummary{
			ItemID:                c.ID,
			NetPaidCents:          cPaid,
			PendingRefundCents:    cPendingRefund,
			ExpectedTotalCents:    &expCopy,
			RemainingReserveCents: remaining,
			EstimateIncomplete:    false,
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
		ContractRows:             contractRows,
	}
}

func resolveRowExpected(item ItemBudgetInput) (*int64, bool) {
	zero := int64(0)

	if item.PlanStatus == "cancelled" {
		return &zero, false
	}
	if item.PlanStatus == "reserved" {
		return &zero, false
	}
	if item.PlanStatus == "paused" && item.ExcludeFromPlan {
		return &zero, false
	}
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

	if item.ConfirmedTotalCents != nil {
		v := *item.ConfirmedTotalCents
		return &v, false
	}
	if item.BudgetCents != nil {
		v := *item.BudgetCents
		return &v, false
	}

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
