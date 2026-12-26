package finance

import (
	"bytes"
	"encoding/json"
	"errors"
	"io"
	"net/http"
	"net/http/httptest"
	"net/url"
	"path/filepath"
	"strings"
	"sync"
	"testing"
	"time"

	"github.com/Extra2001/renojot/cli/internal/core"
	"github.com/spf13/cobra"
)

type capturedReq struct {
	Method  string
	Path    string
	Query   url.Values
	Body    map[string]any
	RawBody string
	Auth    string
}

type testEnv struct {
	t          *testing.T
	server     *httptest.Server
	configPath string
	mu         sync.Mutex
	reqs       []capturedReq
}

func newTestEnv(t *testing.T, status int, response string) *testEnv {
	t.Helper()
	if status == 0 {
		status = http.StatusOK
	}
	if response == "" {
		response = `{"ok":true}`
	}
	env := &testEnv{t: t}
	env.server = httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		raw, _ := io.ReadAll(r.Body)
		var body map[string]any
		if len(bytes.TrimSpace(raw)) > 0 {
			dec := json.NewDecoder(bytes.NewReader(raw))
			dec.UseNumber()
			_ = dec.Decode(&body)
		}
		env.mu.Lock()
		env.reqs = append(env.reqs, capturedReq{
			Method:  r.Method,
			Path:    r.URL.Path,
			Query:   r.URL.Query(),
			Body:    body,
			RawBody: string(raw),
			Auth:    r.Header.Get("Authorization"),
		})
		env.mu.Unlock()
		w.Header().Set("Content-Type", "application/json")
		w.WriteHeader(status)
		_, _ = io.WriteString(w, response)
	}))
	t.Cleanup(env.server.Close)

	env.configPath = filepath.Join(t.TempDir(), "config.json")
	if err := core.SaveConfig(env.configPath, core.Config{
		Server:   env.server.URL,
		Token:    "test-token",
		Email:    "tester@example.test",
		UserID:   "u1",
		UserName: "测试",
	}); err != nil {
		t.Fatalf("save config: %v", err)
	}
	return env
}

func (e *testEnv) run(args ...string) (string, error) {
	var out, errBuf bytes.Buffer
	app := core.NewApp()
	app.Out = &out
	app.Err = &errBuf
	app.In = strings.NewReader("")
	root := &cobra.Command{
		Use:           "renojot",
		SilenceUsage:  true,
		SilenceErrors: true,
	}
	core.AddGlobalFlags(root, app)
	root.AddCommand(NewBudget(app), NewTransactions(app), NewContracts(app))
	app.ConfigPath = e.configPath
	app.Timeout = 5 * time.Second
	root.SetArgs(args)
	err := root.Execute()
	return out.String(), err
}

func (e *testEnv) requestCount() int {
	e.mu.Lock()
	defer e.mu.Unlock()
	return len(e.reqs)
}

func (e *testEnv) lastRequest(t *testing.T) capturedReq {
	t.Helper()
	e.mu.Lock()
	defer e.mu.Unlock()
	if len(e.reqs) == 0 {
		t.Fatal("没有捕获到请求")
	}
	return e.reqs[len(e.reqs)-1]
}

func requireErrorCode(t *testing.T, err error, code string, status int) {
	t.Helper()
	var ce *core.Error
	if !errors.As(err, &ce) {
		t.Fatalf("err = %v, want *core.Error code=%s", err, code)
	}
	if ce.Code != code || ce.Status != status {
		t.Fatalf("error = %#v, want code=%s status=%d", ce, code, status)
	}
}

func numString(t *testing.T, v any) string {
	t.Helper()
	n, ok := v.(json.Number)
	if !ok {
		t.Fatalf("值 %#v (%T) 不是 json.Number", v, v)
	}
	return n.String()
}

func TestBudgetSetCapAndClear(t *testing.T) {
	env := newTestEnv(t, http.StatusOK, `{"budgetCapCents":100000,"netPaidCents":0}`)

	out, err := env.run("budget", "set", "p1", "--budget-cap-cents", "100000")
	if err != nil {
		t.Fatalf("budget set cap: %v", err)
	}
	if !strings.Contains(out, "budgetCapCents") {
		t.Fatalf("输出缺少预算汇总: %s", out)
	}
	req := env.lastRequest(t)
	if req.Method != http.MethodPatch || req.Path != "/api/renovation/v1/projects/p1/budget" {
		t.Fatalf("request = %s %s", req.Method, req.Path)
	}
	if req.Auth != "Bearer test-token" {
		t.Fatalf("Authorization = %q", req.Auth)
	}
	if got := numString(t, req.Body["budgetCapCents"]); got != "100000" {
		t.Fatalf("budgetCapCents = %s", got)
	}

	// 显式 0 允许发送
	if _, err := env.run("budget", "set", "p1", "--budget-cap-cents", "0"); err != nil {
		t.Fatalf("budget set zero: %v", err)
	}
	req = env.lastRequest(t)
	if got := numString(t, req.Body["budgetCapCents"]); got != "0" {
		t.Fatalf("budgetCapCents(0) = %s", got)
	}

	// --clear 发送 null
	if _, err := env.run("budget", "set", "p1", "--clear"); err != nil {
		t.Fatalf("budget set clear: %v", err)
	}
	req = env.lastRequest(t)
	if v, ok := req.Body["budgetCapCents"]; !ok || v != nil {
		t.Fatalf("clear body = %#v (raw %s)", req.Body, req.RawBody)
	}

	count := env.requestCount()
	_, err = env.run("budget", "set", "p1")
	requireErrorCode(t, err, "missing_flag", 0)
	_, err = env.run("budget", "set", "p1", "--budget-cap-cents", "1", "--clear")
	requireErrorCode(t, err, "conflicting_flags", 0)
	if env.requestCount() != count {
		t.Fatal("用法错误不应发送请求")
	}

	if _, err := env.run("budget", "get", "p1"); err != nil {
		t.Fatalf("budget get: %v", err)
	}
	req = env.lastRequest(t)
	if req.Method != http.MethodGet || req.Path != "/api/renovation/v1/projects/p1/budget" {
		t.Fatalf("budget get request = %s %s", req.Method, req.Path)
	}
}

func TestTransactionsListQuery(t *testing.T) {
	env := newTestEnv(t, http.StatusOK, `{"items":[]}`)

	if _, err := env.run("transactions", "list", "p1",
		"--category", "主材", "--item-id", "i1", "--contract-id", "c1", "--tx-type", "refund"); err != nil {
		t.Fatalf("transactions list: %v", err)
	}
	req := env.lastRequest(t)
	if req.Method != http.MethodGet || req.Path != "/api/renovation/v1/projects/p1/transactions" {
		t.Fatalf("request = %s %s", req.Method, req.Path)
	}
	if req.Auth != "Bearer test-token" {
		t.Fatalf("Authorization = %q", req.Auth)
	}
	q := req.Query
	if q.Get("category") != "主材" || q.Get("itemId") != "i1" || q.Get("contractId") != "c1" || q.Get("txType") != "refund" {
		t.Fatalf("query = %#v", q)
	}

	if _, err := env.run("transactions", "list", "p1"); err != nil {
		t.Fatalf("transactions list no filter: %v", err)
	}
	req = env.lastRequest(t)
	if len(req.Query) != 0 {
		t.Fatalf("无筛选时不应发送 query: %#v", req.Query)
	}
}

func TestTransactionsCreate(t *testing.T) {
	env := newTestEnv(t, http.StatusCreated, `{"id":"t1","amountCents":120000}`)

	_, err := env.run("transactions", "create", "p1")
	requireErrorCode(t, err, "missing_flag", 0)
	if env.requestCount() != 0 {
		t.Fatal("缺少必填参数不应发送请求")
	}

	out, err := env.run("transactions", "create", "p1",
		"--amount-cents", "120000",
		"--item-id", "i1",
		"--tx-type", "refund",
		"--payment-stage", "milestone",
		"--status", "pending_refund",
		"--refund-kind", "price_drop",
		"--original-transaction-id", "t0",
		"--adjust-item-confirmed-total=false",
		"--new-confirmed-total-cents", "0",
		"--occurred-at", "2026-01-02T03:04:05Z",
		"--note", "备注",
		"--client-op-id", "op-1",
	)
	if err != nil {
		t.Fatalf("transactions create: %v", err)
	}
	if !strings.Contains(out, "t1") {
		t.Fatalf("输出未包含流水: %s", out)
	}
	req := env.lastRequest(t)
	if req.Method != http.MethodPost || req.Path != "/api/renovation/v1/projects/p1/transactions" {
		t.Fatalf("request = %s %s", req.Method, req.Path)
	}
	if req.Auth != "Bearer test-token" {
		t.Fatalf("Authorization = %q", req.Auth)
	}
	b := req.Body
	if numString(t, b["amountCents"]) != "120000" {
		t.Fatalf("amountCents = %#v", b["amountCents"])
	}
	if b["itemId"] != "i1" || b["txType"] != "refund" || b["paymentStage"] != "milestone" ||
		b["status"] != "pending_refund" || b["refundKind"] != "price_drop" ||
		b["originalTransactionId"] != "t0" || b["note"] != "备注" || b["clientOpId"] != "op-1" {
		t.Fatalf("body = %#v", b)
	}
	if numString(t, b["newConfirmedTotalCents"]) != "0" {
		t.Fatalf("newConfirmedTotalCents = %#v", b["newConfirmedTotalCents"])
	}
	if b["occurredAt"] != "2026-01-02T03:04:05Z" {
		t.Fatalf("occurredAt = %#v", b["occurredAt"])
	}
	v, ok := b["adjustItemConfirmedTotal"]
	if !ok || v != false {
		t.Fatalf("adjustItemConfirmedTotal = %#v (present=%v)", v, ok)
	}
	if _, ok := b["contractId"]; ok {
		t.Fatalf("未传入 contractId 不应发送: %#v", b)
	}

	// 最小创建：未传可选字段时不发送
	if _, err := env.run("transactions", "create", "p1", "--amount-cents", "5000"); err != nil {
		t.Fatalf("minimal create: %v", err)
	}
	req = env.lastRequest(t)
	if len(req.Body) != 1 || numString(t, req.Body["amountCents"]) != "5000" {
		t.Fatalf("minimal body = %#v", req.Body)
	}
	for _, k := range []string{"clientOpId", "itemId", "txType", "adjustItemConfirmedTotal"} {
		if _, ok := req.Body[k]; ok {
			t.Fatalf("可选字段 %s 不应发送: %#v", k, req.Body)
		}
	}
}

func TestTransactionsCreateIdempotent200(t *testing.T) {
	env := newTestEnv(t, http.StatusOK, `{"id":"t1","clientOpId":"op-1"}`)
	out, err := env.run("transactions", "create", "p1", "--amount-cents", "100", "--client-op-id", "op-1")
	if err != nil {
		t.Fatalf("idempotent create: %v", err)
	}
	req := env.lastRequest(t)
	if req.Body["clientOpId"] != "op-1" {
		t.Fatalf("clientOpId = %#v", req.Body["clientOpId"])
	}
	if !strings.Contains(out, "op-1") {
		t.Fatalf("输出未包含幂等响应: %s", out)
	}
}

func TestTransactionsUpdateOnlyChanged(t *testing.T) {
	env := newTestEnv(t, http.StatusOK, `{"id":"t1"}`)

	_, err := env.run("transactions", "update", "p1", "t1",
		"--category", "", "--item-id", "", "--adjust-item-confirmed-total=false", "--note", "新备注")
	if err != nil {
		t.Fatalf("transactions update: %v", err)
	}
	req := env.lastRequest(t)
	if req.Method != http.MethodPatch || req.Path != "/api/renovation/v1/projects/p1/transactions/t1" {
		t.Fatalf("request = %s %s", req.Method, req.Path)
	}
	if len(req.Body) != 4 {
		t.Fatalf("body = %#v", req.Body)
	}
	if v, ok := req.Body["category"]; !ok || v != "" {
		t.Fatalf("category = %#v (present=%v)", v, ok)
	}
	if v, ok := req.Body["itemId"]; !ok || v != "" {
		t.Fatalf("itemId = %#v (present=%v)", v, ok)
	}
	if v, ok := req.Body["adjustItemConfirmedTotal"]; !ok || v != false {
		t.Fatalf("adjustItemConfirmedTotal = %#v (present=%v)", v, ok)
	}
	if req.Body["note"] != "新备注" {
		t.Fatalf("note = %#v", req.Body["note"])
	}
	for _, k := range []string{"contractId", "amountCents", "txType", "status", "clientOpId"} {
		if _, ok := req.Body[k]; ok {
			t.Fatalf("未传入字段 %s 不应发送: %#v", k, req.Body)
		}
	}
}

func TestTransactionsConfirmAndActions(t *testing.T) {
	env := newTestEnv(t, http.StatusOK, `{"id":"t1"}`)

	_, err := env.run("transactions", "delete", "p1", "t1")
	requireErrorCode(t, err, "confirmation_required", 0)
	_, err = env.run("transactions", "settle", "p1", "t1")
	requireErrorCode(t, err, "confirmation_required", 0)
	_, err = env.run("transactions", "reverse", "p1", "t1")
	requireErrorCode(t, err, "confirmation_required", 0)
	if env.requestCount() != 0 {
		t.Fatal("未确认不应发送请求")
	}

	if _, err := env.run("transactions", "delete", "p1", "t1", "--yes"); err != nil {
		t.Fatalf("delete: %v", err)
	}
	req := env.lastRequest(t)
	if req.Method != http.MethodDelete || req.Path != "/api/renovation/v1/projects/p1/transactions/t1" || req.RawBody != "" {
		t.Fatalf("delete req = %#v", req)
	}

	if _, err := env.run("transactions", "settle", "p1", "t1", "--yes"); err != nil {
		t.Fatalf("settle: %v", err)
	}
	req = env.lastRequest(t)
	if req.Method != http.MethodPatch || req.Path != "/api/renovation/v1/projects/p1/transactions/t1/settle" || req.RawBody != "" {
		t.Fatalf("settle req = %#v", req)
	}

	if _, err := env.run("transactions", "reverse", "p1", "t1", "--yes"); err != nil {
		t.Fatalf("reverse: %v", err)
	}
	req = env.lastRequest(t)
	if req.Method != http.MethodPatch || req.Path != "/api/renovation/v1/projects/p1/transactions/t1/reverse" {
		t.Fatalf("reverse req = %#v", req)
	}
	if strings.TrimSpace(req.RawBody) != "{}" {
		t.Fatalf("reverse body = %q, want {}", req.RawBody)
	}

	if _, err := env.run("transactions", "reverse", "p1", "t1", "--reason", "录入错误", "--yes"); err != nil {
		t.Fatalf("reverse reason: %v", err)
	}
	req = env.lastRequest(t)
	if len(req.Body) != 1 || req.Body["reason"] != "录入错误" {
		t.Fatalf("reverse reason body = %#v", req.Body)
	}
}

func TestContractsCreateAndUpdateInstallments(t *testing.T) {
	env := newTestEnv(t, http.StatusCreated, `{"id":"c1"}`)

	_, err := env.run("contracts", "create", "p1", "--title", "装修合同")
	requireErrorCode(t, err, "missing_flag", 0)
	_, err = env.run("contracts", "create", "p1", "--base-amount-cents", "100")
	requireErrorCode(t, err, "missing_flag", 0)
	if env.requestCount() != 0 {
		t.Fatal("缺少必填参数不应发送请求")
	}

	out, err := env.run("contracts", "create", "p1",
		"--title", "装修合同",
		"--base-amount-cents", "0",
		"--vendor", "某公司",
		"--category", "施工",
		"--soft-furnishing-allowance-cents", "50000",
		"--installments-json", `[{"label":"首款","amountCents":100000,"dueStage":"水电"}]`,
		"--notes", "备注",
	)
	if err != nil {
		t.Fatalf("contracts create: %v", err)
	}
	if !strings.Contains(out, "c1") {
		t.Fatalf("输出未包含合同: %s", out)
	}
	req := env.lastRequest(t)
	if req.Method != http.MethodPost || req.Path != "/api/renovation/v1/projects/p1/contracts" {
		t.Fatalf("request = %s %s", req.Method, req.Path)
	}
	if req.Auth != "Bearer test-token" {
		t.Fatalf("Authorization = %q", req.Auth)
	}
	b := req.Body
	if b["title"] != "装修合同" || b["vendorName"] != "某公司" || b["category"] != "施工" || b["notes"] != "备注" {
		t.Fatalf("body = %#v", b)
	}
	if numString(t, b["baseAmountCents"]) != "0" || numString(t, b["softFurnishingAllowanceCents"]) != "50000" {
		t.Fatalf("amounts = %#v", b)
	}
	arr, ok := b["installments"].([]any)
	if !ok || len(arr) != 1 {
		t.Fatalf("installments = %#v", b["installments"])
	}
	first, ok := arr[0].(map[string]any)
	if !ok {
		t.Fatalf("installment[0] = %#v", arr[0])
	}
	if first["label"] != "首款" || numString(t, first["amountCents"]) != "100000" || first["dueStage"] != "水电" {
		t.Fatalf("installment[0] = %#v", first)
	}

	count := env.requestCount()
	_, err = env.run("contracts", "create", "p1", "--title", "x", "--base-amount-cents", "1", "--installments-json", "not-json")
	requireErrorCode(t, err, "invalid_json", 0)
	_, err = env.run("contracts", "create", "p1", "--title", "x", "--base-amount-cents", "1", "--installments-json", "{}")
	requireErrorCode(t, err, "invalid_json", 0)
	if env.requestCount() != count {
		t.Fatal("非法 JSON 不应发送请求")
	}

	// update: [] 清空分期、空字符串清空 vendor、显式 0
	if _, err := env.run("contracts", "update", "p1", "c1",
		"--installments-json", "[]", "--vendor", "", "--base-amount-cents", "0"); err != nil {
		t.Fatalf("contracts update: %v", err)
	}
	req = env.lastRequest(t)
	if req.Method != http.MethodPatch || req.Path != "/api/renovation/v1/projects/p1/contracts/c1" {
		t.Fatalf("update request = %s %s", req.Method, req.Path)
	}
	if len(req.Body) != 3 {
		t.Fatalf("update body = %#v", req.Body)
	}
	arr, ok = req.Body["installments"].([]any)
	if !ok || len(arr) != 0 {
		t.Fatalf("update installments = %#v", req.Body["installments"])
	}
	if v, ok := req.Body["vendorName"]; !ok || v != "" {
		t.Fatalf("vendorName = %#v (present=%v)", v, ok)
	}
	if numString(t, req.Body["baseAmountCents"]) != "0" {
		t.Fatalf("baseAmountCents = %#v", req.Body["baseAmountCents"])
	}
	if _, ok := req.Body["title"]; ok {
		t.Fatalf("未传入 title 不应发送: %#v", req.Body)
	}

	// update: 未传 installments-json 不发送 installments
	if _, err := env.run("contracts", "update", "p1", "c1", "--notes", "仅改备注"); err != nil {
		t.Fatalf("contracts update notes: %v", err)
	}
	req = env.lastRequest(t)
	if _, ok := req.Body["installments"]; ok {
		t.Fatalf("未传入 installments-json 不应发送 installments: %#v", req.Body)
	}
	if len(req.Body) != 1 || req.Body["notes"] != "仅改备注" {
		t.Fatalf("update notes body = %#v", req.Body)
	}
}

func TestContractsDeleteAndVoidConfirm(t *testing.T) {
	env := newTestEnv(t, http.StatusOK, `{"id":"c1"}`)

	_, err := env.run("contracts", "delete", "p1", "c1")
	requireErrorCode(t, err, "confirmation_required", 0)
	_, err = env.run("contracts", "void", "p1", "c1")
	requireErrorCode(t, err, "confirmation_required", 0)
	if env.requestCount() != 0 {
		t.Fatal("未确认不应发送请求")
	}

	if _, err := env.run("contracts", "delete", "p1", "c1", "--yes"); err != nil {
		t.Fatalf("contract delete: %v", err)
	}
	req := env.lastRequest(t)
	if req.Method != http.MethodDelete || req.Path != "/api/renovation/v1/projects/p1/contracts/c1" || req.RawBody != "" {
		t.Fatalf("delete req = %#v", req)
	}

	if _, err := env.run("contracts", "void", "p1", "c1", "--yes"); err != nil {
		t.Fatalf("contract void: %v", err)
	}
	req = env.lastRequest(t)
	if req.Method != http.MethodPost || req.Path != "/api/renovation/v1/projects/p1/contracts/c1/void" || strings.TrimSpace(req.RawBody) != "{}" {
		t.Fatalf("void req = %#v", req)
	}

	if _, err := env.run("contracts", "void", "p1", "c1", "--reason", "更换施工队", "--yes"); err != nil {
		t.Fatalf("contract void reason: %v", err)
	}
	req = env.lastRequest(t)
	if len(req.Body) != 1 || req.Body["reason"] != "更换施工队" {
		t.Fatalf("void reason body = %#v", req.Body)
	}
}

func TestContractChangesPathsAndBodies(t *testing.T) {
	env := newTestEnv(t, http.StatusOK, `{"id":"ch1"}`)

	_, err := env.run("contracts", "changes", "create", "p1", "c1")
	requireErrorCode(t, err, "missing_flag", 0)

	if _, err := env.run("contracts", "changes", "create", "p1", "c1",
		"--title", "加做阳台柜", "--original-plan", "原方案", "--proposed-plan", "新方案",
		"--reason", "需要", "--delta-cents", "-5000", "--record-id", "r1"); err != nil {
		t.Fatalf("changes create: %v", err)
	}
	req := env.lastRequest(t)
	if req.Method != http.MethodPost || req.Path != "/api/renovation/v1/projects/p1/contracts/c1/changes" {
		t.Fatalf("create req = %s %s", req.Method, req.Path)
	}
	b := req.Body
	if b["title"] != "加做阳台柜" || b["originalPlan"] != "原方案" || b["proposedPlan"] != "新方案" ||
		b["reason"] != "需要" || b["recordId"] != "r1" {
		t.Fatalf("create body = %#v", b)
	}
	if numString(t, b["deltaCents"]) != "-5000" {
		t.Fatalf("deltaCents = %#v", b["deltaCents"])
	}

	_, err = env.run("contracts", "changes", "decide", "p1", "c1", "ch1", "--yes")
	requireErrorCode(t, err, "missing_flag", 0)
	_, err = env.run("contracts", "changes", "decide", "p1", "c1", "ch1", "--decision", "approved")
	requireErrorCode(t, err, "confirmation_required", 0)

	if _, err := env.run("contracts", "changes", "decide", "p1", "c1", "ch1", "--decision", "approved", "--yes"); err != nil {
		t.Fatalf("changes decide: %v", err)
	}
	req = env.lastRequest(t)
	if req.Method != http.MethodPost || req.Path != "/api/renovation/v1/projects/p1/contracts/c1/changes/ch1/decide" {
		t.Fatalf("decide req = %s %s", req.Method, req.Path)
	}
	if len(req.Body) != 1 || req.Body["decision"] != "approved" {
		t.Fatalf("decide body = %#v", req.Body)
	}

	_, err = env.run("contracts", "changes", "void", "p1", "c1", "ch1")
	requireErrorCode(t, err, "confirmation_required", 0)
	if _, err := env.run("contracts", "changes", "void", "p1", "c1", "ch1", "--yes"); err != nil {
		t.Fatalf("changes void: %v", err)
	}
	req = env.lastRequest(t)
	if req.Method != http.MethodPost || req.Path != "/api/renovation/v1/projects/p1/contracts/c1/changes/ch1/void" {
		t.Fatalf("void req = %s %s", req.Method, req.Path)
	}
	if strings.TrimSpace(req.RawBody) != "{}" {
		t.Fatalf("void body = %q, want {}", req.RawBody)
	}

	if _, err := env.run("contracts", "changes", "void", "p1", "c1", "ch1", "--reason", "取消", "--yes"); err != nil {
		t.Fatalf("changes void reason: %v", err)
	}
	req = env.lastRequest(t)
	if len(req.Body) != 1 || req.Body["reason"] != "取消" {
		t.Fatalf("void reason body = %#v", req.Body)
	}
}

func TestDryRunPrintsWithoutSending(t *testing.T) {
	env := newTestEnv(t, http.StatusOK, `{"ok":true}`)

	out, err := env.run("transactions", "create", "p1", "--amount-cents", "100", "--dry-run")
	if !errors.Is(err, core.ErrDryRun) {
		t.Fatalf("err = %v, want ErrDryRun", err)
	}
	if env.requestCount() != 0 {
		t.Fatal("--dry-run 不应发送请求")
	}
	var payload map[string]any
	if err := json.Unmarshal([]byte(out), &payload); err != nil {
		t.Fatalf("dry-run 输出不是 JSON: %v (%s)", err, out)
	}
	if payload["dryRun"] != true || payload["method"] != "POST" {
		t.Fatalf("dry-run payload = %#v", payload)
	}
	if u, _ := payload["url"].(string); !strings.Contains(u, "/api/renovation/v1/projects/p1/transactions") {
		t.Fatalf("dry-run url = %#v", payload["url"])
	}
	body, _ := payload["body"].(map[string]any)
	if body == nil || body["amountCents"] != float64(100) {
		t.Fatalf("dry-run body = %#v", payload["body"])
	}

	out, err = env.run("transactions", "delete", "p1", "t1", "--dry-run")
	if !errors.Is(err, core.ErrDryRun) {
		t.Fatalf("delete dry-run err = %v, want ErrDryRun", err)
	}
	if env.requestCount() != 0 {
		t.Fatal("delete --dry-run 不应发送请求")
	}
	if !strings.Contains(out, `"method": "DELETE"`) {
		t.Fatalf("delete dry-run output = %s", out)
	}
}

func TestServerErrorMapping(t *testing.T) {
	env := newTestEnv(t, http.StatusConflict, `{"code":"contract_has_transactions","message":"该合同已有付款或退款记录，请先删除相关流水"}`)
	_, err := env.run("contracts", "delete", "p1", "c1", "--yes")
	var ce *core.Error
	if !errors.As(err, &ce) {
		t.Fatalf("err = %v, want *core.Error", err)
	}
	if ce.Code != "contract_has_transactions" || ce.Status != http.StatusConflict ||
		ce.Message != "该合同已有付款或退款记录，请先删除相关流水" {
		t.Fatalf("error = %#v", ce)
	}

	env2 := newTestEnv(t, http.StatusBadRequest, `{"code":"invalid_budget","message":"预算上限不能为负数"}`)
	_, err = env2.run("budget", "set", "p1", "--budget-cap-cents", "-100")
	var ce2 *core.Error
	if !errors.As(err, &ce2) {
		t.Fatalf("err = %v, want *core.Error", err)
	}
	if ce2.Code != "invalid_budget" || ce2.Status != http.StatusBadRequest {
		t.Fatalf("error = %#v", ce2)
	}
}
