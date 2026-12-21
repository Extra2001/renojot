package main

import (
	"log"
	"os"
	"strings"

	renojotapp "github.com/Extra2001/renojot/server/internal/app"
	"github.com/pocketbase/pocketbase"
	"github.com/pocketbase/pocketbase/plugins/migratecmd"
)

func main() {
	dataDir := strings.TrimSpace(os.Getenv("RENOJOT_DATA_DIR"))
	if dataDir == "" {
		dataDir = "./renojot-data"
	}

	pb := pocketbase.NewWithConfig(pocketbase.Config{
		DefaultDataDir: dataDir,
	})

	migratecmd.MustRegister(pb, pb.RootCmd, migratecmd.Config{
		Automigrate: false,
	})

	renojotapp.Register(pb)

	if err := pb.Start(); err != nil {
		log.Fatal(err)
	}
}
