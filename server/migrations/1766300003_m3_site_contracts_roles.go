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
		projects, err := app.FindCollectionByNameOrId("projects")
		if err != nil {
			return err
		}
		records, err := app.FindCollectionByNameOrId("records")
		if err != nil {
			return err
		}
		members, err := app.FindCollectionByNameOrId("project_members")
		if err != nil {
			return err
		}

		// 1. project_members 增加单字段 familyUser，仅 owner / family_admin 写入 userId，
		// 彻底避免 PocketBase 多行反向关联过滤的跨行误匹配，确保工长/访客绝无法访问家庭私密集合。
		if members.Fields.GetByName("familyUser") == nil {
			members.Fields.Add(&core.TextField{Name: "familyUser", Max: 64})
			members.AddIndex("idx_project_members_family_user", false, "project, familyUser", "")
			if err := app.Save(members); err != nil {
				return err
			}
		}
		// 回填存量成员的 familyUser
		if existingMembers, err := app.FindAllRecords("project_members"); err == nil {
			for _, pm := range existingMembers {
				role := pm.GetString("role")
				expected := ""
				if role == "owner" || role == "family_admin" {
					expected = pm.GetString("user")
				}
				if pm.GetString("familyUser") != expected {
					pm.Set("familyUser", expected)
					if err := app.Save(pm); err != nil {
						return err
					}
				}
			}
		}

		familyReadRule := types.Pointer(`@request.auth.id != "" && project.project_members_via_project.familyUser ?= @request.auth.id`)
		sharedOrFamilyReadRule := types.Pointer(`@request.auth.id != "" && (project.project_members_via_project.familyUser ?= @request.auth.id || (visibility = "shared" && project.project_members_via_project.user ?= @request.auth.id))`)

		// 2. 收紧家庭私密集合读取规则（工长与访客不可读）
		for _, colName := range []string{"items", "candidates", "quotes", "handoffs", "record_links", "transactions"} {
			col, err := app.FindCollectionByNameOrId(colName)
			if err != nil {
				return err
			}
			col.ListRule = familyReadRule
			col.ViewRule = familyReadRule
			if err := app.Save(col); err != nil {
				return err
			}
		}

		// 3. 扩展 records：新增 wallLabel（如「北墙」），并按 visibility 隔离工长/访客读取权限
		if records.Fields.GetByName("wallLabel") == nil {
			records.Fields.Add(&core.TextField{Name: "wallLabel", Max: 80})
		}
		records.ListRule = sharedOrFamilyReadRule
		records.ViewRule = sharedOrFamilyReadRule
		if err := app.Save(records); err != nil {
			return err
		}

		// 4. 收紧 attachments：工长/访客仅能读取明确共享记录的随附附件
		attachments, err := app.FindCollectionByNameOrId("attachments")
		if err != nil {
			return err
		}
		attRule := types.Pointer(`@request.auth.id != "" && ((project.project_members_via_project.familyUser ?= @request.auth.id && (record != "" || createdBy = @request.auth.id)) || (record != "" && record.visibility = "shared" && project.project_members_via_project.user ?= @request.auth.id))`)
		attachments.ListRule = attRule
		attachments.ViewRule = attRule
		if err := app.Save(attachments); err != nil {
			return err
		}

		// 5. contracts（装修/拆除等合同，仅家庭成员可见）
		contracts, err := findOrNewBaseCollection(app, "contracts")
		if err != nil {
			return err
		}
		contracts.Fields.Add(
			&core.RelationField{Name: "project", CollectionId: projects.Id, Required: true, CascadeDelete: true, MaxSelect: 1},
			&core.RelationField{Name: "createdBy", CollectionId: users.Id, Required: true, MaxSelect: 1},
			&core.TextField{Name: "title", Required: true, Max: 160},
			&core.TextField{Name: "vendorName", Max: 120},
			&core.TextField{Name: "category", Max: 64},
			&core.NumberField{Name: "baseAmountCents", Required: true, OnlyInt: true, Min: types.Pointer(0.0)},
			&core.NumberField{Name: "softFurnishingAllowanceCents", OnlyInt: true, Min: types.Pointer(0.0)},
			&core.TextField{Name: "installmentsJson", Max: 8000},
			&core.SelectField{Name: "status", Required: true, MaxSelect: 1, Values: []string{"active", "completed", "cancelled"}},
			&core.TextField{Name: "notes", Max: 4000},
			&core.AutodateField{Name: "created", OnCreate: true},
			&core.AutodateField{Name: "updated", OnCreate: true, OnUpdate: true},
		)
		contracts.AddIndex("idx_contracts_project", false, "project, created", "")
		contracts.ListRule = familyReadRule
		contracts.ViewRule = familyReadRule
		contracts.CreateRule = nil
		contracts.UpdateRule = nil
		contracts.DeleteRule = nil
		if err := app.Save(contracts); err != nil {
			return err
		}

		// 扩展 transactions 支持关联 contract（合同分期付款）
		transactions, err := app.FindCollectionByNameOrId("transactions")
		if err != nil {
			return err
		}
		if transactions.Fields.GetByName("contract") == nil {
			transactions.Fields.Add(&core.RelationField{Name: "contract", CollectionId: contracts.Id, MaxSelect: 1})
			transactions.AddIndex("idx_transactions_project_contract", false, "project, contract", "")
			if err := app.Save(transactions); err != nil {
				return err
			}
		}

		// 6. changes（变更单：原方案/提案/原因/价差，批准后仅计入对应合同一次；仅家庭可见）
		changes, err := findOrNewBaseCollection(app, "changes")
		if err != nil {
			return err
		}
		changes.Fields.Add(
			&core.RelationField{Name: "project", CollectionId: projects.Id, Required: true, CascadeDelete: true, MaxSelect: 1},
			&core.RelationField{Name: "contract", CollectionId: contracts.Id, Required: true, CascadeDelete: true, MaxSelect: 1},
			&core.RelationField{Name: "createdBy", CollectionId: users.Id, Required: true, MaxSelect: 1},
			&core.TextField{Name: "title", Required: true, Max: 160},
			&core.TextField{Name: "originalPlan", Max: 2000},
			&core.TextField{Name: "proposedPlan", Max: 2000},
			&core.TextField{Name: "reason", Max: 2000},
			// deltaCents 可为正数（增项）或负数（减项）
			&core.NumberField{Name: "deltaCents", OnlyInt: true},
			&core.SelectField{Name: "status", Required: true, MaxSelect: 1, Values: []string{"pending", "approved", "rejected"}},
			&core.RelationField{Name: "decidedBy", CollectionId: users.Id, MaxSelect: 1},
			&core.TextField{Name: "decidedByName", Max: 120},
			&core.DateField{Name: "decidedAt"},
			&core.RelationField{Name: "record", CollectionId: records.Id, MaxSelect: 1},
			&core.AutodateField{Name: "created", OnCreate: true},
			&core.AutodateField{Name: "updated", OnCreate: true, OnUpdate: true},
		)
		changes.AddIndex("idx_changes_project_contract", false, "project, contract", "")
		changes.ListRule = familyReadRule
		changes.ViewRule = familyReadRule
		changes.CreateRule = nil
		changes.UpdateRule = nil
		changes.DeleteRule = nil
		if err := app.Save(changes); err != nil {
			return err
		}

		// 7. stages（施工阶段模板：可增删、跳过、并行）
		stages, err := findOrNewBaseCollection(app, "stages")
		if err != nil {
			return err
		}
		stages.Fields.Add(
			&core.RelationField{Name: "project", CollectionId: projects.Id, Required: true, CascadeDelete: true, MaxSelect: 1},
			&core.TextField{Name: "name", Required: true, Max: 80},
			&core.NumberField{Name: "sortOrder", OnlyInt: true},
			&core.SelectField{Name: "status", Required: true, MaxSelect: 1, Values: []string{"pending", "in_progress", "done", "skipped"}},
			&core.SelectField{Name: "visibility", Required: true, MaxSelect: 1, Values: []string{"family", "shared"}},
			&core.TextField{Name: "notes", Max: 2000},
			&core.AutodateField{Name: "created", OnCreate: true},
			&core.AutodateField{Name: "updated", OnCreate: true, OnUpdate: true},
		)
		stages.AddIndex("idx_stages_project_order", false, "project, sortOrder", "")
		stages.ListRule = sharedOrFamilyReadRule
		stages.ViewRule = sharedOrFamilyReadRule
		stages.CreateRule = nil
		stages.UpdateRule = nil
		stages.DeleteRule = nil
		if err := app.Save(stages); err != nil {
			return err
		}

		// 8. tasks（前置待办与当前节点任务）
		tasks, err := findOrNewBaseCollection(app, "tasks")
		if err != nil {
			return err
		}
		tasks.Fields.Add(
			&core.RelationField{Name: "project", CollectionId: projects.Id, Required: true, CascadeDelete: true, MaxSelect: 1},
			&core.RelationField{Name: "createdBy", CollectionId: users.Id, Required: true, MaxSelect: 1},
			&core.TextField{Name: "title", Required: true, Max: 200},
			&core.TextField{Name: "stageName", Max: 80},
			&core.TextField{Name: "dueDate", Max: 32},
			&core.NumberField{Name: "priority", Required: true, OnlyInt: true, Min: types.Pointer(1.0), Max: types.Pointer(3.0)},
			&core.SelectField{Name: "status", Required: true, MaxSelect: 1, Values: []string{"open", "done"}},
			&core.SelectField{Name: "visibility", Required: true, MaxSelect: 1, Values: []string{"family", "shared"}},
			&core.RelationField{Name: "assignee", CollectionId: users.Id, MaxSelect: 1},
			&core.TextField{Name: "assigneeName", Max: 120},
			&core.TextField{Name: "relatedItemId", Max: 64},
			&core.TextField{Name: "notes", Max: 2000},
			&core.AutodateField{Name: "created", OnCreate: true},
			&core.AutodateField{Name: "updated", OnCreate: true, OnUpdate: true},
		)
		tasks.AddIndex("idx_tasks_project_status", false, "project, status, priority", "")
		tasks.ListRule = sharedOrFamilyReadRule
		tasks.ViewRule = sharedOrFamilyReadRule
		tasks.CreateRule = nil
		tasks.UpdateRule = nil
		tasks.DeleteRule = nil
		if err := app.Save(tasks); err != nil {
			return err
		}

		// 9. inspections（分次施工验收与复验，原记录不可被复验覆盖）
		inspections, err := findOrNewBaseCollection(app, "inspections")
		if err != nil {
			return err
		}
		inspections.Fields.Add(
			&core.RelationField{Name: "project", CollectionId: projects.Id, Required: true, CascadeDelete: true, MaxSelect: 1},
			&core.RelationField{Name: "createdBy", CollectionId: users.Id, Required: true, MaxSelect: 1},
			&core.TextField{Name: "authorName", Max: 120},
			&core.TextField{Name: "stageName", Required: true, Max: 80},
			&core.TextField{Name: "roomName", Max: 80},
			&core.TextField{Name: "wallLabel", Max: 80},
			&core.TextField{Name: "title", Required: true, Max: 200},
			&core.SelectField{Name: "result", Required: true, MaxSelect: 1, Values: []string{"pending", "pass", "fail", "na"}},
			&core.BoolField{Name: "isReinspection"},
			&core.TextField{Name: "parentInspectionId", Max: 64},
			&core.RelationField{Name: "record", CollectionId: records.Id, MaxSelect: 1},
			&core.SelectField{Name: "visibility", Required: true, MaxSelect: 1, Values: []string{"family", "shared"}},
			&core.TextField{Name: "notes", Max: 4000},
			&core.AutodateField{Name: "created", OnCreate: true},
			&core.AutodateField{Name: "updated", OnCreate: true, OnUpdate: true},
		)
		inspections.AddIndex("idx_inspections_project_stage", false, "project, stageName, created", "")
		inspections.ListRule = sharedOrFamilyReadRule
		inspections.ViewRule = sharedOrFamilyReadRule
		inspections.CreateRule = nil
		inspections.UpdateRule = nil
		inspections.DeleteRule = nil
		if err := app.Save(inspections); err != nil {
			return err
		}

		// 10. issues（整改事项：保留整改前与整改后两批照片引用，复验记录追加不覆盖旧证据）
		issues, err := findOrNewBaseCollection(app, "issues")
		if err != nil {
			return err
		}
		issues.Fields.Add(
			&core.RelationField{Name: "project", CollectionId: projects.Id, Required: true, CascadeDelete: true, MaxSelect: 1},
			&core.RelationField{Name: "createdBy", CollectionId: users.Id, Required: true, MaxSelect: 1},
			&core.RelationField{Name: "inspection", CollectionId: inspections.Id, MaxSelect: 1},
			&core.TextField{Name: "stageName", Max: 80},
			&core.TextField{Name: "roomName", Max: 80},
			&core.TextField{Name: "wallLabel", Max: 80},
			&core.TextField{Name: "title", Required: true, Max: 200},
			&core.TextField{Name: "description", Max: 4000},
			&core.RelationField{Name: "assignee", CollectionId: users.Id, MaxSelect: 1},
			&core.TextField{Name: "assigneeName", Max: 120},
			&core.TextField{Name: "dueDate", Max: 32},
			&core.SelectField{
				Name:      "status",
				Required:  true,
				MaxSelect: 1,
				Values:    []string{"open", "in_progress", "fixed_pending_verify", "verified", "accepted_with_defect"},
			},
			&core.RelationField{Name: "beforeRecord", CollectionId: records.Id, MaxSelect: 1},
			&core.RelationField{Name: "afterRecord", CollectionId: records.Id, MaxSelect: 1},
			&core.TextField{Name: "feedbackNote", Max: 4000},
			&core.TextField{Name: "reinspectionNote", Max: 4000},
			&core.TextField{Name: "historyJson", Max: 16000},
			&core.SelectField{Name: "visibility", Required: true, MaxSelect: 1, Values: []string{"family", "shared"}},
			&core.AutodateField{Name: "created", OnCreate: true},
			&core.AutodateField{Name: "updated", OnCreate: true, OnUpdate: true},
		)
		issues.AddIndex("idx_issues_project_status", false, "project, status, created", "")
		issues.ListRule = sharedOrFamilyReadRule
		issues.ViewRule = sharedOrFamilyReadRule
		issues.CreateRule = nil
		issues.UpdateRule = nil
		issues.DeleteRule = nil
		if err := app.Save(issues); err != nil {
			return err
		}

		return nil
	}, func(app core.App) error {
		for _, name := range []string{"issues", "inspections", "tasks", "stages", "changes", "contracts"} {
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
