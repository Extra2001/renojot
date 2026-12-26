package items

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

type recordedReq struct {
	method      string
	path        string
	query       url.Values
	auth        string
	contentType string
	body        []byte
}

type capture struct {
	mu   sync.Mutex
	reqs []recordedReq
}

func (c *capture) add(r *http.Request, body []byte) {
	c.mu.Lock()
	defer c.mu.Unlock()
	c.reqs = append(c.reqs, recordedReq{
		method:      r.Method,
		path:        r.URL.Path,
		query:       r.URL.Query(),
		auth:        r.Header.Get("Authorization"),
		contentType: r.Header.Get("Content-Type"),
		body:        body,
	})
}

func (c *capture) count() int {
	c.mu.Lock()
	defer c.mu.Unlock()
	return len(c.reqs)
}

func (c *capture) last() recordedReq {
	c.mu.Lock()
	defer c.mu.Unlock()
	if len(c.reqs) == 0 {
		return recordedReq{}
	}
	return c.reqs[len(c.reqs)-1]
}

func setup(t *testing.T, serverURL, input string) (*core.App, *cobra.Command, *bytes.Buffer, *bytes.Buffer) {
	t.Helper()
	app := core.NewApp()
	var out, errOut bytes.Buffer
	app.Out = &out
	app.Err = &errOut
	app.In = strings.NewReader(input)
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

func run(t *testing.T, cmd *cobra.Command, args ...string) error {
	t.Helper()
	cmd.SetArgs(args)
	return cmd.Execute()
}

func jsonCaptureServer(t *testing.T, cap *capture, status int, response string) *httptest.Server {
	t.Helper()
	return httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		body, _ := io.ReadAll(r.Body)
		cap.add(r, body)
		w.Header().Set("Content-Type", "application/json")
		w.WriteHeader(status)
		_, _ = io.WriteString(w, response)
	}))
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

func decodeBodyMap(t *testing.T, raw []byte) map[string]any {
	t.Helper()
	return decodeJSONMap(t, raw)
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

func numberString(t *testing.T, v any) string {
	t.Helper()
	n, ok := v.(json.Number)
	if !ok {
		t.Fatalf("期望数字，实际 %T (%v)", v, v)
	}
	return n.String()
}

func TestListItemsQuery(t *testing.T) {
	cap := &capture{}
	srv := jsonCaptureServer(t, cap, http.StatusOK, `{"items":[],"budget":{}}`)
	defer srv.Close()

	_, cmd, out, _ := setup(t, srv.URL, "")
	if err := run(t, cmd, "list", "p1", "--room", "厨房", "--category", "电器"); err != nil {
		t.Fatalf("list 失败: %v", err)
	}
	req := cap.last()
	if req.method != http.MethodGet || req.path != "/api/renovation/v1/projects/p1/items" {
		t.Fatalf("请求 = %s %s", req.method, req.path)
	}
	if req.auth != "Bearer tok_test" {
		t.Fatalf("Authorization = %q", req.auth)
	}
	if got := req.query.Get("roomName"); got != "厨房" {
		t.Fatalf("roomName = %q", got)
	}
	if got := req.query.Get("category"); got != "电器" {
		t.Fatalf("category = %q", got)
	}
	if m := decodeJSONMap(t, out.Bytes()); m["items"] == nil {
		t.Fatalf("响应缺少 items: %s", out.String())
	}

	// 不传筛选参数时不附带 query
	_, cmd2, _, _ := setup(t, srv.URL, "")
	if err := run(t, cmd2, "list", "p1"); err != nil {
		t.Fatalf("list 无筛选失败: %v", err)
	}
	req = cap.last()
	if req.query.Has("roomName") || req.query.Has("category") || len(req.query) != 0 {
		t.Fatalf("未传筛选时不应有 query，实际 %v", req.query)
	}
}

func TestCreateItemChangedSemantics(t *testing.T) {
	cap := &capture{}
	srv := jsonCaptureServer(t, cap, http.StatusCreated, `{"id":"i1"}`)
	defer srv.Close()

	_, cmd, _, _ := setup(t, srv.URL, "")
	err := run(t, cmd, "create", "p1", "--name", "冰箱", "--room", "厨房",
		"--budget-cents", "0", "--exclude-from-plan=false", "--plan-status", "reserved")
	if err != nil {
		t.Fatalf("create 失败: %v", err)
	}
	req := cap.last()
	if req.method != http.MethodPost || req.path != "/api/renovation/v1/projects/p1/items" {
		t.Fatalf("请求 = %s %s", req.method, req.path)
	}
	if req.auth != "Bearer tok_test" {
		t.Fatalf("Authorization = %q", req.auth)
	}
	body := decodeBodyMap(t, req.body)
	if body["name"] != "冰箱" {
		t.Fatalf("name = %v", body["name"])
	}
	if body["roomName"] != "厨房" {
		t.Fatalf("roomName = %v", body["roomName"])
	}
	if body["planStatus"] != "reserved" {
		t.Fatalf("planStatus = %v", body["planStatus"])
	}
	if got := numberString(t, body["budgetCents"]); got != "0" {
		t.Fatalf("budgetCents = %s，期望显式 0", got)
	}
	if v, ok := body["excludeFromPlan"]; !ok || v != false {
		t.Fatalf("excludeFromPlan 应显式发送 false，实际 ok=%v v=%v", ok, v)
	}
	for _, key := range []string{"quantity", "source", "progress", "category", "confirmedTotalCents", "notes"} {
		if _, ok := body[key]; ok {
			t.Fatalf("未显式传入的字段 %s 不应发送: %s", key, string(req.body))
		}
	}

	// 显式传 --quantity 1 时应发送
	cap2 := &capture{}
	srv2 := jsonCaptureServer(t, cap2, http.StatusCreated, `{"id":"i2"}`)
	defer srv2.Close()
	_, cmd2, _, _ := setup(t, srv2.URL, "")
	if err := run(t, cmd2, "create", "p1", "--name", "沙发", "--quantity", "2"); err != nil {
		t.Fatalf("create quantity 失败: %v", err)
	}
	body = decodeBodyMap(t, cap2.last().body)
	if got := numberString(t, body["quantity"]); got != "2" {
		t.Fatalf("quantity = %s", got)
	}
}

func TestCreateItemMissingName(t *testing.T) {
	cap := &capture{}
	srv := jsonCaptureServer(t, cap, http.StatusCreated, `{"id":"i1"}`)
	defer srv.Close()
	_, cmd, _, _ := setup(t, srv.URL, "")
	err := run(t, cmd, "create", "p1")
	ce := requireCoreError(t, err, "missing_flag")
	if ce.ExitCode != 2 {
		t.Fatalf("ExitCode = %d", ce.ExitCode)
	}
	if cap.count() != 0 {
		t.Fatalf("缺少必填参数不应发请求，实际 %d 次", cap.count())
	}
}

func TestUpdateItemExpectedRevisionAndClearFlags(t *testing.T) {
	cap := &capture{}
	srv := jsonCaptureServer(t, cap, http.StatusOK, `{"id":"i1"}`)
	defer srv.Close()

	_, cmd, _, _ := setup(t, srv.URL, "")
	err := run(t, cmd, "update", "p1", "i1",
		"--expected-revision", "3",
		"--clear-budget", "--clear-confirmed-total",
		"--selected-candidate-id", "",
		"--exclude-from-plan=false",
		"--budget-cents", "0",
		"--record-full-payment=false",
		"--payment-client-op-id", "op_1",
		"--payment-note", "备注")
	if err != nil {
		t.Fatalf("update 失败: %v", err)
	}
	req := cap.last()
	if req.method != http.MethodPatch || req.path != "/api/renovation/v1/projects/p1/items/i1" {
		t.Fatalf("请求 = %s %s", req.method, req.path)
	}
	body := decodeBodyMap(t, req.body)
	if got := numberString(t, body["expectedRevision"]); got != "3" {
		t.Fatalf("expectedRevision = %s", got)
	}
	if body["clearBudget"] != true {
		t.Fatalf("clearBudget = %v", body["clearBudget"])
	}
	if body["clearConfirmedTotal"] != true {
		t.Fatalf("clearConfirmedTotal = %v", body["clearConfirmedTotal"])
	}
	if v, ok := body["selectedCandidateId"]; !ok || v != "" {
		t.Fatalf("selectedCandidateId 应为显式空串，实际 ok=%v v=%v", ok, v)
	}
	if v, ok := body["excludeFromPlan"]; !ok || v != false {
		t.Fatalf("excludeFromPlan 应显式 false，实际 ok=%v v=%v", ok, v)
	}
	if v, ok := body["recordFullPayment"]; !ok || v != false {
		t.Fatalf("recordFullPayment 应显式 false，实际 ok=%v v=%v", ok, v)
	}
	if got := numberString(t, body["budgetCents"]); got != "0" {
		t.Fatalf("budgetCents = %s", got)
	}
	if body["paymentClientOpId"] != "op_1" || body["paymentNote"] != "备注" {
		t.Fatalf("付款字段不正确: %s", string(req.body))
	}
	for _, key := range []string{"name", "category", "roomName", "confirmedTotalCents", "quantity", "notes"} {
		if _, ok := body[key]; ok {
			t.Fatalf("未传入字段 %s 不应发送: %s", key, string(req.body))
		}
	}

	// 缺少 --expected-revision 应返回 missing_flag 且不发请求
	cap2 := &capture{}
	srv2 := jsonCaptureServer(t, cap2, http.StatusOK, `{}`)
	defer srv2.Close()
	_, cmd2, _, _ := setup(t, srv2.URL, "")
	err = run(t, cmd2, "update", "p1", "i1", "--name", "x")
	requireCoreError(t, err, "missing_flag")
	if cap2.count() != 0 {
		t.Fatalf("缺少 expected-revision 不应发请求")
	}
}

func TestCandidateCreateDimensions(t *testing.T) {
	cap := &capture{}
	srv := jsonCaptureServer(t, cap, http.StatusCreated, `{"id":"c1"}`)
	defer srv.Close()

	_, cmd, _, _ := setup(t, srv.URL, "")
	err := run(t, cmd, "candidate", "create", "p1", "i1",
		"--model-name", "X1",
		"--body-width-mm", "600",
		"--body-depth-mm", "0",
		"--cabinet-net-width-mm", "650",
		"--min-clearance-height-mm", "700")
	if err != nil {
		t.Fatalf("candidate create 失败: %v", err)
	}
	req := cap.last()
	if req.method != http.MethodPost || req.path != "/api/renovation/v1/projects/p1/items/i1/candidates" {
		t.Fatalf("请求 = %s %s", req.method, req.path)
	}
	body := decodeBodyMap(t, req.body)
	if body["modelName"] != "X1" {
		t.Fatalf("modelName = %v", body["modelName"])
	}
	if got := numberString(t, body["bodyWidthMm"]); got != "600" {
		t.Fatalf("bodyWidthMm = %s", got)
	}
	if got := numberString(t, body["bodyDepthMm"]); got != "0" {
		t.Fatalf("bodyDepthMm 应显式 0，实际 %s", got)
	}
	if got := numberString(t, body["cabinetNetWidthMm"]); got != "650" {
		t.Fatalf("cabinetNetWidthMm = %s", got)
	}
	if got := numberString(t, body["minClearanceHeightMm"]); got != "700" {
		t.Fatalf("minClearanceHeightMm = %s", got)
	}
	for _, key := range []string{"bodyHeightMm", "minClearanceWidthMm", "clearDimensions", "brand"} {
		if _, ok := body[key]; ok {
			t.Fatalf("未传入字段 %s 不应发送: %s", key, string(req.body))
		}
	}

	// 缺少 --model-name
	cap2 := &capture{}
	srv2 := jsonCaptureServer(t, cap2, http.StatusCreated, `{}`)
	defer srv2.Close()
	_, cmd2, _, _ := setup(t, srv2.URL, "")
	err = run(t, cmd2, "candidate", "create", "p1", "i1", "--brand", "b")
	requireCoreError(t, err, "missing_flag")
	if cap2.count() != 0 {
		t.Fatalf("缺少 model-name 不应发请求")
	}
}

func TestCandidateUpdateRevisionAndDimensions(t *testing.T) {
	cap := &capture{}
	srv := jsonCaptureServer(t, cap, http.StatusOK, `{"id":"c1"}`)
	defer srv.Close()

	_, cmd, _, _ := setup(t, srv.URL, "")
	err := run(t, cmd, "candidate", "update", "p1", "i1", "c1",
		"--expected-revision", "2", "--body-width-mm", "0", "--clear-dimensions")
	if err != nil {
		t.Fatalf("candidate update 失败: %v", err)
	}
	req := cap.last()
	if req.method != http.MethodPatch || req.path != "/api/renovation/v1/projects/p1/items/i1/candidates/c1" {
		t.Fatalf("请求 = %s %s", req.method, req.path)
	}
	body := decodeBodyMap(t, req.body)
	if got := numberString(t, body["expectedRevision"]); got != "2" {
		t.Fatalf("expectedRevision = %s", got)
	}
	if got := numberString(t, body["bodyWidthMm"]); got != "0" {
		t.Fatalf("bodyWidthMm = %s", got)
	}
	if body["clearDimensions"] != true {
		t.Fatalf("clearDimensions = %v", body["clearDimensions"])
	}
	if _, ok := body["modelName"]; ok {
		t.Fatalf("未传入 modelName 不应发送")
	}
}

func TestQuoteCreate(t *testing.T) {
	cap := &capture{}
	srv := jsonCaptureServer(t, cap, http.StatusCreated, `{"id":"q1"}`)
	defer srv.Close()

	_, cmd, _, _ := setup(t, srv.URL, "")
	err := run(t, cmd, "quote", "create", "p1", "i1", "c1",
		"--price-cents", "129900", "--channel", "官方", "--quoted-date", "2026-01-02", "--notes", "含安装")
	if err != nil {
		t.Fatalf("quote create 失败: %v", err)
	}
	req := cap.last()
	if req.method != http.MethodPost || req.path != "/api/renovation/v1/projects/p1/items/i1/candidates/c1/quotes" {
		t.Fatalf("请求 = %s %s", req.method, req.path)
	}
	body := decodeBodyMap(t, req.body)
	if got := numberString(t, body["priceCents"]); got != "129900" {
		t.Fatalf("priceCents = %s", got)
	}
	if body["channel"] != "官方" || body["quotedDate"] != "2026-01-02" || body["notes"] != "含安装" {
		t.Fatalf("请求体不正确: %s", string(req.body))
	}
	if _, ok := body["price-cents"]; ok {
		t.Fatalf("不应发送 kebab-case 字段")
	}

	// 缺少 --price-cents
	cap2 := &capture{}
	srv2 := jsonCaptureServer(t, cap2, http.StatusCreated, `{}`)
	defer srv2.Close()
	_, cmd2, _, _ := setup(t, srv2.URL, "")
	err = run(t, cmd2, "quote", "create", "p1", "i1", "c1", "--channel", "x")
	requireCoreError(t, err, "missing_flag")
	if cap2.count() != 0 {
		t.Fatalf("缺少 price-cents 不应发请求")
	}
}

func TestHandoffCreateEmptyAndUpdate(t *testing.T) {
	cap := &capture{}
	srv := jsonCaptureServer(t, cap, http.StatusCreated, `{"id":"h1"}`)
	defer srv.Close()

	_, cmd, _, _ := setup(t, srv.URL, "")
	if err := run(t, cmd, "handoff", "create", "p1", "i1"); err != nil {
		t.Fatalf("handoff create 失败: %v", err)
	}
	req := cap.last()
	if req.method != http.MethodPost || req.path != "/api/renovation/v1/projects/p1/items/i1/handoffs" {
		t.Fatalf("请求 = %s %s", req.method, req.path)
	}
	body := decodeBodyMap(t, req.body)
	if len(body) != 0 {
		t.Fatalf("无字段时应发送 {}，实际 %s", string(req.body))
	}

	cap2 := &capture{}
	srv2 := jsonCaptureServer(t, cap2, http.StatusOK, `{"id":"h1"}`)
	defer srv2.Close()
	_, cmd2, _, _ := setup(t, srv2.URL, "")
	err := run(t, cmd2, "handoff", "update", "p1", "i1", "h1", "--action", "mark_sent", "--recipient-name", "王工")
	if err != nil {
		t.Fatalf("handoff update 失败: %v", err)
	}
	req = cap2.last()
	if req.method != http.MethodPatch || req.path != "/api/renovation/v1/projects/p1/items/i1/handoffs/h1" {
		t.Fatalf("请求 = %s %s", req.method, req.path)
	}
	body = decodeBodyMap(t, req.body)
	if body["action"] != "mark_sent" || body["recipientName"] != "王工" {
		t.Fatalf("请求体不正确: %s", string(req.body))
	}

	// 缺少 --action
	_, cmd3, _, _ := setup(t, srv2.URL, "")
	err = run(t, cmd3, "handoff", "update", "p1", "i1", "h1")
	requireCoreError(t, err, "missing_flag")
}

func TestLinkCreate(t *testing.T) {
	cap := &capture{}
	srv := jsonCaptureServer(t, cap, http.StatusCreated, `{"id":"l1"}`)
	defer srv.Close()

	_, cmd, _, _ := setup(t, srv.URL, "")
	err := run(t, cmd, "link", "create", "p1", "--record-id", "r1", "--target-type", "candidate", "--target-id", "c1")
	if err != nil {
		t.Fatalf("link create 失败: %v", err)
	}
	req := cap.last()
	if req.method != http.MethodPost || req.path != "/api/renovation/v1/projects/p1/record-links" {
		t.Fatalf("请求 = %s %s", req.method, req.path)
	}
	body := decodeBodyMap(t, req.body)
	if body["recordId"] != "r1" || body["targetType"] != "candidate" || body["targetId"] != "c1" {
		t.Fatalf("请求体不正确: %s", string(req.body))
	}

	// 缺少必填 --target-type
	cap2 := &capture{}
	srv2 := jsonCaptureServer(t, cap2, http.StatusCreated, `{}`)
	defer srv2.Close()
	_, cmd2, _, _ := setup(t, srv2.URL, "")
	err = run(t, cmd2, "link", "create", "p1", "--record-id", "r1", "--target-id", "c1")
	requireCoreError(t, err, "missing_flag")
	if cap2.count() != 0 {
		t.Fatalf("缺少必填参数不应发请求")
	}
}

func TestImportPreviewMultipart(t *testing.T) {
	const csvContent = "采购项目,类别\n冰箱,电器\n"

	var mu sync.Mutex
	var gotPath, gotField, gotFileName, gotContent, gotCT string
	var gotMethod string
	var calls int
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if err := r.ParseMultipartForm(32 << 20); err != nil {
			http.Error(w, "解析失败", http.StatusBadRequest)
			return
		}
		f, hdr, err := r.FormFile("file")
		if err != nil {
			http.Error(w, "缺少 file 字段", http.StatusBadRequest)
			return
		}
		defer f.Close()
		raw, _ := io.ReadAll(f)
		mu.Lock()
		calls++
		gotMethod = r.Method
		gotPath = r.URL.Path
		gotCT = r.Header.Get("Content-Type")
		gotField = "file"
		gotFileName = hdr.Filename
		gotContent = string(raw)
		mu.Unlock()
		w.Header().Set("Content-Type", "application/json")
		_, _ = io.WriteString(w, `{"totalRows":1,"importableRows":1,"duplicateRows":0,"errorRows":0,"rows":[]}`)
	}))
	defer srv.Close()

	csvPath := filepath.Join(t.TempDir(), "采购清单源文件.csv")
	if err := os.WriteFile(csvPath, []byte(csvContent), 0o600); err != nil {
		t.Fatalf("写测试 CSV 失败: %v", err)
	}

	_, cmd, out, _ := setup(t, srv.URL, "")
	if err := run(t, cmd, "import", "preview", "p1", "--file", csvPath); err != nil {
		t.Fatalf("import preview 失败: %v", err)
	}
	mu.Lock()
	path, method, field, fileName, content, ct := gotPath, gotMethod, gotField, gotFileName, gotContent, gotCT
	mu.Unlock()
	if method != http.MethodPost || path != "/api/renovation/v1/projects/p1/items/import-csv/preview" {
		t.Fatalf("请求 = %s %s", method, path)
	}
	if field != "file" {
		t.Fatalf("multipart 字段名 = %q，期望 file", field)
	}
	if fileName != "import.csv" {
		t.Fatalf("上传文件名 = %q，期望 import.csv", fileName)
	}
	if content != csvContent {
		t.Fatalf("上传内容 = %q", content)
	}
	if !strings.HasPrefix(ct, "multipart/form-data") {
		t.Fatalf("Content-Type = %q", ct)
	}
	if m := decodeJSONMap(t, out.Bytes()); numberString(t, m["totalRows"]) != "1" {
		t.Fatalf("响应不正确: %s", out.String())
	}

	// 标准输入 "-"：文件名应为 import.csv，路径为 commit
	mu.Lock()
	gotPath, gotFileName, gotContent = "", "", ""
	mu.Unlock()
	_, cmd2, out2, _ := setup(t, srv.URL, csvContent)
	if err := run(t, cmd2, "import", "commit", "p1", "--file", "-"); err != nil {
		t.Fatalf("import commit stdin 失败: %v", err)
	}
	mu.Lock()
	path, fileName, content = gotPath, gotFileName, gotContent
	mu.Unlock()
	if path != "/api/renovation/v1/projects/p1/items/import-csv/commit" {
		t.Fatalf("commit 路径 = %q", path)
	}
	if fileName != "import.csv" || content != csvContent {
		t.Fatalf("stdin 上传 fileName=%q content=%q", fileName, content)
	}
	if m := decodeJSONMap(t, out2.Bytes()); numberString(t, m["totalRows"]) != "1" {
		t.Fatalf("commit 响应不正确: %s", out2.String())
	}
}

func TestImportMissingFileFlag(t *testing.T) {
	cap := &capture{}
	srv := jsonCaptureServer(t, cap, http.StatusOK, `{}`)
	defer srv.Close()

	_, cmd, _, _ := setup(t, srv.URL, "")
	requireCoreError(t, run(t, cmd, "import", "preview", "p1"), "missing_flag")

	_, cmd2, _, _ := setup(t, srv.URL, "")
	err := run(t, cmd2, "import", "preview", "p1", "--file", filepath.Join(t.TempDir(), "不存在.csv"))
	ce := requireCoreError(t, err, "file_not_found")
	if ce.ExitCode != 2 {
		t.Fatalf("ExitCode = %d", ce.ExitCode)
	}
	if cap.count() != 0 {
		t.Fatalf("文件错误不应发请求")
	}
}

func TestDeleteRequiresConfirm(t *testing.T) {
	cap := &capture{}
	srv := jsonCaptureServer(t, cap, http.StatusOK, `{"deletedId":"i1"}`)
	defer srv.Close()

	_, cmd, _, _ := setup(t, srv.URL, "")
	err := run(t, cmd, "delete", "p1", "i1")
	ce := requireCoreError(t, err, "confirmation_required")
	if ce.ExitCode != 2 {
		t.Fatalf("ExitCode = %d", ce.ExitCode)
	}
	if cap.count() != 0 {
		t.Fatalf("未确认不应发请求，实际 %d 次", cap.count())
	}

	_, cmd2, out, _ := setup(t, srv.URL, "")
	if err := run(t, cmd2, "delete", "p1", "i1", "--yes"); err != nil {
		t.Fatalf("带 --yes 删除失败: %v", err)
	}
	req := cap.last()
	if req.method != http.MethodDelete || req.path != "/api/renovation/v1/projects/p1/items/i1" {
		t.Fatalf("请求 = %s %s", req.method, req.path)
	}
	if cap.count() != 1 {
		t.Fatalf("请求次数 = %d", cap.count())
	}
	if m := decodeJSONMap(t, out.Bytes()); m["deletedId"] != "i1" {
		t.Fatalf("响应不正确: %s", out.String())
	}
}

func TestDryRunNoRequest(t *testing.T) {
	cap := &capture{}
	srv := jsonCaptureServer(t, cap, http.StatusCreated, `{"id":"i1"}`)
	defer srv.Close()

	_, cmd, out, _ := setup(t, srv.URL, "")
	err := run(t, cmd, "create", "p1", "--name", "冰箱", "--budget-cents", "0", "--dry-run")
	if !errors.Is(err, core.ErrDryRun) {
		t.Fatalf("期望原样返回 core.ErrDryRun，实际 %v", err)
	}
	if cap.count() != 0 {
		t.Fatalf("--dry-run 不应发请求，实际 %d 次", cap.count())
	}
	m := decodeJSONMap(t, out.Bytes())
	if m["dryRun"] != true || m["method"] != "POST" {
		t.Fatalf("dry-run 输出不正确: %s", out.String())
	}
	body, ok := m["body"].(map[string]any)
	if !ok {
		t.Fatalf("dry-run 输出缺少 body: %s", out.String())
	}
	if body["name"] != "冰箱" {
		t.Fatalf("dry-run body.name = %v", body["name"])
	}
	if got := numberString(t, body["budgetCents"]); got != "0" {
		t.Fatalf("dry-run body.budgetCents = %s", got)
	}
}

func TestServerErrorMapping(t *testing.T) {
	cap := &capture{}
	srv := jsonCaptureServer(t, cap, http.StatusConflict, `{"code":"revision_conflict","message":"物品已被其他成员更新，请确认最新内容后再保存"}`)
	defer srv.Close()

	_, cmd, out, _ := setup(t, srv.URL, "")
	err := run(t, cmd, "update", "p1", "i1", "--expected-revision", "1", "--name", "x")
	ce := requireCoreError(t, err, "revision_conflict")
	if ce.Status != http.StatusConflict {
		t.Fatalf("Status = %d", ce.Status)
	}
	if ce.ExitCode != 1 {
		t.Fatalf("ExitCode = %d", ce.ExitCode)
	}
	if !strings.Contains(ce.Message, "已被其他成员更新") {
		t.Fatalf("Message = %q", ce.Message)
	}
	if out.Len() != 0 {
		t.Fatalf("服务端错误时不应输出到 stdout: %s", out.String())
	}
	if cap.count() != 1 {
		t.Fatalf("请求次数 = %d", cap.count())
	}
}
