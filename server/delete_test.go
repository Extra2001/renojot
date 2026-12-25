package main_test

import (
	"encoding/json"
	"net/http"
	"strings"
	"testing"

	"github.com/pocketbase/dbx"
)

type deleteSetup struct {
	env       *testEnv
	owner     authUser
	collab    authUser
	guest     authUser
	outsider  authUser
	projectID string
}

func setupDeleteTest(t *testing.T) *deleteSetup {
	t.Helper()
	env := startTestEnv(t, "")
	t.Cleanup(env.close)
	owner := env.registerAndLogin("del_owner@example.test", "Pass123456!", "业主")
	collab := env.registerAndLogin("del_collab@example.test", "Pass123456!", "工长")
	guest := env.registerAndLogin("del_guest@example.test", "Pass123456!", "访客")
	outsider := env.registerAndLogin("del_outsider@example.test", "Pass123456!", "外部用户")
	projectID := createProjectForTest(t, env, owner.Token, "删除权限测试项目")
	inviteRoleForTest(t, env, projectID, owner.Token, "collaborator", collab.Token)
	inviteRoleForTest(t, env, projectID, owner.Token, "guest", guest.Token)
	return &deleteSetup{
		env:       env,
		owner:     owner,
		collab:    collab,
		guest:     guest,
		outsider:  outsider,
		projectID: projectID,
	}
}

func createProjectForTest(t *testing.T, env *testEnv, token, name string) string {
	t.Helper()
	resp, body := env.doJSON(http.MethodPost, "/api/renovation/v1/projects", token, map[string]any{"name": name})
	if resp.StatusCode != http.StatusCreated {
		t.Fatalf("create project failed (%d): %s", resp.StatusCode, string(body))
	}
	var p struct {
		ID string `json:"id"`
	}
	if err := json.Unmarshal(body, &p); err != nil || p.ID == "" {
		t.Fatalf("decode project: %s", string(body))
	}
	return p.ID
}

func inviteRoleForTest(t *testing.T, env *testEnv, projectID, inviterToken, role, inviteeToken string) {
	t.Helper()
	resp, body := env.doJSON(http.MethodPost, "/api/renovation/v1/projects/"+projectID+"/invitations", inviterToken, map[string]any{"role": role})
	if resp.StatusCode != http.StatusCreated {
		t.Fatalf("create invite failed (%d): %s", resp.StatusCode, string(body))
	}
	var inv struct {
		Code string `json:"code"`
	}
	if err := json.Unmarshal(body, &inv); err != nil || inv.Code == "" {
		t.Fatalf("decode invite: %s", string(body))
	}
	resp, body = env.doJSON(http.MethodPost, "/api/renovation/v1/invitations/accept", inviteeToken, map[string]any{"code": inv.Code})
	if resp.StatusCode != http.StatusOK {
		t.Fatalf("accept invite failed (%d): %s", resp.StatusCode, string(body))
	}
}

func decodeBody[T any](t *testing.T, body []byte) T {
	t.Helper()
	var v T
	if err := json.Unmarshal(body, &v); err != nil {
		t.Fatalf("decode response: %v (%s)", err, string(body))
	}
	return v
}

func assertStatus(t *testing.T, label string, resp *http.Response, body []byte, want int) {
	t.Helper()
	if resp.StatusCode != want {
		t.Fatalf("%s: got %d, want %d, body=%s", label, resp.StatusCode, want, string(body))
	}
}

type deleteRecordDTO struct {
	ID          string `json:"id"`
	Revision    int    `json:"revision"`
	Content     string `json:"content"`
	Attachments []struct {
		ID string `json:"id"`
	} `json:"attachments"`
}

func TestDeleteRecordsAndAttachmentsPermissions(t *testing.T) {
	s := setupDeleteTest(t)
	base := "/api/renovation/v1/projects/" + s.projectID
	png := makeSamplePNG(t)

	resp, body := s.env.doMultipartRecord(s.projectID, s.owner.Token, map[string]string{
		"content":    "共享施工记录",
		"visibility": "shared",
	}, "owner.png", png)
	assertStatus(t, "create owner record", resp, body, http.StatusCreated)
	recA := decodeBody[deleteRecordDTO](t, body)
	if recA.ID == "" || len(recA.Attachments) != 1 {
		t.Fatalf("unexpected created record: %+v", recA)
	}

	for _, tc := range []struct {
		name  string
		token string
		want  int
	}{
		{"guest cannot delete record", s.guest.Token, http.StatusForbidden},
		{"collaborator cannot delete owner record", s.collab.Token, http.StatusNotFound},
		{"outsider cannot delete record", s.outsider.Token, http.StatusNotFound},
	} {
		resp, body := s.env.doJSON(http.MethodDelete, base+"/records/"+recA.ID, tc.token, nil)
		assertStatus(t, tc.name, resp, body, tc.want)
	}

	attPath := base + "/records/" + recA.ID + "/attachments/" + recA.Attachments[0].ID
	for _, tc := range []struct {
		name  string
		token string
		want  int
	}{
		{"guest cannot delete attachment", s.guest.Token, http.StatusForbidden},
		{"collaborator cannot delete owner attachment", s.collab.Token, http.StatusNotFound},
		{"outsider cannot delete attachment", s.outsider.Token, http.StatusNotFound},
	} {
		resp, body := s.env.doJSON(http.MethodDelete, attPath, tc.token, nil)
		assertStatus(t, tc.name, resp, body, tc.want)
	}

	resp, body = s.env.doJSON(http.MethodDelete, attPath, s.owner.Token, nil)
	assertStatus(t, "owner delete attachment", resp, body, http.StatusOK)
	updated := decodeBody[deleteRecordDTO](t, body)
	if len(updated.Attachments) != 0 || updated.Content != "共享施工记录" || updated.Revision != recA.Revision+1 {
		t.Fatalf("unexpected record after attachment delete: %+v", updated)
	}
	resp, body = s.env.doJSON(http.MethodDelete, attPath, s.owner.Token, nil)
	assertStatus(t, "delete missing attachment", resp, body, http.StatusNotFound)

	// 仅图片记录：不能删除最后一个附件
	resp, body = s.env.doMultipartRecord(s.projectID, s.owner.Token, map[string]string{
		"visibility": "shared",
	}, "only.png", png)
	assertStatus(t, "create photo-only record", resp, body, http.StatusCreated)
	recOnly := decodeBody[deleteRecordDTO](t, body)
	if recOnly.Content != "" || len(recOnly.Attachments) != 1 {
		t.Fatalf("unexpected photo-only record: %+v", recOnly)
	}
	resp, body = s.env.doJSON(http.MethodDelete, base+"/records/"+recOnly.ID+"/attachments/"+recOnly.Attachments[0].ID, s.owner.Token, nil)
	assertStatus(t, "cannot delete last attachment of photo-only record", resp, body, http.StatusBadRequest)
	if !strings.Contains(string(body), "empty_record") {
		t.Fatalf("expected empty_record error, got %s", string(body))
	}
	resp, body = s.env.doJSON(http.MethodGet, base+"/records/"+recOnly.ID, s.owner.Token, nil)
	assertStatus(t, "photo-only record still exists", resp, body, http.StatusOK)
	if got := decodeBody[deleteRecordDTO](t, body); len(got.Attachments) != 1 {
		t.Fatalf("attachment should remain: %+v", got)
	}

	// 协作者可删除自己创建的共享记录，但不可删除他人记录
	resp, body = s.env.doMultipartRecord(s.projectID, s.collab.Token, map[string]string{
		"content": "工长自己的记录",
	}, "collab.png", png)
	assertStatus(t, "collab create record", resp, body, http.StatusCreated)
	recCollab := decodeBody[deleteRecordDTO](t, body)
	resp, body = s.env.doJSON(http.MethodDelete, base+"/records/"+recCollab.ID, s.collab.Token, nil)
	assertStatus(t, "collab delete own record", resp, body, http.StatusOK)
	resp, body = s.env.doJSON(http.MethodGet, base+"/records/"+recCollab.ID, s.owner.Token, nil)
	assertStatus(t, "deleted collab record gone", resp, body, http.StatusNotFound)

	// 跨项目记录不能通过当前项目路径删除
	otherProj := createProjectForTest(t, s.env, s.outsider.Token, "另一个项目")
	resp, body = s.env.doJSON(http.MethodPost, "/api/renovation/v1/projects/"+otherProj+"/records", s.outsider.Token, map[string]any{
		"content":    "其他项目记录",
		"visibility": "shared",
	})
	assertStatus(t, "create other project record", resp, body, http.StatusCreated)
	otherRec := decodeBody[deleteRecordDTO](t, body)
	resp, body = s.env.doJSON(http.MethodDelete, base+"/records/"+otherRec.ID, s.outsider.Token, nil)
	assertStatus(t, "outsider delete via other project path", resp, body, http.StatusNotFound)

	// 删除记录级联删除附件
	resp, body = s.env.doJSON(http.MethodDelete, base+"/records/"+recOnly.ID, s.owner.Token, nil)
	assertStatus(t, "owner delete photo-only record", resp, body, http.StatusOK)
	atts, err := s.env.app.FindAllRecords("attachments", dbx.HashExp{"record": recOnly.ID})
	if err != nil || len(atts) != 0 {
		t.Fatalf("attachments should cascade delete, got %d err=%v", len(atts), err)
	}
	resp, body = s.env.doJSON(http.MethodGet, base+"/records/"+recOnly.ID, s.owner.Token, nil)
	assertStatus(t, "deleted record gone", resp, body, http.StatusNotFound)

	// 删除剩余记录
	resp, body = s.env.doJSON(http.MethodDelete, base+"/records/"+recA.ID, s.owner.Token, nil)
	assertStatus(t, "owner delete record", resp, body, http.StatusOK)
	resp, body = s.env.doJSON(http.MethodGet, base+"/records/"+recA.ID, s.owner.Token, nil)
	assertStatus(t, "record A gone", resp, body, http.StatusNotFound)
}

type deleteItemDTO struct {
	ID                  string `json:"id"`
	Revision            int    `json:"revision"`
	Progress            string `json:"progress"`
	SelectedCandidateID string `json:"selectedCandidateId"`
	Candidates          []struct {
		ID     string `json:"id"`
		Quotes []struct {
			ID string `json:"id"`
		} `json:"quotes"`
	} `json:"candidates"`
}

func TestDeleteItemsCandidatesQuotesPermissionsAndCascades(t *testing.T) {
	s := setupDeleteTest(t)
	base := "/api/renovation/v1/projects/" + s.projectID

	resp, body := s.env.doJSON(http.MethodPost, base+"/items", s.owner.Token, map[string]any{
		"name": "洗碗机",
	})
	assertStatus(t, "create item", resp, body, http.StatusCreated)
	item := decodeBody[deleteItemDTO](t, body)

	resp, body = s.env.doJSON(http.MethodPost, base+"/items/"+item.ID+"/candidates", s.owner.Token, map[string]any{
		"modelName": "X1",
	})
	assertStatus(t, "create candidate", resp, body, http.StatusCreated)
	cand := decodeBody[struct {
		ID string `json:"id"`
	}](t, body)

	resp, body = s.env.doJSON(http.MethodPost, base+"/items/"+item.ID+"/candidates/"+cand.ID+"/quotes", s.owner.Token, map[string]any{
		"priceCents": 399900,
		"channel":    "门店",
		"quotedDate": "2026-12-25",
	})
	assertStatus(t, "create quote", resp, body, http.StatusCreated)
	quote := decodeBody[struct {
		ID string `json:"id"`
	}](t, body)

	resp, body = s.env.doJSON(http.MethodPost, base+"/records", s.owner.Token, map[string]any{
		"content":    "物品关联留底",
		"visibility": "shared",
	})
	assertStatus(t, "create link record", resp, body, http.StatusCreated)
	linkRec := decodeBody[deleteRecordDTO](t, body)

	resp, body = s.env.doJSON(http.MethodPost, base+"/record-links", s.owner.Token, map[string]any{
		"recordId":   linkRec.ID,
		"targetType": "candidate",
		"targetId":   cand.ID,
	})
	assertStatus(t, "link candidate", resp, body, http.StatusCreated)
	resp, body = s.env.doJSON(http.MethodPost, base+"/record-links", s.owner.Token, map[string]any{
		"recordId":   linkRec.ID,
		"targetType": "item",
		"targetId":   item.ID,
	})
	assertStatus(t, "link item", resp, body, http.StatusCreated)

	resp, body = s.env.doJSON(http.MethodPost, base+"/items/"+item.ID+"/handoffs", s.owner.Token, map[string]any{
		"candidateId":   cand.ID,
		"recipientName": "李工长",
	})
	assertStatus(t, "create handoff", resp, body, http.StatusCreated)
	handoff := decodeBody[struct {
		ID string `json:"id"`
	}](t, body)

	resp, body = s.env.doJSON(http.MethodPost, base+"/tasks", s.owner.Token, map[string]any{
		"title":         "等洗碗机到货",
		"relatedItemId": item.ID,
	})
	assertStatus(t, "create related task", resp, body, http.StatusCreated)
	task := decodeBody[struct {
		ID string `json:"id"`
	}](t, body)

	resp, body = s.env.doJSON(http.MethodPost, base+"/transactions", s.owner.Token, map[string]any{
		"itemId":       item.ID,
		"amountCents":  50000,
		"paymentStage": "deposit",
		"clientOpId":   "delete-test-tx-1",
	})
	assertStatus(t, "create transaction", resp, body, http.StatusCreated)
	tx := decodeBody[struct {
		ID string `json:"id"`
	}](t, body)

	for _, tc := range []struct {
		name  string
		path  string
		token string
		want  int
	}{
		{"collab cannot delete item", base + "/items/" + item.ID, s.collab.Token, http.StatusForbidden},
		{"guest cannot delete item", base + "/items/" + item.ID, s.guest.Token, http.StatusForbidden},
		{"outsider cannot delete item", base + "/items/" + item.ID, s.outsider.Token, http.StatusNotFound},
		{"collab cannot delete candidate", base + "/items/" + item.ID + "/candidates/" + cand.ID, s.collab.Token, http.StatusForbidden},
		{"guest cannot delete candidate", base + "/items/" + item.ID + "/candidates/" + cand.ID, s.guest.Token, http.StatusForbidden},
		{"outsider cannot delete candidate", base + "/items/" + item.ID + "/candidates/" + cand.ID, s.outsider.Token, http.StatusNotFound},
		{"collab cannot delete quote", base + "/items/" + item.ID + "/candidates/" + cand.ID + "/quotes/" + quote.ID, s.collab.Token, http.StatusForbidden},
		{"guest cannot delete quote", base + "/items/" + item.ID + "/candidates/" + cand.ID + "/quotes/" + quote.ID, s.guest.Token, http.StatusForbidden},
		{"outsider cannot delete quote", base + "/items/" + item.ID + "/candidates/" + cand.ID + "/quotes/" + quote.ID, s.outsider.Token, http.StatusNotFound},
	} {
		resp, body := s.env.doJSON(http.MethodDelete, tc.path, tc.token, nil)
		assertStatus(t, tc.name, resp, body, tc.want)
	}

	// 跨项目物品路径不能删除其他项目候选
	otherProj := createProjectForTest(t, s.env, s.outsider.Token, "另一个项目")
	resp, body = s.env.doJSON(http.MethodPost, "/api/renovation/v1/projects/"+otherProj+"/items", s.outsider.Token, map[string]any{"name": "其他物品"})
	assertStatus(t, "create other project item", resp, body, http.StatusCreated)
	otherItem := decodeBody[deleteItemDTO](t, body)
	resp, body = s.env.doJSON(http.MethodPost, "/api/renovation/v1/projects/"+otherProj+"/items/"+otherItem.ID+"/candidates", s.outsider.Token, map[string]any{"modelName": "Y1"})
	assertStatus(t, "create other project candidate", resp, body, http.StatusCreated)
	otherCand := decodeBody[struct {
		ID string `json:"id"`
	}](t, body)
	resp, body = s.env.doJSON(http.MethodDelete, base+"/items/"+item.ID+"/candidates/"+otherCand.ID, s.outsider.Token, nil)
	assertStatus(t, "cross-project candidate delete path", resp, body, http.StatusNotFound)
	resp, body = s.env.doJSON(http.MethodDelete, base+"/items/"+otherItem.ID, s.owner.Token, nil)
	assertStatus(t, "owner delete other project item", resp, body, http.StatusNotFound)

	// 选中候选后删除报价/候选应清理选中态
	resp, body = s.env.doJSON(http.MethodPatch, base+"/items/"+item.ID, s.owner.Token, map[string]any{
		"expectedRevision":    item.Revision,
		"selectedCandidateId": cand.ID,
		"progress":            "decided",
	})
	assertStatus(t, "select candidate", resp, body, http.StatusOK)
	selected := decodeBody[deleteItemDTO](t, body)
	if selected.SelectedCandidateID != cand.ID || selected.Progress != "decided" {
		t.Fatalf("unexpected selected item: %+v", selected)
	}

	resp, body = s.env.doJSON(http.MethodDelete, base+"/items/"+item.ID+"/candidates/"+cand.ID+"/quotes/"+quote.ID, s.owner.Token, nil)
	assertStatus(t, "owner delete quote", resp, body, http.StatusOK)
	resp, body = s.env.doJSON(http.MethodGet, base+"/items/"+item.ID, s.owner.Token, nil)
	assertStatus(t, "get item after quote delete", resp, body, http.StatusOK)
	afterQuote := decodeBody[deleteItemDTO](t, body)
	if len(afterQuote.Candidates) != 1 || len(afterQuote.Candidates[0].Quotes) != 0 {
		t.Fatalf("quote should be removed: %+v", afterQuote)
	}
	resp, body = s.env.doJSON(http.MethodDelete, base+"/items/"+item.ID+"/candidates/"+cand.ID+"/quotes/"+quote.ID, s.owner.Token, nil)
	assertStatus(t, "delete missing quote", resp, body, http.StatusNotFound)

	resp, body = s.env.doJSON(http.MethodDelete, base+"/items/"+item.ID+"/candidates/"+cand.ID, s.owner.Token, nil)
	assertStatus(t, "owner delete candidate", resp, body, http.StatusOK)
	resp, body = s.env.doJSON(http.MethodGet, base+"/items/"+item.ID, s.owner.Token, nil)
	assertStatus(t, "get item after candidate delete", resp, body, http.StatusOK)
	afterCand := decodeBody[deleteItemDTO](t, body)
	if len(afterCand.Candidates) != 0 || afterCand.SelectedCandidateID != "" || afterCand.Progress != "comparing" {
		t.Fatalf("candidate delete should clear selection and revert progress: %+v", afterCand)
	}
	links, err := s.env.app.FindAllRecords("record_links", dbx.HashExp{"project": s.projectID, "targetId": cand.ID})
	if err != nil || len(links) != 0 {
		t.Fatalf("candidate record links should be removed, got %d err=%v", len(links), err)
	}
	h, err := s.env.app.FindRecordById("handoffs", handoff.ID)
	if err != nil || h.GetString("candidate") != "" {
		t.Fatalf("handoff candidate should be cleared and handoff preserved: err=%v rec=%v", err, h)
	}
	resp, body = s.env.doJSON(http.MethodDelete, base+"/items/"+item.ID+"/candidates/"+cand.ID, s.owner.Token, nil)
	assertStatus(t, "delete missing candidate", resp, body, http.StatusNotFound)

	// 删除物品：清理物品关联与待办引用，保留账本流水
	resp, body = s.env.doJSON(http.MethodDelete, base+"/items/"+item.ID, s.owner.Token, nil)
	assertStatus(t, "owner delete item", resp, body, http.StatusOK)
	resp, body = s.env.doJSON(http.MethodGet, base+"/items/"+item.ID, s.owner.Token, nil)
	assertStatus(t, "deleted item gone", resp, body, http.StatusNotFound)
	itemLinks, err := s.env.app.FindAllRecords("record_links", dbx.HashExp{"project": s.projectID, "targetId": item.ID})
	if err != nil || len(itemLinks) != 0 {
		t.Fatalf("item record links should be removed, got %d err=%v", len(itemLinks), err)
	}
	taskRec, err := s.env.app.FindRecordById("tasks", task.ID)
	if err != nil || taskRec.GetString("relatedItemId") != "" {
		t.Fatalf("task relatedItemId should be cleared: err=%v rec=%v", err, taskRec)
	}
	txRec, err := s.env.app.FindRecordById("transactions", tx.ID)
	if err != nil || txRec.GetString("item") != "" {
		t.Fatalf("transaction should be preserved with item relation cleared: err=%v rec=%v", err, txRec)
	}
	resp, body = s.env.doJSON(http.MethodDelete, base+"/items/"+item.ID, s.owner.Token, nil)
	assertStatus(t, "delete missing item", resp, body, http.StatusNotFound)
}

func TestDeleteTasksInspectionsIssuesPermissionsAndCascades(t *testing.T) {
	s := setupDeleteTest(t)
	base := "/api/renovation/v1/projects/" + s.projectID

	resp, body := s.env.doJSON(http.MethodPost, base+"/tasks", s.owner.Token, map[string]any{
		"title": "验收前清场",
	})
	assertStatus(t, "create task", resp, body, http.StatusCreated)
	task := decodeBody[struct {
		ID string `json:"id"`
	}](t, body)

	for _, tc := range []struct {
		name  string
		token string
		want  int
	}{
		{"collab cannot delete task", s.collab.Token, http.StatusForbidden},
		{"guest cannot delete task", s.guest.Token, http.StatusForbidden},
		{"outsider cannot delete task", s.outsider.Token, http.StatusNotFound},
	} {
		resp, body := s.env.doJSON(http.MethodDelete, base+"/tasks/"+task.ID, tc.token, nil)
		assertStatus(t, tc.name, resp, body, tc.want)
	}
	resp, body = s.env.doJSON(http.MethodDelete, base+"/tasks/"+task.ID, s.owner.Token, nil)
	assertStatus(t, "owner delete task", resp, body, http.StatusOK)
	resp, body = s.env.doJSON(http.MethodGet, base+"/tasks", s.owner.Token, nil)
	assertStatus(t, "list tasks after delete", resp, body, http.StatusOK)
	if strings.Contains(string(body), task.ID) {
		t.Fatalf("task should be removed: %s", string(body))
	}
	resp, body = s.env.doJSON(http.MethodDelete, base+"/tasks/"+task.ID, s.owner.Token, nil)
	assertStatus(t, "delete missing task", resp, body, http.StatusNotFound)

	resp, body = s.env.doJSON(http.MethodPost, base+"/inspections", s.owner.Token, map[string]any{
		"stageName": "水电",
		"title":     "水电验收",
		"result":    "fail",
	})
	assertStatus(t, "create inspection", resp, body, http.StatusCreated)
	ins := decodeBody[struct {
		ID string `json:"id"`
	}](t, body)
	resp, body = s.env.doJSON(http.MethodPost, base+"/inspections", s.owner.Token, map[string]any{
		"stageName":          "水电",
		"title":              "水电复验",
		"result":             "pass",
		"isReinspection":     true,
		"parentInspectionId": ins.ID,
	})
	assertStatus(t, "create reinspection", resp, body, http.StatusCreated)
	reinspection := decodeBody[struct {
		ID string `json:"id"`
	}](t, body)
	resp, body = s.env.doJSON(http.MethodPost, base+"/issues", s.owner.Token, map[string]any{
		"inspectionId": ins.ID,
		"stageName":    "水电",
		"title":        "验收转整改",
	})
	assertStatus(t, "create linked issue", resp, body, http.StatusCreated)
	linkedIssue := decodeBody[struct {
		ID string `json:"id"`
	}](t, body)

	for _, tc := range []struct {
		name  string
		path  string
		token string
		want  int
	}{
		{"collab cannot delete inspection", base + "/inspections/" + ins.ID, s.collab.Token, http.StatusForbidden},
		{"guest cannot delete inspection", base + "/inspections/" + ins.ID, s.guest.Token, http.StatusForbidden},
		{"outsider cannot delete inspection", base + "/inspections/" + ins.ID, s.outsider.Token, http.StatusNotFound},
		{"collab cannot delete issue", base + "/issues/" + linkedIssue.ID, s.collab.Token, http.StatusForbidden},
		{"guest cannot delete issue", base + "/issues/" + linkedIssue.ID, s.guest.Token, http.StatusForbidden},
		{"outsider cannot delete issue", base + "/issues/" + linkedIssue.ID, s.outsider.Token, http.StatusNotFound},
	} {
		resp, body := s.env.doJSON(http.MethodDelete, tc.path, tc.token, nil)
		assertStatus(t, tc.name, resp, body, tc.want)
	}

	otherProj := createProjectForTest(t, s.env, s.outsider.Token, "另一个项目")
	resp, body = s.env.doJSON(http.MethodPost, "/api/renovation/v1/projects/"+otherProj+"/tasks", s.outsider.Token, map[string]any{"title": "其他项目待办"})
	assertStatus(t, "create other project task", resp, body, http.StatusCreated)
	otherTask := decodeBody[struct {
		ID string `json:"id"`
	}](t, body)
	resp, body = s.env.doJSON(http.MethodDelete, base+"/tasks/"+otherTask.ID, s.outsider.Token, nil)
	assertStatus(t, "cross-project task delete path", resp, body, http.StatusNotFound)

	resp, body = s.env.doJSON(http.MethodDelete, base+"/inspections/"+ins.ID, s.owner.Token, nil)
	assertStatus(t, "owner delete inspection", resp, body, http.StatusOK)
	resp, body = s.env.doJSON(http.MethodGet, base+"/inspections", s.owner.Token, nil)
	assertStatus(t, "list inspections after delete", resp, body, http.StatusOK)
	if strings.Contains(string(body), `"id":"`+ins.ID+`"`) {
		t.Fatalf("deleted inspection should be gone: %s", string(body))
	}
	var insList struct {
		Items []struct {
			ID                 string `json:"id"`
			ParentInspectionID string `json:"parentInspectionId"`
		} `json:"items"`
	}
	if err := json.Unmarshal(body, &insList); err != nil {
		t.Fatalf("decode inspections: %v", err)
	}
	foundChild := false
	for _, it := range insList.Items {
		if it.ID == reinspection.ID {
			foundChild = true
			if it.ParentInspectionID != "" {
				t.Fatalf("child parentInspectionId should be cleared: %+v", it)
			}
		}
	}
	if !foundChild {
		t.Fatalf("reinspection should remain after parent delete: %s", string(body))
	}
	resp, body = s.env.doJSON(http.MethodGet, base+"/issues", s.owner.Token, nil)
	assertStatus(t, "list issues after inspection delete", resp, body, http.StatusOK)
	var issueList struct {
		Items []struct {
			ID           string `json:"id"`
			InspectionID string `json:"inspectionId"`
		} `json:"items"`
	}
	if err := json.Unmarshal(body, &issueList); err != nil {
		t.Fatalf("decode issues: %v", err)
	}
	foundLinked := false
	for _, it := range issueList.Items {
		if it.ID == linkedIssue.ID {
			foundLinked = true
			if it.InspectionID != "" {
				t.Fatalf("issue inspectionId should be cleared: %+v", it)
			}
		}
	}
	if !foundLinked {
		t.Fatalf("linked issue should remain after inspection delete: %s", string(body))
	}
	resp, body = s.env.doJSON(http.MethodDelete, base+"/inspections/"+ins.ID, s.owner.Token, nil)
	assertStatus(t, "delete missing inspection", resp, body, http.StatusNotFound)

	resp, body = s.env.doJSON(http.MethodDelete, base+"/issues/"+linkedIssue.ID, s.owner.Token, nil)
	assertStatus(t, "owner delete issue", resp, body, http.StatusOK)
	resp, body = s.env.doJSON(http.MethodGet, base+"/issues", s.owner.Token, nil)
	assertStatus(t, "list issues after delete", resp, body, http.StatusOK)
	if strings.Contains(string(body), linkedIssue.ID) {
		t.Fatalf("issue should be removed: %s", string(body))
	}
	resp, body = s.env.doJSON(http.MethodDelete, base+"/issues/"+linkedIssue.ID, s.owner.Token, nil)
	assertStatus(t, "delete missing issue", resp, body, http.StatusNotFound)
}
