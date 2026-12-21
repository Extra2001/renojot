package finance

import (
	"bytes"
	"database/sql"
	"encoding/csv"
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

// RegisterRoutes mounts M2 budget & transaction ledger APIs under /api/renovation/v1.
func RegisterRoutes(se *core.ServeEvent) {
	authed := se.Router.Group("/api/renovation/v1")
	authed.Bind(apis.RequireAuth("users"))

	authed.GET("/projects/{id}/budget", handleGetBudget)
	authed.PATCH("/projects/{id}/budget", handleUpdateBudgetCap)

	authed.GET("/projects/{id}/transactions", handleListTransactions)
	authed.POST("/projects/{id}/transactions", handleCreateTransaction)
	authed.PATCH("/projects/{id}/transactions/{txId}/settle", handleSettleRefund)
	authed.GET("/projects/{id}/export/transactions.csv", handleExportTransactionsCSV)
}

// LoadProjectBudgetSummary loads authoritative items & transactions from DB and computes the 6 formulas.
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
			TxType:      t.GetString("txType"),
			Status:      t.GetString("status"),
			AmountCents: int64(t.GetInt("amountCents")),
		})
	}

	return ComputeProjectBudget(capCents, itemInputs, txInputs), nil
}

func handleGetBudget(e *core.RequestEvent) error {
	projectID := e.Request.PathValue("id")
	if _, err := authz.RequireProjectMember(e, projectID); err != nil {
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
	if _, err := authz.RequireProjectMember(e, projectID); err != nil {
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
	if _, err := authz.RequireProjectMember(e, projectID); err != nil {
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

	out := make([]map[string]any, 0, len(recs))
	for _, r := range recs {
		out = append(out, SerializeTransaction(r, itemNames[r.GetString("item")]))
	}
	return e.JSON(http.StatusOK, map[string]any{"items": out})
}

type createTransactionReq struct {
	ItemID                   string `json:"itemId"`
	Category                 string `json:"category"`
	TxType                   string `json:"txType"`       // expense | refund
	PaymentStage             string `json:"paymentStage"` // full | deposit | balance | install | other
	AmountCents              int64  `json:"amountCents"`
	Status                   string `json:"status"`     // settled | pending_refund
	RefundKind               string `json:"refundKind"` // price_drop | rebuy | cancel
	OriginalTransactionID    string `json:"originalTransactionId"`
	AdjustItemConfirmedTotal bool   `json:"adjustItemConfirmedTotal"`
	NewConfirmedTotalCents   *int64 `json:"newConfirmedTotalCents"`
	OccurredAt               string `json:"occurredAt"`
	Note                     string `json:"note"`
	ClientOpID               string `json:"clientOpId"`
}

func handleCreateTransaction(e *core.RequestEvent) error {
	projectID := e.Request.PathValue("id")
	if _, err := authz.RequireProjectMember(e, projectID); err != nil {
		return err
	}

	var req createTransactionReq
	if err := e.BindBody(&req); err != nil {
		return authz.WriteError(e, http.StatusBadRequest, "invalid_body", "请求参数格式不正确", nil)
	}
	if req.AmountCents <= 0 {
		return authz.WriteError(e, http.StatusBadRequest, "invalid_amount", "金额必须大于 0", nil)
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

	// 幂等去重：相同 clientOpId 重复提交绝不重复扣款
	if clientOpID != "" {
		if existing, err := e.App.FindFirstRecordByFilter(
			"transactions",
			"project = {:project} && createdBy = {:user} && clientOpId = {:opId}",
			dbx.Params{"project": projectID, "user": e.Auth.Id, "opId": clientOpID},
		); err == nil && existing != nil {
			itemName := ""
			if iid := existing.GetString("item"); iid != "" {
				if it, err := e.App.FindRecordById("items", iid); err == nil {
					itemName = it.GetString("name")
				}
			}
			return e.JSON(http.StatusOK, SerializeTransaction(existing, itemName))
		}
	}

	var (
		errBadItem         = errors.New("bad_item")
		errBadOriginalTx   = errors.New("bad_original_tx")
		errRefundExceeds   = errors.New("refund_exceeds_original")
		savedTx            *core.Record
		linkedItemName     string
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
				returnedIdempotent = true
				return nil
			}
		}

		itemID := strings.TrimSpace(req.ItemID)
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
			// 校验累计退款不超过原交易实付金额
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
			linkedItemName = rec.GetString("name")
			if category == "" {
				category = rec.GetString("category")
			}
		}

		txCol, err := txApp.FindCollectionByNameOrId("transactions")
		if err != nil {
			return err
		}

		rec := core.NewRecord(txCol)
		rec.Set("project", projectID)
		rec.Set("item", itemID)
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

		// 降价退款且已到账：可同步调低关联物品成交总额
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
	return e.JSON(code, SerializeTransaction(savedTx, linkedItemName))
}

func handleSettleRefund(e *core.RequestEvent) error {
	projectID := e.Request.PathValue("id")
	txID := e.Request.PathValue("txId")
	if _, err := authz.RequireProjectMember(e, projectID); err != nil {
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
	itemName := ""
	if iid := rec.GetString("item"); iid != "" {
		if it, err := e.App.FindRecordById("items", iid); err == nil {
			itemName = it.GetString("name")
		}
	}
	return e.JSON(http.StatusOK, SerializeTransaction(rec, itemName))
}

func handleExportTransactionsCSV(e *core.RequestEvent) error {
	projectID := e.Request.PathValue("id")
	if _, err := authz.RequireProjectMember(e, projectID); err != nil {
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

	itemNames := make(map[string]string)
	if allItems, err := e.App.FindAllRecords("items", dbx.HashExp{"project": projectID}); err == nil {
		for _, it := range allItems {
			itemNames[it.Id] = it.GetString("name")
		}
	}

	var buf bytes.Buffer
	buf.Write([]byte{0xEF, 0xBB, 0xBF}) // UTF-8 BOM
	w := csv.NewWriter(&buf)
	_ = w.Write([]string{"日期", "类型", "付款阶段", "状态", "分类", "关联物品", "金额（元）", "记录人", "备注"})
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
			sanitizeCell(itemNames[r.GetString("item")]),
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

// SerializeTransaction converts a PocketBase transaction record to API JSON DTO.
func SerializeTransaction(r *core.Record, itemName string) map[string]any {
	return map[string]any{
		"id":                    r.Id,
		"projectId":             r.GetString("project"),
		"itemId":                r.GetString("item"),
		"itemName":              itemName,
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
