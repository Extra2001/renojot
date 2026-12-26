package main_test

import (
	"encoding/json"
	"net/http"
	"strings"
	"testing"
)

type contractEditDTO struct {
	ID                           string `json:"id"`
	Title                        string `json:"title"`
	VendorName                   string `json:"vendorName"`
	Category                     string `json:"category"`
	BaseAmountCents              int64  `json:"baseAmountCents"`
	SoftFurnishingAllowanceCents int64  `json:"softFurnishingAllowanceCents"`
	Status                       string `json:"status"`
	Notes                        string `json:"notes"`
	Installments                 []struct {
		Label       string `json:"label"`
		AmountCents int64  `json:"amountCents"`
		DueStage    string `json:"dueStage"`
	} `json:"installments"`
	Changes []changeDTO `json:"changes"`
}

type contractListEditDTO struct {
	Items  []contractEditDTO `json:"items"`
	Budget reversalBudget    `json:"budget"`
}

func listContractsForEdit(t *testing.T, env *testEnv, projectID, token string) contractListEditDTO {
	t.Helper()
	resp, body := env.doJSON(http.MethodGet, "/api/renovation/v1/projects/"+projectID+"/contracts", token, nil)
	assertStatus(t, "list contracts", resp, body, http.StatusOK)
	return decodeBody[contractListEditDTO](t, body)
}

func TestContractEditDeletePermissionsAndFields(t *testing.T) {
	s := setupDeleteTest(t)
	base := "/api/renovation/v1/projects/" + s.projectID

	resp, body := s.env.doJSON(http.MethodPost, base+"/contracts", s.owner.Token, map[string]any{
		"title":                        "全屋整装合同",
		"vendorName":                   "初始装修公司",
		"category":                     "整装",
		"baseAmountCents":              15600000,
		"softFurnishingAllowanceCents": 3500000,
		"installments": []map[string]any{
			{"label": "开工款", "amountCents": 7800000, "dueStage": "开工"},
		},
		"notes": "初始备注",
	})
	assertStatus(t, "create contract", resp, body, http.StatusCreated)
	ct := decodeBody[contractEditDTO](t, body)
	if ct.ID == "" || ct.Status != "active" || ct.BaseAmountCents != 15600000 || len(ct.Installments) != 1 {
		t.Fatalf("unexpected created contract: %+v", ct)
	}

	// 已批准变更单差额在编辑基础价后仍只计入一次
	resp, body = s.env.doJSON(http.MethodPost, base+"/contracts/"+ct.ID+"/changes", s.owner.Token, map[string]any{
		"title":      "增加柜体",
		"deltaCents": 100000,
	})
	assertStatus(t, "create change", resp, body, http.StatusCreated)
	ch := decodeBody[changeDTO](t, body)
	resp, body = s.env.doJSON(http.MethodPost, base+"/contracts/"+ct.ID+"/changes/"+ch.ID+"/decide", s.owner.Token, map[string]any{
		"decision": "approved",
	})
	assertStatus(t, "approve change", resp, body, http.StatusOK)

	for _, tc := range []struct {
		name  string
		token string
		want  int
	}{
		{"guest cannot edit contract", s.guest.Token, http.StatusForbidden},
		{"collaborator cannot edit contract", s.collab.Token, http.StatusForbidden},
		{"outsider cannot edit contract", s.outsider.Token, http.StatusNotFound},
	} {
		resp, body := s.env.doJSON(http.MethodPatch, base+"/contracts/"+ct.ID, tc.token, map[string]any{"notes": "越权"})
		assertStatus(t, tc.name, resp, body, tc.want)
		resp, body = s.env.doJSON(http.MethodDelete, base+"/contracts/"+ct.ID, tc.token, nil)
		assertStatus(t, tc.name+" delete", resp, body, tc.want)
	}

	otherProject := createProjectForTest(t, s.env, s.owner.Token, "另一个合同项目")
	otherBase := "/api/renovation/v1/projects/" + otherProject
	resp, body = s.env.doJSON(http.MethodPatch, otherBase+"/contracts/"+ct.ID, s.owner.Token, map[string]any{"notes": "跨项目"})
	assertStatus(t, "cross-project edit contract", resp, body, http.StatusNotFound)
	resp, body = s.env.doJSON(http.MethodDelete, otherBase+"/contracts/"+ct.ID, s.owner.Token, nil)
	assertStatus(t, "cross-project delete contract", resp, body, http.StatusNotFound)

	resp, body = s.env.doJSON(http.MethodPatch, base+"/contracts/"+ct.ID, s.owner.Token, map[string]any{
		"title":                        "改后整装合同",
		"vendorName":                   "新装修公司",
		"category":                     "整装升级",
		"baseAmountCents":              16000000,
		"softFurnishingAllowanceCents": 2000000,
		"installments":                 []map[string]any{},
		"notes":                        "新备注",
	})
	assertStatus(t, "owner edits contract", resp, body, http.StatusOK)
	edited := decodeBody[contractEditDTO](t, body)
	if edited.Title != "改后整装合同" || edited.VendorName != "新装修公司" || edited.Category != "整装升级" ||
		edited.BaseAmountCents != 16000000 || edited.SoftFurnishingAllowanceCents != 2000000 ||
		edited.Notes != "新备注" || edited.Status != "active" || len(edited.Installments) != 0 ||
		len(edited.Changes) != 1 {
		t.Fatalf("unexpected edited contract: %+v", edited)
	}
	budget := getReversalBudget(t, s.env, s.projectID, s.owner.Token)
	row, ok := budget.ContractRows[ct.ID]
	if !ok || row.ExpectedTotalCents == nil || *row.ExpectedTotalCents != 16100000 {
		t.Fatalf("contract budget did not follow edit: %+v", row)
	}

	admin := s.env.registerAndLogin("contract_admin@example.test", "Pass123456!", "合同管理员")
	inviteRoleForTest(t, s.env, s.projectID, s.owner.Token, "family_admin", admin.Token)
	resp, body = s.env.doJSON(http.MethodPatch, base+"/contracts/"+ct.ID, admin.Token, map[string]any{"notes": "家人补充备注"})
	assertStatus(t, "family admin partial contract edit", resp, body, http.StatusOK)
	partial := decodeBody[contractEditDTO](t, body)
	if partial.Notes != "家人补充备注" || partial.Title != "改后整装合同" || partial.BaseAmountCents != 16000000 ||
		partial.SoftFurnishingAllowanceCents != 2000000 || partial.VendorName != "新装修公司" {
		t.Fatalf("partial contract edit lost fields: %+v", partial)
	}
	if n := countAuditAction(t, s.env, s.projectID, s.owner.Token, "update_contract"); n != 2 {
		t.Fatalf("want 2 update_contract audits, got %d", n)
	}

	for _, tc := range []struct {
		name    string
		payload map[string]any
		code    string
	}{
		{"empty title", map[string]any{"title": "  "}, "invalid_title"},
		{"negative base", map[string]any{"baseAmountCents": -1}, "invalid_amount"},
		{"negative soft allowance", map[string]any{"softFurnishingAllowanceCents": -1}, "invalid_amount"},
		{"negative installment", map[string]any{"installments": []map[string]any{{"label": "尾款", "amountCents": -1}}}, "invalid_amount"},
		{"too long notes", map[string]any{"notes": strings.Repeat("备", 2001)}, "invalid_notes"},
	} {
		resp, body := s.env.doJSON(http.MethodPatch, base+"/contracts/"+ct.ID, s.owner.Token, tc.payload)
		assertStatus(t, tc.name, resp, body, http.StatusBadRequest)
		if !strings.Contains(string(body), tc.code) {
			t.Fatalf("%s: expected %s, got %s", tc.name, tc.code, string(body))
		}
	}

	// 已作废合同仍可修改字段，但保持已作废状态且不计入预算
	resp, body = s.env.doJSON(http.MethodPost, base+"/contracts/"+ct.ID+"/void", s.owner.Token, map[string]any{"reason": "测试作废"})
	assertStatus(t, "void contract", resp, body, http.StatusOK)
	resp, body = s.env.doJSON(http.MethodPatch, base+"/contracts/"+ct.ID, s.owner.Token, map[string]any{
		"title":           "作废后改名",
		"baseAmountCents": 99999900,
	})
	assertStatus(t, "edit cancelled contract", resp, body, http.StatusOK)
	cancelled := decodeBody[contractEditDTO](t, body)
	if cancelled.Status != "cancelled" || cancelled.Title != "作废后改名" || cancelled.BaseAmountCents != 99999900 {
		t.Fatalf("unexpected cancelled edited contract: %+v", cancelled)
	}
	budget = getReversalBudget(t, s.env, s.projectID, s.owner.Token)
	if row, ok := budget.ContractRows[ct.ID]; ok && row.ExpectedTotalCents != nil && *row.ExpectedTotalCents != 0 {
		t.Fatalf("cancelled contract should not count expected total: %+v", row)
	}

	// 删除合同时一并移除其变更单，预算移除该合同
	resp, body = s.env.doJSON(http.MethodPost, base+"/contracts", s.owner.Token, map[string]any{
		"title":           "待删除合同",
		"baseAmountCents": 5000000,
	})
	assertStatus(t, "create contract to delete", resp, body, http.StatusCreated)
	delCt := decodeBody[contractEditDTO](t, body)
	resp, body = s.env.doJSON(http.MethodPost, base+"/contracts/"+delCt.ID+"/changes", s.owner.Token, map[string]any{
		"title":      "待删除变更单",
		"deltaCents": 50000,
	})
	assertStatus(t, "create change on contract to delete", resp, body, http.StatusCreated)
	delCh := decodeBody[changeDTO](t, body)
	resp, body = s.env.doJSON(http.MethodDelete, base+"/contracts/"+delCt.ID, admin.Token, nil)
	assertStatus(t, "family admin deletes contract", resp, body, http.StatusOK)
	var deleted struct {
		DeletedID string `json:"deletedId"`
	}
	decodeInto(t, body, &deleted)
	if deleted.DeletedID != delCt.ID {
		t.Fatalf("deletedId: got %q want %q", deleted.DeletedID, delCt.ID)
	}
	list := listContractsForEdit(t, s.env, s.projectID, s.owner.Token)
	for _, c := range list.Items {
		if c.ID == delCt.ID {
			t.Fatalf("deleted contract still listed: %+v", c)
		}
	}
	if _, ok := list.Budget.ContractRows[delCt.ID]; ok {
		t.Fatalf("deleted contract still in budget: %+v", list.Budget.ContractRows)
	}
	resp, body = s.env.doJSON(http.MethodPost, base+"/contracts/"+delCt.ID+"/changes/"+delCh.ID+"/decide", s.owner.Token, map[string]any{"decision": "approved"})
	assertStatus(t, "decide change of deleted contract", resp, body, http.StatusNotFound)
	resp, body = s.env.doJSON(http.MethodDelete, base+"/contracts/"+delCt.ID, s.owner.Token, nil)
	assertStatus(t, "delete contract again", resp, body, http.StatusNotFound)
	if n := countAuditAction(t, s.env, s.projectID, s.owner.Token, "delete_contract"); n != 1 {
		t.Fatalf("want 1 delete_contract audit, got %d", n)
	}
}

func decodeInto(t *testing.T, body []byte, target any) {
	t.Helper()
	if err := json.Unmarshal(body, target); err != nil {
		t.Fatalf("decode body: %v (%s)", err, string(body))
	}
}

func TestContractDeleteBlockedByReferencedTransactions(t *testing.T) {
	s := setupDeleteTest(t)
	base := "/api/renovation/v1/projects/" + s.projectID

	resp, body := s.env.doJSON(http.MethodPost, base+"/contracts", s.owner.Token, map[string]any{
		"title":           "有付款合同",
		"baseAmountCents": 8000000,
	})
	assertStatus(t, "create contract", resp, body, http.StatusCreated)
	ct := decodeBody[contractEditDTO](t, body)

	resp, body = s.env.doJSON(http.MethodPost, base+"/transactions", s.owner.Token, map[string]any{
		"contractId":   ct.ID,
		"txType":       "expense",
		"paymentStage": "deposit",
		"amountCents":  2000000,
	})
	assertStatus(t, "create contract payment", resp, body, http.StatusCreated)
	tx := decodeBody[txDTO](t, body)

	resp, body = s.env.doJSON(http.MethodDelete, base+"/contracts/"+ct.ID, s.owner.Token, nil)
	assertStatus(t, "delete contract with payment", resp, body, http.StatusConflict)
	if !strings.Contains(string(body), "contract_has_transactions") {
		t.Fatalf("expected contract_has_transactions, got %s", string(body))
	}

	// 已冲正流水仍引用合同，防止留下孤儿记录
	resp, body = s.env.doJSON(http.MethodPatch, base+"/transactions/"+tx.ID+"/reverse", s.owner.Token, map[string]any{"reason": "测试冲正"})
	assertStatus(t, "reverse contract payment", resp, body, http.StatusOK)
	resp, body = s.env.doJSON(http.MethodDelete, base+"/contracts/"+ct.ID, s.owner.Token, nil)
	assertStatus(t, "delete contract with reversed payment", resp, body, http.StatusConflict)

	if list := listContractsForEdit(t, s.env, s.projectID, s.owner.Token); len(list.Items) != 1 || list.Items[0].ID != ct.ID {
		t.Fatalf("blocked contract should remain listed: %+v", list.Items)
	}

	// 先删除流水后可删除合同
	resp, body = s.env.doJSON(http.MethodDelete, base+"/transactions/"+tx.ID, s.owner.Token, nil)
	assertStatus(t, "delete contract payment", resp, body, http.StatusOK)
	resp, body = s.env.doJSON(http.MethodDelete, base+"/contracts/"+ct.ID, s.owner.Token, nil)
	assertStatus(t, "delete contract after removing payment", resp, body, http.StatusOK)
	if list := listContractsForEdit(t, s.env, s.projectID, s.owner.Token); len(list.Items) != 0 {
		t.Fatalf("expected no contracts after delete, got %+v", list.Items)
	}
	if n := countAuditAction(t, s.env, s.projectID, s.owner.Token, "delete_contract"); n != 1 {
		t.Fatalf("want 1 delete_contract audit, got %d", n)
	}
}
