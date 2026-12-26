package contextcmd

import (
	"bytes"
	"errors"
	"io"
	"net/http"
	"net/http/httptest"
	"path/filepath"
	"testing"
	"time"

	"github.com/Extra2001/renojot/cli/internal/core"
	"github.com/Extra2001/renojot/cli/internal/testutil"
)

func runContext(t *testing.T, cfgPath string, args ...string) (string, string, error) {
	t.Helper()
	var out, errBuf bytes.Buffer
	app := core.NewApp()
	app.Out = &out
	app.Err = &errBuf
	app.In = bytes.NewReader(nil)
	app.ConfigPath = cfgPath
	app.Timeout = 5 * time.Second
	cmd := New(app)
	core.AddGlobalFlags(cmd, app)
	cmd.SetArgs(args)
	err := cmd.Execute()
	if err != nil && !errors.Is(err, core.ErrDryRun) {
		core.WriteError(&errBuf, err)
	}
	return out.String(), errBuf.String(), err
}

func TestContextUseShowClear(t *testing.T) {
	var paths []string
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		paths = append(paths, r.Method+" "+r.URL.Path)
		if r.Method != http.MethodGet {
			w.WriteHeader(http.StatusMethodNotAllowed)
			return
		}
		switch r.URL.Path {
		case "/api/renovation/v1/projects/p1":
			_, _ = io.WriteString(w, `{"id":"p1","name":"我的新家"}`)
		case "/api/renovation/v1/projects/p2":
			_, _ = io.WriteString(w, `{"id":"p2","name":"第二套房"}`)
		default:
			w.WriteHeader(http.StatusNotFound)
			_, _ = io.WriteString(w, `{"status":404,"message":"not found"}`)
		}
	}))
	defer srv.Close()
	cfgPath := filepath.Join(t.TempDir(), "config.json")
	if err := core.SaveConfig(cfgPath, core.Config{Server: srv.URL, Token: "tok"}); err != nil {
		t.Fatal(err)
	}

	stdout, stderr, err := runContext(t, cfgPath, "use", "p1")
	if err != nil {
		t.Fatalf("context use: %v (%s)", err, stderr)
	}
	out := testutil.MustDecodeJSON(t, stdout)
	if out["projectId"] != "p1" || out["projectName"] != "我的新家" {
		t.Fatalf("use stdout = %s", stdout)
	}
	cfg, err := core.LoadConfig(cfgPath)
	if err != nil {
		t.Fatal(err)
	}
	if p := cfg.ProfileFor(cfg.CurrentServer); p.ProjectID != "p1" || p.ProjectName != "我的新家" {
		t.Fatalf("saved context = %#v", p)
	}

	before := len(paths)
	stdout, stderr, err = runContext(t, cfgPath, "show")
	if err != nil {
		t.Fatalf("show: %v (%s)", err, stderr)
	}
	if len(paths) != before {
		t.Fatalf("show should not call server: %#v", paths[before:])
	}
	out = testutil.MustDecodeJSON(t, stdout)
	if out["projectId"] != "p1" || out["projectName"] != "我的新家" || out["hasContext"] != true {
		t.Fatalf("show stdout = %s", stdout)
	}

	stdout, stderr, err = runContext(t, cfgPath, "use", "p2", "--dry-run")
	if err != nil {
		t.Fatalf("dry-run use: %v (%s)", err, stderr)
	}
	out = testutil.MustDecodeJSON(t, stdout)
	if out["dryRun"] != true || out["projectId"] != "p2" {
		t.Fatalf("dry-run stdout = %s", stdout)
	}
	cfg, _ = core.LoadConfig(cfgPath)
	if p := cfg.ProfileFor(cfg.CurrentServer); p.ProjectID != "p1" {
		t.Fatalf("dry-run should not change context: %#v", p)
	}

	stdout, stderr, err = runContext(t, cfgPath, "clear")
	if err != nil {
		t.Fatalf("clear: %v (%s)", err, stderr)
	}
	out = testutil.MustDecodeJSON(t, stdout)
	if out["cleared"] != true {
		t.Fatalf("clear stdout = %s", stdout)
	}
	cfg, _ = core.LoadConfig(cfgPath)
	if p := cfg.ProfileFor(cfg.CurrentServer); p.ProjectID != "" {
		t.Fatalf("context not cleared: %#v", p)
	}
}

func TestContextUseNotFoundDoesNotSave(t *testing.T) {
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		w.WriteHeader(http.StatusNotFound)
		_, _ = io.WriteString(w, `{"status":404,"message":"项目不存在或无权访问"}`)
	}))
	defer srv.Close()
	cfgPath := filepath.Join(t.TempDir(), "config.json")
	if err := core.SaveConfig(cfgPath, core.Config{Server: srv.URL, Token: "tok"}); err != nil {
		t.Fatal(err)
	}
	_, _, err := runContext(t, cfgPath, "use", "p404")
	if err == nil {
		t.Fatal("expected error for inaccessible project")
	}
	cfg, _ := core.LoadConfig(cfgPath)
	if p := cfg.ProfileFor(cfg.CurrentServer); p.ProjectID != "" {
		t.Fatalf("context saved on error: %#v", p)
	}
}
