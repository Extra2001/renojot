package finance

import (
	"net/http"

	"github.com/Extra2001/renojot/server/internal/authz"
	"github.com/pocketbase/dbx"
	"github.com/pocketbase/pocketbase/apis"
	"github.com/pocketbase/pocketbase/core"
)

// RegisterRoutes mounts M2/M3 budget, contract, change order, and transaction ledger APIs under /api/renovation/v1.
// All routes strictly require family membership (owner / family_admin); collaborators & guests are denied.
func RegisterRoutes(se *core.ServeEvent) {
	authed := se.Router.Group("/api/renovation/v1")
	authed.Bind(apis.RequireAuth("users"))

	authed.GET("/projects/{id}/budget", handleGetBudget)
	authed.PATCH("/projects/{id}/budget", handleUpdateBudgetCap)

	authed.GET("/projects/{id}/transactions", handleListTransactions)
	authed.POST("/projects/{id}/transactions", handleCreateTransaction)
	authed.PATCH("/projects/{id}/transactions/{txId}", handleUpdateTransaction)
	authed.DELETE("/projects/{id}/transactions/{txId}", handleDeleteTransaction)
	authed.PATCH("/projects/{id}/transactions/{txId}/settle", handleSettleRefund)
	authed.PATCH("/projects/{id}/transactions/{txId}/reverse", handleReverseTransaction)
	authed.GET("/projects/{id}/export/transactions.csv", handleExportTransactionsCSV)

	// M3 合同分期与变更单（仅家庭成员可见）
	authed.GET("/projects/{id}/contracts", handleListContracts)
	authed.POST("/projects/{id}/contracts", handleCreateContract)
	authed.PATCH("/projects/{id}/contracts/{contractId}", handleUpdateContract)
	authed.DELETE("/projects/{id}/contracts/{contractId}", handleDeleteContract)
	authed.POST("/projects/{id}/contracts/{contractId}/void", handleVoidContract)
	authed.POST("/projects/{id}/contracts/{contractId}/changes", handleCreateChange)
	authed.POST("/projects/{id}/contracts/{contractId}/changes/{changeId}/decide", handleDecideChange)
	authed.POST("/projects/{id}/contracts/{contractId}/changes/{changeId}/void", handleVoidChange)
}

// LoadProjectBudgetSummary loads authoritative items, contracts, approved changes, and transactions from DB.
func LoadProjectBudgetSummary(app core.App, projectID string) (ProjectBudgetSummary, error) {
	proj, err := app.FindRecordById("projects", projectID)
	if err != nil {
		return ProjectBudgetSummary{}, err
	}

	var capCents *int64
	if proj.GetBool("budgetCapSet") {
		v := int64(proj.GetInt("budgetCapCents"))
		capCents = &v
	}

	itemRecs, err := app.FindAllRecords("items", dbx.HashExp{"project": projectID})
	if err != nil {
		return ProjectBudgetSummary{}, err
	}
	itemInputs := make([]ItemBudgetInput, 0, len(itemRecs))
	for _, r := range itemRecs {
		itemInputs = append(itemInputs, ItemBudgetInput{
			ID:                  r.Id,
			Name:                r.GetString("name"),
			Category:            r.GetString("category"),
			Source:              r.GetString("source"),
			PlanStatus:          r.GetString("planStatus"),
			ExcludeFromPlan:     r.GetBool("excludeFromPlan"),
			BudgetCents:         ParseOptionalInt64(r.GetString("budgetCentsStr")),
			ConfirmedTotalCents: ParseOptionalInt64(r.GetString("confirmedTotalCentsStr")),
		})
	}

	txRecs, err := app.FindAllRecords("transactions", dbx.HashExp{"project": projectID})
	if err != nil {
		return ProjectBudgetSummary{}, err
	}
	txInputs := make([]TxInput, 0, len(txRecs))
	for _, t := range txRecs {
		txInputs = append(txInputs, TxInput{
			ID:          t.Id,
			ItemID:      t.GetString("item"),
			ContractID:  t.GetString("contract"),
			TxType:      t.GetString("txType"),
			Status:      t.GetString("status"),
			AmountCents: int64(t.GetInt("amountCents")),
		})
	}

	var contractInputs []ContractBudgetInput
	if contractRecs, err := app.FindAllRecords("contracts", dbx.HashExp{"project": projectID}); err == nil {
		approvedDelta := make(map[string]int64)
		if changeRecs, cErr := app.FindAllRecords("changes", dbx.HashExp{"project": projectID, "status": "approved"}); cErr == nil {
			for _, ch := range changeRecs {
				approvedDelta[ch.GetString("contract")] += int64(ch.GetInt("deltaCents"))
			}
		}
		for _, c := range contractRecs {
			contractInputs = append(contractInputs, ContractBudgetInput{
				ID:                           c.Id,
				Title:                        c.GetString("title"),
				Status:                       c.GetString("status"),
				BaseAmountCents:              int64(c.GetInt("baseAmountCents")),
				SoftFurnishingAllowanceCents: int64(c.GetInt("softFurnishingAllowanceCents")),
				ApprovedChangeDeltaCents:     approvedDelta[c.Id],
			})
		}
	}

	return ComputeProjectBudget(capCents, itemInputs, txInputs, contractInputs...), nil
}

func handleGetBudget(e *core.RequestEvent) error {
	projectID := e.Request.PathValue("id")
	if _, err := authz.RequireFamilyMember(e, projectID); err != nil {
		return err
	}
	summary, err := LoadProjectBudgetSummary(e.App, projectID)
	if err != nil {
		return e.InternalServerError("计算项目预算失败", err)
	}
	return e.JSON(http.StatusOK, summary)
}

type updateBudgetCapReq struct {
	BudgetCapCents *int64 `json:"budgetCapCents"`
}

func handleUpdateBudgetCap(e *core.RequestEvent) error {
	projectID := e.Request.PathValue("id")
	if _, err := authz.RequireFamilyMember(e, projectID); err != nil {
		return err
	}
	var req updateBudgetCapReq
	if err := e.BindBody(&req); err != nil {
		return authz.WriteError(e, http.StatusBadRequest, "invalid_body", "请求参数格式不正确", nil)
	}
	if req.BudgetCapCents != nil && *req.BudgetCapCents < 0 {
		return authz.WriteError(e, http.StatusBadRequest, "invalid_budget", "预算上限不能为负数", nil)
	}

	proj, err := e.App.FindRecordById("projects", projectID)
	if err != nil {
		return e.NotFoundError("项目不存在或无权访问", nil)
	}
	if req.BudgetCapCents == nil {
		proj.Set("budgetCapSet", false)
		proj.Set("budgetCapCents", 0)
	} else {
		proj.Set("budgetCapSet", true)
		proj.Set("budgetCapCents", *req.BudgetCapCents)
	}
	if err := e.App.Save(proj); err != nil {
		return e.InternalServerError("更新预算上限失败", err)
	}

	summary, err := LoadProjectBudgetSummary(e.App, projectID)
	if err != nil {
		return e.InternalServerError("重新计算预算失败", err)
	}
	return e.JSON(http.StatusOK, summary)
}
