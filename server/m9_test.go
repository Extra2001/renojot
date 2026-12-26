package main_test

import (
	"net/http"
	"strings"
	"testing"
)

type m9ItemDTO struct {
	ID         string `json:"id"`
	ClientOpID string `json:"clientOpId"`
	Revision   int    `json:"revision"`
	Name       string `json:"name"`
}

type m9CandidateDTO struct {
	ID            string `json:"id"`
	ModelName     string `json:"modelName"`
	InfoSource    string `json:"infoSource"`
	InfoQueriedAt string `json:"infoQueriedAt"`
	InfoVerified  bool   `json:"infoVerified"`
	Revision      int    `json:"revision"`
}

func TestM9ItemCreateIdempotency(t *testing.T) {
	env := startTestEnv(t, "")
	defer env.close()

	owner := env.registerAndLogin("m9_owner@example.test", "Pass123456!", "业主")
	other := env.registerAndLogin("m9_other@example.test", "Pass123456!", "另一成员")
	outsider := env.registerAndLogin("m9_outsider@example.test", "Pass123456!", "外部用户")

	pid := m4CreateProject(t, env, owner.Token, "M9 幂等项目")
	m4AcceptInvite(t, env, other.Token, m4CreateInvite(t, env, owner.Token, pid, "family_admin"))
	pidOther := m4CreateProject(t, env, owner.Token, "M9 另一项目")
	pidOutsider := m4CreateProject(t, env, outsider.Token, "M9 外部项目")

	itemsURL := "/api/renovation/v1/projects/" + pid + "/items"
	payload := map[string]any{
		"name":        "洗碗机",
		"category":    "家电",
		"budgetCents": 500000,
		"clientOpId":  "  m9-op-item-1  ",
	}

	// 首次创建 -> 201，返回新物品与去空白后的 clientOpId
	resp, body := env.doJSON(http.MethodPost, itemsURL, owner.Token, payload)
	assertStatus(t, "create item with clientOpId", resp, body, http.StatusCreated)
	first := decodeBody[m9ItemDTO](t, body)
	if first.ID == "" || first.ClientOpID != "m9-op-item-1" {
		t.Fatalf("unexpected created item: %+v", first)
	}

	// 重复提交相同 clientOpId -> 200，返回同一个物品，不新增记录
	resp, body = env.doJSON(http.MethodPost, itemsURL, owner.Token, payload)
	assertStatus(t, "duplicate item create with same clientOpId", resp, body, http.StatusOK)
	duplicate := decodeBody[m9ItemDTO](t, body)
	if duplicate.ID != first.ID {
		t.Fatalf("duplicate create returned a different item: got %s want %s", duplicate.ID, first.ID)
	}

	resp, body = env.doJSON(http.MethodGet, itemsURL, owner.Token, nil)
	assertStatus(t, "list items after duplicate create", resp, body, http.StatusOK)
	list := decodeBody[struct {
		Items []m9ItemDTO `json:"items"`
	}](t, body)
	if len(list.Items) != 1 || list.Items[0].ID != first.ID {
		t.Fatalf("duplicate create created extra items: %+v", list.Items)
	}

	// 不同 clientOpId -> 201 新物品
	payload2 := map[string]any{"name": "烘干机", "clientOpId": "m9-op-item-2"}
	resp, body = env.doJSON(http.MethodPost, itemsURL, owner.Token, payload2)
	assertStatus(t, "create item with different clientOpId", resp, body, http.StatusCreated)
	second := decodeBody[m9ItemDTO](t, body)
	if second.ID == "" || second.ID == first.ID {
		t.Fatalf("different clientOpId should create a new item: %+v", second)
	}

	// 未提供 clientOpId 时不受唯一约束限制，连续创建两个不同物品
	for _, name := range []string{"无幂等键一", "无幂等键二"} {
		resp, body = env.doJSON(http.MethodPost, itemsURL, owner.Token, map[string]any{"name": name})
		assertStatus(t, "create item without clientOpId", resp, body, http.StatusCreated)
	}

	// 同项目不同创建人使用相同 clientOpId 不冲突
	resp, body = env.doJSON(http.MethodPost, itemsURL, other.Token, payload)
	assertStatus(t, "same clientOpId by different user in same project", resp, body, http.StatusCreated)
	byOther := decodeBody[m9ItemDTO](t, body)
	if byOther.ID == first.ID {
		t.Fatalf("different creator should not reuse existing item: %+v", byOther)
	}

	// 同一用户不同项目使用相同 clientOpId 不冲突
	resp, body = env.doJSON(http.MethodPost, "/api/renovation/v1/projects/"+pidOther+"/items", owner.Token, payload)
	assertStatus(t, "same clientOpId in different project by same user", resp, body, http.StatusCreated)
	otherProjectItem := decodeBody[m9ItemDTO](t, body)
	if otherProjectItem.ID == first.ID {
		t.Fatalf("different project should not collide on clientOpId: %+v", otherProjectItem)
	}

	// 不同用户不同项目同样不冲突
	resp, body = env.doJSON(http.MethodPost, "/api/renovation/v1/projects/"+pidOutsider+"/items", outsider.Token, payload)
	assertStatus(t, "same clientOpId in different project by different user", resp, body, http.StatusCreated)
	if dto := decodeBody[m9ItemDTO](t, body); dto.ID == first.ID || dto.ID == otherProjectItem.ID {
		t.Fatalf("different user and project should not collide on clientOpId: %+v", dto)
	}

	// 原项目物品总数为 5（首次 + 不同 opId + 无 opId 两个 + 另一成员同 opId 一个），
	// 且同一创建人同 clientOpId 只产生一条记录。
	resp, body = env.doJSON(http.MethodGet, itemsURL, owner.Token, nil)
	assertStatus(t, "list items final", resp, body, http.StatusOK)
	list = decodeBody[struct {
		Items []m9ItemDTO `json:"items"`
	}](t, body)
	if len(list.Items) != 5 {
		t.Fatalf("expected 5 items in project, got %d: %+v", len(list.Items), list.Items)
	}
	countOwnerOp1 := 0
	for _, it := range list.Items {
		if it.ClientOpID == "m9-op-item-1" && it.Name == "洗碗机" {
			countOwnerOp1++
		}
	}
	if countOwnerOp1 != 2 {
		// 同一 opId 分别属于 owner 与 other 两位创建人，各一条
		t.Fatalf("expected one item per creator for same clientOpId, got %d", countOwnerOp1)
	}
}

func TestM9CandidateInfoMetadata(t *testing.T) {
	env := startTestEnv(t, "")
	defer env.close()

	owner := env.registerAndLogin("m9_cand@example.test", "Pass123456!", "业主")
	pid := m4CreateProject(t, env, owner.Token, "M9 候选调研")
	base := "/api/renovation/v1/projects/" + pid

	resp, body := env.doJSON(http.MethodPost, base+"/items", owner.Token, map[string]any{"name": "冰箱"})
	assertStatus(t, "create item", resp, body, http.StatusCreated)
	item := decodeBody[m9ItemDTO](t, body)
	candsURL := base + "/items/" + item.ID + "/candidates"

	// 创建候选不带调研字段 -> 字符串为空，infoVerified 默认 false
	resp, body = env.doJSON(http.MethodPost, candsURL, owner.Token, map[string]any{
		"brand":     "品牌A",
		"modelName": "基础款",
	})
	assertStatus(t, "create candidate without info fields", resp, body, http.StatusCreated)
	if !strings.Contains(string(body), `"infoVerified":false`) {
		t.Fatalf("default infoVerified should serialize as false: %s", string(body))
	}
	candDefault := decodeBody[m9CandidateDTO](t, body)
	if candDefault.InfoSource != "" || candDefault.InfoQueriedAt != "" || candDefault.InfoVerified {
		t.Fatalf("unexpected default candidate info fields: %+v", candDefault)
	}

	// 创建候选带调研字段 -> 去空白并保留 infoVerified=true
	resp, body = env.doJSON(http.MethodPost, candsURL, owner.Token, map[string]any{
		"brand":         "品牌B",
		"modelName":     "核实款",
		"infoSource":    "  京东商品页  ",
		"infoQueriedAt": "  2026-12-26T10:00:00Z  ",
		"infoVerified":  true,
	})
	assertStatus(t, "create candidate with info fields", resp, body, http.StatusCreated)
	cand := decodeBody[m9CandidateDTO](t, body)
	if cand.InfoSource != "京东商品页" || cand.InfoQueriedAt != "2026-12-26T10:00:00Z" || !cand.InfoVerified {
		t.Fatalf("unexpected created candidate info fields: %+v", cand)
	}

	// 更新候选：清空 infoSource、更新查询时间并设为未核实
	resp, body = env.doJSON(http.MethodPatch, candsURL+"/"+cand.ID, owner.Token, map[string]any{
		"infoSource":       "   ",
		"infoQueriedAt":    " 2026-12-27T08:30:00Z ",
		"infoVerified":     false,
		"expectedRevision": cand.Revision,
	})
	assertStatus(t, "update candidate info fields", resp, body, http.StatusOK)
	updated := decodeBody[m9CandidateDTO](t, body)
	if updated.InfoSource != "" || updated.InfoQueriedAt != "2026-12-27T08:30:00Z" || updated.InfoVerified || updated.Revision != cand.Revision+1 {
		t.Fatalf("unexpected candidate after info update: %+v", updated)
	}

	// 再次更新：仅设置 infoVerified=true 与 infoSource；未提供的 infoQueriedAt 保留原值
	resp, body = env.doJSON(http.MethodPatch, candsURL+"/"+cand.ID, owner.Token, map[string]any{
		"infoSource":       " 品牌官网参数页 ",
		"infoVerified":     true,
		"expectedRevision": updated.Revision,
	})
	assertStatus(t, "update candidate info partial", resp, body, http.StatusOK)
	partial := decodeBody[m9CandidateDTO](t, body)
	if partial.InfoSource != "品牌官网参数页" || partial.InfoQueriedAt != "2026-12-27T08:30:00Z" || !partial.InfoVerified || partial.Revision != updated.Revision+1 {
		t.Fatalf("unexpected candidate after partial info update: %+v", partial)
	}

	// 仅更新普通字段不影响已有调研元数据
	resp, body = env.doJSON(http.MethodPatch, candsURL+"/"+cand.ID, owner.Token, map[string]any{
		"pros":             "静音",
		"expectedRevision": partial.Revision,
	})
	assertStatus(t, "update candidate normal field", resp, body, http.StatusOK)
	afterPros := decodeBody[m9CandidateDTO](t, body)
	if afterPros.InfoSource != "品牌官网参数页" || afterPros.InfoQueriedAt != "2026-12-27T08:30:00Z" || !afterPros.InfoVerified {
		t.Fatalf("normal update should preserve info fields: %+v", afterPros)
	}

	// 旧 revision 仍返回 409 冲突，保持既有乐观并发行为
	resp, body = env.doJSON(http.MethodPatch, candsURL+"/"+cand.ID, owner.Token, map[string]any{
		"infoVerified":     false,
		"expectedRevision": partial.Revision,
	})
	assertStatus(t, "stale candidate revision conflicts", resp, body, http.StatusConflict)

	// 物品详情中的候选包含调研字段
	resp, body = env.doJSON(http.MethodGet, base+"/items/"+item.ID, owner.Token, nil)
	assertStatus(t, "get item detail", resp, body, http.StatusOK)
	detail := decodeBody[struct {
		Candidates []m9CandidateDTO `json:"candidates"`
	}](t, body)
	if len(detail.Candidates) != 2 {
		t.Fatalf("expected 2 candidates in item detail, got %d", len(detail.Candidates))
	}
	byID := make(map[string]m9CandidateDTO, len(detail.Candidates))
	for _, c := range detail.Candidates {
		byID[c.ID] = c
	}
	gotDefault, okDefault := byID[candDefault.ID]
	if !okDefault || gotDefault.InfoSource != "" || gotDefault.InfoQueriedAt != "" || gotDefault.InfoVerified {
		t.Fatalf("item detail default candidate info mismatch: %+v", gotDefault)
	}
	got := byID[cand.ID]
	if got.InfoSource != "品牌官网参数页" || got.InfoQueriedAt != "2026-12-27T08:30:00Z" || !got.InfoVerified {
		t.Fatalf("item detail candidate info mismatch: %+v", got)
	}
}
