package migrations

import (
	"github.com/pocketbase/pocketbase/core"
	m "github.com/pocketbase/pocketbase/migrations"
	"github.com/pocketbase/pocketbase/tools/types"
)

func init() {
	m.Register(func(app core.App) error {
		users, err := app.FindCollectionByNameOrId("users")
		if err != nil {
			return err
		}

		// 禁止用户目录全量公开，仅允许本人查看/更新自己的账号记录。
		users.ListRule = types.Pointer("id = @request.auth.id")
		users.ViewRule = types.Pointer("id = @request.auth.id")
		users.CreateRule = types.Pointer("")
		users.UpdateRule = types.Pointer("id = @request.auth.id")
		users.DeleteRule = nil
		if err := app.Save(users); err != nil {
			return err
		}

		// 1. projects
		projects, err := findOrNewBaseCollection(app, "projects")
		if err != nil {
			return err
		}
		projects.Fields.Add(
			&core.TextField{
				Name:     "name",
				Required: true,
				Max:      120,
			},
			&core.TextField{
				Name:     "currency",
				Required: true,
				Max:      12,
			},
			&core.TextField{
				Name:     "timezone",
				Required: true,
				Max:      64,
			},
			&core.NumberField{
				Name:    "budgetCapCents",
				OnlyInt: true,
				Min:     types.Pointer(0.0),
			},
			&core.SelectField{
				Name:      "status",
				Required:  true,
				MaxSelect: 1,
				Values:    []string{"active", "archived"},
			},
			&core.RelationField{
				Name:         "createdBy",
				CollectionId: users.Id,
				Required:     true,
				MaxSelect:    1,
			},
			&core.AutodateField{
				Name:     "created",
				OnCreate: true,
			},
			&core.AutodateField{
				Name:     "updated",
				OnCreate: true,
				OnUpdate: true,
			},
		)
		// 先保存 projects 以便 project_members 引用其 ID，随后再配置反向关联规则。
		projects.ListRule = nil
		projects.ViewRule = nil
		projects.CreateRule = nil
		projects.UpdateRule = nil
		projects.DeleteRule = nil
		if err := app.Save(projects); err != nil {
			return err
		}

		// 2. project_members
		members, err := findOrNewBaseCollection(app, "project_members")
		if err != nil {
			return err
		}
		members.Fields.Add(
			&core.RelationField{
				Name:          "project",
				CollectionId:  projects.Id,
				Required:      true,
				CascadeDelete: true,
				MaxSelect:     1,
			},
			&core.RelationField{
				Name:          "user",
				CollectionId:  users.Id,
				Required:      true,
				CascadeDelete: true,
				MaxSelect:     1,
			},
			&core.SelectField{
				Name:      "role",
				Required:  true,
				MaxSelect: 1,
				Values:    []string{"owner", "family_admin", "collaborator", "guest"},
			},
			&core.SelectField{
				Name:      "status",
				Required:  true,
				MaxSelect: 1,
				Values:    []string{"active", "removed"},
			},
			&core.AutodateField{
				Name:     "created",
				OnCreate: true,
			},
			&core.AutodateField{
				Name:     "updated",
				OnCreate: true,
				OnUpdate: true,
			},
		)
		members.AddIndex("idx_project_members_project_user", true, "project, user", "")
		members.AddIndex("idx_project_members_single_owner", true, "project", "role = 'owner' AND status = 'active'")
		members.AddIndex("idx_project_members_user", false, "user", "")
		members.ListRule = types.Pointer(`@request.auth.id != "" && project.project_members_via_project.user ?= @request.auth.id`)
		members.ViewRule = types.Pointer(`@request.auth.id != "" && project.project_members_via_project.user ?= @request.auth.id`)
		members.CreateRule = nil
		members.UpdateRule = nil
		members.DeleteRule = nil
		if err := app.Save(members); err != nil {
			return err
		}

		// 更新 projects 的反向关联读取规则。
		projects.ListRule = types.Pointer(`@request.auth.id != "" && project_members_via_project.user ?= @request.auth.id`)
		projects.ViewRule = types.Pointer(`@request.auth.id != "" && project_members_via_project.user ?= @request.auth.id`)
		if err := app.Save(projects); err != nil {
			return err
		}

		// 3. invitations（全部经 Go 专用路由读写，禁止直接集合访问）
		invitations, err := findOrNewBaseCollection(app, "invitations")
		if err != nil {
			return err
		}
		invitations.Fields.Add(
			&core.RelationField{
				Name:          "project",
				CollectionId:  projects.Id,
				Required:      true,
				CascadeDelete: true,
				MaxSelect:     1,
			},
			&core.SelectField{
				Name:      "role",
				Required:  true,
				MaxSelect: 1,
				Values:    []string{"family_admin", "collaborator", "guest"},
			},
			&core.RelationField{
				Name:         "createdBy",
				CollectionId: users.Id,
				Required:     true,
				MaxSelect:    1,
			},
			&core.TextField{
				Name:     "tokenHash",
				Required: true,
				Hidden:   true,
				Max:      128,
			},
			&core.TextField{
				Name: "codeHint",
				Max:  16,
			},
			&core.DateField{
				Name:     "expiresAt",
				Required: true,
			},
			&core.RelationField{
				Name:         "usedBy",
				CollectionId: users.Id,
				MaxSelect:    1,
			},
			&core.DateField{
				Name: "usedAt",
			},
			&core.DateField{
				Name: "revokedAt",
			},
			&core.AutodateField{
				Name:     "created",
				OnCreate: true,
			},
			&core.AutodateField{
				Name:     "updated",
				OnCreate: true,
				OnUpdate: true,
			},
		)
		invitations.AddIndex("idx_invitations_token_hash", true, "tokenHash", "")
		invitations.AddIndex("idx_invitations_project_created", false, "project, created", "")
		invitations.ListRule = nil
		invitations.ViewRule = nil
		invitations.CreateRule = nil
		invitations.UpdateRule = nil
		invitations.DeleteRule = nil
		if err := app.Save(invitations); err != nil {
			return err
		}

		// 4. records
		records, err := findOrNewBaseCollection(app, "records")
		if err != nil {
			return err
		}
		records.Fields.Add(
			&core.RelationField{
				Name:          "project",
				CollectionId:  projects.Id,
				Required:      true,
				CascadeDelete: true,
				MaxSelect:     1,
			},
			&core.RelationField{
				Name:         "createdBy",
				CollectionId: users.Id,
				Required:     true,
				MaxSelect:    1,
			},
			&core.TextField{
				Name: "authorName",
				Max:  120,
			},
			&core.TextField{
				Name: "content",
				Max:  10000,
			},
			&core.TextField{
				Name: "roomName",
				Max:  80,
			},
			&core.TextField{
				Name: "stageName",
				Max:  80,
			},
			&core.SelectField{
				Name:      "visibility",
				Required:  true,
				MaxSelect: 1,
				Values:    []string{"family", "shared"},
			},
			&core.NumberField{
				Name:     "revision",
				Required: true,
				OnlyInt:  true,
				Min:      types.Pointer(1.0),
			},
			&core.TextField{
				Name: "clientOpId",
				Max:  128,
			},
			&core.AutodateField{
				Name:     "created",
				OnCreate: true,
			},
			&core.AutodateField{
				Name:     "updated",
				OnCreate: true,
				OnUpdate: true,
			},
		)
		records.AddIndex("idx_records_project_created", false, "project, created", "")
		records.AddIndex("idx_records_client_op", true, "project, createdBy, clientOpId", "clientOpId != ''")
		records.ListRule = types.Pointer(`@request.auth.id != "" && project.project_members_via_project.user ?= @request.auth.id`)
		records.ViewRule = types.Pointer(`@request.auth.id != "" && project.project_members_via_project.user ?= @request.auth.id`)
		records.CreateRule = nil
		records.UpdateRule = nil
		records.DeleteRule = nil
		if err := app.Save(records); err != nil {
			return err
		}

		// 5. attachments（受保护文件，严格继承项目成员权限）
		attachments, err := findOrNewBaseCollection(app, "attachments")
		if err != nil {
			return err
		}
		attachments.Fields.Add(
			&core.RelationField{
				Name:          "project",
				CollectionId:  projects.Id,
				Required:      true,
				CascadeDelete: true,
				MaxSelect:     1,
			},
			&core.RelationField{
				Name:          "record",
				CollectionId:  records.Id,
				CascadeDelete: true,
				MaxSelect:     1,
			},
			&core.RelationField{
				Name:         "createdBy",
				CollectionId: users.Id,
				Required:     true,
				MaxSelect:    1,
			},
			&core.FileField{
				Name:      "file",
				Required:  true,
				Protected: true,
				MaxSelect: 1,
				MaxSize:   20 * 1024 * 1024,
				MimeTypes: []string{
					"image/jpeg",
					"image/png",
					"image/webp",
					"image/gif",
					"image/heic",
					"image/heif",
					"application/pdf",
				},
				Thumbs: []string{"320x320", "800x800"},
			},
			&core.TextField{
				Name: "mimeType",
				Max:  120,
			},
			&core.NumberField{
				Name:    "sizeBytes",
				OnlyInt: true,
				Min:     types.Pointer(0.0),
			},
			&core.TextField{
				Name: "originalName",
				Max:  255,
			},
			&core.TextField{
				Name: "clientOpId",
				Max:  128,
			},
			&core.AutodateField{
				Name:     "created",
				OnCreate: true,
			},
			&core.AutodateField{
				Name:     "updated",
				OnCreate: true,
				OnUpdate: true,
			},
		)
		attachments.AddIndex("idx_attachments_project_record", false, "project, record", "")
		attachments.AddIndex("idx_attachments_client_op", true, "project, createdBy, clientOpId", "clientOpId != ''")
		attachments.ListRule = types.Pointer(`@request.auth.id != "" && project.project_members_via_project.user ?= @request.auth.id && (record != "" || createdBy = @request.auth.id)`)
		attachments.ViewRule = types.Pointer(`@request.auth.id != "" && project.project_members_via_project.user ?= @request.auth.id && (record != "" || createdBy = @request.auth.id)`)
		attachments.CreateRule = nil
		attachments.UpdateRule = nil
		attachments.DeleteRule = nil
		if err := app.Save(attachments); err != nil {
			return err
		}

		return nil
	}, func(app core.App) error {
		for _, name := range []string{"attachments", "records", "invitations", "project_members", "projects"} {
			col, err := app.FindCollectionByNameOrId(name)
			if err != nil {
				continue
			}
			if err := app.Delete(col); err != nil {
				return err
			}
		}
		return nil
	})
}

func findOrNewBaseCollection(app core.App, name string) (*core.Collection, error) {
	existing, err := app.FindCollectionByNameOrId(name)
	if err == nil && existing != nil {
		return existing, nil
	}
	return core.NewBaseCollection(name), nil
}
