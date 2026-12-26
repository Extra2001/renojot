package files

import (
	"bytes"
	"encoding/json"
	"errors"
	"io"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"strings"
	"sync/atomic"
	"testing"
	"time"

	"github.com/Extra2001/renojot/cli/internal/core"
)

func writeTestConfig(t *testing.T, serverURL string) string {
	t.Helper()
	path := filepath.Join(t.TempDir(), "config.json")
	data, err := json.Marshal(core.Config{Server: serverURL, Token: "cli-token"})
	if err != nil {
		t.Fatalf("marshal config: %v", err)
	}
	if err := os.WriteFile(path, data, 0o600); err != nil {
		t.Fatalf("write config: %v", err)
	}
	return path
}

func runFilesCmd(t *testing.T, serverURL string, args ...string) (string, error) {
	t.Helper()
	var out, errOut bytes.Buffer
	app := core.NewApp()
	app.Out = &out
	app.Err = &errOut
	app.In = strings.NewReader("")
	app.Timeout = 5 * time.Second

	cmd := New(app)
	cmd.SilenceUsage = true
	cmd.SilenceErrors = true
	core.AddGlobalFlags(cmd, app)
	app.ConfigPath = writeTestConfig(t, serverURL)
	cmd.SetArgs(args)
	err := cmd.Execute()
	return out.String(), err
}

func requireCoreError(t *testing.T, err error, code string, status int) *core.Error {
	t.Helper()
	if err == nil {
		t.Fatalf("expected error %s, got nil", code)
	}
	var ce *core.Error
	if !errors.As(err, &ce) {
		t.Fatalf("expected *core.Error, got %T: %v", err, err)
	}
	if ce.Code != code {
		t.Fatalf("error code = %q, want %q (message: %s)", ce.Code, code, ce.Message)
	}
	if status != 0 && ce.Status != status {
		t.Fatalf("error status = %d, want %d", ce.Status, status)
	}
	return ce
}

func TestFilesToken(t *testing.T) {
	var requests atomic.Int32
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		requests.Add(1)
		if r.Method != http.MethodPost || r.URL.Path != "/api/files/token" {
			t.Errorf("unexpected request: %s %s", r.Method, r.URL.Path)
		}
		if got := r.Header.Get("Authorization"); got != "Bearer cli-token" {
			t.Errorf("Authorization = %q, want Bearer cli-token", got)
		}
		w.Header().Set("Content-Type", "application/json")
		_, _ = io.WriteString(w, `{"token":"ft_abc"}`)
	}))
	defer srv.Close()

	out, err := runFilesCmd(t, srv.URL, "token")
	if err != nil {
		t.Fatalf("files token failed: %v", err)
	}
	var m map[string]any
	if err := json.Unmarshal([]byte(out), &m); err != nil {
		t.Fatalf("decode output %q: %v", out, err)
	}
	if m["token"] != "ft_abc" {
		t.Fatalf("token = %v, want ft_abc", m["token"])
	}

	// --dry-run 不应跳过内部令牌请求。
	before := requests.Load()
	out, err = runFilesCmd(t, srv.URL, "token", "--dry-run")
	if err != nil {
		t.Fatalf("files token --dry-run failed: %v", err)
	}
	if requests.Load() != before+1 {
		t.Fatalf("files token --dry-run requests = %d, want %d", requests.Load(), before+1)
	}
	if !strings.Contains(out, `"token"`) {
		t.Fatalf("unexpected dry-run output: %s", out)
	}
}

func TestFilesDownloadSavesWithContentDisposition(t *testing.T) {
	t.Chdir(t.TempDir())
	payload := []byte("binary-file-bytes")
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		switch {
		case r.Method == http.MethodPost && r.URL.Path == "/api/files/token":
			w.Header().Set("Content-Type", "application/json")
			_, _ = io.WriteString(w, `{"token":"ft_abc"}`)
		case r.Method == http.MethodGet && r.URL.Path == "/api/files/coll1/rec1/stored.png":
			if got := r.URL.Query().Get("token"); got != "ft_abc" {
				t.Errorf("token query = %q, want ft_abc", got)
			}
			if got := r.URL.Query().Get("thumb"); got != "" {
				t.Errorf("thumb query = %q, want empty", got)
			}
			w.Header().Set("Content-Type", "image/png")
			w.Header().Set("Content-Disposition", `attachment; filename="server-name.png"`)
			_, _ = w.Write(payload)
		default:
			t.Errorf("unexpected request: %s %s", r.Method, r.URL.Path)
			http.NotFound(w, r)
		}
	}))
	defer srv.Close()

	out, err := runFilesCmd(t, srv.URL, "download",
		"--collection-id", "coll1", "--record-id", "rec1", "--file-name", "stored.png")
	if err != nil {
		t.Fatalf("download failed: %v", err)
	}
	var res map[string]any
	if err := json.Unmarshal([]byte(out), &res); err != nil {
		t.Fatalf("decode output %q: %v", out, err)
	}
	if res["saved"] != "server-name.png" {
		t.Fatalf("saved = %v, want server-name.png", res["saved"])
	}
	if int(res["bytes"].(float64)) != len(payload) {
		t.Fatalf("bytes = %v, want %d", res["bytes"], len(payload))
	}
	if res["contentType"] != "image/png" {
		t.Fatalf("contentType = %v, want image/png", res["contentType"])
	}
	saved, err := os.ReadFile("server-name.png")
	if err != nil {
		t.Fatalf("read saved file: %v", err)
	}
	if !bytes.Equal(saved, payload) {
		t.Fatalf("saved bytes = %q, want %q", saved, payload)
	}
}

func TestFilesDownloadToStdout(t *testing.T) {
	payload := []byte{0x00, 0x01, 0x02, 'p', 'n', 'g'}
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		switch {
		case r.Method == http.MethodPost && r.URL.Path == "/api/files/token":
			w.Header().Set("Content-Type", "application/json")
			_, _ = io.WriteString(w, `{"token":"ft_abc"}`)
		case r.Method == http.MethodGet && r.URL.Path == "/api/files/coll1/rec1/stored.png":
			if got := r.URL.Query().Get("token"); got != "ft_abc" {
				t.Errorf("token query = %q, want ft_abc", got)
			}
			if got := r.URL.Query().Get("thumb"); got != "320x320" {
				t.Errorf("thumb query = %q, want 320x320", got)
			}
			w.Header().Set("Content-Type", "image/png")
			_, _ = w.Write(payload)
		default:
			t.Errorf("unexpected request: %s %s", r.Method, r.URL.Path)
			http.NotFound(w, r)
		}
	}))
	defer srv.Close()

	out, err := runFilesCmd(t, srv.URL, "download",
		"--collection-id", "coll1", "--record-id", "rec1", "--file-name", "stored.png",
		"--out", "-", "--thumb", "320x320")
	if err != nil {
		t.Fatalf("download --out - failed: %v", err)
	}
	if !bytes.Equal([]byte(out), payload) {
		t.Fatalf("stdout = %v, want raw file bytes %v", []byte(out), payload)
	}
}

func TestFilesDownloadOutPath(t *testing.T) {
	target := filepath.Join(t.TempDir(), "nested", "out.bin")
	payload := []byte("saved-to-out")
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		switch {
		case r.Method == http.MethodPost && r.URL.Path == "/api/files/token":
			w.Header().Set("Content-Type", "application/json")
			_, _ = io.WriteString(w, `{"token":"ft_abc"}`)
		case r.Method == http.MethodGet && r.URL.Path == "/api/files/coll1/rec1/stored.png":
			w.Header().Set("Content-Type", "application/octet-stream")
			_, _ = w.Write(payload)
		default:
			t.Errorf("unexpected request: %s %s", r.Method, r.URL.Path)
			http.NotFound(w, r)
		}
	}))
	defer srv.Close()

	out, err := runFilesCmd(t, srv.URL, "download",
		"--collection-id", "coll1", "--record-id", "rec1", "--file-name", "stored.png", "--out", target)
	if err != nil {
		t.Fatalf("download --out failed: %v", err)
	}
	var res map[string]any
	if err := json.Unmarshal([]byte(out), &res); err != nil {
		t.Fatalf("decode output %q: %v", out, err)
	}
	if res["saved"] != target {
		t.Fatalf("saved = %v, want %s", res["saved"], target)
	}
	data, err := os.ReadFile(target)
	if err != nil {
		t.Fatalf("read target: %v", err)
	}
	if !bytes.Equal(data, payload) {
		t.Fatalf("target bytes = %q, want %q", data, payload)
	}
}

func TestFilesDownloadInvalidTokenResponse(t *testing.T) {
	var gets atomic.Int32
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		switch {
		case r.Method == http.MethodPost && r.URL.Path == "/api/files/token":
			w.Header().Set("Content-Type", "application/json")
			_, _ = io.WriteString(w, `{}`)
		default:
			gets.Add(1)
			http.NotFound(w, r)
		}
	}))
	defer srv.Close()

	_, err := runFilesCmd(t, srv.URL, "download",
		"--collection-id", "coll1", "--record-id", "rec1", "--file-name", "stored.png")
	requireCoreError(t, err, "invalid_response", 0)
	if gets.Load() != 0 {
		t.Fatalf("download GET sent %d times after invalid token", gets.Load())
	}
}

func TestFilesDownloadServerErrorMapping(t *testing.T) {
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		switch {
		case r.Method == http.MethodPost && r.URL.Path == "/api/files/token":
			w.Header().Set("Content-Type", "application/json")
			_, _ = io.WriteString(w, `{"token":"ft_abc"}`)
		case r.Method == http.MethodGet:
			w.Header().Set("Content-Type", "application/json")
			w.WriteHeader(http.StatusNotFound)
			_, _ = io.WriteString(w, `{"code":"not_found","message":"记录不存在或无权访问"}`)
		default:
			http.NotFound(w, r)
		}
	}))
	defer srv.Close()

	_, err := runFilesCmd(t, srv.URL, "download",
		"--collection-id", "coll1", "--record-id", "rec1", "--file-name", "stored.png")
	requireCoreError(t, err, "not_found", http.StatusNotFound)
}

func TestFilesDownloadRequiresFlags(t *testing.T) {
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		t.Errorf("unexpected request: %s %s", r.Method, r.URL.Path)
	}))
	defer srv.Close()

	_, err := runFilesCmd(t, srv.URL, "download", "--collection-id", "coll1")
	requireCoreError(t, err, "missing_flag", 0)
}
