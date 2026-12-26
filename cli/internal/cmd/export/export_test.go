package export

import (
	"bytes"
	"encoding/json"
	"errors"
	"io"
	"net/http"
	"net/http/httptest"
	"net/url"
	"os"
	"path/filepath"
	"strings"
	"sync"
	"testing"

	"github.com/Extra2001/renojot/cli/internal/core"
	"github.com/spf13/cobra"
)

func setupExport(t *testing.T, serverURL string) (*core.App, *cobra.Command, *bytes.Buffer, *bytes.Buffer) {
	t.Helper()
	app := core.NewApp()
	var out, errOut bytes.Buffer
	app.Out = &out
	app.Err = &errOut
	app.In = strings.NewReader("")
	cmd := New(app)
	cmd.SilenceUsage = true
	cmd.SilenceErrors = true
	core.AddGlobalFlags(cmd, app)
	cfgPath := filepath.Join(t.TempDir(), "config.json")
	if err := core.SaveConfig(cfgPath, core.Config{Server: serverURL, Token: "tok_test"}); err != nil {
		t.Fatalf("保存测试配置失败: %v", err)
	}
	app.ConfigPath = cfgPath
	return app, cmd, &out, &errOut
}

func runExport(t *testing.T, cmd *cobra.Command, args ...string) error {
	t.Helper()
	cmd.SetArgs(args)
	return cmd.Execute()
}

func decodeJSONMap(t *testing.T, raw []byte) map[string]any {
	t.Helper()
	dec := json.NewDecoder(bytes.NewReader(raw))
	dec.UseNumber()
	var m map[string]any
	if err := dec.Decode(&m); err != nil {
		t.Fatalf("解析 JSON 失败: %v (raw=%s)", err, string(raw))
	}
	return m
}

func requireCoreError(t *testing.T, err error, wantCode string) *core.Error {
	t.Helper()
	if err == nil {
		t.Fatalf("期望错误 %s，但成功", wantCode)
	}
	var ce *core.Error
	if !errors.As(err, &ce) {
		t.Fatalf("期望 *core.Error，实际 %T: %v", err, err)
	}
	if ce.Code != wantCode {
		t.Fatalf("错误码 = %q，期望 %q（消息：%s）", ce.Code, wantCode, ce.Message)
	}
	return ce
}

func TestExportXLSXDefaultFilename(t *testing.T) {
	payload := []byte{0x50, 0x4b, 0x03, 0x04, 'x', 'l', 's', 'x'}
	var mu sync.Mutex
	var gotMethod, gotPath, gotAuth string
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		mu.Lock()
		gotMethod, gotPath, gotAuth = r.Method, r.URL.Path, r.Header.Get("Authorization")
		mu.Unlock()
		w.Header().Set("Content-Type", "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet")
		w.Header().Set("Content-Disposition", `attachment; filename="renojot-project.xlsx"`)
		_, _ = w.Write(payload)
	}))
	defer srv.Close()

	dir := t.TempDir()
	t.Chdir(dir)

	_, cmd, out, _ := setupExport(t, srv.URL)
	if err := runExport(t, cmd, "xlsx", "p1"); err != nil {
		t.Fatalf("export xlsx 失败: %v", err)
	}
	mu.Lock()
	method, path, auth := gotMethod, gotPath, gotAuth
	mu.Unlock()
	if method != http.MethodGet || path != "/api/renovation/v1/projects/p1/export/project.xlsx" {
		t.Fatalf("请求 = %s %s", method, path)
	}
	if auth != "Bearer tok_test" {
		t.Fatalf("Authorization = %q", auth)
	}

	saved := filepath.Join(dir, "renojot-project.xlsx")
	got, err := os.ReadFile(saved)
	if err != nil {
		t.Fatalf("默认文件名文件未落盘: %v", err)
	}
	if !bytes.Equal(got, payload) {
		t.Fatalf("落盘内容不一致: %v", got)
	}
	m := decodeJSONMap(t, out.Bytes())
	if m["saved"] != "renojot-project.xlsx" {
		t.Fatalf("输出 saved = %v", m["saved"])
	}
	if n, ok := m["bytes"].(json.Number); !ok || n.String() != "8" {
		t.Fatalf("输出 bytes = %v", m["bytes"])
	}
}

func TestExportOutPath(t *testing.T) {
	payload := []byte("xlsx-bytes")
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Content-Type", "application/octet-stream")
		w.Header().Set("Content-Disposition", `attachment; filename="renojot-project.xlsx"`)
		_, _ = w.Write(payload)
	}))
	defer srv.Close()

	outPath := filepath.Join(t.TempDir(), "nested", "custom.xlsx")
	_, cmd, out, _ := setupExport(t, srv.URL)
	if err := runExport(t, cmd, "xlsx", "p1", "--out", outPath); err != nil {
		t.Fatalf("export xlsx --out 失败: %v", err)
	}
	got, err := os.ReadFile(outPath)
	if err != nil {
		t.Fatalf("指定路径未落盘: %v", err)
	}
	if !bytes.Equal(got, payload) {
		t.Fatalf("落盘内容不一致: %v", got)
	}
	m := decodeJSONMap(t, out.Bytes())
	if m["saved"] != outPath {
		t.Fatalf("输出 saved = %v，期望 %s", m["saved"], outPath)
	}
}

func TestExportOutStdoutRawBytes(t *testing.T) {
	payload := []byte{0x50, 0x4b, 0x00, 0xff, 0x7f, 0x80, 'z', 'i', 'p'}
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Content-Type", "application/zip")
		w.Header().Set("Content-Disposition", `attachment; filename="renojot-archive.zip"`)
		_, _ = w.Write(payload)
	}))
	defer srv.Close()

	_, cmd, out, _ := setupExport(t, srv.URL)
	if err := runExport(t, cmd, "archive", "p1", "--out", "-"); err != nil {
		t.Fatalf("export archive --out - 失败: %v", err)
	}
	if !bytes.Equal(out.Bytes(), payload) {
		t.Fatalf("stdout 原始字节不一致: got=%v want=%v", out.Bytes(), payload)
	}
}

func TestExportStageReportQuery(t *testing.T) {
	payload := []byte("类别,阶段\n记录,水电\n")
	var mu sync.Mutex
	var queries []url.Values
	var paths []string
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		mu.Lock()
		queries = append(queries, r.URL.Query())
		paths = append(paths, r.URL.Path)
		mu.Unlock()
		w.Header().Set("Content-Type", "text/csv; charset=utf-8")
		w.Header().Set("Content-Disposition", `attachment; filename="renojot-stage-report.csv"`)
		_, _ = w.Write(payload)
	}))
	defer srv.Close()

	dir := t.TempDir()
	outPath := filepath.Join(dir, "水电.csv")
	_, cmd, _, _ := setupExport(t, srv.URL)
	if err := runExport(t, cmd, "stage-report-csv", "p1", "--stage", "水电", "--out", outPath); err != nil {
		t.Fatalf("stage-report-csv 失败: %v", err)
	}
	got, err := os.ReadFile(outPath)
	if err != nil || !bytes.Equal(got, payload) {
		t.Fatalf("阶段报告落盘失败: err=%v got=%q", err, string(got))
	}

	_, cmd2, _, _ := setupExport(t, srv.URL)
	if err := runExport(t, cmd2, "stage-report-csv", "p1", "--out", filepath.Join(dir, "all.csv")); err != nil {
		t.Fatalf("stage-report-csv 无 stage 失败: %v", err)
	}

	mu.Lock()
	defer mu.Unlock()
	if len(queries) != 2 || len(paths) != 2 {
		t.Fatalf("请求次数不正确: queries=%d paths=%d", len(queries), len(paths))
	}
	for _, p := range paths {
		if p != "/api/renovation/v1/projects/p1/export/stage-report.csv" {
			t.Fatalf("路径 = %q", p)
		}
	}
	if queries[0].Get("stageName") != "水电" {
		t.Fatalf("第一个请求 stageName = %q", queries[0].Get("stageName"))
	}
	if _, ok := queries[1]["stageName"]; ok {
		t.Fatalf("未传 --stage 不应附带 stageName: %v", queries[1])
	}
}

func TestExportErrorDoesNotWriteFile(t *testing.T) {
	cases := []struct {
		name       string
		status     int
		code       string
		message    string
		wantPath   string
		wantStatus int
	}{
		{
			name:       "archive busy 429",
			status:     http.StatusTooManyRequests,
			code:       "archive_busy",
			message:    "已有项目正在归档，请稍后再试",
			wantPath:   "/api/renovation/v1/projects/p1/export/archive.zip",
			wantStatus: http.StatusTooManyRequests,
		},
		{
			name:       "archive storage full 507",
			status:     http.StatusInsufficientStorage,
			code:       "archive_storage_full",
			message:    "临时磁盘空间不足，归档已中止",
			wantPath:   "/api/renovation/v1/projects/p1/export/archive.zip",
			wantStatus: http.StatusInsufficientStorage,
		},
		{
			name:       "items csv forbidden 403",
			status:     http.StatusForbidden,
			code:       "forbidden",
			message:    "仅家庭成员可执行该操作",
			wantPath:   "/api/renovation/v1/projects/p1/export/items.csv",
			wantStatus: http.StatusForbidden,
		},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			var mu sync.Mutex
			var gotPath string
			body := `{"code":"` + tc.code + `","message":"` + tc.message + `"}`
			srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
				mu.Lock()
				gotPath = r.URL.Path
				mu.Unlock()
				w.Header().Set("Content-Type", "application/json")
				w.WriteHeader(tc.status)
				_, _ = io.WriteString(w, body)
			}))
			defer srv.Close()

			dir := t.TempDir()
			outPath := filepath.Join(dir, "should-not-exist.bin")
			_, cmd, out, _ := setupExport(t, srv.URL)
			args := []string{"archive", "p1", "--out", outPath}
			if tc.code == "forbidden" {
				args = []string{"items-csv", "p1", "--out", outPath}
			}
			err := runExport(t, cmd, args...)
			ce := requireCoreError(t, err, tc.code)
			if ce.Status != tc.wantStatus {
				t.Fatalf("Status = %d，期望 %d", ce.Status, tc.wantStatus)
			}
			if ce.ExitCode != 1 {
				t.Fatalf("ExitCode = %d", ce.ExitCode)
			}
			mu.Lock()
			path := gotPath
			mu.Unlock()
			if path != tc.wantPath {
				t.Fatalf("请求路径 = %q，期望 %q", path, tc.wantPath)
			}
			if _, statErr := os.Stat(outPath); !errors.Is(statErr, os.ErrNotExist) {
				t.Fatalf("错误响应不应落盘，stat err = %v", statErr)
			}
			entries, err := os.ReadDir(dir)
			if err != nil {
				t.Fatalf("读取目录失败: %v", err)
			}
			if len(entries) != 0 {
				t.Fatalf("目录中不应有残留文件: %v", entries)
			}
			if out.Len() != 0 {
				t.Fatalf("错误时不应输出到 stdout: %s", out.String())
			}
		})
	}
}
