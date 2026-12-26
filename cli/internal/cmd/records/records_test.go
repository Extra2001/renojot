package records

import (
	"bytes"
	"encoding/json"
	"errors"
	"fmt"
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

func runRecordsCmd(t *testing.T, serverURL, stdin string, args ...string) (string, error) {
	t.Helper()
	return runRecordsCmdWithConfirm(t, serverURL, stdin, nil, args...)
}

func runRecordsCmdWithConfirm(t *testing.T, serverURL, stdin string, confirm core.ConfirmFunc, args ...string) (string, error) {
	t.Helper()
	var out, errOut bytes.Buffer
	app := core.NewApp()
	app.Out = &out
	app.Err = &errOut
	app.In = strings.NewReader(stdin)
	app.Timeout = 5 * time.Second
	app.Confirm = confirm

	cmd := New(app)
	cmd.SilenceUsage = true
	cmd.SilenceErrors = true
	core.AddGlobalFlags(cmd, app)
	app.ConfigPath = writeTestConfig(t, serverURL)
	cmd.SetArgs(args)
	err := cmd.Execute()
	return out.String(), err
}

type confirmCall struct {
	title   string
	phrase  string
	details []string
}

func recordingConfirm(calls *[]confirmCall) core.ConfirmFunc {
	return func(title, phrase string, details []string) error {
		*calls = append(*calls, confirmCall{
			title:   title,
			phrase:  phrase,
			details: append([]string(nil), details...),
		})
		return nil
	}
}

func errorExitCode(err error) int {
	if err == nil {
		return 0
	}
	var buf bytes.Buffer
	return core.WriteError(&buf, err)
}

func requireDetailsContain(t *testing.T, details []string, wants ...string) {
	t.Helper()
	joined := strings.Join(details, "\n")
	for _, want := range wants {
		if !strings.Contains(joined, want) {
			t.Errorf("confirmation details missing %q:\n%s", want, joined)
		}
	}
}

func decodeJSONMap(t *testing.T, raw string) map[string]any {
	t.Helper()
	var m map[string]any
	if err := json.Unmarshal([]byte(raw), &m); err != nil {
		t.Fatalf("decode JSON %q: %v", raw, err)
	}
	return m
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

func TestRecordsListQueryAndAuth(t *testing.T) {
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.Method != http.MethodGet || r.URL.Path != "/api/renovation/v1/projects/p1/records" {
			t.Errorf("unexpected request: %s %s", r.Method, r.URL.Path)
		}
		if got := r.Header.Get("Authorization"); got != "Bearer cli-token" {
			t.Errorf("Authorization = %q, want Bearer cli-token", got)
		}
		q := r.URL.Query()
		want := map[string]string{
			"visibility": "shared",
			"createdBy":  "u1",
			"roomName":   "客厅",
			"wallLabel":  "东墙",
			"stageName":  "水电",
			"q":          "插座",
			"limit":      "20",
		}
		for k, v := range want {
			if got := q.Get(k); got != v {
				t.Errorf("query %s = %q, want %q", k, got, v)
			}
		}
		if len(q) != len(want) {
			t.Errorf("query keys = %v, want only %d keys", q, len(want))
		}
		w.Header().Set("Content-Type", "application/json")
		_, _ = io.WriteString(w, `{"items":[]}`)
	}))
	defer srv.Close()

	out, err := runRecordsCmd(t, srv.URL, "", "list", "p1",
		"--visibility", "shared", "--created-by", "u1", "--room", "客厅",
		"--wall", "东墙", "--stage", "水电", "--q", "插座", "--limit", "20")
	if err != nil {
		t.Fatalf("list failed: %v", err)
	}
	m := decodeJSONMap(t, out)
	if _, ok := m["items"]; !ok {
		t.Fatalf("stdout missing items: %s", out)
	}
}

func TestRecordsListOmitsEmptyAndNonPositiveQuery(t *testing.T) {
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if got := r.URL.RawQuery; got != "" {
			t.Errorf("RawQuery = %q, want empty", got)
		}
		w.Header().Set("Content-Type", "application/json")
		_, _ = io.WriteString(w, `{"items":[]}`)
	}))
	defer srv.Close()

	if _, err := runRecordsCmd(t, srv.URL, "", "list", "p1", "--visibility", "  ", "--limit", "0"); err != nil {
		t.Fatalf("list failed: %v", err)
	}
}

func TestRecordsGet(t *testing.T) {
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.Method != http.MethodGet || r.URL.Path != "/api/renovation/v1/projects/p1/records/r1" {
			t.Errorf("unexpected request: %s %s", r.Method, r.URL.Path)
		}
		w.Header().Set("Content-Type", "application/json")
		_, _ = io.WriteString(w, `{"id":"r1","content":"hello"}`)
	}))
	defer srv.Close()

	out, err := runRecordsCmd(t, srv.URL, "", "get", "p1", "r1")
	if err != nil {
		t.Fatalf("get failed: %v", err)
	}
	if m := decodeJSONMap(t, out); m["id"] != "r1" {
		t.Fatalf("unexpected output: %s", out)
	}
}

func TestRecordsCreateJSON(t *testing.T) {
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.Method != http.MethodPost || r.URL.Path != "/api/renovation/v1/projects/p1/records" {
			t.Errorf("unexpected request: %s %s", r.Method, r.URL.Path)
		}
		if ct := r.Header.Get("Content-Type"); !strings.HasPrefix(ct, "application/json") {
			t.Errorf("Content-Type = %q, want application/json", ct)
		}
		var body map[string]any
		if err := json.NewDecoder(r.Body).Decode(&body); err != nil {
			t.Fatalf("decode body: %v", err)
		}
		want := map[string]string{
			"content":    "hello",
			"roomName":   "厨房",
			"visibility": "shared",
			"clientOpId": "op1",
		}
		for k, v := range want {
			if got, _ := body[k].(string); got != v {
				t.Errorf("body %s = %v, want %q", k, body[k], v)
			}
		}
		for _, k := range []string{"wallLabel", "stageName"} {
			if _, ok := body[k]; ok {
				t.Errorf("body unexpectedly contains unchanged field %s: %v", k, body)
			}
		}
		w.Header().Set("Content-Type", "application/json")
		w.WriteHeader(http.StatusCreated)
		_, _ = io.WriteString(w, `{"id":"r_new","revision":1}`)
	}))
	defer srv.Close()

	out, err := runRecordsCmd(t, srv.URL, "", "create", "p1",
		"--content", "hello", "--room", "厨房", "--visibility", "shared", "--client-op-id", "op1")
	if err != nil {
		t.Fatalf("create failed: %v", err)
	}
	if m := decodeJSONMap(t, out); m["id"] != "r_new" {
		t.Fatalf("unexpected output: %s", out)
	}
}

func TestRecordsCreateDryRun(t *testing.T) {
	var requests atomic.Int32
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		requests.Add(1)
		w.Header().Set("Content-Type", "application/json")
		_, _ = io.WriteString(w, `{}`)
	}))
	defer srv.Close()

	out, err := runRecordsCmd(t, srv.URL, "", "create", "p1", "--content", "hi", "--dry-run")
	if !errors.Is(err, core.ErrDryRun) {
		t.Fatalf("expected core.ErrDryRun, got %v", err)
	}
	if requests.Load() != 0 {
		t.Fatalf("dry-run sent %d requests, want 0", requests.Load())
	}
	m := decodeJSONMap(t, out)
	if dry, _ := m["dryRun"].(bool); !dry {
		t.Fatalf("dry-run output not dryRun: %s", out)
	}
	body, ok := m["body"].(map[string]any)
	if !ok || body["content"] != "hi" {
		t.Fatalf("dry-run body mismatch: %s", out)
	}
}

func TestRecordsCreateMultipart(t *testing.T) {
	dir := t.TempDir()
	filePath := filepath.Join(dir, "sample.png")
	fileBytes := []byte("png-bytes")
	if err := os.WriteFile(filePath, fileBytes, 0o600); err != nil {
		t.Fatalf("write file: %v", err)
	}

	type captured struct {
		fields map[string]string
		names  []string
		data   []byte
	}
	capturedCh := make(chan captured, 1)
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.Method != http.MethodPost || r.URL.Path != "/api/renovation/v1/projects/p1/records" {
			t.Errorf("unexpected request: %s %s", r.Method, r.URL.Path)
		}
		if ct := r.Header.Get("Content-Type"); !strings.HasPrefix(ct, "multipart/form-data") {
			t.Errorf("Content-Type = %q, want multipart/form-data", ct)
		}
		if err := r.ParseMultipartForm(32 << 20); err != nil {
			http.Error(w, err.Error(), http.StatusBadRequest)
			return
		}
		c := captured{fields: map[string]string{}}
		for k, v := range r.MultipartForm.Value {
			c.fields[k] = strings.Join(v, ",")
		}
		for _, fh := range r.MultipartForm.File["files"] {
			c.names = append(c.names, fh.Filename)
			f, err := fh.Open()
			if err != nil {
				t.Errorf("open upload: %v", err)
				continue
			}
			b, _ := io.ReadAll(f)
			_ = f.Close()
			c.data = b
		}
		capturedCh <- c
		w.Header().Set("Content-Type", "application/json")
		w.WriteHeader(http.StatusCreated)
		_, _ = io.WriteString(w, `{"id":"r_mp","revision":1}`)
	}))
	defer srv.Close()

	out, err := runRecordsCmd(t, srv.URL, "", "create", "p1",
		"--content", "照片记录", "--room", "客厅", "--file", filePath)
	if err != nil {
		t.Fatalf("create multipart failed: %v", err)
	}
	if m := decodeJSONMap(t, out); m["id"] != "r_mp" {
		t.Fatalf("unexpected output: %s", out)
	}
	c := <-capturedCh
	if c.fields["content"] != "照片记录" || c.fields["roomName"] != "客厅" {
		t.Fatalf("multipart fields = %v", c.fields)
	}
	if _, ok := c.fields["wallLabel"]; ok {
		t.Fatalf("multipart unexpectedly contains wallLabel: %v", c.fields)
	}
	if len(c.names) != 1 || c.names[0] != "sample.png" {
		t.Fatalf("multipart file names = %v, want [sample.png]", c.names)
	}
	if !bytes.Equal(c.data, fileBytes) {
		t.Fatalf("multipart file data = %q, want %q", c.data, fileBytes)
	}
}

func TestRecordsCreateMultipartFromStdin(t *testing.T) {
	nameCh := make(chan string, 1)
	dataCh := make(chan []byte, 1)
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if err := r.ParseMultipartForm(32 << 20); err != nil {
			http.Error(w, err.Error(), http.StatusBadRequest)
			return
		}
		fhs := r.MultipartForm.File["files"]
		if len(fhs) == 0 {
			http.Error(w, "missing files field", http.StatusBadRequest)
			return
		}
		nameCh <- fhs[0].Filename
		f, _ := fhs[0].Open()
		b, _ := io.ReadAll(f)
		_ = f.Close()
		dataCh <- b
		w.Header().Set("Content-Type", "application/json")
		w.WriteHeader(http.StatusCreated)
		_, _ = io.WriteString(w, `{"id":"r_stdin"}`)
	}))
	defer srv.Close()

	if _, err := runRecordsCmd(t, srv.URL, "stdin-bytes", "create", "p1", "--file", "-"); err != nil {
		t.Fatalf("create multipart stdin failed: %v", err)
	}
	if name := <-nameCh; name != "upload.bin" {
		t.Fatalf("stdin upload name = %q, want upload.bin", name)
	}
	if data := <-dataCh; string(data) != "stdin-bytes" {
		t.Fatalf("stdin upload data = %q, want stdin-bytes", data)
	}
}

func TestRecordsUpdateOnlyChangedFields(t *testing.T) {
	bodyCh := make(chan map[string]any, 1)
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.Method != http.MethodPatch || r.URL.Path != "/api/renovation/v1/projects/p1/records/r1" {
			t.Errorf("unexpected request: %s %s", r.Method, r.URL.Path)
		}
		var body map[string]any
		if err := json.NewDecoder(r.Body).Decode(&body); err != nil {
			t.Fatalf("decode update body: %v", err)
		}
		bodyCh <- body
		w.Header().Set("Content-Type", "application/json")
		_, _ = io.WriteString(w, `{"id":"r1","revision":4}`)
	}))
	defer srv.Close()

	out, err := runRecordsCmd(t, srv.URL, "", "update", "p1", "r1",
		"--expected-revision", "3", "--content", "", "--visibility", "family")
	if err != nil {
		t.Fatalf("update failed: %v", err)
	}
	if m := decodeJSONMap(t, out); m["revision"] != float64(4) {
		t.Fatalf("unexpected output: %s", out)
	}
	body := <-bodyCh
	if got, _ := body["expectedRevision"].(float64); got != 3 {
		t.Fatalf("expectedRevision = %v, want 3", body["expectedRevision"])
	}
	content, ok := body["content"]
	if !ok || content != "" {
		t.Fatalf("content = %v (present=%v), want empty string", content, ok)
	}
	if body["visibility"] != "family" {
		t.Fatalf("visibility = %v, want family", body["visibility"])
	}
	for _, k := range []string{"appendNote", "roomName", "wallLabel", "stageName"} {
		if _, ok := body[k]; ok {
			t.Fatalf("body unexpectedly contains unchanged field %s: %v", k, body)
		}
	}
}

func TestRecordsUpdateMissingExpectedRevision(t *testing.T) {
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		t.Errorf("unexpected request: %s %s", r.Method, r.URL.Path)
	}))
	defer srv.Close()

	_, err := runRecordsCmd(t, srv.URL, "", "update", "p1", "r1", "--content", "x")
	requireCoreError(t, err, "missing_flag", 0)
}

func TestRecordsDeleteRequiresConfirmation(t *testing.T) {
	var getCount, deleteCount, totalCount atomic.Int32
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		totalCount.Add(1)
		w.Header().Set("Content-Type", "application/json")
		switch {
		case r.Method == http.MethodGet && r.URL.Path == "/api/renovation/v1/projects/p1/records/r1":
			getCount.Add(1)
			_, _ = io.WriteString(w, `{"id":"r1","content":"客厅空鼓","roomName":"客厅","stageName":"水电","attachments":[{"id":"att1"},{"id":"att2"}]}`)
		case r.Method == http.MethodDelete && r.URL.Path == "/api/renovation/v1/projects/p1/records/r1":
			deleteCount.Add(1)
			_, _ = io.WriteString(w, `{"deletedId":"r1"}`)
		default:
			t.Errorf("unexpected request: %s %s", r.Method, r.URL.Path)
			w.WriteHeader(http.StatusNotFound)
		}
	}))
	defer srv.Close()

	// (a) Non-interactive terminal without a confirm hook must be rejected with exit code 2
	// and must not send the DELETE (the target GET is allowed).
	_, err := runRecordsCmd(t, srv.URL, "", "delete", "p1", "r1")
	ce := requireCoreError(t, err, "confirmation_required", 0)
	if ce.ExitCode != 2 {
		t.Fatalf("exit code = %d, want 2", ce.ExitCode)
	}
	if deleteCount.Load() != 0 {
		t.Fatalf("sent %d DELETE requests without confirmation", deleteCount.Load())
	}
	if getCount.Load() != 1 {
		t.Fatalf("GET count = %d, want 1 before confirmation", getCount.Load())
	}

	// (b) --yes is no longer a valid flag: unknown flag, exit code 2, no request sent.
	before := totalCount.Load()
	_, err = runRecordsCmd(t, srv.URL, "", "delete", "p1", "r1", "--yes")
	if err == nil || !strings.Contains(err.Error(), "unknown flag") {
		t.Fatalf("delete --yes err = %v, want unknown flag", err)
	}
	if code := errorExitCode(err); code != 2 {
		t.Fatalf("delete --yes exit code = %d, want 2", code)
	}
	if totalCount.Load() != before {
		t.Fatalf("delete --yes sent %d requests, want 0", totalCount.Load()-before)
	}

	// (d) Successful confirmation records title/phrase/details containing target and impact.
	var calls []confirmCall
	out, err := runRecordsCmdWithConfirm(t, srv.URL, "", recordingConfirm(&calls), "delete", "p1", "r1")
	if err != nil {
		t.Fatalf("delete with confirmation failed: %v", err)
	}
	if m := decodeJSONMap(t, out); m["deletedId"] != "r1" {
		t.Fatalf("unexpected output: %s", out)
	}
	if deleteCount.Load() != 1 {
		t.Fatalf("DELETE requests = %d, want 1", deleteCount.Load())
	}
	if len(calls) != 1 {
		t.Fatalf("confirm calls = %d, want 1", len(calls))
	}
	if calls[0].title != "删除现场记录" {
		t.Fatalf("confirm title = %q, want 删除现场记录", calls[0].title)
	}
	if calls[0].phrase != "DELETE" {
		t.Fatalf("confirm phrase = %q, want DELETE", calls[0].phrase)
	}
	requireDetailsContain(t, calls[0].details,
		"项目: p1",
		"记录: r1",
		"客厅空鼓",
		"房间: 客厅",
		"阶段: 水电",
		"附件",
		"将永久删除该记录及其 2 个附件，不可恢复",
	)
}

func TestRecordsDeleteAttachmentRequiresConfirmation(t *testing.T) {
	var getCount, deleteCount, totalCount atomic.Int32
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		totalCount.Add(1)
		w.Header().Set("Content-Type", "application/json")
		switch {
		case r.Method == http.MethodGet && r.URL.Path == "/api/renovation/v1/projects/p1/records/r1":
			getCount.Add(1)
			_, _ = io.WriteString(w, `{"id":"r1","content":"现场照片","attachments":[{"id":"att1","originalName":"site.jpg","fileName":"stored.jpg","sizeBytes":1234},{"id":"att2","originalName":"detail.png","sizeBytes":2048}]}`)
		case r.Method == http.MethodDelete && r.URL.Path == "/api/renovation/v1/projects/p1/records/r1/attachments/att1":
			deleteCount.Add(1)
			_, _ = io.WriteString(w, `{"id":"r1","revision":2}`)
		default:
			t.Errorf("unexpected request: %s %s", r.Method, r.URL.Path)
			w.WriteHeader(http.StatusNotFound)
		}
	}))
	defer srv.Close()

	// (a) Non-interactive terminal without a confirm hook must be rejected with exit code 2
	// and must not send the DELETE (the parent record GET is allowed).
	_, err := runRecordsCmd(t, srv.URL, "", "delete-attachment", "p1", "r1", "att1")
	ce := requireCoreError(t, err, "confirmation_required", 0)
	if ce.ExitCode != 2 {
		t.Fatalf("exit code = %d, want 2", ce.ExitCode)
	}
	if deleteCount.Load() != 0 {
		t.Fatalf("sent %d DELETE requests without confirmation", deleteCount.Load())
	}
	if getCount.Load() != 1 {
		t.Fatalf("GET count = %d, want 1 before confirmation", getCount.Load())
	}

	// (b) --yes is no longer a valid flag: unknown flag, exit code 2, no request sent.
	before := totalCount.Load()
	_, err = runRecordsCmd(t, srv.URL, "", "delete-attachment", "p1", "r1", "att1", "--yes")
	if err == nil || !strings.Contains(err.Error(), "unknown flag") {
		t.Fatalf("delete-attachment --yes err = %v, want unknown flag", err)
	}
	if code := errorExitCode(err); code != 2 {
		t.Fatalf("delete-attachment --yes exit code = %d, want 2", code)
	}
	if totalCount.Load() != before {
		t.Fatalf("delete-attachment --yes sent %d requests, want 0", totalCount.Load()-before)
	}

	// (d) Successful confirmation records title/phrase/details containing target and impact.
	var calls []confirmCall
	out, err := runRecordsCmdWithConfirm(t, srv.URL, "", recordingConfirm(&calls),
		"delete-attachment", "p1", "r1", "att1")
	if err != nil {
		t.Fatalf("delete-attachment with confirmation failed: %v", err)
	}
	if m := decodeJSONMap(t, out); m["id"] != "r1" {
		t.Fatalf("unexpected output: %s", out)
	}
	if deleteCount.Load() != 1 {
		t.Fatalf("DELETE requests = %d, want 1", deleteCount.Load())
	}
	if len(calls) != 1 {
		t.Fatalf("confirm calls = %d, want 1", len(calls))
	}
	if calls[0].title != "删除记录附件" {
		t.Fatalf("confirm title = %q, want 删除记录附件", calls[0].title)
	}
	if calls[0].phrase != "DELETE" {
		t.Fatalf("confirm phrase = %q, want DELETE", calls[0].phrase)
	}
	requireDetailsContain(t, calls[0].details,
		"项目: p1",
		"记录: r1",
		"附件: att1",
		"文件名: site.jpg",
		"1234",
		"将永久删除该附件，不可恢复，记录修订号递增",
	)
}

func TestRecordsDeleteDryRunSkipsGetAndConfirm(t *testing.T) {
	t.Run("delete", func(t *testing.T) {
		var requests atomic.Int32
		srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
			requests.Add(1)
			w.Header().Set("Content-Type", "application/json")
			_, _ = io.WriteString(w, `{}`)
		}))
		defer srv.Close()

		out, err := runRecordsCmd(t, srv.URL, "", "delete", "p1", "r1", "--dry-run")
		if !errors.Is(err, core.ErrDryRun) {
			t.Fatalf("expected core.ErrDryRun, got %v", err)
		}
		if requests.Load() != 0 {
			t.Fatalf("dry-run sent %d requests, want 0", requests.Load())
		}
		m := decodeJSONMap(t, out)
		if dry, _ := m["dryRun"].(bool); !dry {
			t.Fatalf("dry-run output not dryRun: %s", out)
		}
		if m["method"] != http.MethodDelete {
			t.Fatalf("dry-run method = %v, want DELETE", m["method"])
		}
		if url, _ := m["url"].(string); !strings.HasSuffix(url, "/api/renovation/v1/projects/p1/records/r1") {
			t.Fatalf("dry-run url = %q", url)
		}
	})

	t.Run("delete-attachment", func(t *testing.T) {
		var requests atomic.Int32
		srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
			requests.Add(1)
			w.Header().Set("Content-Type", "application/json")
			_, _ = io.WriteString(w, `{}`)
		}))
		defer srv.Close()

		out, err := runRecordsCmd(t, srv.URL, "", "delete-attachment", "p1", "r1", "att1", "--dry-run")
		if !errors.Is(err, core.ErrDryRun) {
			t.Fatalf("expected core.ErrDryRun, got %v", err)
		}
		if requests.Load() != 0 {
			t.Fatalf("dry-run sent %d requests, want 0", requests.Load())
		}
		m := decodeJSONMap(t, out)
		if dry, _ := m["dryRun"].(bool); !dry {
			t.Fatalf("dry-run output not dryRun: %s", out)
		}
		if m["method"] != http.MethodDelete {
			t.Fatalf("dry-run method = %v, want DELETE", m["method"])
		}
		if url, _ := m["url"].(string); !strings.HasSuffix(url, "/api/renovation/v1/projects/p1/records/r1/attachments/att1") {
			t.Fatalf("dry-run url = %q", url)
		}
	})
}

func TestRecordsAddAttachmentsRequiresFile(t *testing.T) {
	var requests atomic.Int32
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		requests.Add(1)
		w.Header().Set("Content-Type", "application/json")
		_, _ = io.WriteString(w, `{}`)
	}))
	defer srv.Close()

	_, err := runRecordsCmd(t, srv.URL, "", "add-attachments", "p1", "r1")
	requireCoreError(t, err, "missing_file", 0)
	if requests.Load() != 0 {
		t.Fatalf("sent %d requests without --file", requests.Load())
	}
}

func TestRecordsAddAttachmentsMultipart(t *testing.T) {
	dir := t.TempDir()
	filePath := filepath.Join(dir, "detail.jpg")
	if err := os.WriteFile(filePath, []byte("jpg-bytes"), 0o600); err != nil {
		t.Fatalf("write file: %v", err)
	}
	type captured struct {
		fields map[string]string
		names  []string
	}
	capturedCh := make(chan captured, 1)
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.Method != http.MethodPost || r.URL.Path != "/api/renovation/v1/projects/p1/records/r1/attachments" {
			t.Errorf("unexpected request: %s %s", r.Method, r.URL.Path)
		}
		if err := r.ParseMultipartForm(32 << 20); err != nil {
			http.Error(w, err.Error(), http.StatusBadRequest)
			return
		}
		c := captured{fields: map[string]string{}}
		for k, v := range r.MultipartForm.Value {
			c.fields[k] = strings.Join(v, ",")
		}
		for _, fh := range r.MultipartForm.File["files"] {
			c.names = append(c.names, fh.Filename)
		}
		capturedCh <- c
		w.Header().Set("Content-Type", "application/json")
		w.WriteHeader(http.StatusCreated)
		_, _ = io.WriteString(w, `{"id":"r1","revision":2}`)
	}))
	defer srv.Close()

	out, err := runRecordsCmd(t, srv.URL, "", "add-attachments", "p1", "r1",
		"--file", filePath, "--client-op-id", "op9")
	if err != nil {
		t.Fatalf("add-attachments failed: %v", err)
	}
	if m := decodeJSONMap(t, out); m["id"] != "r1" {
		t.Fatalf("unexpected output: %s", out)
	}
	c := <-capturedCh
	if c.fields["clientOpId"] != "op9" {
		t.Fatalf("multipart fields = %v", c.fields)
	}
	if len(c.names) != 1 || c.names[0] != "detail.jpg" {
		t.Fatalf("multipart file names = %v", c.names)
	}
}

func TestRecordsServerErrorMapping(t *testing.T) {
	t.Run("empty_record 400", func(t *testing.T) {
		srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
			w.Header().Set("Content-Type", "application/json")
			w.WriteHeader(http.StatusBadRequest)
			_, _ = io.WriteString(w, `{"code":"empty_record","message":"请填写一句话或至少选择一张照片"}`)
		}))
		defer srv.Close()

		_, err := runRecordsCmd(t, srv.URL, "", "create", "p1")
		ce := requireCoreError(t, err, "empty_record", http.StatusBadRequest)
		if ce.Message != "请填写一句话或至少选择一张照片" {
			t.Fatalf("message = %q", ce.Message)
		}
	})

	t.Run("revision_conflict 409 with details", func(t *testing.T) {
		srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
			w.Header().Set("Content-Type", "application/json")
			w.WriteHeader(http.StatusConflict)
			_, _ = io.WriteString(w, `{"code":"revision_conflict","message":"记录已被其他成员更新，请确认最新内容后再保存","latest":{"id":"r1","revision":2}}`)
		}))
		defer srv.Close()

		_, err := runRecordsCmd(t, srv.URL, "", "update", "p1", "r1", "--expected-revision", "1", "--content", "x")
		ce := requireCoreError(t, err, "revision_conflict", http.StatusConflict)
		details, ok := ce.Details.(map[string]any)
		if !ok {
			t.Fatalf("details = %#v, want map", ce.Details)
		}
		latest, ok := details["latest"].(map[string]any)
		if !ok || latest["id"] != "r1" {
			t.Fatalf("details.latest = %#v", details["latest"])
		}
	})

	t.Run("guest forbidden 403", func(t *testing.T) {
		srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
			w.Header().Set("Content-Type", "application/json")
			w.WriteHeader(http.StatusForbidden)
			_, _ = fmt.Fprint(w, `{"code":"forbidden","message":"访客仅可查看共享施工内容，不能新增记录"}`)
		}))
		defer srv.Close()

		_, err := runRecordsCmd(t, srv.URL, "", "create", "p1", "--content", "x")
		requireCoreError(t, err, "forbidden", http.StatusForbidden)
	})
}
