package migrations

import (
	"github.com/pocketbase/pocketbase/core"
	m "github.com/pocketbase/pocketbase/migrations"
)

func init() {
	m.Register(func(app core.App) error { return paymentStageSchema(app, true) },
		func(app core.App) error { return paymentStageSchema(app, false) })
}

func paymentStageSchema(app core.App, up bool) error {
	tx, err := app.FindCollectionByNameOrId("transactions")
	if err != nil {
		return err
	}
	if f, ok := tx.Fields.GetByName("paymentStage").(*core.SelectField); ok {
		if up {
			f.Values = []string{"full", "deposit", "milestone", "balance", "install", "other"}
		} else {
			f.Values = []string{"full", "deposit", "balance", "install", "other"}
		}
	}
	return app.Save(tx)
}
