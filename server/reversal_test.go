package main_test

import (
	"net/http"
	"strings"
	"testing"
)

type reversalRowBudget struct {
	NetPaidCents          int64  `json:"netPaidCents"`
	PendingRefundCents    int64  `json:"pendingRefundCents"`
	ExpectedTotalCents    *int64 `json:"expectedTotalCents"`
	RemainingReserveCents int64  `json:"remainingReserveCents"`
}

type reversalBudget struct {
	NetPaidCents             int64                        `json:"netPaidCents"`
	PendingRefundCents       int64                        `json:"pendingRefundCents"`
	RemainingReserveCents    int64                        `json:"remainingReserveCents"`
	ProjectedFinalSpendCents int64                        `json:"projectedFinalSpendCents"`
	Rows                     map[string]reversalRowBudget `json:"rows"`
	ContractRows             map[string]reversalRowBudget `json:"contractRows"`
}

func getReversalBudget(t *testing.T, env *testEnv, projectID, token string) reversalBudget {
	t.Helper()
	resp, body := env.doJSON(http.MethodGet, "/api/renovation/v1/projects/"+projectID+"/budget", token, nil)
	assertStatus(t, "get budget", resp, body, http.StatusOK)
	return decodeBody[reversalBudget](t, body)
}

type txDTO struct {
	ID             string `json:"id"`
	Status         string `json:"status"`
	AmountCents    int64  `json:"amountCents"`
	ReversedByName string `json:"reversedByName"`
	ReverseReason  string `json:"reverseReason"`
}

type changeDTO struct {
	ID           string `json:"id"`
	Status       string `json:"status"`
	VoidedByName string `json:"voidedByName"`
	VoidReason   string `json:"voidReason"`
}

type contractDTO struct {
	ID           string      `json:"id"`
	Status       string      `json:"status"`
	VoidedByName string      `json:"voidedByName"`
	VoidReason   string      `json:"voidReason"`
	Changes      []changeDTO `json:"changes"`
}

func createReversalItem(t *testing.T, env *testEnv, projectID, token, name string) string {
	t.Helper()
	resp, body := env.doJSON(http.MethodPost, "/api/renovation/v1/projects/"+projectID+"/items", token, map[string]any{
		"name":        name,
		"source":      "self_buy",
		"budgetCents": 599900,
	})
	assertStatus(t, "create item "+name, resp, body, http.StatusCreated)
	item := decodeBody[struct {
		ID string `json:"id"`
	}](t, body)
	return item.ID
}

func countAuditAction(t *testing.T, env *testEnv, projectID, token, action string) int {
	t.Helper()
	resp, body := env.doJSON(http.MethodGet, "/api/renovation/v1/projects/"+projectID+"/audit-logs", token, nil)
	assertStatus(t, "list audit logs", resp, body, http.StatusOK)
	res := decodeBody[struct {
		Items []struct {
			Action string `json:"action"`
			Detail string `json:"detail"`
		} `json:"items"`
	}](t, body)
	n := 0
	for _, it := range res.Items {
		if it.Action == action {
			n++
		}
	}
	return n
}

func TestM7TransactionReversalKeepsAuditAndRestoresPriceDrop(t *testing.T) {
	env := startTestEnv(t, "")
	defer env.close()
	owner := env.registerAndLogin("rev_owner@example.test", "Pass123456!", "冲正业主")
	projectID := createProjectForTest(t, env, owner.Token, "财务冲正项目")
	base := "/api/renovation/v1/projects/" + projectID
	itemID := createReversalItem(t, env, projectID, owner.Token, "洗衣机")

	resp, body := env.doJSON(http.MethodPatch, base+"/items/"+itemID, owner.Token, map[string]any{
		"confirmedTotalCents": 500000,
		"expectedRevision":    1,
	})
	assertStatus(t, "confirm item total", resp, body, http.StatusOK)

	// 支出 500 后冲正：记录保留、预算归零、审计一次、重复冲正幂等
	resp, body = env.doJSON(http.MethodPost, base+"/transactions", owner.Token, map[string]any{
		"itemId":       itemID,
		"txType":       "expense",
		"paymentStage": "deposit",
		"amountCents":  50000,
	})
	assertStatus(t, "create expense A", resp, body, http.StatusCreated)
	expA := decodeBody[txDTO](t, body)

	resp, body = env.doJSON(http.MethodPatch, base+"/transactions/"+expA.ID+"/reverse", owner.Token, map[string]any{"reason": "记错账"})
	assertStatus(t, "reverse expense A", resp, body, http.StatusOK)
	revA := decodeBody[txDTO](t, body)
	if revA.Status != "reversed" || revA.AmountCents != 50000 || revA.ReversedByName != "冲正业主" || revA.ReverseReason != "记错账" {
		t.Fatalf("unexpected reversed tx: %+v", revA)
	}
	b := getReversalBudget(t, env, projectID, owner.Token)
	if b.NetPaidCents != 0 || b.Rows[itemID].NetPaidCents != 0 {
		t.Fatalf("reversed expense should not count: %+v", b)
	}
	if n := countAuditAction(t, env, projectID, owner.Token, "void_transaction"); n != 1 {
		t.Fatalf("want 1 void_transaction audit, got %d", n)
	}

	resp, body = env.doJSON(http.MethodPatch, base+"/transactions/"+expA.ID+"/reverse", owner.Token, map[string]any{"reason": "重复点击"})
	assertStatus(t, "reverse expense A again", resp, body, http.StatusOK)
	if n := countAuditAction(t, env, projectID, owner.Token, "void_transaction"); n != 1 {
		t.Fatalf("idempotent reverse must not add audit, got %d", n)
	}

	// 已冲正支出的列表记录仍在
	resp, body = env.doJSON(http.MethodGet, base+"/transactions", owner.Token, nil)
	assertStatus(t, "list transactions", resp, body, http.StatusOK)
	list := decodeBody[struct {
		Items []txDTO `json:"items"`
	}](t, body)
	foundA := false
	for _, tx := range list.Items {
		if tx.ID == expA.ID && tx.Status == "reversed" {
			foundA = true
		}
	}
	if !foundA {
		t.Fatalf("reversed transaction should remain in list: %+v", list.Items)
	}

	// 已冲正支出不能再发起退款
	resp, body = env.doJSON(http.MethodPost, base+"/transactions", owner.Token, map[string]any{
		"txType":                "refund",
		"refundKind":            "cancel",
		"status":                "settled",
		"amountCents":           10000,
		"originalTransactionId": expA.ID,
	})
	assertStatus(t, "refund reversed expense", resp, body, http.StatusBadRequest)
	if !strings.Contains(string(body), "original_reversed") {
		t.Fatalf("expected original_reversed, got %s", string(body))
	}

	// 支出 4,500；确认总价 5,000
	resp, body = env.doJSON(http.MethodPost, base+"/transactions", owner.Token, map[string]any{
		"itemId":       itemID,
		"txType":       "expense",
		"paymentStage": "balance",
		"amountCents":  450000,
	})
	assertStatus(t, "create expense B", resp, body, http.StatusCreated)
	expB := decodeBody[txDTO](t, body)

	// 已到账降价退款 200，物品确认总价降到 4,800；冲正退款后恢复 5,000
	resp, body = env.doJSON(http.MethodPost, base+"/transactions", owner.Token, map[string]any{
		"itemId":                   itemID,
		"txType":                   "refund",
		"refundKind":               "price_drop",
		"status":                   "settled",
		"amountCents":              20000,
		"originalTransactionId":    expB.ID,
		"adjustItemConfirmedTotal": true,
	})
	assertStatus(t, "create price drop refund", resp, body, http.StatusCreated)
	drop := decodeBody[txDTO](t, body)
	b = getReversalBudget(t, env, projectID, owner.Token)
	if b.NetPaidCents != 430000 || b.Rows[itemID].ExpectedTotalCents == nil || *b.Rows[itemID].ExpectedTotalCents != 480000 {
		t.Fatalf("after price drop expect net 430000 / total 480000: %+v", b)
	}

	resp, body = env.doJSON(http.MethodPatch, base+"/transactions/"+drop.ID+"/reverse", owner.Token, map[string]any{"reason": "退款未实际发生"})
	assertStatus(t, "reverse price drop refund", resp, body, http.StatusOK)
	b = getReversalBudget(t, env, projectID, owner.Token)
	if b.NetPaidCents != 450000 || b.Rows[itemID].ExpectedTotalCents == nil || *b.Rows[itemID].ExpectedTotalCents != 500000 {
		t.Fatalf("reversing price drop should restore item total 500000: %+v", b)
	}

	// 待退退款冲正后不再计入待退，也不能再标记已到账
	resp, body = env.doJSON(http.MethodPost, base+"/transactions", owner.Token, map[string]any{
		"txType":                "refund",
		"refundKind":            "rebuy",
		"status":                "pending_refund",
		"amountCents":           10000,
		"originalTransactionId": expB.ID,
	})
	assertStatus(t, "create pending refund", resp, body, http.StatusCreated)
	pending := decodeBody[txDTO](t, body)
	resp, body = env.doJSON(http.MethodPatch, base+"/transactions/"+pending.ID+"/reverse", owner.Token, map[string]any{"reason": "撤销待退"})
	assertStatus(t, "reverse pending refund", resp, body, http.StatusOK)
	b = getReversalBudget(t, env, projectID, owner.Token)
	if b.PendingRefundCents != 0 || b.NetPaidCents != 450000 {
		t.Fatalf("reversed pending refund should disappear: %+v", b)
	}
	resp, body = env.doJSON(http.MethodPatch, base+"/transactions/"+pending.ID+"/settle", owner.Token, nil)
	assertStatus(t, "settle reversed refund", resp, body, http.StatusBadRequest)

	// 已冲正退款不计入累计退款上限：可再次全额退 4,500
	resp, body = env.doJSON(http.MethodPost, base+"/transactions", owner.Token, map[string]any{
		"txType":                "refund",
		"refundKind":            "cancel",
		"status":                "settled",
		"amountCents":           450000,
		"originalTransactionId": expB.ID,
	})
	assertStatus(t, "full refund after reversed refunds", resp, body, http.StatusCreated)
	full := decodeBody[txDTO](t, body)
	if got := getReversalBudget(t, env, projectID, owner.Token); got.NetPaidCents != 0 {
		t.Fatalf("full refund net mismatch: %+v", got)
	}

	// 存在未冲正退款时，不能冲正原支出
	resp, body = env.doJSON(http.MethodPatch, base+"/transactions/"+expB.ID+"/reverse", owner.Token, map[string]any{"reason": "先冲支出"})
	assertStatus(t, "reverse expense with live refund", resp, body, http.StatusConflict)
	if !strings.Contains(string(body), "transaction_has_refunds") {
		t.Fatalf("expected transaction_has_refunds, got %s", string(body))
	}
	// 先冲正退款，再冲正原支出成功
	resp, body = env.doJSON(http.MethodPatch, base+"/transactions/"+full.ID+"/reverse", owner.Token, map[string]any{})
	assertStatus(t, "reverse full refund", resp, body, http.StatusOK)
	resp, body = env.doJSON(http.MethodPatch, base+"/transactions/"+expB.ID+"/reverse", owner.Token, map[string]any{"reason": "取消付款"})
	assertStatus(t, "reverse expense after refund reversal", resp, body, http.StatusOK)
	b = getReversalBudget(t, env, projectID, owner.Token)
	if b.NetPaidCents != 0 || b.Rows[itemID].NetPaidCents != 0 {
		t.Fatalf("all reversed should leave net zero: %+v", b)
	}

	// CSV 导出保留冲正行并标注状态
	resp, body = env.doJSON(http.MethodGet, base+"/export/transactions.csv", owner.Token, nil)
	assertStatus(t, "export csv", resp, body, http.StatusOK)
	if !strings.Contains(string(body), "已冲正") {
		t.Fatalf("csv should contain 已冲正 status: %s", string(body))
	}

	// 原因过长拒绝
	resp, body = env.doJSON(http.MethodPatch, base+"/transactions/"+expA.ID+"/reverse", owner.Token, map[string]any{"reason": strings.Repeat("长", 201)})
	assertStatus(t, "reverse with overly long reason", resp, body, http.StatusBadRequest)
}

func TestM7ContractAndChangeVoidPreservePaidHistory(t *testing.T) {
	env := startTestEnv(t, "")
	defer env.close()
	owner := env.registerAndLogin("void_owner@example.test", "Pass123456!", "作废业主")
	projectID := createProjectForTest(t, env, owner.Token, "合同作废项目")
	base := "/api/renovation/v1/projects/" + projectID

	resp, body := env.doJSON(http.MethodPost, base+"/contracts", owner.Token, map[string]any{
		"title":           "整装合同",
		"category":        "装修合同",
		"baseAmountCents": 1000000,
	})
	assertStatus(t, "create contract", resp, body, http.StatusCreated)
	contract := decodeBody[contractDTO](t, body)

	createChange := func(title string, delta int64) string {
		resp, body := env.doJSON(http.MethodPost, base+"/contracts/"+contract.ID+"/changes", owner.Token, map[string]any{
			"title":      title,
			"deltaCents": delta,
		})
		assertStatus(t, "create change "+title, resp, body, http.StatusCreated)
		return decodeBody[changeDTO](t, body).ID
	}
	approvedID := createChange("增项一", 200000)
	pendingID := createChange("增项二", 100000)
	rejectedID := createChange("拒绝项", 50000)

	resp, body = env.doJSON(http.MethodPost, base+"/contracts/"+contract.ID+"/changes/"+approvedID+"/decide", owner.Token, map[string]any{"decision": "approved"})
	assertStatus(t, "approve change", resp, body, http.StatusOK)
	resp, body = env.doJSON(http.MethodPost, base+"/contracts/"+contract.ID+"/changes/"+rejectedID+"/decide", owner.Token, map[string]any{"decision": "rejected"})
	assertStatus(t, "reject change", resp, body, http.StatusOK)

	// 合同付款 6,000
	resp, body = env.doJSON(http.MethodPost, base+"/transactions", owner.Token, map[string]any{
		"contractId":   contract.ID,
		"paymentStage": "deposit",
		"amountCents":  600000,
	})
	assertStatus(t, "pay contract", resp, body, http.StatusCreated)
	payment := decodeBody[txDTO](t, body)

	b := getReversalBudget(t, env, projectID, owner.Token)
	if b.ProjectedFinalSpendCents != 1200000 || b.NetPaidCents != 600000 {
		t.Fatalf("contract baseline mismatch: %+v", b)
	}

	// 作废已批准变更单 -> 差额从预算移除
	resp, body = env.doJSON(http.MethodPost, base+"/contracts/"+contract.ID+"/changes/"+approvedID+"/void", owner.Token, map[string]any{"reason": "取消增项"})
	assertStatus(t, "void approved change", resp, body, http.StatusOK)
	voidedChange := decodeBody[changeDTO](t, body)
	if voidedChange.Status != "voided" || voidedChange.VoidedByName != "作废业主" || voidedChange.VoidReason != "取消增项" {
		t.Fatalf("unexpected voided change: %+v", voidedChange)
	}
	b = getReversalBudget(t, env, projectID, owner.Token)
	if b.ProjectedFinalSpendCents != 1000000 || b.ContractRows[contract.ID].ExpectedTotalCents == nil || *b.ContractRows[contract.ID].ExpectedTotalCents != 1000000 {
		t.Fatalf("voided change should remove delta: %+v", b)
	}
	if n := countAuditAction(t, env, projectID, owner.Token, "void_change"); n != 1 {
		t.Fatalf("want 1 void_change audit, got %d", n)
	}

	// 待审变更单可撤回
	resp, body = env.doJSON(http.MethodPost, base+"/contracts/"+contract.ID+"/changes/"+pendingID+"/void", owner.Token, map[string]any{})
	assertStatus(t, "withdraw pending change", resp, body, http.StatusOK)

	// 已拒绝变更单不能作废
	resp, body = env.doJSON(http.MethodPost, base+"/contracts/"+contract.ID+"/changes/"+rejectedID+"/void", owner.Token, map[string]any{})
	assertStatus(t, "void rejected change", resp, body, http.StatusConflict)
	if !strings.Contains(string(body), "change_rejected") {
		t.Fatalf("expected change_rejected, got %s", string(body))
	}

	// 再建一张待审变更单，作废合同时自动撤回
	pending2ID := createChange("待审增项", 80000)

	resp, body = env.doJSON(http.MethodPost, base+"/contracts/"+contract.ID+"/void", owner.Token, map[string]any{"reason": "更换装修公司"})
	assertStatus(t, "void contract", resp, body, http.StatusOK)
	voidedContract := decodeBody[contractDTO](t, body)
	if voidedContract.Status != "cancelled" || voidedContract.VoidedByName != "作废业主" || voidedContract.VoidReason != "更换装修公司" {
		t.Fatalf("unexpected voided contract: %+v", voidedContract)
	}
	autoVoided := false
	for _, ch := range voidedContract.Changes {
		if ch.ID == pending2ID {
			if ch.Status != "voided" || ch.VoidReason != "合同作废" {
				t.Fatalf("pending change should be auto voided: %+v", ch)
			}
			autoVoided = true
		}
	}
	if !autoVoided {
		t.Fatalf("expected auto-voided pending change in contract response: %+v", voidedContract.Changes)
	}
	b = getReversalBudget(t, env, projectID, owner.Token)
	if *b.ContractRows[contract.ID].ExpectedTotalCents != 0 || b.ContractRows[contract.ID].NetPaidCents != 600000 || b.ProjectedFinalSpendCents != 600000 {
		t.Fatalf("cancelled contract should have 0 expected but keep paid history: %+v", b)
	}

	// 作废合同后不能新增付款或变更单，但既有付款仍可退款
	resp, body = env.doJSON(http.MethodPost, base+"/transactions", owner.Token, map[string]any{
		"contractId":   contract.ID,
		"paymentStage": "balance",
		"amountCents":  100000,
	})
	assertStatus(t, "new expense on cancelled contract", resp, body, http.StatusConflict)
	if !strings.Contains(string(body), "contract_cancelled") {
		t.Fatalf("expected contract_cancelled, got %s", string(body))
	}
	resp, body = env.doJSON(http.MethodPost, base+"/contracts/"+contract.ID+"/changes", owner.Token, map[string]any{
		"title":      "作废后变更",
		"deltaCents": 10000,
	})
	assertStatus(t, "new change on cancelled contract", resp, body, http.StatusConflict)
	resp, body = env.doJSON(http.MethodPost, base+"/transactions", owner.Token, map[string]any{
		"txType":                "refund",
		"refundKind":            "cancel",
		"status":                "settled",
		"amountCents":           100000,
		"originalTransactionId": payment.ID,
	})
	assertStatus(t, "refund payment of cancelled contract", resp, body, http.StatusCreated)
	b = getReversalBudget(t, env, projectID, owner.Token)
	if b.ContractRows[contract.ID].NetPaidCents != 500000 || b.NetPaidCents != 500000 {
		t.Fatalf("refund on cancelled contract should keep net history: %+v", b)
	}

	// 重复作废合同幂等，不新增审计
	resp, body = env.doJSON(http.MethodPost, base+"/contracts/"+contract.ID+"/void", owner.Token, map[string]any{})
	assertStatus(t, "void contract again", resp, body, http.StatusOK)
	if n := countAuditAction(t, env, projectID, owner.Token, "void_contract"); n != 1 {
		t.Fatalf("idempotent void contract must not add audit, got %d", n)
	}
}

func TestM7ReversalPermissionsAndCrossProjectIsolation(t *testing.T) {
	s := setupDeleteTest(t)
	familyAdmin := s.env.registerAndLogin("rev_family_admin@example.test", "Pass123456!", "家人管理员")
	inviteRoleForTest(t, s.env, s.projectID, s.owner.Token, "family_admin", familyAdmin.Token)
	base := "/api/renovation/v1/projects/" + s.projectID

	itemID := createReversalItem(t, s.env, s.projectID, s.owner.Token, "权限测试物品")
	createTx := func(label string) string {
		resp, body := s.env.doJSON(http.MethodPost, base+"/transactions", s.owner.Token, map[string]any{
			"itemId":      itemID,
			"amountCents": 10000,
			"note":        label,
		})
		assertStatus(t, "create tx "+label, resp, body, http.StatusCreated)
		return decodeBody[txDTO](t, body).ID
	}
	createContract := func(label string) (string, string) {
		resp, body := s.env.doJSON(http.MethodPost, base+"/contracts", s.owner.Token, map[string]any{
			"title":           label,
			"baseAmountCents": 100000,
		})
		assertStatus(t, "create contract "+label, resp, body, http.StatusCreated)
		c := decodeBody[contractDTO](t, body)
		resp, body = s.env.doJSON(http.MethodPost, base+"/contracts/"+c.ID+"/changes", s.owner.Token, map[string]any{
			"title":      label + "变更",
			"deltaCents": 10000,
		})
		assertStatus(t, "create change "+label, resp, body, http.StatusCreated)
		return c.ID, decodeBody[changeDTO](t, body).ID
	}

	tx1, tx2 := createTx("业主流水"), createTx("家人流水")
	c1, ch1 := createContract("业主合同")
	c2, ch2 := createContract("家人合同")

	paths := map[string]string{
		"reverse tx":    base + "/transactions/" + tx1 + "/reverse",
		"void contract": base + "/contracts/" + c1 + "/void",
		"void change":   base + "/contracts/" + c1 + "/changes/" + ch1 + "/void",
	}
	methods := map[string]string{
		"reverse tx":    http.MethodPatch,
		"void contract": http.MethodPost,
		"void change":   http.MethodPost,
	}
	for name, path := range paths {
		for _, tc := range []struct {
			who  string
			tok  string
			want int
		}{
			{"collaborator", s.collab.Token, http.StatusForbidden},
			{"guest", s.guest.Token, http.StatusForbidden},
			{"outsider", s.outsider.Token, http.StatusNotFound},
		} {
			resp, body := s.env.doJSON(methods[name], path, tc.tok, map[string]any{"reason": "无权限"})
			assertStatus(t, tc.who+" cannot "+name, resp, body, tc.want)
		}
	}

	// 家人管理员可冲正流水、作废变更单和合同
	resp, body := s.env.doJSON(http.MethodPatch, base+"/transactions/"+tx2+"/reverse", familyAdmin.Token, map[string]any{"reason": "管理员冲正"})
	assertStatus(t, "family admin reverse tx", resp, body, http.StatusOK)
	resp, body = s.env.doJSON(http.MethodPost, base+"/contracts/"+c2+"/changes/"+ch2+"/void", familyAdmin.Token, map[string]any{})
	assertStatus(t, "family admin void change", resp, body, http.StatusOK)
	resp, body = s.env.doJSON(http.MethodPost, base+"/contracts/"+c2+"/void", familyAdmin.Token, map[string]any{})
	assertStatus(t, "family admin void contract", resp, body, http.StatusOK)

	// 业主同样可执行三类操作
	resp, body = s.env.doJSON(http.MethodPatch, base+"/transactions/"+tx1+"/reverse", s.owner.Token, map[string]any{})
	assertStatus(t, "owner reverse tx", resp, body, http.StatusOK)
	resp, body = s.env.doJSON(http.MethodPost, base+"/contracts/"+c1+"/changes/"+ch1+"/void", s.owner.Token, map[string]any{})
	assertStatus(t, "owner void change", resp, body, http.StatusOK)
	resp, body = s.env.doJSON(http.MethodPost, base+"/contracts/"+c1+"/void", s.owner.Token, map[string]any{})
	assertStatus(t, "owner void contract", resp, body, http.StatusOK)

	// 跨项目资源不可操作
	otherProject := createProjectForTest(t, s.env, s.owner.Token, "另一个项目")
	otherBase := "/api/renovation/v1/projects/" + otherProject
	resp, body = s.env.doJSON(http.MethodPost, otherBase+"/contracts", s.owner.Token, map[string]any{
		"title":           "别的合同",
		"baseAmountCents": 100000,
	})
	assertStatus(t, "create other contract", resp, body, http.StatusCreated)
	otherContract := decodeBody[contractDTO](t, body)
	otherItem := createReversalItem(t, s.env, otherProject, s.owner.Token, "别的物品")
	resp, body = s.env.doJSON(http.MethodPost, otherBase+"/transactions", s.owner.Token, map[string]any{
		"itemId":      otherItem,
		"amountCents": 10000,
	})
	assertStatus(t, "create other tx", resp, body, http.StatusCreated)
	otherTx := decodeBody[txDTO](t, body)

	resp, body = s.env.doJSON(http.MethodPatch, base+"/transactions/"+otherTx.ID+"/reverse", s.owner.Token, map[string]any{})
	assertStatus(t, "cross-project reverse tx", resp, body, http.StatusNotFound)
	resp, body = s.env.doJSON(http.MethodPost, base+"/contracts/"+otherContract.ID+"/void", s.owner.Token, map[string]any{})
	assertStatus(t, "cross-project void contract", resp, body, http.StatusNotFound)
	// 另一项目中新建变更单后用本项目路径作废
	resp, body = s.env.doJSON(http.MethodPost, otherBase+"/contracts/"+otherContract.ID+"/changes", s.owner.Token, map[string]any{
		"title":      "别的变更",
		"deltaCents": 10000,
	})
	assertStatus(t, "create other change", resp, body, http.StatusCreated)
	otherChange := decodeBody[changeDTO](t, body)
	resp, body = s.env.doJSON(http.MethodPost, base+"/contracts/"+otherContract.ID+"/changes/"+otherChange.ID+"/void", s.owner.Token, map[string]any{})
	assertStatus(t, "cross-project void change", resp, body, http.StatusNotFound)
}
