package authz

import (
	"database/sql"
	"errors"
	"net/http"
	"strings"

	"github.com/pocketbase/dbx"
	"github.com/pocketbase/pocketbase/core"
)

const (
	RoleOwner        = "owner"
	RoleFamilyAdmin  = "family_admin"
	RoleCollaborator = "collaborator"
	RoleGuest        = "guest"

	StatusActive = "active"
)

// Membership represents an active membership record for a user in a project.
type Membership struct {
	ID        string
	ProjectID string
	UserID    string
	Role      string
	Status    string
	Record    *core.Record
}

// GetActiveMembership looks up the user's active membership in the given project.
func GetActiveMembership(app core.App, projectID, userID string) (*Membership, error) {
	if projectID == "" || userID == "" {
		return nil, sql.ErrNoRows
	}
	rec, err := app.FindFirstRecordByFilter(
		"project_members",
		"project = {:project} && user = {:user} && status = {:status}",
		dbx.Params{
			"project": projectID,
			"user":    userID,
			"status":  StatusActive,
		},
	)
	if err != nil {
		return nil, err
	}
	return &Membership{
		ID:        rec.Id,
		ProjectID: rec.GetString("project"),
		UserID:    rec.GetString("user"),
		Role:      rec.GetString("role"),
		Status:    rec.GetString("status"),
		Record:    rec,
	}, nil
}

// IsActiveMember returns true if the user is currently an active member of projectID.
func IsActiveMember(app core.App, projectID, userID string) bool {
	m, err := GetActiveMembership(app, projectID, userID)
	return err == nil && m != nil
}

// IsFamilyMember returns true for M1 family roles (owner or family_admin).
func (m *Membership) IsFamilyMember() bool {
	if m == nil {
		return false
	}
	return m.Role == RoleOwner || m.Role == RoleFamilyAdmin
}

// IsOwner returns true if the member is the project owner.
func (m *Membership) IsOwner() bool {
	return m != nil && m.Role == RoleOwner
}

// IsCollaborator returns true if the member is an external collaborator (e.g. foreman).
func (m *Membership) IsCollaborator() bool {
	return m != nil && m.Role == RoleCollaborator
}

// IsGuest returns true if the member is a read-only guest.
func (m *Membership) IsGuest() bool {
	return m != nil && m.Role == RoleGuest
}

// CanWriteSharedRecords returns true for owner, family_admin, and collaborator.
func (m *Membership) CanWriteSharedRecords() bool {
	return m != nil && (m.Role == RoleOwner || m.Role == RoleFamilyAdmin || m.Role == RoleCollaborator)
}

// RequireFamilyMember verifies the authenticated user is an owner or family_admin of projectID.
// Collaborators and guests receive a generic 403/404 and can NEVER read family notes, items,
// quotes, contracts, changes, or transactions.
func RequireFamilyMember(e *core.RequestEvent, projectID string) (*Membership, error) {
	m, err := RequireProjectMember(e, projectID)
	if err != nil {
		return nil, err
	}
	if !m.IsFamilyMember() {
		return nil, e.ForbiddenError("无权访问家庭私密数据", nil)
	}
	return m, nil
}

// FamilyUserFieldValue returns userID if role is a family role (owner/family_admin), else "".
func FamilyUserFieldValue(role, userID string) string {
	if role == RoleOwner || role == RoleFamilyAdmin {
		return userID
	}
	return ""
}

// RequireProjectMember verifies the request has an authenticated non-superuser user
// who is an active member of projectID. Non-members receive a generic 404 to prevent
// leaking project existence.
func RequireProjectMember(e *core.RequestEvent, projectID string) (*Membership, error) {
	if e.Auth == nil || e.Auth.IsSuperuser() {
		return nil, e.UnauthorizedError("请先登录普通用户账号", nil)
	}
	m, err := GetActiveMembership(e.App, projectID, e.Auth.Id)
	if err != nil {
		if errors.Is(err, sql.ErrNoRows) {
			return nil, e.NotFoundError("项目不存在或无权访问", nil)
		}
		return nil, e.NotFoundError("项目不存在或无权访问", nil)
	}
	return m, nil
}

// RequireProjectOwner verifies the authenticated user is the owner of projectID.
func RequireProjectOwner(e *core.RequestEvent, projectID string) (*Membership, error) {
	m, err := RequireProjectMember(e, projectID)
	if err != nil {
		return nil, err
	}
	if !m.IsOwner() {
		return nil, e.ForbiddenError("仅项目所有者可执行此操作", nil)
	}
	return m, nil
}

// DisplayNameForUser returns a human-readable display name without leaking full email when name is set.
func DisplayNameForUser(user *core.Record) string {
	if user == nil {
		return "未知成员"
	}
	if name := strings.TrimSpace(user.GetString("name")); name != "" {
		return name
	}
	email := strings.TrimSpace(user.GetString("email"))
	if idx := strings.Index(email, "@"); idx > 0 {
		return email[:idx]
	}
	return "未命名成员"
}

// WriteError writes a structured JSON error payload with a clear machine code and Chinese message.
func WriteError(e *core.RequestEvent, status int, code, message string, extra map[string]any) error {
	payload := map[string]any{
		"code":    code,
		"message": message,
	}
	for k, v := range extra {
		payload[k] = v
	}
	return e.JSON(status, payload)
}

// StatusFromError maps PocketBase/std errors to clean HTTP status responses when needed.
func IsNotFound(err error) bool {
	return errors.Is(err, sql.ErrNoRows)
}

var _ = http.StatusOK
