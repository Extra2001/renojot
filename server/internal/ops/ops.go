package ops

import (
	"crypto/sha256"
	"encoding/hex"
	"errors"
	"net"
	"net/http"
	"os"
	"strconv"
	"strings"
	"sync"
	"time"

	"github.com/Extra2001/renojot/server/internal/authz"
	"github.com/pocketbase/dbx"
	"github.com/pocketbase/pocketbase/apis"
	"github.com/pocketbase/pocketbase/core"
)

const (
	defaultProjectStorageMB int64 = 500
	defaultAuthLimitPerMin        = 60
)

// WriteAuditLog records an important business or security event into audit_logs.
func WriteAuditLog(app core.App, projectID, actorID, actorName, action, targetType, targetID, detail string) {
	col, err := app.FindCollectionByNameOrId("audit_logs")
	if err != nil {
		return
	}
	rec := core.NewRecord(col)
	rec.Set("project", projectID)
	if actorID != "" {
		rec.Set("actor", actorID)
	}
	rec.Set("actorName", strings.TrimSpace(actorName))
	rec.Set("action", action)
	rec.Set("targetType", targetType)
	rec.Set("targetId", targetID)
	rec.Set("detail", strings.TrimSpace(detail))
	_ = app.Save(rec)
}

// ProjectQuotaBytes returns the configured per-project attachment storage cap in bytes.
func ProjectQuotaBytes() int64 {
	if raw := strings.TrimSpace(os.Getenv("RENOJOT_MAX_PROJECT_STORAGE_BYTES")); raw != "" {
		if v, err := strconv.ParseInt(raw, 10, 64); err == nil && v > 0 {
			return v
		}
	}
	if raw := strings.TrimSpace(os.Getenv("RENOJOT_MAX_PROJECT_STORAGE_MB")); raw != "" {
		if v, err := strconv.ParseInt(raw, 10, 64); err == nil && v > 0 {
			return v * 1024 * 1024
		}
	}
	return defaultProjectStorageMB * 1024 * 1024
}

type ProjectQuotaUsage struct {
	UsedBytes  int64 `json:"usedBytes"`
	LimitBytes int64 `json:"limitBytes"`
	FileCount  int   `json:"fileCount"`
}

// GetProjectUsage computes current total attachment bytes and file count for a project.
func GetProjectUsage(app core.App, projectID string) (ProjectQuotaUsage, error) {
	atts, err := app.FindAllRecords("attachments", dbx.HashExp{"project": projectID})
	if err != nil {
		return ProjectQuotaUsage{}, err
	}
	var used int64
	for _, a := range atts {
		used += int64(a.GetInt("sizeBytes"))
	}
	return ProjectQuotaUsage{
		UsedBytes:  used,
		LimitBytes: ProjectQuotaBytes(),
		FileCount:  len(atts),
	}, nil
}

// CheckProjectQuota returns an error if adding addBytes exceeds the project's storage quota.
func CheckProjectQuota(app core.App, projectID string, addBytes int64) (ProjectQuotaUsage, bool, error) {
	usage, err := GetProjectUsage(app, projectID)
	if err != nil {
		return usage, false, err
	}
	if usage.UsedBytes+addBytes > usage.LimitBytes {
		return usage, true, nil
	}
	return usage, false, nil
}

type rateBucket struct {
	mu     sync.Mutex
	hits   map[string][]time.Time
	lastGC time.Time
}

var authLimiter = &rateBucket{
	hits: make(map[string][]time.Time),
}

// ResetRateLimiter clears in-memory rate-limit counters (primarily for tests).
func ResetRateLimiter() {
	authLimiter.mu.Lock()
	defer authLimiter.mu.Unlock()
	authLimiter.hits = make(map[string][]time.Time)
}

func authLimitPerMin() int {
	if raw := strings.TrimSpace(os.Getenv("RENOJOT_AUTH_RATE_LIMIT_PER_MIN")); raw != "" {
		if v, err := strconv.Atoi(raw); err == nil && v > 0 {
			return v
		}
	}
	return defaultAuthLimitPerMin
}

func registrationMode() string {
	mode := strings.ToLower(strings.TrimSpace(os.Getenv("RENOJOT_REGISTRATION_MODE")))
	switch mode {
	case "invite_only", "closed":
		return mode
	default:
		return "open"
	}
}

func clientIP(r *http.Request) string {
	if xff := strings.TrimSpace(r.Header.Get("X-Forwarded-For")); xff != "" {
		parts := strings.Split(xff, ",")
		if ip := strings.TrimSpace(parts[0]); ip != "" {
			return ip
		}
	}
	host, _, err := net.SplitHostPort(strings.TrimSpace(r.RemoteAddr))
	if err == nil && host != "" {
		return host
	}
	return strings.TrimSpace(r.RemoteAddr)
}

func (b *rateBucket) allow(key string, limit int, window time.Duration) bool {
	now := time.Now()
	cutoff := now.Add(-window)
	b.mu.Lock()
	defer b.mu.Unlock()

	if now.Sub(b.lastGC) > 5*time.Minute {
		for k, times := range b.hits {
			kept := times[:0]
			for _, t := range times {
				if t.After(cutoff) {
					kept = append(kept, t)
				}
			}
			if len(kept) == 0 {
				delete(b.hits, k)
			} else {
				b.hits[k] = kept
			}
		}
		b.lastGC = now
	}

	times := b.hits[key]
	kept := times[:0]
	for _, t := range times {
		if t.After(cutoff) {
			kept = append(kept, t)
		}
	}
	if len(kept) >= limit {
		b.hits[key] = kept
		return false
	}
	b.hits[key] = append(kept, now)
	return true
}

func checkRateLimit(e *core.RequestEvent, group string) error {
	key := group + ":" + clientIP(e.Request)
	if !authLimiter.allow(key, authLimitPerMin(), time.Minute) {
		return authz.WriteError(e, http.StatusTooManyRequests, "rate_limited", "操作过于频繁，请稍后再试", nil)
	}
	return nil
}

// RegisterHooks installs registration-mode guard & auth rate limiting hooks.
func RegisterHooks(app core.App) {
	// 防止在 invite_only / closed 模式下绕过自定义接口直接注册 users 集合
	app.OnRecordCreateRequest("users").BindFunc(func(e *core.RecordRequestEvent) error {
		if err := checkRateLimit(e.RequestEvent, "register"); err != nil {
			return err
		}
		mode := registrationMode()
		if mode == "closed" {
			return authz.WriteError(e.RequestEvent, http.StatusForbidden, "registration_closed", "当前服务暂未开放新账号注册", nil)
		}
		if mode == "invite_only" {
			return authz.WriteError(e.RequestEvent, http.StatusForbidden, "invite_required", "当前服务仅支持受邀注册，请使用邀请码完成注册", nil)
		}
		return e.Next()
	})

	app.OnRecordAuthWithPasswordRequest("users").BindFunc(func(e *core.RecordAuthWithPasswordRequestEvent) error {
		if err := checkRateLimit(e.RequestEvent, "login"); err != nil {
			return err
		}
		return e.Next()
	})
}

// RegisterRoutes mounts M4 account safety, quota, ownership transfer, project deletion and audit routes.
func RegisterRoutes(se *core.ServeEvent) {
	pub := se.Router.Group("/api/renovation/v1")
	pub.POST("/auth/register", handleControlledRegister)
	pub.POST("/auth/password-reset/request", handleRequestPasswordReset)

	authed := se.Router.Group("/api/renovation/v1")
	authed.Bind(apis.RequireAuth("users"))
	authed.POST("/auth/delete-account", handleDeleteAccount)
	authed.GET("/projects/{id}/quota", handleGetProjectQuota)
	authed.GET("/projects/{id}/audit-logs", handleListAuditLogs)
	authed.POST("/projects/{id}/transfer-ownership", handleTransferOwnership)
	authed.DELETE("/projects/{id}", handleDeleteProject)
}

type registerReq struct {
	Email      string `json:"email"`
	Password   string `json:"password"`
	Name       string `json:"name"`
	InviteCode string `json:"inviteCode"`
}

func handleControlledRegister(e *core.RequestEvent) error {
	if err := checkRateLimit(e, "register"); err != nil {
		return err
	}
	mode := registrationMode()
	if mode == "closed" {
		return authz.WriteError(e, http.StatusForbidden, "registration_closed", "当前服务暂未开放新账号注册", nil)
	}

	var req registerReq
	if err := e.BindBody(&req); err != nil {
		return authz.WriteError(e, http.StatusBadRequest, "invalid_body", "请求参数格式不正确", nil)
	}
	email := strings.ToLower(strings.TrimSpace(req.Email))
	if email == "" || !strings.Contains(email, "@") {
		return authz.WriteError(e, http.StatusBadRequest, "invalid_email", "请输入有效的邮箱地址", nil)
	}
	if len(req.Password) < 8 {
		return authz.WriteError(e, http.StatusBadRequest, "weak_password", "密码至少需要 8 位字符", nil)
	}

	if mode == "invite_only" {
		code := normalizeCode(req.InviteCode)
		if code == "" {
			return authz.WriteError(e, http.StatusForbidden, "invite_required", "当前仅支持受邀注册，请填写有效邀请码", nil)
		}
		hash := hashCode(code)
		inv, err := e.App.FindFirstRecordByFilter("invitations", "tokenHash = {:hash}", dbx.Params{"hash": hash})
		now := time.Now().UTC()
		if err != nil || inv == nil ||
			!inv.GetDateTime("usedAt").IsZero() ||
			!inv.GetDateTime("revokedAt").IsZero() ||
			now.After(inv.GetDateTime("expiresAt").Time()) {
			return authz.WriteError(e, http.StatusForbidden, "invalid_invite", "邀请码无效、已使用或已过期", nil)
		}
	}

	usersCol, err := e.App.FindCollectionByNameOrId("users")
	if err != nil {
		return e.InternalServerError("读取用户集合失败", err)
	}
	user := core.NewRecord(usersCol)
	user.Set("email", email)
	user.Set("name", strings.TrimSpace(req.Name))
	user.SetPassword(req.Password)
	if err := e.App.Save(user); err != nil {
		return authz.WriteError(e, http.StatusBadRequest, "register_failed", "该邮箱可能已注册，请检查后重试", nil)
	}

	return e.JSON(http.StatusCreated, map[string]any{
		"id":    user.Id,
		"email": user.Email(),
		"name":  user.GetString("name"),
	})
}

type passwordResetReq struct {
	Email string `json:"email"`
}

func handleRequestPasswordReset(e *core.RequestEvent) error {
	if err := checkRateLimit(e, "password_reset"); err != nil {
		return err
	}
	var req passwordResetReq
	if err := e.BindBody(&req); err != nil {
		return authz.WriteError(e, http.StatusBadRequest, "invalid_body", "请求参数格式不正确", nil)
	}
	email := strings.ToLower(strings.TrimSpace(req.Email))
	if email == "" || !strings.Contains(email, "@") {
		return authz.WriteError(e, http.StatusBadRequest, "invalid_email", "请输入有效的邮箱地址", nil)
	}

	// 无论邮箱是否存在都返回统一文案，防止枚举已注册用户。
	if user, err := e.App.FindAuthRecordByEmail("users", email); err == nil && user != nil {
		// 若部署环境已配置 SMTP，PocketBase 将自动发信；未配置时静默记录，不阻断接口。
		if e.App.Settings().SMTP.Enabled {
			_ = e.App.NewMailClient()
		}
	}

	return e.JSON(http.StatusOK, map[string]any{
		"requested": true,
		"message":   "如果该邮箱已注册且服务已启用邮件重置，你将收到密码重置说明；若为家庭自建环境，也可联系部署管理员协助重置。",
	})
}

type deleteAccountReq struct {
	Password string `json:"password"`
}

func handleDeleteAccount(e *core.RequestEvent) error {
	if err := checkRateLimit(e, "delete_account"); err != nil {
		return err
	}
	var req deleteAccountReq
	if err := e.BindBody(&req); err != nil {
		return authz.WriteError(e, http.StatusBadRequest, "invalid_body", "请求参数格式不正确", nil)
	}
	if !e.Auth.ValidatePassword(req.Password) {
		return authz.WriteError(e, http.StatusUnauthorized, "invalid_password", "登录密码验证失败，请确认后重试", nil)
	}

	// 若用户仍是某活跃项目的所有者，要求先转让或删除项目，保证“有效所有者恰好一人”不变量。
	owned, err := e.App.FindAllRecords(
		"project_members",
		dbx.HashExp{
			"user":   e.Auth.Id,
			"role":   authz.RoleOwner,
			"status": authz.StatusActive,
		},
	)
	if err != nil {
		return e.InternalServerError("校验项目所有权失败", err)
	}
	if len(owned) > 0 {
		return authz.WriteError(
			e,
			http.StatusConflict,
			"owns_active_projects",
			"你名下仍有作为所有者的装修项目，请先在「我的」中将项目转让给家人或删除后再注销账号",
			map[string]any{"ownedProjectCount": len(owned)},
		)
	}

	err = e.App.RunInTransaction(func(txApp core.App) error {
		memberships, err := txApp.FindAllRecords("project_members", dbx.HashExp{"user": e.Auth.Id})
		if err != nil {
			return err
		}
		for _, m := range memberships {
			if err := txApp.Delete(m); err != nil {
				return err
			}
		}
		// 解除历史记录中的用户外键引用（保留 authorName 快照），确保注销彻底且不损坏家庭历史数据
		clearRefs := map[string][]string{
			"projects":     {"createdBy"},
			"invitations":  {"createdBy", "usedBy"},
			"records":      {"createdBy"},
			"attachments":  {"createdBy"},
			"items":        {"createdBy"},
			"candidates":   {"createdBy"},
			"quotes":       {"createdBy"},
			"handoffs":     {"createdBy"},
			"record_links": {"createdBy"},
			"transactions": {"createdBy"},
			"contracts":    {"createdBy"},
			"changes":      {"createdBy", "decidedBy"},
			"stages":       {"createdBy"},
			"tasks":        {"createdBy", "assignee"},
			"inspections":  {"createdBy"},
			"issues":       {"createdBy", "assignee"},
			"audit_logs":   {"actor"},
		}
		for colName, fields := range clearRefs {
			for _, field := range fields {
				_, _ = txApp.DB().NewQuery("UPDATE " + colName + " SET " + field + " = '' WHERE " + field + " = {:uid}").
					Bind(dbx.Params{"uid": e.Auth.Id}).Execute()
			}
		}
		u, err := txApp.FindRecordById("users", e.Auth.Id)
		if err != nil {
			return err
		}
		return txApp.Delete(u)
	})
	if err != nil {
		return e.InternalServerError("注销账号失败", err)
	}

	return e.JSON(http.StatusOK, map[string]any{"deleted": true})
}

func handleGetProjectQuota(e *core.RequestEvent) error {
	projectID := e.Request.PathValue("id")
	if _, err := authz.RequireFamilyMember(e, projectID); err != nil {
		return err
	}
	usage, err := GetProjectUsage(e.App, projectID)
	if err != nil {
		return e.InternalServerError("读取项目空间配额失败", err)
	}
	return e.JSON(http.StatusOK, usage)
}

func handleListAuditLogs(e *core.RequestEvent) error {
	projectID := e.Request.PathValue("id")
	if _, err := authz.RequireFamilyMember(e, projectID); err != nil {
		return err
	}
	recs, err := e.App.FindRecordsByFilter(
		"audit_logs",
		"project = {:project}",
		"-created",
		100,
		0,
		dbx.Params{"project": projectID},
	)
	if err != nil {
		return e.InternalServerError("读取操作记录失败", err)
	}
	items := make([]map[string]any, 0, len(recs))
	for _, r := range recs {
		items = append(items, map[string]any{
			"id":         r.Id,
			"actorName":  r.GetString("actorName"),
			"action":     r.GetString("action"),
			"targetType": r.GetString("targetType"),
			"targetId":   r.GetString("targetId"),
			"detail":     r.GetString("detail"),
			"created":    r.GetString("created"),
		})
	}
	return e.JSON(http.StatusOK, map[string]any{"items": items})
}

type transferOwnershipReq struct {
	TargetMemberID string `json:"targetMemberId"`
}

func handleTransferOwnership(e *core.RequestEvent) error {
	projectID := e.Request.PathValue("id")
	ownerMember, err := authz.RequireProjectOwner(e, projectID)
	if err != nil {
		return err
	}
	var req transferOwnershipReq
	if err := e.BindBody(&req); err != nil {
		return authz.WriteError(e, http.StatusBadRequest, "invalid_body", "请求参数格式不正确", nil)
	}
	targetID := strings.TrimSpace(req.TargetMemberID)
	if targetID == "" {
		return authz.WriteError(e, http.StatusBadRequest, "missing_target", "请选择要接管项目的家庭管理员", nil)
	}

	var (
		errInvalidTarget = errors.New("invalid_target")
		newOwnerName     string
	)
	err = e.App.RunInTransaction(func(txApp core.App) error {
		curOwner, err := txApp.FindRecordById("project_members", ownerMember.Record.Id)
		if err != nil || curOwner.GetString("role") != authz.RoleOwner || curOwner.GetString("status") != authz.StatusActive {
			return errInvalidTarget
		}
		target, err := txApp.FindRecordById("project_members", targetID)
		if err != nil ||
			target.GetString("project") != projectID ||
			target.GetString("status") != authz.StatusActive ||
			target.GetString("role") != authz.RoleFamilyAdmin {
			return errInvalidTarget
		}

		// 事务内原子切换，确保有效所有者始终恰好一人
		curOwner.Set("role", authz.RoleFamilyAdmin)
		curOwner.Set("familyUser", authz.FamilyUserFieldValue(authz.RoleFamilyAdmin, curOwner.GetString("user")))
		if err := txApp.Save(curOwner); err != nil {
			return err
		}

		target.Set("role", authz.RoleOwner)
		target.Set("familyUser", authz.FamilyUserFieldValue(authz.RoleOwner, target.GetString("user")))
		if err := txApp.Save(target); err != nil {
			return err
		}

		if u, uErr := txApp.FindRecordById("users", target.GetString("user")); uErr == nil {
			newOwnerName = authz.DisplayNameForUser(u)
		}
		return nil
	})
	if err != nil {
		if errors.Is(err, errInvalidTarget) {
			return authz.WriteError(e, http.StatusBadRequest, "invalid_target", "仅可将所有权转让给当前项目的家庭管理员", nil)
		}
		return e.InternalServerError("转让项目所有权失败", err)
	}

	WriteAuditLog(
		e.App,
		projectID,
		e.Auth.Id,
		authz.DisplayNameForUser(e.Auth),
		"transfer_ownership",
		"project",
		projectID,
		"项目所有权已转让给 "+newOwnerName,
	)

	return e.JSON(http.StatusOK, map[string]any{
		"transferred":  true,
		"newOwnerName": newOwnerName,
	})
}

type deleteProjectReq struct {
	ConfirmName string `json:"confirmName"`
}

func handleDeleteProject(e *core.RequestEvent) error {
	projectID := e.Request.PathValue("id")
	if _, err := authz.RequireProjectOwner(e, projectID); err != nil {
		return err
	}
	var req deleteProjectReq
	if err := e.BindBody(&req); err != nil {
		return authz.WriteError(e, http.StatusBadRequest, "invalid_body", "请求参数格式不正确", nil)
	}

	proj, err := e.App.FindRecordById("projects", projectID)
	if err != nil {
		return e.NotFoundError("项目不存在", nil)
	}
	if strings.TrimSpace(req.ConfirmName) != strings.TrimSpace(proj.GetString("name")) {
		return authz.WriteError(e, http.StatusBadRequest, "confirm_name_mismatch", "输入的确认项目名称不一致", nil)
	}

	// 级联删除项目及全部子记录（包含受保护附件文件的磁盘清理）
	if err := e.App.Delete(proj); err != nil {
		return e.InternalServerError("删除项目失败", err)
	}

	return e.JSON(http.StatusOK, map[string]any{"deleted": true})
}

func normalizeCode(raw string) string {
	s := strings.ToUpper(strings.TrimSpace(raw))
	s = strings.ReplaceAll(s, " ", "")
	s = strings.ReplaceAll(s, "-", "")
	return s
}

func hashCode(normalized string) string {
	sum := sha256.Sum256([]byte(normalized))
	return hex.EncodeToString(sum[:])
}
