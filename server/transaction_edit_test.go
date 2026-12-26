package main_test

import (
	"net/http"
	"strings"
	"testing"
)

type editTransactionDTO struct {
	ID                    string `json:"id"`
	ItemID                string `json:"itemId"`
	ContractID            string `json:"contractId"`
	ItemName              string `json:"itemName"`
	Category              string `json:"category"`
	TxType                string `json:"txType"`
	PaymentStage          string `json:"paymentStage"`
	AmountCents           int64  `json:"amountCents"`
	Status                string `json:"status"`
	RefundKind            string `json:"refundKind"`
	OriginalTransactionID string `json:"originalTransactionId"`
	OccurredAt            string `json:"occurredAt"`
	Note                  string `json:"note"`
	KeepItemPrice         bool   `json:"keepItemPrice"`
	ItemPriceBeforeCents  *int64 `json:"itemPriceBeforeCents"`
	ItemPriceAfterCents   *int64 `json:"itemPriceAfterCents"`
}

type itemPriceDTO struct {
	ID                  string `json:"id"`
	ConfirmedTotalCents *int64 `json:"confirmedTotalCents"`
	Revision            int    `json:"revision"`
}

func getItemPriceState(t *testing.T, env *testEnv, base, token, itemID string) itemPriceDTO {
	t.Helper()
	resp, body := env.doJSON(http.MethodGet, base+"/items/"+itemID, token, nil)
	assertStatus(t, "get item", resp, body, http.StatusOK)
	return decodeBody[itemPriceDTO](t, body)
}

func setItemConfirmedTotal(t *testing.T, env *testEnv, base, token, itemID string, total int64) {
	t.Helper()
	state := getItemPriceState(t, env, base, token, itemID)
	resp, body := env.doJSON(http.MethodPatch, base+"/items/"+itemID, token, map[string]any{
		"confirmedTotalCents": total,
		"expectedRevision":    state.Revision,
	})
	assertStatus(t, "set item confirmed total", resp, body, http.StatusOK)
	got := getItemPriceState(t, env, base, token, itemID)
	if got.ConfirmedTotalCents == nil || *got.ConfirmedTotalCents != total {
		t.Fatalf("item total: got %v, want %d", got.ConfirmedTotalCents, total)
	}
}

func assertItemTotal(t *testing.T, env *testEnv, base, token, itemID string, want int64) {
	t.Helper()
	got := getItemPriceState(t, env, base, token, itemID)
	if got.ConfirmedTotalCents == nil || *got.ConfirmedTotalCents != want {
		t.Fatalf("item total: got %v, want %d", got.ConfirmedTotalCents, want)
	}
}

func TestTransactionEditDeletePermissionsAndFields(t *testing.T) {
	s := setupDeleteTest(t)
	base := "/api/renovation/v1/projects/" + s.projectID
	itemA := createReversalItem(t, s.env, s.projectID, s.owner.Token, "沙发")
	itemB := createReversalItem(t, s.env, s.projectID, s.owner.Token, "餐桌")

	resp, body := s.env.doJSON(http.MethodPost, base+"/transactions", s.owner.Token, map[string]any{
		"itemId":       itemA,
		"txType":       "expense",
		"paymentStage": "full",
		"amountCents":  100000,
		"category":     "主材",
		"note":         "初始备注",
		"occurredAt":   "2026-01-02T03:04:05Z",
	})
	assertStatus(t, "create expense", resp, body, http.StatusCreated)
	tx := decodeBody[editTransactionDTO](t, body)
	if tx.ID == "" || tx.AmountCents != 100000 {
		t.Fatalf("unexpected created tx: %+v", tx)
	}

	for _, tc := range []struct {
		name  string
		token string
		want  int
	}{
		{"guest cannot edit tx", s.guest.Token, http.StatusForbidden},
		{"collaborator cannot edit tx", s.collab.Token, http.StatusForbidden},
		{"outsider cannot edit tx", s.outsider.Token, http.StatusNotFound},
	} {
		resp, body := s.env.doJSON(http.MethodPatch, base+"/transactions/"+tx.ID, tc.token, map[string]any{"note": "越权"})
		assertStatus(t, tc.name, resp, body, tc.want)
		resp, body = s.env.doJSON(http.MethodDelete, base+"/transactions/"+tx.ID, tc.token, nil)
		assertStatus(t, tc.name+" delete", resp, body, tc.want)
	}

	// 项目边界：从另一个项目路径访问同一笔流水应返回 404
	otherProject := createProjectForTest(t, s.env, s.owner.Token, "另一个项目")
	otherBase := "/api/renovation/v1/projects/" + otherProject
	resp, body = s.env.doJSON(http.MethodPatch, otherBase+"/transactions/"+tx.ID, s.owner.Token, map[string]any{"note": "跨项目"})
	assertStatus(t, "cross-project edit", resp, body, http.StatusNotFound)
	resp, body = s.env.doJSON(http.MethodDelete, otherBase+"/transactions/"+tx.ID, s.owner.Token, nil)
	assertStatus(t, "cross-project delete", resp, body, http.StatusNotFound)

	// 家庭成员可编辑字段，预算随金额与归属变化
	resp, body = s.env.doJSON(http.MethodPatch, base+"/transactions/"+tx.ID, s.owner.Token, map[string]any{
		"itemId":       itemB,
		"amountCents":  110000,
		"paymentStage": "deposit",
		"category":     "家具",
		"note":         "改后备注",
		"occurredAt":   "2026-02-03T04:05:06Z",
	})
	assertStatus(t, "owner edits tx", resp, body, http.StatusOK)
	edited := decodeBody[editTransactionDTO](t, body)
	if edited.ItemID != itemB || edited.ItemName != "餐桌" || edited.AmountCents != 110000 ||
		edited.PaymentStage != "deposit" || edited.Category != "家具" || edited.Note != "改后备注" ||
		!strings.Contains(edited.OccurredAt, "2026-02-03") {
		t.Fatalf("unexpected edited tx: %+v", edited)
	}
	budget := getReversalBudget(t, s.env, s.projectID, s.owner.Token)
	if budget.NetPaidCents != 110000 || budget.Rows[itemB].NetPaidCents != 110000 || budget.Rows[itemA].NetPaidCents != 0 {
		t.Fatalf("budget did not follow tx edit: %+v", budget)
	}

	// 另一位家庭成员可做局部编辑，未提交字段保持不变
	admin := s.env.registerAndLogin("edit_admin@example.test", "Pass123456!", "家庭管理员")
	inviteRoleForTest(t, s.env, s.projectID, s.owner.Token, "family_admin", admin.Token)
	resp, body = s.env.doJSON(http.MethodPatch, base+"/transactions/"+tx.ID, admin.Token, map[string]any{"note": "家人补充"})
	assertStatus(t, "family admin partial edit", resp, body, http.StatusOK)
	partial := decodeBody[editTransactionDTO](t, body)
	if partial.Note != "家人补充" || partial.AmountCents != 110000 || partial.ItemID != itemB || partial.Category != "家具" {
		t.Fatalf("partial edit lost fields: %+v", partial)
	}
	if n := countAuditAction(t, s.env, s.projectID, s.owner.Token, "update_transaction"); n != 2 {
		t.Fatalf("want 2 update_transaction audits, got %d", n)
	}

	for _, tc := range []struct {
		name    string
		payload map[string]any
		code    string
	}{
		{"zero amount", map[string]any{"amountCents": 0}, "invalid_amount"},
		{"invalid tx type", map[string]any{"txType": "transfer"}, "invalid_tx_type"},
		{"empty occurredAt", map[string]any{"occurredAt": "  "}, "invalid_occurred_at"},
		{"invalid stage", map[string]any{"paymentStage": "weird"}, "invalid_stage"},
	} {
		resp, body := s.env.doJSON(http.MethodPatch, base+"/transactions/"+tx.ID, s.owner.Token, tc.payload)
		assertStatus(t, tc.name, resp, body, http.StatusBadRequest)
		if !strings.Contains(string(body), tc.code) {
			t.Fatalf("%s: expected %s, got %s", tc.name, tc.code, string(body))
		}
	}

	// 家庭成员删除后列表移除、预算归零并写入审计；重复删除 404
	resp, body = s.env.doJSON(http.MethodDelete, base+"/transactions/"+tx.ID, admin.Token, nil)
	assertStatus(t, "family admin deletes tx", resp, body, http.StatusOK)
	deleted := decodeBody[struct {
		DeletedID string `json:"deletedId"`
	}](t, body)
	if deleted.DeletedID != tx.ID {
		t.Fatalf("unexpected deleted id: %+v", deleted)
	}
	listResp, listBody := s.env.doJSON(http.MethodGet, base+"/transactions", s.owner.Token, nil)
	assertStatus(t, "list after delete", listResp, listBody, http.StatusOK)
	list := decodeBody[struct {
		Items []editTransactionDTO `json:"items"`
	}](t, listBody)
	if len(list.Items) != 0 {
		t.Fatalf("deleted tx still listed: %+v", list.Items)
	}
	if b := getReversalBudget(t, s.env, s.projectID, s.owner.Token); b.NetPaidCents != 0 {
		t.Fatalf("budget after delete: %+v", b)
	}
	if n := countAuditAction(t, s.env, s.projectID, s.owner.Token, "delete_transaction"); n != 1 {
		t.Fatalf("want 1 delete_transaction audit, got %d", n)
	}
	resp, body = s.env.doJSON(http.MethodDelete, base+"/transactions/"+tx.ID, s.owner.Token, nil)
	assertStatus(t, "delete missing tx", resp, body, http.StatusNotFound)
}

func TestTransactionRefundInvariantsAndDelete(t *testing.T) {
	env := startTestEnv(t, "")
	defer env.close()
	owner := env.registerAndLogin("txinv_owner@example.test", "Pass123456!", "流水业主")
	projectID := createProjectForTest(t, env, owner.Token, "流水约束项目")
	base := "/api/renovation/v1/projects/" + projectID
	item1 := createReversalItem(t, env, projectID, owner.Token, "冰箱")
	item2 := createReversalItem(t, env, projectID, owner.Token, "洗衣机")
	setItemConfirmedTotal(t, env, base, owner.Token, item1, 500000)

	resp, body := env.doJSON(http.MethodPost, base+"/transactions", owner.Token, map[string]any{
		"itemId":       item1,
		"txType":       "expense",
		"paymentStage": "full",
		"amountCents":  200000,
		"category":     "家电",
	})
	assertStatus(t, "create expense", resp, body, http.StatusCreated)
	expense := decodeBody[editTransactionDTO](t, body)

	resp, body = env.doJSON(http.MethodPost, base+"/transactions", owner.Token, map[string]any{
		"itemId":                   item1,
		"txType":                   "refund",
		"refundKind":               "price_drop",
		"status":                   "settled",
		"amountCents":              20000,
		"originalTransactionId":    expense.ID,
		"adjustItemConfirmedTotal": true,
	})
	assertStatus(t, "create price drop refund", resp, body, http.StatusCreated)
	refund1 := decodeBody[editTransactionDTO](t, body)
	assertItemTotal(t, env, base, owner.Token, item1, 480000)

	// 修改降价退款金额：先恢复旧成交价，再按新金额重新调价
	resp, body = env.doJSON(http.MethodPatch, base+"/transactions/"+refund1.ID, owner.Token, map[string]any{"amountCents": 30000})
	assertStatus(t, "edit refund amount", resp, body, http.StatusOK)
	editedRefund := decodeBody[editTransactionDTO](t, body)
	if editedRefund.AmountCents != 30000 ||
		editedRefund.ItemPriceBeforeCents == nil || *editedRefund.ItemPriceBeforeCents != 500000 ||
		editedRefund.ItemPriceAfterCents == nil || *editedRefund.ItemPriceAfterCents != 470000 {
		t.Fatalf("unexpected edited refund: %+v", editedRefund)
	}
	assertItemTotal(t, env, base, owner.Token, item1, 470000)

	// 已到账改待退：恢复物品成交价；再改回已到账：重新调价
	resp, body = env.doJSON(http.MethodPatch, base+"/transactions/"+refund1.ID, owner.Token, map[string]any{"status": "pending_refund"})
	assertStatus(t, "set refund pending", resp, body, http.StatusOK)
	assertItemTotal(t, env, base, owner.Token, item1, 500000)
	resp, body = env.doJSON(http.MethodPatch, base+"/transactions/"+refund1.ID, owner.Token, map[string]any{"status": "settled"})
	assertStatus(t, "settle refund via edit", resp, body, http.StatusOK)
	assertItemTotal(t, env, base, owner.Token, item1, 470000)

	// 累计退款不能超过原付款
	resp, body = env.doJSON(http.MethodPatch, base+"/transactions/"+refund1.ID, owner.Token, map[string]any{"amountCents": 200001})
	assertStatus(t, "refund exceeds original", resp, body, http.StatusBadRequest)
	if !strings.Contains(string(body), "refund_exceeds_original") {
		t.Fatalf("expected refund_exceeds_original, got %s", string(body))
	}

	resp, body = env.doJSON(http.MethodPost, base+"/transactions", owner.Token, map[string]any{
		"itemId":                item1,
		"txType":                "refund",
		"refundKind":            "cancel",
		"status":                "settled",
		"amountCents":           10000,
		"originalTransactionId": expense.ID,
	})
	assertStatus(t, "create second refund", resp, body, http.StatusCreated)
	refund2 := decodeBody[editTransactionDTO](t, body)

	// 有有效退款时，原支出金额不能低于已退合计、不能改归属、不能删除
	resp, body = env.doJSON(http.MethodPatch, base+"/transactions/"+expense.ID, owner.Token, map[string]any{"amountCents": 35000})
	assertStatus(t, "expense below refunds", resp, body, http.StatusBadRequest)
	if !strings.Contains(string(body), "expense_below_refunds") {
		t.Fatalf("expected expense_below_refunds, got %s", string(body))
	}
	resp, body = env.doJSON(http.MethodPatch, base+"/transactions/"+expense.ID, owner.Token, map[string]any{"amountCents": 50000})
	assertStatus(t, "expense edited above refunds", resp, body, http.StatusOK)
	resp, body = env.doJSON(http.MethodPatch, base+"/transactions/"+expense.ID, owner.Token, map[string]any{"itemId": item2})
	assertStatus(t, "expense target blocked by refunds", resp, body, http.StatusConflict)
	if !strings.Contains(string(body), "transaction_has_refunds") {
		t.Fatalf("expected transaction_has_refunds, got %s", string(body))
	}
	resp, body = env.doJSON(http.MethodDelete, base+"/transactions/"+expense.ID, owner.Token, nil)
	assertStatus(t, "delete expense with refunds", resp, body, http.StatusConflict)

	// 已冲正流水不能通过编辑恢复有效
	resp, body = env.doJSON(http.MethodPatch, base+"/transactions/"+refund2.ID+"/reverse", owner.Token, map[string]any{"reason": "测试冲正"})
	assertStatus(t, "reverse refund2", resp, body, http.StatusOK)
	resp, body = env.doJSON(http.MethodPatch, base+"/transactions/"+refund2.ID, owner.Token, map[string]any{"status": "settled"})
	assertStatus(t, "restore reversed via edit", resp, body, http.StatusBadRequest)
	if !strings.Contains(string(body), "reversed_status") {
		t.Fatalf("expected reversed_status, got %s", string(body))
	}
	resp, body = env.doJSON(http.MethodPatch, base+"/transactions/"+refund2.ID, owner.Token, map[string]any{"note": "冲正后备注"})
	assertStatus(t, "edit reversed other field", resp, body, http.StatusOK)
	reversedEdit := decodeBody[editTransactionDTO](t, body)
	if reversedEdit.Status != "reversed" || reversedEdit.Note != "冲正后备注" {
		t.Fatalf("unexpected edited reversed refund: %+v", reversedEdit)
	}

	// 即使退款已冲正，仍须先删除退款记录才能删除原支出
	resp, body = env.doJSON(http.MethodDelete, base+"/transactions/"+expense.ID, owner.Token, nil)
	assertStatus(t, "delete expense with reversed refund", resp, body, http.StatusConflict)
	resp, body = env.doJSON(http.MethodDelete, base+"/transactions/"+refund2.ID, owner.Token, nil)
	assertStatus(t, "delete reversed refund", resp, body, http.StatusOK)
	if b := getReversalBudget(t, env, projectID, owner.Token); b.NetPaidCents != 20000 {
		t.Fatalf("budget after deleting second refund: %+v", b)
	}

	// 删除已到账降价退款恢复物品成交价
	resp, body = env.doJSON(http.MethodDelete, base+"/transactions/"+refund1.ID, owner.Token, nil)
	assertStatus(t, "delete price drop refund", resp, body, http.StatusOK)
	assertItemTotal(t, env, base, owner.Token, item1, 500000)
	if b := getReversalBudget(t, env, projectID, owner.Token); b.NetPaidCents != 50000 {
		t.Fatalf("budget after deleting first refund: %+v", b)
	}

	// 删除原支出后账本归零
	resp, body = env.doJSON(http.MethodDelete, base+"/transactions/"+expense.ID, owner.Token, nil)
	assertStatus(t, "delete expense", resp, body, http.StatusOK)
	if b := getReversalBudget(t, env, projectID, owner.Token); b.NetPaidCents != 0 {
		t.Fatalf("budget after deleting expense: %+v", b)
	}
	if n := countAuditAction(t, env, projectID, owner.Token, "delete_transaction"); n != 3 {
		t.Fatalf("want 3 delete_transaction audits, got %d", n)
	}
}

func TestTransactionPriceDropConflictAndOriginalChange(t *testing.T) {
	env := startTestEnv(t, "")
	defer env.close()
	owner := env.registerAndLogin("txprice_owner@example.test", "Pass123456!", "改价业主")
	projectID := createProjectForTest(t, env, owner.Token, "改价项目")
	base := "/api/renovation/v1/projects/" + projectID
	item1 := createReversalItem(t, env, projectID, owner.Token, "洗碗机")
	item2 := createReversalItem(t, env, projectID, owner.Token, "净水器")
	setItemConfirmedTotal(t, env, base, owner.Token, item1, 500000)
	setItemConfirmedTotal(t, env, base, owner.Token, item2, 500000)

	resp, body := env.doJSON(http.MethodPost, base+"/transactions", owner.Token, map[string]any{
		"itemId": item1, "txType": "expense", "amountCents": 200000,
	})
	assertStatus(t, "create expense1", resp, body, http.StatusCreated)
	exp1 := decodeBody[editTransactionDTO](t, body)
	resp, body = env.doJSON(http.MethodPost, base+"/transactions", owner.Token, map[string]any{
		"itemId": item2, "txType": "expense", "amountCents": 200000,
	})
	assertStatus(t, "create expense2", resp, body, http.StatusCreated)
	exp2 := decodeBody[editTransactionDTO](t, body)

	resp, body = env.doJSON(http.MethodPost, base+"/transactions", owner.Token, map[string]any{
		"itemId": item1, "txType": "refund", "refundKind": "price_drop", "status": "settled",
		"amountCents": 20000, "originalTransactionId": exp1.ID,
	})
	assertStatus(t, "create price drop refund", resp, body, http.StatusCreated)
	refund := decodeBody[editTransactionDTO](t, body)
	assertItemTotal(t, env, base, owner.Token, item1, 480000)

	// 物品成交价被手工改动后，编辑退款不能覆盖手工价格
	setItemConfirmedTotal(t, env, base, owner.Token, item1, 460000)
	resp, body = env.doJSON(http.MethodPatch, base+"/transactions/"+refund.ID, owner.Token, map[string]any{"amountCents": 25000})
	assertStatus(t, "edit price drop after manual price", resp, body, http.StatusConflict)
	if !strings.Contains(string(body), "price_changed") {
		t.Fatalf("expected price_changed, got %s", string(body))
	}
	assertItemTotal(t, env, base, owner.Token, item1, 460000)
	resp, body = env.doJSON(http.MethodGet, base+"/transactions", owner.Token, nil)
	assertStatus(t, "list after conflict", resp, body, http.StatusOK)
	list := decodeBody[struct {
		Items []editTransactionDTO `json:"items"`
	}](t, body)
	found := false
	for _, it := range list.Items {
		if it.ID == refund.ID {
			found = true
			if it.AmountCents != 20000 {
				t.Fatalf("conflicting edit should not change amount: %+v", it)
			}
		}
	}
	if !found {
		t.Fatalf("refund missing after failed edit")
	}

	// 改挂到另一笔原付款且不传 itemId 时，自动同步归属物品并迁移调价
	setItemConfirmedTotal(t, env, base, owner.Token, item1, 480000)
	resp, body = env.doJSON(http.MethodPatch, base+"/transactions/"+refund.ID, owner.Token, map[string]any{
		"originalTransactionId": exp2.ID,
	})
	assertStatus(t, "change refund original", resp, body, http.StatusOK)
	moved := decodeBody[editTransactionDTO](t, body)
	if moved.OriginalTransactionID != exp2.ID || moved.ItemID != item2 {
		t.Fatalf("refund original sync failed: %+v", moved)
	}
	assertItemTotal(t, env, base, owner.Token, item1, 500000)
	assertItemTotal(t, env, base, owner.Token, item2, 480000)

	// 删除退款恢复新物品成交价，再次删除也不会改写被手工改过的物品价
	resp, body = env.doJSON(http.MethodDelete, base+"/transactions/"+refund.ID, owner.Token, nil)
	assertStatus(t, "delete moved refund", resp, body, http.StatusOK)
	assertItemTotal(t, env, base, owner.Token, item2, 500000)
}
