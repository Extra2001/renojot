package finance

import (
	"errors"
	"net/http"
	"strings"
	"time"

	"github.com/Extra2001/renojot/server/internal/authz"
	"github.com/pocketbase/dbx"
	"github.com/pocketbase/pocketbase/core"
)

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
	AdjustItemConfirmedTotal *bool  `json:"adjustItemConfirmedTotal"`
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
	if req.NewConfirmedTotalCents != nil && *req.NewConfirmedTotalCents < 0 {
		return authz.WriteError(e, http.StatusBadRequest, "invalid_total", "成交价不能为负数", nil)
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
	case "full", "deposit", "milestone", "balance", "install", "other":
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
		errContractVoided  = errors.New("contract_cancelled")
		errBadOriginalTx   = errors.New("bad_original_tx")
		errOriginalRev     = errors.New("original_reversed")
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
			if origTx.GetString("status") == "reversed" {
				return errOriginalRev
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
				if pr.GetString("status") == "reversed" {
					continue
				}
				refundedSum += int64(pr.GetInt("amountCents"))
			}
			if refundedSum+req.AmountCents > int64(origTx.GetInt("amountCents")) {
				return errRefundExceeds
			}
			if (itemID != "" && itemID != origTx.GetString("item")) || (contractID != "" && contractID != origTx.GetString("contract")) {
				return errBadOriginalTx
			}
			itemID, contractID = origTx.GetString("item"), origTx.GetString("contract")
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
			if txType == "expense" && cRec.GetString("status") == "cancelled" {
				return errContractVoided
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
		if refundKind == "price_drop" {
			rec.Set("keepItemPrice", req.AdjustItemConfirmedTotal != nil && !*req.AdjustItemConfirmedTotal)
			rec.Set("refundTotalCentsStr", FormatOptionalInt64(req.NewConfirmedTotalCents))
		}
		rec.Set("originalTransactionId", strings.TrimSpace(req.OriginalTransactionID))
		rec.Set("occurredAt", occurredAt)
		rec.Set("note", strings.TrimSpace(req.Note))
		rec.Set("clientOpId", clientOpID)
		if err := txApp.Save(rec); err != nil {
			return err
		}

		if status == "settled" {
			if err := applyPriceDrop(txApp, rec, itemRec); err != nil {
				return err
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
		case errors.Is(err, errContractVoided):
			return authz.WriteError(e, http.StatusConflict, "contract_cancelled", "合同已作废，不能再记付款", nil)
		case errors.Is(err, errBadOriginalTx):
			return authz.WriteError(e, http.StatusBadRequest, "invalid_original_tx", "退款必须关联当前项目内的有效支出记录", nil)
		case errors.Is(err, errOriginalRev):
			return authz.WriteError(e, http.StatusBadRequest, "original_reversed", "原付款已冲正，不能发起退款", nil)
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

func applyPriceDrop(app core.App, refund, item *core.Record) error {
	if refund.GetString("refundKind") != "price_drop" || item == nil {
		return nil
	}
	total := ParseOptionalInt64(refund.GetString("refundTotalCentsStr"))
	if total == nil {
		if refund.GetBool("keepItemPrice") {
			return nil
		}
		total = ParseOptionalInt64(item.GetString("confirmedTotalCentsStr"))
		if total == nil {
			return nil
		}
		*total = max(0, *total-int64(refund.GetInt("amountCents")))
	}
	beforeRaw := item.GetString("confirmedTotalCentsStr")
	afterRaw := FormatOptionalInt64(total)
	refund.Set("itemPriceBeforeCentsStr", beforeRaw)
	refund.Set("itemPriceAfterCentsStr", afterRaw)
	if err := app.Save(refund); err != nil {
		return err
	}
	item.Set("confirmedTotalCentsStr", afterRaw)
	item.Set("revision", item.GetInt("revision")+1)
	return app.Save(item)
}

func handleSettleRefund(e *core.RequestEvent) error {
	projectID, txID := e.Request.PathValue("id"), e.Request.PathValue("txId")
	if _, err := authz.RequireFamilyMember(e, projectID); err != nil {
		return err
	}
	var rec *core.Record
	err := e.App.RunInTransaction(func(app core.App) error {
		var err error
		rec, err = app.FindRecordById("transactions", txID)
		if err != nil || rec.GetString("project") != projectID {
			return e.NotFoundError("交易记录不存在", nil)
		}
		if rec.GetString("txType") != "refund" {
			return e.BadRequestError("仅退款记录可标记为已到账", nil)
		}
		if rec.GetString("status") == "settled" {
			return nil
		}
		if rec.GetString("status") == "reversed" {
			return e.BadRequestError("已冲正的退款不能标记为已到账", nil)
		}
		if id := rec.GetString("item"); id != "" && rec.GetString("refundKind") == "price_drop" {
			item, err := app.FindRecordById("items", id)
			if err != nil || item.GetString("project") != projectID {
				return e.NotFoundError("关联物品不存在", nil)
			}
			if err := applyPriceDrop(app, rec, item); err != nil {
				return err
			}
		}
		rec.Set("status", "settled")
		return app.Save(rec)
	})
	if err != nil {
		return err
	}
	return e.JSON(http.StatusOK, SerializeTransaction(rec, resolveTxTargetName(e.App, rec)))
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
		"reversedBy":            r.GetString("reversedBy"),
		"reversedByName":        r.GetString("reversedByName"),
		"reversedAt":            formatDateTimeField(r, "reversedAt"),
		"reverseReason":         r.GetString("reverseReason"),
		"keepItemPrice":         r.GetBool("keepItemPrice"),
		"itemPriceBeforeCents":  ParseOptionalInt64(r.GetString("itemPriceBeforeCentsStr")),
		"itemPriceAfterCents":   ParseOptionalInt64(r.GetString("itemPriceAfterCentsStr")),
		"created":               r.GetString("created"),
	}
}
