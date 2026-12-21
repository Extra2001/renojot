package app

import (
	"github.com/Extra2001/renojot/server/internal/projects"
	"github.com/Extra2001/renojot/server/internal/realtime"
	"github.com/Extra2001/renojot/server/internal/records"
	_ "github.com/Extra2001/renojot/server/migrations"
	"github.com/pocketbase/pocketbase/core"
)

// Version is the M0/M1 server version string reported by /api/renovation/v1/health.
const Version = "0.1.0-m1"

// Register wires all RenoJot hooks and custom routes onto a PocketBase core.App.
func Register(app core.App) {
	realtime.RegisterHooks(app)

	app.OnServe().BindFunc(func(se *core.ServeEvent) error {
		projects.RegisterRoutes(se, Version)
		records.RegisterRoutes(se)
		return se.Next()
	})
}
