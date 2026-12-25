package main_test

import (
	"encoding/json"
	"fmt"
	"net/http"
	"strings"
	"testing"
	"time"
)

func TestM3FullHouseBudgetContractsAndApprovedChangeOnce(t *testing.T) {
	env := startTestEnv(t, "")
	defer env.close()

	owner := env.registerAndLogin("fullhouse@example.test", "Pass123456!", "全屋业主")
	projID, _ := setupExampleCSVProject(t, env, owner.Token)

	// 设置全屋预算上限 215,000 元
	resp, _ := env.doJSON(http.MethodPatch, "/api/renovation/v1/projects/"+projID+"/budget", owner.Token, map[string]any{
		"budgetCapCents": 21500000,
	})
	if resp.StatusCode != http.StatusOK {
		t.Fatalf("set full-house cap failed: %d", resp.StatusCode)
	}

	// 合同 156,000 元（含 15,000 元软装额度）
	resp, c1Body := env.doJSON(http.MethodPost, "/api/renovation/v1/projects/"+projID+"/contracts", owner.Token, map[string]any{
		"title":                        "整装施工合同",
		"vendorName":                   "示例装修公司",
		"category":                     "装修合同",
		"baseAmountCents":              15600000,
		"softFurnishingAllowanceCents": 1500000,
		"installments": []map[string]any{
			{"label": "开工首期款", "amountCents": 5000000, "dueStage": "原状与拆除"},
			{"label": "水电验收款", "amountCents": 5000000, "dueStage": "水电"},
		},
	})
	if resp.StatusCode != http.StatusCreated {
		t.Fatalf("create main contract failed (%d): %s", resp.StatusCode, string(c1Body))
	}
	var c1 struct {
		ID string `json:"id"`
	}
	_ = json.Unmarshal(c1Body, &c1)

	// 拆除合同 7,000 元
	resp, c2Body := env.doJSON(http.MethodPost, "/api/renovation/v1/projects/"+projID+"/contracts", owner.Token, map[string]any{
		"title":           "拆除清运合同",
		"category":        "拆除",
		"baseAmountCents": 700000,
	})
	if resp.StatusCode != http.StatusCreated {
		t.Fatalf("create demo contract failed (%d): %s", resp.StatusCode, string(c2Body))
	}

	// 验证 docs/03-money.md 全屋基线：
	// 合同 156,000 + 拆除 7,000 + 自购 43,458 = 206,458；上限 215,000 -> 预计结余 8,542；已付净额 0
	b := getBudget(t, env, projID, owner.Token)
	if b.NetPaidCents != 0 || b.ProjectedFinalSpendCents != 20645800 || b.ProjectedBalanceCents == nil || *b.ProjectedBalanceCents != 854200 {
		t.Fatalf("full-house baseline mismatch: %+v", b)
	}

	// 发起变更单：吊顶换品牌增项 +2,000 元（审批前保留原计划，不计入总额）
	resp, ch1Body := env.doJSON(http.MethodPost, "/api/renovation/v1/projects/"+projID+"/contracts/"+c1.ID+"/changes", owner.Token, map[string]any{
		"title":        "客厅吊顶石膏板升级",
		"originalPlan": "标准石膏板",
		"proposedPlan": "耐潮加厚石膏板",
		"reason":       "提升耐用度",
		"deltaCents":   200000,
	})
	if resp.StatusCode != http.StatusCreated {
		t.Fatalf("create change failed (%d): %s", resp.StatusCode, string(ch1Body))
	}
	var ch1 struct {
		ID string `json:"id"`
	}
	_ = json.Unmarshal(ch1Body, &ch1)

	bPending := getBudget(t, env, projID, owner.Token)
	if bPending.ProjectedFinalSpendCents != 20645800 {
		t.Fatalf("pending change should not affect total: %+v", bPending)
	}

	// 批准变更单 -> 差额仅计入对应合同一次（206,458 + 2,000 = 208,458，结余 6,542）
	resp, _ = env.doJSON(http.MethodPost, "/api/renovation/v1/projects/"+projID+"/contracts/"+c1.ID+"/changes/"+ch1.ID+"/decide", owner.Token, map[string]any{
		"decision": "approved",
	})
	if resp.StatusCode != http.StatusOK {
		t.Fatalf("approve change failed: %d", resp.StatusCode)
	}
	// 重复批准幂等：绝不二次加价
	resp, _ = env.doJSON(http.MethodPost, "/api/renovation/v1/projects/"+projID+"/contracts/"+c1.ID+"/changes/"+ch1.ID+"/decide", owner.Token, map[string]any{
		"decision": "approved",
	})
	if resp.StatusCode != http.StatusOK {
		t.Fatalf("idempotent approve failed: %d", resp.StatusCode)
	}
	bApproved := getBudget(t, env, projID, owner.Token)
	if bApproved.ProjectedFinalSpendCents != 20845800 || *bApproved.ProjectedBalanceCents != 654200 {
		t.Fatalf("approved change total mismatch: %+v", bApproved)
	}

	// 拒绝另一条增项 +5,000 -> 不影响预算
	_, ch2Body := env.doJSON(http.MethodPost, "/api/renovation/v1/projects/"+projID+"/contracts/"+c1.ID+"/changes", owner.Token, map[string]any{
		"title":      "拒绝测试增项",
		"deltaCents": 500000,
	})
	var ch2 struct {
		ID string `json:"id"`
	}
	_ = json.Unmarshal(ch2Body, &ch2)
	resp, _ = env.doJSON(http.MethodPost, "/api/renovation/v1/projects/"+projID+"/contracts/"+c1.ID+"/changes/"+ch2.ID+"/decide", owner.Token, map[string]any{
		"decision": "rejected",
	})
	if resp.StatusCode != http.StatusOK {
		t.Fatalf("reject change failed: %d", resp.StatusCode)
	}
	bAfterReject := getBudget(t, env, projID, owner.Token)
	if bAfterReject.ProjectedFinalSpendCents != 20845800 {
		t.Fatalf("rejected change changed total: %+v", bAfterReject)
	}

	// 付合同首期款 50,000 元 -> 已付净额 50,000，预计最终支出仍为 208,458
	resp, _ = env.doJSON(http.MethodPost, "/api/renovation/v1/projects/"+projID+"/transactions", owner.Token, map[string]any{
		"contractId":   c1.ID,
		"paymentStage": "milestone",
		"amountCents":  5000000,
		"note":         "开工首期款",
		"clientOpId":   "contract-pay-1",
	})
	if resp.StatusCode != http.StatusCreated {
		t.Fatalf("contract payment failed: %d", resp.StatusCode)
	}
	bAfterPay := getBudget(t, env, projID, owner.Token)
	if bAfterPay.NetPaidCents != 5000000 || bAfterPay.ProjectedFinalSpendCents != 20845800 || *bAfterPay.AvailableBalanceCents != 16500000 {
		t.Fatalf("after contract payment mismatch: %+v", bAfterPay)
	}
}

func TestM3SiteStagesSearchReinspectionAndTwoBatchPhotos(t *testing.T) {
	env := startTestEnv(t, "")
	defer env.close()

	owner := env.registerAndLogin("site_owner@example.test", "Pass123456!", "业主甲")
	foreman := env.registerAndLogin("foreman@example.test", "Pass123456!", "李工长")

	_, projBody := env.doJSON(http.MethodPost, "/api/renovation/v1/projects", owner.Token, map[string]any{"name": "施工验收项目"})
	var proj struct {
		ID string `json:"id"`
	}
	_ = json.Unmarshal(projBody, &proj)

	// 邀请工长（外部协作者）
	resp, invBody := env.doJSON(http.MethodPost, "/api/renovation/v1/projects/"+proj.ID+"/invitations", owner.Token, map[string]any{
		"role": "collaborator",
	})
	if resp.StatusCode != http.StatusCreated {
		t.Fatalf("create collaborator invite failed (%d): %s", resp.StatusCode, string(invBody))
	}
	var inv struct {
		Code string `json:"code"`
	}
	_ = json.Unmarshal(invBody, &inv)
	resp, _ = env.doJSON(http.MethodPost, "/api/renovation/v1/invitations/accept", foreman.Token, map[string]any{"code": inv.Code})
	if resp.StatusCode != http.StatusOK {
		t.Fatalf("foreman accept failed: %d", resp.StatusCode)
	}

	// 初始化 8 个默认阶段模板
	resp, stBody := env.doJSON(http.MethodPost, "/api/renovation/v1/projects/"+proj.ID+"/stages/init-defaults", owner.Token, nil)
	if resp.StatusCode != http.StatusOK || !strings.Contains(string(stBody), "水电") || !strings.Contains(string(stBody), "防水") {
		t.Fatalf("init default stages failed (%d): %s", resp.StatusCode, string(stBody))
	}

	// 上传「主卧 → 北墙 → 水电」封槽前照片（共享）+ 另一条无关房间记录
	pngBytes := makeSamplePNG(t)
	resp, beforeRecBody := env.doMultipartRecord(proj.ID, owner.Token, map[string]string{
		"content":    "主卧北墙水电封槽前管线留底",
		"roomName":   "主卧",
		"wallLabel":  "北墙",
		"stageName":  "水电",
		"visibility": "shared",
	}, "before_slot.png", pngBytes)
	if resp.StatusCode != http.StatusCreated {
		t.Fatalf("upload before record failed (%d): %s", resp.StatusCode, string(beforeRecBody))
	}
	var beforeRec struct {
		ID string `json:"id"`
	}
	_ = json.Unmarshal(beforeRecBody, &beforeRec)

	resp, _ = env.doJSON(http.MethodPost, "/api/renovation/v1/projects/"+proj.ID+"/records", owner.Token, map[string]any{
		"content":    "次卧南墙油工检查",
		"roomName":   "次卧",
		"wallLabel":  "南墙",
		"stageName":  "油工",
		"visibility": "shared",
	})
	if resp.StatusCode != http.StatusCreated {
		t.Fatalf("create other room record failed: %d", resp.StatusCode)
	}

	// 按「主卧 → 北墙 → 水电」查回封槽前照片
	resp, queryBody := env.doJSON(http.MethodGet, "/api/renovation/v1/projects/"+proj.ID+"/records?roomName=主卧&wallLabel=北墙&stageName=水电", owner.Token, nil)
	if resp.StatusCode != http.StatusOK || !strings.Contains(string(queryBody), "封槽前管线留底") || strings.Contains(string(queryBody), "次卧南墙") {
		t.Fatalf("room+wall+stage lookup failed (%d): %s", resp.StatusCode, string(queryBody))
	}

	// 1. 业主记录水电验收「不通过」
	resp, insBody := env.doJSON(http.MethodPost, "/api/renovation/v1/projects/"+proj.ID+"/inspections", owner.Token, map[string]any{
		"stageName":  "水电",
		"roomName":   "主卧",
		"wallLabel":  "北墙",
		"title":      "强弱电间距与锡箔纸包裹检查",
		"result":     "fail",
		"recordId":   beforeRec.ID,
		"visibility": "shared",
		"notes":      "交叉处未包锡箔纸",
	})
	if resp.StatusCode != http.StatusCreated {
		t.Fatalf("create inspection failed (%d): %s", resp.StatusCode, string(insBody))
	}
	var origIns struct {
		ID string `json:"id"`
	}
	_ = json.Unmarshal(insBody, &origIns)

	// 2. 转整改单并指派给李工长（携带整改前照片 beforeRec）
	resp, issBody := env.doJSON(http.MethodPost, "/api/renovation/v1/projects/"+proj.ID+"/issues", owner.Token, map[string]any{
		"inspectionId":   origIns.ID,
		"stageName":      "水电",
		"roomName":       "主卧",
		"wallLabel":      "北墙",
		"title":          "强弱电交叉处补包锡箔纸",
		"description":    "需满包 30cm 并拍照反馈",
		"assigneeId":     foreman.ID,
		"dueDate":        "2026-12-25",
		"beforeRecordId": beforeRec.ID,
		"visibility":     "shared",
	})
	if resp.StatusCode != http.StatusCreated {
		t.Fatalf("create issue failed (%d): %s", resp.StatusCode, string(issBody))
	}
	var iss struct {
		ID string `json:"id"`
	}
	_ = json.Unmarshal(issBody, &iss)

	// 3. 工长上传整改后照片记录，并提交整改反馈
	resp, afterRecBody := env.doMultipartRecord(proj.ID, foreman.Token, map[string]string{
		"content":   "已补包锡箔纸，请业主复验",
		"roomName":  "主卧",
		"wallLabel": "北墙",
		"stageName": "水电",
	}, "after_fix.png", pngBytes)
	if resp.StatusCode != http.StatusCreated {
		t.Fatalf("foreman upload after photo failed (%d): %s", resp.StatusCode, string(afterRecBody))
	}
	var afterRec struct {
		ID string `json:"id"`
	}
	_ = json.Unmarshal(afterRecBody, &afterRec)

	resp, fixBody := env.doJSON(http.MethodPatch, "/api/renovation/v1/projects/"+proj.ID+"/issues/"+iss.ID, foreman.Token, map[string]any{
		"action":        "submit_fix",
		"afterRecordId": afterRec.ID,
		"feedbackNote":  "现场已按要求补包完成",
	})
	if resp.StatusCode != http.StatusOK || !strings.Contains(string(fixBody), `"fixed_pending_verify"`) {
		t.Fatalf("foreman submit_fix failed (%d): %s", resp.StatusCode, string(fixBody))
	}

	// 工长越权尝试直接标记复验通过 -> 403 拒绝
	resp, _ = env.doJSON(http.MethodPatch, "/api/renovation/v1/projects/"+proj.ID+"/issues/"+iss.ID, foreman.Token, map[string]any{
		"action": "verify_pass",
	})
	if resp.StatusCode != http.StatusForbidden {
		t.Fatalf("foreman should not verify_pass, got %d", resp.StatusCode)
	}

	// 4. 业主复验通过 -> 保留整改前后两批照片，且原不通过验收记录不被覆盖
	resp, verifyBody := env.doJSON(http.MethodPatch, "/api/renovation/v1/projects/"+proj.ID+"/issues/"+iss.ID, owner.Token, map[string]any{
		"action":           "verify_pass",
		"reinspectionNote": "现场核验通过",
	})
	if resp.StatusCode != http.StatusOK {
		t.Fatalf("owner verify_pass failed (%d): %s", resp.StatusCode, string(verifyBody))
	}
	vStr := string(verifyBody)
	if !strings.Contains(vStr, `"verified"`) || !strings.Contains(vStr, beforeRec.ID) || !strings.Contains(vStr, afterRec.ID) {
		t.Fatalf("verified issue must retain BOTH before and after evidence: %s", vStr)
	}

	// 校验验收列表中原 fail 记录与新 reinspection pass 记录共存（旧证据未被覆盖）
	resp, insListBody := env.doJSON(http.MethodGet, "/api/renovation/v1/projects/"+proj.ID+"/inspections", owner.Token, nil)
	if resp.StatusCode != http.StatusOK || !strings.Contains(string(insListBody), `"result":"fail"`) || !strings.Contains(string(insListBody), `"isReinspection":true`) {
		t.Fatalf("reinspection should append without overwriting original fail record: %s", string(insListBody))
	}

	// 5. 前置待办：按优先级返回前 4 项 + 物品换型号时重开受影响的已完成待办
	_, itBody := env.doJSON(http.MethodPost, "/api/renovation/v1/projects/"+proj.ID+"/items", owner.Token, map[string]any{"name": "嵌入式冰箱"})
	var it struct {
		ID string `json:"id"`
	}
	_ = json.Unmarshal(itBody, &it)
	_, c1Body := env.doJSON(http.MethodPost, "/api/renovation/v1/projects/"+proj.ID+"/items/"+it.ID+"/candidates", owner.Token, map[string]any{"modelName": "型号A"})
	var candA struct {
		ID string `json:"id"`
	}
	_ = json.Unmarshal(c1Body, &candA)

	_, tkBody := env.doJSON(http.MethodPost, "/api/renovation/v1/projects/"+proj.ID+"/tasks", owner.Token, map[string]any{
		"title":         "柜体下单前确认冰箱散热净空",
		"stageName":     "定制",
		"priority":      1,
		"relatedItemId": it.ID,
	})
	var tk struct {
		ID string `json:"id"`
	}
	_ = json.Unmarshal(tkBody, &tk)
	// 先标为完成
	_, _ = env.doJSON(http.MethodPatch, "/api/renovation/v1/projects/"+proj.ID+"/tasks/"+tk.ID, owner.Token, map[string]any{"status": "done"})
	// 物品切换选定型号 -> 自动重开该待办
	resp, _ = env.doJSON(http.MethodPatch, "/api/renovation/v1/projects/"+proj.ID+"/items/"+it.ID, owner.Token, map[string]any{
		"selectedCandidateId": candA.ID,
		"expectedRevision":    1,
	})
	if resp.StatusCode != http.StatusOK {
		t.Fatalf("select model failed: %d", resp.StatusCode)
	}
	resp, tkListBody := env.doJSON(http.MethodGet, "/api/renovation/v1/projects/"+proj.ID+"/tasks?status=open&top=4", owner.Token, nil)
	if resp.StatusCode != http.StatusOK || !strings.Contains(string(tkListBody), "柜体下单前确认冰箱散热净空") {
		t.Fatalf("model change should reopen linked task: %s", string(tkListBody))
	}
}

func TestM3CollaboratorAndGuestStrictIsolation(t *testing.T) {
	env := startTestEnv(t, "")
	defer env.close()

	owner := env.registerAndLogin("owner_m3_iso@example.test", "Pass123456!", "业主")
	familyAdmin := env.registerAndLogin("fadmin_m3@example.test", "Pass123456!", "家庭管理员")
	foreman := env.registerAndLogin("foreman_iso@example.test", "Pass123456!", "张工长")
	guest := env.registerAndLogin("guest_iso@example.test", "Pass123456!", "亲友访客")

	_, projBody := env.doJSON(http.MethodPost, "/api/renovation/v1/projects", owner.Token, map[string]any{"name": "严格隔离项目"})
	var proj struct {
		ID string `json:"id"`
	}
	_ = json.Unmarshal(projBody, &proj)

	// 所有者邀请家庭管理员
	_, invFBody := env.doJSON(http.MethodPost, "/api/renovation/v1/projects/"+proj.ID+"/invitations", owner.Token, map[string]any{"role": "family_admin"})
	var invF struct {
		Code string `json:"code"`
	}
	_ = json.Unmarshal(invFBody, &invF)
	_, _ = env.doJSON(http.MethodPost, "/api/renovation/v1/invitations/accept", familyAdmin.Token, map[string]any{"code": invF.Code})

	// 家庭管理员尝试邀请 family_admin -> 403 拒绝
	resp, _ := env.doJSON(http.MethodPost, "/api/renovation/v1/projects/"+proj.ID+"/invitations", familyAdmin.Token, map[string]any{"role": "family_admin"})
	if resp.StatusCode != http.StatusForbidden {
		t.Fatalf("family_admin should not invite family_admin, got %d", resp.StatusCode)
	}
	// 家庭管理员可以邀请 collaborator 和 guest
	_, invCBody := env.doJSON(http.MethodPost, "/api/renovation/v1/projects/"+proj.ID+"/invitations", familyAdmin.Token, map[string]any{"role": "collaborator"})
	var invC struct {
		Code string `json:"code"`
	}
	_ = json.Unmarshal(invCBody, &invC)
	resp, _ = env.doJSON(http.MethodPost, "/api/renovation/v1/invitations/accept", foreman.Token, map[string]any{"code": invC.Code})
	if resp.StatusCode != http.StatusOK {
		t.Fatalf("foreman join failed: %d", resp.StatusCode)
	}

	_, invGBody := env.doJSON(http.MethodPost, "/api/renovation/v1/projects/"+proj.ID+"/invitations", familyAdmin.Token, map[string]any{"role": "guest"})
	var invG struct {
		Code string `json:"code"`
	}
	_ = json.Unmarshal(invGBody, &invG)
	resp, _ = env.doJSON(http.MethodPost, "/api/renovation/v1/invitations/accept", guest.Token, map[string]any{"code": invG.Code})
	if resp.StatusCode != http.StatusOK {
		t.Fatalf("guest join failed: %d", resp.StatusCode)
	}

	// 业主创建家庭私密记录（含价格和受保护图片）+ 共享施工记录 + 私密采购/合同/账本数据
	pngBytes := makeSamplePNG(t)
	_, famRecBody := env.doMultipartRecord(proj.ID, owner.Token, map[string]string{
		"content":    "家庭私密底价 98765 绝不给工长看",
		"stageName":  "水电",
		"visibility": "family",
	}, "secret_price.png", pngBytes)
	var famRec struct {
		ID          string `json:"id"`
		Attachments []struct {
			ID           string `json:"id"`
			CollectionID string `json:"collectionId"`
			FileName     string `json:"fileName"`
		} `json:"attachments"`
	}
	_ = json.Unmarshal(famRecBody, &famRec)

	_, sharedRecBody := env.doMultipartRecord(proj.ID, owner.Token, map[string]string{
		"content":    "水电走管规范共享给工长",
		"stageName":  "水电",
		"visibility": "shared",
	}, "shared_pipe.png", pngBytes)
	var sharedRec struct {
		ID          string `json:"id"`
		Attachments []struct {
			ID           string `json:"id"`
			CollectionID string `json:"collectionId"`
			FileName     string `json:"fileName"`
		} `json:"attachments"`
	}
	_ = json.Unmarshal(sharedRecBody, &sharedRec)

	_, _ = env.doJSON(http.MethodPost, "/api/renovation/v1/projects/"+proj.ID+"/items", owner.Token, map[string]any{"name": "私密洗衣机", "budgetCents": 529900})
	_, _ = env.doJSON(http.MethodPost, "/api/renovation/v1/projects/"+proj.ID+"/contracts", owner.Token, map[string]any{"title": "私密装修合同", "baseAmountCents": 15600000})
	_, _ = env.doJSON(http.MethodPost, "/api/renovation/v1/projects/"+proj.ID+"/transactions", owner.Token, map[string]any{"amountCents": 500000, "note": "私密付款"})

	// ===== 工长全方位防泄漏校验 =====
	// 1. 搜索不得搜到家庭私密价格
	resp, searchBody := env.doJSON(http.MethodGet, "/api/renovation/v1/projects/"+proj.ID+"/records?q=98765", foreman.Token, nil)
	if resp.StatusCode != http.StatusOK || strings.Contains(string(searchBody), "98765") || !strings.Contains(string(searchBody), `"items":[]`) {
		t.Fatalf("foreman search leaked family price: %s", string(searchBody))
	}
	// 2. 猜 ID 读取家庭私密记录被拒绝
	resp, _ = env.doJSON(http.MethodGet, "/api/renovation/v1/projects/"+proj.ID+"/records/"+famRec.ID, foreman.Token, nil)
	if resp.StatusCode != http.StatusNotFound && resp.StatusCode != http.StatusForbidden {
		t.Fatalf("foreman viewed family record: %d", resp.StatusCode)
	}
	// 3. 下载家庭私密记录的受保护照片（原图/缩略图）被拒绝；但共享施工照片可下载
	ftForeman := env.getFileToken(foreman.Token)
	famAtt := famRec.Attachments[0]
	famFileURL := fmt.Sprintf("/api/files/%s/%s/%s?token=%s", famAtt.CollectionID, famAtt.ID, famAtt.FileName, ftForeman)
	resp, _ = env.doJSON(http.MethodGet, famFileURL, "", nil)
	if resp.StatusCode == http.StatusOK {
		t.Fatalf("foreman downloaded private family photo!")
	}
	sharedAtt := sharedRec.Attachments[0]
	sharedFileURL := fmt.Sprintf("/api/files/%s/%s/%s?token=%s", sharedAtt.CollectionID, sharedAtt.ID, sharedAtt.FileName, ftForeman)
	resp, _ = env.doJSON(http.MethodGet, sharedFileURL, "", nil)
	if resp.StatusCode != http.StatusOK {
		t.Fatalf("foreman should download shared photo, got %d", resp.StatusCode)
	}
	// 4. 导出阶段报告绝不含家庭私密内容或价格
	resp, reportCSV := env.doJSON(http.MethodGet, "/api/renovation/v1/projects/"+proj.ID+"/export/stage-report.csv?stageName=水电", foreman.Token, nil)
	if resp.StatusCode != http.StatusOK || strings.Contains(string(reportCSV), "98765") || !strings.Contains(string(reportCSV), "水电走管规范共享给工长") {
		t.Fatalf("foreman stage export leaked or missed shared data: %s", string(reportCSV))
	}
	// 5. 工长与访客访问所有家庭财务/采购/合同接口全部 403
	for _, tok := range []string{foreman.Token, guest.Token} {
		for _, path := range []string{
			"/api/renovation/v1/projects/" + proj.ID + "/budget",
			"/api/renovation/v1/projects/" + proj.ID + "/items",
			"/api/renovation/v1/projects/" + proj.ID + "/contracts",
			"/api/renovation/v1/projects/" + proj.ID + "/transactions",
			"/api/renovation/v1/projects/" + proj.ID + "/export/items.csv",
			"/api/renovation/v1/projects/" + proj.ID + "/export/transactions.csv",
		} {
			r, _ := env.doJSON(http.MethodGet, path, tok, nil)
			if r.StatusCode != http.StatusForbidden {
				t.Fatalf("external role GET %s should be 403, got %d", path, r.StatusCode)
			}
		}
		// 原生 PocketBase 集合列表：家庭私密集合必须返回空列表
		for _, col := range []string{"items", "candidates", "quotes", "contracts", "changes", "transactions"} {
			r, b := env.doJSON(http.MethodGet, "/api/collections/"+col+"/records", tok, nil)
			if r.StatusCode == http.StatusOK && !strings.Contains(string(b), `"items":[]`) {
				t.Fatalf("external role listed native %s: %s", col, string(b))
			}
		}
	}

	// 6. SSE 实时隔离：业主新建家庭私密记录和物品，工长绝不收到 SSE 事件
	sseForeman := env.connectSSE(foreman.Token, []string{"records", "items", "transactions", "projects/*"})
	defer sseForeman.cancel()
	familyEvents := env.connectSSE(familyAdmin.Token, []string{"projects/*"})
	defer familyEvents.cancel()
	resp, _ = env.doJSON(http.MethodPatch, "/api/renovation/v1/projects/"+proj.ID+"/budget", owner.Token, map[string]any{"budgetCapCents": 87654321})
	if resp.StatusCode != 200 {
		t.Fatal("budget update failed")
	}
	select {
	case event := <-familyEvents.events:
		if !strings.Contains(event, proj.ID) || strings.Contains(event, "budgetCap") {
			t.Fatal("expected project invalidation without budget fields")
		}
	case <-time.After(3 * time.Second):
		t.Fatal("missing budget invalidation")
	}
	resp, projectBody := env.doJSON(http.MethodGet, "/api/collections/projects/records/"+proj.ID, foreman.Token, nil)
	if resp.StatusCode != 200 || strings.Contains(string(projectBody), "budgetCap") {
		t.Fatal("native project response should omit private budget fields")
	}
	_, _ = env.doJSON(http.MethodPost, "/api/renovation/v1/projects/"+proj.ID+"/records", owner.Token, map[string]any{
		"content":    "绝密家庭预算讨论 66666",
		"visibility": "family",
	})
	_, _ = env.doJSON(http.MethodPost, "/api/renovation/v1/projects/"+proj.ID+"/items", owner.Token, map[string]any{
		"name":        "绝密沙发",
		"budgetCents": 800000,
	})
	select {
	case evt := <-sseForeman.events:
		t.Fatalf("foreman received private family SSE event: %s", evt)
	case <-time.After(350 * time.Millisecond):
		// 预期：零私密事件
	}

	// 7. 访客严格只读：不能创建记录
	resp, _ = env.doJSON(http.MethodPost, "/api/renovation/v1/projects/"+proj.ID+"/records", guest.Token, map[string]any{
		"content": "访客尝试写入",
	})
	if resp.StatusCode != http.StatusForbidden {
		t.Fatalf("guest write should be 403, got %d", resp.StatusCode)
	}
}
