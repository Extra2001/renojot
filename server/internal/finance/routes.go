package finance

import (
	"bytes"
	"database/sql"
	"encoding/csv"
	"encoding/json"
	"errors"
	"fmt"
	"net/http"
	"strings"
	"time"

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
	authed.PATCH("/projects/{id}/transactions/{txId}/settle", handleSettleRefund)
	authed.GET("/projects/{id}/export/transactions.csv", handleExportTransactionsCSV)

	// M3 合同分期与变更单（仅家庭成员可见）
	authed.GET("/projects/{id}/contracts", handleListContracts)
	authed.POST("/projects/{id}/contracts", handleCreateContract)
	authed.POST("/projects/{id}/contracts/{contractId}/changes", handleCreateChange)
	authed.POST("/projects/{id}/contracts/{contractId}/changes/{changeId}/decide", handleDecideChange)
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

func handleListTransactions(e *core.RequestEvent) error {
	projectID := e.Request.PathValue("id")
	if _, err := authz.RequireFamilyMember(e, projectID); err != nil {
		return err
	}

	filter := "project = {:project}"
	params := dbx.Params{"project": projectID}
	if cat := strings.TrimSpace(e.Request.URL.Query().Get("category")); cat != "" {
		filter += " && category = {:category}"
		params["category"] = cat
	}
	if itemID := strings.TrimSpace(e.Request.URL.Query().Get("itemId")); itemID != "" {
		filter += " && item = {:itemId}"
		params["itemId"] = itemID
	}
	if contractID := strings.TrimSpace(e.Request.URL.Query().Get("contractId")); contractID != "" {
		filter += " && contract = {:contractId}"
		params["contractId"] = contractID
	}
	if txType := strings.TrimSpace(e.Request.URL.Query().Get("txType")); txType != "" {
		filter += " && txType = {:txType}"
		params["txType"] = txType
	}

	recs, err := e.App.FindRecordsByFilter("transactions", filter, "-occurredAt,-created", 500, 0, params)
	if err != nil {
		return e.InternalServerError("读取账本流水失败", err)
	}

	itemNames := make(map[string]string)
	if allItems, err := e.App.FindAllRecords("items", dbx.HashExp{"project": projectID}); err == nil {
		for _, it := range allItems {
			itemNames[it.Id] = it.GetString("name")
		}
	}
	contractTitles := make(map[string]string)
	if allContracts, err := e.App.FindAllRecords("contracts", dbx.HashExp{"project": projectID}); err == nil {
		for _, c := range allContracts {
			contractTitles[c.Id] = c.GetString("title")
		}
	}

	out := make([]map[string]any, 0, len(recs))
	for _, r := range recs {
		name := itemNames[r.GetString("item")]
		if name == "" {
			name = contractTitles[r.GetString("contract")]
		}
		out = append(out, SerializeTransaction(r, name))
	}
	return e.JSON(http.StatusOK, map[string]any{"items": out})
}

type createTransactionReq struct {
	ItemID                   string `json:"itemId"`
	ContractID               string `json:"contractId"`
	Category                 string `json:"category"`
	TxType                   string `json:"txType"`
	PaymentStage             string `json:"paymentStage"`
	AmountCents              int64  `json:"amountCents"`
	Status                   string `json:"status"`
	RefundKind               string `json:"refundKind"`
	OriginalTransactionID    string `json:"originalTransactionId"`
	AdjustItemConfirmedTotal bool   `json:"adjustItemConfirmedTotal"`
	NewConfirmedTotalCents   *int64 `json:"newConfirmedTotalCents"`
	OccurredAt               string `json:"occurredAt"`
	Note                     string `json:"note"`
	ClientOpID               string `json:"clientOpId"`
}

func handleCreateTransaction(e *core.RequestEvent) error {
	projectID := e.Request.PathValue("id")
	if _, err := authz.RequireFamilyMember(e, projectID); err != nil {
		return err
	}

	var req createTransactionReq
	if err := e.BindBody(&req); err != nil {
		return authz.WriteError(e, http.StatusBadRequest, "invalid_body", "请求参数格式不正确", nil)
	}
	if req.AmountCents <= 0 {
		return authz.WriteError(e, http.StatusBadRequest, "invalid_amount", "金额必须大于 0", nil)
	}
	if strings.TrimSpace(req.ItemID) != "" && strings.TrimSpace(req.ContractID) != "" {
		return authz.WriteError(e, http.StatusBadRequest, "ambiguous_target", "每笔付款只能归属一个核算行（物品或合同二选一）", nil)
	}

	txType := strings.TrimSpace(req.TxType)
	if txType == "" {
		txType = "expense"
	}
	if txType != "expense" && txType != "refund" {
		return authz.WriteError(e, http.StatusBadRequest, "invalid_tx_type", "交易类型仅支持支出或退款", nil)
	}

	stage := strings.TrimSpace(req.PaymentStage)
	if stage == "" {
		stage = "full"
	}
	switch stage {
	case "full", "deposit", "balance", "install", "other":
	default:
		return authz.WriteError(e, http.StatusBadRequest, "invalid_stage", "付款类型不正确", nil)
	}

	status := strings.TrimSpace(req.Status)
	if status == "" {
		status = "settled"
	}
	if status != "settled" && status != "pending_refund" {
		return authz.WriteError(e, http.StatusBadRequest, "invalid_status", "交易状态不正确", nil)
	}
	if txType == "expense" && status != "settled" {
		return authz.WriteError(e, http.StatusBadRequest, "invalid_status", "支出记录状态必须为已入账", nil)
	}

	refundKind := strings.TrimSpace(req.RefundKind)
	if txType == "refund" {
		if refundKind == "" {
			refundKind = "price_drop"
		}
		switch refundKind {
		case "price_drop", "rebuy", "cancel":
		default:
			return authz.WriteError(e, http.StatusBadRequest, "invalid_refund_kind", "退款类型仅支持降价、重买或取消", nil)
		}
	} else {
		refundKind = ""
	}

	occurredAt := strings.TrimSpace(req.OccurredAt)
	if occurredAt == "" {
		occurredAt = time.Now().UTC().Format(time.RFC3339)
	}
	clientOpID := strings.TrimSpace(req.ClientOpID)

	if clientOpID != "" {
		if existing, err := e.App.FindFirstRecordByFilter(
			"transactions",
			"project = {:project} && createdBy = {:user} && clientOpId = {:opId}",
			dbx.Params{"project": projectID, "user": e.Auth.Id, "opId": clientOpID},
		); err == nil && existing != nil {
			return e.JSON(http.StatusOK, SerializeTransaction(existing, resolveTxTargetName(e.App, existing)))
		}
	}

	var (
		errBadItem         = errors.New("bad_item")
		errBadContract     = errors.New("bad_contract")
		errBadOriginalTx   = errors.New("bad_original_tx")
		errRefundExceeds   = errors.New("refund_exceeds_original")
		savedTx            *core.Record
		linkedName         string
		returnedIdempotent bool
	)

	err := e.App.RunInTransaction(func(txApp core.App) error {
		if clientOpID != "" {
			if existing, err := txApp.FindFirstRecordByFilter(
				"transactions",
				"project = {:project} && createdBy = {:user} && clientOpId = {:opId}",
				dbx.Params{"project": projectID, "user": e.Auth.Id, "opId": clientOpID},
			); err == nil && existing != nil {
				savedTx = existing
				linkedName = resolveTxTargetName(txApp, existing)
				returnedIdempotent = true
				return nil
			}
		}

		itemID := strings.TrimSpace(req.ItemID)
		contractID := strings.TrimSpace(req.ContractID)
		category := strings.TrimSpace(req.Category)
		var itemRec *core.Record

		if txType == "refund" {
			origID := strings.TrimSpace(req.OriginalTransactionID)
			if origID == "" {
				return errBadOriginalTx
			}
			origTx, err := txApp.FindRecordById("transactions", origID)
			if err != nil || origTx.GetString("project") != projectID || origTx.GetString("txType") != "expense" {
				return errBadOriginalTx
			}
			prevRefunds, err := txApp.FindAllRecords(
				"transactions",
				dbx.HashExp{
					"project":               projectID,
					"txType":                "refund",
					"originalTransactionId": origTx.Id,
				},
			)
			if err != nil {
				return err
			}
			var refundedSum int64
			for _, pr := range prevRefunds {
				refundedSum += int64(pr.GetInt("amountCents"))
			}
			if refundedSum+req.AmountCents > int64(origTx.GetInt("amountCents")) {
				return errRefundExceeds
			}
			if itemID == "" {
				itemID = origTx.GetString("item")
			}
			if contractID == "" {
				contractID = origTx.GetString("contract")
			}
			if category == "" {
				category = origTx.GetString("category")
			}
		}

		if itemID != "" {
			rec, err := txApp.FindRecordById("items", itemID)
			if err != nil || rec.GetString("project") != projectID {
				return errBadItem
			}
			itemRec = rec
			linkedName = rec.GetString("name")
			if category == "" {
				category = rec.GetString("category")
			}
		}
		if contractID != "" {
			cRec, err := txApp.FindRecordById("contracts", contractID)
			if err != nil || cRec.GetString("project") != projectID {
				return errBadContract
			}
			linkedName = cRec.GetString("title")
			if category == "" {
				category = cRec.GetString("category")
			}
		}

		txCol, err := txApp.FindCollectionByNameOrId("transactions")
		if err != nil {
			return err
		}

		rec := core.NewRecord(txCol)
		rec.Set("project", projectID)
		rec.Set("item", itemID)
		rec.Set("contract", contractID)
		rec.Set("createdBy", e.Auth.Id)
		rec.Set("authorName", authz.DisplayNameForUser(e.Auth))
		rec.Set("category", category)
		rec.Set("txType", txType)
		rec.Set("paymentStage", stage)
		rec.Set("amountCents", req.AmountCents)
		rec.Set("status", status)
		rec.Set("refundKind", refundKind)
		rec.Set("originalTransactionId", strings.TrimSpace(req.OriginalTransactionID))
		rec.Set("occurredAt", occurredAt)
		rec.Set("note", strings.TrimSpace(req.Note))
		rec.Set("clientOpId", clientOpID)
		if err := txApp.Save(rec); err != nil {
			return err
		}

		if txType == "refund" && refundKind == "price_drop" && status == "settled" && itemRec != nil {
			if req.NewConfirmedTotalCents != nil && *req.NewConfirmedTotalCents >= 0 {
				itemRec.Set("confirmedTotalCentsStr", FormatOptionalInt64(req.NewConfirmedTotalCents))
				itemRec.Set("revision", itemRec.GetInt("revision")+1)
				if err := txApp.Save(itemRec); err != nil {
					return err
				}
			} else if req.AdjustItemConfirmedTotal {
				cur := ParseOptionalInt64(itemRec.GetString("confirmedTotalCentsStr"))
				if cur != nil {
					next := *cur - req.AmountCents
					if next < 0 {
						next = 0
					}
					itemRec.Set("confirmedTotalCentsStr", FormatOptionalInt64(&next))
					itemRec.Set("revision", itemRec.GetInt("revision")+1)
					if err := txApp.Save(itemRec); err != nil {
						return err
					}
				}
			}
		}

		savedTx = rec
		return nil
	})
	if err != nil {
		switch {
		case errors.Is(err, errBadItem):
			return authz.WriteError(e, http.StatusBadRequest, "invalid_item", "关联物品不存在或不属于当前项目", nil)
		case errors.Is(err, errBadContract):
			return authz.WriteError(e, http.StatusBadRequest, "invalid_contract", "关联合同不存在或不属于当前项目", nil)
		case errors.Is(err, errBadOriginalTx):
			return authz.WriteError(e, http.StatusBadRequest, "invalid_original_tx", "退款必须关联当前项目内的有效支出记录", nil)
		case errors.Is(err, errRefundExceeds):
			return authz.WriteError(e, http.StatusBadRequest, "refund_exceeds_original", "累计退款金额不能超过原付款金额", nil)
		default:
			return e.InternalServerError("保存交易记录失败", err)
		}
	}

	code := http.StatusCreated
	if returnedIdempotent {
		code = http.StatusOK
	}
	return e.JSON(code, SerializeTransaction(savedTx, linkedName))
}

func handleSettleRefund(e *core.RequestEvent) error {
	projectID := e.Request.PathValue("id")
	txID := e.Request.PathValue("txId")
	if _, err := authz.RequireFamilyMember(e, projectID); err != nil {
		return err
	}

	rec, err := e.App.FindRecordById("transactions", txID)
	if err != nil || rec.GetString("project") != projectID {
		return e.NotFoundError("交易记录不存在", nil)
	}
	if rec.GetString("txType") != "refund" {
		return authz.WriteError(e, http.StatusBadRequest, "not_a_refund", "仅退款记录可标记为已到账", nil)
	}
	rec.Set("status", "settled")
	if err := e.App.Save(rec); err != nil {
		return e.InternalServerError("更新退款状态失败", err)
	}
	return e.JSON(http.StatusOK, SerializeTransaction(rec, resolveTxTargetName(e.App, rec)))
}

// ===== 合同与变更单 =====

type installmentItem struct {
	Label       string `json:"label"`
	AmountCents int64  `json:"amountCents"`
	DueStage    string `json:"dueStage"`
}

func handleListContracts(e *core.RequestEvent) error {
	projectID := e.Request.PathValue("id")
	if _, err := authz.RequireFamilyMember(e, projectID); err != nil {
		return err
	}

	contracts, err := e.App.FindRecordsByFilter("contracts", "project = {:project}", "created", 100, 0, dbx.Params{"project": projectID})
	if err != nil {
		return e.InternalServerError("读取合同列表失败", err)
	}
	changes, _ := e.App.FindRecordsByFilter("changes", "project = {:project}", "-created", 500, 0, dbx.Params{"project": projectID})
	changesByContract := make(map[string][]map[string]any)
	for _, ch := range changes {
		cid := ch.GetString("contract")
		changesByContract[cid] = append(changesByContract[cid], serializeChange(ch))
	}

	budget, err := LoadProjectBudgetSummary(e.App, projectID)
	if err != nil {
		return e.InternalServerError("计算合同预算失败", err)
	}

	out := make([]map[string]any, 0, len(contracts))
	for _, c := range contracts {
		out = append(out, serializeContract(c, budget.ContractRows[c.Id], changesByContract[c.Id]))
	}
	return e.JSON(http.StatusOK, map[string]any{
		"items":  out,
		"budget": budget,
	})
}

type createContractReq struct {
	Title                        string            `json:"title"`
	VendorName                   string            `json:"vendorName"`
	Category                     string            `json:"category"`
	BaseAmountCents              int64             `json:"baseAmountCents"`
	SoftFurnishingAllowanceCents int64             `json:"softFurnishingAllowanceCents"`
	Installments                 []installmentItem `json:"installments"`
	Notes                        string            `json:"notes"`
}

func handleCreateContract(e *core.RequestEvent) error {
	projectID := e.Request.PathValue("id")
	if _, err := authz.RequireFamilyMember(e, projectID); err != nil {
		return err
	}

	var req createContractReq
	if err := e.BindBody(&req); err != nil {
		return authz.WriteError(e, http.StatusBadRequest, "invalid_body", "请求参数格式不正确", nil)
	}
	title := strings.TrimSpace(req.Title)
	if title == "" {
		return authz.WriteError(e, http.StatusBadRequest, "invalid_title", "请填写合同名称", nil)
	}
	if req.BaseAmountCents < 0 || req.SoftFurnishingAllowanceCents < 0 {
		return authz.WriteError(e, http.StatusBadRequest, "invalid_amount", "合同金额不能为负数", nil)
	}
	instBytes, _ := json.Marshal(req.Installments)

	col, err := e.App.FindCollectionByNameOrId("contracts")
	if err != nil {
		return e.InternalServerError("读取合同集合失败", err)
	}
	c := core.NewRecord(col)
	c.Set("project", projectID)
	c.Set("createdBy", e.Auth.Id)
	c.Set("title", title)
	c.Set("vendorName", strings.TrimSpace(req.VendorName))
	c.Set("category", strings.TrimSpace(req.Category))
	c.Set("baseAmountCents", req.BaseAmountCents)
	c.Set("softFurnishingAllowanceCents", req.SoftFurnishingAllowanceCents)
	c.Set("installmentsJson", string(instBytes))
	c.Set("status", "active")
	c.Set("notes", strings.TrimSpace(req.Notes))
	if err := e.App.Save(c); err != nil {
		return e.InternalServerError("创建合同失败", err)
	}

	budget, _ := LoadProjectBudgetSummary(e.App, projectID)
	return e.JSON(http.StatusCreated, serializeContract(c, budget.ContractRows[c.Id], nil))
}

type createChangeReq struct {
	Title        string `json:"title"`
	OriginalPlan string `json:"originalPlan"`
	ProposedPlan string `json:"proposedPlan"`
	Reason       string `json:"reason"`
	DeltaCents   int64  `json:"deltaCents"`
	RecordID     string `json:"recordId"`
}

func handleCreateChange(e *core.RequestEvent) error {
	projectID := e.Request.PathValue("id")
	contractID := e.Request.PathValue("contractId")
	if _, err := authz.RequireFamilyMember(e, projectID); err != nil {
		return err
	}

	cRec, err := e.App.FindRecordById("contracts", contractID)
	if err != nil || cRec.GetString("project") != projectID {
		return e.NotFoundError("合同不存在", nil)
	}

	var req createChangeReq
	if err := e.BindBody(&req); err != nil {
		return authz.WriteError(e, http.StatusBadRequest, "invalid_body", "请求参数格式不正确", nil)
	}
	title := strings.TrimSpace(req.Title)
	if title == "" {
		return authz.WriteError(e, http.StatusBadRequest, "invalid_title", "请填写变更事项标题", nil)
	}
	recID := strings.TrimSpace(req.RecordID)
	if recID != "" {
		if r, rErr := e.App.FindRecordById("records", recID); rErr != nil || r.GetString("project") != projectID {
			return authz.WriteError(e, http.StatusBadRequest, "invalid_record", "关联记录不存在或不属于当前项目", nil)
		}
	}

	col, err := e.App.FindCollectionByNameOrId("changes")
	if err != nil {
		return e.InternalServerError("读取变更单集合失败", err)
	}
	ch := core.NewRecord(col)
	ch.Set("project", projectID)
	ch.Set("contract", contractID)
	ch.Set("createdBy", e.Auth.Id)
	ch.Set("title", title)
	ch.Set("originalPlan", strings.TrimSpace(req.OriginalPlan))
	ch.Set("proposedPlan", strings.TrimSpace(req.ProposedPlan))
	ch.Set("reason", strings.TrimSpace(req.Reason))
	ch.Set("deltaCents", req.DeltaCents)
	ch.Set("status", "pending")
	ch.Set("record", recID)
	if err := e.App.Save(ch); err != nil {
		return e.InternalServerError("创建变更单失败", err)
	}
	return e.JSON(http.StatusCreated, serializeChange(ch))
}

type decideChangeReq struct {
	Decision string `json:"decision"` // approved | rejected
}

// handleDecideChange atomically approves or rejects a change order.
// Once approved, the delta is counted into the contract total strictly ONCE.
func handleDecideChange(e *core.RequestEvent) error {
	projectID := e.Request.PathValue("id")
	contractID := e.Request.PathValue("contractId")
	changeID := e.Request.PathValue("changeId")
	if _, err := authz.RequireFamilyMember(e, projectID); err != nil {
		return err
	}

	var req decideChangeReq
	if err := e.BindBody(&req); err != nil {
		return authz.WriteError(e, http.StatusBadRequest, "invalid_body", "请求参数格式不正确", nil)
	}
	if req.Decision != "approved" && req.Decision != "rejected" {
		return authz.WriteError(e, http.StatusBadRequest, "invalid_decision", "审批结论仅支持批准或拒绝", nil)
	}

	var (
		errNotFound = errors.New("not_found")
		errDecided  = errors.New("already_decided")
		updatedRec  *core.Record
	)
	err := e.App.RunInTransaction(func(txApp core.App) error {
		ch, err := txApp.FindRecordById("changes", changeID)
		if err != nil || ch.GetString("project") != projectID || ch.GetString("contract") != contractID {
			return errNotFound
		}
		curStatus := ch.GetString("status")
		if curStatus == req.Decision {
			// 重复点击同一审批结论保持幂等，不重复计入差额
			updatedRec = ch
			return nil
		}
		if curStatus != "pending" {
			return errDecided
		}
		ch.Set("status", req.Decision)
		ch.Set("decidedBy", e.Auth.Id)
		ch.Set("decidedByName", authz.DisplayNameForUser(e.Auth))
		ch.Set("decidedAt", time.Now().UTC())
		if err := txApp.Save(ch); err != nil {
			return err
		}
		updatedRec = ch
		return nil
	})
	if err != nil {
		switch {
		case errors.Is(err, errNotFound):
			return e.NotFoundError("变更单不存在", nil)
		case errors.Is(err, errDecided):
			return authz.WriteError(e, http.StatusConflict, "already_decided", "该变更单已完成审批，请勿重复更改", nil)
		default:
			return e.InternalServerError("审批变更单失败", err)
		}
	}

	budget, _ := LoadProjectBudgetSummary(e.App, projectID)
	res := serializeChange(updatedRec)
	res["budget"] = budget
	return e.JSON(http.StatusOK, res)
}

func handleExportTransactionsCSV(e *core.RequestEvent) error {
	projectID := e.Request.PathValue("id")
	if _, err := authz.RequireFamilyMember(e, projectID); err != nil {
		return err
	}

	recs, err := e.App.FindRecordsByFilter(
		"transactions",
		"project = {:project}",
		"-occurredAt,-created",
		5000,
		0,
		dbx.Params{"project": projectID},
	)
	if err != nil {
		return e.InternalServerError("导出账本失败", err)
	}

	var buf bytes.Buffer
	buf.Write([]byte{0xEF, 0xBB, 0xBF})
	w := csv.NewWriter(&buf)
	_ = w.Write([]string{"日期", "类型", "付款阶段", "状态", "分类", "关联物品或合同", "金额（元）", "记录人", "备注"})
	for _, r := range recs {
		amt := int64(r.GetInt("amountCents"))
		if r.GetString("txType") == "refund" {
			amt = -amt
		}
		_ = w.Write([]string{
			sanitizeCell(r.GetString("occurredAt")),
			txTypeZh(r.GetString("txType")),
			stageZh(r.GetString("paymentStage")),
			statusZh(r.GetString("status")),
			sanitizeCell(r.GetString("category")),
			sanitizeCell(resolveTxTargetName(e.App, r)),
			formatCents(amt),
			sanitizeCell(r.GetString("authorName")),
			sanitizeCell(r.GetString("note")),
		})
	}
	w.Flush()

	e.Response.Header().Set("Content-Type", "text/csv; charset=utf-8")
	e.Response.Header().Set("Content-Disposition", `attachment; filename="renojot-transactions.csv"`)
	_, err = e.Response.Write(buf.Bytes())
	return err
}

func resolveTxTargetName(app core.App, r *core.Record) string {
	if iid := r.GetString("item"); iid != "" {
		if it, err := app.FindRecordById("items", iid); err == nil {
			return it.GetString("name")
		}
	}
	if cid := r.GetString("contract"); cid != "" {
		if c, err := app.FindRecordById("contracts", cid); err == nil {
			return c.GetString("title")
		}
	}
	return ""
}

func serializeContract(c *core.Record, row RowBudgetSummary, changes []map[string]any) map[string]any {
	var installments []installmentItem
	_ = json.Unmarshal([]byte(c.GetString("installmentsJson")), &installments)
	if installments == nil {
		installments = make([]installmentItem, 0)
	}
	if changes == nil {
		changes = make([]map[string]any, 0)
	}
	return map[string]any{
		"id":                           c.Id,
		"projectId":                    c.GetString("project"),
		"title":                        c.GetString("title"),
		"vendorName":                   c.GetString("vendorName"),
		"category":                     c.GetString("category"),
		"baseAmountCents":              c.GetInt("baseAmountCents"),
		"softFurnishingAllowanceCents": c.GetInt("softFurnishingAllowanceCents"),
		"installments":                 installments,
		"status":                       c.GetString("status"),
		"notes":                        c.GetString("notes"),
		"rowBudget":                    row,
		"changes":                      changes,
		"created":                      c.GetString("created"),
	}
}

func serializeChange(ch *core.Record) map[string]any {
	decidedAt := ""
	if !ch.GetDateTime("decidedAt").IsZero() {
		decidedAt = ch.GetDateTime("decidedAt").Time().UTC().Format(time.RFC3339)
	}
	return map[string]any{
		"id":            ch.Id,
		"projectId":     ch.GetString("project"),
		"contractId":    ch.GetString("contract"),
		"title":         ch.GetString("title"),
		"originalPlan":  ch.GetString("originalPlan"),
		"proposedPlan":  ch.GetString("proposedPlan"),
		"reason":        ch.GetString("reason"),
		"deltaCents":    ch.GetInt("deltaCents"),
		"status":        ch.GetString("status"),
		"decidedByName": ch.GetString("decidedByName"),
		"decidedAt":     decidedAt,
		"recordId":      ch.GetString("record"),
		"created":       ch.GetString("created"),
	}
}

// SerializeTransaction converts a PocketBase transaction record to API JSON DTO.
func SerializeTransaction(r *core.Record, targetName string) map[string]any {
	return map[string]any{
		"id":                    r.Id,
		"projectId":             r.GetString("project"),
		"itemId":                r.GetString("item"),
		"contractId":            r.GetString("contract"),
		"itemName":              targetName,
		"createdBy":             r.GetString("createdBy"),
		"authorName":            r.GetString("authorName"),
		"category":              r.GetString("category"),
		"txType":                r.GetString("txType"),
		"paymentStage":          r.GetString("paymentStage"),
		"amountCents":           r.GetInt("amountCents"),
		"status":                r.GetString("status"),
		"refundKind":            r.GetString("refundKind"),
		"originalTransactionId": r.GetString("originalTransactionId"),
		"occurredAt":            r.GetString("occurredAt"),
		"note":                  r.GetString("note"),
		"clientOpId":            r.GetString("clientOpId"),
		"created":               r.GetString("created"),
	}
}

func sanitizeCell(s string) string {
	if s == "" {
		return ""
	}
	switch s[0] {
	case '=', '+', '-', '@', '\t', '\r':
		return "'" + s
	default:
		return s
	}
}

func formatCents(c int64) string {
	sign := ""
	if c < 0 {
		sign = "-"
		c = -c
	}
	return fmt.Sprintf("%s%d.%02d", sign, c/100, c%100)
}

func txTypeZh(t string) string {
	if t == "refund" {
		return "退款"
	}
	return "支出"
}

func stageZh(s string) string {
	switch s {
	case "full":
		return "全款"
	case "deposit":
		return "定金"
	case "milestone":
		return "合同分期"
	case "balance":
		return "尾款"
	case "install":
		return "安装费"
	default:
		return "其他"
	}
}

func statusZh(s string) string {
	if s == "pending_refund" {
		return "待退"
	}
	return "已入账"
}

var _ = sql.ErrNoRows
