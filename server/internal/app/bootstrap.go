package app

import (
	"github.com/Extra2001/renojot/server/internal/export"
	"github.com/Extra2001/renojot/server/internal/finance"
	"github.com/Extra2001/renojot/server/internal/items"
	"github.com/Extra2001/renojot/server/internal/ops"
	"github.com/Extra2001/renojot/server/internal/projects"
	"github.com/Extra2001/renojot/server/internal/realtime"
	"github.com/Extra2001/renojot/server/internal/records"
	"github.com/Extra2001/renojot/server/internal/site"
	_ "github.com/Extra2001/renojot/server/migrations"
	"github.com/pocketbase/pocketbase/core"
)

// Version is the M4 server version string reported by /api/renovation/v1/health.
const Version = "0.4.0-m4"

// Register wires all RenoJot hooks and custom routes onto a PocketBase core.App.
func Register(app core.App) {
	realtime.RegisterHooks(app)
	ops.RegisterHooks(app)

	app.OnServe().BindFunc(func(se *core.ServeEvent) error {
		projects.RegisterRoutes(se, Version)
		records.RegisterRoutes(se)
		items.RegisterRoutes(se)
		finance.RegisterRoutes(se)
		site.RegisterRoutes(se)
		ops.RegisterRoutes(se)
		export.RegisterRoutes(se)
		return se.Next()
	})
}
