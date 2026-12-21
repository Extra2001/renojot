package projects

import (
	"crypto/rand"
	"crypto/sha256"
	"database/sql"
	"encoding/base32"
	"encoding/hex"
	"errors"
	"net/http"
	"os"
	"strconv"
	"strings"
	"time"

	"github.com/Extra2001/renojot/server/internal/authz"
	"github.com/Extra2001/renojot/server/internal/realtime"
	"github.com/pocketbase/dbx"
	"github.com/pocketbase/pocketbase/apis"
	"github.com/pocketbase/pocketbase/core"
	"github.com/pocketbase/pocketbase/tools/router"
)

const (
	defaultCurrency = "CNY"
	defaultTimezone = "Asia/Shanghai"
)

// RegisterRoutes mounts M0/M1 health, project, membership, and invitation APIs under /api/renovation/v1.
func RegisterRoutes(se *core.ServeEvent, version string) {
	api := se.Router.Group("/api/renovation/v1")

	// 健康检查（无需认证）
	api.GET("/health", func(e *core.RequestEvent) error {
		return e.JSON(http.StatusOK, map[string]any{
			"status":  "ok",
			"service": "renojot-server",
			"version": version,
			"time":    time.Now().UTC().Format(time.RFC3339),
		})
	})

	authed := api.Group("")
	authed.Bind(apis.RequireAuth("users"))

	// 项目列表与创建
	authed.GET("/projects", handleListProjects)
	authed.POST("/projects", handleCreateProject)
	authed.GET("/projects/{id}", handleGetProject)
	authed.PATCH("/projects/{id}", handleUpdateProject)

	// 成员管理
	authed.GET("/projects/{id}/members", handleListMembers)
	authed.DELETE("/projects/{id}/members/{memberId}", handleRemoveMember)

	// 邀请管理
	authed.GET("/projects/{id}/invitations", handleListInvitations)
	authed.POST("/projects/{id}/invitations", handleCreateInvitation)
	authed.POST("/projects/{id}/invitations/{invitationId}/revoke", handleRevokeInvitation)
	authed.POST("/invitations/preview", handlePreviewInvitation)
	authed.POST("/invitations/accept", handleAcceptInvitation)
}

func handleListProjects(e *core.RequestEvent) error {
	memberships, err := e.App.FindAllRecords(
		"project_members",
		dbx.HashExp{"user": e.Auth.Id, "status": authz.StatusActive},
	)
	if err != nil {
		return e.InternalServerError("读取项目列表失败", err)
	}

	items := make([]map[string]any, 0, len(memberships))
	for _, m := range memberships {
		proj, err := e.App.FindRecordById("projects", m.GetString("project"))
		if err != nil {
			continue
		}
		items = append(items, serializeProject(proj, m.GetString("role"), m.Id))
	}
	return e.JSON(http.StatusOK, map[string]any{
		"items": items,
	})
}

type createProjectReq struct {
	Name     string `json:"name"`
	Currency string `json:"currency"`
	Timezone string `json:"timezone"`
}

func handleCreateProject(e *core.RequestEvent) error {
	var req createProjectReq
	if err := e.BindBody(&req); err != nil {
		return authz.WriteError(e, http.StatusBadRequest, "invalid_body", "请求参数格式不正确", nil)
	}

	name := strings.TrimSpace(req.Name)
	if name == "" || len([]rune(name)) > 120 {
		return authz.WriteError(e, http.StatusBadRequest, "invalid_name", "请填写 1 至 120 字的项目名称", nil)
	}
	currency := strings.TrimSpace(req.Currency)
	if currency == "" {
		currency = defaultCurrency
	}
	timezone := strings.TrimSpace(req.Timezone)
	if timezone == "" {
		timezone = defaultTimezone
	}

	var createdProj *core.Record
	var createdMember *core.Record

	err := e.App.RunInTransaction(func(txApp core.App) error {
		projCol, err := txApp.FindCollectionByNameOrId("projects")
		if err != nil {
			return err
		}
		memberCol, err := txApp.FindCollectionByNameOrId("project_members")
		if err != nil {
			return err
		}

		proj := core.NewRecord(projCol)
		proj.Set("name", name)
		proj.Set("currency", currency)
		proj.Set("timezone", timezone)
		proj.Set("budgetCapCents", 0)
		proj.Set("status", "active")
		proj.Set("createdBy", e.Auth.Id)
		if err := txApp.Save(proj); err != nil {
			return err
		}

		member := core.NewRecord(memberCol)
		member.Set("project", proj.Id)
		member.Set("user", e.Auth.Id)
		member.Set("role", authz.RoleOwner)
		member.Set("status", authz.StatusActive)
		member.Set("familyUser", authz.FamilyUserFieldValue(authz.RoleOwner, e.Auth.Id))
		if err := txApp.Save(member); err != nil {
			return err
		}

		createdProj = proj
		createdMember = member
		return nil
	})
	if err != nil {
		return e.InternalServerError("创建项目失败", err)
	}

	return e.JSON(http.StatusCreated, serializeProject(createdProj, createdMember.GetString("role"), createdMember.Id))
}

func handleGetProject(e *core.RequestEvent) error {
	projectID := e.Request.PathValue("id")
	m, err := authz.RequireProjectMember(e, projectID)
	if err != nil {
		return err
	}
	proj, err := e.App.FindRecordById("projects", projectID)
	if err != nil {
		return e.NotFoundError("项目不存在或无权访问", nil)
	}
	return e.JSON(http.StatusOK, serializeProject(proj, m.Role, m.ID))
}

type updateProjectReq struct {
	Name string `json:"name"`
}

func handleUpdateProject(e *core.RequestEvent) error {
	projectID := e.Request.PathValue("id")
	m, err := authz.RequireProjectOwner(e, projectID)
	if err != nil {
		return err
	}

	var req updateProjectReq
	if err := e.BindBody(&req); err != nil {
		return authz.WriteError(e, http.StatusBadRequest, "invalid_body", "请求参数格式不正确", nil)
	}
	name := strings.TrimSpace(req.Name)
	if name == "" || len([]rune(name)) > 120 {
		return authz.WriteError(e, http.StatusBadRequest, "invalid_name", "请填写 1 至 120 字的项目名称", nil)
	}

	proj, err := e.App.FindRecordById("projects", projectID)
	if err != nil {
		return e.NotFoundError("项目不存在或无权访问", nil)
	}
	proj.Set("name", name)
	if err := e.App.Save(proj); err != nil {
		return e.InternalServerError("更新项目失败", err)
	}
	return e.JSON(http.StatusOK, serializeProject(proj, m.Role, m.ID))
}

func handleListMembers(e *core.RequestEvent) error {
	projectID := e.Request.PathValue("id")
	if _, err := authz.RequireProjectMember(e, projectID); err != nil {
		return err
	}

	members, err := e.App.FindAllRecords(
		"project_members",
		dbx.HashExp{"project": projectID, "status": authz.StatusActive},
	)
	if err != nil {
		return e.InternalServerError("读取成员列表失败", err)
	}

	items := make([]map[string]any, 0, len(members))
	for _, m := range members {
		userRec, _ := e.App.FindRecordById("users", m.GetString("user"))
		items = append(items, map[string]any{
			"id":        m.Id,
			"projectId": m.GetString("project"),
			"userId":    m.GetString("user"),
			"name":      authz.DisplayNameForUser(userRec),
			"role":      m.GetString("role"),
			"status":    m.GetString("status"),
			"isSelf":    m.GetString("user") == e.Auth.Id,
			"joinedAt":  m.GetString("created"),
		})
	}
	return e.JSON(http.StatusOK, map[string]any{
		"items": items,
	})
}

func handleRemoveMember(e *core.RequestEvent) error {
	projectID := e.Request.PathValue("id")
	memberID := e.Request.PathValue("memberId")

	actor, err := authz.RequireFamilyMember(e, projectID)
	if err != nil {
		return err
	}

	target, err := e.App.FindRecordById("project_members", memberID)
	if err != nil || target.GetString("project") != projectID {
		return e.NotFoundError("成员不存在", nil)
	}
	targetRole := target.GetString("role")
	if targetRole == authz.RoleOwner {
		return authz.WriteError(e, http.StatusBadRequest, "cannot_remove_owner", "不能移除项目所有者", nil)
	}
	// 家庭管理员仅可管理外部协作者与访客，不可移除所有者或其他家庭管理员
	if !actor.IsOwner() && targetRole == authz.RoleFamilyAdmin {
		return e.ForbiddenError("仅项目所有者可移除家庭管理员", nil)
	}

	removedUserID := target.GetString("user")
	if err := e.App.Delete(target); err != nil {
		return e.InternalServerError("移除成员失败", err)
	}

	// 立即清理该成员在此项目的实时订阅，后续任何 SSE/文件链接均立即失效。
	realtime.RevokeUserSubscriptions(e.App, removedUserID, projectID)

	return e.JSON(http.StatusOK, map[string]any{
		"removedMemberId": memberID,
		"removedUserId":   removedUserID,
	})
}

type createInvitationReq struct {
	Role     string `json:"role"`
	TTLHours int    `json:"ttlHours"`
}

func handleCreateInvitation(e *core.RequestEvent) error {
	projectID := e.Request.PathValue("id")
	actor, err := authz.RequireFamilyMember(e, projectID)
	if err != nil {
		return err
	}

	var req createInvitationReq
	if err := e.BindBody(&req); err != nil {
		return authz.WriteError(e, http.StatusBadRequest, "invalid_body", "请求参数格式不正确", nil)
	}

	role := strings.TrimSpace(req.Role)
	if role == "" {
		role = authz.RoleFamilyAdmin
	}
	switch role {
	case authz.RoleFamilyAdmin:
		if !actor.IsOwner() {
			return e.ForbiddenError("仅项目所有者可邀请家庭管理员", nil)
		}
	case authz.RoleCollaborator, authz.RoleGuest:
		// 所有者与家庭管理员均可邀请外部协作者（工长）和访客
	default:
		return authz.WriteError(e, http.StatusBadRequest, "role_not_supported", "不支持的成员角色", nil)
	}

	ttlHours := req.TTLHours
	if ttlHours <= 0 {
		ttlHours = defaultInviteTTLHours()
	}
	if ttlHours > 168 {
		ttlHours = 168
	}

	code, err := generateInviteCode()
	if err != nil {
		return e.InternalServerError("生成邀请码失败", err)
	}
	normalized := normalizeInviteCode(code)
	tokenHash := hashInviteCode(normalized)
	expiresAt := time.Now().UTC().Add(time.Duration(ttlHours) * time.Hour)

	invCol, err := e.App.FindCollectionByNameOrId("invitations")
	if err != nil {
		return e.InternalServerError("初始化邀请集合失败", err)
	}

	inv := core.NewRecord(invCol)
	inv.Set("project", projectID)
	inv.Set("role", role)
	inv.Set("createdBy", e.Auth.Id)
	inv.Set("tokenHash", tokenHash)
	if len(normalized) >= 4 {
		inv.Set("codeHint", normalized[len(normalized)-4:])
	}
	inv.Set("expiresAt", expiresAt)
	if err := e.App.Save(inv); err != nil {
		return e.InternalServerError("创建邀请失败", err)
	}

	res := serializeInvitation(inv)
	res["code"] = code // 仅创建时返回一次明文邀请码
	return e.JSON(http.StatusCreated, res)
}

func handleListInvitations(e *core.RequestEvent) error {
	projectID := e.Request.PathValue("id")
	if _, err := authz.RequireFamilyMember(e, projectID); err != nil {
		return err
	}

	invs, err := e.App.FindRecordsByFilter(
		"invitations",
		"project = {:project}",
		"-created",
		50,
		0,
		dbx.Params{"project": projectID},
	)
	if err != nil {
		return e.InternalServerError("读取邀请列表失败", err)
	}

	items := make([]map[string]any, 0, len(invs))
	for _, inv := range invs {
		items = append(items, serializeInvitation(inv))
	}
	return e.JSON(http.StatusOK, map[string]any{
		"items": items,
	})
}

func handleRevokeInvitation(e *core.RequestEvent) error {
	projectID := e.Request.PathValue("id")
	invID := e.Request.PathValue("invitationId")
	actor, err := authz.RequireFamilyMember(e, projectID)
	if err != nil {
		return err
	}

	inv, err := e.App.FindRecordById("invitations", invID)
	if err != nil || inv.GetString("project") != projectID {
		return e.NotFoundError("邀请不存在", nil)
	}
	if !actor.IsOwner() && inv.GetString("role") == authz.RoleFamilyAdmin {
		return e.ForbiddenError("仅项目所有者可撤销家庭管理员邀请", nil)
	}
	if !inv.GetDateTime("usedAt").IsZero() {
		return authz.WriteError(e, http.StatusConflict, "invitation_used", "该邀请已被使用，无法撤销", nil)
	}
	if inv.GetDateTime("revokedAt").IsZero() {
		inv.Set("revokedAt", time.Now().UTC())
		if err := e.App.Save(inv); err != nil {
			return e.InternalServerError("撤销邀请失败", err)
		}
	}
	return e.JSON(http.StatusOK, serializeInvitation(inv))
}

type inviteCodeReq struct {
	Code string `json:"code"`
}

func handlePreviewInvitation(e *core.RequestEvent) error {
	var req inviteCodeReq
	if err := e.BindBody(&req); err != nil {
		return authz.WriteError(e, http.StatusBadRequest, "invalid_body", "请输入邀请码", nil)
	}
	normalized := normalizeInviteCode(req.Code)
	if len(normalized) < 8 {
		return authz.WriteError(e, http.StatusNotFound, "invitation_invalid", "邀请码无效、已过期或已撤销", nil)
	}

	inv, err := e.App.FindFirstRecordByFilter(
		"invitations",
		"tokenHash = {:hash}",
		dbx.Params{"hash": hashInviteCode(normalized)},
	)
	if err != nil || !isInvitationActive(inv, time.Now().UTC()) {
		// 统一错误，不泄漏项目存在性或其它家庭信息
		return authz.WriteError(e, http.StatusNotFound, "invitation_invalid", "邀请码无效、已过期或已撤销", nil)
	}

	proj, err := e.App.FindRecordById("projects", inv.GetString("project"))
	if err != nil {
		return authz.WriteError(e, http.StatusNotFound, "invitation_invalid", "邀请码无效、已过期或已撤销", nil)
	}
	inviter, _ := e.App.FindRecordById("users", inv.GetString("createdBy"))
	alreadyMember := authz.IsActiveMember(e.App, proj.Id, e.Auth.Id)

	return e.JSON(http.StatusOK, map[string]any{
		"projectId":     proj.Id,
		"projectName":   proj.GetString("name"),
		"role":          inv.GetString("role"),
		"inviterName":   authz.DisplayNameForUser(inviter),
		"expiresAt":     inv.GetDateTime("expiresAt").Time().UTC().Format(time.RFC3339),
		"alreadyMember": alreadyMember,
	})
}

func handleAcceptInvitation(e *core.RequestEvent) error {
	var req inviteCodeReq
	if err := e.BindBody(&req); err != nil {
		return authz.WriteError(e, http.StatusBadRequest, "invalid_body", "请输入邀请码", nil)
	}
	normalized := normalizeInviteCode(req.Code)
	if len(normalized) < 8 {
		return authz.WriteError(e, http.StatusNotFound, "invitation_invalid", "邀请码无效、已过期或已撤销", nil)
	}
	tokenHash := hashInviteCode(normalized)

	var (
		errInvalid       = errors.New("invitation_invalid")
		errAlreadyMember = errors.New("already_member")
		joinedProj       *core.Record
		joinedMember     *core.Record
	)

	err := e.App.RunInTransaction(func(txApp core.App) error {
		inv, err := txApp.FindFirstRecordByFilter(
			"invitations",
			"tokenHash = {:hash}",
			dbx.Params{"hash": tokenHash},
		)
		if err != nil {
			return errInvalid
		}
		now := time.Now().UTC()
		if !isInvitationActive(inv, now) {
			return errInvalid
		}

		projectID := inv.GetString("project")
		role := inv.GetString("role")
		if role != authz.RoleFamilyAdmin && role != authz.RoleCollaborator && role != authz.RoleGuest {
			return errInvalid
		}

		// 已是项目成员时禁止借重复接受提升或修改权限，也不消耗邀请码。
		if authz.IsActiveMember(txApp, projectID, e.Auth.Id) {
			return errAlreadyMember
		}

		// 原子条件更新确保并发接受同一邀请时严格仅一人成功。
		nowPB := now.Format("2006-01-02 15:04:05.000Z")
		res, err := txApp.DB().NewQuery(
			`UPDATE invitations
			 SET usedBy = {:userId}, usedAt = {:now}, updated = {:now}
			 WHERE id = {:id}
			   AND (usedAt = '' OR usedAt IS NULL)
			   AND (revokedAt = '' OR revokedAt IS NULL)
			   AND expiresAt > {:now}`,
		).Bind(dbx.Params{
			"userId": e.Auth.Id,
			"now":    nowPB,
			"id":     inv.Id,
		}).Execute()
		if err != nil {
			return err
		}
		affected, err := res.RowsAffected()
		if err != nil || affected != 1 {
			return errInvalid
		}

		memberCol, err := txApp.FindCollectionByNameOrId("project_members")
		if err != nil {
			return err
		}
		member := core.NewRecord(memberCol)
		member.Set("project", projectID)
		member.Set("user", e.Auth.Id)
		member.Set("role", role)
		member.Set("status", authz.StatusActive)
		member.Set("familyUser", authz.FamilyUserFieldValue(role, e.Auth.Id))
		if err := txApp.Save(member); err != nil {
			return err
		}

		proj, err := txApp.FindRecordById("projects", projectID)
		if err != nil {
			return err
		}
		joinedProj = proj
		joinedMember = member
		return nil
	})
	if err != nil {
		if errors.Is(err, errAlreadyMember) {
			return authz.WriteError(e, http.StatusConflict, "already_member", "你已经是该项目成员，无需重复加入", nil)
		}
		if errors.Is(err, errInvalid) || errors.Is(err, sql.ErrNoRows) {
			return authz.WriteError(e, http.StatusNotFound, "invitation_invalid", "邀请码无效、已使用、已过期或已撤销", nil)
		}
		return e.InternalServerError("接受邀请失败", err)
	}

	return e.JSON(http.StatusOK, serializeProject(joinedProj, joinedMember.GetString("role"), joinedMember.Id))
}

func serializeProject(proj *core.Record, role string, membershipID string) map[string]any {
	return map[string]any{
		"id":           proj.Id,
		"name":         proj.GetString("name"),
		"currency":     proj.GetString("currency"),
		"timezone":     proj.GetString("timezone"),
		"status":       proj.GetString("status"),
		"role":         role,
		"membershipId": membershipID,
		"created":      proj.GetString("created"),
		"updated":      proj.GetString("updated"),
	}
}

func serializeInvitation(inv *core.Record) map[string]any {
	now := time.Now().UTC()
	status := "active"
	if !inv.GetDateTime("revokedAt").IsZero() {
		status = "revoked"
	} else if !inv.GetDateTime("usedAt").IsZero() {
		status = "used"
	} else if inv.GetDateTime("expiresAt").Time().UTC().Before(now) {
		status = "expired"
	}
	return map[string]any{
		"id":        inv.Id,
		"projectId": inv.GetString("project"),
		"role":      inv.GetString("role"),
		"codeHint":  inv.GetString("codeHint"),
		"status":    status,
		"expiresAt": inv.GetDateTime("expiresAt").Time().UTC().Format(time.RFC3339),
		"usedAt":    formatOptionalTime(inv.GetDateTime("usedAt").Time()),
		"revokedAt": formatOptionalTime(inv.GetDateTime("revokedAt").Time()),
		"created":   inv.GetString("created"),
	}
}

func formatOptionalTime(t time.Time) string {
	if t.IsZero() {
		return ""
	}
	return t.UTC().Format(time.RFC3339)
}

func isInvitationActive(inv *core.Record, now time.Time) bool {
	if inv == nil {
		return false
	}
	if !inv.GetDateTime("usedAt").IsZero() {
		return false
	}
	if !inv.GetDateTime("revokedAt").IsZero() {
		return false
	}
	exp := inv.GetDateTime("expiresAt").Time().UTC()
	return !exp.IsZero() && exp.After(now)
}

func generateInviteCode() (string, error) {
	buf := make([]byte, 10)
	if _, err := rand.Read(buf); err != nil {
		return "", err
	}
	raw := base32.StdEncoding.WithPadding(base32.NoPadding).EncodeToString(buf)
	// 格式：XXXX-XXXX-XXXX-XXXX，便于复制粘贴和人工核对
	if len(raw) == 16 {
		return raw[0:4] + "-" + raw[4:8] + "-" + raw[8:12] + "-" + raw[12:16], nil
	}
	return raw, nil
}

func normalizeInviteCode(code string) string {
	cleaned := strings.ToUpper(strings.TrimSpace(code))
	cleaned = strings.ReplaceAll(cleaned, "-", "")
	cleaned = strings.ReplaceAll(cleaned, " ", "")
	return cleaned
}

func hashInviteCode(normalized string) string {
	sum := sha256.Sum256([]byte(normalized))
	return hex.EncodeToString(sum[:])
}

func defaultInviteTTLHours() int {
	if raw := strings.TrimSpace(os.Getenv("RENOJOT_INVITE_TTL_HOURS")); raw != "" {
		if v, err := strconv.Atoi(raw); err == nil && v > 0 && v <= 168 {
			return v
		}
	}
	return 24
}

var _ = (*router.Router[*core.RequestEvent])(nil)
