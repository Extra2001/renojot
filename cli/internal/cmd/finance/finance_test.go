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

type confirmRecord struct {
	Title   string
	Phrase  string
	Details []string
}

type testEnv struct {
	t          *testing.T
	server     *httptest.Server
	configPath string
	mu         sync.Mutex
	reqs       []capturedReq
	confirm    core.ConfirmFunc
	confirms   []confirmRecord
}

const (
	transactionsListJSON = `{"items":[{"id":"t1","projectId":"p1","txType":"refund","amountCents":50000,"status":"pending_refund","category":"主材","itemId":"i1","originalTransactionId":"t0","occurredAt":"2026-01-02T03:04:05Z"},{"id":"t2","projectId":"p1","txType":"expense","amountCents":120000,"status":"settled"}]}`
	contractsListJSON    = `{"items":[{"id":"c1","projectId":"p1","title":"装修合同","status":"active","baseAmountCents":10000000,"changes":[{"id":"ch1","contractId":"c1","title":"加做阳台柜","deltaCents":350000,"status":"pending"},{"id":"ch2","contractId":"c1","title":"减项","deltaCents":-120000,"status":"approved"},{"id":"ch3","contractId":"c1","title":"其他","deltaCents":1000,"status":"pending"}]}],"budget":{}}`
)

func writeJSON(w http.ResponseWriter, status int, body string) {
	w.Header().Set("Content-Type", "application/json")
	w.WriteHeader(status)
	_, _ = io.WriteString(w, body)
}

// targetHandler serves realistic list responses for GET target lookups and delegates mutations.
func targetHandler(mutation http.HandlerFunc) http.HandlerFunc {
	return func(w http.ResponseWriter, r *http.Request) {
		if r.Method == http.MethodGet {
			switch r.URL.Path {
			case "/api/renovation/v1/projects/p1/transactions":
				writeJSON(w, http.StatusOK, transactionsListJSON)
				return
			case "/api/renovation/v1/projects/p1/contracts":
				writeJSON(w, http.StatusOK, contractsListJSON)
				return
			}
		}
		mutation(w, r)
	}
}

func targetMutation(status int, body string) http.HandlerFunc {
	if body == "" {
		body = `{"ok":true}`
	}
	return targetHandler(func(w http.ResponseWriter, _ *http.Request) {
		writeJSON(w, status, body)
	})
}

func newTestEnv(t *testing.T, status int, response string) *testEnv {
	t.Helper()
	if status == 0 {
		status = http.StatusOK
	}
	if response == "" {
		response = `{"ok":true}`
	}
	return newTestEnvHandler(t, func(w http.ResponseWriter, _ *http.Request) {
		writeJSON(w, status, response)
	})
}

func newTestEnvHandler(t *testing.T, handler http.HandlerFunc) *testEnv {
	t.Helper()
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
		handler(w, r)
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

// acceptConfirm makes the next run behave as an interactive terminal where the user confirms.
func (e *testEnv) acceptConfirm() {
	e.confirm = func(title, phrase string, details []string) error {
		e.confirms = append(e.confirms, confirmRecord{
			Title:   title,
			Phrase:  phrase,
			Details: append([]string(nil), details...),
		})
		return nil
	}
}

func (e *testEnv) lastConfirm(t *testing.T) confirmRecord {
	t.Helper()
	if len(e.confirms) == 0 {
		t.Fatal("没有捕获到确认提示")
	}
	return e.confirms[len(e.confirms)-1]
}

func (e *testEnv) run(args ...string) (string, error) {
	var out, errBuf bytes.Buffer
	app := core.NewApp()
	app.Out = &out
	app.Err = &errBuf
	app.In = strings.NewReader("")
	app.Confirm = e.confirm
	e.confirms = nil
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

func (e *testEnv) requests() []capturedReq {
	e.mu.Lock()
	defer e.mu.Unlock()
	out := make([]capturedReq, len(e.reqs))
	copy(out, e.reqs)
	return out
}

func (e *testEnv) mutatingRequestCount() int {
	e.mu.Lock()
	defer e.mu.Unlock()
	n := 0
	for _, r := range e.reqs {
		if r.Method != http.MethodGet && r.Method != http.MethodHead {
			n++
		}
	}
	return n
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

func requireErrorCodeExit(t *testing.T, err error, code string, status, exit int) {
	t.Helper()
	var ce *core.Error
	if !errors.As(err, &ce) {
		t.Fatalf("err = %v, want *core.Error code=%s", err, code)
	}
	if ce.Code != code || ce.Status != status || ce.ExitCode != exit {
		t.Fatalf("error = %#v, want code=%s status=%d exit=%d", ce, code, status, exit)
	}
}

func requireDetailsContain(t *testing.T, details []string, wants ...string) {
	t.Helper()
	joined := strings.Join(details, "\n")
	for _, want := range wants {
		if !strings.Contains(joined, want) {
			t.Fatalf("确认详情缺少 %q:\n%s", want, joined)
		}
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
	env := newTestEnvHandler(t, targetMutation(http.StatusOK, `{"id":"t1"}`))

	// 非交互式终端：必须拒绝并要求确认，不得发送写请求（可先 GET 目标）。
	for _, args := range [][]string{
		{"transactions", "delete", "p1", "t1"},
		{"transactions", "settle", "p1", "t1"},
		{"transactions", "reverse", "p1", "t1"},
	} {
		_, err := env.run(args...)
		requireErrorCodeExit(t, err, "confirmation_required", 0, 2)
		if env.mutatingRequestCount() != 0 {
			t.Fatalf("%v 未确认时不应发送写请求", args)
		}
		if len(env.confirms) != 0 {
			t.Fatalf("%v 非交互式不应出现确认回调", args)
		}
	}

	env.acceptConfirm()

	if _, err := env.run("transactions", "delete", "p1", "t1"); err != nil {
		t.Fatalf("delete: %v", err)
	}
	conf := env.lastConfirm(t)
	if conf.Title != "删除流水" || conf.Phrase != "DELETE" {
		t.Fatalf("delete confirm = %#v", conf)
	}
	requireDetailsContain(t, conf.Details,
		"项目: p1", "流水: t1", "类型: refund", "金额: 50000 分", "状态: pending_refund",
		"分类: 主材", "关联物品: i1", "原流水: t0", "发生时间: 2026-01-02T03:04:05Z",
		"永久删除该流水，不可恢复；存在退款时可能被服务端拒绝；删除已到账降价退款会恢复物品成交价")
	req := env.lastRequest(t)
	if req.Method != http.MethodDelete || req.Path != "/api/renovation/v1/projects/p1/transactions/t1" || req.RawBody != "" {
		t.Fatalf("delete req = %#v", req)
	}

	if _, err := env.run("transactions", "settle", "p1", "t1"); err != nil {
		t.Fatalf("settle: %v", err)
	}
	conf = env.lastConfirm(t)
	if conf.Title != "标记退款已到账" || conf.Phrase != "SETTLE" {
		t.Fatalf("settle confirm = %#v", conf)
	}
	requireDetailsContain(t, conf.Details,
		"项目: p1", "流水: t1", "类型: refund", "金额: 50000 分", "状态: pending_refund", "原流水: t0",
		"将退款标记为已到账；降价退款会同步调整物品成交价（若适用）")
	req = env.lastRequest(t)
	if req.Method != http.MethodPatch || req.Path != "/api/renovation/v1/projects/p1/transactions/t1/settle" || req.RawBody != "" {
		t.Fatalf("settle req = %#v", req)
	}

	if _, err := env.run("transactions", "reverse", "p1", "t1"); err != nil {
		t.Fatalf("reverse: %v", err)
	}
	conf = env.lastConfirm(t)
	if conf.Title != "冲正流水" || conf.Phrase != "REVERSE" {
		t.Fatalf("reverse confirm = %#v", conf)
	}
	requireDetailsContain(t, conf.Details,
		"项目: p1", "流水: t1", "类型: refund", "金额: 50000 分",
		"冲正后流水标记为 reversed，不再计入账本；已到账降价退款会恢复物品成交价（若适用）")
	req = env.lastRequest(t)
	if req.Method != http.MethodPatch || req.Path != "/api/renovation/v1/projects/p1/transactions/t1/reverse" {
		t.Fatalf("reverse req = %#v", req)
	}
	if strings.TrimSpace(req.RawBody) != "{}" {
		t.Fatalf("reverse body = %q, want {}", req.RawBody)
	}

	if _, err := env.run("transactions", "reverse", "p1", "t1", "--reason", "录入错误"); err != nil {
		t.Fatalf("reverse reason: %v", err)
	}
	conf = env.lastConfirm(t)
	requireDetailsContain(t, conf.Details, "原因: 录入错误")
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
	env := newTestEnvHandler(t, targetMutation(http.StatusOK, `{"id":"c1"}`))

	for _, args := range [][]string{
		{"contracts", "delete", "p1", "c1"},
		{"contracts", "void", "p1", "c1"},
	} {
		_, err := env.run(args...)
		requireErrorCodeExit(t, err, "confirmation_required", 0, 2)
		if env.mutatingRequestCount() != 0 {
			t.Fatalf("%v 未确认时不应发送写请求", args)
		}
	}

	env.acceptConfirm()

	if _, err := env.run("contracts", "delete", "p1", "c1"); err != nil {
		t.Fatalf("contract delete: %v", err)
	}
	conf := env.lastConfirm(t)
	if conf.Title != "删除合同" || conf.Phrase != "DELETE" {
		t.Fatalf("contract delete confirm = %#v", conf)
	}
	requireDetailsContain(t, conf.Details,
		"项目: p1", "合同: c1", "名称: 装修合同", "状态: active", "基础价: 10000000 分", "变更单: 3 个",
		"永久删除合同及其 3 个变更单，不可恢复；存在关联流水时服务端会拒绝")
	req := env.lastRequest(t)
	if req.Method != http.MethodDelete || req.Path != "/api/renovation/v1/projects/p1/contracts/c1" || req.RawBody != "" {
		t.Fatalf("delete req = %#v", req)
	}

	if _, err := env.run("contracts", "void", "p1", "c1"); err != nil {
		t.Fatalf("contract void: %v", err)
	}
	conf = env.lastConfirm(t)
	if conf.Title != "作废合同" || conf.Phrase != "VOID" {
		t.Fatalf("contract void confirm = %#v", conf)
	}
	requireDetailsContain(t, conf.Details,
		"项目: p1", "合同: c1", "名称: 装修合同", "状态: active", "基础价: 10000000 分",
		"合同总额: 9880000 分", "待审变更单: 2 个",
		"作废合同并自动撤回待审变更单，不可恢复")
	req = env.lastRequest(t)
	if req.Method != http.MethodPost || req.Path != "/api/renovation/v1/projects/p1/contracts/c1/void" || strings.TrimSpace(req.RawBody) != "{}" {
		t.Fatalf("void req = %#v", req)
	}

	if _, err := env.run("contracts", "void", "p1", "c1", "--reason", "更换施工队"); err != nil {
		t.Fatalf("contract void reason: %v", err)
	}
	requireDetailsContain(t, env.lastConfirm(t).Details, "原因: 更换施工队")
	req = env.lastRequest(t)
	if len(req.Body) != 1 || req.Body["reason"] != "更换施工队" {
		t.Fatalf("void reason body = %#v", req.Body)
	}
}

func TestContractChangesPathsAndBodies(t *testing.T) {
	env := newTestEnvHandler(t, targetMutation(http.StatusOK, `{"id":"ch1"}`))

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

	count := env.requestCount()
	_, err = env.run("contracts", "changes", "decide", "p1", "c1", "ch1")
	requireErrorCode(t, err, "missing_flag", 0)
	_, err = env.run("contracts", "changes", "decide", "p1", "c1", "ch1", "--decision", "maybe")
	requireErrorCodeExit(t, err, "invalid_decision", 0, 2)
	if env.requestCount() != count {
		t.Fatal("缺失/非法审批结论不应发送请求")
	}

	mutations := env.mutatingRequestCount()
	_, err = env.run("contracts", "changes", "decide", "p1", "c1", "ch1", "--decision", "approved")
	requireErrorCodeExit(t, err, "confirmation_required", 0, 2)
	_, err = env.run("contracts", "changes", "void", "p1", "c1", "ch1")
	requireErrorCodeExit(t, err, "confirmation_required", 0, 2)
	if env.mutatingRequestCount() != mutations {
		t.Fatal("未确认不应发送写请求")
	}

	env.acceptConfirm()

	if _, err := env.run("contracts", "changes", "decide", "p1", "c1", "ch1", "--decision", "approved"); err != nil {
		t.Fatalf("changes decide: %v", err)
	}
	conf := env.lastConfirm(t)
	if conf.Title != "审批变更单" || conf.Phrase != "APPROVE" {
		t.Fatalf("decide confirm = %#v", conf)
	}
	requireDetailsContain(t, conf.Details,
		"项目: p1", "合同: c1", "合同名称: 装修合同", "变更单: ch1", "变更单名称: 加做阳台柜",
		"增减额: 350000 分", "状态: pending", "审批结论: approved",
		"批准后计入合同总额，不可重复改判")
	req = env.lastRequest(t)
	if req.Method != http.MethodPost || req.Path != "/api/renovation/v1/projects/p1/contracts/c1/changes/ch1/decide" {
		t.Fatalf("decide req = %s %s", req.Method, req.Path)
	}
	if len(req.Body) != 1 || req.Body["decision"] != "approved" {
		t.Fatalf("decide body = %#v", req.Body)
	}

	if _, err := env.run("contracts", "changes", "decide", "p1", "c1", "ch1", "--decision", "rejected"); err != nil {
		t.Fatalf("changes decide rejected: %v", err)
	}
	conf = env.lastConfirm(t)
	if conf.Title != "审批变更单" || conf.Phrase != "REJECT" {
		t.Fatalf("rejected confirm = %#v", conf)
	}
	requireDetailsContain(t, conf.Details, "审批结论: rejected", "驳回变更单，不可重复改判")
	req = env.lastRequest(t)
	if len(req.Body) != 1 || req.Body["decision"] != "rejected" {
		t.Fatalf("rejected decide body = %#v", req.Body)
	}

	if _, err := env.run("contracts", "changes", "void", "p1", "c1", "ch1"); err != nil {
		t.Fatalf("changes void: %v", err)
	}
	conf = env.lastConfirm(t)
	if conf.Title != "作废变更单" || conf.Phrase != "VOID" {
		t.Fatalf("change void confirm = %#v", conf)
	}
	requireDetailsContain(t, conf.Details,
		"项目: p1", "合同: c1", "合同名称: 装修合同", "变更单: ch1", "变更单名称: 加做阳台柜",
		"增减额: 350000 分", "状态: pending",
		"作废/撤回变更单；已批准变更作废会从合同总额扣回，不可恢复")
	req = env.lastRequest(t)
	if req.Method != http.MethodPost || req.Path != "/api/renovation/v1/projects/p1/contracts/c1/changes/ch1/void" {
		t.Fatalf("void req = %s %s", req.Method, req.Path)
	}
	if strings.TrimSpace(req.RawBody) != "{}" {
		t.Fatalf("void body = %q, want {}", req.RawBody)
	}

	if _, err := env.run("contracts", "changes", "void", "p1", "c1", "ch1", "--reason", "取消"); err != nil {
		t.Fatalf("changes void reason: %v", err)
	}
	requireDetailsContain(t, env.lastConfirm(t).Details, "原因: 取消")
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
	if len(env.confirms) != 0 {
		t.Fatal("--dry-run 不应触发确认")
	}
}

func TestHighImpactDryRunSkipsTargetLookupAndConfirm(t *testing.T) {
	env := newTestEnvHandler(t, func(w http.ResponseWriter, r *http.Request) {
		t.Errorf("--dry-run 不应发送任何请求: %s %s", r.Method, r.URL.Path)
		writeJSON(w, http.StatusInternalServerError, `{"code":"unexpected_request"}`)
	})

	cases := []struct {
		name   string
		method string
		args   []string
	}{
		{"transactions delete", http.MethodDelete, []string{"transactions", "delete", "p1", "t1"}},
		{"transactions settle", http.MethodPatch, []string{"transactions", "settle", "p1", "t1"}},
		{"transactions reverse", http.MethodPatch, []string{"transactions", "reverse", "p1", "t1", "--reason", "录入错误"}},
		{"contracts delete", http.MethodDelete, []string{"contracts", "delete", "p1", "c1"}},
		{"contracts void", http.MethodPost, []string{"contracts", "void", "p1", "c1", "--reason", "更换施工队"}},
		{"changes decide", http.MethodPost, []string{"contracts", "changes", "decide", "p1", "c1", "ch1", "--decision", "approved"}},
		{"changes void", http.MethodPost, []string{"contracts", "changes", "void", "p1", "c1", "ch1", "--reason", "取消"}},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			out, err := env.run(append(append([]string{}, tc.args...), "--dry-run")...)
			if !errors.Is(err, core.ErrDryRun) {
				t.Fatalf("err = %v, want ErrDryRun", err)
			}
			if env.requestCount() != 0 {
				t.Fatalf("--dry-run 发送了 %d 个请求", env.requestCount())
			}
			if len(env.confirms) != 0 {
				t.Fatal("--dry-run 不应触发确认")
			}
			var payload map[string]any
			if err := json.Unmarshal([]byte(out), &payload); err != nil {
				t.Fatalf("dry-run 输出不是 JSON: %v (%s)", err, out)
			}
			if payload["dryRun"] != true || payload["method"] != tc.method {
				t.Fatalf("dry-run payload = %#v", payload)
			}
		})
	}
}

func TestHighImpactNonInteractiveRequiresConfirmWithoutMutation(t *testing.T) {
	cases := []struct {
		name string
		args []string
	}{
		{"transactions delete", []string{"transactions", "delete", "p1", "t1"}},
		{"transactions settle", []string{"transactions", "settle", "p1", "t1"}},
		{"transactions reverse", []string{"transactions", "reverse", "p1", "t1"}},
		{"contracts delete", []string{"contracts", "delete", "p1", "c1"}},
		{"contracts void", []string{"contracts", "void", "p1", "c1"}},
		{"changes decide", []string{"contracts", "changes", "decide", "p1", "c1", "ch1", "--decision", "approved"}},
		{"changes void", []string{"contracts", "changes", "void", "p1", "c1", "ch1"}},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			env := newTestEnvHandler(t, targetMutation(http.StatusOK, `{"id":"ok"}`))
			_, err := env.run(tc.args...)
			requireErrorCodeExit(t, err, "confirmation_required", 0, 2)
			if env.mutatingRequestCount() != 0 {
				t.Fatalf("未确认时不应发送写请求: %#v", env.requests())
			}
			if len(env.confirms) != 0 {
				t.Fatal("非交互式不应调用确认回调")
			}
		})
	}
}

func TestYesFlagRejectedAsUnknownFlag(t *testing.T) {
	env := newTestEnvHandler(t, targetMutation(http.StatusOK, `{"id":"ok"}`))
	cases := [][]string{
		{"transactions", "delete", "p1", "t1", "--yes"},
		{"transactions", "settle", "p1", "t1", "--yes"},
		{"transactions", "reverse", "p1", "t1", "--yes"},
		{"contracts", "delete", "p1", "c1", "--yes"},
		{"contracts", "void", "p1", "c1", "--yes"},
		{"contracts", "changes", "decide", "p1", "c1", "ch1", "--decision", "approved", "--yes"},
		{"contracts", "changes", "void", "p1", "c1", "ch1", "--yes"},
	}
	for _, args := range cases {
		_, err := env.run(args...)
		if err == nil || !strings.Contains(err.Error(), "unknown flag: --yes") {
			t.Fatalf("%v err = %v, want unknown flag: --yes", args, err)
		}
		if env.requestCount() != 0 || env.mutatingRequestCount() != 0 {
			t.Fatalf("%v 未知参数不应发送请求: %#v", args, env.requests())
		}
	}
}

func TestCreateAndEditCommandsDoNotRequireConfirm(t *testing.T) {
	env := newTestEnv(t, http.StatusOK, `{"ok":true}`)
	commands := [][]string{
		{"budget", "set", "p1", "--budget-cap-cents", "100"},
		{"transactions", "create", "p1", "--amount-cents", "100"},
		{"transactions", "update", "p1", "t1", "--note", "新备注"},
		{"contracts", "create", "p1", "--title", "装修合同", "--base-amount-cents", "0"},
		{"contracts", "update", "p1", "c1", "--notes", "备注"},
		{"contracts", "changes", "create", "p1", "c1", "--title", "加做阳台柜"},
	}
	for _, args := range commands {
		if _, err := env.run(args...); err != nil {
			t.Fatalf("%v: %v", args, err)
		}
		if len(env.confirms) != 0 {
			t.Fatalf("%v 不应触发人工确认", args)
		}
	}
}

func TestConfirmTargetNotFoundSkipsPromptAndMutation(t *testing.T) {
	handler := func(w http.ResponseWriter, r *http.Request) {
		if r.Method == http.MethodGet {
			writeJSON(w, http.StatusOK, `{"items":[]}`)
			return
		}
		writeJSON(w, http.StatusOK, `{"ok":true}`)
	}
	env := newTestEnvHandler(t, handler)
	cases := [][]string{
		{"transactions", "delete", "p1", "missing"},
		{"transactions", "settle", "p1", "missing"},
		{"transactions", "reverse", "p1", "missing"},
		{"contracts", "delete", "p1", "missing"},
		{"contracts", "void", "p1", "missing"},
		{"contracts", "changes", "decide", "p1", "missing", "missing", "--decision", "approved"},
		{"contracts", "changes", "void", "p1", "missing", "missing"},
	}
	for _, args := range cases {
		_, err := env.run(args...)
		requireErrorCodeExit(t, err, "not_found", http.StatusNotFound, 1)
		if env.mutatingRequestCount() != 0 {
			t.Fatalf("%v 目标不存在时不应发送写请求", args)
		}
		if len(env.confirms) != 0 {
			t.Fatalf("%v 目标不存在时不应触发确认", args)
		}
	}
}

func TestServerErrorMapping(t *testing.T) {
	env := newTestEnvHandler(t, targetMutation(http.StatusConflict,
		`{"code":"contract_has_transactions","message":"该合同已有付款或退款记录，请先删除相关流水"}`))
	env.acceptConfirm()
	_, err := env.run("contracts", "delete", "p1", "c1")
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
