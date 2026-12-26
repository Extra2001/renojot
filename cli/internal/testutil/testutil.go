package testutil

import (
	"bytes"
	"encoding/json"
	"errors"
	"io"
	"net/http"
	"net/http/httptest"
	"path/filepath"
	"strings"
	"testing"
	"time"

	"github.com/Extra2001/renojot/cli/internal/core"
	"github.com/spf13/cobra"
)

// RecordedRequest stores what a test server received.
type RecordedRequest struct {
	Method   string
	Path     string
	RawQuery string
	Header   http.Header
	Body     []byte
	JSON     any
}

// Result captures command output, requests, and exit status.
type Result struct {
	Stdout     string
	Stderr     string
	Err        error
	ExitCode   int
	Requests   []RecordedRequest
	ConfigPath string
}

// Options controls the temporary server/config used by Run.
type Options struct {
	Token       string
	NoToken     bool
	Stdin       string
	Timeout     time.Duration
	Confirm     core.ConfirmFunc
	ProjectID   string
	ProjectName string
}

// Run executes a command group against an httptest server with a temp config file.
func Run(t *testing.T, build func(*core.App) *cobra.Command, handler http.HandlerFunc, args []string, opts *Options) *Result {
	t.Helper()
	if opts == nil {
		opts = &Options{}
	}
	res := &Result{}
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		body, _ := io.ReadAll(r.Body)
		_ = r.Body.Close()
		rec := RecordedRequest{
			Method:   r.Method,
			Path:     r.URL.Path,
			RawQuery: r.URL.RawQuery,
			Header:   r.Header.Clone(),
			Body:     body,
		}
		if strings.HasPrefix(r.Header.Get("Content-Type"), "application/json") && len(body) > 0 {
			dec := json.NewDecoder(bytes.NewReader(body))
			dec.UseNumber()
			_ = dec.Decode(&rec.JSON)
		}
		res.Requests = append(res.Requests, rec)
		r.Body = io.NopCloser(bytes.NewReader(body))
		handler(w, r)
	}))
	defer srv.Close()

	cfgPath := filepath.Join(t.TempDir(), "config.json")
	res.ConfigPath = cfgPath
	token := "test-token"
	if opts.Token != "" {
		token = opts.Token
	}
	if opts.NoToken {
		token = ""
	}
	server := core.NormalizeServer(srv.URL)
	if err := core.SaveConfig(cfgPath, core.Config{
		Version:       2,
		CurrentServer: server,
		Profiles: map[string]core.Profile{
			server: {
				Token:       token,
				Email:       "tester@example.test",
				UserID:      "u1",
				UserName:    "测试",
				ProjectID:   opts.ProjectID,
				ProjectName: opts.ProjectName,
			},
		},
	}); err != nil {
		t.Fatalf("save config: %v", err)
	}

	var out, errBuf bytes.Buffer
	app := core.NewApp()
	app.Out = &out
	app.Err = &errBuf
	app.In = strings.NewReader(opts.Stdin)
	app.ConfigPath = cfgPath
	timeout := opts.Timeout
	if timeout <= 0 {
		timeout = 5 * time.Second
	}
	app.Timeout = timeout
	app.Confirm = opts.Confirm

	cmd := build(app)
	if cmd.PersistentFlags().Lookup("config") == nil {
		core.AddGlobalFlags(cmd, app)
	}
	cmd.SetArgs(args)
	err := cmd.Execute()
	res.Err = err
	if err != nil && !errors.Is(err, core.ErrDryRun) {
		res.ExitCode = core.WriteError(&errBuf, err)
	}
	res.Stdout = out.String()
	res.Stderr = errBuf.String()
	return res
}

// MustDecodeJSON parses stdout as JSON.
func MustDecodeJSON(t *testing.T, s string) map[string]any {
	t.Helper()
	var m map[string]any
	dec := json.NewDecoder(strings.NewReader(s))
	dec.UseNumber()
	if err := dec.Decode(&m); err != nil {
		t.Fatalf("decode stdout JSON %q: %v", s, err)
	}
	return m
}

// ErrorCode extracts error.code from stderr.
func ErrorCode(t *testing.T, stderr string) string {
	t.Helper()
	m := MustDecodeJSON(t, stderr)
	e, _ := m["error"].(map[string]any)
	code, _ := e["code"].(string)
	return code
}
