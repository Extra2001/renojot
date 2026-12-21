package migrations

import (
	"github.com/pocketbase/pocketbase/core"
	m "github.com/pocketbase/pocketbase/migrations"
)

func init() {
	m.Register(func(app core.App) error { return refundSchema(app, true) },
		func(app core.App) error { return refundSchema(app, false) })
}

func refundSchema(app core.App, up bool) error {
	projects, err := app.FindCollectionByNameOrId("projects")
	if err != nil {
		return err
	}
	// Native project records and SSE are shared. Only the family budget API returns amounts.
	for _, name := range []string{"budgetCapCents", "budgetCapSet"} {
		projects.Fields.GetByName(name).SetHidden(up)
	}
	if err := app.Save(projects); err != nil {
		return err
	}
	tx, err := app.FindCollectionByNameOrId("transactions")
	if err != nil {
		return err
	}
	if up {
		// Empty means subtract the price drop at settlement, including outstanding M4 refunds.
		tx.Fields.Add(&core.BoolField{Name: "keepItemPrice"}, &core.TextField{Name: "refundTotalCentsStr", Max: 32})
	} else {
		tx.Fields.RemoveByName("keepItemPrice")
		tx.Fields.RemoveByName("refundTotalCentsStr")
	}
	return app.Save(tx)
}
