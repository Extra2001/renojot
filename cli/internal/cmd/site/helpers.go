package site

import (
	"fmt"
	"net/http"
	"strings"

	"github.com/Extra2001/renojot/cli/internal/core"
)

// fetchTarget loads the project's collection list and finds one record by id.
// It is used to build human-confirmation details before destructive or high-impact actions.
func fetchTarget(app *core.App, projectID, resource, targetID, label string) (map[string]any, error) {
	data, err := app.DoJSON(http.MethodGet, core.APIPath("projects", projectID, resource), nil)
	if err != nil {
		return nil, err
	}
	target := core.FindByID(data, targetID)
	if target == nil {
		return nil, core.NotFoundError(label)
	}
	return target, nil
}

func detailField(label, value string) string {
	value = strings.TrimSpace(value)
	if value == "" {
		return ""
	}
	return label + ": " + value
}

func intDetailField(label string, target map[string]any, key string) string {
	if n, ok := core.Int64Value(target, key); ok {
		return fmt.Sprintf("%s: %d", label, n)
	}
	return ""
}

func boolDetailField(label string, target map[string]any, key string) string {
	if _, ok := target[key]; !ok {
		return ""
	}
	if core.BoolValue(target, key) {
		return label + ": 是"
	}
	return label + ": 否"
}
