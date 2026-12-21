package main_test

import (
	"archive/zip"
	"bytes"
	"context"
	"encoding/json"
	"io"
	"mime/multipart"
	"net/http/httptest"
	"os"
	"strconv"
	"strings"
	"testing"
	"time"

	"github.com/Extra2001/renojot/server/internal/ops"
)

func TestM6SpillQuotaRetryAndCleanup(t *testing.T) {
	ops.ResetRateLimiter()
	env := startTestEnv(t, "")
	defer env.close()
	tmp := t.TempDir()
	t.Setenv("TMPDIR", tmp)
	owner := env.registerAndLogin("spill@example.test", "Pass123456!", "甲")
	pid := m4CreateProject(t, env, owner.Token, "上传回归")
	records := "/api/renovation/v1/projects/" + pid + "/records"
	original := append(m4MakeTinyPNG(t), make([]byte, 3<<20)...)
	t.Setenv("RENOJOT_MAX_PROJECT_STORAGE_BYTES", strconv.Itoa(2*len(original)))
	send := func(url, op string, data []byte, want int) []byte {
		t.Helper()
		status, body := m4PostMultipart(t, env, owner.Token, url, map[string]string{"clientOpId": op}, "test.png", data)
		if status != want {
			t.Fatalf("expected %d got %d: %s", want, status, body)
		}
		return body
	}
	var created struct {
		ID string `json:"id"`
	}
	if err := json.Unmarshal(send(records, "create", original, 201), &created); err != nil {
		t.Fatal(err)
	}
	add := records + "/" + created.ID + "/attachments"
	first := send(add, "append", original, 201)
	send(records, "create", original, 200)
	second := send(add, "append", original, 201)
	var a, b struct {
		Revision    int
		Attachments []any
	}
	if json.Unmarshal(first, &a) != nil || json.Unmarshal(second, &b) != nil || len(b.Attachments) != 2 || a.Revision != b.Revision {
		t.Fatal("replay changed record")
	}
	send(add, "more", original, 413)
	send(records, "bad", original[512:], 415)
	usage, err := ops.GetProjectUsage(env.app, pid)
	if err != nil || usage.FileCount != 2 || usage.UsedBytes != int64(2*len(original)) {
		t.Fatal(usage, err)
	}

	// An interrupted request after the spill threshold must remove its file.
	var body bytes.Buffer
	form := multipart.NewWriter(&body)
	part, err := form.CreateFormFile("files", "partial.png")
	if err != nil {
		t.Fatal(err)
	}
	part.Write(original)
	req := httptest.NewRequest("POST", records, &body) // missing final boundary
	req.Header.Set("Authorization", owner.Token)
	req.Header.Set("Content-Type", form.FormDataContentType())
	w := httptest.NewRecorder()
	env.server.Config.Handler.ServeHTTP(w, req)
	if w.Code != 400 {
		t.Fatal(w.Code)
	}
	assertEmptyWorkDir(t, tmp)
}

func assertEmptyWorkDir(t *testing.T, dir string) {
	t.Helper()
	entries, err := os.ReadDir(dir)
	if err != nil || len(entries) != 0 {
		t.Fatalf("temporary files: %v (%v)", entries, err)
	}
}

type slowArchive struct {
	*httptest.ResponseRecorder
	ready chan struct{}
	ctx   context.Context
}

func (w *slowArchive) Write(b []byte) (int, error) {
	select {
	case <-w.ready:
	default:
		close(w.ready)
	}
	<-w.ctx.Done()
	return 0, w.ctx.Err()
}

func TestM6ArchiveBusyCancelAndMissingFile(t *testing.T) {
	ops.ResetRateLimiter()
	env := startTestEnv(t, "")
	defer env.close()
	tmp := t.TempDir()
	t.Setenv("TMPDIR", tmp)
	owner := env.registerAndLogin("archive@example.test", "Pass123456!", "甲")
	pid := m4CreateProject(t, env, owner.Token, "归档回归")
	base := "/api/renovation/v1/projects/" + pid
	url := base + "/export/archive.zip"
	original := m4MakeTinyPNG(t)
	if st, body := m4PostMultipart(t, env, owner.Token, base+"/records", nil, "image.png", original); st != 201 {
		t.Fatal(st, string(body))
	}
	ctx, cancel := context.WithCancel(context.Background())
	defer cancel()
	req := httptest.NewRequestWithContext(ctx, "GET", url, nil)
	req.Header.Set("Authorization", owner.Token)
	w := &slowArchive{httptest.NewRecorder(), make(chan struct{}), ctx}
	done := make(chan struct{})
	go func() {
		defer close(done)
		env.server.Config.Handler.ServeHTTP(w, req)
	}()
	select {
	case <-w.ready:
	case <-time.After(5 * time.Second):
		t.Fatal("archive not delivered")
	}
	_, st := m4RawGet(t, env, url, owner.Token)
	cancel()
	<-done
	if st != 429 {
		t.Fatalf("parallel archive: %d", st)
	}
	assertEmptyWorkDir(t, tmp)
	body, st := m4RawGet(t, env, url, owner.Token)
	if st != 200 {
		t.Fatal(st, string(body))
	}
	zr, err := zip.NewReader(bytes.NewReader(body), int64(len(body)))
	if err != nil {
		t.Fatal(err)
	}
	found := false
	for _, f := range zr.File {
		if strings.HasPrefix(f.Name, "attachments/") {
			if f.Method != zip.Store {
				t.Fatal("recompressed photo")
			}
			r, err := f.Open()
			if err != nil {
				t.Fatal(err)
			}
			got, err := io.ReadAll(r)
			r.Close()
			if err != nil || !bytes.Equal(original, got) {
				t.Fatal("changed photo")
			}
			found = true
		}
	}
	if !found {
		t.Fatal("missing photo")
	}
	att, err := env.app.FindFirstRecordByData("attachments", "project", pid)
	if err != nil {
		t.Fatal(err)
	}
	fs, err := env.app.NewFilesystem()
	if err != nil {
		t.Fatal(err)
	}
	defer fs.Close()
	if err := fs.Delete(att.BaseFilesPath() + "/" + att.GetString("file")); err != nil {
		t.Fatal(err)
	}
	if body, st := m4RawGet(t, env, url, owner.Token); st != 500 || bytes.HasPrefix(body, []byte("PK")) {
		t.Fatalf("partial ZIP returned: %d", st)
	}
	assertEmptyWorkDir(t, tmp)
}
