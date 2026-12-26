package migrations

import (
	"github.com/pocketbase/pocketbase/core"
	m "github.com/pocketbase/pocketbase/migrations"
)

func init() {
	m.Register(func(app core.App) error { return candidateInfoIdempotencySchema(app, true) },
		func(app core.App) error { return candidateInfoIdempotencySchema(app, false) })
}

func candidateInfoIdempotencySchema(app core.App, up bool) error {
	candidates, err := app.FindCollectionByNameOrId("candidates")
	if err != nil {
		return err
	}
	items, err := app.FindCollectionByNameOrId("items")
	if err != nil {
		return err
	}

	addFieldIfMissing := func(col *core.Collection, f core.Field) {
		if col.Fields.GetByName(f.GetName()) == nil {
			col.Fields.Add(f)
		}
	}

	if up {
		// 候选产品调研元数据：来源链接/渠道、查询时间与是否已核实；infoVerified 默认 false。
		addFieldIfMissing(candidates, &core.TextField{Name: "infoSource", Max: 200})
		addFieldIfMissing(candidates, &core.TextField{Name: "infoQueriedAt", Max: 32})
		addFieldIfMissing(candidates, &core.BoolField{Name: "infoVerified"})
		if err := app.Save(candidates); err != nil {
			return err
		}

		// 物品创建幂等键：同项目同创建人同 clientOpId 唯一（空值不参与唯一约束）。
		addFieldIfMissing(items, &core.TextField{Name: "clientOpId", Max: 128})
		items.AddIndex("idx_items_client_op", true, "project, createdBy, clientOpId", "clientOpId != ''")
		return app.Save(items)
	}

	items.RemoveIndex("idx_items_client_op")
	items.Fields.RemoveByName("clientOpId")
	if err := app.Save(items); err != nil {
		return err
	}
	for _, name := range []string{"infoSource", "infoQueriedAt", "infoVerified"} {
		candidates.Fields.RemoveByName(name)
	}
	return app.Save(candidates)
}
