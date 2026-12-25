package migrations

import (
	"github.com/pocketbase/pocketbase/core"
	m "github.com/pocketbase/pocketbase/migrations"
)

func init() {
	m.Register(func(app core.App) error { return reversalSchema(app, true) },
		func(app core.App) error { return reversalSchema(app, false) })
}

func reversalSchema(app core.App, up bool) error {
	tx, err := app.FindCollectionByNameOrId("transactions")
	if err != nil {
		return err
	}
	contracts, err := app.FindCollectionByNameOrId("contracts")
	if err != nil {
		return err
	}
	changes, err := app.FindCollectionByNameOrId("changes")
	if err != nil {
		return err
	}

	if up {
		if f, ok := tx.Fields.GetByName("status").(*core.SelectField); ok {
			f.Values = []string{"settled", "pending_refund", "reversed"}
		}
		addField := func(col *core.Collection, f core.Field) {
			if col.Fields.GetByName(f.GetName()) == nil {
				col.Fields.Add(f)
			}
		}
		addField(tx, &core.TextField{Name: "reversedBy", Max: 64})
		addField(tx, &core.TextField{Name: "reversedByName", Max: 120})
		addField(tx, &core.DateField{Name: "reversedAt"})
		addField(tx, &core.TextField{Name: "reverseReason", Max: 500})
		addField(tx, &core.TextField{Name: "itemPriceBeforeCentsStr", Max: 32})
		addField(tx, &core.TextField{Name: "itemPriceAfterCentsStr", Max: 32})
		if err := app.Save(tx); err != nil {
			return err
		}

		addField(contracts, &core.TextField{Name: "voidedBy", Max: 64})
		addField(contracts, &core.TextField{Name: "voidedByName", Max: 120})
		addField(contracts, &core.DateField{Name: "voidedAt"})
		addField(contracts, &core.TextField{Name: "voidReason", Max: 500})
		if err := app.Save(contracts); err != nil {
			return err
		}

		if f, ok := changes.Fields.GetByName("status").(*core.SelectField); ok {
			f.Values = []string{"pending", "approved", "rejected", "voided"}
		}
		addField(changes, &core.TextField{Name: "voidedBy", Max: 64})
		addField(changes, &core.TextField{Name: "voidedByName", Max: 120})
		addField(changes, &core.DateField{Name: "voidedAt"})
		addField(changes, &core.TextField{Name: "voidReason", Max: 500})
		return app.Save(changes)
	}

	if f, ok := tx.Fields.GetByName("status").(*core.SelectField); ok {
		f.Values = []string{"settled", "pending_refund"}
	}
	for _, name := range []string{"reversedBy", "reversedByName", "reversedAt", "reverseReason", "itemPriceBeforeCentsStr", "itemPriceAfterCentsStr"} {
		tx.Fields.RemoveByName(name)
	}
	if err := app.Save(tx); err != nil {
		return err
	}
	for _, name := range []string{"voidedBy", "voidedByName", "voidedAt", "voidReason"} {
		contracts.Fields.RemoveByName(name)
	}
	if err := app.Save(contracts); err != nil {
		return err
	}
	if f, ok := changes.Fields.GetByName("status").(*core.SelectField); ok {
		f.Values = []string{"pending", "approved", "rejected"}
	}
	for _, name := range []string{"voidedBy", "voidedByName", "voidedAt", "voidReason"} {
		changes.Fields.RemoveByName(name)
	}
	return app.Save(changes)
}
