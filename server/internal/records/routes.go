package records

import (
	"bytes"
	"database/sql"
	"errors"
	"io"
	"mime/multipart"
	"net/http"
	"os"
	"path/filepath"
	"strconv"
	"strings"
	"time"

	"github.com/Extra2001/renojot/server/internal/authz"
	"github.com/Extra2001/renojot/server/internal/ops"
	"github.com/Extra2001/renojot/server/internal/upload"
	"github.com/pocketbase/dbx"
	"github.com/pocketbase/pocketbase/apis"
	"github.com/pocketbase/pocketbase/core"
	"github.com/pocketbase/pocketbase/tools/filesystem"
)

const (
	defaultMaxUploadBytes int64 = 20 * 1024 * 1024
	maxFilesPerRequest          = 9
	// 9 full originals plus 1 MiB for multipart headers and record fields.
	maxFormBytes = defaultMaxUploadBytes*maxFilesPerRequest + (1 << 20)
)

var allowedMimeTypes = map[string]bool{
	"image/jpeg":      true,
	"image/png":       true,
	"image/webp":      true,
	"image/gif":       true,
	"image/heic":      true,
	"image/heif":      true,
	"application/pdf": true,
}

// RegisterRoutes mounts M1 site record & attachment APIs under /api/renovation/v1.
func RegisterRoutes(se *core.ServeEvent) {
	authed := se.Router.Group("/api/renovation/v1")
	authed.Bind(apis.RequireAuth("users"))

	authed.GET("/projects/{id}/records", handleListRecords)
	authed.POST("/projects/{id}/records", handleCreateRecord).Bind(upload.Limit(maxFormBytes))
	authed.GET("/projects/{id}/records/{recordId}", handleGetRecord)
	authed.PATCH("/projects/{id}/records/{recordId}", handleUpdateRecord)
	authed.DELETE("/projects/{id}/records/{recordId}", handleDeleteRecord)
	authed.POST("/projects/{id}/records/{recordId}/attachments", handleAddAttachments).Bind(upload.Limit(maxFormBytes))
	authed.DELETE("/projects/{id}/records/{recordId}/attachments/{attId}", handleDeleteAttachment)
}

func handleListRecords(e *core.RequestEvent) error {
	projectID := e.Request.PathValue("id")
	member, err := authz.RequireProjectMember(e, projectID)
	if err != nil {
		return err
	}

	filter := "project = {:project}"
	params := dbx.Params{"project": projectID}

	// 外部协作者与访客仅允许读取明确共享的施工记录，搜索与筛选均不可越权读取家庭私密记录
	if !member.IsFamilyMember() {
		filter += " && visibility = 'shared'"
	} else if vis := strings.TrimSpace(e.Request.URL.Query().Get("visibility")); vis == "family" || vis == "shared" {
		filter += " && visibility = {:vis}"
		params["vis"] = vis
	}
	if authorID := strings.TrimSpace(e.Request.URL.Query().Get("createdBy")); authorID != "" {
		filter += " && createdBy = {:createdBy}"
		params["createdBy"] = authorID
	}
	if room := strings.TrimSpace(e.Request.URL.Query().Get("roomName")); room != "" {
		filter += " && roomName = {:roomName}"
		params["roomName"] = room
	}
	if wall := strings.TrimSpace(e.Request.URL.Query().Get("wallLabel")); wall != "" {
		filter += " && wallLabel = {:wallLabel}"
		params["wallLabel"] = wall
	}
	if stage := strings.TrimSpace(e.Request.URL.Query().Get("stageName")); stage != "" {
		filter += " && stageName = {:stageName}"
		params["stageName"] = stage
	}
	if q := strings.TrimSpace(e.Request.URL.Query().Get("q")); q != "" {
		filter += " && (content ~ {:q} || roomName ~ {:q} || wallLabel ~ {:q} || stageName ~ {:q})"
		params["q"] = q
	}

	limit := 50
	if rawLimit := strings.TrimSpace(e.Request.URL.Query().Get("limit")); rawLimit != "" {
		if v, err := strconv.Atoi(rawLimit); err == nil && v > 0 && v <= 200 {
			limit = v
		}
	}

	recs, err := e.App.FindRecordsByFilter("records", filter, "-created", limit, 0, params)
	if err != nil {
		return e.InternalServerError("读取记录列表失败", err)
	}

	items := make([]map[string]any, 0, len(recs))
	for _, r := range recs {
		dto, err := serializeRecordWithAttachments(e.App, r)
		if err != nil {
			return e.InternalServerError("组装记录数据失败", err)
		}
		items = append(items, dto)
	}
	return e.JSON(http.StatusOK, map[string]any{
		"items": items,
	})
}

func handleGetRecord(e *core.RequestEvent) error {
	projectID := e.Request.PathValue("id")
	recordID := e.Request.PathValue("recordId")
	member, err := authz.RequireProjectMember(e, projectID)
	if err != nil {
		return err
	}

	rec, err := e.App.FindRecordById("records", recordID)
	if err != nil || rec.GetString("project") != projectID {
		return e.NotFoundError("记录不存在或无权访问", nil)
	}
	if !member.IsFamilyMember() && rec.GetString("visibility") != "shared" {
		return e.NotFoundError("记录不存在或无权访问", nil)
	}

	dto, err := serializeRecordWithAttachments(e.App, rec)
	if err != nil {
		return e.InternalServerError("读取记录详情失败", err)
	}
	return e.JSON(http.StatusOK, dto)
}

type createRecordJSONReq struct {
	Content    string `json:"content"`
	RoomName   string `json:"roomName"`
	WallLabel  string `json:"wallLabel"`
	StageName  string `json:"stageName"`
	Visibility string `json:"visibility"`
	ClientOpID string `json:"clientOpId"`
}

type validatedUpload struct {
	File         *filesystem.File
	MimeType     string
	SizeBytes    int64
	OriginalName string
}

func handleCreateRecord(e *core.RequestEvent) error {
	projectID := e.Request.PathValue("id")
	member, err := authz.RequireProjectMember(e, projectID)
	if err != nil {
		return err
	}
	if !member.CanWriteSharedRecords() {
		return e.ForbiddenError("访客仅可查看共享施工内容，不能新增记录", nil)
	}

	var (
		content    string
		roomName   string
		wallLabel  string
		stageName  string
		visibility string
		clientOpID string
		uploads    []validatedUpload
	)

	ct := e.Request.Header.Get("Content-Type")
	if strings.HasPrefix(ct, "multipart/form-data") {
		var problem *uploadProblem
		uploads, problem = parseUploads(e.Request)
		if problem != nil {
			return problem.write(e)
		}
		content = strings.TrimSpace(e.Request.FormValue("content"))
		roomName = strings.TrimSpace(e.Request.FormValue("roomName"))
		wallLabel = strings.TrimSpace(e.Request.FormValue("wallLabel"))
		stageName = strings.TrimSpace(e.Request.FormValue("stageName"))
		visibility = strings.TrimSpace(e.Request.FormValue("visibility"))
		clientOpID = strings.TrimSpace(e.Request.FormValue("clientOpId"))

	} else {
		var req createRecordJSONReq
		if err := e.BindBody(&req); err != nil {
			return authz.WriteError(e, http.StatusBadRequest, "invalid_body", "请求参数格式不正确", nil)
		}
		content = strings.TrimSpace(req.Content)
		roomName = strings.TrimSpace(req.RoomName)
		wallLabel = strings.TrimSpace(req.WallLabel)
		stageName = strings.TrimSpace(req.StageName)
		visibility = strings.TrimSpace(req.Visibility)
		clientOpID = strings.TrimSpace(req.ClientOpID)
	}

	// 家庭记录默认仅家庭可见；外部协作者追加的本人施工记录自动为 shared
	if !member.IsFamilyMember() {
		visibility = "shared"
	} else if visibility != "shared" {
		visibility = "family"
	}

	// 产品约束：照片和一句话任有其一即可，均为空则拒绝。
	if content == "" && len(uploads) == 0 {
		return authz.WriteError(e, http.StatusBadRequest, "empty_record", "请填写一句话或至少选择一张照片", nil)
	}
	if len([]rune(content)) > 10000 {
		return authz.WriteError(e, http.StatusBadRequest, "content_too_long", "正文内容不能超过 10000 字", nil)
	}

	// 幂等去重：相同 (project, createdBy, clientOpId) 重复提交直接返回已有记录，不产生重复数据。
	if clientOpID != "" {
		existing, err := e.App.FindFirstRecordByFilter(
			"records",
			"project = {:project} && createdBy = {:user} && clientOpId = {:opId}",
			dbx.Params{
				"project": projectID,
				"user":    e.Auth.Id,
				"opId":    clientOpID,
			},
		)
		if err == nil && existing != nil {
			dto, err := serializeRecordWithAttachments(e.App, existing)
			if err != nil {
				return e.InternalServerError("读取已保存记录失败", err)
			}
			return e.JSON(http.StatusOK, dto)
		}
	}

	authorName := authz.DisplayNameForUser(e.Auth)
	var savedRecord *core.Record

	err = e.App.RunInTransaction(func(txApp core.App) error {
		if clientOpID != "" {
			existing, err := txApp.FindFirstRecordByFilter(
				"records",
				"project = {:project} && createdBy = {:user} && clientOpId = {:opId}",
				dbx.Params{
					"project": projectID,
					"user":    e.Auth.Id,
					"opId":    clientOpID,
				},
			)
			if err == nil && existing != nil {
				savedRecord = existing
				return nil
			}
		}

		if err := checkQuota(txApp, projectID, uploads); err != nil {
			return err
		}
		recCol, err := txApp.FindCollectionByNameOrId("records")
		if err != nil {
			return err
		}
		attCol, err := txApp.FindCollectionByNameOrId("attachments")
		if err != nil {
			return err
		}

		rec := core.NewRecord(recCol)
		rec.Set("project", projectID)
		rec.Set("createdBy", e.Auth.Id)
		rec.Set("authorName", authorName)
		rec.Set("content", content)
		rec.Set("roomName", roomName)
		rec.Set("wallLabel", wallLabel)
		rec.Set("stageName", stageName)
		rec.Set("visibility", visibility)
		rec.Set("revision", 1)
		rec.Set("clientOpId", clientOpID)
		if err := txApp.Save(rec); err != nil {
			return err
		}

		for idx, u := range uploads {
			if err := e.Request.Context().Err(); err != nil {
				return err
			}
			att := core.NewRecord(attCol)
			att.Set("project", projectID)
			att.Set("record", rec.Id)
			att.Set("createdBy", e.Auth.Id)
			att.Set("file", u.File)
			att.Set("mimeType", u.MimeType)
			att.Set("sizeBytes", u.SizeBytes)
			att.Set("originalName", u.OriginalName)
			if clientOpID != "" {
				att.Set("clientOpId", clientOpID+"#"+strconv.Itoa(idx))
			}
			if err := txApp.Save(att); err != nil {
				return err
			}
		}

		savedRecord = rec
		return e.Request.Context().Err()
	})
	if err != nil {
		if errors.Is(err, errQuota) {
			return quotaError(e)
		}
		// 并发重试撞唯一索引时再查一次返回幂等结果
		if clientOpID != "" {
			if existing, findErr := e.App.FindFirstRecordByFilter(
				"records",
				"project = {:project} && createdBy = {:user} && clientOpId = {:opId}",
				dbx.Params{
					"project": projectID,
					"user":    e.Auth.Id,
					"opId":    clientOpID,
				},
			); findErr == nil && existing != nil {
				dto, dtoErr := serializeRecordWithAttachments(e.App, existing)
				if dtoErr == nil {
					return e.JSON(http.StatusOK, dto)
				}
			}
		}
		return e.InternalServerError("保存现场记录失败", err)
	}

	dto, err := serializeRecordWithAttachments(e.App, savedRecord)
	if err != nil {
		return e.InternalServerError("读取已保存记录失败", err)
	}
	return e.JSON(http.StatusCreated, dto)
}

type updateRecordReq struct {
	Content          *string `json:"content"`
	AppendNote       string  `json:"appendNote"`
	RoomName         *string `json:"roomName"`
	WallLabel        *string `json:"wallLabel"`
	StageName        *string `json:"stageName"`
	Visibility       *string `json:"visibility"`
	ExpectedRevision int     `json:"expectedRevision"`
}

func handleUpdateRecord(e *core.RequestEvent) error {
	projectID := e.Request.PathValue("id")
	recordID := e.Request.PathValue("recordId")
	member, err := authz.RequireProjectMember(e, projectID)
	if err != nil {
		return err
	}
	if !member.CanWriteSharedRecords() {
		return e.ForbiddenError("访客仅可查看共享施工内容", nil)
	}

	var req updateRecordReq
	if err := e.BindBody(&req); err != nil {
		return authz.WriteError(e, http.StatusBadRequest, "invalid_body", "请求参数格式不正确", nil)
	}
	if req.ExpectedRevision < 1 {
		return authz.WriteError(e, http.StatusBadRequest, "missing_revision", "更新记录必须提供 expectedRevision", nil)
	}

	var (
		errNotFound = errors.New("not_found")
		errConflict = errors.New("revision_conflict")
		errEmpty    = errors.New("empty_update")
		latestRec   *core.Record
	)

	err = e.App.RunInTransaction(func(txApp core.App) error {
		rec, err := txApp.FindRecordById("records", recordID)
		if err != nil || rec.GetString("project") != projectID {
			return errNotFound
		}
		if !member.IsFamilyMember() && (rec.GetString("visibility") != "shared" || rec.GetString("createdBy") != e.Auth.Id) {
			return errNotFound
		}
		latestRec = rec

		currentRev := rec.GetInt("revision")
		if currentRev != req.ExpectedRevision {
			return errConflict
		}

		changed := false
		if req.Content != nil {
			nextContent := strings.TrimSpace(*req.Content)
			if nextContent == "" {
				// 检查是否至少有附件，否则不允许把无图记录改空
				atts, _ := txApp.FindAllRecords("attachments", dbx.HashExp{"record": rec.Id})
				if len(atts) == 0 {
					return errEmpty
				}
			}
			rec.Set("content", nextContent)
			changed = true
		}

		if note := strings.TrimSpace(req.AppendNote); note != "" {
			author := authz.DisplayNameForUser(e.Auth)
			stamp := time.Now().UTC().Format("01-02 15:04")
			line := "[" + author + " 补充 " + stamp + " UTC] " + note
			existing := strings.TrimSpace(rec.GetString("content"))
			if existing == "" {
				rec.Set("content", line)
			} else {
				rec.Set("content", existing+"\n\n"+line)
			}
			changed = true
		}

		if req.RoomName != nil {
			rec.Set("roomName", strings.TrimSpace(*req.RoomName))
			changed = true
		}
		if req.WallLabel != nil {
			rec.Set("wallLabel", strings.TrimSpace(*req.WallLabel))
			changed = true
		}
		if req.StageName != nil {
			rec.Set("stageName", strings.TrimSpace(*req.StageName))
			changed = true
		}
		if req.Visibility != nil && member.IsFamilyMember() {
			if *req.Visibility == "family" || *req.Visibility == "shared" {
				rec.Set("visibility", *req.Visibility)
				changed = true
			}
		}
		if !changed {
			return errEmpty
		}

		rec.Set("revision", currentRev+1)
		if err := txApp.Save(rec); err != nil {
			return err
		}
		latestRec = rec
		return nil
	})
	if err != nil {
		switch {
		case errors.Is(err, errNotFound) || errors.Is(err, sql.ErrNoRows):
			return e.NotFoundError("记录不存在或无权访问", nil)
		case errors.Is(err, errEmpty):
			return authz.WriteError(e, http.StatusBadRequest, "empty_update", "请填写要修改或补充的内容", nil)
		case errors.Is(err, errConflict):
			dto, _ := serializeRecordWithAttachments(e.App, latestRec)
			return authz.WriteError(e, http.StatusConflict, "revision_conflict", "记录已被其他成员更新，请确认最新内容后再保存", map[string]any{
				"latest": dto,
			})
		default:
			return e.InternalServerError("更新记录失败", err)
		}
	}

	dto, err := serializeRecordWithAttachments(e.App, latestRec)
	if err != nil {
		return e.InternalServerError("读取更新后记录失败", err)
	}
	return e.JSON(http.StatusOK, dto)
}

func handleAddAttachments(e *core.RequestEvent) error {
	projectID := e.Request.PathValue("id")
	recordID := e.Request.PathValue("recordId")
	member, err := authz.RequireProjectMember(e, projectID)
	if err != nil {
		return err
	}
	if !member.CanWriteSharedRecords() {
		return e.ForbiddenError("访客仅可查看共享施工内容", nil)
	}

	uploads, problem := parseUploads(e.Request)
	if problem != nil {
		return problem.write(e)
	}
	if len(uploads) == 0 {
		return authz.WriteError(e, http.StatusBadRequest, "missing_file", "请选择要上传的图片或 PDF 文件", nil)
	}
	clientOpID := strings.TrimSpace(e.Request.FormValue("clientOpId"))

	var updatedRec *core.Record
	err = e.App.RunInTransaction(func(txApp core.App) error {
		rec, err := txApp.FindRecordById("records", recordID)
		if err != nil || rec.GetString("project") != projectID {
			return sql.ErrNoRows
		}
		if !member.IsFamilyMember() && (rec.GetString("visibility") != "shared" || rec.GetString("createdBy") != e.Auth.Id) {
			return sql.ErrNoRows
		}
		attCol, err := txApp.FindCollectionByNameOrId("attachments")
		if err != nil {
			return err
		}

		var fresh []validatedUpload
		var keys []string
		for idx, u := range uploads {
			opKey := ""
			if clientOpID != "" {
				opKey = clientOpID + "#" + strconv.Itoa(idx)
				existing, lookupErr := txApp.FindFirstRecordByFilter("attachments",
					"project = {:project} && createdBy = {:user} && clientOpId = {:opId}",
					dbx.Params{"project": projectID, "user": e.Auth.Id, "opId": opKey})
				if lookupErr == nil && existing != nil {
					continue
				}
				if lookupErr != nil && !errors.Is(lookupErr, sql.ErrNoRows) {
					return lookupErr
				}
			}
			fresh = append(fresh, u)
			keys = append(keys, opKey)
		}
		if len(fresh) == 0 {
			updatedRec = rec
			return nil
		}
		if err := checkQuota(txApp, projectID, fresh); err != nil {
			return err
		}
		for i, u := range fresh {
			if err := e.Request.Context().Err(); err != nil {
				return err
			}
			att := core.NewRecord(attCol)
			att.Set("project", projectID)
			att.Set("record", rec.Id)
			att.Set("createdBy", e.Auth.Id)
			att.Set("file", u.File)
			att.Set("mimeType", u.MimeType)
			att.Set("sizeBytes", u.SizeBytes)
			att.Set("originalName", u.OriginalName)
			att.Set("clientOpId", keys[i])
			if err := txApp.Save(att); err != nil {
				return err
			}
		}

		rec.Set("revision", rec.GetInt("revision")+1)
		if err := txApp.Save(rec); err != nil {
			return err
		}
		updatedRec = rec
		return e.Request.Context().Err()
	})
	if err != nil {
		if errors.Is(err, errQuota) {
			return quotaError(e)
		}
		if errors.Is(err, sql.ErrNoRows) {
			return e.NotFoundError("记录不存在或无权访问", nil)
		}
		return e.InternalServerError("上传附件失败", err)
	}

	dto, err := serializeRecordWithAttachments(e.App, updatedRec)
	if err != nil {
		return e.InternalServerError("读取更新后记录失败", err)
	}
	return e.JSON(http.StatusCreated, dto)
}

func handleDeleteRecord(e *core.RequestEvent) error {
	projectID := e.Request.PathValue("id")
	recordID := e.Request.PathValue("recordId")
	member, err := authz.RequireProjectMember(e, projectID)
	if err != nil {
		return err
	}
	if !member.CanWriteSharedRecords() {
		return e.ForbiddenError("访客仅可查看共享施工内容", nil)
	}

	errNotFound := errors.New("not_found")
	err = e.App.RunInTransaction(func(txApp core.App) error {
		rec, err := txApp.FindRecordById("records", recordID)
		if err != nil || rec.GetString("project") != projectID {
			return errNotFound
		}
		if !member.IsFamilyMember() && (rec.GetString("visibility") != "shared" || rec.GetString("createdBy") != e.Auth.Id) {
			return errNotFound
		}
		return txApp.Delete(rec)
	})
	if err != nil {
		if errors.Is(err, errNotFound) || errors.Is(err, sql.ErrNoRows) {
			return e.NotFoundError("记录不存在或无权访问", nil)
		}
		return e.InternalServerError("删除记录失败", err)
	}
	return e.JSON(http.StatusOK, map[string]any{"deletedId": recordID})
}

func handleDeleteAttachment(e *core.RequestEvent) error {
	projectID := e.Request.PathValue("id")
	recordID := e.Request.PathValue("recordId")
	attID := e.Request.PathValue("attId")
	member, err := authz.RequireProjectMember(e, projectID)
	if err != nil {
		return err
	}
	if !member.CanWriteSharedRecords() {
		return e.ForbiddenError("访客仅可查看共享施工内容", nil)
	}

	errNotFound := errors.New("not_found")
	errLast := errors.New("last_attachment")
	var updatedRec *core.Record
	err = e.App.RunInTransaction(func(txApp core.App) error {
		rec, err := txApp.FindRecordById("records", recordID)
		if err != nil || rec.GetString("project") != projectID {
			return errNotFound
		}
		if !member.IsFamilyMember() && (rec.GetString("visibility") != "shared" || rec.GetString("createdBy") != e.Auth.Id) {
			return errNotFound
		}
		att, err := txApp.FindRecordById("attachments", attID)
		if err != nil || att.GetString("project") != projectID || att.GetString("record") != recordID {
			return errNotFound
		}
		atts, err := txApp.FindAllRecords("attachments", dbx.HashExp{"record": rec.Id})
		if err != nil {
			return err
		}
		if strings.TrimSpace(rec.GetString("content")) == "" && len(atts) <= 1 {
			return errLast
		}
		if err := txApp.Delete(att); err != nil {
			return err
		}
		rec.Set("revision", rec.GetInt("revision")+1)
		if err := txApp.Save(rec); err != nil {
			return err
		}
		updatedRec = rec
		return nil
	})
	if err != nil {
		switch {
		case errors.Is(err, errNotFound) || errors.Is(err, sql.ErrNoRows):
			return e.NotFoundError("记录或附件不存在或无权访问", nil)
		case errors.Is(err, errLast):
			return authz.WriteError(e, http.StatusBadRequest, "empty_record", "记录至少需要保留一句话或一张照片，不能删除最后一个附件", nil)
		default:
			return e.InternalServerError("删除附件失败", err)
		}
	}
	dto, err := serializeRecordWithAttachments(e.App, updatedRec)
	if err != nil {
		return e.InternalServerError("读取更新后记录失败", err)
	}
	return e.JSON(http.StatusOK, dto)
}

var errQuota = errors.New("storage quota exceeded")

func quotaError(e *core.RequestEvent) error {
	return authz.WriteError(e, http.StatusRequestEntityTooLarge, "storage_quota_exceeded", "当前项目附件空间已达上限，请导出备份或清理后再上传", nil)
}

// Count only new attachments, after deduplication and inside the write transaction.
func checkQuota(app core.App, pid string, uploads []validatedUpload) error {
	if len(uploads) == 0 {
		return nil
	}
	var total int64
	for _, u := range uploads {
		total += u.SizeBytes
	}
	_, exceeded, err := ops.CheckProjectQuota(app, pid, total)
	if err != nil {
		return err
	}
	if exceeded {
		return errQuota
	}
	return nil
}

type uploadProblem struct {
	status        int
	code, message string
}

func (p *uploadProblem) write(e *core.RequestEvent) error {
	return authz.WriteError(e, p.status, p.code, p.message, nil)
}

func parseUploads(r *http.Request) ([]validatedUpload, *uploadProblem) {
	if err := r.ParseMultipartForm(upload.Memory); err != nil {
		if errors.Is(err, apis.ErrRequestEntityTooLarge) {
			return nil, &uploadProblem{413, "request_too_large", "上传请求超过总大小限制"}
		}
		return nil, &uploadProblem{400, "invalid_multipart", "上传表单解析失败"}
	}
	for field := range r.MultipartForm.File {
		if field != "file" && field != "files" {
			return nil, &uploadProblem{400, "invalid_multipart", "未知附件字段"}
		}
	}
	headers := append(r.MultipartForm.File["files"], r.MultipartForm.File["file"]...)
	if len(headers) > maxFilesPerRequest {
		return nil, &uploadProblem{400, "too_many_files", "单次最多上传 9 个附件"}
	}
	var uploads []validatedUpload
	for _, fh := range headers {
		u, status, code, msg := validateMultipartFile(fh, maxUploadBytes())
		if code != "" {
			return nil, &uploadProblem{status, code, msg}
		}
		uploads = append(uploads, u)
	}
	return uploads, nil
}

func validateMultipartFile(fh *multipart.FileHeader, maxBytes int64) (validatedUpload, int, string, string) {
	if fh == nil || fh.Size <= 0 {
		return validatedUpload{}, http.StatusBadRequest, "empty_file", "附件内容为空"
	}
	if fh.Size > maxBytes {
		return validatedUpload{}, http.StatusRequestEntityTooLarge, "file_too_large", "单个附件不能超过 20 MB"
	}

	src, err := fh.Open()
	if err != nil {
		return validatedUpload{}, http.StatusBadRequest, "invalid_file", "无法读取上传文件"
	}
	defer src.Close()

	var head [512]byte
	n, err := io.ReadFull(src, head[:])
	if (err != nil && err != io.ErrUnexpectedEOF) || int64(n) != min(fh.Size, int64(len(head))) {
		return validatedUpload{}, http.StatusBadRequest, "invalid_file", "读取上传文件失败"
	}
	detected := detectMimeType(head[:n], fh.Filename)
	if !allowedMimeTypes[detected] {
		return validatedUpload{}, http.StatusUnsupportedMediaType, "unsupported_file_type", "仅支持常见图片格式（JPG/PNG/WebP/GIF/HEIC）或 PDF 文件"
	}

	name := filepath.Base(strings.TrimSpace(fh.Filename))
	if name == "" || name == "." || name == "/" {
		name = "upload"
	}
	fh.Filename = name
	f, err := filesystem.NewFileFromMultipart(fh)
	if err != nil {
		return validatedUpload{}, http.StatusBadRequest, "invalid_file", "处理附件失败"
	}

	return validatedUpload{
		File:         f,
		MimeType:     detected,
		SizeBytes:    fh.Size,
		OriginalName: name,
	}, 0, "", ""
}

func detectMimeType(data []byte, filename string) string {
	sniff := http.DetectContentType(data)
	if idx := strings.Index(sniff, ";"); idx >= 0 {
		sniff = strings.TrimSpace(sniff[:idx])
	}
	if allowedMimeTypes[sniff] {
		return sniff
	}
	// HEIC/HEIF 识别（ISO BMFF ftyp box）
	if len(data) >= 12 && bytes.Equal(data[4:8], []byte("ftyp")) {
		brand := string(data[8:12])
		switch brand {
		case "heic", "heix", "hevc", "hevx", "mif1", "msf1":
			ext := strings.ToLower(filepath.Ext(filename))
			if ext == ".heif" {
				return "image/heif"
			}
			return "image/heic"
		}
	}
	return sniff
}

func serializeRecordWithAttachments(app core.App, rec *core.Record) (map[string]any, error) {
	atts, err := app.FindRecordsByFilter(
		"attachments",
		"record = {:record}",
		"created",
		50,
		0,
		dbx.Params{"record": rec.Id},
	)
	if err != nil {
		return nil, err
	}

	authorName := strings.TrimSpace(rec.GetString("authorName"))
	if authorName == "" {
		if u, err := app.FindRecordById("users", rec.GetString("createdBy")); err == nil {
			authorName = authz.DisplayNameForUser(u)
		} else {
			authorName = "未知成员"
		}
	}

	attItems := make([]map[string]any, 0, len(atts))
	for _, a := range atts {
		attItems = append(attItems, map[string]any{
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
		"projectId":   rec.GetString("project"),
		"createdBy":   rec.GetString("createdBy"),
		"authorName":  authorName,
		"content":     rec.GetString("content"),
		"roomName":    rec.GetString("roomName"),
		"wallLabel":   rec.GetString("wallLabel"),
		"stageName":   rec.GetString("stageName"),
		"visibility":  rec.GetString("visibility"),
		"revision":    rec.GetInt("revision"),
		"clientOpId":  rec.GetString("clientOpId"),
		"created":     rec.GetString("created"),
		"updated":     rec.GetString("updated"),
		"attachments": attItems,
	}, nil
}

func maxUploadBytes() int64 {
	if raw := strings.TrimSpace(os.Getenv("RENOJOT_MAX_UPLOAD_BYTES")); raw != "" {
		if v, err := strconv.ParseInt(raw, 10, 64); err == nil && v > 0 {
			return min(v, defaultMaxUploadBytes)
		}
	}
	return defaultMaxUploadBytes
}
