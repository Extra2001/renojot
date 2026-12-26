package finance

import (
	"encoding/json"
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

type updateContractReq struct {
	Title                        *string            `json:"title"`
	VendorName                   *string            `json:"vendorName"`
	Category                     *string            `json:"category"`
	BaseAmountCents              *int64             `json:"baseAmountCents"`
	SoftFurnishingAllowanceCents *int64             `json:"softFurnishingAllowanceCents"`
	Installments                 *[]installmentItem `json:"installments"`
	Notes                        *string            `json:"notes"`
}

type contractSnapshot struct {
	title        string
	vendorName   string
	category     string
	baseCents    int64
	softCents    int64
	installments string
	notes        string
}

func snapshotContract(r *core.Record) contractSnapshot {
	return contractSnapshot{
		title:        r.GetString("title"),
		vendorName:   r.GetString("vendorName"),
		category:     r.GetString("category"),
		baseCents:    int64(r.GetInt("baseAmountCents")),
		softCents:    int64(r.GetInt("softFurnishingAllowanceCents")),
		installments: r.GetString("installmentsJson"),
		notes:        r.GetString("notes"),
	}
}

// handleUpdateContract supports partial edits while keeping the contract's void status unchanged.
func handleUpdateContract(e *core.RequestEvent) error {
	projectID, contractID := e.Request.PathValue("id"), e.Request.PathValue("contractId")
	if _, err := authz.RequireFamilyMember(e, projectID); err != nil {
		return err
	}

	var req updateContractReq
	if err := e.BindBody(&req); err != nil {
		return authz.WriteError(e, http.StatusBadRequest, "invalid_body", "请求参数格式不正确", nil)
	}

	var (
		errNotFound = errors.New("not_found")
		rec         *core.Record
		auditDetail string
	)
	err := e.App.RunInTransaction(func(txApp core.App) error {
		c, err := txApp.FindRecordById("contracts", contractID)
		if err != nil || c.GetString("project") != projectID {
			return errNotFound
		}
		old := snapshotContract(c)

		title := old.title
		if req.Title != nil {
			title = strings.TrimSpace(*req.Title)
		}
		if title == "" {
			return contractEditErr(http.StatusBadRequest, "invalid_title", "请填写合同名称")
		}
		if utf8.RuneCountInString(title) > 120 {
			return contractEditErr(http.StatusBadRequest, "invalid_title", "合同名称不能超过 120 字")
		}

		vendorName := old.vendorName
		if req.VendorName != nil {
			vendorName = strings.TrimSpace(*req.VendorName)
		}
		if utf8.RuneCountInString(vendorName) > 120 {
			return contractEditErr(http.StatusBadRequest, "invalid_vendor", "签约方不能超过 120 字")
		}

		category := old.category
		if req.Category != nil {
			category = strings.TrimSpace(*req.Category)
		}
		if utf8.RuneCountInString(category) > 60 {
			return contractEditErr(http.StatusBadRequest, "invalid_category", "合同分类不能超过 60 字")
		}

		notes := old.notes
		if req.Notes != nil {
			notes = strings.TrimSpace(*req.Notes)
		}
		if utf8.RuneCountInString(notes) > 2000 {
			return contractEditErr(http.StatusBadRequest, "invalid_notes", "备注不能超过 2000 字")
		}

		baseCents := old.baseCents
		if req.BaseAmountCents != nil {
			baseCents = *req.BaseAmountCents
		}
		if baseCents < 0 {
			return contractEditErr(http.StatusBadRequest, "invalid_amount", "合同金额不能为负数")
		}

		softCents := old.softCents
		if req.SoftFurnishingAllowanceCents != nil {
			softCents = *req.SoftFurnishingAllowanceCents
		}
		if softCents < 0 {
			return contractEditErr(http.StatusBadRequest, "invalid_amount", "软装额度不能为负数")
		}

		installmentsJSON := old.installments
		if req.Installments != nil {
			items := *req.Installments
			if items == nil {
				items = make([]installmentItem, 0)
			}
			for _, it := range items {
				if it.AmountCents < 0 {
					return contractEditErr(http.StatusBadRequest, "invalid_amount", "分期金额不能为负数")
				}
			}
			raw, mErr := json.Marshal(items)
			if mErr != nil {
				return mErr
			}
			installmentsJSON = string(raw)
		}

		c.Set("title", title)
		c.Set("vendorName", vendorName)
		c.Set("category", category)
		c.Set("baseAmountCents", baseCents)
		c.Set("softFurnishingAllowanceCents", softCents)
		c.Set("installmentsJson", installmentsJSON)
		c.Set("notes", notes)
		if err := txApp.Save(c); err != nil {
			return err
		}
		auditDetail = describeContractEdit(old, c)
		rec = c
		return nil
	})
	if err != nil {
		var ce *contractEditError
		if errors.As(err, &ce) {
			return authz.WriteError(e, ce.status, ce.code, ce.message, nil)
		}
		if errors.Is(err, errNotFound) {
			return e.NotFoundError("合同不存在", nil)
		}
		return e.InternalServerError("修改合同失败", err)
	}

	if auditDetail != "" && rec != nil {
		ops.WriteAuditLog(e.App, projectID, e.Auth.Id, authz.DisplayNameForUser(e.Auth), "update_contract", "contract", rec.Id, auditDetail)
	}
	dto, err := contractDTOWithBudget(e.App, projectID, rec)
	if err != nil {
		return e.InternalServerError("读取合同失败", err)
	}
	return e.JSON(http.StatusOK, dto)
}

func contractDTOWithBudget(app core.App, projectID string, rec *core.Record) (map[string]any, error) {
	budget, err := LoadProjectBudgetSummary(app, projectID)
	if err != nil {
		return nil, err
	}
	changes, err := app.FindRecordsByFilter("changes", "project = {:project} && contract = {:contract}", "-created", 500, 0, dbx.Params{
		"project":  projectID,
		"contract": rec.Id,
	})
	if err != nil {
		return nil, err
	}
	changeDTOs := make([]map[string]any, 0, len(changes))
	for _, ch := range changes {
		changeDTOs = append(changeDTOs, serializeChange(ch))
	}
	return serializeContract(rec, budget.ContractRows[rec.Id], changeDTOs), nil
}

func describeContractEdit(old contractSnapshot, rec *core.Record) string {
	parts := make([]string, 0, 7)
	if old.title != rec.GetString("title") {
		parts = append(parts, fmt.Sprintf("名称 %s → %s", old.title, rec.GetString("title")))
	}
	if old.baseCents != int64(rec.GetInt("baseAmountCents")) {
		parts = append(parts, fmt.Sprintf("基础价 %s → %s 元", formatCents(old.baseCents), formatCents(int64(rec.GetInt("baseAmountCents")))))
	}
	if old.softCents != int64(rec.GetInt("softFurnishingAllowanceCents")) {
		parts = append(parts, fmt.Sprintf("软装额度 %s → %s 元", formatCents(old.softCents), formatCents(int64(rec.GetInt("softFurnishingAllowanceCents")))))
	}
	if old.vendorName != rec.GetString("vendorName") {
		parts = append(parts, "签约方已修改")
	}
	if old.category != rec.GetString("category") {
		parts = append(parts, "分类已修改")
	}
	if old.installments != rec.GetString("installmentsJson") {
		parts = append(parts, "分期已修改")
	}
	if old.notes != rec.GetString("notes") {
		parts = append(parts, "备注已修改")
	}
	detail := strings.Join(parts, "；")
	if utf8.RuneCountInString(detail) > 500 {
		detail = string([]rune(detail)[:500])
	}
	return detail
}

type contractEditError struct {
	status  int
	code    string
	message string
}

func (e *contractEditError) Error() string { return e.message }

func contractEditErr(status int, code, message string) error {
	return &contractEditError{status: status, code: code, message: message}
}

// handleDeleteContract removes a contract and its change orders when no ledger transactions reference it.
func handleDeleteContract(e *core.RequestEvent) error {
	projectID, contractID := e.Request.PathValue("id"), e.Request.PathValue("contractId")
	if _, err := authz.RequireFamilyMember(e, projectID); err != nil {
		return err
	}

	var (
		deleted     *core.Record
		changeCount int
	)
	err := e.App.RunInTransaction(func(txApp core.App) error {
		c, err := txApp.FindRecordById("contracts", contractID)
		if err != nil || c.GetString("project") != projectID {
			return contractEditErr(http.StatusNotFound, "not_found", "合同不存在")
		}
		txs, err := txApp.FindAllRecords("transactions", dbx.HashExp{
			"project":  projectID,
			"contract": contractID,
		})
		if err != nil {
			return err
		}
		if len(txs) > 0 {
			return contractEditErr(http.StatusConflict, "contract_has_transactions", "该合同已有付款或退款记录，请先删除相关流水")
		}
		changes, err := txApp.FindAllRecords("changes", dbx.HashExp{
			"project":  projectID,
			"contract": contractID,
		})
		if err != nil {
			return err
		}
		for _, ch := range changes {
			if err := txApp.Delete(ch); err != nil {
				return err
			}
		}
		if err := txApp.Delete(c); err != nil {
			return err
		}
		deleted = c
		changeCount = len(changes)
		return nil
	})
	if err != nil {
		var ce *contractEditError
		if errors.As(err, &ce) {
			return authz.WriteError(e, ce.status, ce.code, ce.message, nil)
		}
		return e.InternalServerError("删除合同失败", err)
	}

	detail := fmt.Sprintf("删除合同「%s」（基础价 %s 元", deleted.GetString("title"), formatCents(int64(deleted.GetInt("baseAmountCents"))))
	if changeCount > 0 {
		detail += fmt.Sprintf("，含 %d 张变更单", changeCount)
	}
	detail += "）"
	if utf8.RuneCountInString(detail) > 500 {
		detail = string([]rune(detail)[:500])
	}
	ops.WriteAuditLog(e.App, projectID, e.Auth.Id, authz.DisplayNameForUser(e.Auth), "delete_contract", "contract", deleted.Id, detail)
	return e.JSON(http.StatusOK, map[string]any{"deletedId": contractID})
}
