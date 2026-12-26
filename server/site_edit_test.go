package main_test

import (
	"net/http"
	"testing"
)

type inspectionEditDTO struct {
	ID             string `json:"id"`
	AuthorName     string `json:"authorName"`
	StageName      string `json:"stageName"`
	RoomName       string `json:"roomName"`
	WallLabel      string `json:"wallLabel"`
	Title          string `json:"title"`
	Result         string `json:"result"`
	IsReinspection bool   `json:"isReinspection"`
	RecordID       string `json:"recordId"`
	Visibility     string `json:"visibility"`
	Notes          string `json:"notes"`
	Created        string `json:"created"`
	Evidence       *struct {
		ID string `json:"id"`
	} `json:"evidence"`
}

type issueEditDTO struct {
	ID             string `json:"id"`
	StageName      string `json:"stageName"`
	RoomName       string `json:"roomName"`
	WallLabel      string `json:"wallLabel"`
	Title          string `json:"title"`
	Description    string `json:"description"`
	AssigneeID     string `json:"assigneeId"`
	AssigneeName   string `json:"assigneeName"`
	DueDate        string `json:"dueDate"`
	Status         string `json:"status"`
	InspectionID   string `json:"inspectionId"`
	BeforeRecordID string `json:"beforeRecordId"`
	Created        string `json:"created"`
	History        []struct {
		Action string `json:"action"`
	} `json:"history"`
}

func TestSiteInspectionEditPermissionsAndFields(t *testing.T) {
	s := setupDeleteTest(t)
	base := "/api/renovation/v1/projects/" + s.projectID
	png := makeSamplePNG(t)

	resp, body := s.env.doMultipartRecord(s.projectID, s.owner.Token, map[string]string{
		"content":    "水电验收现场记录",
		"visibility": "shared",
	}, "shared-inspect.png", png)
	assertStatus(t, "create shared record", resp, body, http.StatusCreated)
	sharedRec := decodeBody[struct {
		ID string `json:"id"`
	}](t, body)
	resp, body = s.env.doMultipartRecord(s.projectID, s.owner.Token, map[string]string{
		"content":    "仅家人可见的验收记录",
		"visibility": "family",
	}, "family-inspect.png", png)
	assertStatus(t, "create family record", resp, body, http.StatusCreated)
	familyRec := decodeBody[struct {
		ID string `json:"id"`
	}](t, body)

	resp, body = s.env.doJSON(http.MethodPost, base+"/inspections", s.owner.Token, map[string]any{
		"stageName":  "水电",
		"roomName":   "主卧",
		"wallLabel":  "北墙",
		"title":      "强弱电间距检查",
		"result":     "fail",
		"recordId":   sharedRec.ID,
		"visibility": "shared",
		"notes":      "初始说明",
	})
	assertStatus(t, "create inspection", resp, body, http.StatusCreated)
	ins := decodeBody[inspectionEditDTO](t, body)
	if ins.ID == "" || ins.Created == "" || ins.AuthorName != s.owner.Name {
		t.Fatalf("unexpected created inspection: %+v", ins)
	}

	for _, tc := range []struct {
		name  string
		token string
		want  int
	}{
		{"guest cannot edit inspection", s.guest.Token, http.StatusForbidden},
		{"collaborator cannot edit inspection", s.collab.Token, http.StatusForbidden},
		{"outsider cannot edit inspection", s.outsider.Token, http.StatusNotFound},
	} {
		resp, body := s.env.doJSON(http.MethodPatch, base+"/inspections/"+ins.ID, tc.token, map[string]any{"title": "越权"})
		assertStatus(t, tc.name, resp, body, tc.want)
	}

	otherProject := createProjectForTest(t, s.env, s.owner.Token, "另一个验收项目")
	resp, body = s.env.doJSON(http.MethodPatch, "/api/renovation/v1/projects/"+otherProject+"/inspections/"+ins.ID, s.owner.Token, map[string]any{"title": "跨项目"})
	assertStatus(t, "cross-project inspection edit", resp, body, http.StatusNotFound)

	resp, body = s.env.doJSON(http.MethodPatch, base+"/inspections/"+ins.ID, s.owner.Token, map[string]any{"title": " "})
	assertStatus(t, "empty inspection title", resp, body, http.StatusBadRequest)
	resp, body = s.env.doJSON(http.MethodPatch, base+"/inspections/"+ins.ID, s.owner.Token, map[string]any{"result": "unknown"})
	assertStatus(t, "invalid inspection result", resp, body, http.StatusBadRequest)
	resp, body = s.env.doJSON(http.MethodPatch, base+"/inspections/"+ins.ID, s.owner.Token, map[string]any{"recordId": familyRec.ID})
	assertStatus(t, "shared inspection private record mismatch", resp, body, http.StatusBadRequest)
	resp, body = s.env.doJSON(http.MethodPatch, base+"/inspections/"+ins.ID, s.owner.Token, map[string]any{"recordId": "missing-record"})
	assertStatus(t, "inspection invalid record", resp, body, http.StatusBadRequest)

	resp, body = s.env.doJSON(http.MethodPatch, base+"/inspections/"+ins.ID, s.owner.Token, map[string]any{
		"stageName": "水电",
		"roomName":  "次卫",
		"wallLabel": "东墙",
		"title":     "水电复验检查",
		"result":    "pass",
		"recordId":  sharedRec.ID,
		"notes":     "复查已通过",
	})
	assertStatus(t, "owner edit inspection", resp, body, http.StatusOK)
	edited := decodeBody[inspectionEditDTO](t, body)
	if edited.Title != "水电复验检查" || edited.Result != "pass" || edited.RoomName != "次卫" || edited.WallLabel != "东墙" || edited.Notes != "复查已通过" {
		t.Fatalf("inspection edit fields not applied: %+v", edited)
	}
	if edited.AuthorName != ins.AuthorName || edited.Created != ins.Created || edited.Visibility != "shared" {
		t.Fatalf("inspection edit must preserve author, created and visibility: %+v", edited)
	}
	if edited.Evidence == nil || edited.Evidence.ID != sharedRec.ID {
		t.Fatalf("inspection edit must update linked record evidence: %+v", edited)
	}

	resp, body = s.env.doJSON(http.MethodPatch, base+"/inspections/"+ins.ID, s.owner.Token, map[string]any{
		"roomName":  "",
		"wallLabel": "",
		"recordId":  "",
		"notes":     "",
	})
	assertStatus(t, "clear inspection optional fields", resp, body, http.StatusOK)
	cleared := decodeBody[inspectionEditDTO](t, body)
	if cleared.RoomName != "" || cleared.WallLabel != "" || cleared.RecordID != "" || cleared.Evidence != nil || cleared.Notes != "" {
		t.Fatalf("inspection optional fields should be cleared: %+v", cleared)
	}
}

func TestSiteIssueEditPermissionsAndFields(t *testing.T) {
	s := setupDeleteTest(t)
	base := "/api/renovation/v1/projects/" + s.projectID
	png := makeSamplePNG(t)

	resp, body := s.env.doMultipartRecord(s.projectID, s.owner.Token, map[string]string{
		"content":    "整改前现场记录",
		"visibility": "shared",
	}, "before-issue.png", png)
	assertStatus(t, "create shared record", resp, body, http.StatusCreated)
	sharedRec := decodeBody[struct {
		ID string `json:"id"`
	}](t, body)
	resp, body = s.env.doMultipartRecord(s.projectID, s.owner.Token, map[string]string{
		"content":    "仅家人可见的整改记录",
		"visibility": "family",
	}, "family-issue.png", png)
	assertStatus(t, "create family record", resp, body, http.StatusCreated)
	familyRec := decodeBody[struct {
		ID string `json:"id"`
	}](t, body)

	resp, body = s.env.doJSON(http.MethodPost, base+"/inspections", s.owner.Token, map[string]any{
		"stageName": "水电",
		"title":     "水电验收",
		"result":    "fail",
	})
	assertStatus(t, "create inspection", resp, body, http.StatusCreated)
	ins := decodeBody[struct {
		ID string `json:"id"`
	}](t, body)

	resp, body = s.env.doJSON(http.MethodPost, base+"/issues", s.owner.Token, map[string]any{
		"inspectionId":   ins.ID,
		"stageName":      "水电",
		"roomName":       "主卧",
		"wallLabel":      "北墙",
		"title":          "补装等电位",
		"description":    "初始问题描述",
		"dueDate":        "2026-12-30",
		"beforeRecordId": sharedRec.ID,
		"visibility":     "shared",
	})
	assertStatus(t, "create issue", resp, body, http.StatusCreated)
	iss := decodeBody[issueEditDTO](t, body)
	if iss.ID == "" || iss.Status != "open" || len(iss.History) != 1 {
		t.Fatalf("unexpected created issue: %+v", iss)
	}

	for _, tc := range []struct {
		name  string
		token string
		want  int
	}{
		{"guest cannot edit issue", s.guest.Token, http.StatusForbidden},
		{"collaborator cannot edit issue", s.collab.Token, http.StatusForbidden},
		{"outsider cannot edit issue", s.outsider.Token, http.StatusNotFound},
	} {
		resp, body := s.env.doJSON(http.MethodPatch, base+"/issues/"+iss.ID, tc.token, map[string]any{
			"action": "edit",
			"title":  "越权修改",
		})
		assertStatus(t, tc.name, resp, body, tc.want)
	}

	otherProject := createProjectForTest(t, s.env, s.owner.Token, "另一个整改项目")
	resp, body = s.env.doJSON(http.MethodPatch, "/api/renovation/v1/projects/"+otherProject+"/issues/"+iss.ID, s.owner.Token, map[string]any{
		"action": "edit",
		"title":  "跨项目修改",
	})
	assertStatus(t, "cross-project issue edit", resp, body, http.StatusNotFound)

	resp, body = s.env.doJSON(http.MethodPatch, base+"/issues/"+iss.ID, s.owner.Token, map[string]any{
		"action": "edit",
		"title":  " ",
	})
	assertStatus(t, "empty issue title", resp, body, http.StatusBadRequest)
	resp, body = s.env.doJSON(http.MethodPatch, base+"/issues/"+iss.ID, s.owner.Token, map[string]any{
		"action":     "edit",
		"assigneeId": "missing-user",
	})
	assertStatus(t, "invalid issue assignee", resp, body, http.StatusBadRequest)
	resp, body = s.env.doJSON(http.MethodPatch, base+"/issues/"+iss.ID, s.owner.Token, map[string]any{
		"action":         "edit",
		"beforeRecordId": familyRec.ID,
	})
	assertStatus(t, "shared issue private record mismatch", resp, body, http.StatusBadRequest)
	resp, body = s.env.doJSON(http.MethodPatch, base+"/issues/"+iss.ID, s.owner.Token, map[string]any{
		"action":         "edit",
		"beforeRecordId": "missing-record",
	})
	assertStatus(t, "issue invalid record", resp, body, http.StatusBadRequest)

	resp, body = s.env.doJSON(http.MethodPatch, base+"/issues/"+iss.ID, s.owner.Token, map[string]any{
		"action":         "edit",
		"title":          "补装卫生间等电位",
		"description":    "已调整的问题描述",
		"stageName":      "水电",
		"roomName":       "次卫",
		"wallLabel":      "东墙",
		"assigneeId":     s.collab.ID,
		"dueDate":        "2026-12-31",
		"beforeRecordId": sharedRec.ID,
	})
	assertStatus(t, "owner edit issue", resp, body, http.StatusOK)
	edited := decodeBody[issueEditDTO](t, body)
	if edited.Title != "补装卫生间等电位" || edited.Description != "已调整的问题描述" ||
		edited.RoomName != "次卫" || edited.WallLabel != "东墙" ||
		edited.AssigneeID != s.collab.ID || edited.AssigneeName != s.collab.Name ||
		edited.DueDate != "2026-12-31" || edited.BeforeRecordID != sharedRec.ID {
		t.Fatalf("issue edit fields not applied: %+v", edited)
	}
	if edited.Status != "open" || edited.InspectionID != ins.ID || edited.Created != iss.Created {
		t.Fatalf("issue edit must preserve status, inspection and created: %+v", edited)
	}
	if len(edited.History) != 2 || edited.History[1].Action != "edited" {
		t.Fatalf("issue edit should append history entry: %+v", edited.History)
	}

	resp, body = s.env.doJSON(http.MethodPatch, base+"/issues/"+iss.ID, s.owner.Token, map[string]any{
		"action":         "edit",
		"description":    "",
		"assigneeId":     "",
		"dueDate":        "",
		"beforeRecordId": "",
	})
	assertStatus(t, "clear issue optional fields", resp, body, http.StatusOK)
	cleared := decodeBody[issueEditDTO](t, body)
	if cleared.Description != "" || cleared.AssigneeID != "" || cleared.AssigneeName != "" || cleared.DueDate != "" || cleared.BeforeRecordID != "" || cleared.Title != edited.Title {
		t.Fatalf("issue optional fields should be cleared while preserving title: %+v", cleared)
	}
}
