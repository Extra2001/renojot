package main

import (
	"errors"
	"os"

	"github.com/Extra2001/renojot/cli/internal/core"
	"github.com/Extra2001/renojot/cli/internal/root"
)

func main() {
	app := core.NewApp()
	rootCmd := root.Build(app)
	if err := rootCmd.Execute(); err != nil {
		if errors.Is(err, core.ErrDryRun) {
			os.Exit(0)
		}
		os.Exit(core.WriteError(app.Err, err))
	}
}
