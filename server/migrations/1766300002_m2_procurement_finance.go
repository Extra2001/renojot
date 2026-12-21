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

		// 扩展 projects：显式标记是否已设定预算上限（区分 null 未知 与 0）
		if projects.Fields.GetByName("budgetCapSet") == nil {
			projects.Fields.Add(&core.BoolField{Name: "budgetCapSet"})
			if err := app.Save(projects); err != nil {
				return err
			}
		}

		memberReadRule := types.Pointer(`@request.auth.id != "" && project.project_members_via_project.user ?= @request.auth.id`)

		// 1. items（采购需求）
		items, err := findOrNewBaseCollection(app, "items")
		if err != nil {
			return err
		}
		items.Fields.Add(
			&core.RelationField{Name: "project", CollectionId: projects.Id, Required: true, CascadeDelete: true, MaxSelect: 1},
			&core.RelationField{Name: "createdBy", CollectionId: users.Id, Required: true, MaxSelect: 1},
			&core.TextField{Name: "name", Required: true, Max: 160},
			&core.TextField{Name: "category", Max: 64},
			&core.TextField{Name: "roomName", Max: 80},
			&core.SelectField{
				Name:      "source",
				Required:  true,
				MaxSelect: 1,
				Values:    []string{"self_buy", "package", "custom", "existing", "gift"},
			},
			&core.SelectField{
				Name:      "progress",
				Required:  true,
				MaxSelect: 1,
				Values:    []string{"researching", "comparing", "decided", "ordered", "delivered", "installed", "accepted"},
			},
			&core.SelectField{
				Name:      "planStatus",
				Required:  true,
				MaxSelect: 1,
				Values:    []string{"active", "paused", "reserved", "cancelled"},
			},
			&core.BoolField{Name: "excludeFromPlan"},
			&core.NumberField{Name: "quantity", Required: true, OnlyInt: true, Min: types.Pointer(1.0)},
			// 金额分使用规范整数字符串存储，"" 表示 null（未知），"0" 表示确认免费
			&core.TextField{Name: "budgetCentsStr", Max: 32},
			&core.TextField{Name: "confirmedTotalCentsStr", Max: 32},
			&core.TextField{Name: "selectedCandidateId", Max: 64},
			&core.TextField{Name: "selectionReason", Max: 2000},
			&core.TextField{Name: "notes", Max: 5000},
			&core.TextField{Name: "sourceRowId", Max: 128},
			&core.NumberField{Name: "revision", Required: true, OnlyInt: true, Min: types.Pointer(1.0)},
			&core.AutodateField{Name: "created", OnCreate: true},
			&core.AutodateField{Name: "updated", OnCreate: true, OnUpdate: true},
		)
		items.AddIndex("idx_items_project_created", false, "project, created", "")
		items.AddIndex("idx_items_project_source_row", true, "project, sourceRowId", "sourceRowId != ''")
		items.ListRule = memberReadRule
		items.ViewRule = memberReadRule
		items.CreateRule = nil
		items.UpdateRule = nil
		items.DeleteRule = nil
		if err := app.Save(items); err != nil {
			return err
		}

		// 2. candidates（物品候选型号与 mm 尺寸）
		candidates, err := findOrNewBaseCollection(app, "candidates")
		if err != nil {
			return err
		}
		candidates.Fields.Add(
			&core.RelationField{Name: "project", CollectionId: projects.Id, Required: true, CascadeDelete: true, MaxSelect: 1},
			&core.RelationField{Name: "item", CollectionId: items.Id, Required: true, CascadeDelete: true, MaxSelect: 1},
			&core.RelationField{Name: "createdBy", CollectionId: users.Id, Required: true, MaxSelect: 1},
			&core.TextField{Name: "brand", Max: 100},
			&core.TextField{Name: "modelName", Required: true, Max: 160},
			&core.TextField{Name: "url", Max: 1000},
			&core.TextField{Name: "pros", Max: 2000},
			&core.TextField{Name: "cons", Max: 2000},
			&core.TextField{Name: "specsText", Max: 4000},
			// 尺寸统一毫米，"" 表示未知（null）
			&core.TextField{Name: "bodyWidthMmStr", Max: 16},
			&core.TextField{Name: "bodyDepthMmStr", Max: 16},
			&core.TextField{Name: "bodyHeightMmStr", Max: 16},
			&core.TextField{Name: "minClearanceWidthMmStr", Max: 16},
			&core.TextField{Name: "minClearanceDepthMmStr", Max: 16},
			&core.TextField{Name: "minClearanceHeightMmStr", Max: 16},
			&core.TextField{Name: "cabinetNetWidthMmStr", Max: 16},
			&core.TextField{Name: "cabinetNetDepthMmStr", Max: 16},
			&core.TextField{Name: "cabinetNetHeightMmStr", Max: 16},
			&core.TextField{Name: "installNotes", Max: 3000},
			&core.NumberField{Name: "revision", Required: true, OnlyInt: true, Min: types.Pointer(1.0)},
			&core.AutodateField{Name: "created", OnCreate: true},
			&core.AutodateField{Name: "updated", OnCreate: true, OnUpdate: true},
		)
		candidates.AddIndex("idx_candidates_project_item", false, "project, item", "")
		candidates.ListRule = memberReadRule
		candidates.ViewRule = memberReadRule
		candidates.CreateRule = nil
		candidates.UpdateRule = nil
		candidates.DeleteRule = nil
		if err := app.Save(candidates); err != nil {
			return err
		}

		// 3. quotes（候选独立报价，不记账）
		quotes, err := findOrNewBaseCollection(app, "quotes")
		if err != nil {
			return err
		}
		quotes.Fields.Add(
			&core.RelationField{Name: "project", CollectionId: projects.Id, Required: true, CascadeDelete: true, MaxSelect: 1},
			&core.RelationField{Name: "item", CollectionId: items.Id, Required: true, CascadeDelete: true, MaxSelect: 1},
			&core.RelationField{Name: "candidate", CollectionId: candidates.Id, Required: true, CascadeDelete: true, MaxSelect: 1},
			&core.RelationField{Name: "createdBy", CollectionId: users.Id, Required: true, MaxSelect: 1},
			&core.NumberField{Name: "priceCents", Required: true, OnlyInt: true, Min: types.Pointer(0.0)},
			&core.TextField{Name: "channel", Max: 120},
			&core.TextField{Name: "quotedDate", Max: 32},
			&core.TextField{Name: "notes", Max: 1000},
			&core.AutodateField{Name: "created", OnCreate: true},
			&core.AutodateField{Name: "updated", OnCreate: true, OnUpdate: true},
		)
		quotes.AddIndex("idx_quotes_project_candidate", false, "project, candidate", "")
		quotes.ListRule = memberReadRule
		quotes.ViewRule = memberReadRule
		quotes.CreateRule = nil
		quotes.UpdateRule = nil
		quotes.DeleteRule = nil
		if err := app.Save(quotes); err != nil {
			return err
		}

		// 4. handoffs（尺寸安装交底卡历史版本，不含价格/住址/订单信息）
		handoffs, err := findOrNewBaseCollection(app, "handoffs")
		if err != nil {
			return err
		}
		handoffs.Fields.Add(
			&core.RelationField{Name: "project", CollectionId: projects.Id, Required: true, CascadeDelete: true, MaxSelect: 1},
			&core.RelationField{Name: "item", CollectionId: items.Id, Required: true, CascadeDelete: true, MaxSelect: 1},
			&core.RelationField{Name: "candidate", CollectionId: candidates.Id, MaxSelect: 1},
			&core.RelationField{Name: "createdBy", CollectionId: users.Id, Required: true, MaxSelect: 1},
			&core.NumberField{Name: "version", Required: true, OnlyInt: true, Min: types.Pointer(1.0)},
			&core.TextField{Name: "paramSource", Max: 120},
			&core.TextField{Name: "recipientName", Max: 120},
			&core.SelectField{
				Name:      "status",
				Required:  true,
				MaxSelect: 1,
				Values:    []string{"draft", "sent", "confirmed", "needs_reconfirm"},
			},
			&core.TextField{Name: "snapshotJson", Required: true, Max: 16000},
			&core.DateField{Name: "sentAt"},
			&core.DateField{Name: "confirmedAt"},
			&core.AutodateField{Name: "created", OnCreate: true},
			&core.AutodateField{Name: "updated", OnCreate: true, OnUpdate: true},
		)
		handoffs.AddIndex("idx_handoffs_project_item_ver", true, "project, item, version", "")
		handoffs.ListRule = memberReadRule
		handoffs.ViewRule = memberReadRule
		handoffs.CreateRule = nil
		handoffs.UpdateRule = nil
		handoffs.DeleteRule = nil
		if err := app.Save(handoffs); err != nil {
			return err
		}

		// 5. record_links（将已有现场记录关联至物品或候选，不复制照片、不生成支出）
		recordLinks, err := findOrNewBaseCollection(app, "record_links")
		if err != nil {
			return err
		}
		recordLinks.Fields.Add(
			&core.RelationField{Name: "project", CollectionId: projects.Id, Required: true, CascadeDelete: true, MaxSelect: 1},
			&core.RelationField{Name: "record", CollectionId: records.Id, Required: true, CascadeDelete: true, MaxSelect: 1},
			&core.SelectField{
				Name:      "targetType",
				Required:  true,
				MaxSelect: 1,
				Values:    []string{"item", "candidate"},
			},
			&core.TextField{Name: "targetId", Required: true, Max: 64},
			&core.RelationField{Name: "createdBy", CollectionId: users.Id, Required: true, MaxSelect: 1},
			&core.AutodateField{Name: "created", OnCreate: true},
			&core.AutodateField{Name: "updated", OnCreate: true, OnUpdate: true},
		)
		recordLinks.AddIndex("idx_record_links_unique", true, "project, record, targetType, targetId", "")
		recordLinks.AddIndex("idx_record_links_target", false, "project, targetType, targetId", "")
		recordLinks.ListRule = memberReadRule
		recordLinks.ViewRule = memberReadRule
		recordLinks.CreateRule = nil
		recordLinks.UpdateRule = nil
		recordLinks.DeleteRule = nil
		if err := app.Save(recordLinks); err != nil {
			return err
		}

		// 6. transactions（账本：已付金额唯一来源，人民币整数分，支持幂等与退款校验）
		transactions, err := findOrNewBaseCollection(app, "transactions")
		if err != nil {
			return err
		}
		transactions.Fields.Add(
			&core.RelationField{Name: "project", CollectionId: projects.Id, Required: true, CascadeDelete: true, MaxSelect: 1},
			&core.RelationField{Name: "item", CollectionId: items.Id, MaxSelect: 1},
			&core.RelationField{Name: "createdBy", CollectionId: users.Id, Required: true, MaxSelect: 1},
			&core.TextField{Name: "authorName", Max: 120},
			&core.TextField{Name: "category", Max: 64},
			&core.SelectField{
				Name:      "txType",
				Required:  true,
				MaxSelect: 1,
				Values:    []string{"expense", "refund"},
			},
			&core.SelectField{
				Name:      "paymentStage",
				Required:  true,
				MaxSelect: 1,
				Values:    []string{"full", "deposit", "balance", "install", "other"},
			},
			&core.NumberField{Name: "amountCents", Required: true, OnlyInt: true, Min: types.Pointer(1.0)},
			&core.SelectField{
				Name:      "status",
				Required:  true,
				MaxSelect: 1,
				Values:    []string{"settled", "pending_refund"},
			},
			&core.SelectField{
				Name:      "refundKind",
				MaxSelect: 1,
				Values:    []string{"price_drop", "rebuy", "cancel"},
			},
			&core.TextField{Name: "originalTransactionId", Max: 64},
			&core.TextField{Name: "occurredAt", Required: true, Max: 40},
			&core.TextField{Name: "note", Max: 1000},
			&core.TextField{Name: "clientOpId", Max: 128},
			&core.AutodateField{Name: "created", OnCreate: true},
			&core.AutodateField{Name: "updated", OnCreate: true, OnUpdate: true},
		)
		transactions.AddIndex("idx_transactions_project_occurred", false, "project, occurredAt", "")
		transactions.AddIndex("idx_transactions_project_item", false, "project, item", "")
		transactions.AddIndex("idx_transactions_client_op", true, "project, createdBy, clientOpId", "clientOpId != ''")
		transactions.ListRule = memberReadRule
		transactions.ViewRule = memberReadRule
		transactions.CreateRule = nil
		transactions.UpdateRule = nil
		transactions.DeleteRule = nil
		if err := app.Save(transactions); err != nil {
			return err
		}

		return nil
	}, func(app core.App) error {
		for _, name := range []string{"transactions", "record_links", "handoffs", "quotes", "candidates", "items"} {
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
