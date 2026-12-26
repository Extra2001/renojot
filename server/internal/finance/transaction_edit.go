package finance

import (
	"errors"
	"fmt"
	"net/http"
	"strings"
	"unicode/utf8"

	"github.com/Extra2001/renojot/server/internal/authz"
	"github.com/Extra2001/renojot/server/internal/ops"
	"github.com/pocketbase/dbx"
	"github.com/pocketbase/pocketbase/core"
)

type updateTransactionReq struct {
	ItemID                   *string `json:"itemId"`
	ContractID               *string `json:"contractId"`
	Category                 *string `json:"category"`
	TxType                   *string `json:"txType"`
	PaymentStage             *string `json:"paymentStage"`
	AmountCents              *int64  `json:"amountCents"`
	Status                   *string `json:"status"`
	RefundKind               *string `json:"refundKind"`
	OriginalTransactionID    *string `json:"originalTransactionId"`
	AdjustItemConfirmedTotal *bool   `json:"adjustItemConfirmedTotal"`
	NewConfirmedTotalCents   *int64  `json:"newConfirmedTotalCents"`
	OccurredAt               *string `json:"occurredAt"`
	Note                     *string `json:"note"`
}

type txEditError struct {
	status  int
	code    string
	message string
}

func (e *txEditError) Error() string { return e.message }

func txEditErr(status int, code, message string) error {
	return &txEditError{status: status, code: code, message: message}
}

type txEditSnapshot struct {
	txType          string
	status          string
	refundKind      string
	itemID          string
	contractID      string
	category        string
	paymentStage    string
	amountCents     int64
	originalID      string
	occurredAt      string
	note            string
	keepItemPrice   bool
	refundTotalStr  string
	itemPriceBefore string
	itemPriceAfter  string
}

func snapshotTransaction(r *core.Record) txEditSnapshot {
	return txEditSnapshot{
		txType:          r.GetString("txType"),
		status:          r.GetString("status"),
		refundKind:      r.GetString("refundKind"),
		itemID:          r.GetString("item"),
		contractID:      r.GetString("contract"),
		category:        r.GetString("category"),
		paymentStage:    r.GetString("paymentStage"),
		amountCents:     int64(r.GetInt("amountCents")),
		originalID:      r.GetString("originalTransactionId"),
		occurredAt:      r.GetString("occurredAt"),
		note:            r.GetString("note"),
		keepItemPrice:   r.GetBool("keepItemPrice"),
		refundTotalStr:  r.GetString("refundTotalCentsStr"),
		itemPriceBefore: r.GetString("itemPriceBeforeCentsStr"),
		itemPriceAfter:  r.GetString("itemPriceAfterCentsStr"),
	}
}

func liveRefundSum(app core.App, projectID, originalID, excludeID string) (int64, int, error) {
	if originalID == "" {
		return 0, 0, nil
	}
	refunds, err := app.FindAllRecords("transactions", dbx.HashExp{
		"project":               projectID,
		"txType":                "refund",
		"originalTransactionId": originalID,
	})
	if err != nil {
		return 0, 0, err
	}
	var sum int64
	count := 0
	for _, rf := range refunds {
		if rf.Id == excludeID || rf.GetString("status") == "reversed" {
			continue
		}
		sum += int64(rf.GetInt("amountCents"))
		count++
	}
	return sum, count, nil
}

func countRefunds(app core.App, projectID, originalID string) (int, error) {
	if originalID == "" {
		return 0, nil
	}
	refunds, err := app.FindAllRecords("transactions", dbx.HashExp{
		"project":               projectID,
		"txType":                "refund",
		"originalTransactionId": originalID,
	})
	if err != nil {
		return 0, err
	}
	return len(refunds), nil
}

func handleUpdateTransaction(e *core.RequestEvent) error {
	projectID, txID := e.Request.PathValue("id"), e.Request.PathValue("txId")
	if _, err := authz.RequireFamilyMember(e, projectID); err != nil {
		return err
	}
	var req updateTransactionReq
	if err := e.BindBody(&req); err != nil {
		return authz.WriteError(e, http.StatusBadRequest, "invalid_body", "请求参数格式不正确", nil)
	}

	var (
		rec         *core.Record
		auditDetail string
	)
	err := e.App.RunInTransaction(func(txApp core.App) error {
		r, err := txApp.FindRecordById("transactions", txID)
		if err != nil || r.GetString("project") != projectID {
			return txEditErr(http.StatusNotFound, "not_found", "交易记录不存在")
		}
		old := snapshotTransaction(r)
		oldTargetName := resolveTxTargetName(txApp, r)

		txType := old.txType
		if req.TxType != nil {
			if v := strings.TrimSpace(*req.TxType); v != "" {
				txType = v
			}
		}
		if txType != "expense" && txType != "refund" {
			return txEditErr(http.StatusBadRequest, "invalid_tx_type", "交易类型仅支持支出或退款")
		}

		amount := old.amountCents
		if req.AmountCents != nil {
			amount = *req.AmountCents
		}
		if amount <= 0 {
			return txEditErr(http.StatusBadRequest, "invalid_amount", "金额必须大于 0")
		}
		if req.NewConfirmedTotalCents != nil && *req.NewConfirmedTotalCents < 0 {
			return txEditErr(http.StatusBadRequest, "invalid_total", "成交价不能为负数")
		}

		stage := old.paymentStage
		if req.PaymentStage != nil {
			if v := strings.TrimSpace(*req.PaymentStage); v != "" {
				stage = v
			}
		}
		if stage == "" {
			stage = "full"
		}
		switch stage {
		case "full", "deposit", "milestone", "balance", "install", "other":
		default:
			return txEditErr(http.StatusBadRequest, "invalid_stage", "付款类型不正确")
		}

		status := old.status
		if req.Status != nil {
			if v := strings.TrimSpace(*req.Status); v != "" {
				status = v
			}
		}
		if old.status == "reversed" {
			if status != "reversed" {
				return txEditErr(http.StatusBadRequest, "reversed_status", "已冲正流水不能恢复为有效状态")
			}
		} else {
			if status == "reversed" {
				return txEditErr(http.StatusBadRequest, "reversed_status", "请使用冲正操作作废流水")
			}
			if status == "" {
				status = "settled"
			}
			if txType == "expense" && status != "settled" {
				if req.Status == nil && status == "pending_refund" {
					status = "settled"
				} else {
					return txEditErr(http.StatusBadRequest, "invalid_status", "支出记录状态必须为已入账")
				}
			}
			if txType == "refund" && status != "settled" && status != "pending_refund" {
				return txEditErr(http.StatusBadRequest, "invalid_status", "交易状态不正确")
			}
		}

		refundKind := old.refundKind
		if req.RefundKind != nil {
			refundKind = strings.TrimSpace(*req.RefundKind)
		}
		if txType == "refund" {
			if refundKind == "" {
				refundKind = "price_drop"
			}
			switch refundKind {
			case "price_drop", "rebuy", "cancel":
			default:
				return txEditErr(http.StatusBadRequest, "invalid_refund_kind", "退款类型仅支持降价、重买或取消")
			}
		} else {
			refundKind = ""
		}

		itemID := old.itemID
		if req.ItemID != nil {
			itemID = strings.TrimSpace(*req.ItemID)
		}
		contractID := old.contractID
		if req.ContractID != nil {
			contractID = strings.TrimSpace(*req.ContractID)
		}
		if itemID != "" && contractID != "" {
			return txEditErr(http.StatusBadRequest, "ambiguous_target", "每笔付款只能归属一个核算行（物品或合同二选一）")
		}

		category := old.category
		if req.Category != nil {
			category = strings.TrimSpace(*req.Category)
		}
		if utf8.RuneCountInString(category) > 64 {
			return txEditErr(http.StatusBadRequest, "invalid_category", "分类不能超过 64 字")
		}

		origID := old.originalID
		if req.OriginalTransactionID != nil {
			origID = strings.TrimSpace(*req.OriginalTransactionID)
		}

		occurredAt := old.occurredAt
		if req.OccurredAt != nil {
			v := strings.TrimSpace(*req.OccurredAt)
			if v == "" {
				return txEditErr(http.StatusBadRequest, "invalid_occurred_at", "交易时间不能为空")
			}
			occurredAt = v
		}
		if strings.TrimSpace(occurredAt) == "" {
			return txEditErr(http.StatusBadRequest, "invalid_occurred_at", "交易时间不能为空")
		}

		note := old.note
		if req.Note != nil {
			note = strings.TrimSpace(*req.Note)
		}
		if utf8.RuneCountInString(note) > 1000 {
			return txEditErr(http.StatusBadRequest, "invalid_note", "备注不能超过 1000 字")
		}

		if txType == "refund" {
			if origID == "" || origID == r.Id {
				return txEditErr(http.StatusBadRequest, "invalid_original_tx", "退款必须关联当前项目内的有效支出记录")
			}
			origTx, err := txApp.FindRecordById("transactions", origID)
			if err != nil || origTx.GetString("project") != projectID || origTx.GetString("txType") != "expense" {
				return txEditErr(http.StatusBadRequest, "invalid_original_tx", "退款必须关联当前项目内的有效支出记录")
			}
			if status != "reversed" && origTx.GetString("status") == "reversed" {
				return txEditErr(http.StatusBadRequest, "original_reversed", "原付款已冲正，不能发起退款")
			}
			origChanged := old.txType != "refund" || old.originalID != origID
			if origChanged {
				if req.ItemID == nil {
					itemID = origTx.GetString("item")
				}
				if req.ContractID == nil {
					contractID = origTx.GetString("contract")
				}
			}
			if (itemID != "" && itemID != origTx.GetString("item")) || (contractID != "" && contractID != origTx.GetString("contract")) {
				return txEditErr(http.StatusBadRequest, "invalid_original_tx", "退款必须关联当前项目内的有效支出记录")
			}
			if refs, err := countRefunds(txApp, projectID, r.Id); err != nil {
				return err
			} else if refs > 0 {
				return txEditErr(http.StatusConflict, "transaction_has_refunds", "该支出已有退款记录，请先处理退款")
			}
			itemID, contractID = origTx.GetString("item"), origTx.GetString("contract")
			if category == "" {
				category = origTx.GetString("category")
			}
			if status != "reversed" {
				refunded, _, err := liveRefundSum(txApp, projectID, origID, r.Id)
				if err != nil {
					return err
				}
				if refunded+amount > int64(origTx.GetInt("amountCents")) {
					return txEditErr(http.StatusBadRequest, "refund_exceeds_original", "累计退款金额不能超过原付款金额")
				}
			}
		} else {
			origID = ""
			refunded, liveRefs, err := liveRefundSum(txApp, projectID, r.Id, "")
			if err != nil {
				return err
			}
			targetChanged := itemID != old.itemID || contractID != old.contractID
			if old.txType != "expense" || targetChanged {
				if refs, err := countRefunds(txApp, projectID, r.Id); err != nil {
					return err
				} else if refs > 0 {
					return txEditErr(http.StatusConflict, "transaction_has_refunds", "该支出已有退款记录，请先处理退款")
				}
			}
			if liveRefs > 0 && amount < refunded {
				return txEditErr(
					http.StatusBadRequest,
					"expense_below_refunds",
					fmt.Sprintf("原付款金额不能低于已退款合计 %s 元", formatCents(refunded)),
				)
			}
			if itemID != "" {
				ir, err := txApp.FindRecordById("items", itemID)
				if err != nil || ir.GetString("project") != projectID {
					return txEditErr(http.StatusBadRequest, "invalid_item", "关联物品不存在或不属于当前项目")
				}
				if category == "" {
					category = ir.GetString("category")
				}
			}
			if contractID != "" {
				cr, err := txApp.FindRecordById("contracts", contractID)
				if err != nil || cr.GetString("project") != projectID {
					return txEditErr(http.StatusBadRequest, "invalid_contract", "关联合同不存在或不属于当前项目")
				}
				if cr.GetString("status") == "cancelled" && !(old.txType == "expense" && old.contractID == contractID) {
					return txEditErr(http.StatusConflict, "contract_cancelled", "合同已作废，不能再记付款")
				}
				if category == "" {
					category = cr.GetString("category")
				}
			}
		}

		keepItemPrice := old.keepItemPrice
		refundTotal := old.refundTotalStr
		if txType == "refund" && refundKind == "price_drop" {
			if req.AdjustItemConfirmedTotal != nil {
				keepItemPrice = !*req.AdjustItemConfirmedTotal
			}
			if req.NewConfirmedTotalCents != nil {
				refundTotal = FormatOptionalInt64(req.NewConfirmedTotalCents)
			}
		} else {
			keepItemPrice = false
			refundTotal = ""
		}

		oldPriceDropSettled := old.txType == "refund" && old.refundKind == "price_drop" && old.status == "settled"
		newPriceDropSettled := txType == "refund" && refundKind == "price_drop" && status == "settled"
		priceChanged := old.txType != txType ||
			old.refundKind != refundKind ||
			old.status != status ||
			old.itemID != itemID ||
			old.amountCents != amount ||
			old.keepItemPrice != keepItemPrice ||
			old.refundTotalStr != refundTotal
		oldApplied := oldPriceDropSettled && old.itemID != "" && old.itemPriceAfter != ""
		shouldApplyNew := newPriceDropSettled && itemID != "" && (priceChanged || !oldPriceDropSettled)

		if oldApplied && priceChanged {
			restored, err := restorePriceDropIfUnchanged(txApp, r)
			if err != nil {
				return err
			}
			if !restored {
				return txEditErr(http.StatusConflict, "price_changed", "物品成交价已变更，无法自动调整该退款，请先核对物品价格")
			}
		}

		var newItem *core.Record
		if shouldApplyNew {
			it, err := txApp.FindRecordById("items", itemID)
			if err != nil || it.GetString("project") != projectID {
				return txEditErr(http.StatusBadRequest, "invalid_item", "关联物品不存在或不属于当前项目")
			}
			newItem = it
		}

		r.Set("item", itemID)
		r.Set("contract", contractID)
		r.Set("category", category)
		r.Set("txType", txType)
		r.Set("paymentStage", stage)
		r.Set("amountCents", amount)
		r.Set("status", status)
		r.Set("refundKind", refundKind)
		r.Set("keepItemPrice", keepItemPrice)
		r.Set("refundTotalCentsStr", refundTotal)
		r.Set("originalTransactionId", origID)
		r.Set("occurredAt", occurredAt)
		r.Set("note", note)
		if priceChanged || !newPriceDropSettled {
			r.Set("itemPriceBeforeCentsStr", "")
			r.Set("itemPriceAfterCentsStr", "")
		}
		if err := txApp.Save(r); err != nil {
			return err
		}
		if shouldApplyNew {
			if err := applyPriceDrop(txApp, r, newItem); err != nil {
				return err
			}
		}

		newTargetName := resolveTxTargetName(txApp, r)
		auditDetail = describeTransactionEdit(old, oldTargetName, r, newTargetName)
		rec = r
		return nil
	})
	if err != nil {
		var ve *txEditError
		if errors.As(err, &ve) {
			return authz.WriteError(e, ve.status, ve.code, ve.message, nil)
		}
		return e.InternalServerError("修改交易记录失败", err)
	}

	if auditDetail != "" && rec != nil {
		ops.WriteAuditLog(e.App, projectID, e.Auth.Id, authz.DisplayNameForUser(e.Auth), "update_transaction", "transaction", rec.Id, auditDetail)
	}
	return e.JSON(http.StatusOK, SerializeTransaction(rec, resolveTxTargetName(e.App, rec)))
}

func describeTransactionEdit(old txEditSnapshot, oldTarget string, rec *core.Record, newTarget string) string {
	parts := make([]string, 0, 8)
	newAmount := int64(rec.GetInt("amountCents"))
	if old.amountCents != newAmount {
		parts = append(parts, fmt.Sprintf("金额 %s → %s 元", formatCents(old.amountCents), formatCents(newAmount)))
	}
	newType := rec.GetString("txType")
	if old.txType != newType {
		parts = append(parts, fmt.Sprintf("类型 %s → %s", txTypeZh(old.txType), txTypeZh(newType)))
	}
	newStatus := rec.GetString("status")
	if old.status != newStatus {
		parts = append(parts, fmt.Sprintf("状态 %s → %s", statusZh(old.status), statusZh(newStatus)))
	}
	newStage := rec.GetString("paymentStage")
	if newType == "expense" && (old.txType != newType || old.paymentStage != newStage) {
		parts = append(parts, "付款类型已修改")
	}
	newRefundKind := rec.GetString("refundKind")
	if newType == "refund" && (old.txType != newType || old.refundKind != newRefundKind) {
		parts = append(parts, "退款原因已修改")
	}
	if old.category != rec.GetString("category") {
		parts = append(parts, "分类已修改")
	}
	if old.itemID != rec.GetString("item") || old.contractID != rec.GetString("contract") {
		from, to := strings.TrimSpace(oldTarget), strings.TrimSpace(newTarget)
		if from == "" {
			from = "未关联"
		}
		if to == "" {
			to = "未关联"
		}
		parts = append(parts, fmt.Sprintf("归属 %s → %s", from, to))
	}
	if old.originalID != rec.GetString("originalTransactionId") {
		parts = append(parts, "原付款已修改")
	}
	if old.keepItemPrice != rec.GetBool("keepItemPrice") || old.refundTotalStr != rec.GetString("refundTotalCentsStr") {
		parts = append(parts, "成交价处理已修改")
	}
	if old.occurredAt != rec.GetString("occurredAt") {
		parts = append(parts, "日期已修改")
	}
	if old.note != rec.GetString("note") {
		parts = append(parts, "备注已修改")
	}
	detail := strings.Join(parts, "；")
	if utf8.RuneCountInString(detail) > 500 {
		r := []rune(detail)
		detail = string(r[:500])
	}
	return detail
}

func handleDeleteTransaction(e *core.RequestEvent) error {
	projectID, txID := e.Request.PathValue("id"), e.Request.PathValue("txId")
	if _, err := authz.RequireFamilyMember(e, projectID); err != nil {
		return err
	}

	var deleted *core.Record
	err := e.App.RunInTransaction(func(txApp core.App) error {
		r, err := txApp.FindRecordById("transactions", txID)
		if err != nil || r.GetString("project") != projectID {
			return txEditErr(http.StatusNotFound, "not_found", "交易记录不存在")
		}
		if r.GetString("txType") == "expense" {
			refs, err := countRefunds(txApp, projectID, txID)
			if err != nil {
				return err
			}
			if refs > 0 {
				return txEditErr(http.StatusConflict, "transaction_has_refunds", "该支出已有退款记录，请先删除退款")
			}
		} else if r.GetString("status") == "settled" {
			if err := restorePriceDrop(txApp, r); err != nil {
				return err
			}
		}
		if err := txApp.Delete(r); err != nil {
			return err
		}
		deleted = r
		return nil
	})
	if err != nil {
		var ve *txEditError
		if errors.As(err, &ve) {
			return authz.WriteError(e, ve.status, ve.code, ve.message, nil)
		}
		return e.InternalServerError("删除交易记录失败", err)
	}

	detail := fmt.Sprintf("删除%s %s 元", txTypeZh(deleted.GetString("txType")), formatCents(int64(deleted.GetInt("amountCents"))))
	if note := strings.TrimSpace(deleted.GetString("note")); note != "" {
		detail += "：" + note
	}
	if utf8.RuneCountInString(detail) > 500 {
		detail = string([]rune(detail)[:500])
	}
	ops.WriteAuditLog(e.App, projectID, e.Auth.Id, authz.DisplayNameForUser(e.Auth), "delete_transaction", "transaction", txID, detail)
	return e.JSON(http.StatusOK, map[string]any{"deletedId": txID})
}
