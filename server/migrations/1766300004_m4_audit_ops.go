package migrations

import (
	"github.com/pocketbase/pocketbase/core"
	m "github.com/pocketbase/pocketbase/migrations"
)

func init() {
	m.Register(func(app core.App) error {
		projectsCol, err := app.FindCollectionByNameOrId("projects")
		if err != nil {
			return err
		}
		usersCol, err := app.FindCollectionByNameOrId("users")
		if err != nil {
			return err
		}

		// 1. 允许业务历史记录在账号注销后保留（保留 authorName 文本快照），放宽指向 users 的外键必填约束
		relaxUserRef := func(colName string, fieldNames ...string) error {
			col, err := app.FindCollectionByNameOrId(colName)
			if err != nil {
				return nil
			}
			changed := false
			for _, fn := range fieldNames {
				if rf, ok := col.Fields.GetByName(fn).(*core.RelationField); ok && rf.Required {
					rf.Required = false
					changed = true
				}
			}
			if changed {
				return app.Save(col)
			}
			return nil
		}
		for colName, fields := range map[string][]string{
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
		} {
			if err := relaxUserRef(colName, fields...); err != nil {
				return err
			}
		}

		// 2. 操作审计日志：仅服务端写入，客户端禁止通过原生集合直接读取或篡改。
		auditCol, err := app.FindCollectionByNameOrId("audit_logs")
		if err != nil {
			auditCol = core.NewBaseCollection("audit_logs")
		}
		auditCol.ListRule = nil
		auditCol.ViewRule = nil
		auditCol.CreateRule = nil
		auditCol.UpdateRule = nil
		auditCol.DeleteRule = nil

		addFieldIfMissing := func(f core.Field) {
			if auditCol.Fields.GetByName(f.GetName()) == nil {
				auditCol.Fields.Add(f)
			}
		}
		addFieldIfMissing(&core.RelationField{
			Name:          "project",
			CollectionId:  projectsCol.Id,
			MaxSelect:     1,
			CascadeDelete: true,
		})
		addFieldIfMissing(&core.RelationField{
			Name:         "actor",
			CollectionId: usersCol.Id,
			MaxSelect:    1,
		})
		addFieldIfMissing(&core.TextField{Name: "actorName", Max: 120})
		addFieldIfMissing(&core.TextField{Name: "action", Required: true, Max: 80})
		addFieldIfMissing(&core.TextField{Name: "targetType", Max: 60})
		addFieldIfMissing(&core.TextField{Name: "targetId", Max: 60})
		addFieldIfMissing(&core.TextField{Name: "detail", Max: 500})
		addFieldIfMissing(&core.AutodateField{Name: "created", OnCreate: true})
		auditCol.AddIndex("idx_audit_logs_project_created", false, "project, created", "")
		return app.Save(auditCol)
	}, func(app core.App) error {
		if col, err := app.FindCollectionByNameOrId("audit_logs"); err == nil && col != nil {
			_ = app.Delete(col)
		}
		return nil
	})
}
