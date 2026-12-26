package root_test

import (
	"io"
	"net/http"
	"strings"
	"testing"

	"github.com/Extra2001/renojot/cli/internal/core"
	"github.com/Extra2001/renojot/cli/internal/root"
	"github.com/Extra2001/renojot/cli/internal/testutil"
	"github.com/spf13/cobra"
)

func build(app *core.App) *cobra.Command { return root.Build(app) }

func schemaRun(t *testing.T, args ...string) map[string]any {
	t.Helper()
	res := testutil.Run(t, build, func(w http.ResponseWriter, r *http.Request) {
		t.Errorf("schema should not call server: %s %s", r.Method, r.URL.Path)
	}, append([]string{"schema"}, append(args, "--compact")...), nil)
	if res.Err != nil {
		t.Fatalf("schema %v failed: %v (%s)", args, res.Err, res.Stderr)
	}
	if len(res.Requests) != 0 {
		t.Fatalf("schema %v made requests: %#v", args, res.Requests)
	}
	return testutil.MustDecodeJSON(t, res.Stdout)
}

func flagsByName(t *testing.T, schema map[string]any) map[string]map[string]any {
	t.Helper()
	out := map[string]map[string]any{}
	flags, _ := schema["flags"].([]any)
	for _, raw := range flags {
		m, _ := raw.(map[string]any)
		name, _ := m["name"].(string)
		out[name] = m
	}
	return out
}

func TestSchemaProgressiveDisclosureAndMetadata(t *testing.T) {
	rootSchema := schemaRun(t)
	if rootSchema["version"] != core.Version {
		t.Fatalf("schema version = %v, want %s", rootSchema["version"], core.Version)
	}
	gf := map[string]map[string]any{}
	for _, raw := range rootSchema["globalFlags"].([]any) {
		m := raw.(map[string]any)
		gf[m["name"].(string)] = m
	}
	if gf["fields"] == nil {
		t.Fatal("schema root missing global --fields flag")
	}
	if gf["yes"] != nil {
		t.Fatal("schema root still exposes --yes")
	}
	var groups []any
	groups, _ = rootSchema["groups"].([]any)
	var itemsGroup map[string]any
	for _, raw := range groups {
		m := raw.(map[string]any)
		if m["name"] == "items" {
			itemsGroup = m
		}
		if m["name"] == "schema" {
			t.Fatal("schema should not list itself as a business group")
		}
	}
	if itemsGroup == nil {
		t.Fatal("schema root missing items group")
	}
	joined, _ := itemsGroup["leafCommands"].([]any)
	foundCreate := false
	for _, raw := range joined {
		if raw == "items create" {
			foundCreate = true
		}
	}
	if !foundCreate {
		t.Fatalf("items group leafCommands = %#v", joined)
	}

	group := schemaRun(t, "items")
	for _, raw := range group["commands"].([]any) {
		m := raw.(map[string]any)
		if m["path"] == "items delete" {
			if m["permission"] != "confirm" || m["requiresHumanConfirmation"] != true {
				t.Fatalf("items delete brief = %#v", m)
			}
		}
	}
	if len(group["subgroups"].([]any)) == 0 {
		t.Fatal("items group should list subgroups")
	}

	create := schemaRun(t, "items", "create")
	if create["path"] != "items create" || create["permission"] != "write" || create["requiresHumanConfirmation"] != false {
		t.Fatalf("items create schema = %#v", create)
	}
	if !strings.Contains(create["description"].(string), "clientOpId") && !strings.Contains(create["description"].(string), "幂等") {
		t.Fatalf("items create description = %v", create["description"])
	}
	createFlags := flagsByName(t, create)
	if !createFlags["name"]["required"].(bool) || createFlags["name"]["description"] == "" {
		t.Fatalf("name flag schema = %#v", createFlags["name"])
	}
	if createFlags["client-op-id"] == nil {
		t.Fatal("items create schema missing client-op-id")
	}
	args := create["args"].([]any)
	arg0 := args[0].(map[string]any)
	if arg0["name"] != "project-id" || arg0["contextOptional"] != true {
		t.Fatalf("project-id arg schema = %#v", arg0)
	}
	if len(create["examples"].([]any)) == 0 {
		t.Fatal("items create schema missing examples")
	}

	cand := schemaRun(t, "items", "candidate", "create")
	candFlags := flagsByName(t, cand)
	if !candFlags["model-name"]["required"].(bool) {
		t.Fatalf("model-name required = %#v", candFlags["model-name"])
	}
	if candFlags["body-width-mm"]["unit"] != "mm" {
		t.Fatalf("body-width-mm unit = %#v", candFlags["body-width-mm"])
	}
	if candFlags["info-verified"] == nil || candFlags["info-source"] == nil {
		t.Fatalf("candidate info flags missing: %#v", candFlags)
	}

	del := schemaRun(t, "items", "delete")
	if del["permission"] != "confirm" || del["requiresHumanConfirmation"] != true || del["confirmPhrase"] != "DELETE" {
		t.Fatalf("items delete schema = %#v", del)
	}
	for _, raw := range del["examples"].([]any) {
		if strings.Contains(raw.(string), "--yes") {
			t.Fatalf("delete example still contains --yes: %v", raw)
		}
	}

	tx := schemaRun(t, "transactions", "create")
	txFlags := flagsByName(t, tx)
	if !txFlags["amount-cents"]["required"].(bool) || txFlags["amount-cents"]["unit"] != "cents" {
		t.Fatalf("amount-cents schema = %#v", txFlags["amount-cents"])
	}
	txTypeEnum, _ := txFlags["tx-type"]["enum"].([]any)
	if len(txTypeEnum) != 2 || txTypeEnum[0] != "expense" || txTypeEnum[1] != "refund" {
		t.Fatalf("tx-type enum = %#v", txFlags["tx-type"])
	}

	decide := schemaRun(t, "contracts", "changes", "decide")
	if decide["permission"] != "confirm" || decide["confirmPhrase"] != "APPROVE" {
		t.Fatalf("decide schema = %#v", decide)
	}
	decFlags := flagsByName(t, decide)
	if !decFlags["decision"]["required"].(bool) {
		t.Fatalf("decision required = %#v", decFlags["decision"])
	}
	decEnum, _ := decFlags["decision"]["enum"].([]any)
	if len(decEnum) != 2 || decEnum[0] != "approved" || decEnum[1] != "rejected" {
		t.Fatalf("decision enum = %#v", decFlags["decision"])
	}

	issueUpd := schemaRun(t, "issues", "update")
	if issueUpd["permission"] != "write" || issueUpd["requiresHumanConfirmation"] != false {
		t.Fatalf("issues update schema = %#v", issueUpd)
	}
	issueFlags := flagsByName(t, issueUpd)
	actionEnum, _ := issueFlags["action"]["enum"].([]any)
	if len(actionEnum) != 5 {
		t.Fatalf("issues action enum = %#v", issueFlags["action"])
	}

	projects := schemaRun(t, "projects")
	removed := map[string]bool{
		"projects delete": true, "projects remove-member": true, "projects invite": true,
		"projects revoke-invitation": true, "projects accept-invitation": true, "projects transfer": true,
	}
	for _, raw := range projects["commands"].([]any) {
		path := raw.(map[string]any)["path"].(string)
		if removed[path] {
			t.Fatalf("schema still exposes removed command %s", path)
		}
	}
	authGroup := schemaRun(t, "auth")
	for _, raw := range authGroup["commands"].([]any) {
		if raw.(map[string]any)["path"] == "auth delete-account" {
			t.Fatal("schema still exposes auth delete-account")
		}
	}

	for _, args := range [][]string{{"projects", "delete"}, {"items", "nope"}} {
		res := testutil.Run(t, build, func(w http.ResponseWriter, r *http.Request) {
			t.Errorf("unexpected request %s %s", r.Method, r.URL.Path)
		}, append([]string{"schema"}, append(args, "--compact")...), nil)
		if res.ExitCode != 2 || testutil.ErrorCode(t, res.Stderr) != "unknown_command" {
			t.Fatalf("schema %v: exit=%d stderr=%s", args, res.ExitCode, res.Stderr)
		}
	}
}

func TestSchemaRequiredFlagsComplete(t *testing.T) {
	required := map[string][]string{
		"records update":              {"expected-revision"},
		"auth register":               {"email"},
		"auth password-reset":         {"email"},
		"projects create":             {"name"},
		"projects update":             {"name"},
		"projects preview-invitation": {"code"},
		"tasks create":                {"title"},
		"issues create":               {"title"},
		"issues update":               {"action"},
		"inspections create":          {"stage", "title"},
		"stages create":               {"name"},
		"files download":              {"collection-id", "record-id", "file-name"},
		"transactions create":         {"amount-cents"},
		"contracts create":            {"title", "base-amount-cents"},
		"contracts changes create":    {"title"},
		"contracts changes decide":    {"decision"},
		"items import preview":        {"file"},
		"items import commit":         {"file"},
		"items create":                {"name"},
		"items update":                {"expected-revision"},
		"items candidate create":      {"model-name"},
		"items candidate update":      {"expected-revision"},
		"items quote create":          {"price-cents"},
		"items handoff update":        {"action"},
		"items link create":           {"record-id", "target-type", "target-id"},
	}
	for path, wanted := range required {
		words := strings.Fields(path)
		schema := schemaRun(t, words...)
		flags := flagsByName(t, schema)
		for _, name := range wanted {
			f, ok := flags[name]
			if !ok {
				t.Fatalf("%s schema missing required flag %s", path, name)
			}
			if f["required"] != true {
				t.Fatalf("%s flag %s not marked required: %#v", path, name, f)
			}
		}
	}
}

func TestRootCommandsAndGlobalFlags(t *testing.T) {
	app := core.NewApp()
	cmd := root.Build(app)
	if cmd.PersistentFlags().Lookup("yes") != nil {
		t.Fatal("global --yes flag still exists")
	}
	if cmd.PersistentFlags().Lookup("fields") == nil || cmd.PersistentFlags().Lookup("dry-run") == nil {
		t.Fatal("missing expected global flags")
	}
	paths := map[string]*cobra.Command{}
	var walk func(c *cobra.Command)
	walk = func(c *cobra.Command) {
		for _, child := range c.Commands() {
			paths[child.CommandPath()] = child
			walk(child)
		}
	}
	walk(cmd)
	for _, removed := range []string{
		"renojot auth delete-account",
		"renojot projects delete",
		"renojot projects transfer",
		"renojot projects remove-member",
		"renojot projects invite",
		"renojot projects revoke-invitation",
		"renojot projects accept-invitation",
	} {
		if paths[removed] != nil {
			t.Fatalf("removed command still present: %s", removed)
		}
	}
	for _, kept := range []string{"renojot schema", "renojot context", "renojot records delete", "renojot items delete", "renojot transactions reverse"} {
		if paths[kept] == nil {
			t.Fatalf("missing command: %s", kept)
		}
	}
	if got := paths["renojot records delete"].Annotations["renojot_permission"]; got != "confirm" {
		t.Fatalf("records delete permission annotation = %q", got)
	}
	if got := paths["renojot records delete"].Annotations["renojot_confirm_phrase"]; got != "DELETE" {
		t.Fatalf("records delete confirm annotation = %q", got)
	}

	res := testutil.Run(t, build, func(w http.ResponseWriter, r *http.Request) {
		t.Errorf("--yes should be rejected before any request: %s %s", r.Method, r.URL.Path)
	}, []string{"records", "delete", "p1", "r1", "--yes"}, nil)
	if res.ExitCode != 2 || len(res.Requests) != 0 {
		t.Fatalf("--yes: exit=%d requests=%d stderr=%s", res.ExitCode, len(res.Requests), res.Stderr)
	}
}

func TestProjectContextArgumentInjection(t *testing.T) {
	res := testutil.Run(t, build, func(w http.ResponseWriter, r *http.Request) {
		if r.Method != http.MethodGet || r.URL.Path != "/api/renovation/v1/projects/p_ctx/records" {
			t.Errorf("unexpected %s %s", r.Method, r.URL.Path)
		}
		_, _ = io.WriteString(w, `{"items":[]}`)
	}, []string{"records", "list", "--compact"}, &testutil.Options{ProjectID: "p_ctx"})
	if res.Err != nil {
		t.Fatalf("records list with context: %v (%s)", res.Err, res.Stderr)
	}
	if len(res.Requests) != 1 || res.Requests[0].Path != "/api/renovation/v1/projects/p_ctx/records" {
		t.Fatalf("context injection requests = %#v", res.Requests)
	}

	res = testutil.Run(t, build, func(w http.ResponseWriter, r *http.Request) {
		if r.Method != http.MethodGet || r.URL.Path != "/api/renovation/v1/projects/p_ctx/records/r1" {
			t.Errorf("unexpected %s %s", r.Method, r.URL.Path)
		}
		_, _ = io.WriteString(w, `{"id":"r1","revision":1}`)
	}, []string{"records", "get", "r1", "--compact"}, &testutil.Options{ProjectID: "p_ctx"})
	if res.Err != nil {
		t.Fatalf("records get with context: %v (%s)", res.Err, res.Stderr)
	}

	res = testutil.Run(t, build, func(w http.ResponseWriter, r *http.Request) {
		if r.Method != http.MethodGet || r.URL.Path != "/api/renovation/v1/projects/p_explicit/records" {
			t.Errorf("unexpected %s %s", r.Method, r.URL.Path)
		}
		_, _ = io.WriteString(w, `{"items":[]}`)
	}, []string{"records", "list", "p_explicit", "--compact"}, &testutil.Options{ProjectID: "p_ctx"})
	if res.Err != nil {
		t.Fatalf("explicit override: %v (%s)", res.Err, res.Stderr)
	}
	if len(res.Requests) != 1 || res.Requests[0].Path != "/api/renovation/v1/projects/p_explicit/records" {
		t.Fatalf("explicit override requests = %#v", res.Requests)
	}

	res = testutil.Run(t, build, func(w http.ResponseWriter, r *http.Request) {
		t.Errorf("missing context should not send request: %s %s", r.Method, r.URL.Path)
	}, []string{"records", "list", "--compact"}, nil)
	if res.ExitCode != 2 || testutil.ErrorCode(t, res.Stderr) != "missing_project" || len(res.Requests) != 0 {
		t.Fatalf("missing context: exit=%d requests=%d stderr=%s", res.ExitCode, len(res.Requests), res.Stderr)
	}
}
