package site

import (
	"bytes"
	"database/sql"
	"encoding/csv"
	"encoding/json"
	"errors"
	"net/http"
	"strconv"
	"strings"
	"time"

	"github.com/Extra2001/renojot/server/internal/authz"
	"github.com/pocketbase/dbx"
	"github.com/pocketbase/pocketbase/apis"
	"github.com/pocketbase/pocketbase/core"
)

var defaultStageTemplates = []string{
	"原状与拆除",
	"水电",
	"防水",
	"瓦工",
	"木工",
	"油工",
	"定制",
	"安装与竣工",
}

// RegisterRoutes mounts M3 site construction stages, tasks, inspections, issues, and stage export APIs.
func RegisterRoutes(se *core.ServeEvent) {
	authed := se.Router.Group("/api/renovation/v1")
	authed.Bind(apis.RequireAuth("users"))

	// 阶段模板（可增删、跳过、并行）
	authed.GET("/projects/{id}/stages", handleListStages)
	authed.POST("/projects/{id}/stages", handleCreateStage)
	authed.POST("/projects/{id}/stages/init-defaults", handleInitDefaultStages)
	authed.PATCH("/projects/{id}/stages/{stageId}", handleUpdateStage)
	authed.DELETE("/projects/{id}/stages/{stageId}", handleDeleteStage)

	// 前置待办与当前节点优先任务
	authed.GET("/projects/{id}/tasks", handleListTasks)
	authed.POST("/projects/{id}/tasks", handleCreateTask)
	authed.PATCH("/projects/{id}/tasks/{taskId}", handleUpdateTask)
	authed.DELETE("/projects/{id}/tasks/{taskId}", handleDeleteTask)

	// 施工验收与分次复验（原记录不可被复验覆盖）
	authed.GET("/projects/{id}/inspections", handleListInspections)
	authed.POST("/projects/{id}/inspections", handleCreateInspection)
	authed.PATCH("/projects/{id}/inspections/{inspectionId}", handleUpdateInspection)
	authed.DELETE("/projects/{id}/inspections/{inspectionId}", handleDeleteInspection)

	// 整改事项与复验轨迹（保留整改前后两批照片，工长仅可反馈分配给自己的事项）
	authed.GET("/projects/{id}/issues", handleListIssues)
	authed.POST("/projects/{id}/issues", handleCreateIssue)
	authed.PATCH("/projects/{id}/issues/{issueId}", handleUpdateIssue)
	authed.DELETE("/projects/{id}/issues/{issueId}", handleDeleteIssue)

	// 按阶段导出施工记录与验收清单（严格按成员权限隔离，工长绝不读到家庭私密记录或价格）
	authed.GET("/projects/{id}/export/stage-report.csv", handleExportStageReportCSV)
}

// ===== 阶段管理 =====

func handleListStages(e *core.RequestEvent) error {
	projectID := e.Request.PathValue("id")
	member, err := authz.RequireProjectMember(e, projectID)
	if err != nil {
		return err
	}

	filter := "project = {:project}"
	if !member.IsFamilyMember() {
		filter += " && visibility = 'shared'"
	}
	recs, err := e.App.FindRecordsByFilter("stages", filter, "sortOrder,created", 100, 0, dbx.Params{"project": projectID})
	if err != nil {
		return e.InternalServerError("读取施工阶段失败", err)
	}
	out := make([]map[string]any, 0, len(recs))
	for _, r := range recs {
		out = append(out, serializeStage(r))
	}
	return e.JSON(http.StatusOK, map[string]any{"items": out})
}

func handleInitDefaultStages(e *core.RequestEvent) error {
	projectID := e.Request.PathValue("id")
	if _, err := authz.RequireFamilyMember(e, projectID); err != nil {
		return err
	}

	existing, _ := e.App.FindAllRecords("stages", dbx.HashExp{"project": projectID})
	if len(existing) == 0 {
		col, err := e.App.FindCollectionByNameOrId("stages")
		if err != nil {
			return e.InternalServerError("读取阶段集合失败", err)
		}
		for i, name := range defaultStageTemplates {
			r := core.NewRecord(col)
			r.Set("project", projectID)
			r.Set("name", name)
			r.Set("sortOrder", i+1)
			r.Set("status", "pending")
			r.Set("visibility", "shared")
			if err := e.App.Save(r); err != nil {
				return e.InternalServerError("初始化阶段模板失败", err)
			}
		}
	}
	return handleListStages(e)
}

type stageReq struct {
	Name       *string `json:"name"`
	SortOrder  *int    `json:"sortOrder"`
	Status     *string `json:"status"`
	Visibility *string `json:"visibility"`
	Notes      *string `json:"notes"`
}

func handleCreateStage(e *core.RequestEvent) error {
	projectID := e.Request.PathValue("id")
	if _, err := authz.RequireFamilyMember(e, projectID); err != nil {
		return err
	}
	var req stageReq
	if err := e.BindBody(&req); err != nil {
		return authz.WriteError(e, http.StatusBadRequest, "invalid_body", "请求参数格式不正确", nil)
	}
	name := ""
	if req.Name != nil {
		name = strings.TrimSpace(*req.Name)
	}
	if name == "" {
		return authz.WriteError(e, http.StatusBadRequest, "invalid_name", "请填写施工阶段名称", nil)
	}

	col, err := e.App.FindCollectionByNameOrId("stages")
	if err != nil {
		return e.InternalServerError("读取阶段集合失败", err)
	}
	r := core.NewRecord(col)
	r.Set("project", projectID)
	r.Set("name", name)
	order := 10
	if req.SortOrder != nil {
		order = *req.SortOrder
	}
	r.Set("sortOrder", order)
	status := "pending"
	if req.Status != nil && validStageStatus(*req.Status) {
		status = *req.Status
	}
	r.Set("status", status)
	vis := "shared"
	if req.Visibility != nil && (*req.Visibility == "family" || *req.Visibility == "shared") {
		vis = *req.Visibility
	}
	r.Set("visibility", vis)
	if req.Notes != nil {
		r.Set("notes", strings.TrimSpace(*req.Notes))
	}
	if err := e.App.Save(r); err != nil {
		return e.InternalServerError("新增阶段失败", err)
	}
	return e.JSON(http.StatusCreated, serializeStage(r))
}

func handleUpdateStage(e *core.RequestEvent) error {
	projectID := e.Request.PathValue("id")
	stageID := e.Request.PathValue("stageId")
	if _, err := authz.RequireFamilyMember(e, projectID); err != nil {
		return err
	}
	r, err := e.App.FindRecordById("stages", stageID)
	if err != nil || r.GetString("project") != projectID {
		return e.NotFoundError("施工阶段不存在", nil)
	}
	var req stageReq
	if err := e.BindBody(&req); err != nil {
		return authz.WriteError(e, http.StatusBadRequest, "invalid_body", "请求参数格式不正确", nil)
	}
	if req.Name != nil && strings.TrimSpace(*req.Name) != "" {
		r.Set("name", strings.TrimSpace(*req.Name))
	}
	if req.SortOrder != nil {
		r.Set("sortOrder", *req.SortOrder)
	}
	if req.Status != nil && validStageStatus(*req.Status) {
		r.Set("status", *req.Status)
	}
	if req.Visibility != nil && (*req.Visibility == "family" || *req.Visibility == "shared") {
		r.Set("visibility", *req.Visibility)
	}
	if req.Notes != nil {
		r.Set("notes", strings.TrimSpace(*req.Notes))
	}
	if err := e.App.Save(r); err != nil {
		return e.InternalServerError("更新阶段失败", err)
	}
	return e.JSON(http.StatusOK, serializeStage(r))
}

func handleDeleteStage(e *core.RequestEvent) error {
	projectID := e.Request.PathValue("id")
	stageID := e.Request.PathValue("stageId")
	if _, err := authz.RequireFamilyMember(e, projectID); err != nil {
		return err
	}
	r, err := e.App.FindRecordById("stages", stageID)
	if err != nil || r.GetString("project") != projectID {
		return e.NotFoundError("施工阶段不存在", nil)
	}
	if err := e.App.Delete(r); err != nil {
		return e.InternalServerError("删除阶段失败", err)
	}
	return e.JSON(http.StatusOK, map[string]any{"deletedId": stageID})
}

// ===== 前置待办与当前节点优先任务 =====

func handleListTasks(e *core.RequestEvent) error {
	projectID := e.Request.PathValue("id")
	member, err := authz.RequireProjectMember(e, projectID)
	if err != nil {
		return err
	}

	filter := "project = {:project}"
	params := dbx.Params{"project": projectID}
	if !member.IsFamilyMember() {
		filter += " && visibility = 'shared'"
	}
	if st := strings.TrimSpace(e.Request.URL.Query().Get("status")); st == "open" || st == "done" {
		filter += " && status = {:status}"
		params["status"] = st
	}
	limit := 200
	if rawTop := strings.TrimSpace(e.Request.URL.Query().Get("top")); rawTop != "" {
		if v, err := strconv.Atoi(rawTop); err == nil && v > 0 && v <= 20 {
			limit = v
		}
	}

	recs, err := e.App.FindRecordsByFilter("tasks", filter, "status,priority,dueDate,-created", limit, 0, params)
	if err != nil {
		return e.InternalServerError("读取待办失败", err)
	}
	out := make([]map[string]any, 0, len(recs))
	for _, r := range recs {
		out = append(out, serializeTask(r))
	}
	return e.JSON(http.StatusOK, map[string]any{"items": out})
}

type taskReq struct {
	Title         *string `json:"title"`
	StageName     *string `json:"stageName"`
	DueDate       *string `json:"dueDate"`
	Priority      *int    `json:"priority"`
	Status        *string `json:"status"`
	Visibility    *string `json:"visibility"`
	AssigneeID    *string `json:"assigneeId"`
	RelatedItemID *string `json:"relatedItemId"`
	Notes         *string `json:"notes"`
}

func handleCreateTask(e *core.RequestEvent) error {
	projectID := e.Request.PathValue("id")
	if _, err := authz.RequireFamilyMember(e, projectID); err != nil {
		return err
	}
	var req taskReq
	if err := e.BindBody(&req); err != nil {
		return authz.WriteError(e, http.StatusBadRequest, "invalid_body", "请求参数格式不正确", nil)
	}
	title := ""
	if req.Title != nil {
		title = strings.TrimSpace(*req.Title)
	}
	if title == "" {
		return authz.WriteError(e, http.StatusBadRequest, "invalid_title", "请填写待办标题", nil)
	}

	col, err := e.App.FindCollectionByNameOrId("tasks")
	if err != nil {
		return e.InternalServerError("读取待办集合失败", err)
	}
	r := core.NewRecord(col)
	r.Set("project", projectID)
	r.Set("createdBy", e.Auth.Id)
	r.Set("title", title)
	if req.StageName != nil {
		r.Set("stageName", strings.TrimSpace(*req.StageName))
	}
	if req.DueDate != nil {
		r.Set("dueDate", strings.TrimSpace(*req.DueDate))
	}
	prio := 2
	if req.Priority != nil && *req.Priority >= 1 && *req.Priority <= 3 {
		prio = *req.Priority
	}
	r.Set("priority", prio)
	r.Set("status", "open")
	vis := "family"
	if req.Visibility != nil && *req.Visibility == "shared" {
		vis = "shared"
	}
	r.Set("visibility", vis)
	if req.AssigneeID != nil && strings.TrimSpace(*req.AssigneeID) != "" {
		aid := strings.TrimSpace(*req.AssigneeID)
		if authz.IsActiveMember(e.App, projectID, aid) {
			r.Set("assignee", aid)
			if u, uErr := e.App.FindRecordById("users", aid); uErr == nil {
				r.Set("assigneeName", authz.DisplayNameForUser(u))
			}
		}
	}
	if req.RelatedItemID != nil && strings.TrimSpace(*req.RelatedItemID) != "" {
		iid := strings.TrimSpace(*req.RelatedItemID)
		if it, iErr := e.App.FindRecordById("items", iid); iErr == nil && it.GetString("project") == projectID {
			r.Set("relatedItemId", iid)
		}
	}
	if req.Notes != nil {
		r.Set("notes", strings.TrimSpace(*req.Notes))
	}
	if err := e.App.Save(r); err != nil {
		return e.InternalServerError("新增待办失败", err)
	}
	return e.JSON(http.StatusCreated, serializeTask(r))
}

func handleUpdateTask(e *core.RequestEvent) error {
	projectID := e.Request.PathValue("id")
	taskID := e.Request.PathValue("taskId")
	if _, err := authz.RequireFamilyMember(e, projectID); err != nil {
		return err
	}
	r, err := e.App.FindRecordById("tasks", taskID)
	if err != nil || r.GetString("project") != projectID {
		return e.NotFoundError("待办不存在", nil)
	}
	var req taskReq
	if err := e.BindBody(&req); err != nil {
		return authz.WriteError(e, http.StatusBadRequest, "invalid_body", "请求参数格式不正确", nil)
	}
	if req.Title != nil && strings.TrimSpace(*req.Title) != "" {
		r.Set("title", strings.TrimSpace(*req.Title))
	}
	if req.StageName != nil {
		r.Set("stageName", strings.TrimSpace(*req.StageName))
	}
	if req.DueDate != nil {
		r.Set("dueDate", strings.TrimSpace(*req.DueDate))
	}
	if req.Priority != nil && *req.Priority >= 1 && *req.Priority <= 3 {
		r.Set("priority", *req.Priority)
	}
	if req.Status != nil && (*req.Status == "open" || *req.Status == "done") {
		r.Set("status", *req.Status)
	}
	if req.Visibility != nil && (*req.Visibility == "family" || *req.Visibility == "shared") {
		r.Set("visibility", *req.Visibility)
	}
	if req.Notes != nil {
		r.Set("notes", strings.TrimSpace(*req.Notes))
	}
	if err := e.App.Save(r); err != nil {
		return e.InternalServerError("更新待办失败", err)
	}
	return e.JSON(http.StatusOK, serializeTask(r))
}

// ===== 施工验收与分次复验（原记录不可覆盖） =====

func handleListInspections(e *core.RequestEvent) error {
	projectID := e.Request.PathValue("id")
	member, err := authz.RequireProjectMember(e, projectID)
	if err != nil {
		return err
	}
	filter := "project = {:project}"
	params := dbx.Params{"project": projectID}
	if !member.IsFamilyMember() {
		filter += " && visibility = 'shared'"
	}
	if stage := strings.TrimSpace(e.Request.URL.Query().Get("stageName")); stage != "" {
		filter += " && stageName = {:stage}"
		params["stage"] = stage
	}
	if room := strings.TrimSpace(e.Request.URL.Query().Get("roomName")); room != "" {
		filter += " && roomName = {:room}"
		params["room"] = room
	}

	recs, err := e.App.FindRecordsByFilter("inspections", filter, "-created", 300, 0, params)
	if err != nil {
		return e.InternalServerError("读取验收记录失败", err)
	}
	out := make([]map[string]any, 0, len(recs))
	for _, r := range recs {
		out = append(out, serializeInspection(e.App, projectID, r, member.IsFamilyMember()))
	}
	return e.JSON(http.StatusOK, map[string]any{"items": out})
}

type createInspectionReq struct {
	StageName          string `json:"stageName"`
	RoomName           string `json:"roomName"`
	WallLabel          string `json:"wallLabel"`
	Title              string `json:"title"`
	Result             string `json:"result"` // pending | pass | fail | na
	IsReinspection     bool   `json:"isReinspection"`
	ParentInspectionID string `json:"parentInspectionId"`
	RecordID           string `json:"recordId"`
	Visibility         string `json:"visibility"`
	Notes              string `json:"notes"`
}

func handleCreateInspection(e *core.RequestEvent) error {
	projectID := e.Request.PathValue("id")
	if _, err := authz.RequireFamilyMember(e, projectID); err != nil {
		return err
	}
	var req createInspectionReq
	if err := e.BindBody(&req); err != nil {
		return authz.WriteError(e, http.StatusBadRequest, "invalid_body", "请求参数格式不正确", nil)
	}
	stageName := strings.TrimSpace(req.StageName)
	title := strings.TrimSpace(req.Title)
	if stageName == "" || title == "" {
		return authz.WriteError(e, http.StatusBadRequest, "invalid_input", "请填写阶段与验收检查项名称", nil)
	}
	result := strings.TrimSpace(req.Result)
	if result == "" {
		result = "pending"
	}
	switch result {
	case "pending", "pass", "fail", "na":
	default:
		return authz.WriteError(e, http.StatusBadRequest, "invalid_result", "验收结论无效", nil)
	}
	vis := "shared"
	if req.Visibility == "family" {
		vis = "family"
	}

	recID := strings.TrimSpace(req.RecordID)
	if recID != "" {
		rec, rErr := e.App.FindRecordById("records", recID)
		if rErr != nil || rec.GetString("project") != projectID {
			return authz.WriteError(e, http.StatusBadRequest, "invalid_record", "关联现场记录不存在或不属于当前项目", nil)
		}
		// 家庭记录不可因关联到共享验收扩大权限：若关联的是私密家庭记录，验收项也不得向外暴露该记录
		if vis == "shared" && rec.GetString("visibility") != "shared" {
			return authz.WriteError(e, http.StatusBadRequest, "visibility_mismatch", "共享验收项不能关联仅家庭可见的私密记录，请先选择共享施工记录", nil)
		}
	}

	col, err := e.App.FindCollectionByNameOrId("inspections")
	if err != nil {
		return e.InternalServerError("读取验收集合失败", err)
	}
	ins := core.NewRecord(col)
	ins.Set("project", projectID)
	ins.Set("createdBy", e.Auth.Id)
	ins.Set("authorName", authz.DisplayNameForUser(e.Auth))
	ins.Set("stageName", stageName)
	ins.Set("roomName", strings.TrimSpace(req.RoomName))
	ins.Set("wallLabel", strings.TrimSpace(req.WallLabel))
	ins.Set("title", title)
	ins.Set("result", result)
	ins.Set("isReinspection", req.IsReinspection || strings.TrimSpace(req.ParentInspectionID) != "")
	ins.Set("parentInspectionId", strings.TrimSpace(req.ParentInspectionID))
	ins.Set("record", recID)
	ins.Set("visibility", vis)
	ins.Set("notes", strings.TrimSpace(req.Notes))
	if err := e.App.Save(ins); err != nil {
		return e.InternalServerError("保存验收记录失败", err)
	}
	return e.JSON(http.StatusCreated, serializeInspection(e.App, projectID, ins, true))
}

type updateInspectionReq struct {
	StageName *string `json:"stageName"`
	RoomName  *string `json:"roomName"`
	WallLabel *string `json:"wallLabel"`
	Title     *string `json:"title"`
	Result    *string `json:"result"`
	RecordID  *string `json:"recordId"`
	Notes     *string `json:"notes"`
}

func handleUpdateInspection(e *core.RequestEvent) error {
	projectID := e.Request.PathValue("id")
	inspectionID := e.Request.PathValue("inspectionId")
	if _, err := authz.RequireFamilyMember(e, projectID); err != nil {
		return err
	}
	ins, err := e.App.FindRecordById("inspections", inspectionID)
	if err != nil || ins.GetString("project") != projectID {
		return e.NotFoundError("验收记录不存在", nil)
	}
	var req updateInspectionReq
	if err := e.BindBody(&req); err != nil {
		return authz.WriteError(e, http.StatusBadRequest, "invalid_body", "请求参数格式不正确", nil)
	}

	stageName := ins.GetString("stageName")
	if req.StageName != nil {
		stageName = strings.TrimSpace(*req.StageName)
	}
	title := ins.GetString("title")
	if req.Title != nil {
		title = strings.TrimSpace(*req.Title)
	}
	if stageName == "" || title == "" {
		return authz.WriteError(e, http.StatusBadRequest, "invalid_input", "请填写阶段与验收检查项名称", nil)
	}
	result := ins.GetString("result")
	if req.Result != nil {
		result = strings.TrimSpace(*req.Result)
	}
	if result == "" {
		result = "pending"
	}
	switch result {
	case "pending", "pass", "fail", "na":
	default:
		return authz.WriteError(e, http.StatusBadRequest, "invalid_result", "验收结论无效", nil)
	}

	recordID := ins.GetString("record")
	if req.RecordID != nil {
		recordID = strings.TrimSpace(*req.RecordID)
	}
	if recordID != "" {
		rec, rErr := e.App.FindRecordById("records", recordID)
		if rErr != nil || rec.GetString("project") != projectID {
			return authz.WriteError(e, http.StatusBadRequest, "invalid_record", "关联现场记录不存在或不属于当前项目", nil)
		}
		// 验收记录沿用原可见范围；共享验收不允许关联仅家庭可见的私密记录。
		if ins.GetString("visibility") != "family" && rec.GetString("visibility") != "shared" {
			return authz.WriteError(e, http.StatusBadRequest, "visibility_mismatch", "共享验收项不能关联仅家庭可见的私密记录，请先选择共享施工记录", nil)
		}
	}

	ins.Set("stageName", stageName)
	ins.Set("title", title)
	ins.Set("result", result)
	ins.Set("record", recordID)
	if req.RoomName != nil {
		ins.Set("roomName", strings.TrimSpace(*req.RoomName))
	}
	if req.WallLabel != nil {
		ins.Set("wallLabel", strings.TrimSpace(*req.WallLabel))
	}
	if req.Notes != nil {
		ins.Set("notes", strings.TrimSpace(*req.Notes))
	}
	if err := e.App.Save(ins); err != nil {
		return e.InternalServerError("更新验收记录失败", err)
	}
	return e.JSON(http.StatusOK, serializeInspection(e.App, projectID, ins, true))
}

// ===== 整改与复验（保留前后两批照片，工长仅可反馈分配给自己的事项） =====

type issueHistoryEntry struct {
	Action    string `json:"action"`
	ActorName string `json:"actorName"`
	Note      string `json:"note"`
	RecordID  string `json:"recordId,omitempty"`
	At        string `json:"at"`
}

func handleListIssues(e *core.RequestEvent) error {
	projectID := e.Request.PathValue("id")
	member, err := authz.RequireProjectMember(e, projectID)
	if err != nil {
		return err
	}

	filter := "project = {:project}"
	params := dbx.Params{"project": projectID}
	if !member.IsFamilyMember() {
		filter += " && visibility = 'shared'"
	}
	if stage := strings.TrimSpace(e.Request.URL.Query().Get("stageName")); stage != "" {
		filter += " && stageName = {:stage}"
		params["stage"] = stage
	}

	recs, err := e.App.FindRecordsByFilter("issues", filter, "-created", 300, 0, params)
	if err != nil {
		return e.InternalServerError("读取整改清单失败", err)
	}

	unresolvedCount := 0
	out := make([]map[string]any, 0, len(recs))
	for _, r := range recs {
		st := r.GetString("status")
		if st == "open" || st == "in_progress" || st == "fixed_pending_verify" {
			unresolvedCount++
		}
		out = append(out, serializeIssue(e.App, projectID, r, member.IsFamilyMember()))
	}
	return e.JSON(http.StatusOK, map[string]any{
		"items":           out,
		"unresolvedCount": unresolvedCount,
	})
}

type createIssueReq struct {
	InspectionID   string `json:"inspectionId"`
	StageName      string `json:"stageName"`
	RoomName       string `json:"roomName"`
	WallLabel      string `json:"wallLabel"`
	Title          string `json:"title"`
	Description    string `json:"description"`
	AssigneeID     string `json:"assigneeId"`
	DueDate        string `json:"dueDate"`
	BeforeRecordID string `json:"beforeRecordId"`
	Visibility     string `json:"visibility"`
}

func handleCreateIssue(e *core.RequestEvent) error {
	projectID := e.Request.PathValue("id")
	if _, err := authz.RequireFamilyMember(e, projectID); err != nil {
		return err
	}
	var req createIssueReq
	if err := e.BindBody(&req); err != nil {
		return authz.WriteError(e, http.StatusBadRequest, "invalid_body", "请求参数格式不正确", nil)
	}
	title := strings.TrimSpace(req.Title)
	if title == "" {
		return authz.WriteError(e, http.StatusBadRequest, "invalid_title", "请填写整改事项标题", nil)
	}

	vis := "shared"
	if req.Visibility == "family" {
		vis = "family"
	}

	beforeID := strings.TrimSpace(req.BeforeRecordID)
	if beforeID != "" {
		rec, rErr := e.App.FindRecordById("records", beforeID)
		if rErr != nil || rec.GetString("project") != projectID {
			return authz.WriteError(e, http.StatusBadRequest, "invalid_record", "整改前照片记录不存在或不属于当前项目", nil)
		}
		if vis == "shared" && rec.GetString("visibility") != "shared" {
			return authz.WriteError(e, http.StatusBadRequest, "visibility_mismatch", "共享整改项不能关联仅家庭可见的私密记录", nil)
		}
	}

	var assigneeID, assigneeName string
	if aid := strings.TrimSpace(req.AssigneeID); aid != "" {
		if !authz.IsActiveMember(e.App, projectID, aid) {
			return authz.WriteError(e, http.StatusBadRequest, "invalid_assignee", "责任人必须是当前项目成员", nil)
		}
		assigneeID = aid
		if u, err := e.App.FindRecordById("users", aid); err == nil {
			assigneeName = authz.DisplayNameForUser(u)
		}
	}

	history := []issueHistoryEntry{
		{
			Action:    "created",
			ActorName: authz.DisplayNameForUser(e.Auth),
			Note:      strings.TrimSpace(req.Description),
			RecordID:  beforeID,
			At:        time.Now().UTC().Format(time.RFC3339),
		},
	}
	histBytes, _ := json.Marshal(history)

	col, err := e.App.FindCollectionByNameOrId("issues")
	if err != nil {
		return e.InternalServerError("读取整改集合失败", err)
	}
	iss := core.NewRecord(col)
	iss.Set("project", projectID)
	iss.Set("createdBy", e.Auth.Id)
	iss.Set("inspection", strings.TrimSpace(req.InspectionID))
	iss.Set("stageName", strings.TrimSpace(req.StageName))
	iss.Set("roomName", strings.TrimSpace(req.RoomName))
	iss.Set("wallLabel", strings.TrimSpace(req.WallLabel))
	iss.Set("title", title)
	iss.Set("description", strings.TrimSpace(req.Description))
	iss.Set("assignee", assigneeID)
	iss.Set("assigneeName", assigneeName)
	iss.Set("dueDate", strings.TrimSpace(req.DueDate))
	iss.Set("status", "open")
	iss.Set("beforeRecord", beforeID)
	iss.Set("historyJson", string(histBytes))
	iss.Set("visibility", vis)
	if err := e.App.Save(iss); err != nil {
		return e.InternalServerError("创建整改事项失败", err)
	}
	return e.JSON(http.StatusCreated, serializeIssue(e.App, projectID, iss, true))
}

type updateIssueReq struct {
	Action           string  `json:"action"` // submit_fix | verify_pass | verify_fail | accept_with_defect | edit
	AfterRecordID    string  `json:"afterRecordId"`
	FeedbackNote     string  `json:"feedbackNote"`
	ReinspectionNote string  `json:"reinspectionNote"`
	Title            *string `json:"title"`
	Description      *string `json:"description"`
	StageName        *string `json:"stageName"`
	RoomName         *string `json:"roomName"`
	WallLabel        *string `json:"wallLabel"`
	AssigneeID       *string `json:"assigneeId"`
	DueDate          *string `json:"dueDate"`
	BeforeRecordID   *string `json:"beforeRecordId"`
}

func handleUpdateIssue(e *core.RequestEvent) error {
	projectID := e.Request.PathValue("id")
	issueID := e.Request.PathValue("issueId")
	member, err := authz.RequireProjectMember(e, projectID)
	if err != nil {
		return err
	}
	if member.IsGuest() {
		return e.ForbiddenError("访客仅可查看共享施工内容", nil)
	}

	iss, err := e.App.FindRecordById("issues", issueID)
	if err != nil || iss.GetString("project") != projectID {
		return e.NotFoundError("整改事项不存在", nil)
	}
	if !member.IsFamilyMember() && iss.GetString("visibility") != "shared" {
		return e.NotFoundError("整改事项不存在", nil)
	}

	var req updateIssueReq
	if err := e.BindBody(&req); err != nil {
		return authz.WriteError(e, http.StatusBadRequest, "invalid_body", "请求参数格式不正确", nil)
	}

	var history []issueHistoryEntry
	_ = json.Unmarshal([]byte(iss.GetString("historyJson")), &history)
	actorName := authz.DisplayNameForUser(e.Auth)

	switch req.Action {
	case "edit":
		if !member.IsFamilyMember() {
			return e.ForbiddenError("仅家庭成员可编辑整改事项", nil)
		}
		if req.Title != nil {
			title := strings.TrimSpace(*req.Title)
			if title == "" {
				return authz.WriteError(e, http.StatusBadRequest, "invalid_title", "请填写整改事项标题", nil)
			}
			iss.Set("title", title)
		}
		if req.Description != nil {
			iss.Set("description", strings.TrimSpace(*req.Description))
		}
		if req.StageName != nil {
			iss.Set("stageName", strings.TrimSpace(*req.StageName))
		}
		if req.RoomName != nil {
			iss.Set("roomName", strings.TrimSpace(*req.RoomName))
		}
		if req.WallLabel != nil {
			iss.Set("wallLabel", strings.TrimSpace(*req.WallLabel))
		}
		if req.DueDate != nil {
			iss.Set("dueDate", strings.TrimSpace(*req.DueDate))
		}
		if req.AssigneeID != nil {
			aid := strings.TrimSpace(*req.AssigneeID)
			if aid == "" {
				iss.Set("assignee", "")
				iss.Set("assigneeName", "")
			} else {
				if !authz.IsActiveMember(e.App, projectID, aid) {
					return authz.WriteError(e, http.StatusBadRequest, "invalid_assignee", "责任人必须是当前项目成员", nil)
				}
				iss.Set("assignee", aid)
				assigneeName := ""
				if u, uErr := e.App.FindRecordById("users", aid); uErr == nil {
					assigneeName = authz.DisplayNameForUser(u)
				}
				iss.Set("assigneeName", assigneeName)
			}
		}
		if req.BeforeRecordID != nil {
			beforeID := strings.TrimSpace(*req.BeforeRecordID)
			if beforeID != "" {
				rec, rErr := e.App.FindRecordById("records", beforeID)
				if rErr != nil || rec.GetString("project") != projectID {
					return authz.WriteError(e, http.StatusBadRequest, "invalid_record", "整改前记录不存在或不属于当前项目", nil)
				}
				if iss.GetString("visibility") != "family" && rec.GetString("visibility") != "shared" {
					return authz.WriteError(e, http.StatusBadRequest, "visibility_mismatch", "共享整改项不能关联仅家庭可见的私密记录", nil)
				}
			}
			iss.Set("beforeRecord", beforeID)
		}
		history = append(history, issueHistoryEntry{
			Action:    "edited",
			ActorName: actorName,
			Note:      "更新整改信息",
			At:        time.Now().UTC().Format(time.RFC3339),
		})

	case "submit_fix":
		// 外部协作者仅可反馈分配给自己的整改事项
		if !member.IsFamilyMember() {
			assignee := iss.GetString("assignee")
			if assignee != "" && assignee != e.Auth.Id {
				return e.ForbiddenError("仅可反馈分配给自己的整改事项", nil)
			}
		}
		afterID := strings.TrimSpace(req.AfterRecordID)
		if afterID != "" {
			rec, rErr := e.App.FindRecordById("records", afterID)
			if rErr != nil || rec.GetString("project") != projectID {
				return authz.WriteError(e, http.StatusBadRequest, "invalid_record", "整改后照片记录不存在或不属于当前项目", nil)
			}
			if iss.GetString("visibility") == "shared" && rec.GetString("visibility") != "shared" {
				return authz.WriteError(e, http.StatusBadRequest, "visibility_mismatch", "共享整改项不能关联仅家庭可见的私密记录", nil)
			}
			// 保留原 beforeRecord 绝不覆盖，独立保存 afterRecord
			iss.Set("afterRecord", afterID)
		}
		iss.Set("feedbackNote", strings.TrimSpace(req.FeedbackNote))
		iss.Set("status", "fixed_pending_verify")
		history = append(history, issueHistoryEntry{
			Action:    "submit_fix",
			ActorName: actorName,
			Note:      strings.TrimSpace(req.FeedbackNote),
			RecordID:  afterID,
			At:        time.Now().UTC().Format(time.RFC3339),
		})

	case "verify_pass", "verify_fail", "accept_with_defect":
		// 复验结论与带遗留项交付仅允许家庭成员确认
		if !member.IsFamilyMember() {
			return e.ForbiddenError("仅家庭成员可确认复验结论", nil)
		}
		note := strings.TrimSpace(req.ReinspectionNote)
		iss.Set("reinspectionNote", note)
		switch req.Action {
		case "verify_pass":
			iss.Set("status", "verified")
		case "verify_fail":
			iss.Set("status", "open")
		case "accept_with_defect":
			iss.Set("status", "accepted_with_defect")
		}
		// 复验追加历史记录，绝不覆盖整改前/整改后照片与旧证据
		history = append(history, issueHistoryEntry{
			Action:    req.Action,
			ActorName: actorName,
			Note:      note,
			RecordID:  iss.GetString("afterRecord"),
			At:        time.Now().UTC().Format(time.RFC3339),
		})

		// 若有关联验收项，自动追加一条新的复验记录，原验收记录保持原样不被覆盖
		if origInsID := iss.GetString("inspection"); origInsID != "" {
			if insCol, cErr := e.App.FindCollectionByNameOrId("inspections"); cErr == nil {
				reIns := core.NewRecord(insCol)
				reIns.Set("project", projectID)
				reIns.Set("createdBy", e.Auth.Id)
				reIns.Set("authorName", actorName)
				reIns.Set("stageName", defaultStr(iss.GetString("stageName"), "施工复验"))
				reIns.Set("roomName", iss.GetString("roomName"))
				reIns.Set("wallLabel", iss.GetString("wallLabel"))
				reIns.Set("title", "复验："+iss.GetString("title"))
				if req.Action == "verify_pass" {
					reIns.Set("result", "pass")
				} else if req.Action == "verify_fail" {
					reIns.Set("result", "fail")
				} else {
					reIns.Set("result", "pending")
				}
				reIns.Set("isReinspection", true)
				reIns.Set("parentInspectionId", origInsID)
				reIns.Set("record", iss.GetString("afterRecord"))
				reIns.Set("visibility", iss.GetString("visibility"))
				reIns.Set("notes", note)
				_ = e.App.Save(reIns)
			}
		}

	default:
		return authz.WriteError(e, http.StatusBadRequest, "invalid_action", "不支持的整改操作", nil)
	}

	histBytes, _ := json.Marshal(history)
	iss.Set("historyJson", string(histBytes))
	if err := e.App.Save(iss); err != nil {
		return e.InternalServerError("更新整改状态失败", err)
	}
	return e.JSON(http.StatusOK, serializeIssue(e.App, projectID, iss, member.IsFamilyMember()))
}

// ===== 按阶段导出施工记录与验收清单（严格按成员权限隔离，工长绝不读到家庭私密内容与价格） =====

func handleExportStageReportCSV(e *core.RequestEvent) error {
	projectID := e.Request.PathValue("id")
	member, err := authz.RequireProjectMember(e, projectID)
	if err != nil {
		return err
	}
	stageName := strings.TrimSpace(e.Request.URL.Query().Get("stageName"))

	recFilter := "project = {:project}"
	recParams := dbx.Params{"project": projectID}
	if !member.IsFamilyMember() {
		recFilter += " && visibility = 'shared'"
	}
	if stageName != "" {
		recFilter += " && stageName = {:stage}"
		recParams["stage"] = stageName
	}

	recs, _ := e.App.FindRecordsByFilter("records", recFilter, "-created", 1000, 0, recParams)
	insRecs, _ := e.App.FindRecordsByFilter("inspections", recFilter, "-created", 1000, 0, recParams)
	issueRecs, _ := e.App.FindRecordsByFilter("issues", recFilter, "-created", 1000, 0, recParams)

	var buf bytes.Buffer
	buf.Write([]byte{0xEF, 0xBB, 0xBF})
	w := csv.NewWriter(&buf)
	_ = w.Write([]string{"类别", "阶段", "房间", "墙面", "标题/记录人", "状态/结论", "内容与备注", "时间"})

	for _, r := range recs {
		_ = w.Write([]string{
			"现场记录",
			sanitizeCell(r.GetString("stageName")),
			sanitizeCell(r.GetString("roomName")),
			sanitizeCell(r.GetString("wallLabel")),
			sanitizeCell(r.GetString("authorName")),
			visibilityZh(r.GetString("visibility")),
			sanitizeCell(r.GetString("content")),
			sanitizeCell(r.GetString("created")),
		})
	}
	for _, ins := range insRecs {
		kind := "验收"
		if ins.GetBool("isReinspection") {
			kind = "复验"
		}
		_ = w.Write([]string{
			kind,
			sanitizeCell(ins.GetString("stageName")),
			sanitizeCell(ins.GetString("roomName")),
			sanitizeCell(ins.GetString("wallLabel")),
			sanitizeCell(ins.GetString("title")),
			inspectionResultZh(ins.GetString("result")),
			sanitizeCell(ins.GetString("notes")),
			sanitizeCell(ins.GetString("created")),
		})
	}
	for _, iss := range issueRecs {
		_ = w.Write([]string{
			"整改",
			sanitizeCell(iss.GetString("stageName")),
			sanitizeCell(iss.GetString("roomName")),
			sanitizeCell(iss.GetString("wallLabel")),
			sanitizeCell(iss.GetString("title")),
			issueStatusZh(iss.GetString("status")),
			sanitizeCell(strings.TrimSpace(iss.GetString("description") + " " + iss.GetString("reinspectionNote"))),
			sanitizeCell(iss.GetString("created")),
		})
	}
	w.Flush()

	e.Response.Header().Set("Content-Type", "text/csv; charset=utf-8")
	e.Response.Header().Set("Content-Disposition", `attachment; filename="renojot-stage-report.csv"`)
	_, err = e.Response.Write(buf.Bytes())
	return err
}

func serializeStage(r *core.Record) map[string]any {
	return map[string]any{
		"id":         r.Id,
		"projectId":  r.GetString("project"),
		"name":       r.GetString("name"),
		"sortOrder":  r.GetInt("sortOrder"),
		"status":     r.GetString("status"),
		"visibility": r.GetString("visibility"),
		"notes":      r.GetString("notes"),
	}
}

func serializeTask(r *core.Record) map[string]any {
	return map[string]any{
		"id":            r.Id,
		"projectId":     r.GetString("project"),
		"title":         r.GetString("title"),
		"stageName":     r.GetString("stageName"),
		"dueDate":       r.GetString("dueDate"),
		"priority":      r.GetInt("priority"),
		"status":        r.GetString("status"),
		"visibility":    r.GetString("visibility"),
		"assigneeId":    r.GetString("assignee"),
		"assigneeName":  r.GetString("assigneeName"),
		"relatedItemId": r.GetString("relatedItemId"),
		"notes":         r.GetString("notes"),
		"created":       r.GetString("created"),
	}
}

func serializeInspection(app core.App, projectID string, r *core.Record, isFamily bool) map[string]any {
	return map[string]any{
		"id":                 r.Id,
		"projectId":          r.GetString("project"),
		"authorName":         r.GetString("authorName"),
		"stageName":          r.GetString("stageName"),
		"roomName":           r.GetString("roomName"),
		"wallLabel":          r.GetString("wallLabel"),
		"title":              r.GetString("title"),
		"result":             r.GetString("result"),
		"isReinspection":     r.GetBool("isReinspection"),
		"parentInspectionId": r.GetString("parentInspectionId"),
		"recordId":           r.GetString("record"),
		"evidence":           loadSafeRecordSummary(app, projectID, r.GetString("record"), isFamily),
		"visibility":         r.GetString("visibility"),
		"notes":              r.GetString("notes"),
		"created":            r.GetString("created"),
	}
}

func serializeIssue(app core.App, projectID string, r *core.Record, isFamily bool) map[string]any {
	var history []issueHistoryEntry
	_ = json.Unmarshal([]byte(r.GetString("historyJson")), &history)
	if history == nil {
		history = make([]issueHistoryEntry, 0)
	}
	return map[string]any{
		"id":               r.Id,
		"projectId":        r.GetString("project"),
		"inspectionId":     r.GetString("inspection"),
		"stageName":        r.GetString("stageName"),
		"roomName":         r.GetString("roomName"),
		"wallLabel":        r.GetString("wallLabel"),
		"title":            r.GetString("title"),
		"description":      r.GetString("description"),
		"assigneeId":       r.GetString("assignee"),
		"assigneeName":     r.GetString("assigneeName"),
		"dueDate":          r.GetString("dueDate"),
		"status":           r.GetString("status"),
		"beforeRecordId":   r.GetString("beforeRecord"),
		"afterRecordId":    r.GetString("afterRecord"),
		"beforeEvidence":   loadSafeRecordSummary(app, projectID, r.GetString("beforeRecord"), isFamily),
		"afterEvidence":    loadSafeRecordSummary(app, projectID, r.GetString("afterRecord"), isFamily),
		"feedbackNote":     r.GetString("feedbackNote"),
		"reinspectionNote": r.GetString("reinspectionNote"),
		"history":          history,
		"visibility":       r.GetString("visibility"),
		"created":          r.GetString("created"),
	}
}

// loadSafeRecordSummary resolves a linked record ONLY if it belongs to the project AND satisfies caller's visibility.
func loadSafeRecordSummary(app core.App, projectID, recordID string, isFamily bool) any {
	if recordID == "" {
		return nil
	}
	rec, err := app.FindRecordById("records", recordID)
	if err != nil || rec.GetString("project") != projectID {
		return nil
	}
	if !isFamily && rec.GetString("visibility") != "shared" {
		return nil
	}
	atts, _ := app.FindRecordsByFilter("attachments", "record = {:rec}", "created", 20, 0, dbx.Params{"rec": rec.Id})
	attDTOs := make([]map[string]any, 0, len(atts))
	for _, a := range atts {
		attDTOs = append(attDTOs, map[string]any{
			"id":           a.Id,
			"collectionId": a.Collection().Id,
			"projectId":    a.GetString("project"),
			"recordId":     a.GetString("record"),
			"fileName":     a.GetString("file"),
			"originalName": a.GetString("originalName"),
			"mimeType":     a.GetString("mimeType"),
			"sizeBytes":    a.GetInt("sizeBytes"),
			"created":      a.GetString("created"),
		})
	}
	return map[string]any{
		"id":          rec.Id,
		"authorName":  rec.GetString("authorName"),
		"content":     rec.GetString("content"),
		"roomName":    rec.GetString("roomName"),
		"wallLabel":   rec.GetString("wallLabel"),
		"stageName":   rec.GetString("stageName"),
		"created":     rec.GetString("created"),
		"attachments": attDTOs,
	}
}

func validStageStatus(s string) bool {
	switch s {
	case "pending", "in_progress", "done", "skipped":
		return true
	default:
		return false
	}
}

func defaultStr(v, fallback string) string {
	if strings.TrimSpace(v) == "" {
		return fallback
	}
	return strings.TrimSpace(v)
}

func sanitizeCell(s string) string {
	if s == "" {
		return ""
	}
	switch s[0] {
	case '=', '+', '-', '@', '\t', '\r':
		return "'" + s
	default:
		return s
	}
}

func visibilityZh(v string) string {
	if v == "shared" {
		return "已共享施工方"
	}
	return "仅家庭可见"
}

func inspectionResultZh(r string) string {
	switch r {
	case "pass":
		return "通过"
	case "fail":
		return "不通过"
	case "na":
		return "不适用"
	default:
		return "待确认"
	}
}

func issueStatusZh(s string) string {
	switch s {
	case "open":
		return "待整改"
	case "in_progress":
		return "整改中"
	case "fixed_pending_verify":
		return "待复验"
	case "verified":
		return "复验通过"
	case "accepted_with_defect":
		return "带遗留项交付"
	default:
		return s
	}
}

func handleDeleteTask(e *core.RequestEvent) error {
	projectID := e.Request.PathValue("id")
	taskID := e.Request.PathValue("taskId")
	if _, err := authz.RequireFamilyMember(e, projectID); err != nil {
		return err
	}
	r, err := e.App.FindRecordById("tasks", taskID)
	if err != nil || r.GetString("project") != projectID {
		return e.NotFoundError("待办不存在", nil)
	}
	if err := e.App.Delete(r); err != nil {
		return e.InternalServerError("删除待办失败", err)
	}
	return e.JSON(http.StatusOK, map[string]any{"deletedId": taskID})
}

func handleDeleteInspection(e *core.RequestEvent) error {
	projectID := e.Request.PathValue("id")
	inspectionID := e.Request.PathValue("inspectionId")
	if _, err := authz.RequireFamilyMember(e, projectID); err != nil {
		return err
	}
	errNotFound := errors.New("not_found")
	err := e.App.RunInTransaction(func(txApp core.App) error {
		r, err := txApp.FindRecordById("inspections", inspectionID)
		if err != nil || r.GetString("project") != projectID {
			return errNotFound
		}
		children, err := txApp.FindAllRecords("inspections", dbx.HashExp{
			"project":            projectID,
			"parentInspectionId": inspectionID,
		})
		if err != nil {
			return err
		}
		for _, child := range children {
			child.Set("parentInspectionId", "")
			if err := txApp.Save(child); err != nil {
				return err
			}
		}
		return txApp.Delete(r)
	})
	if err != nil {
		if errors.Is(err, errNotFound) || errors.Is(err, sql.ErrNoRows) {
			return e.NotFoundError("验收记录不存在", nil)
		}
		return e.InternalServerError("删除验收记录失败", err)
	}
	return e.JSON(http.StatusOK, map[string]any{"deletedId": inspectionID})
}

func handleDeleteIssue(e *core.RequestEvent) error {
	projectID := e.Request.PathValue("id")
	issueID := e.Request.PathValue("issueId")
	if _, err := authz.RequireFamilyMember(e, projectID); err != nil {
		return err
	}
	r, err := e.App.FindRecordById("issues", issueID)
	if err != nil || r.GetString("project") != projectID {
		return e.NotFoundError("整改事项不存在", nil)
	}
	if err := e.App.Delete(r); err != nil {
		return e.InternalServerError("删除整改事项失败", err)
	}
	return e.JSON(http.StatusOK, map[string]any{"deletedId": issueID})
}
