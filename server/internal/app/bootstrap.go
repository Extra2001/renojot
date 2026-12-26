package app

import (
	"fmt"
	"io/fs"
	"os"

	"github.com/Extra2001/renojot/server/internal/export"
	"github.com/Extra2001/renojot/server/internal/finance"
	"github.com/Extra2001/renojot/server/internal/items"
	"github.com/Extra2001/renojot/server/internal/ops"
	"github.com/Extra2001/renojot/server/internal/projects"
	"github.com/Extra2001/renojot/server/internal/realtime"
	"github.com/Extra2001/renojot/server/internal/records"
	"github.com/Extra2001/renojot/server/internal/site"
	_ "github.com/Extra2001/renojot/server/migrations"
	"github.com/pocketbase/pocketbase/apis"
	"github.com/pocketbase/pocketbase/core"
)

// Version is the M9 server version string reported by /api/renovation/v1/health.
const Version = "0.9.0-m9"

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
		// 仅为包含 Flutter 构建产物的镜像开放只读静态目录。
		if dir := os.Getenv("RENOJOT_WEB_DIR"); dir != "" {
			web := os.DirFS(dir)
			for _, name := range []string{"index.html", "main.dart.js"} {
				if info, err := fs.Stat(web, name); err != nil || !info.Mode().IsRegular() || info.Size() == 0 {
					return fmt.Errorf("缺少有效的 Web 构建产物 %s", name)
				}
			}
			se.Router.GET("/{path...}", webStaticHandler(web)).Bind(apis.SkipSuccessActivityLog())
		}
		return se.Next()
	})
}
