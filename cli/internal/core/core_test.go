package core

import (
	"bytes"
	"encoding/base64"
	"encoding/json"
	"errors"
	"io"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"
)

func newTestApp(t *testing.T, serverURL, token string) (*App, *bytes.Buffer, *bytes.Buffer) {
	t.Helper()
	dir := t.TempDir()
	cfgPath := filepath.Join(dir, "config.json")
	if err := SaveConfig(cfgPath, Config{Server: serverURL, Token: token, Email: "tester@example.test", UserID: "u1", UserName: "测试"}); err != nil {
		t.Fatalf("save config: %v", err)
	}
	var out, errBuf bytes.Buffer
	app := NewApp()
	app.Out = &out
	app.Err = &errBuf
	app.In = strings.NewReader("")
	app.ConfigPath = cfgPath
	app.Timeout = 5 * time.Second
	return app, &out, &errBuf
}

func TestConfigRoundTripAndPermissions(t *testing.T) {
	path := filepath.Join(t.TempDir(), "nested", "config.json")
	cfg := Config{Server: "http://example.test", Token: "tok", Email: "a@b.test", UserID: "u", UserName: "名", TokenExpires: "2027-01-01T00:00:00Z"}
	if err := SaveConfig(path, cfg); err != nil {
		t.Fatalf("save: %v", err)
	}
	info, err := os.Stat(path)
	if err != nil {
		t.Fatalf("stat: %v", err)
	}
	if perm := info.Mode().Perm(); perm != 0o600 {
		t.Fatalf("config perm = %o, want 600", perm)
	}
	loaded, err := LoadConfig(path)
	if err != nil {
		t.Fatalf("load: %v", err)
	}
	if loaded != cfg {
		t.Fatalf("loaded = %#v, want %#v", loaded, cfg)
	}
	missing, err := LoadConfig(filepath.Join(t.TempDir(), "missing.json"))
	if err != nil || missing != (Config{}) {
		t.Fatalf("missing config = %#v, %v", missing, err)
	}
	t.Setenv("RENOJOT_CONFIG", "/tmp/custom.json")
	if got := ResolveConfigPath(""); got != "/tmp/custom.json" {
		t.Fatalf("ResolveConfigPath env = %q", got)
	}
	if got := ResolveConfigPath("/flag.json"); got != "/flag.json" {
		t.Fatalf("ResolveConfigPath flag = %q", got)
	}
}

func TestTokenExpiry(t *testing.T) {
	payload, _ := json.Marshal(map[string]any{"exp": int64(1800000000)})
	token := "h." + base64.RawURLEncoding.EncodeToString(payload) + ".s"
	got := TokenExpiry(token)
	if got.Unix() != 1800000000 {
		t.Fatalf("expiry = %v", got)
	}
	if !TokenExpiry("bad").IsZero() {
		t.Fatal("bad token should have zero expiry")
	}
}

func TestWriteError(t *testing.T) {
	var buf bytes.Buffer
	code := WriteError(&buf, &Error{Code: "confirmation_required", Message: "需要确认", ExitCode: 2})
	if code != 2 {
		t.Fatalf("exit = %d, want 2", code)
	}
	var env map[string]map[string]any
	if err := json.Unmarshal(buf.Bytes(), &env); err != nil {
		t.Fatalf("json: %v", err)
	}
	if env["error"]["code"] != "confirmation_required" || env["error"]["message"] != "需要确认" {
		t.Fatalf("error envelope = %s", buf.String())
	}
	buf.Reset()
	if got := WriteError(&buf, errors.New("bad flag")); got != 2 {
		t.Fatalf("generic exit = %d", got)
	}
	if !strings.Contains(buf.String(), `"usage_error"`) {
		t.Fatalf("generic envelope = %s", buf.String())
	}
}

func TestDryRunRedactsPasswordAndSkipsNetwork(t *testing.T) {
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		t.Errorf("unexpected request %s %s", r.Method, r.URL.Path)
	}))
	defer srv.Close()
	app, out, _ := newTestApp(t, srv.URL, "tok")
	app.DryRun = true
	_, err := app.CallJSON(http.MethodPost, "/api/collections/users/auth-with-password",
		map[string]any{"identity": "me@example.test", "password": "secret"}, &CallOptions{Public: true})
	if !errors.Is(err, ErrDryRun) {
		t.Fatalf("err = %v, want ErrDryRun", err)
	}
	var payload map[string]any
	if err := json.Unmarshal(out.Bytes(), &payload); err != nil {
		t.Fatalf("dry-run json: %v (%s)", err, out.String())
	}
	if payload["dryRun"] != true || payload["method"] != "POST" {
		t.Fatalf("payload = %#v", payload)
	}
	body, _ := payload["body"].(map[string]any)
	if body["password"] != "***" || body["identity"] != "me@example.test" {
		t.Fatalf("body redaction = %#v", body)
	}
	if strings.Contains(out.String(), "secret") {
		t.Fatalf("secret leaked in dry-run: %s", out.String())
	}
}

func TestCallJSONAuthHeaderAndQuery(t *testing.T) {
	var seenAuth, seenQuery, seenMethod string
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		seenAuth = r.Header.Get("Authorization")
		seenQuery = r.URL.Query().Get("q")
		seenMethod = r.Method
		w.Header().Set("Content-Type", "application/json")
		_, _ = io.WriteString(w, `{"items":[{"id":"p1","budgetCents":9007199254740993}]}`)
	}))
	defer srv.Close()
	app, _, _ := newTestApp(t, srv.URL, "tok123")
	data, err := app.CallJSON(http.MethodGet, APIPath("projects", "p1", "records"), nil,
		&CallOptions{Query: map[string][]string{"q": {"找"}}})
	if err != nil {
		t.Fatalf("call: %v", err)
	}
	if seenAuth != "Bearer tok123" || seenQuery != "找" || seenMethod != "GET" {
		t.Fatalf("seen auth=%q query=%q method=%q", seenAuth, seenQuery, seenMethod)
	}
	m := data.(map[string]any)
	items := m["items"].([]any)
	row := items[0].(map[string]any)
	if row["budgetCents"].(json.Number).String() != "9007199254740993" {
		t.Fatalf("number not preserved: %#v", row["budgetCents"])
	}
}

func TestCallJSONAutoRefresh(t *testing.T) {
	expPayload, _ := json.Marshal(map[string]any{"exp": int64(1800000000)})
	newToken := "h." + base64.RawURLEncoding.EncodeToString(expPayload) + ".s"
	var calls []string
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		calls = append(calls, r.URL.Path+"|"+r.Header.Get("Authorization"))
		switch r.URL.Path {
		case "/api/collections/users/auth-refresh":
			if r.Header.Get("Authorization") != "Bearer old" {
				t.Errorf("refresh auth = %q", r.Header.Get("Authorization"))
			}
			_, _ = io.WriteString(w, `{"token":"`+newToken+`","record":{"id":"u1","email":"new@example.test","name":"新名"}}`)
		case "/api/renovation/v1/projects":
			if r.Header.Get("Authorization") != "Bearer "+newToken {
				w.WriteHeader(http.StatusUnauthorized)
				_, _ = io.WriteString(w, `{"status":401,"message":"expired"}`)
				return
			}
			_, _ = io.WriteString(w, `{"items":[]}`)
		default:
			t.Errorf("unexpected path %s", r.URL.Path)
		}
	}))
	defer srv.Close()
	app, _, _ := newTestApp(t, srv.URL, "old")
	data, err := app.DoJSON(http.MethodGet, "/api/renovation/v1/projects", nil)
	if err != nil {
		t.Fatalf("call: %v", err)
	}
	if len(data.(map[string]any)["items"].([]any)) != 0 {
		t.Fatal("unexpected items")
	}
	if len(calls) != 3 {
		t.Fatalf("calls = %#v", calls)
	}
	cfg, _ := LoadConfig(app.ConfigPath)
	if cfg.Token != newToken || cfg.Email != "new@example.test" || cfg.UserName != "新名" {
		t.Fatalf("config not refreshed: %#v", cfg)
	}
	if cfg.TokenExpires == "" {
		t.Fatal("token expiry not saved")
	}
	var out bytes.Buffer
	if code := WriteError(&out, &Error{Code: "x", Message: "m", ExitCode: 1}); code != 1 {
		t.Fatalf("code = %d", code)
	}
}

func TestCallJSONEnvTokenNotPersistedOnRefresh(t *testing.T) {
	expPayload, _ := json.Marshal(map[string]any{"exp": int64(1800000000)})
	newToken := "h." + base64.RawURLEncoding.EncodeToString(expPayload) + ".s"
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.URL.Path == "/api/collections/users/auth-refresh" {
			_, _ = io.WriteString(w, `{"token":"`+newToken+`","record":{"id":"u1","email":"e","name":"n"}}`)
			return
		}
		if r.Header.Get("Authorization") == "Bearer "+newToken {
			_, _ = io.WriteString(w, `{"ok":true}`)
			return
		}
		w.WriteHeader(http.StatusUnauthorized)
		_, _ = io.WriteString(w, `{"status":401,"message":"expired"}`)
	}))
	defer srv.Close()
	app, _, _ := newTestApp(t, srv.URL, "config-old")
	app.TokenFlag = "flag-old"
	if _, err := app.DoJSON(http.MethodGet, "/api/renovation/v1/health", nil); err != nil {
		t.Fatalf("call: %v", err)
	}
	cfg, _ := LoadConfig(app.ConfigPath)
	if cfg.Token != "config-old" {
		t.Fatalf("config token changed for flag source: %q", cfg.Token)
	}
}

func TestAPIErrorMapping(t *testing.T) {
	tests := []struct {
		name     string
		status   int
		body     string
		wantCode string
		wantMsg  string
	}{
		{"custom", 400, `{"code":"invalid_amount","message":"金额必须大于 0"}`, "invalid_amount", "金额必须大于 0"},
		{"pb", 404, `{"status":404,"message":"项目不存在或无权访问","data":{}}`, "http_404", "项目不存在或无权访问"},
		{"text", 502, `bad gateway`, "http_502", "bad gateway"},
	}
	for _, tc := range tests {
		t.Run(tc.name, func(t *testing.T) {
			srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
				w.WriteHeader(tc.status)
				_, _ = io.WriteString(w, tc.body)
			}))
			defer srv.Close()
			app, _, _ := newTestApp(t, srv.URL, "tok")
			_, err := app.DoJSON(http.MethodGet, "/api/renovation/v1/projects/p1", nil)
			var ce *Error
			if !errors.As(err, &ce) {
				t.Fatalf("err = %v", err)
			}
			if ce.Code != tc.wantCode || ce.Status != tc.status || ce.Message != tc.wantMsg {
				t.Fatalf("got %#v", ce)
			}
		})
	}
}

func TestCallMultipartUpload(t *testing.T) {
	var gotField, gotFile, gotContent string
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if err := r.ParseMultipartForm(1 << 20); err != nil {
			t.Errorf("parse multipart: %v", err)
			w.WriteHeader(400)
			return
		}
		gotField = r.FormValue("content")
		file, header, err := r.FormFile("files")
		if err != nil {
			t.Errorf("form file: %v", err)
			w.WriteHeader(400)
			return
		}
		defer file.Close()
		b, _ := io.ReadAll(file)
		gotFile = header.Filename
		gotContent = string(b)
		_, _ = io.WriteString(w, `{"id":"r1"}`)
	}))
	defer srv.Close()
	app, _, _ := newTestApp(t, srv.URL, "tok")
	uploadPath := filepath.Join(t.TempDir(), "photo.png")
	if err := os.WriteFile(uploadPath, []byte("pngbytes"), 0o600); err != nil {
		t.Fatal(err)
	}
	data, err := app.CallMultipart(http.MethodPost, "/api/renovation/v1/projects/p1/records",
		map[string]string{"content": "一句话"},
		[]FileUpload{{Field: "files", Name: "photo.png", Path: uploadPath, Size: 8}})
	if err != nil {
		t.Fatalf("multipart: %v", err)
	}
	if data.(map[string]any)["id"] != "r1" || gotField != "一句话" || gotFile != "photo.png" || gotContent != "pngbytes" {
		t.Fatalf("field=%q file=%q content=%q", gotField, gotFile, gotContent)
	}
}

func TestDownloadSaveDefaultAndStdout(t *testing.T) {
	content := []byte("a,b\n1,2\n")
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.URL.Path == "/api/renovation/v1/projects/p1/export/archive.zip" {
			w.WriteHeader(429)
			_, _ = io.WriteString(w, `{"code":"archive_busy","message":"正在导出"}`)
			return
		}
		w.Header().Set("Content-Type", "text/csv; charset=utf-8")
		w.Header().Set("Content-Disposition", `attachment; filename="renojot-items.csv"`)
		_, _ = w.Write(content)
	}))
	defer srv.Close()
	app, _, _ := newTestApp(t, srv.URL, "tok")
	dir := t.TempDir()
	t.Chdir(dir)
	res, err := app.Download("/api/renovation/v1/projects/p1/export/items.csv", nil, "", "fallback.csv", false)
	if err != nil {
		t.Fatalf("download: %v", err)
	}
	if res.Saved != "renojot-items.csv" || res.Bytes != int64(len(content)) {
		t.Fatalf("res = %#v", res)
	}
	saved, err := os.ReadFile(filepath.Join(dir, "renojot-items.csv"))
	if err != nil || !bytes.Equal(saved, content) {
		t.Fatalf("saved file = %q, %v", saved, err)
	}
	var stdout bytes.Buffer
	app.Out = &stdout
	res, err = app.Download("/api/renovation/v1/projects/p1/export/items.csv", nil, "-", "x.csv", false)
	if err != nil || !res.Stdout || !bytes.Equal(stdout.Bytes(), content) {
		t.Fatalf("stdout download res=%#v err=%v out=%q", res, err, stdout.String())
	}
	if _, err := app.Download("/api/renovation/v1/projects/p1/export/archive.zip", nil, "archive.zip", "archive.zip", false); err == nil {
		t.Fatal("expected archive_busy error")
	}
	var ce *Error
	_, err = app.Download("/api/renovation/v1/projects/p1/export/archive.zip", nil, "archive.zip", "archive.zip", false)
	if !errors.As(err, &ce) || ce.Code != "archive_busy" || ce.Status != 429 {
		t.Fatalf("archive error = %#v", err)
	}
	if _, statErr := os.Stat(filepath.Join(dir, "archive.zip")); !errors.Is(statErr, os.ErrNotExist) {
		t.Fatalf("archive file should not exist on error: %v", statErr)
	}
}

func TestParseJSONFlag(t *testing.T) {
	v, err := ParseJSONFlag("installments-json", `[{"label":"首款","amountCents":100000}]`)
	if err != nil {
		t.Fatalf("parse: %v", err)
	}
	arr, ok := v.([]any)
	if !ok || len(arr) != 1 {
		t.Fatalf("value = %#v", v)
	}
	if _, err := ParseJSONFlag("x", `not-json`); err == nil {
		t.Fatal("expected invalid_json")
	}
	if _, err := ParseJSONFlag("x", `{} {}`); err == nil {
		t.Fatal("expected trailing json error")
	}
}
