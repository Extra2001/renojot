package auth

import (
	"encoding/base64"
	"encoding/json"
	"errors"
	"io"
	"net/http"
	"os"
	"strings"
	"testing"
	"time"

	"github.com/Extra2001/renojot/cli/internal/core"
	"github.com/Extra2001/renojot/cli/internal/testutil"
	"github.com/spf13/cobra"
)

func testJWT(exp int64) string {
	payload, _ := json.Marshal(map[string]any{"exp": exp})
	return "h." + base64.RawURLEncoding.EncodeToString(payload) + ".s"
}

func TestLoginSavesSessionAndHidesToken(t *testing.T) {
	token := testJWT(1800000000)
	var seen any
	res := testutil.Run(t, New, func(w http.ResponseWriter, r *http.Request) {
		if r.Method != http.MethodPost || r.URL.Path != "/api/collections/users/auth-with-password" {
			t.Errorf("unexpected %s %s", r.Method, r.URL.Path)
		}
		if r.Header.Get("Authorization") != "" {
			t.Errorf("login should not send auth header: %q", r.Header.Get("Authorization"))
		}
		var body map[string]any
		_ = json.NewDecoder(r.Body).Decode(&body)
		seen = body
		_, _ = io.WriteString(w, `{"token":"`+token+`","record":{"id":"u9","email":"me@example.test","name":"小明"}}`)
	}, []string{"login", "me@example.test", "--password", "secret"}, &testutil.Options{NoToken: true})
	if res.Err != nil {
		t.Fatalf("login err = %v (%s)", res.Err, res.Stderr)
	}
	body := seen.(map[string]any)
	if body["identity"] != "me@example.test" || body["password"] != "secret" {
		t.Fatalf("auth body = %#v", body)
	}
	out := testutil.MustDecodeJSON(t, res.Stdout)
	if out["loggedIn"] != true {
		t.Fatalf("stdout = %s", res.Stdout)
	}
	if strings.Contains(res.Stdout, token) {
		t.Fatal("token leaked to stdout")
	}
	user := out["user"].(map[string]any)
	if user["email"] != "me@example.test" || user["name"] != "小明" {
		t.Fatalf("user = %#v", user)
	}
	cfg, err := core.LoadConfig(extractConfigPath(t, res.Stdout))
	if err != nil {
		t.Fatalf("load config: %v", err)
	}
	profile := cfg.ProfileFor(cfg.CurrentServer)
	if profile.Token != token || profile.Email != "me@example.test" || profile.UserID != "u9" || profile.UserName != "小明" {
		t.Fatalf("profile = %#v", profile)
	}
	if profile.TokenExpires != time.Unix(1800000000, 0).UTC().Format(time.RFC3339) {
		t.Fatalf("expiry = %q", profile.TokenExpires)
	}
	if cfg.CurrentServer == "" {
		t.Fatal("server not saved")
	}
	info, err := os.Stat(extractConfigPath(t, res.Stdout))
	if err != nil {
		t.Fatalf("stat config: %v", err)
	}
	if perm := info.Mode().Perm(); perm != 0o600 {
		t.Fatalf("config perm = %o", perm)
	}
}

func extractConfigPath(t *testing.T, stdout string) string {
	t.Helper()
	m := testutil.MustDecodeJSON(t, stdout)
	p, _ := m["configPath"].(string)
	if p == "" {
		t.Fatalf("configPath missing in %s", stdout)
	}
	return p
}

func TestLoginDryRunRedactsPassword(t *testing.T) {
	res := testutil.Run(t, New, func(w http.ResponseWriter, r *http.Request) {
		t.Errorf("unexpected request %s %s", r.Method, r.URL.Path)
	}, []string{"login", "me@example.test", "--password", "topsecret", "--dry-run"}, nil)
	if !errors.Is(res.Err, core.ErrDryRun) {
		t.Fatalf("err = %v, want dry run", res.Err)
	}
	if strings.Contains(res.Stdout, "topsecret") {
		t.Fatalf("password leaked: %s", res.Stdout)
	}
	out := testutil.MustDecodeJSON(t, res.Stdout)
	body, _ := out["body"].(map[string]any)
	if body["password"] != "***" {
		t.Fatalf("dry-run body = %#v", out)
	}
}

func TestLoginBadCredentials(t *testing.T) {
	res := testutil.Run(t, New, func(w http.ResponseWriter, r *http.Request) {
		w.WriteHeader(http.StatusBadRequest)
		_, _ = io.WriteString(w, `{"status":400,"message":"Failed to authenticate.","data":{}}`)
	}, []string{"login", "me@example.test", "--password", "wrong"}, &testutil.Options{NoToken: true})
	if res.Err == nil {
		t.Fatal("expected error")
	}
	if res.ExitCode != 1 {
		t.Fatalf("exit = %d", res.ExitCode)
	}
	if got := testutil.ErrorCode(t, res.Stderr); got != "http_400" {
		t.Fatalf("code = %q, stderr=%s", got, res.Stderr)
	}
}

func TestLogoutClearsTokenKeepsServer(t *testing.T) {
	res := testutil.Run(t, New, func(w http.ResponseWriter, r *http.Request) {
		t.Errorf("unexpected request %s %s", r.Method, r.URL.Path)
	}, []string{"logout"}, nil)
	if res.Err != nil {
		t.Fatalf("logout: %v", res.Err)
	}
	cfg, _ := core.LoadConfig(extractConfigPath(t, res.Stdout))
	profile := cfg.ProfileFor(cfg.CurrentServer)
	if profile.Token != "" || profile.Email != "" || profile.UserID != "" || profile.UserName != "" || profile.TokenExpires != "" {
		t.Fatalf("session not cleared: %#v", profile)
	}
	if cfg.CurrentServer == "" {
		t.Fatal("server should be preserved")
	}
}

func TestWhoamiRefreshesAndHidesToken(t *testing.T) {
	newToken := testJWT(1800000000)
	res := testutil.Run(t, New, func(w http.ResponseWriter, r *http.Request) {
		if r.URL.Path != "/api/collections/users/auth-refresh" || r.Method != http.MethodPost {
			t.Errorf("unexpected %s %s", r.Method, r.URL.Path)
		}
		if r.Header.Get("Authorization") != "Bearer test-token" {
			t.Errorf("auth = %q", r.Header.Get("Authorization"))
		}
		_, _ = io.WriteString(w, `{"token":"`+newToken+`","record":{"id":"u1","email":"me@example.test","name":"张三"}}`)
	}, []string{"whoami"}, nil)
	if res.Err != nil {
		t.Fatalf("whoami: %v (%s)", res.Err, res.Stderr)
	}
	if strings.Contains(res.Stdout, newToken) {
		t.Fatal("token leaked to stdout")
	}
	out := testutil.MustDecodeJSON(t, res.Stdout)
	user := out["user"].(map[string]any)
	if user["name"] != "张三" || out["tokenExpires"] == "" {
		t.Fatalf("stdout = %s", res.Stdout)
	}
	cfg, _ := core.LoadConfig(extractConfigPath(t, res.Stdout))
	profile := cfg.ProfileFor(cfg.CurrentServer)
	if profile.Token != newToken || profile.UserName != "张三" {
		t.Fatalf("config not refreshed: %#v", profile)
	}
}

func TestRegisterPasswordResetAndHealth(t *testing.T) {
	var paths []string
	res := testutil.Run(t, New, func(w http.ResponseWriter, r *http.Request) {
		paths = append(paths, r.Method+" "+r.URL.Path)
		if r.URL.Path == "/api/renovation/v1/auth/register" {
			if r.Header.Get("Authorization") != "" {
				t.Errorf("register should be public")
			}
			_, _ = io.WriteString(w, `{"id":"u2","email":"new@example.test","name":"新用户"}`)
			return
		}
		if r.URL.Path == "/api/renovation/v1/auth/password-reset/request" {
			_, _ = io.WriteString(w, `{"requested":true}`)
			return
		}
		t.Errorf("unexpected %s %s", r.Method, r.URL.Path)
	}, []string{"register", "--email", "new@example.test", "--name", "新用户", "--password", "Pass123456!"}, &testutil.Options{NoToken: true})
	if res.Err != nil {
		t.Fatalf("register: %v", res.Err)
	}
	res = testutil.Run(t, New, func(w http.ResponseWriter, r *http.Request) {
		paths = append(paths, r.Method+" "+r.URL.Path)
		_, _ = io.WriteString(w, `{"requested":true}`)
	}, []string{"password-reset", "--email", "new@example.test"}, &testutil.Options{NoToken: true})
	if res.Err != nil {
		t.Fatalf("password-reset: %v", res.Err)
	}
	if len(paths) != 2 || paths[0] != "POST /api/renovation/v1/auth/register" || paths[1] != "POST /api/renovation/v1/auth/password-reset/request" {
		t.Fatalf("paths = %#v", paths)
	}

	res = testutil.Run(t, func(app *core.App) *cobra.Command { return NewHealth(app) }, func(w http.ResponseWriter, r *http.Request) {
		if r.URL.Path != "/api/renovation/v1/health" || r.Method != http.MethodGet {
			t.Errorf("unexpected %s %s", r.Method, r.URL.Path)
		}
		if r.Header.Get("Authorization") != "" {
			t.Errorf("health should not send auth")
		}
		_, _ = io.WriteString(w, `{"status":"ok","version":"0.9.0-m9"}`)
	}, []string{}, &testutil.Options{NoToken: true})
	if res.Err != nil {
		t.Fatalf("health: %v", res.Err)
	}
	if testutil.MustDecodeJSON(t, res.Stdout)["status"] != "ok" {
		t.Fatalf("health stdout = %s", res.Stdout)
	}
}

func TestAuthCommandsExcludeDeleteAccount(t *testing.T) {
	cmd := New(core.NewApp())
	names := map[string]bool{}
	for _, sub := range cmd.Commands() {
		names[sub.Name()] = true
	}
	if names["delete-account"] {
		t.Fatal("delete-account subcommand should be removed")
	}
	for _, want := range []string{"login", "logout", "whoami", "register", "password-reset"} {
		if !names[want] {
			t.Fatalf("missing subcommand %q", want)
		}
	}
}
