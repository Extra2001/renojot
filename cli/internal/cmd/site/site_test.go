package site

import (
	"bytes"
	"encoding/json"
	"errors"
	"io"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"reflect"
	"strings"
	"testing"

	"github.com/Extra2001/renojot/cli/internal/core"
	"github.com/spf13/cobra"
)

type recordedRequest struct {
	Method      string
	Path        string
	RawQuery    string
	Auth        string
	ContentType string
	Body        map[string]any
	RawBody     string
}

type testEnv struct {
	t          *testing.T
	server     *httptest.Server
	configPath string
	requests   []recordedRequest
	status     int
	response   string
}

func newTestEnv(t *testing.T) *testEnv {
	t.Helper()
	env := &testEnv{t: t, status: http.StatusOK, response: "{}"}
	loader := func(w http.ResponseWriter, r *http.Request) {
		raw, _ := io.ReadAll(r.Body)
		_ = r.Body.Close()
		rec := recordedRequest{
			Method:      r.Method,
			Path:        r.URL.Path,
			RawQuery:    r.URL.RawQuery,
			Auth:        r.Header.Get("Authorization"),
			ContentType: r.Header.Get("Content-Type"),
			RawBody:     string(raw),
		}
		if len(bytes.TrimSpace(raw)) > 0 {
			var m map[string]any
			if err := json.Unmarshal(raw, &m); err == nil {
				rec.Body = m
			}
		}
		env.requests = append(env.requests, rec)
		w.Header().Set("Content-Type", "application/json")
		w.WriteHeader(env.status)
		_, _ = w.Write([]byte(env.response))
	}
	env.server = httptest.NewServer(http.HandlerFunc(loader))
	t.Cleanup(env.server.Close)

	cfg, err := json.Marshal(core.Config{Server: env.server.URL, Token: "test-token"})
	if err != nil {
		t.Fatalf("marshal config: %v", err)
	}
	env.configPath = filepath.Join(t.TempDir(), "config.json")
	if err := os.WriteFile(env.configPath, cfg, 0o600); err != nil {
		t.Fatalf("write config: %v", err)
	}
	return env
}

func (e *testEnv) setResponse(status int, body string) {
	e.status = status
	e.response = body
}

func (e *testEnv) run(args ...string) (string, string, error) {
	e.t.Helper()
	out := &bytes.Buffer{}
	errBuf := &bytes.Buffer{}
	app := core.NewApp()
	app.Out = out
	app.Err = errBuf
	app.In = strings.NewReader("")
	app.ConfigPath = e.configPath

	root := &cobra.Command{Use: "renojot", SilenceUsage: true, SilenceErrors: true}
	core.AddGlobalFlags(root, app)
	root.AddCommand(NewStages(app), NewTasks(app), NewInspections(app), NewIssues(app))
	// AddGlobalFlags 注册持久 flag 时会重置 app.ConfigPath，需在注册后重新指向临时配置。
	app.ConfigPath = e.configPath
	root.SetArgs(args)
	err := root.Execute()
	return out.String(), errBuf.String(), err
}

func (e *testEnv) lastRequest() recordedRequest {
	e.t.Helper()
	if len(e.requests) == 0 {
		e.t.Fatalf("expected a request, got none")
	}
	return e.requests[len(e.requests)-1]
}

func requireCoreError(t *testing.T, err error, code string, status int) *core.Error {
	t.Helper()
	if err == nil {
		t.Fatalf("expected error %q, got nil", code)
	}
	if errors.Is(err, core.ErrDryRun) {
		t.Fatalf("expected core error %q, got ErrDryRun", code)
	}
	var ce *core.Error
	if !errors.As(err, &ce) {
		t.Fatalf("expected *core.Error, got %T: %v", err, err)
	}
	if ce.Code != code {
		t.Fatalf("expected code %q, got %q (%s)", code, ce.Code, ce.Message)
	}
	if ce.Status != status {
		t.Fatalf("expected status %d, got %d", status, ce.Status)
	}
	return ce
}

func assertBodyField(t *testing.T, body map[string]any, key string, want any) {
	t.Helper()
	got, ok := body[key]
	if !ok {
		t.Fatalf("body missing key %q: %v", key, body)
	}
	if !reflect.DeepEqual(got, want) {
		t.Fatalf("body[%q] = %#v, want %#v", key, got, want)
	}
}

func assertNoBodyField(t *testing.T, body map[string]any, key string) {
	t.Helper()
	if _, ok := body[key]; ok {
		t.Fatalf("body unexpectedly includes key %q: %v", key, body)
	}
}

func assertAuth(t *testing.T, req recordedRequest) {
	t.Helper()
	if req.Auth != "Bearer test-token" {
		t.Fatalf("Authorization = %q, want Bearer test-token", req.Auth)
	}
}

func TestStagesListInitCreate(t *testing.T) {
	env := newTestEnv(t)

	env.setResponse(http.StatusOK, `{"items":[{"id":"st_1","name":"水电"}]}`)
	out, _, err := env.run("stages", "list", "p_1")
	if err != nil {
		t.Fatalf("stages list: %v", err)
	}
	req := env.lastRequest()
	if req.Method != http.MethodGet || req.Path != "/api/renovation/v1/projects/p_1/stages" {
		t.Fatalf("unexpected request: %+v", req)
	}
	assertAuth(t, req)
	if !strings.Contains(out, `"st_1"`) {
		t.Fatalf("output missing data: %s", out)
	}

	env.setResponse(http.StatusOK, `{"items":[]}`)
	if _, _, err := env.run("stages", "init-defaults", "p_1"); err != nil {
		t.Fatalf("stages init-defaults: %v", err)
	}
	req = env.lastRequest()
	if req.Method != http.MethodPost || req.Path != "/api/renovation/v1/projects/p_1/stages/init-defaults" {
		t.Fatalf("unexpected request: %+v", req)
	}
	assertAuth(t, req)
	if strings.TrimSpace(req.RawBody) != "{}" {
		t.Fatalf("init-defaults body = %q, want {}", req.RawBody)
	}

	env.setResponse(http.StatusCreated, `{"id":"st_2"}`)
	_, _, err = env.run("stages", "create", "p_1", "--name", "水电", "--sort-order", "2",
		"--status", "in_progress", "--visibility", "family", "--notes", "备注")
	if err != nil {
		t.Fatalf("stages create: %v", err)
	}
	req = env.lastRequest()
	if req.Method != http.MethodPost || req.Path != "/api/renovation/v1/projects/p_1/stages" {
		t.Fatalf("unexpected request: %+v", req)
	}
	assertAuth(t, req)
	assertBodyField(t, req.Body, "name", "水电")
	assertBodyField(t, req.Body, "sortOrder", float64(2))
	assertBodyField(t, req.Body, "status", "in_progress")
	assertBodyField(t, req.Body, "visibility", "family")
	assertBodyField(t, req.Body, "notes", "备注")

	count := len(env.requests)
	_, _, err = env.run("stages", "create", "p_1")
	requireCoreError(t, err, "missing_flag", 0)
	if len(env.requests) != count {
		t.Fatalf("missing --name should not send a request")
	}
}

func TestStagesUpdateOnlyChanged(t *testing.T) {
	env := newTestEnv(t)
	env.setResponse(http.StatusOK, `{"id":"st_1"}`)

	_, _, err := env.run("stages", "update", "p_1", "st_1", "--status", "done", "--notes", "")
	if err != nil {
		t.Fatalf("stages update: %v", err)
	}
	req := env.lastRequest()
	if req.Method != http.MethodPatch || req.Path != "/api/renovation/v1/projects/p_1/stages/st_1" {
		t.Fatalf("unexpected request: %+v", req)
	}
	assertAuth(t, req)
	assertBodyField(t, req.Body, "status", "done")
	assertBodyField(t, req.Body, "notes", "")
	assertNoBodyField(t, req.Body, "name")
	assertNoBodyField(t, req.Body, "sortOrder")
	assertNoBodyField(t, req.Body, "visibility")

	_, _, err = env.run("stages", "update", "p_1", "st_1", "--name", "新名称", "--sort-order", "5")
	if err != nil {
		t.Fatalf("stages update name: %v", err)
	}
	req = env.lastRequest()
	assertBodyField(t, req.Body, "name", "新名称")
	assertBodyField(t, req.Body, "sortOrder", float64(5))
	assertNoBodyField(t, req.Body, "status")
	assertNoBodyField(t, req.Body, "notes")
}

func TestStagesDeleteConfirmAndDryRun(t *testing.T) {
	env := newTestEnv(t)

	_, _, err := env.run("stages", "delete", "p_1", "st_1")
	requireCoreError(t, err, "confirmation_required", 0)
	if len(env.requests) != 0 {
		t.Fatalf("delete without --yes should not send a request")
	}

	// --dry-run 时应放行确认，打印请求并原样向上返回 ErrDryRun。
	out, _, err := env.run("stages", "delete", "p_1", "st_1", "--dry-run")
	if !errors.Is(err, core.ErrDryRun) {
		t.Fatalf("expected ErrDryRun, got %v", err)
	}
	if len(env.requests) != 0 {
		t.Fatalf("dry-run should not send a request")
	}
	if !strings.Contains(out, `"dryRun": true`) || !strings.Contains(out, `"method": "DELETE"`) {
		t.Fatalf("unexpected dry-run output: %s", out)
	}

	env.setResponse(http.StatusOK, `{"deletedId":"st_1"}`)
	_, _, err = env.run("stages", "delete", "p_1", "st_1", "--yes")
	if err != nil {
		t.Fatalf("stages delete: %v", err)
	}
	req := env.lastRequest()
	if req.Method != http.MethodDelete || req.Path != "/api/renovation/v1/projects/p_1/stages/st_1" {
		t.Fatalf("unexpected request: %+v", req)
	}
	assertAuth(t, req)
}

func TestTasksListQueryCreateUpdateDelete(t *testing.T) {
	env := newTestEnv(t)
	env.setResponse(http.StatusOK, `{"items":[]}`)

	_, _, err := env.run("tasks", "list", "p_1", "--status", "open", "--top", "5")
	if err != nil {
		t.Fatalf("tasks list: %v", err)
	}
	req := env.lastRequest()
	if req.Method != http.MethodGet || req.Path != "/api/renovation/v1/projects/p_1/tasks" {
		t.Fatalf("unexpected request: %+v", req)
	}
	assertAuth(t, req)
	if req.RawQuery != "status=open&top=5" {
		t.Fatalf("query = %q, want status=open&top=5", req.RawQuery)
	}

	_, _, err = env.run("tasks", "list", "p_1")
	if err != nil {
		t.Fatalf("tasks list no flags: %v", err)
	}
	if q := env.lastRequest().RawQuery; q != "" {
		t.Fatalf("expected empty query, got %q", q)
	}

	env.setResponse(http.StatusCreated, `{"id":"t_1"}`)
	_, _, err = env.run("tasks", "create", "p_1", "--title", "买地漏", "--stage", "瓦工",
		"--due-date", "2025-06-01", "--priority", "1", "--visibility", "shared",
		"--assignee-id", "u_1", "--related-item-id", "item_1", "--notes", "加急")
	if err != nil {
		t.Fatalf("tasks create: %v", err)
	}
	req = env.lastRequest()
	if req.Method != http.MethodPost || req.Path != "/api/renovation/v1/projects/p_1/tasks" {
		t.Fatalf("unexpected request: %+v", req)
	}
	assertBodyField(t, req.Body, "title", "买地漏")
	assertBodyField(t, req.Body, "stageName", "瓦工")
	assertBodyField(t, req.Body, "dueDate", "2025-06-01")
	assertBodyField(t, req.Body, "priority", float64(1))
	assertBodyField(t, req.Body, "visibility", "shared")
	assertBodyField(t, req.Body, "assigneeId", "u_1")
	assertBodyField(t, req.Body, "relatedItemId", "item_1")
	assertBodyField(t, req.Body, "notes", "加急")

	count := len(env.requests)
	_, _, err = env.run("tasks", "create", "p_1")
	requireCoreError(t, err, "missing_flag", 0)
	if len(env.requests) != count {
		t.Fatalf("missing --title should not send a request")
	}

	env.setResponse(http.StatusOK, `{"id":"t_1"}`)
	_, _, err = env.run("tasks", "update", "p_1", "t_1", "--title", "新标题", "--status", "done", "--priority", "3")
	if err != nil {
		t.Fatalf("tasks update: %v", err)
	}
	req = env.lastRequest()
	if req.Method != http.MethodPatch || req.Path != "/api/renovation/v1/projects/p_1/tasks/t_1" {
		t.Fatalf("unexpected request: %+v", req)
	}
	assertBodyField(t, req.Body, "title", "新标题")
	assertBodyField(t, req.Body, "status", "done")
	assertBodyField(t, req.Body, "priority", float64(3))
	assertNoBodyField(t, req.Body, "stageName")
	assertNoBodyField(t, req.Body, "assigneeId")
	assertNoBodyField(t, req.Body, "relatedItemId")

	_, _, err = env.run("tasks", "delete", "p_1", "t_1")
	requireCoreError(t, err, "confirmation_required", 0)

	env.setResponse(http.StatusOK, `{"deletedId":"t_1"}`)
	_, _, err = env.run("tasks", "delete", "p_1", "t_1", "--yes")
	if err != nil {
		t.Fatalf("tasks delete: %v", err)
	}
	req = env.lastRequest()
	if req.Method != http.MethodDelete || req.Path != "/api/renovation/v1/projects/p_1/tasks/t_1" {
		t.Fatalf("unexpected request: %+v", req)
	}
}

func TestInspectionsListQueryCreateUpdateDelete(t *testing.T) {
	env := newTestEnv(t)
	env.setResponse(http.StatusOK, `{"items":[]}`)

	_, _, err := env.run("inspections", "list", "p_1", "--stage", "水电", "--room", "厨房")
	if err != nil {
		t.Fatalf("inspections list: %v", err)
	}
	req := env.lastRequest()
	if req.Method != http.MethodGet || req.Path != "/api/renovation/v1/projects/p_1/inspections" {
		t.Fatalf("unexpected request: %+v", req)
	}
	assertAuth(t, req)
	parsed := map[string]string{}
	for _, pair := range strings.Split(req.RawQuery, "&") {
		if pair == "" {
			continue
		}
		kv := strings.SplitN(pair, "=", 2)
		val := ""
		if len(kv) == 2 {
			val = kv[1]
		}
		parsed[kv[0]] = val
	}
	if parsed["stageName"] != "%E6%B0%B4%E7%94%B5" || parsed["roomName"] != "%E5%8E%A8%E6%88%BF" {
		t.Fatalf("unexpected query encoding: %q", req.RawQuery)
	}

	env.setResponse(http.StatusCreated, `{"id":"ins_1"}`)
	_, _, err = env.run("inspections", "create", "p_1", "--stage", "水电", "--title", "打压测试",
		"--room", "厨房", "--wall", "A 墙", "--result", "pass", "--is-reinspection=false",
		"--parent-inspection-id", "ins_0", "--record-id", "rec_1", "--visibility", "family", "--notes", "ok")
	if err != nil {
		t.Fatalf("inspections create: %v", err)
	}
	req = env.lastRequest()
	if req.Method != http.MethodPost || req.Path != "/api/renovation/v1/projects/p_1/inspections" {
		t.Fatalf("unexpected request: %+v", req)
	}
	assertBodyField(t, req.Body, "stageName", "水电")
	assertBodyField(t, req.Body, "title", "打压测试")
	assertBodyField(t, req.Body, "roomName", "厨房")
	assertBodyField(t, req.Body, "wallLabel", "A 墙")
	assertBodyField(t, req.Body, "result", "pass")
	assertBodyField(t, req.Body, "isReinspection", false)
	assertBodyField(t, req.Body, "parentInspectionId", "ins_0")
	assertBodyField(t, req.Body, "recordId", "rec_1")
	assertBodyField(t, req.Body, "visibility", "family")
	assertBodyField(t, req.Body, "notes", "ok")

	count := len(env.requests)
	_, _, err = env.run("inspections", "create", "p_1", "--title", "缺阶段")
	requireCoreError(t, err, "missing_flag", 0)
	if len(env.requests) != count {
		t.Fatalf("missing --stage should not send a request")
	}

	env.setResponse(http.StatusOK, `{"id":"ins_1"}`)
	_, _, err = env.run("inspections", "update", "p_1", "ins_1", "--result", "fail", "--record-id", "", "--wall", "B 墙")
	if err != nil {
		t.Fatalf("inspections update: %v", err)
	}
	req = env.lastRequest()
	if req.Method != http.MethodPatch || req.Path != "/api/renovation/v1/projects/p_1/inspections/ins_1" {
		t.Fatalf("unexpected request: %+v", req)
	}
	assertBodyField(t, req.Body, "result", "fail")
	assertBodyField(t, req.Body, "recordId", "")
	assertBodyField(t, req.Body, "wallLabel", "B 墙")
	assertNoBodyField(t, req.Body, "stageName")
	assertNoBodyField(t, req.Body, "title")
	assertNoBodyField(t, req.Body, "visibility")
	assertNoBodyField(t, req.Body, "isReinspection")
	assertNoBodyField(t, req.Body, "parentInspectionId")

	_, _, err = env.run("inspections", "delete", "p_1", "ins_1")
	requireCoreError(t, err, "confirmation_required", 0)

	env.setResponse(http.StatusOK, `{"deletedId":"ins_1"}`)
	_, _, err = env.run("inspections", "delete", "p_1", "ins_1", "--yes")
	if err != nil {
		t.Fatalf("inspections delete: %v", err)
	}
	req = env.lastRequest()
	if req.Method != http.MethodDelete || req.Path != "/api/renovation/v1/projects/p_1/inspections/ins_1" {
		t.Fatalf("unexpected request: %+v", req)
	}
}

func TestIssuesCreateUpdateActionAndDelete(t *testing.T) {
	env := newTestEnv(t)
	env.setResponse(http.StatusOK, `{"items":[],"unresolvedCount":0}`)

	_, _, err := env.run("issues", "list", "p_1", "--stage", "水电")
	if err != nil {
		t.Fatalf("issues list: %v", err)
	}
	req := env.lastRequest()
	if req.Method != http.MethodGet || req.Path != "/api/renovation/v1/projects/p_1/issues" {
		t.Fatalf("unexpected request: %+v", req)
	}
	if req.RawQuery != "stageName=%E6%B0%B4%E7%94%B5" {
		t.Fatalf("unexpected query: %q", req.RawQuery)
	}

	env.setResponse(http.StatusCreated, `{"id":"iss_1"}`)
	_, _, err = env.run("issues", "create", "p_1", "--title", "墙砖空鼓", "--inspection-id", "ins_1",
		"--stage", "瓦工", "--room", "厨房", "--wall", "A 墙", "--description", "有空鼓",
		"--assignee-id", "u_1", "--due-date", "2025-06-20", "--before-record-id", "rec_1", "--visibility", "shared")
	if err != nil {
		t.Fatalf("issues create: %v", err)
	}
	req = env.lastRequest()
	if req.Method != http.MethodPost || req.Path != "/api/renovation/v1/projects/p_1/issues" {
		t.Fatalf("unexpected request: %+v", req)
	}
	assertAuth(t, req)
	assertBodyField(t, req.Body, "title", "墙砖空鼓")
	assertBodyField(t, req.Body, "inspectionId", "ins_1")
	assertBodyField(t, req.Body, "stageName", "瓦工")
	assertBodyField(t, req.Body, "roomName", "厨房")
	assertBodyField(t, req.Body, "wallLabel", "A 墙")
	assertBodyField(t, req.Body, "description", "有空鼓")
	assertBodyField(t, req.Body, "assigneeId", "u_1")
	assertBodyField(t, req.Body, "dueDate", "2025-06-20")
	assertBodyField(t, req.Body, "beforeRecordId", "rec_1")
	assertBodyField(t, req.Body, "visibility", "shared")

	count := len(env.requests)
	_, _, err = env.run("issues", "create", "p_1")
	requireCoreError(t, err, "missing_flag", 0)
	if len(env.requests) != count {
		t.Fatalf("missing --title should not send a request")
	}

	count = len(env.requests)
	_, _, err = env.run("issues", "update", "p_1", "iss_1", "--title", "无动作")
	requireCoreError(t, err, "missing_flag", 0)
	if len(env.requests) != count {
		t.Fatalf("missing --action should not send a request")
	}

	env.setResponse(http.StatusOK, `{"id":"iss_1","status":"fixed_pending_verify"}`)
	_, _, err = env.run("issues", "update", "p_1", "iss_1", "--action", "submit_fix",
		"--after-record-id", "rec_2", "--feedback-note", "已返工", "--assignee-id", "")
	if err != nil {
		t.Fatalf("issues update submit_fix: %v", err)
	}
	req = env.lastRequest()
	if req.Method != http.MethodPatch || req.Path != "/api/renovation/v1/projects/p_1/issues/iss_1" {
		t.Fatalf("unexpected request: %+v", req)
	}
	assertBodyField(t, req.Body, "action", "submit_fix")
	assertBodyField(t, req.Body, "afterRecordId", "rec_2")
	assertBodyField(t, req.Body, "feedbackNote", "已返工")
	assertBodyField(t, req.Body, "assigneeId", "")
	assertNoBodyField(t, req.Body, "title")
	assertNoBodyField(t, req.Body, "description")
	assertNoBodyField(t, req.Body, "reinspectionNote")

	_, _, err = env.run("issues", "update", "p_1", "iss_1", "--action", "verify_pass", "--reinspection-note", "复验合格")
	if err != nil {
		t.Fatalf("issues update verify_pass: %v", err)
	}
	req = env.lastRequest()
	assertBodyField(t, req.Body, "action", "verify_pass")
	assertBodyField(t, req.Body, "reinspectionNote", "复验合格")
	assertNoBodyField(t, req.Body, "afterRecordId")
	assertNoBodyField(t, req.Body, "feedbackNote")
	assertNoBodyField(t, req.Body, "assigneeId")

	_, _, err = env.run("issues", "delete", "p_1", "iss_1")
	requireCoreError(t, err, "confirmation_required", 0)

	env.setResponse(http.StatusOK, `{"deletedId":"iss_1"}`)
	_, _, err = env.run("issues", "delete", "p_1", "iss_1", "--yes")
	if err != nil {
		t.Fatalf("issues delete: %v", err)
	}
	req = env.lastRequest()
	if req.Method != http.MethodDelete || req.Path != "/api/renovation/v1/projects/p_1/issues/iss_1" {
		t.Fatalf("unexpected request: %+v", req)
	}
}

func TestDryRunCreateDoesNotSend(t *testing.T) {
	env := newTestEnv(t)
	out, _, err := env.run("stages", "create", "p_1", "--name", "水电", "--dry-run")
	if !errors.Is(err, core.ErrDryRun) {
		t.Fatalf("expected ErrDryRun, got %v", err)
	}
	if len(env.requests) != 0 {
		t.Fatalf("dry-run should not send a request")
	}
	if !strings.Contains(out, `"dryRun": true`) || !strings.Contains(out, `"method": "POST"`) ||
		!strings.Contains(out, `"name": "水电"`) {
		t.Fatalf("unexpected dry-run output: %s", out)
	}
}

func TestServerErrorMappedToCoreError(t *testing.T) {
	env := newTestEnv(t)
	env.setResponse(http.StatusForbidden, `{"code":"forbidden","message":"仅家庭成员可操作"}`)

	_, _, err := env.run("tasks", "create", "p_1", "--title", "x")
	ce := requireCoreError(t, err, "forbidden", http.StatusForbidden)
	if ce.Message != "仅家庭成员可操作" {
		t.Fatalf("message = %q", ce.Message)
	}

	env.setResponse(http.StatusBadRequest, `{"code":"invalid_action","message":"不支持的整改操作"}`)
	_, _, err = env.run("issues", "update", "p_1", "iss_1", "--action", "bogus")
	ce = requireCoreError(t, err, "invalid_action", http.StatusBadRequest)
	if ce.Message != "不支持的整改操作" {
		t.Fatalf("message = %q", ce.Message)
	}
}

func TestUsageErrorsForArgs(t *testing.T) {
	env := newTestEnv(t)
	_, _, err := env.run("stages", "list")
	requireCoreError(t, err, "invalid_args", 0)
	if len(env.requests) != 0 {
		t.Fatalf("invalid args should not send a request")
	}
}
