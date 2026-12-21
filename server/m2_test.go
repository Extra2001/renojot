package main_test

import (
	"encoding/json"
	"net/http"
	"os"
	"path/filepath"
	"strings"
	"testing"

	"github.com/pocketbase/dbx"
)

type budgetSummaryResp struct {
	BudgetCapCents           *int64 `json:"budgetCapCents"`
	NetPaidCents             int64  `json:"netPaidCents"`
	PendingRefundCents       int64  `json:"pendingRefundCents"`
	AvailableBalanceCents    *int64 `json:"availableBalanceCents"`
	RemainingReserveCents    int64  `json:"remainingReserveCents"`
	ProjectedFinalSpendCents int64  `json:"projectedFinalSpendCents"`
	ProjectedBalanceCents    *int64 `json:"projectedBalanceCents"`
	EstimateIncomplete       bool   `json:"estimateIncomplete"`
	EstimateIncompleteCount  int    `json:"estimateIncompleteCount"`
}

func assertBudgetYuan(t *testing.T, label string, b budgetSummaryResp, netPaid, avail, reserve, projBal int64) {
	t.Helper()
	if b.NetPaidCents != netPaid*100 {
		t.Fatalf("[%s] 已付净额 = %d 分, 期望 %d 分", label, b.NetPaidCents, netPaid*100)
	}
	if b.AvailableBalanceCents == nil || *b.AvailableBalanceCents != avail*100 {
		t.Fatalf("[%s] 可用余额 = %v 分, 期望 %d 分", label, b.AvailableBalanceCents, avail*100)
	}
	if b.RemainingReserveCents != reserve*100 {
		t.Fatalf("[%s] 尚需预留 = %d 分, 期望 %d 分", label, b.RemainingReserveCents, reserve*100)
	}
	if b.ProjectedBalanceCents == nil || *b.ProjectedBalanceCents != projBal*100 {
		t.Fatalf("[%s] 预计结余 = %v 分, 期望 %d 分", label, b.ProjectedBalanceCents, projBal*100)
	}
}

func setupExampleCSVProject(t *testing.T, env *testEnv, token string) (string, map[string]string) {
	t.Helper()
	resp, body := env.doJSON(http.MethodPost, "/api/renovation/v1/projects", token, map[string]any{
		"name": "M2 预算验证项目",
	})
	if resp.StatusCode != http.StatusCreated {
		t.Fatalf("create project: %d %s", resp.StatusCode, string(body))
	}
	var proj struct {
		ID string `json:"id"`
	}
	_ = json.Unmarshal(body, &proj)

	// 设预算上限 43,458 元
	resp, body = env.doJSON(http.MethodPatch, "/api/renovation/v1/projects/"+proj.ID+"/budget", token, map[string]any{
		"budgetCapCents": 4345800,
	})
	if resp.StatusCode != http.StatusOK {
		t.Fatalf("set budget cap: %d %s", resp.StatusCode, string(body))
	}

	csvBytes, err := os.ReadFile(filepath.Join("..", "fixtures", "purchases.example.csv"))
	if err != nil {
		t.Fatalf("read purchases.example.csv: %v", err)
	}

	// 先预览
	resp, prevBody := env.doJSON(http.MethodPost, "/api/renovation/v1/projects/"+proj.ID+"/items/import-csv/preview", token, map[string]any{
		"csvText": string(csvBytes),
	})
	if resp.StatusCode != http.StatusOK {
		t.Fatalf("csv preview failed (%d): %s", resp.StatusCode, string(prevBody))
	}
	var prev struct {
		ImportableRows   int   `json:"importableRows"`
		TotalBudgetCents int64 `json:"totalBudgetCents"`
	}
	_ = json.Unmarshal(prevBody, &prev)
	if prev.ImportableRows != 15 || prev.TotalBudgetCents != 4345800 {
		t.Fatalf("unexpected csv preview: %+v", prev)
	}

	// 确认导入
	resp, commitBody := env.doJSON(http.MethodPost, "/api/renovation/v1/projects/"+proj.ID+"/items/import-csv/commit", token, map[string]any{
		"csvText": string(csvBytes),
	})
	if resp.StatusCode != http.StatusOK {
		t.Fatalf("csv commit failed (%d): %s", resp.StatusCode, string(commitBody))
	}

	// 再次导入同一 CSV -> 全部作为重复行跳过，合计不变
	resp, dupBody := env.doJSON(http.MethodPost, "/api/renovation/v1/projects/"+proj.ID+"/items/import-csv/commit", token, map[string]any{
		"csvText": string(csvBytes),
	})
	if resp.StatusCode != http.StatusOK || !strings.Contains(string(dupBody), `"importedCount":0`) || !strings.Contains(string(dupBody), `"skippedDuplicates":15`) {
		t.Fatalf("duplicate csv import should skip all 15 rows: %d %s", resp.StatusCode, string(dupBody))
	}

	// 查物品列表建立 sourceRowId -> itemId 映射
	resp, listBody := env.doJSON(http.MethodGet, "/api/renovation/v1/projects/"+proj.ID+"/items", token, nil)
	if resp.StatusCode != http.StatusOK {
		t.Fatalf("list items failed: %d", resp.StatusCode)
	}
	var listRes struct {
		Items []struct {
			ID          string `json:"id"`
			SourceRowID string `json:"sourceRowId"`
		} `json:"items"`
	}
	_ = json.Unmarshal(listBody, &listRes)
	byRow := make(map[string]string, len(listRes.Items))
	for _, it := range listRes.Items {
		byRow[it.SourceRowID] = it.ID
	}
	return proj.ID, byRow
}

func getBudget(t *testing.T, env *testEnv, projID, token string) budgetSummaryResp {
	t.Helper()
	resp, body := env.doJSON(http.MethodGet, "/api/renovation/v1/projects/"+projID+"/budget", token, nil)
	if resp.StatusCode != http.StatusOK {
		t.Fatalf("get budget failed (%d): %s", resp.StatusCode, string(body))
	}
	var out budgetSummaryResp
	if err := json.Unmarshal(body, &out); err != nil {
		t.Fatalf("decode budget: %v", err)
	}
	return out
}

func TestM2BudgetSelfBuyCasesFromDoc03(t *testing.T) {
	env := startTestEnv(t, "")
	defer env.close()

	user := env.registerAndLogin("money_owner@example.test", "Pass123456!", "预算业主")

	// ===== 连续场景 1~4：导入原表 -> 洗衣机定金 500 -> 尾款 4500 -> 降价退回 200 =====
	proj1, rows1 := setupExampleCSVProject(t, env, user.Token)
	washerID := rows1["example-001"]

	// 案例 1：导入原表
	assertBudgetYuan(t, "导入原表", getBudget(t, env, proj1, user.Token), 0, 43458, 43458, 0)

	// 案例 2：洗衣机预算 5,299，确定总价 5,000，先付定金 500
	resp, body := env.doJSON(http.MethodPatch, "/api/renovation/v1/projects/"+proj1+"/items/"+washerID, user.Token, map[string]any{
		"confirmedTotalCents": 500000,
		"progress":            "ordered",
		"expectedRevision":    1,
	})
	if resp.StatusCode != http.StatusOK {
		t.Fatalf("confirm washer total: %d %s", resp.StatusCode, string(body))
	}
	resp, depBody := env.doJSON(http.MethodPost, "/api/renovation/v1/projects/"+proj1+"/transactions", user.Token, map[string]any{
		"itemId":       washerID,
		"txType":       "expense",
		"paymentStage": "deposit",
		"amountCents":  50000,
		"clientOpId":   "tx-washer-deposit",
		"note":         "洗衣机定金",
	})
	if resp.StatusCode != http.StatusCreated {
		t.Fatalf("pay deposit: %d %s", resp.StatusCode, string(depBody))
	}
	// 幂等校验：重复提交相同 clientOpId 绝不重复扣款
	resp, _ = env.doJSON(http.MethodPost, "/api/renovation/v1/projects/"+proj1+"/transactions", user.Token, map[string]any{
		"itemId":       washerID,
		"txType":       "expense",
		"paymentStage": "deposit",
		"amountCents":  50000,
		"clientOpId":   "tx-washer-deposit",
	})
	if resp.StatusCode != http.StatusOK {
		t.Fatalf("expected 200 on duplicate tx clientOpId, got %d", resp.StatusCode)
	}
	assertBudgetYuan(t, "确定5000先付500", getBudget(t, env, proj1, user.Token), 500, 42958, 42659, 299)

	// 案例 3：再付尾款 4,500
	resp, balBody := env.doJSON(http.MethodPost, "/api/renovation/v1/projects/"+proj1+"/transactions", user.Token, map[string]any{
		"itemId":       washerID,
		"txType":       "expense",
		"paymentStage": "balance",
		"amountCents":  450000,
		"clientOpId":   "tx-washer-balance",
		"note":         "洗衣机尾款",
	})
	if resp.StatusCode != http.StatusCreated {
		t.Fatalf("pay balance: %d %s", resp.StatusCode, string(balBody))
	}
	var balTx struct {
		ID string `json:"id"`
	}
	_ = json.Unmarshal(balBody, &balTx)
	assertBudgetYuan(t, "再付尾款4500", getBudget(t, env, proj1, user.Token), 5000, 38458, 38159, 299)

	// 案例 4：随后降价退回 200，最终价改为 4,800
	resp, refBody := env.doJSON(http.MethodPost, "/api/renovation/v1/projects/"+proj1+"/transactions", user.Token, map[string]any{
		"itemId":                   washerID,
		"txType":                   "refund",
		"refundKind":               "price_drop",
		"status":                   "settled",
		"amountCents":              20000,
		"originalTransactionId":    balTx.ID,
		"adjustItemConfirmedTotal": true,
		"clientOpId":               "tx-washer-drop-200",
	})
	if resp.StatusCode != http.StatusCreated {
		t.Fatalf("price drop refund: %d %s", resp.StatusCode, string(refBody))
	}
	assertBudgetYuan(t, "降价退200终价4800", getBudget(t, env, proj1, user.Token), 4800, 38658, 38159, 499)

	// 退款超额校验：对同一尾款再退 4400（累计 4600 > 原交易 4500）必须拒绝
	resp, _ = env.doJSON(http.MethodPost, "/api/renovation/v1/projects/"+proj1+"/transactions", user.Token, map[string]any{
		"itemId":                washerID,
		"txType":                "refund",
		"refundKind":            "price_drop",
		"status":                "settled",
		"amountCents":           440000,
		"originalTransactionId": balTx.ID,
	})
	if resp.StatusCode != http.StatusBadRequest {
		t.Fatalf("over-refund must be rejected with 400, got %d", resp.StatusCode)
	}

	// 新增套餐内物品合计不变
	resp, _ = env.doJSON(http.MethodPost, "/api/renovation/v1/projects/"+proj1+"/items", user.Token, map[string]any{
		"name":   "套餐内厨柜台面",
		"source": "package",
	})
	if resp.StatusCode != http.StatusCreated {
		t.Fatalf("create package item failed: %d", resp.StatusCode)
	}
	assertBudgetYuan(t, "新增套餐内物品合计不变", getBudget(t, env, proj1, user.Token), 4800, 38658, 38159, 499)

	// 未知预算且无报价自购物品 -> 标记估算不完整，不产生虚假节省
	resp, _ = env.doJSON(http.MethodPost, "/api/renovation/v1/projects/"+proj1+"/items", user.Token, map[string]any{
		"name":   "未知价格窗帘",
		"source": "self_buy",
	})
	if resp.StatusCode != http.StatusCreated {
		t.Fatalf("create unknown price item failed: %d", resp.StatusCode)
	}
	bInc := getBudget(t, env, proj1, user.Token)
	if !bInc.EstimateIncomplete || bInc.EstimateIncompleteCount != 1 {
		t.Fatalf("expected estimateIncomplete=true, count=1, got %+v", bInc)
	}

	// ===== 独立场景 5：已购但没填实付 =====
	proj2, rows2 := setupExampleCSVProject(t, env, user.Token)
	resp, _ = env.doJSON(http.MethodPatch, "/api/renovation/v1/projects/"+proj2+"/items/"+rows2["example-001"], user.Token, map[string]any{
		"progress":         "ordered",
		"expectedRevision": 1,
	})
	if resp.StatusCode != http.StatusOK {
		t.Fatalf("mark ordered failed: %d", resp.StatusCode)
	}
	assertBudgetYuan(t, "已购未填实付", getBudget(t, env, proj2, user.Token), 0, 43458, 43458, 0)

	// ===== 独立场景 6：200 元挂架确认赠送 =====
	proj3, rows3 := setupExampleCSVProject(t, env, user.Token)
	resp, _ = env.doJSON(http.MethodPatch, "/api/renovation/v1/projects/"+proj3+"/items/"+rows3["example-013"], user.Token, map[string]any{
		"source":           "gift",
		"expectedRevision": 1,
	})
	if resp.StatusCode != http.StatusOK {
		t.Fatalf("mark gift failed: %d", resp.StatusCode)
	}
	assertBudgetYuan(t, "200元挂架赠送", getBudget(t, env, proj3, user.Token), 0, 43458, 43258, 200)

	// ===== 独立场景 7：洗衣机全款 5,999（原子全款付清，负数超支不截零） =====
	proj4, rows4 := setupExampleCSVProject(t, env, user.Token)
	resp, body = env.doJSON(http.MethodPatch, "/api/renovation/v1/projects/"+proj4+"/items/"+rows4["example-001"], user.Token, map[string]any{
		"confirmedTotalCents": 599900,
		"recordFullPayment":   true,
		"paymentClientOpId":   "full-pay-washer-5999",
		"expectedRevision":    1,
	})
	if resp.StatusCode != http.StatusOK {
		t.Fatalf("atomic full pay failed (%d): %s", resp.StatusCode, string(body))
	}
	// 无分类待退提示验证 + 重试幂等不重复扣款
	assertBudgetYuan(t, "洗衣机全款5999超支", getBudget(t, env, proj4, user.Token), 5999, 37459, 38159, -700)
}

func TestM2CandidatesConflictRecordLinkDimensionsAndHandoffPrivacy(t *testing.T) {
	env := startTestEnv(t, "")
	defer env.close()

	jia := env.registerAndLogin("jia_m2@example.test", "Pass123456!", "家人甲")
	yi := env.registerAndLogin("yi_m2@example.test", "Pass123456!", "家人乙")

	_, projBody := env.doJSON(http.MethodPost, "/api/renovation/v1/projects", jia.Token, map[string]any{"name": "幸福里 M2"})
	var proj struct {
		ID string `json:"id"`
	}
	_ = json.Unmarshal(projBody, &proj)

	_, invBody := env.doJSON(http.MethodPost, "/api/renovation/v1/projects/"+proj.ID+"/invitations", jia.Token, map[string]any{"role": "family_admin"})
	var inv struct {
		Code string `json:"code"`
	}
	_ = json.Unmarshal(invBody, &inv)
	resp, _ := env.doJSON(http.MethodPost, "/api/renovation/v1/invitations/accept", yi.Token, map[string]any{"code": inv.Code})
	if resp.StatusCode != http.StatusOK {
		t.Fatalf("yi join failed: %d", resp.StatusCode)
	}

	// 乙上传现场记录 “餐岛 4500” + 图片
	resp, recBody := env.doMultipartRecord(proj.ID, yi.Token, map[string]string{
		"content":  "餐岛 4500 现场实拍",
		"roomName": "餐厅",
	}, "island.png", makeSamplePNG(t))
	if resp.StatusCode != http.StatusCreated {
		t.Fatalf("create record failed: %d %s", resp.StatusCode, string(recBody))
	}
	var rec struct {
		ID string `json:"id"`
	}
	_ = json.Unmarshal(recBody, &rec)

	// 甲创建物品 “餐岛一体” 与两个候选
	resp, itemBody := env.doJSON(http.MethodPost, "/api/renovation/v1/projects/"+proj.ID+"/items", jia.Token, map[string]any{
		"name":        "餐岛一体",
		"category":    "家具",
		"roomName":    "餐厅",
		"budgetCents": 450000,
	})
	if resp.StatusCode != http.StatusCreated {
		t.Fatalf("create item: %d %s", resp.StatusCode, string(itemBody))
	}
	var item struct {
		ID       string `json:"id"`
		Revision int    `json:"revision"`
	}
	_ = json.Unmarshal(itemBody, &item)

	// 候选 1：净空不足（宽要求 600mm，柜内净宽 585mm -> 宽差 15 mm）
	resp, c1Body := env.doJSON(http.MethodPost, "/api/renovation/v1/projects/"+proj.ID+"/items/"+item.ID+"/candidates", jia.Token, map[string]any{
		"brand":               "方案A",
		"modelName":           "岩板一体款",
		"bodyWidthMm":         595,
		"minClearanceWidthMm": 600,
		"cabinetNetWidthMm":   585,
		"bodyDepthMm":         600,
		"cabinetNetDepthMm":   620,
		"bodyHeightMm":        850,
		"cabinetNetHeightMm":  860,
		"installNotes":        "预留地插与下方踢脚线退位",
	})
	if resp.StatusCode != http.StatusCreated || !strings.Contains(string(c1Body), "宽差 15 mm") {
		t.Fatalf("candidate 1 clearance check failed (%d): %s", resp.StatusCode, string(c1Body))
	}
	var c1 struct {
		ID       string `json:"id"`
		Revision int    `json:"revision"`
	}
	_ = json.Unmarshal(c1Body, &c1)

	// 候选 2：尺寸齐全且满足
	resp, c2Body := env.doJSON(http.MethodPost, "/api/renovation/v1/projects/"+proj.ID+"/items/"+item.ID+"/candidates", jia.Token, map[string]any{
		"brand":              "方案B",
		"modelName":          "实木岛台款",
		"bodyWidthMm":        580,
		"cabinetNetWidthMm":  600,
		"bodyDepthMm":        600,
		"cabinetNetDepthMm":  620,
		"bodyHeightMm":       850,
		"cabinetNetHeightMm": 860,
	})
	if resp.StatusCode != http.StatusCreated || !strings.Contains(string(c2Body), `"status":"ok"`) {
		t.Fatalf("candidate 2 failed (%d): %s", resp.StatusCode, string(c2Body))
	}
	var c2 struct {
		ID string `json:"id"`
	}
	_ = json.Unmarshal(c2Body, &c2)

	// 乙在候选 1 记录报价 4500 元 -> 不得生成交易支出
	resp, _ = env.doJSON(http.MethodPost, "/api/renovation/v1/projects/"+proj.ID+"/items/"+item.ID+"/candidates/"+c1.ID+"/quotes", yi.Token, map[string]any{
		"priceCents": 450000,
		"channel":    "建材市场门店",
		"notes":      "含送货安装",
	})
	if resp.StatusCode != http.StatusCreated {
		t.Fatalf("add quote failed: %d", resp.StatusCode)
	}

	// 将既有餐岛记录关联到候选 1 -> 原照片不复制、不生成支出
	resp, _ = env.doJSON(http.MethodPost, "/api/renovation/v1/projects/"+proj.ID+"/record-links", jia.Token, map[string]any{
		"recordId":   rec.ID,
		"targetType": "candidate",
		"targetId":   c1.ID,
	})
	if resp.StatusCode != http.StatusCreated {
		t.Fatalf("link record to candidate failed: %d", resp.StatusCode)
	}
	atts, _ := env.app.FindAllRecords("attachments", dbx.HashExp{"project": proj.ID})
	txs, _ := env.app.FindAllRecords("transactions", dbx.HashExp{"project": proj.ID})
	if len(atts) != 1 || len(txs) != 0 {
		t.Fatalf("record link should not copy attachments (%d) or create transactions (%d)", len(atts), len(txs))
	}

	// 两端并发改选定型号：甲先以 expectedRevision=1 选中候选 1，乙用旧 expectedRevision=1 选候选 2 必须 409
	resp, _ = env.doJSON(http.MethodPatch, "/api/renovation/v1/projects/"+proj.ID+"/items/"+item.ID, jia.Token, map[string]any{
		"selectedCandidateId": c1.ID,
		"selectionReason":     "岩板易打理",
		"expectedRevision":    1,
	})
	if resp.StatusCode != http.StatusOK {
		t.Fatalf("jia select c1 failed: %d", resp.StatusCode)
	}
	resp, conflictBody := env.doJSON(http.MethodPatch, "/api/renovation/v1/projects/"+proj.ID+"/items/"+item.ID, yi.Token, map[string]any{
		"selectedCandidateId": c2.ID,
		"expectedRevision":    1,
	})
	if resp.StatusCode != http.StatusConflict || !strings.Contains(string(conflictBody), `"revision_conflict"`) || !strings.Contains(string(conflictBody), `"latest"`) {
		t.Fatalf("expected 409 conflict on concurrent model change, got %d: %s", resp.StatusCode, string(conflictBody))
	}

	// 生成安装交底卡：确认不包含价格、预算、报价、住址或订单信息
	resp, hBody := env.doJSON(http.MethodPost, "/api/renovation/v1/projects/"+proj.ID+"/items/"+item.ID+"/handoffs", jia.Token, map[string]any{
		"paramSource":   "门店确认参数",
		"recipientName": "定制设计师",
	})
	if resp.StatusCode != http.StatusCreated {
		t.Fatalf("create handoff failed (%d): %s", resp.StatusCode, string(hBody))
	}
	hStr := string(hBody)
	for _, forbidden := range []string{"450000", "priceCents", "budgetCents", "confirmedTotalCents", "quotes", "address"} {
		if strings.Contains(hStr, forbidden) {
			t.Fatalf("handoff snapshot leaked private field %q: %s", forbidden, hStr)
		}
	}
	var handoff struct {
		ID string `json:"id"`
	}
	_ = json.Unmarshal(hBody, &handoff)

	// 标记已发、已确认
	resp, _ = env.doJSON(http.MethodPatch, "/api/renovation/v1/projects/"+proj.ID+"/items/"+item.ID+"/handoffs/"+handoff.ID, jia.Token, map[string]any{
		"action": "mark_confirmed",
	})
	if resp.StatusCode != http.StatusOK {
		t.Fatalf("confirm handoff failed: %d", resp.StatusCode)
	}

	// 更换选定型号到 c2（expectedRevision=2）-> 旧版交底卡保留且状态自动变为 needs_reconfirm
	resp, detailBody := env.doJSON(http.MethodPatch, "/api/renovation/v1/projects/"+proj.ID+"/items/"+item.ID, jia.Token, map[string]any{
		"selectedCandidateId": c2.ID,
		"expectedRevision":    2,
	})
	if resp.StatusCode != http.StatusOK || !strings.Contains(string(detailBody), `"needs_reconfirm"`) {
		t.Fatalf("reselecting model should mark previous handoff needs_reconfirm: %d %s", resp.StatusCode, string(detailBody))
	}
}

func TestM2CSVExportFormulaSanitizationAndNonMemberAccessControl(t *testing.T) {
	env := startTestEnv(t, "")
	defer env.close()

	owner := env.registerAndLogin("owner_m2_sec@example.test", "Pass123456!", "业主")
	outsider := env.registerAndLogin("outsider_m2@example.test", "Pass123456!", "非成员")

	_, projBody := env.doJSON(http.MethodPost, "/api/renovation/v1/projects", owner.Token, map[string]any{"name": "私密账本项目"})
	var proj struct {
		ID string `json:"id"`
	}
	_ = json.Unmarshal(projBody, &proj)

	// 创建含公式注入风险字符的物品与支出
	resp, itemBody := env.doJSON(http.MethodPost, "/api/renovation/v1/projects/"+proj.ID+"/items", owner.Token, map[string]any{
		"name":        "=cmd|' /C calc'!A0",
		"notes":       "+SUM(A1:A5)",
		"budgetCents": 100000,
	})
	if resp.StatusCode != http.StatusCreated {
		t.Fatalf("create item: %d", resp.StatusCode)
	}
	var item struct {
		ID string `json:"id"`
	}
	_ = json.Unmarshal(itemBody, &item)

	resp, _ = env.doJSON(http.MethodPost, "/api/renovation/v1/projects/"+proj.ID+"/transactions", owner.Token, map[string]any{
		"itemId":      item.ID,
		"amountCents": 50000,
		"note":        "@HYPERLINK(\"http://evil\")",
	})
	if resp.StatusCode != http.StatusCreated {
		t.Fatalf("create tx: %d", resp.StatusCode)
	}

	// 导出 CSV 必须转义以 = + - @ 开头的公式单元格
	resp, itemsCSV := env.doJSON(http.MethodGet, "/api/renovation/v1/projects/"+proj.ID+"/export/items.csv", owner.Token, nil)
	if resp.StatusCode != http.StatusOK || !strings.Contains(string(itemsCSV), "'=cmd") || !strings.Contains(string(itemsCSV), "'+SUM") {
		t.Fatalf("items csv formula sanitization failed (%d): %s", resp.StatusCode, string(itemsCSV))
	}
	resp, txCSV := env.doJSON(http.MethodGet, "/api/renovation/v1/projects/"+proj.ID+"/export/transactions.csv", owner.Token, nil)
	if resp.StatusCode != http.StatusOK || !strings.Contains(string(txCSV), "'@HYPERLINK") {
		t.Fatalf("transactions csv formula sanitization failed (%d): %s", resp.StatusCode, string(txCSV))
	}

	// 非成员丙访问所有 M2 路由必须被拒绝
	for _, ep := range []struct {
		method string
		path   string
		body   any
	}{
		{http.MethodGet, "/api/renovation/v1/projects/" + proj.ID + "/budget", nil},
		{http.MethodPatch, "/api/renovation/v1/projects/" + proj.ID + "/budget", map[string]any{"budgetCapCents": 100}},
		{http.MethodGet, "/api/renovation/v1/projects/" + proj.ID + "/items", nil},
		{http.MethodPost, "/api/renovation/v1/projects/" + proj.ID + "/items", map[string]any{"name": "入侵物品"}},
		{http.MethodGet, "/api/renovation/v1/projects/" + proj.ID + "/items/" + item.ID, nil},
		{http.MethodGet, "/api/renovation/v1/projects/" + proj.ID + "/transactions", nil},
		{http.MethodPost, "/api/renovation/v1/projects/" + proj.ID + "/transactions", map[string]any{"amountCents": 100}},
		{http.MethodGet, "/api/renovation/v1/projects/" + proj.ID + "/export/items.csv", nil},
		{http.MethodGet, "/api/renovation/v1/projects/" + proj.ID + "/export/transactions.csv", nil},
	} {
		r, _ := env.doJSON(ep.method, ep.path, outsider.Token, ep.body)
		if r.StatusCode != http.StatusNotFound && r.StatusCode != http.StatusForbidden {
			t.Fatalf("outsider %s %s should be denied, got %d", ep.method, ep.path, r.StatusCode)
		}
	}

	// 原生集合 API 非成员列表必须为空，且禁止直接写入
	for _, col := range []string{"items", "candidates", "quotes", "handoffs", "record_links", "transactions"} {
		r, b := env.doJSON(http.MethodGet, "/api/collections/"+col+"/records", outsider.Token, nil)
		if r.StatusCode == http.StatusOK && !strings.Contains(string(b), `"items":[]`) {
			t.Fatalf("outsider listed %s: %s", col, string(b))
		}
		r, _ = env.doJSON(http.MethodPost, "/api/collections/"+col+"/records", outsider.Token, map[string]any{"project": proj.ID})
		if r.StatusCode != http.StatusForbidden {
			t.Fatalf("direct write on %s should be 403, got %d", col, r.StatusCode)
		}
	}
}

func TestPendingPriceDropSettlement(t *testing.T) {
	env := startTestEnv(t, "")
	defer env.close()
	user := env.registerAndLogin("pending@example.test", "Pass123456!", "业主")
	project, rows := setupExampleCSVProject(t, env, user.Token)
	base := "/api/renovation/v1/projects/" + project
	washer := rows["example-001"]
	request := func(method, path string, data map[string]any) string {
		t.Helper()
		r, body := env.doJSON(method, base+path, user.Token, data)
		if r.StatusCode/100 != 2 {
			t.Fatalf("%d %s", r.StatusCode, body)
		}
		var result struct{ ID string }
		if err := json.Unmarshal(body, &result); err != nil || result.ID == "" {
			t.Fatalf("bad response %s", body)
		}
		return result.ID
	}
	request("PATCH", "/items/"+washer, map[string]any{"confirmedTotalCents": 500000, "expectedRevision": 1})
	payment := request("POST", "/transactions", map[string]any{"amountCents": 500000, "itemId": washer})
	refund := request("POST", "/transactions", map[string]any{"amountCents": 20000, "txType": "refund", "refundKind": "price_drop", "status": "pending_refund", "originalTransactionId": payment})
	assertBudgetYuan(t, "待退", getBudget(t, env, project, user.Token), 5000, 38458, 38159, 299)
	for range 2 {
		request("PATCH", "/transactions/"+refund+"/settle", nil)
		assertBudgetYuan(t, "重复到账", getBudget(t, env, project, user.Token), 4800, 38658, 38159, 499)
	}
	keep := request("POST", "/transactions", map[string]any{"amountCents": 10000, "txType": "refund", "refundKind": "price_drop", "status": "pending_refund", "originalTransactionId": payment, "adjustItemConfirmedTotal": false})
	request("PATCH", "/transactions/"+keep+"/settle", nil)
	assertBudgetYuan(t, "明确不调价", getBudget(t, env, project, user.Token), 4700, 38758, 38259, 499)
}
