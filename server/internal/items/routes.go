package items

import (
	"bytes"
	"database/sql"
	"encoding/csv"
	"encoding/json"
	"errors"
	"io"
	"net/http"
	"strings"
	"time"

	"github.com/Extra2001/renojot/server/internal/authz"
	"github.com/Extra2001/renojot/server/internal/finance"
	"github.com/Extra2001/renojot/server/internal/upload"
	"github.com/pocketbase/dbx"
	"github.com/pocketbase/pocketbase/apis"
	"github.com/pocketbase/pocketbase/core"
)

// RegisterRoutes mounts M2 procurement, candidates, quotes, handoffs, record links, and CSV import/export routes.
func RegisterRoutes(se *core.ServeEvent) {
	authed := se.Router.Group("/api/renovation/v1")
	authed.Bind(apis.RequireAuth("users"))

	authed.GET("/projects/{id}/items", handleListItems)
	authed.POST("/projects/{id}/items", handleCreateItem)
	authed.GET("/projects/{id}/items/{itemId}", handleGetItem)
	authed.PATCH("/projects/{id}/items/{itemId}", handleUpdateItem)
	authed.DELETE("/projects/{id}/items/{itemId}", handleDeleteItem)

	authed.POST("/projects/{id}/items/{itemId}/candidates", handleCreateCandidate)
	authed.PATCH("/projects/{id}/items/{itemId}/candidates/{candId}", handleUpdateCandidate)
	authed.DELETE("/projects/{id}/items/{itemId}/candidates/{candId}", handleDeleteCandidate)
	authed.POST("/projects/{id}/items/{itemId}/candidates/{candId}/quotes", handleCreateQuote)
	authed.DELETE("/projects/{id}/items/{itemId}/candidates/{candId}/quotes/{quoteId}", handleDeleteQuote)

	authed.POST("/projects/{id}/items/{itemId}/handoffs", handleCreateHandoff)
	authed.PATCH("/projects/{id}/items/{itemId}/handoffs/{handoffId}", handleUpdateHandoffStatus)

	authed.POST("/projects/{id}/record-links", handleCreateRecordLink)
	authed.DELETE("/projects/{id}/record-links/{linkId}", handleDeleteRecordLink)

	authed.POST("/projects/{id}/items/import-csv/preview", handlePreviewCSV).Bind(upload.Limit(5 << 20))
	authed.POST("/projects/{id}/items/import-csv/commit", handleCommitCSV).Bind(upload.Limit(5 << 20))
	authed.GET("/projects/{id}/export/items.csv", handleExportItemsCSV)
}

func handleListItems(e *core.RequestEvent) error {
	projectID := e.Request.PathValue("id")
	if _, err := authz.RequireFamilyMember(e, projectID); err != nil {
		return err
	}

	filter := "project = {:project}"
	params := dbx.Params{"project": projectID}
	if room := strings.TrimSpace(e.Request.URL.Query().Get("roomName")); room != "" {
		filter += " && roomName = {:roomName}"
		params["roomName"] = room
	}
	if cat := strings.TrimSpace(e.Request.URL.Query().Get("category")); cat != "" {
		filter += " && category = {:category}"
		params["category"] = cat
	}

	recs, err := e.App.FindRecordsByFilter("items", filter, "-created", 500, 0, params)
	if err != nil {
		return e.InternalServerError("读取物品列表失败", err)
	}

	budgetSummary, err := finance.LoadProjectBudgetSummary(e.App, projectID)
	if err != nil {
		return e.InternalServerError("计算物品预算失败", err)
	}

	candsByItem := make(map[string][]*core.Record)
	if allCands, err := e.App.FindAllRecords("candidates", dbx.HashExp{"project": projectID}); err == nil {
		for _, c := range allCands {
			iid := c.GetString("item")
			candsByItem[iid] = append(candsByItem[iid], c)
		}
	}

	latestHandoffByItem := make(map[string]string)
	if allHandoffs, err := e.App.FindRecordsByFilter("handoffs", "project = {:project}", "-version", 1000, 0, dbx.Params{"project": projectID}); err == nil {
		for _, h := range allHandoffs {
			iid := h.GetString("item")
			if _, ok := latestHandoffByItem[iid]; !ok {
				latestHandoffByItem[iid] = h.GetString("status")
			}
		}
	}

	out := make([]map[string]any, 0, len(recs))
	for _, r := range recs {
		rowSummary := budgetSummary.Rows[r.Id]
		cands := candsByItem[r.Id]
		selID := r.GetString("selectedCandidateId")
		var selectedModel string
		var dimStatus string
		for _, c := range cands {
			if c.Id == selID {
				brand := strings.TrimSpace(c.GetString("brand"))
				model := strings.TrimSpace(c.GetString("modelName"))
				if brand != "" {
					selectedModel = brand + " " + model
				} else {
					selectedModel = model
				}
				dimStatus = EvaluateDimensions(extractDimensions(c)).Status
				break
			}
		}
		dto := serializeItemBase(r, rowSummary)
		dto["candidateCount"] = len(cands)
		dto["selectedModelLabel"] = selectedModel
		dto["dimensionStatus"] = dimStatus
		dto["latestHandoffStatus"] = latestHandoffByItem[r.Id]
		out = append(out, dto)
	}

	return e.JSON(http.StatusOK, map[string]any{
		"items":  out,
		"budget": budgetSummary,
	})
}

type createItemReq struct {
	Name                string `json:"name"`
	Category            string `json:"category"`
	RoomName            string `json:"roomName"`
	Source              string `json:"source"`
	Progress            string `json:"progress"`
	PlanStatus          string `json:"planStatus"`
	ExcludeFromPlan     bool   `json:"excludeFromPlan"`
	Quantity            int    `json:"quantity"`
	BudgetCents         *int64 `json:"budgetCents"`
	ConfirmedTotalCents *int64 `json:"confirmedTotalCents"`
	Notes               string `json:"notes"`
	ClientOpID          string `json:"clientOpId"`
}

func handleCreateItem(e *core.RequestEvent) error {
	projectID := e.Request.PathValue("id")
	if _, err := authz.RequireFamilyMember(e, projectID); err != nil {
		return err
	}

	var req createItemReq
	if err := e.BindBody(&req); err != nil {
		return authz.WriteError(e, http.StatusBadRequest, "invalid_body", "请求参数格式不正确", nil)
	}
	name := strings.TrimSpace(req.Name)
	if name == "" || len([]rune(name)) > 160 {
		return authz.WriteError(e, http.StatusBadRequest, "invalid_name", "请填写 1 至 160 字的物品名称", nil)
	}
	source := defaultStr(req.Source, "self_buy")
	if !validSource(source) {
		return authz.WriteError(e, http.StatusBadRequest, "invalid_source", "物品来源取值无效", nil)
	}
	progress := defaultStr(req.Progress, "researching")
	if !validProgress(progress) {
		return authz.WriteError(e, http.StatusBadRequest, "invalid_progress", "采购进度取值无效", nil)
	}
	planStatus := defaultStr(req.PlanStatus, "active")
	if !validPlanStatus(planStatus) {
		return authz.WriteError(e, http.StatusBadRequest, "invalid_plan_status", "计划状态取值无效", nil)
	}
	qty := req.Quantity
	if qty <= 0 {
		qty = 1
	}
	if req.BudgetCents != nil && *req.BudgetCents < 0 {
		return authz.WriteError(e, http.StatusBadRequest, "invalid_budget", "预算金额不能为负数", nil)
	}
	if req.ConfirmedTotalCents != nil && *req.ConfirmedTotalCents < 0 {
		return authz.WriteError(e, http.StatusBadRequest, "invalid_price", "成交总额不能为负数", nil)
	}
	clientOpID := strings.TrimSpace(req.ClientOpID)

	// 幂等去重：相同 (project, createdBy, clientOpId) 重复提交直接返回已有物品，不产生重复数据。
	if clientOpID != "" {
		existing, err := e.App.FindFirstRecordByFilter(
			"items",
			"project = {:project} && createdBy = {:user} && clientOpId = {:opId}",
			dbx.Params{"project": projectID, "user": e.Auth.Id, "opId": clientOpID},
		)
		if err == nil && existing != nil {
			detail, err := loadItemDetail(e.App, projectID, existing.Id)
			if err != nil {
				return e.InternalServerError("读取已保存物品失败", err)
			}
			return e.JSON(http.StatusOK, detail)
		}
	}

	var saved *core.Record
	err := e.App.RunInTransaction(func(txApp core.App) error {
		if clientOpID != "" {
			existing, err := txApp.FindFirstRecordByFilter(
				"items",
				"project = {:project} && createdBy = {:user} && clientOpId = {:opId}",
				dbx.Params{"project": projectID, "user": e.Auth.Id, "opId": clientOpID},
			)
			if err == nil && existing != nil {
				saved = existing
				return nil
			}
		}

		col, err := txApp.FindCollectionByNameOrId("items")
		if err != nil {
			return err
		}
		rec := core.NewRecord(col)
		rec.Set("project", projectID)
		rec.Set("createdBy", e.Auth.Id)
		rec.Set("name", name)
		rec.Set("category", strings.TrimSpace(req.Category))
		rec.Set("roomName", strings.TrimSpace(req.RoomName))
		rec.Set("source", source)
		rec.Set("progress", progress)
		rec.Set("planStatus", planStatus)
		rec.Set("excludeFromPlan", req.ExcludeFromPlan)
		rec.Set("quantity", qty)
		rec.Set("budgetCentsStr", finance.FormatOptionalInt64(req.BudgetCents))
		rec.Set("confirmedTotalCentsStr", finance.FormatOptionalInt64(req.ConfirmedTotalCents))
		rec.Set("notes", strings.TrimSpace(req.Notes))
		rec.Set("clientOpId", clientOpID)
		rec.Set("revision", 1)
		if err := txApp.Save(rec); err != nil {
			return err
		}
		saved = rec
		return nil
	})
	if err != nil {
		// 并发重试撞唯一索引时再查一次返回幂等结果
		if clientOpID != "" {
			if existing, findErr := e.App.FindFirstRecordByFilter(
				"items",
				"project = {:project} && createdBy = {:user} && clientOpId = {:opId}",
				dbx.Params{"project": projectID, "user": e.Auth.Id, "opId": clientOpID},
			); findErr == nil && existing != nil {
				if detail, dtoErr := loadItemDetail(e.App, projectID, existing.Id); dtoErr == nil {
					return e.JSON(http.StatusOK, detail)
				}
			}
		}
		return e.InternalServerError("创建物品失败", err)
	}

	detail, err := loadItemDetail(e.App, projectID, saved.Id)
	if err != nil {
		return e.InternalServerError("读取新建物品失败", err)
	}
	return e.JSON(http.StatusCreated, detail)
}

func handleGetItem(e *core.RequestEvent) error {
	projectID := e.Request.PathValue("id")
	itemID := e.Request.PathValue("itemId")
	if _, err := authz.RequireFamilyMember(e, projectID); err != nil {
		return err
	}
	detail, err := loadItemDetail(e.App, projectID, itemID)
	if err != nil {
		if errors.Is(err, sql.ErrNoRows) {
			return e.NotFoundError("物品不存在或无权访问", nil)
		}
		return e.InternalServerError("读取物品详情失败", err)
	}
	return e.JSON(http.StatusOK, detail)
}

type updateItemReq struct {
	Name                *string `json:"name"`
	Category            *string `json:"category"`
	RoomName            *string `json:"roomName"`
	Source              *string `json:"source"`
	Progress            *string `json:"progress"`
	PlanStatus          *string `json:"planStatus"`
	ExcludeFromPlan     *bool   `json:"excludeFromPlan"`
	Quantity            *int    `json:"quantity"`
	BudgetCents         *int64  `json:"budgetCents"`
	ClearBudget         bool    `json:"clearBudget"`
	ConfirmedTotalCents *int64  `json:"confirmedTotalCents"`
	ClearConfirmedTotal bool    `json:"clearConfirmedTotal"`
	SelectedCandidateID *string `json:"selectedCandidateId"`
	SelectionReason     *string `json:"selectionReason"`
	Notes               *string `json:"notes"`
	ExpectedRevision    int     `json:"expectedRevision"`
	RecordFullPayment   bool    `json:"recordFullPayment"`
	PaymentClientOpID   string  `json:"paymentClientOpId"`
	PaymentNote         string  `json:"paymentNote"`
}

func handleUpdateItem(e *core.RequestEvent) error {
	projectID := e.Request.PathValue("id")
	itemID := e.Request.PathValue("itemId")
	if _, err := authz.RequireFamilyMember(e, projectID); err != nil {
		return err
	}

	var req updateItemReq
	if err := e.BindBody(&req); err != nil {
		return authz.WriteError(e, http.StatusBadRequest, "invalid_body", "请求参数格式不正确", nil)
	}
	if req.ExpectedRevision < 1 {
		return authz.WriteError(e, http.StatusBadRequest, "missing_revision", "更新物品必须提供 expectedRevision", nil)
	}

	var (
		errNotFound   = errors.New("not_found")
		errConflict   = errors.New("revision_conflict")
		errBadCand    = errors.New("bad_candidate")
		errBadInput   = errors.New("bad_input")
		errBadFullPay = errors.New("bad_full_payment")
	)

	err := e.App.RunInTransaction(func(txApp core.App) error {
		rec, err := txApp.FindRecordById("items", itemID)
		if err != nil || rec.GetString("project") != projectID {
			return errNotFound
		}

		curRev := rec.GetInt("revision")
		if curRev != req.ExpectedRevision {
			return errConflict
		}

		prevSelected := rec.GetString("selectedCandidateId")
		modelChanged := false

		if req.Name != nil {
			n := strings.TrimSpace(*req.Name)
			if n == "" || len([]rune(n)) > 160 {
				return errBadInput
			}
			rec.Set("name", n)
		}
		if req.Category != nil {
			rec.Set("category", strings.TrimSpace(*req.Category))
		}
		if req.RoomName != nil {
			rec.Set("roomName", strings.TrimSpace(*req.RoomName))
		}
		if req.Source != nil {
			if !validSource(*req.Source) {
				return errBadInput
			}
			rec.Set("source", *req.Source)
		}
		if req.Progress != nil {
			if !validProgress(*req.Progress) {
				return errBadInput
			}
			rec.Set("progress", *req.Progress)
		}
		if req.PlanStatus != nil {
			if !validPlanStatus(*req.PlanStatus) {
				return errBadInput
			}
			rec.Set("planStatus", *req.PlanStatus)
		}
		if req.ExcludeFromPlan != nil {
			rec.Set("excludeFromPlan", *req.ExcludeFromPlan)
		}
		if req.Quantity != nil {
			if *req.Quantity < 1 {
				return errBadInput
			}
			rec.Set("quantity", *req.Quantity)
		}
		if req.ClearBudget {
			rec.Set("budgetCentsStr", "")
		} else if req.BudgetCents != nil {
			if *req.BudgetCents < 0 {
				return errBadInput
			}
			rec.Set("budgetCentsStr", finance.FormatOptionalInt64(req.BudgetCents))
		}
		if req.ClearConfirmedTotal {
			rec.Set("confirmedTotalCentsStr", "")
		} else if req.ConfirmedTotalCents != nil {
			if *req.ConfirmedTotalCents < 0 {
				return errBadInput
			}
			rec.Set("confirmedTotalCentsStr", finance.FormatOptionalInt64(req.ConfirmedTotalCents))
		}
		if req.SelectedCandidateID != nil {
			candID := strings.TrimSpace(*req.SelectedCandidateID)
			if candID != "" {
				cand, err := txApp.FindRecordById("candidates", candID)
				if err != nil || cand.GetString("project") != projectID || cand.GetString("item") != itemID {
					return errBadCand
				}
			}
			if candID != prevSelected {
				modelChanged = true
			}
			rec.Set("selectedCandidateId", candID)
		}
		if req.SelectionReason != nil {
			rec.Set("selectionReason", strings.TrimSpace(*req.SelectionReason))
		}
		if req.Notes != nil {
			rec.Set("notes", strings.TrimSpace(*req.Notes))
		}

		// 若用户在物品页填成交总价并选全款付清，原子更新物品并写入一笔幂等实付（重试不重复扣款）。
		if req.RecordFullPayment {
			confirmed := finance.ParseOptionalInt64(rec.GetString("confirmedTotalCentsStr"))
			if confirmed == nil || *confirmed <= 0 {
				return errBadFullPay
			}
			if rec.GetString("progress") == "researching" || rec.GetString("progress") == "comparing" || rec.GetString("progress") == "decided" {
				rec.Set("progress", "ordered")
			}
			opID := strings.TrimSpace(req.PaymentClientOpID)
			alreadyPaid := false
			if opID != "" {
				if existing, err := txApp.FindFirstRecordByFilter(
					"transactions",
					"project = {:project} && createdBy = {:user} && clientOpId = {:opId}",
					dbx.Params{"project": projectID, "user": e.Auth.Id, "opId": opID},
				); err == nil && existing != nil {
					alreadyPaid = true
				}
			}
			if !alreadyPaid {
				txCol, err := txApp.FindCollectionByNameOrId("transactions")
				if err != nil {
					return err
				}
				txRec := core.NewRecord(txCol)
				txRec.Set("project", projectID)
				txRec.Set("item", itemID)
				txRec.Set("createdBy", e.Auth.Id)
				txRec.Set("authorName", authz.DisplayNameForUser(e.Auth))
				txRec.Set("category", rec.GetString("category"))
				txRec.Set("txType", "expense")
				txRec.Set("paymentStage", "full")
				txRec.Set("amountCents", *confirmed)
				txRec.Set("status", "settled")
				txRec.Set("occurredAt", time.Now().UTC().Format(time.RFC3339))
				txRec.Set("note", defaultStr(strings.TrimSpace(req.PaymentNote), rec.GetString("name")+" 全款"))
				txRec.Set("clientOpId", opID)
				if err := txApp.Save(txRec); err != nil {
					return err
				}
			}
		}

		rec.Set("revision", curRev+1)
		if err := txApp.Save(rec); err != nil {
			return err
		}

		// 更换选定型号后，已有已发/已确认的交底卡需重新确认，并重开受影响的前置待办。
		if modelChanged {
			if err := markHandoffsNeedsReconfirm(txApp, projectID, itemID); err != nil {
				return err
			}
			if doneTasks, tErr := txApp.FindAllRecords("tasks", dbx.HashExp{
				"project":       projectID,
				"relatedItemId": itemID,
				"status":        "done",
			}); tErr == nil {
				for _, tk := range doneTasks {
					tk.Set("status", "open")
					if err := txApp.Save(tk); err != nil {
						return err
					}
				}
			}
		}
		return nil
	})
	if err != nil {
		switch {
		case errors.Is(err, errNotFound):
			return e.NotFoundError("物品不存在或无权访问", nil)
		case errors.Is(err, errBadCand):
			return authz.WriteError(e, http.StatusBadRequest, "invalid_candidate", "选定候选必须属于当前物品", nil)
		case errors.Is(err, errBadFullPay):
			return authz.WriteError(e, http.StatusBadRequest, "invalid_full_payment", "全款付清前请先填写大于 0 的成交总额", nil)
		case errors.Is(err, errBadInput):
			return authz.WriteError(e, http.StatusBadRequest, "invalid_input", "物品字段格式或取值不正确", nil)
		case errors.Is(err, errConflict):
			latest, _ := loadItemDetail(e.App, projectID, itemID)
			return authz.WriteError(e, http.StatusConflict, "revision_conflict", "物品已被其他成员更新，请确认最新内容后再保存", map[string]any{
				"latest": latest,
			})
		default:
			return e.InternalServerError("更新物品失败", err)
		}
	}

	detail, err := loadItemDetail(e.App, projectID, itemID)
	if err != nil {
		return e.InternalServerError("读取更新后物品失败", err)
	}
	return e.JSON(http.StatusOK, detail)
}

type candidateReq struct {
	Brand                *string `json:"brand"`
	ModelName            *string `json:"modelName"`
	URL                  *string `json:"url"`
	Pros                 *string `json:"pros"`
	Cons                 *string `json:"cons"`
	SpecsText            *string `json:"specsText"`
	BodyWidthMm          *int64  `json:"bodyWidthMm"`
	BodyDepthMm          *int64  `json:"bodyDepthMm"`
	BodyHeightMm         *int64  `json:"bodyHeightMm"`
	MinClearanceWidthMm  *int64  `json:"minClearanceWidthMm"`
	MinClearanceDepthMm  *int64  `json:"minClearanceDepthMm"`
	MinClearanceHeightMm *int64  `json:"minClearanceHeightMm"`
	CabinetNetWidthMm    *int64  `json:"cabinetNetWidthMm"`
	CabinetNetDepthMm    *int64  `json:"cabinetNetDepthMm"`
	CabinetNetHeightMm   *int64  `json:"cabinetNetHeightMm"`
	ClearDimensions      bool    `json:"clearDimensions"`
	InstallNotes         *string `json:"installNotes"`
	InfoSource           *string `json:"infoSource"`
	InfoQueriedAt        *string `json:"infoQueriedAt"`
	InfoVerified         *bool   `json:"infoVerified"`
	ExpectedRevision     int     `json:"expectedRevision"`
}

func handleCreateCandidate(e *core.RequestEvent) error {
	projectID := e.Request.PathValue("id")
	itemID := e.Request.PathValue("itemId")
	if _, err := authz.RequireFamilyMember(e, projectID); err != nil {
		return err
	}

	itemRec, err := e.App.FindRecordById("items", itemID)
	if err != nil || itemRec.GetString("project") != projectID {
		return e.NotFoundError("物品不存在或无权访问", nil)
	}

	var req candidateReq
	if err := e.BindBody(&req); err != nil {
		return authz.WriteError(e, http.StatusBadRequest, "invalid_body", "请求参数格式不正确", nil)
	}
	modelName := ""
	if req.ModelName != nil {
		modelName = strings.TrimSpace(*req.ModelName)
	}
	if modelName == "" || len([]rune(modelName)) > 160 {
		return authz.WriteError(e, http.StatusBadRequest, "invalid_model", "请填写候选型号名称", nil)
	}

	col, err := e.App.FindCollectionByNameOrId("candidates")
	if err != nil {
		return e.InternalServerError("读取候选集合失败", err)
	}
	c := core.NewRecord(col)
	c.Set("project", projectID)
	c.Set("item", itemID)
	c.Set("createdBy", e.Auth.Id)
	c.Set("modelName", modelName)
	if req.Brand != nil {
		c.Set("brand", strings.TrimSpace(*req.Brand))
	}
	if req.URL != nil {
		c.Set("url", strings.TrimSpace(*req.URL))
	}
	if req.Pros != nil {
		c.Set("pros", strings.TrimSpace(*req.Pros))
	}
	if req.Cons != nil {
		c.Set("cons", strings.TrimSpace(*req.Cons))
	}
	if req.SpecsText != nil {
		c.Set("specsText", strings.TrimSpace(*req.SpecsText))
	}
	applyDimensionFields(c, req, true)
	if req.InstallNotes != nil {
		c.Set("installNotes", strings.TrimSpace(*req.InstallNotes))
	}
	if req.InfoSource != nil {
		c.Set("infoSource", strings.TrimSpace(*req.InfoSource))
	}
	if req.InfoQueriedAt != nil {
		c.Set("infoQueriedAt", strings.TrimSpace(*req.InfoQueriedAt))
	}
	infoVerified := false
	if req.InfoVerified != nil {
		infoVerified = *req.InfoVerified
	}
	c.Set("infoVerified", infoVerified)
	c.Set("revision", 1)
	if err := e.App.Save(c); err != nil {
		return e.InternalServerError("新增候选型号失败", err)
	}

	return e.JSON(http.StatusCreated, serializeCandidate(c, nil, nil))
}

func handleUpdateCandidate(e *core.RequestEvent) error {
	projectID := e.Request.PathValue("id")
	itemID := e.Request.PathValue("itemId")
	candID := e.Request.PathValue("candId")
	if _, err := authz.RequireFamilyMember(e, projectID); err != nil {
		return err
	}

	var req candidateReq
	if err := e.BindBody(&req); err != nil {
		return authz.WriteError(e, http.StatusBadRequest, "invalid_body", "请求参数格式不正确", nil)
	}
	if req.ExpectedRevision < 1 {
		return authz.WriteError(e, http.StatusBadRequest, "missing_revision", "更新候选必须提供 expectedRevision", nil)
	}

	var (
		errNotFound = errors.New("not_found")
		errConflict = errors.New("revision_conflict")
		latestCand  *core.Record
	)

	err := e.App.RunInTransaction(func(txApp core.App) error {
		c, err := txApp.FindRecordById("candidates", candID)
		if err != nil || c.GetString("project") != projectID || c.GetString("item") != itemID {
			return errNotFound
		}
		latestCand = c
		curRev := c.GetInt("revision")
		if curRev != req.ExpectedRevision {
			return errConflict
		}

		prevDims := extractDimensions(c)
		prevInstall := c.GetString("installNotes")

		if req.Brand != nil {
			c.Set("brand", strings.TrimSpace(*req.Brand))
		}
		if req.ModelName != nil && strings.TrimSpace(*req.ModelName) != "" {
			c.Set("modelName", strings.TrimSpace(*req.ModelName))
		}
		if req.URL != nil {
			c.Set("url", strings.TrimSpace(*req.URL))
		}
		if req.Pros != nil {
			c.Set("pros", strings.TrimSpace(*req.Pros))
		}
		if req.Cons != nil {
			c.Set("cons", strings.TrimSpace(*req.Cons))
		}
		if req.SpecsText != nil {
			c.Set("specsText", strings.TrimSpace(*req.SpecsText))
		}
		applyDimensionFields(c, req, req.ClearDimensions)
		if req.InstallNotes != nil {
			c.Set("installNotes", strings.TrimSpace(*req.InstallNotes))
		}
		if req.InfoSource != nil {
			c.Set("infoSource", strings.TrimSpace(*req.InfoSource))
		}
		if req.InfoQueriedAt != nil {
			c.Set("infoQueriedAt", strings.TrimSpace(*req.InfoQueriedAt))
		}
		if req.InfoVerified != nil {
			c.Set("infoVerified", *req.InfoVerified)
		}

		c.Set("revision", curRev+1)
		if err := txApp.Save(c); err != nil {
			return err
		}
		latestCand = c

		// 若当前候选为物品选定型号且尺寸/安装要求发生变更，交底单需重新确认。
		itemRec, err := txApp.FindRecordById("items", itemID)
		if err == nil && itemRec.GetString("selectedCandidateId") == candID {
			nextDims := extractDimensions(c)
			if !dimsEqual(prevDims, nextDims) || prevInstall != c.GetString("installNotes") {
				if err := markHandoffsNeedsReconfirm(txApp, projectID, itemID); err != nil {
					return err
				}
			}
		}
		return nil
	})
	if err != nil {
		switch {
		case errors.Is(err, errNotFound):
			return e.NotFoundError("候选型号不存在或无权访问", nil)
		case errors.Is(err, errConflict):
			return authz.WriteError(e, http.StatusConflict, "revision_conflict", "候选型号已被其他成员更新，请刷新后重试", map[string]any{
				"latest": serializeCandidate(latestCand, nil, nil),
			})
		default:
			return e.InternalServerError("更新候选型号失败", err)
		}
	}

	quotes, _ := e.App.FindRecordsByFilter("quotes", "project = {:project} && candidate = {:cand}", "-created", 100, 0, dbx.Params{"project": projectID, "cand": candID})
	return e.JSON(http.StatusOK, serializeCandidate(latestCand, quotes, nil))
}

type createQuoteReq struct {
	PriceCents int64  `json:"priceCents"`
	Channel    string `json:"channel"`
	QuotedDate string `json:"quotedDate"`
	Notes      string `json:"notes"`
}

func handleCreateQuote(e *core.RequestEvent) error {
	projectID := e.Request.PathValue("id")
	itemID := e.Request.PathValue("itemId")
	candID := e.Request.PathValue("candId")
	if _, err := authz.RequireFamilyMember(e, projectID); err != nil {
		return err
	}

	c, err := e.App.FindRecordById("candidates", candID)
	if err != nil || c.GetString("project") != projectID || c.GetString("item") != itemID {
		return e.NotFoundError("候选型号不存在或无权访问", nil)
	}

	var req createQuoteReq
	if err := e.BindBody(&req); err != nil {
		return authz.WriteError(e, http.StatusBadRequest, "invalid_body", "请求参数格式不正确", nil)
	}
	if req.PriceCents < 0 {
		return authz.WriteError(e, http.StatusBadRequest, "invalid_price", "报价不能为负数", nil)
	}
	quotedDate := strings.TrimSpace(req.QuotedDate)
	if quotedDate == "" {
		quotedDate = time.Now().UTC().Format("2006-01-02")
	}

	col, err := e.App.FindCollectionByNameOrId("quotes")
	if err != nil {
		return e.InternalServerError("读取报价集合失败", err)
	}
	q := core.NewRecord(col)
	q.Set("project", projectID)
	q.Set("item", itemID)
	q.Set("candidate", candID)
	q.Set("createdBy", e.Auth.Id)
	q.Set("priceCents", req.PriceCents)
	q.Set("channel", strings.TrimSpace(req.Channel))
	q.Set("quotedDate", quotedDate)
	q.Set("notes", strings.TrimSpace(req.Notes))
	if err := e.App.Save(q); err != nil {
		return e.InternalServerError("保存候选报价失败", err)
	}

	return e.JSON(http.StatusCreated, serializeQuote(q))
}

func handleDeleteItem(e *core.RequestEvent) error {
	projectID := e.Request.PathValue("id")
	itemID := e.Request.PathValue("itemId")
	if _, err := authz.RequireFamilyMember(e, projectID); err != nil {
		return err
	}
	errNotFound := errors.New("not_found")
	err := e.App.RunInTransaction(func(txApp core.App) error {
		rec, err := txApp.FindRecordById("items", itemID)
		if err != nil || rec.GetString("project") != projectID {
			return errNotFound
		}
		cands, err := txApp.FindAllRecords("candidates", dbx.HashExp{"project": projectID, "item": itemID})
		if err != nil {
			return err
		}
		candIDs := make(map[string]bool, len(cands))
		for _, c := range cands {
			candIDs[c.Id] = true
		}
		links, err := txApp.FindAllRecords("record_links", dbx.HashExp{"project": projectID})
		if err != nil {
			return err
		}
		for _, link := range links {
			tt := link.GetString("targetType")
			tid := link.GetString("targetId")
			if (tt == "item" && tid == itemID) || (tt == "candidate" && candIDs[tid]) {
				if err := txApp.Delete(link); err != nil {
					return err
				}
			}
		}
		tasks, err := txApp.FindAllRecords("tasks", dbx.HashExp{"project": projectID, "relatedItemId": itemID})
		if err != nil {
			return err
		}
		for _, task := range tasks {
			task.Set("relatedItemId", "")
			if err := txApp.Save(task); err != nil {
				return err
			}
		}
		return txApp.Delete(rec)
	})
	if err != nil {
		if errors.Is(err, errNotFound) || errors.Is(err, sql.ErrNoRows) {
			return e.NotFoundError("物品不存在或无权访问", nil)
		}
		return e.InternalServerError("删除物品失败", err)
	}
	return e.JSON(http.StatusOK, map[string]any{"deletedId": itemID})
}

func handleDeleteCandidate(e *core.RequestEvent) error {
	projectID := e.Request.PathValue("id")
	itemID := e.Request.PathValue("itemId")
	candID := e.Request.PathValue("candId")
	if _, err := authz.RequireFamilyMember(e, projectID); err != nil {
		return err
	}
	errNotFound := errors.New("not_found")
	err := e.App.RunInTransaction(func(txApp core.App) error {
		itemRec, err := txApp.FindRecordById("items", itemID)
		if err != nil || itemRec.GetString("project") != projectID {
			return errNotFound
		}
		cand, err := txApp.FindRecordById("candidates", candID)
		if err != nil || cand.GetString("project") != projectID || cand.GetString("item") != itemID {
			return errNotFound
		}
		links, err := txApp.FindAllRecords("record_links", dbx.HashExp{
			"project":    projectID,
			"targetType": "candidate",
			"targetId":   candID,
		})
		if err != nil {
			return err
		}
		for _, link := range links {
			if err := txApp.Delete(link); err != nil {
				return err
			}
		}
		handoffs, err := txApp.FindRecordsByFilter(
			"handoffs",
			"project = {:project} && candidate = {:cand}",
			"-created",
			200,
			0,
			dbx.Params{"project": projectID, "cand": candID},
		)
		if err != nil {
			return err
		}
		for _, h := range handoffs {
			h.Set("candidate", "")
			if err := txApp.Save(h); err != nil {
				return err
			}
		}
		if err := txApp.Delete(cand); err != nil {
			return err
		}
		if itemRec.GetString("selectedCandidateId") == candID {
			itemRec.Set("selectedCandidateId", "")
			if itemRec.GetString("progress") == "decided" {
				itemRec.Set("progress", "comparing")
			}
			itemRec.Set("revision", itemRec.GetInt("revision")+1)
			if err := txApp.Save(itemRec); err != nil {
				return err
			}
			if err := markHandoffsNeedsReconfirm(txApp, projectID, itemID); err != nil {
				return err
			}
		}
		return nil
	})
	if err != nil {
		if errors.Is(err, errNotFound) || errors.Is(err, sql.ErrNoRows) {
			return e.NotFoundError("候选型号不存在或无权访问", nil)
		}
		return e.InternalServerError("删除候选型号失败", err)
	}
	return e.JSON(http.StatusOK, map[string]any{"deletedId": candID})
}

func handleDeleteQuote(e *core.RequestEvent) error {
	projectID := e.Request.PathValue("id")
	itemID := e.Request.PathValue("itemId")
	candID := e.Request.PathValue("candId")
	quoteID := e.Request.PathValue("quoteId")
	if _, err := authz.RequireFamilyMember(e, projectID); err != nil {
		return err
	}
	q, err := e.App.FindRecordById("quotes", quoteID)
	if err != nil || q.GetString("project") != projectID || q.GetString("item") != itemID || q.GetString("candidate") != candID {
		return e.NotFoundError("报价不存在或无权访问", nil)
	}
	if err := e.App.Delete(q); err != nil {
		return e.InternalServerError("删除报价失败", err)
	}
	return e.JSON(http.StatusOK, map[string]any{"deletedId": quoteID})
}

type createHandoffReq struct {
	CandidateID   string `json:"candidateId"`
	ParamSource   string `json:"paramSource"`
	RecipientName string `json:"recipientName"`
}

// handleCreateHandoff generates a privacy-safe installation handoff card snapshot.
// Strictly excludes price, budget, quote, address, order, and payment data!
func handleCreateHandoff(e *core.RequestEvent) error {
	projectID := e.Request.PathValue("id")
	itemID := e.Request.PathValue("itemId")
	if _, err := authz.RequireFamilyMember(e, projectID); err != nil {
		return err
	}

	itemRec, err := e.App.FindRecordById("items", itemID)
	if err != nil || itemRec.GetString("project") != projectID {
		return e.NotFoundError("物品不存在或无权访问", nil)
	}

	var req createHandoffReq
	_ = e.BindBody(&req)

	candID := strings.TrimSpace(req.CandidateID)
	if candID == "" {
		candID = itemRec.GetString("selectedCandidateId")
	}
	var candRec *core.Record
	if candID != "" {
		c, err := e.App.FindRecordById("candidates", candID)
		if err != nil || c.GetString("project") != projectID || c.GetString("item") != itemID {
			return authz.WriteError(e, http.StatusBadRequest, "invalid_candidate", "指定型号不属于当前物品", nil)
		}
		candRec = c
	}

	// 计算最新版本号（保留所有历史版本）
	prevHandoffs, _ := e.App.FindRecordsByFilter(
		"handoffs",
		"project = {:project} && item = {:item}",
		"-version",
		1,
		0,
		dbx.Params{"project": projectID, "item": itemID},
	)
	nextVersion := 1
	if len(prevHandoffs) > 0 {
		nextVersion = prevHandoffs[0].GetInt("version") + 1
	}

	var dims DimensionInput
	brand := ""
	modelName := ""
	installNotes := ""
	specsText := ""
	if candRec != nil {
		dims = extractDimensions(candRec)
		brand = candRec.GetString("brand")
		modelName = candRec.GetString("modelName")
		installNotes = candRec.GetString("installNotes")
		specsText = candRec.GetString("specsText")
	}
	dimCheck := EvaluateDimensions(dims)

	// 安装交底卡快照：严格隐藏价格、预算、住址、订单和付款信息！
	snapshot := map[string]any{
		"itemName":       itemRec.GetString("name"),
		"roomName":       itemRec.GetString("roomName"),
		"quantity":       itemRec.GetInt("quantity"),
		"brand":          brand,
		"modelName":      modelName,
		"dimensionsMm":   dims,
		"dimensionCheck": dimCheck,
		"installNotes":   installNotes,
		"specsText":      specsText,
		"paramSource":    defaultStr(strings.TrimSpace(req.ParamSource), "厂家参数与定制核对"),
		"recipientName":  strings.TrimSpace(req.RecipientName),
		"version":        nextVersion,
		"generatedAt":    time.Now().UTC().Format(time.RFC3339),
	}
	snapBytes, err := json.Marshal(snapshot)
	if err != nil {
		return e.InternalServerError("生成交底卡快照失败", err)
	}

	col, err := e.App.FindCollectionByNameOrId("handoffs")
	if err != nil {
		return e.InternalServerError("读取交底集合失败", err)
	}
	h := core.NewRecord(col)
	h.Set("project", projectID)
	h.Set("item", itemID)
	h.Set("candidate", candID)
	h.Set("createdBy", e.Auth.Id)
	h.Set("version", nextVersion)
	h.Set("paramSource", snapshot["paramSource"])
	h.Set("recipientName", snapshot["recipientName"])
	h.Set("status", "draft")
	h.Set("snapshotJson", string(snapBytes))
	if err := e.App.Save(h); err != nil {
		return e.InternalServerError("保存交底卡失败", err)
	}

	return e.JSON(http.StatusCreated, serializeHandoff(h))
}

type updateHandoffReq struct {
	Action        string `json:"action"` // mark_sent | mark_confirmed
	RecipientName string `json:"recipientName"`
}

func handleUpdateHandoffStatus(e *core.RequestEvent) error {
	projectID := e.Request.PathValue("id")
	itemID := e.Request.PathValue("itemId")
	handoffID := e.Request.PathValue("handoffId")
	if _, err := authz.RequireFamilyMember(e, projectID); err != nil {
		return err
	}

	h, err := e.App.FindRecordById("handoffs", handoffID)
	if err != nil || h.GetString("project") != projectID || h.GetString("item") != itemID {
		return e.NotFoundError("交底记录不存在", nil)
	}

	var req updateHandoffReq
	if err := e.BindBody(&req); err != nil {
		return authz.WriteError(e, http.StatusBadRequest, "invalid_body", "请求参数格式不正确", nil)
	}
	if rn := strings.TrimSpace(req.RecipientName); rn != "" {
		h.Set("recipientName", rn)
	}

	now := time.Now().UTC()
	switch req.Action {
	case "mark_sent":
		h.Set("status", "sent")
		h.Set("sentAt", now)
	case "mark_confirmed":
		if h.GetDateTime("sentAt").IsZero() {
			h.Set("sentAt", now)
		}
		h.Set("status", "confirmed")
		h.Set("confirmedAt", now)
	default:
		return authz.WriteError(e, http.StatusBadRequest, "invalid_action", "操作仅支持标记已发送或已确认", nil)
	}

	if err := e.App.Save(h); err != nil {
		return e.InternalServerError("更新交底状态失败", err)
	}
	return e.JSON(http.StatusOK, serializeHandoff(h))
}

type createRecordLinkReq struct {
	RecordID   string `json:"recordId"`
	TargetType string `json:"targetType"` // item | candidate
	TargetID   string `json:"targetId"`
}

func handleCreateRecordLink(e *core.RequestEvent) error {
	projectID := e.Request.PathValue("id")
	if _, err := authz.RequireFamilyMember(e, projectID); err != nil {
		return err
	}

	var req createRecordLinkReq
	if err := e.BindBody(&req); err != nil {
		return authz.WriteError(e, http.StatusBadRequest, "invalid_body", "请求参数格式不正确", nil)
	}
	recordID := strings.TrimSpace(req.RecordID)
	targetType := strings.TrimSpace(req.TargetType)
	targetID := strings.TrimSpace(req.TargetID)
	if targetType != "item" && targetType != "candidate" {
		return authz.WriteError(e, http.StatusBadRequest, "invalid_target_type", "关联目标类型仅支持物品或候选", nil)
	}

	// 跨表关联必须同属当前项目
	rec, err := e.App.FindRecordById("records", recordID)
	if err != nil || rec.GetString("project") != projectID {
		return e.NotFoundError("现场记录不存在或无权访问", nil)
	}
	targetCol := "items"
	if targetType == "candidate" {
		targetCol = "candidates"
	}
	targetRec, err := e.App.FindRecordById(targetCol, targetID)
	if err != nil || targetRec.GetString("project") != projectID {
		return e.NotFoundError("关联目标不存在或无权访问", nil)
	}

	// 幂等：已关联则直接返回
	if existing, err := e.App.FindFirstRecordByFilter(
		"record_links",
		"project = {:project} && record = {:record} && targetType = {:tt} && targetId = {:tid}",
		dbx.Params{"project": projectID, "record": recordID, "tt": targetType, "tid": targetID},
	); err == nil && existing != nil {
		return e.JSON(http.StatusOK, map[string]any{
			"id":         existing.Id,
			"recordId":   recordID,
			"targetType": targetType,
			"targetId":   targetID,
		})
	}

	col, err := e.App.FindCollectionByNameOrId("record_links")
	if err != nil {
		return e.InternalServerError("读取关联集合失败", err)
	}
	link := core.NewRecord(col)
	link.Set("project", projectID)
	link.Set("record", recordID)
	link.Set("targetType", targetType)
	link.Set("targetId", targetID)
	link.Set("createdBy", e.Auth.Id)
	if err := e.App.Save(link); err != nil {
		return e.InternalServerError("创建记录关联失败", err)
	}

	return e.JSON(http.StatusCreated, map[string]any{
		"id":         link.Id,
		"recordId":   recordID,
		"targetType": targetType,
		"targetId":   targetID,
	})
}

func handleDeleteRecordLink(e *core.RequestEvent) error {
	projectID := e.Request.PathValue("id")
	linkID := e.Request.PathValue("linkId")
	if _, err := authz.RequireFamilyMember(e, projectID); err != nil {
		return err
	}
	link, err := e.App.FindRecordById("record_links", linkID)
	if err != nil || link.GetString("project") != projectID {
		return e.NotFoundError("关联不存在", nil)
	}
	if err := e.App.Delete(link); err != nil {
		return e.InternalServerError("取消关联失败", err)
	}
	return e.JSON(http.StatusOK, map[string]any{"deletedId": linkID})
}

type csvPayloadReq struct {
	CSVText string `json:"csvText"`
}

func openCSV(e *core.RequestEvent) (io.ReadCloser, error) {
	if strings.HasPrefix(e.Request.Header.Get("Content-Type"), "multipart/form-data") {
		if err := e.Request.ParseMultipartForm(upload.Memory); err != nil {
			return nil, errors.New("上传表单解析失败")
		}
		f, h, err := e.Request.FormFile("file")
		if err != nil {
			return nil, errors.New("请选择 UTF-8 CSV 文件")
		}
		if h.Size > 4<<20 {
			f.Close()
			return nil, errors.New("CSV 文件不能超过 4 MiB")
		}
		return f, nil
	}
	var req csvPayloadReq
	if err := e.BindBody(&req); err != nil || strings.TrimSpace(req.CSVText) == "" {
		return nil, errors.New("请提供有效的 UTF-8 CSV 内容")
	}
	return io.NopCloser(strings.NewReader(req.CSVText)), nil
}

func existingSourceRowSet(app core.App, projectID string) map[string]bool {
	out := make(map[string]bool)
	if recs, err := app.FindAllRecords("items", dbx.HashExp{"project": projectID}); err == nil {
		for _, r := range recs {
			if sid := strings.TrimSpace(r.GetString("sourceRowId")); sid != "" {
				out[sid] = true
			}
		}
	}
	return out
}

func handlePreviewCSV(e *core.RequestEvent) error {
	projectID := e.Request.PathValue("id")
	if _, err := authz.RequireFamilyMember(e, projectID); err != nil {
		return err
	}
	raw, err := openCSV(e)
	if err != nil {
		return authz.WriteError(e, http.StatusBadRequest, "invalid_csv", err.Error(), nil)
	}
	defer raw.Close()
	preview, err := parsePurchaseCSV(raw, existingSourceRowSet(e.App, projectID))
	if err != nil {
		return authz.WriteError(e, http.StatusBadRequest, "invalid_csv", err.Error(), nil)
	}
	return e.JSON(http.StatusOK, preview)
}

func handleCommitCSV(e *core.RequestEvent) error {
	projectID := e.Request.PathValue("id")
	if _, err := authz.RequireFamilyMember(e, projectID); err != nil {
		return err
	}
	raw, err := openCSV(e)
	if err != nil {
		return authz.WriteError(e, http.StatusBadRequest, "invalid_csv", err.Error(), nil)
	}

	defer raw.Close()
	var importedCount, skippedDuplicates, errorCount int
	err = e.App.RunInTransaction(func(txApp core.App) error {
		existing := existingSourceRowSet(txApp, projectID)
		preview, parseErr := parsePurchaseCSV(raw, existing)
		if parseErr != nil {
			return parseErr
		}
		col, err := txApp.FindCollectionByNameOrId("items")
		if err != nil {
			return err
		}

		for _, row := range preview.Rows {
			if row.ErrorMessage != "" {
				errorCount++
				continue
			}
			if row.Duplicate {
				skippedDuplicates++
				continue
			}

			rec := core.NewRecord(col)
			rec.Set("project", projectID)
			rec.Set("createdBy", e.Auth.Id)
			rec.Set("name", row.Name)
			rec.Set("category", row.Category)
			rec.Set("source", "self_buy")
			if row.IsPurchased {
				rec.Set("progress", "ordered")
			} else {
				rec.Set("progress", "researching")
			}
			rec.Set("planStatus", "active")
			rec.Set("excludeFromPlan", false)
			rec.Set("quantity", 1)
			rec.Set("budgetCentsStr", finance.FormatOptionalInt64(row.BudgetCents))
			rec.Set("confirmedTotalCentsStr", "") // 不导入支付、不猜成交价
			rec.Set("notes", row.Notes)
			rec.Set("sourceRowId", row.SourceRowID)
			rec.Set("revision", 1)
			if err := txApp.Save(rec); err != nil {
				return err
			}
			importedCount++
		}
		return nil
	})
	if err != nil {
		return authz.WriteError(e, http.StatusBadRequest, "import_failed", err.Error(), nil)
	}

	budget, _ := finance.LoadProjectBudgetSummary(e.App, projectID)
	return e.JSON(http.StatusOK, map[string]any{
		"importedCount":     importedCount,
		"skippedDuplicates": skippedDuplicates,
		"errorCount":        errorCount,
		"budget":            budget,
	})
}

func handleExportItemsCSV(e *core.RequestEvent) error {
	projectID := e.Request.PathValue("id")
	if _, err := authz.RequireFamilyMember(e, projectID); err != nil {
		return err
	}

	recs, err := e.App.FindRecordsByFilter("items", "project = {:project}", "created", 5000, 0, dbx.Params{"project": projectID})
	if err != nil {
		return e.InternalServerError("导出采购清单失败", err)
	}
	budget, err := finance.LoadProjectBudgetSummary(e.App, projectID)
	if err != nil {
		return e.InternalServerError("计算预算失败", err)
	}

	var buf bytes.Buffer
	buf.Write([]byte{0xEF, 0xBB, 0xBF})
	w := csv.NewWriter(&buf)
	_ = w.Write([]string{"来源行ID", "类别", "房间", "采购项目", "来源", "进度", "计划", "预算（元）", "成交总额（元）", "已付净额（元）", "尚需预留（元）", "备注"})
	for _, r := range recs {
		row := budget.Rows[r.Id]
		bCents := finance.ParseOptionalInt64(r.GetString("budgetCentsStr"))
		cCents := finance.ParseOptionalInt64(r.GetString("confirmedTotalCentsStr"))
		netPaid := row.NetPaidCents
		rem := row.RemainingReserveCents
		_ = w.Write([]string{
			SanitizeCSVCell(r.GetString("sourceRowId")),
			SanitizeCSVCell(r.GetString("category")),
			SanitizeCSVCell(r.GetString("roomName")),
			SanitizeCSVCell(r.GetString("name")),
			sourceZh(r.GetString("source")),
			progressZh(r.GetString("progress")),
			planStatusZh(r.GetString("planStatus")),
			FormatCentsToYuan(bCents),
			FormatCentsToYuan(cCents),
			FormatCentsToYuan(&netPaid),
			FormatCentsToYuan(&rem),
			SanitizeCSVCell(r.GetString("notes")),
		})
	}
	w.Flush()

	e.Response.Header().Set("Content-Type", "text/csv; charset=utf-8")
	e.Response.Header().Set("Content-Disposition", `attachment; filename="renojot-items.csv"`)
	_, err = e.Response.Write(buf.Bytes())
	return err
}

func loadItemDetail(app core.App, projectID, itemID string) (map[string]any, error) {
	itemRec, err := app.FindRecordById("items", itemID)
	if err != nil || itemRec.GetString("project") != projectID {
		return nil, sql.ErrNoRows
	}

	budgetSummary, err := finance.LoadProjectBudgetSummary(app, projectID)
	if err != nil {
		return nil, err
	}

	cands, _ := app.FindRecordsByFilter("candidates", "project = {:project} && item = {:item}", "created", 100, 0, dbx.Params{"project": projectID, "item": itemID})
	allQuotes, _ := app.FindRecordsByFilter("quotes", "project = {:project} && item = {:item}", "-created", 500, 0, dbx.Params{"project": projectID, "item": itemID})
	quotesByCand := make(map[string][]*core.Record)
	for _, q := range allQuotes {
		cid := q.GetString("candidate")
		quotesByCand[cid] = append(quotesByCand[cid], q)
	}

	// 读取关联到本物品及其候选的现场记录（不复制照片，实时校验归属同一项目）
	itemLinks, _ := app.FindRecordsByFilter("record_links", "project = {:project} && targetType = 'item' && targetId = {:tid}", "-created", 100, 0, dbx.Params{"project": projectID, "tid": itemID})
	itemLinkedRecords := resolveLinkedRecords(app, projectID, itemLinks)

	candDTOs := make([]map[string]any, 0, len(cands))
	for _, c := range cands {
		cLinks, _ := app.FindRecordsByFilter("record_links", "project = {:project} && targetType = 'candidate' && targetId = {:tid}", "-created", 100, 0, dbx.Params{"project": projectID, "tid": c.Id})
		candDTOs = append(candDTOs, serializeCandidate(c, quotesByCand[c.Id], resolveLinkedRecords(app, projectID, cLinks)))
	}

	handoffs, _ := app.FindRecordsByFilter("handoffs", "project = {:project} && item = {:item}", "-version", 50, 0, dbx.Params{"project": projectID, "item": itemID})
	handoffDTOs := make([]map[string]any, 0, len(handoffs))
	for _, h := range handoffs {
		handoffDTOs = append(handoffDTOs, serializeHandoff(h))
	}

	txs, _ := app.FindRecordsByFilter("transactions", "project = {:project} && item = {:item}", "-occurredAt,-created", 200, 0, dbx.Params{"project": projectID, "item": itemID})
	txDTOs := make([]map[string]any, 0, len(txs))
	for _, t := range txs {
		txDTOs = append(txDTOs, finance.SerializeTransaction(t, itemRec.GetString("name")))
	}

	dto := serializeItemBase(itemRec, budgetSummary.Rows[itemRec.Id])
	dto["candidates"] = candDTOs
	dto["handoffs"] = handoffDTOs
	dto["linkedRecords"] = itemLinkedRecords
	dto["transactions"] = txDTOs
	return dto, nil
}

func resolveLinkedRecords(app core.App, projectID string, links []*core.Record) []map[string]any {
	out := make([]map[string]any, 0, len(links))
	for _, l := range links {
		rec, err := app.FindRecordById("records", l.GetString("record"))
		if err != nil || rec.GetString("project") != projectID {
			continue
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
		out = append(out, map[string]any{
			"linkId":      l.Id,
			"recordId":    rec.Id,
			"authorName":  rec.GetString("authorName"),
			"content":     rec.GetString("content"),
			"roomName":    rec.GetString("roomName"),
			"created":     rec.GetString("created"),
			"attachments": attDTOs,
		})
	}
	return out
}

func markHandoffsNeedsReconfirm(app core.App, projectID, itemID string) error {
	handoffs, err := app.FindRecordsByFilter(
		"handoffs",
		"project = {:project} && item = {:item} && (status = 'sent' || status = 'confirmed')",
		"-version",
		50,
		0,
		dbx.Params{"project": projectID, "item": itemID},
	)
	if err != nil {
		return err
	}
	for _, h := range handoffs {
		h.Set("status", "needs_reconfirm")
		if err := app.Save(h); err != nil {
			return err
		}
	}
	return nil
}

func serializeItemBase(r *core.Record, row finance.RowBudgetSummary) map[string]any {
	return map[string]any{
		"id":                  r.Id,
		"projectId":           r.GetString("project"),
		"name":                r.GetString("name"),
		"category":            r.GetString("category"),
		"roomName":            r.GetString("roomName"),
		"source":              r.GetString("source"),
		"progress":            r.GetString("progress"),
		"planStatus":          r.GetString("planStatus"),
		"excludeFromPlan":     r.GetBool("excludeFromPlan"),
		"quantity":            r.GetInt("quantity"),
		"budgetCents":         finance.ParseOptionalInt64(r.GetString("budgetCentsStr")),
		"confirmedTotalCents": finance.ParseOptionalInt64(r.GetString("confirmedTotalCentsStr")),
		"selectedCandidateId": r.GetString("selectedCandidateId"),
		"selectionReason":     r.GetString("selectionReason"),
		"notes":               r.GetString("notes"),
		"sourceRowId":         r.GetString("sourceRowId"),
		"clientOpId":          r.GetString("clientOpId"),
		"revision":            r.GetInt("revision"),
		"created":             r.GetString("created"),
		"updated":             r.GetString("updated"),
		"rowBudget":           row,
	}
}

func serializeCandidate(c *core.Record, quotes []*core.Record, linkedRecords []map[string]any) map[string]any {
	dims := extractDimensions(c)
	qDTOs := make([]map[string]any, 0, len(quotes))
	for _, q := range quotes {
		qDTOs = append(qDTOs, serializeQuote(q))
	}
	if linkedRecords == nil {
		linkedRecords = make([]map[string]any, 0)
	}
	return map[string]any{
		"id":             c.Id,
		"projectId":      c.GetString("project"),
		"itemId":         c.GetString("item"),
		"brand":          c.GetString("brand"),
		"modelName":      c.GetString("modelName"),
		"url":            c.GetString("url"),
		"pros":           c.GetString("pros"),
		"cons":           c.GetString("cons"),
		"specsText":      c.GetString("specsText"),
		"dimensionsMm":   dims,
		"dimensionCheck": EvaluateDimensions(dims),
		"installNotes":   c.GetString("installNotes"),
		"infoSource":     c.GetString("infoSource"),
		"infoQueriedAt":  c.GetString("infoQueriedAt"),
		"infoVerified":   c.GetBool("infoVerified"),
		"revision":       c.GetInt("revision"),
		"quotes":         qDTOs,
		"linkedRecords":  linkedRecords,
		"created":        c.GetString("created"),
	}
}

func serializeQuote(q *core.Record) map[string]any {
	return map[string]any{
		"id":          q.Id,
		"candidateId": q.GetString("candidate"),
		"priceCents":  q.GetInt("priceCents"),
		"channel":     q.GetString("channel"),
		"quotedDate":  q.GetString("quotedDate"),
		"notes":       q.GetString("notes"),
		"created":     q.GetString("created"),
	}
}

func serializeHandoff(h *core.Record) map[string]any {
	var snap map[string]any
	_ = json.Unmarshal([]byte(h.GetString("snapshotJson")), &snap)
	return map[string]any{
		"id":            h.Id,
		"projectId":     h.GetString("project"),
		"itemId":        h.GetString("item"),
		"candidateId":   h.GetString("candidate"),
		"version":       h.GetInt("version"),
		"paramSource":   h.GetString("paramSource"),
		"recipientName": h.GetString("recipientName"),
		"status":        h.GetString("status"),
		"snapshot":      snap,
		"sentAt":        formatDate(h.GetDateTime("sentAt").Time()),
		"confirmedAt":   formatDate(h.GetDateTime("confirmedAt").Time()),
		"created":       h.GetString("created"),
	}
}

func extractDimensions(c *core.Record) DimensionInput {
	return DimensionInput{
		BodyWidthMm:          finance.ParseOptionalInt64(c.GetString("bodyWidthMmStr")),
		BodyDepthMm:          finance.ParseOptionalInt64(c.GetString("bodyDepthMmStr")),
		BodyHeightMm:         finance.ParseOptionalInt64(c.GetString("bodyHeightMmStr")),
		MinClearanceWidthMm:  finance.ParseOptionalInt64(c.GetString("minClearanceWidthMmStr")),
		MinClearanceDepthMm:  finance.ParseOptionalInt64(c.GetString("minClearanceDepthMmStr")),
		MinClearanceHeightMm: finance.ParseOptionalInt64(c.GetString("minClearanceHeightMmStr")),
		CabinetNetWidthMm:    finance.ParseOptionalInt64(c.GetString("cabinetNetWidthMmStr")),
		CabinetNetDepthMm:    finance.ParseOptionalInt64(c.GetString("cabinetNetDepthMmStr")),
		CabinetNetHeightMm:   finance.ParseOptionalInt64(c.GetString("cabinetNetHeightMmStr")),
	}
}

func applyDimensionFields(c *core.Record, req candidateReq, replaceAll bool) {
	setOpt := func(field string, v *int64) {
		if replaceAll || v != nil {
			c.Set(field, finance.FormatOptionalInt64(v))
		}
	}
	setOpt("bodyWidthMmStr", req.BodyWidthMm)
	setOpt("bodyDepthMmStr", req.BodyDepthMm)
	setOpt("bodyHeightMmStr", req.BodyHeightMm)
	setOpt("minClearanceWidthMmStr", req.MinClearanceWidthMm)
	setOpt("minClearanceDepthMmStr", req.MinClearanceDepthMm)
	setOpt("minClearanceHeightMmStr", req.MinClearanceHeightMm)
	setOpt("cabinetNetWidthMmStr", req.CabinetNetWidthMm)
	setOpt("cabinetNetDepthMmStr", req.CabinetNetDepthMm)
	setOpt("cabinetNetHeightMmStr", req.CabinetNetHeightMm)
}

func dimsEqual(a, b DimensionInput) bool {
	eq := func(x, y *int64) bool {
		if x == nil && y == nil {
			return true
		}
		if x == nil || y == nil {
			return false
		}
		return *x == *y
	}
	return eq(a.BodyWidthMm, b.BodyWidthMm) &&
		eq(a.BodyDepthMm, b.BodyDepthMm) &&
		eq(a.BodyHeightMm, b.BodyHeightMm) &&
		eq(a.MinClearanceWidthMm, b.MinClearanceWidthMm) &&
		eq(a.MinClearanceDepthMm, b.MinClearanceDepthMm) &&
		eq(a.MinClearanceHeightMm, b.MinClearanceHeightMm) &&
		eq(a.CabinetNetWidthMm, b.CabinetNetWidthMm) &&
		eq(a.CabinetNetDepthMm, b.CabinetNetDepthMm) &&
		eq(a.CabinetNetHeightMm, b.CabinetNetHeightMm)
}

func formatDate(t time.Time) string {
	if t.IsZero() {
		return ""
	}
	return t.UTC().Format(time.RFC3339)
}

func defaultStr(v, fallback string) string {
	if strings.TrimSpace(v) == "" {
		return fallback
	}
	return strings.TrimSpace(v)
}

func validSource(v string) bool {
	switch v {
	case "self_buy", "package", "custom", "existing", "gift":
		return true
	default:
		return false
	}
}

func validProgress(v string) bool {
	switch v {
	case "researching", "comparing", "decided", "ordered", "delivered", "installed", "accepted":
		return true
	default:
		return false
	}
}

func validPlanStatus(v string) bool {
	switch v {
	case "active", "paused", "reserved", "cancelled":
		return true
	default:
		return false
	}
}

func sourceZh(v string) string {
	switch v {
	case "self_buy":
		return "自购"
	case "package":
		return "装修套餐"
	case "custom":
		return "定制提供"
	case "existing":
		return "已有利旧"
	case "gift":
		return "赠送"
	default:
		return v
	}
}

func progressZh(v string) string {
	switch v {
	case "researching":
		return "待研究"
	case "comparing":
		return "选型中"
	case "decided":
		return "已确定"
	case "ordered":
		return "已下单"
	case "delivered":
		return "已到货"
	case "installed":
		return "已安装"
	case "accepted":
		return "已验收"
	default:
		return v
	}
}

func planStatusZh(v string) string {
	switch v {
	case "active":
		return "进行中"
	case "paused":
		return "暂缓"
	case "reserved":
		return "仅预留"
	case "cancelled":
		return "取消"
	default:
		return v
	}
}
