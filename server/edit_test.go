package main_test

import (
	"net/http"
	"testing"
)

func TestEditBasicsPermissionsAndFields(t *testing.T) {
	s := setupDeleteTest(t)
	base := "/api/renovation/v1/projects/" + s.projectID

	// 项目重命名：仅所有者
	resp, body := s.env.doJSON(http.MethodPatch, base, s.collab.Token, map[string]any{"name": "改名失败"})
	assertStatus(t, "collaborator cannot rename project", resp, body, http.StatusForbidden)
	resp, body = s.env.doJSON(http.MethodPatch, base, s.outsider.Token, map[string]any{"name": "改名失败"})
	assertStatus(t, "outsider cannot rename project", resp, body, http.StatusNotFound)
	resp, body = s.env.doJSON(http.MethodPatch, base, s.owner.Token, map[string]any{"name": "  新项目名  "})
	assertStatus(t, "owner renames project", resp, body, http.StatusOK)
	if got := decodeBody[struct {
		Name string `json:"name"`
	}](t, body); got.Name != "新项目名" {
		t.Fatalf("unexpected project name: %q", got.Name)
	}

	// 施工阶段改名：仅家庭成员
	resp, body = s.env.doJSON(http.MethodPost, base+"/stages", s.owner.Token, map[string]any{"name": "水电", "sortOrder": 1})
	assertStatus(t, "create stage", resp, body, http.StatusCreated)
	stage := decodeBody[struct {
		ID string `json:"id"`
	}](t, body)
	for _, tc := range []struct {
		name  string
		token string
		want  int
	}{
		{"collaborator cannot rename stage", s.collab.Token, http.StatusForbidden},
		{"guest cannot rename stage", s.guest.Token, http.StatusForbidden},
		{"outsider cannot rename stage", s.outsider.Token, http.StatusNotFound},
	} {
		resp, body := s.env.doJSON(http.MethodPatch, base+"/stages/"+stage.ID, tc.token, map[string]any{"name": "改名"})
		assertStatus(t, tc.name, resp, body, tc.want)
	}
	resp, body = s.env.doJSON(http.MethodPatch, base+"/stages/"+stage.ID, s.owner.Token, map[string]any{"name": "水电改造"})
	assertStatus(t, "owner renames stage", resp, body, http.StatusOK)
	if got := decodeBody[struct {
		Name string `json:"name"`
	}](t, body); got.Name != "水电改造" {
		t.Fatalf("unexpected stage name: %q", got.Name)
	}

	// 待办编辑：仅家庭成员，内容字段全部生效
	resp, body = s.env.doJSON(http.MethodPost, base+"/tasks", s.owner.Token, map[string]any{"title": "旧待办"})
	assertStatus(t, "create task", resp, body, http.StatusCreated)
	task := decodeBody[struct {
		ID string `json:"id"`
	}](t, body)
	resp, body = s.env.doJSON(http.MethodPatch, base+"/tasks/"+task.ID, s.collab.Token, map[string]any{"title": "越权"})
	assertStatus(t, "collaborator cannot edit task", resp, body, http.StatusForbidden)
	resp, body = s.env.doJSON(http.MethodPatch, base+"/tasks/"+task.ID, s.outsider.Token, map[string]any{"title": "越权"})
	assertStatus(t, "outsider cannot edit task", resp, body, http.StatusNotFound)
	resp, body = s.env.doJSON(http.MethodPatch, base+"/tasks/"+task.ID, s.owner.Token, map[string]any{
		"title": " 新待办标题 ", "stageName": "水电改造", "dueDate": "2026-12-30",
		"priority": 1, "visibility": "shared", "notes": "记得带卷尺",
	})
	assertStatus(t, "owner edits task", resp, body, http.StatusOK)
	taskDTO := decodeBody[struct {
		Title      string `json:"title"`
		StageName  string `json:"stageName"`
		DueDate    string `json:"dueDate"`
		Priority   int    `json:"priority"`
		Visibility string `json:"visibility"`
		Notes      string `json:"notes"`
	}](t, body)
	if taskDTO.Title != "新待办标题" || taskDTO.StageName != "水电改造" || taskDTO.DueDate != "2026-12-30" ||
		taskDTO.Priority != 1 || taskDTO.Visibility != "shared" || taskDTO.Notes != "记得带卷尺" {
		t.Fatalf("unexpected task after edit: %+v", taskDTO)
	}

	// 物品基本信息编辑：仅家庭成员
	resp, body = s.env.doJSON(http.MethodPost, base+"/items", s.owner.Token, map[string]any{"name": "旧物品"})
	assertStatus(t, "create item", resp, body, http.StatusCreated)
	item := decodeBody[struct {
		ID       string `json:"id"`
		Revision int    `json:"revision"`
	}](t, body)
	resp, body = s.env.doJSON(http.MethodPatch, base+"/items/"+item.ID, s.collab.Token, map[string]any{"name": "越权", "expectedRevision": item.Revision})
	assertStatus(t, "collaborator cannot edit item", resp, body, http.StatusForbidden)
	resp, body = s.env.doJSON(http.MethodPatch, base+"/items/"+item.ID, s.outsider.Token, map[string]any{"name": "越权", "expectedRevision": item.Revision})
	assertStatus(t, "outsider cannot edit item", resp, body, http.StatusNotFound)
	resp, body = s.env.doJSON(http.MethodPatch, base+"/items/"+item.ID, s.owner.Token, map[string]any{
		"name": "新物品", "category": "家电", "quantity": 2, "notes": "含安装", "expectedRevision": item.Revision,
	})
	assertStatus(t, "owner edits item basics", resp, body, http.StatusOK)
	itemDTO := decodeBody[struct {
		Name     string `json:"name"`
		Category string `json:"category"`
		Quantity int    `json:"quantity"`
		Notes    string `json:"notes"`
	}](t, body)
	if itemDTO.Name != "新物品" || itemDTO.Category != "家电" || itemDTO.Quantity != 2 || itemDTO.Notes != "含安装" {
		t.Fatalf("unexpected item after edit: %+v", itemDTO)
	}

	// 记录位置与阶段编辑：家庭成员可改任意记录，工长只能改自己的共享记录
	resp, body = s.env.doJSON(http.MethodPost, base+"/records", s.owner.Token, map[string]any{
		"content": "业主记录", "roomName": "客厅", "wallLabel": "东墙", "stageName": "水电", "visibility": "shared", "clientOpId": "edit-rec-owner",
	})
	assertStatus(t, "create owner record", resp, body, http.StatusCreated)
	ownerRec := decodeBody[struct {
		ID       string `json:"id"`
		Revision int    `json:"revision"`
	}](t, body)
	for _, tc := range []struct {
		name  string
		token string
		want  int
	}{
		{"guest cannot edit record", s.guest.Token, http.StatusForbidden},
		{"collaborator cannot edit owner record", s.collab.Token, http.StatusNotFound},
		{"outsider cannot edit record", s.outsider.Token, http.StatusNotFound},
	} {
		resp, body := s.env.doJSON(http.MethodPatch, base+"/records/"+ownerRec.ID, tc.token, map[string]any{
			"roomName": "越权", "expectedRevision": ownerRec.Revision,
		})
		assertStatus(t, tc.name, resp, body, tc.want)
	}
	resp, body = s.env.doJSON(http.MethodPatch, base+"/records/"+ownerRec.ID, s.owner.Token, map[string]any{
		"roomName": "主卧", "wallLabel": "北墙", "stageName": "防水", "expectedRevision": ownerRec.Revision,
	})
	assertStatus(t, "owner edits record metadata", resp, body, http.StatusOK)
	recDTO := decodeBody[struct {
		RoomName  string `json:"roomName"`
		WallLabel string `json:"wallLabel"`
		StageName string `json:"stageName"`
		Revision  int    `json:"revision"`
	}](t, body)
	if recDTO.RoomName != "主卧" || recDTO.WallLabel != "北墙" || recDTO.StageName != "防水" || recDTO.Revision != ownerRec.Revision+1 {
		t.Fatalf("unexpected record after metadata edit: %+v", recDTO)
	}

	resp, body = s.env.doMultipartRecord(s.projectID, s.collab.Token, map[string]string{
		"content":    "工长共享记录",
		"visibility": "shared",
	}, "", nil)
	assertStatus(t, "collaborator creates shared record", resp, body, http.StatusCreated)
	collabRec := decodeBody[struct {
		ID       string `json:"id"`
		Revision int    `json:"revision"`
	}](t, body)
	resp, body = s.env.doJSON(http.MethodPatch, base+"/records/"+collabRec.ID, s.collab.Token, map[string]any{
		"roomName": "厨房", "wallLabel": "西墙", "stageName": "泥瓦", "expectedRevision": collabRec.Revision,
	})
	assertStatus(t, "collaborator edits own shared record metadata", resp, body, http.StatusOK)
}
