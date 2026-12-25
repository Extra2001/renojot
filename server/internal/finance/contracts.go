package finance

import (
	"encoding/json"
	"errors"
	"net/http"
	"strings"
	"time"

	"github.com/Extra2001/renojot/server/internal/authz"
	"github.com/pocketbase/dbx"
	"github.com/pocketbase/pocketbase/core"
)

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
	if cRec.GetString("status") == "cancelled" {
		return authz.WriteError(e, http.StatusConflict, "contract_cancelled", "合同已作废，不能发起变更单", nil)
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
		errNotFound       = errors.New("not_found")
		errDecided        = errors.New("already_decided")
		errContractVoided = errors.New("contract_cancelled")
		updatedRec        *core.Record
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
		cRec, err := txApp.FindRecordById("contracts", contractID)
		if err != nil || cRec.GetString("project") != projectID {
			return errNotFound
		}
		if cRec.GetString("status") == "cancelled" {
			return errContractVoided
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
			return authz.WriteError(e, http.StatusConflict, "already_decided", "该变更单已处理，请勿重复更改", nil)
		case errors.Is(err, errContractVoided):
			return authz.WriteError(e, http.StatusConflict, "contract_cancelled", "合同已作废，不能审批变更单", nil)
		default:
			return e.InternalServerError("审批变更单失败", err)
		}
	}

	budget, _ := LoadProjectBudgetSummary(e.App, projectID)
	res := serializeChange(updatedRec)
	res["budget"] = budget
	return e.JSON(http.StatusOK, res)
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
		"voidedBy":                     c.GetString("voidedBy"),
		"voidedByName":                 c.GetString("voidedByName"),
		"voidedAt":                     formatDateTimeField(c, "voidedAt"),
		"voidReason":                   c.GetString("voidReason"),
		"rowBudget":                    row,
		"changes":                      changes,
		"created":                      c.GetString("created"),
	}
}

func serializeChange(ch *core.Record) map[string]any {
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
		"decidedAt":     formatDateTimeField(ch, "decidedAt"),
		"voidedBy":      ch.GetString("voidedBy"),
		"voidedByName":  ch.GetString("voidedByName"),
		"voidedAt":      formatDateTimeField(ch, "voidedAt"),
		"voidReason":    ch.GetString("voidReason"),
		"recordId":      ch.GetString("record"),
		"created":       ch.GetString("created"),
	}
}

func formatDateTimeField(r *core.Record, field string) string {
	dt := r.GetDateTime(field)
	if dt.IsZero() {
		return ""
	}
	return dt.Time().UTC().Format(time.RFC3339)
}

// SerializeTransaction converts a PocketBase transaction record to API JSON DTO.
