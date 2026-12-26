package finance

import (
	"errors"
	"fmt"
	"net/http"
	"strings"
	"time"
	"unicode/utf8"

	"github.com/Extra2001/renojot/server/internal/authz"
	"github.com/Extra2001/renojot/server/internal/ops"
	"github.com/pocketbase/dbx"
	"github.com/pocketbase/pocketbase/core"
)

type voidRequest struct {
	Reason string `json:"reason"`
}

func parseVoidReason(e *core.RequestEvent) (string, error) {
	var req voidRequest
	if err := e.BindBody(&req); err != nil {
		return "", authz.WriteError(e, http.StatusBadRequest, "invalid_body", "请求参数格式不正确", nil)
	}
	reason := strings.TrimSpace(req.Reason)
	if utf8.RuneCountInString(reason) > 200 {
		return "", authz.WriteError(e, http.StatusBadRequest, "invalid_reason", "原因不能超过 200 字", nil)
	}
	return reason, nil
}

func handleReverseTransaction(e *core.RequestEvent) error {
	projectID, txID := e.Request.PathValue("id"), e.Request.PathValue("txId")
	if _, err := authz.RequireFamilyMember(e, projectID); err != nil {
		return err
	}
	reason, err := parseVoidReason(e)
	if err != nil {
		return err
	}

	var (
		errNotFound = errors.New("not_found")
		errHasRefs  = errors.New("has_refunds")
		rec         *core.Record
		changed     bool
	)
	err = e.App.RunInTransaction(func(txApp core.App) error {
		r, err := txApp.FindRecordById("transactions", txID)
		if err != nil || r.GetString("project") != projectID {
			return errNotFound
		}
		if r.GetString("status") == "reversed" {
			rec = r
			return nil
		}
		if r.GetString("txType") == "expense" {
			refunds, err := txApp.FindAllRecords("transactions", dbx.HashExp{
				"project":               projectID,
				"txType":                "refund",
				"originalTransactionId": txID,
			})
			if err != nil {
				return err
			}
			for _, rf := range refunds {
				if rf.GetString("status") != "reversed" {
					return errHasRefs
				}
			}
		} else if r.GetString("status") == "settled" {
			if err := restorePriceDrop(txApp, r); err != nil {
				return err
			}
		}
		r.Set("status", "reversed")
		r.Set("reversedBy", e.Auth.Id)
		r.Set("reversedByName", authz.DisplayNameForUser(e.Auth))
		r.Set("reversedAt", time.Now().UTC())
		r.Set("reverseReason", reason)
		if err := txApp.Save(r); err != nil {
			return err
		}
		rec = r
		changed = true
		return nil
	})
	if err != nil {
		switch {
		case errors.Is(err, errNotFound):
			return e.NotFoundError("交易记录不存在", nil)
		case errors.Is(err, errHasRefs):
			return authz.WriteError(e, http.StatusConflict, "transaction_has_refunds", "该支出已有退款记录，请先冲正退款", nil)
		default:
			return e.InternalServerError("冲正交易记录失败", err)
		}
	}
	if changed {
		kind := "支出"
		if rec.GetString("txType") == "refund" {
			kind = "退款"
		}
		detail := fmt.Sprintf("冲正%s %s 元", kind, formatCents(int64(rec.GetInt("amountCents"))))
		if reason != "" {
			detail += "：" + reason
		}
		ops.WriteAuditLog(e.App, projectID, e.Auth.Id, authz.DisplayNameForUser(e.Auth), "void_transaction", "transaction", rec.Id, detail)
	}
	return e.JSON(http.StatusOK, SerializeTransaction(rec, resolveTxTargetName(e.App, rec)))
}

func restorePriceDrop(app core.App, refund *core.Record) error {
	_, err := restorePriceDropIfUnchanged(app, refund)
	return err
}

func restorePriceDropIfUnchanged(app core.App, refund *core.Record) (bool, error) {
	if refund.GetString("refundKind") != "price_drop" {
		return false, nil
	}
	afterRaw := refund.GetString("itemPriceAfterCentsStr")
	if afterRaw == "" {
		return false, nil
	}
	itemID := refund.GetString("item")
	if itemID == "" {
		return false, nil
	}
	item, err := app.FindRecordById("items", itemID)
	if err != nil || item.GetString("project") != refund.GetString("project") {
		return false, nil
	}
	if item.GetString("confirmedTotalCentsStr") != afterRaw {
		return false, nil
	}
	item.Set("confirmedTotalCentsStr", refund.GetString("itemPriceBeforeCentsStr"))
	item.Set("revision", item.GetInt("revision")+1)
	if err := app.Save(item); err != nil {
		return false, err
	}
	return true, nil
}

func handleVoidContract(e *core.RequestEvent) error {
	projectID, contractID := e.Request.PathValue("id"), e.Request.PathValue("contractId")
	if _, err := authz.RequireFamilyMember(e, projectID); err != nil {
		return err
	}
	reason, err := parseVoidReason(e)
	if err != nil {
		return err
	}

	var (
		errNotFound   = errors.New("not_found")
		cRec          *core.Record
		changed       bool
		pendingVoided int
	)
	err = e.App.RunInTransaction(func(txApp core.App) error {
		c, err := txApp.FindRecordById("contracts", contractID)
		if err != nil || c.GetString("project") != projectID {
			return errNotFound
		}
		if c.GetString("status") == "cancelled" {
			cRec = c
			return nil
		}
		now := time.Now().UTC()
		actorName := authz.DisplayNameForUser(e.Auth)
		c.Set("status", "cancelled")
		setVoidFields(c, now, e.Auth.Id, actorName, reason)
		if err := txApp.Save(c); err != nil {
			return err
		}
		changes, err := txApp.FindAllRecords("changes", dbx.HashExp{
			"project":  projectID,
			"contract": contractID,
			"status":   "pending",
		})
		if err != nil {
			return err
		}
		for _, ch := range changes {
			ch.Set("status", "voided")
			setVoidFields(ch, now, e.Auth.Id, actorName, "合同作废")
			if err := txApp.Save(ch); err != nil {
				return err
			}
			pendingVoided++
		}
		cRec = c
		changed = true
		return nil
	})
	if err != nil {
		if errors.Is(err, errNotFound) {
			return e.NotFoundError("合同不存在", nil)
		}
		return e.InternalServerError("作废合同失败", err)
	}
	if changed {
		detail := "作废合同「" + cRec.GetString("title") + "」"
		if pendingVoided > 0 {
			detail += fmt.Sprintf("，自动撤回 %d 张待审变更单", pendingVoided)
		}
		if reason != "" {
			detail += "：" + reason
		}
		ops.WriteAuditLog(e.App, projectID, e.Auth.Id, authz.DisplayNameForUser(e.Auth), "void_contract", "contract", cRec.Id, detail)
	}

	budget, _ := LoadProjectBudgetSummary(e.App, projectID)
	changes, _ := e.App.FindRecordsByFilter("changes", "project = {:project} && contract = {:contract}", "-created", 500, 0, dbx.Params{
		"project":  projectID,
		"contract": contractID,
	})
	changeDTOs := make([]map[string]any, 0, len(changes))
	for _, ch := range changes {
		changeDTOs = append(changeDTOs, serializeChange(ch))
	}
	return e.JSON(http.StatusOK, serializeContract(cRec, budget.ContractRows[cRec.Id], changeDTOs))
}

func handleVoidChange(e *core.RequestEvent) error {
	projectID := e.Request.PathValue("id")
	contractID := e.Request.PathValue("contractId")
	changeID := e.Request.PathValue("changeId")
	if _, err := authz.RequireFamilyMember(e, projectID); err != nil {
		return err
	}
	reason, err := parseVoidReason(e)
	if err != nil {
		return err
	}

	var (
		errNotFound = errors.New("not_found")
		errRejected = errors.New("change_rejected")
		rec         *core.Record
		prevStatus  string
		changed     bool
	)
	err = e.App.RunInTransaction(func(txApp core.App) error {
		ch, err := txApp.FindRecordById("changes", changeID)
		if err != nil || ch.GetString("project") != projectID || ch.GetString("contract") != contractID {
			return errNotFound
		}
		curStatus := ch.GetString("status")
		if curStatus == "voided" {
			rec = ch
			return nil
		}
		if curStatus != "pending" && curStatus != "approved" {
			return errRejected
		}
		prevStatus = curStatus
		ch.Set("status", "voided")
		setVoidFields(ch, time.Now().UTC(), e.Auth.Id, authz.DisplayNameForUser(e.Auth), reason)
		if err := txApp.Save(ch); err != nil {
			return err
		}
		rec = ch
		changed = true
		return nil
	})
	if err != nil {
		switch {
		case errors.Is(err, errNotFound):
			return e.NotFoundError("变更单不存在", nil)
		case errors.Is(err, errRejected):
			return authz.WriteError(e, http.StatusConflict, "change_rejected", "已拒绝的变更单不能再次作废", nil)
		default:
			return e.InternalServerError("作废变更单失败", err)
		}
	}
	if changed {
		verb := "撤回待审变更单"
		if prevStatus == "approved" {
			verb = "作废已批准变更单"
		}
		detail := verb + "「" + rec.GetString("title") + "」"
		if reason != "" {
			detail += "：" + reason
		}
		ops.WriteAuditLog(e.App, projectID, e.Auth.Id, authz.DisplayNameForUser(e.Auth), "void_change", "change", rec.Id, detail)
	}

	budget, _ := LoadProjectBudgetSummary(e.App, projectID)
	res := serializeChange(rec)
	res["budget"] = budget
	return e.JSON(http.StatusOK, res)
}

func setVoidFields(rec *core.Record, at time.Time, actorID, actorName, reason string) {
	rec.Set("voidedBy", actorID)
	rec.Set("voidedByName", actorName)
	rec.Set("voidedAt", at)
	rec.Set("voidReason", reason)
}
