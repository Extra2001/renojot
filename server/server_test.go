package main_test

import (
	"bufio"
	"bytes"
	"encoding/json"
	"fmt"
	"image"
	"image/color"
	"image/png"
	"io"
	"mime/multipart"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"strings"
	"sync"
	"sync/atomic"
	"testing"
	"time"

	renojotapp "github.com/Extra2001/renojot/server/internal/app"
	"github.com/pocketbase/dbx"
	"github.com/pocketbase/pocketbase/apis"
	"github.com/pocketbase/pocketbase/core"
)

type testEnv struct {
	t       *testing.T
	dataDir string
	app     *core.BaseApp
	server  *httptest.Server
}

func startTestEnv(t *testing.T, dataDir string) *testEnv {
	t.Helper()
	if dataDir == "" {
		dataDir = t.TempDir()
	}

	app := core.NewBaseApp(core.BaseAppConfig{
		DataDir: dataDir,
	})
	renojotapp.Register(app)

	if err := app.Bootstrap(); err != nil {
		t.Fatalf("bootstrap failed: %v", err)
	}
	if err := app.RunAllMigrations(); err != nil {
		t.Fatalf("run migrations failed: %v", err)
	}

	pbRouter, err := apis.NewRouter(app)
	if err != nil {
		t.Fatalf("new router failed: %v", err)
	}

	serveEvent := &core.ServeEvent{
		App:    app,
		Router: pbRouter,
	}
	var handler http.Handler
	if err := app.OnServe().Trigger(serveEvent, func(e *core.ServeEvent) error {
		mux, buildErr := e.Router.BuildMux()
		if buildErr != nil {
			return buildErr
		}
		handler = mux
		return nil
	}); err != nil {
		t.Fatalf("OnServe failed: %v", err)
	}

	srv := httptest.NewServer(handler)
	env := &testEnv{
		t:       t,
		dataDir: dataDir,
		app:     app,
		server:  srv,
	}
	return env
}

func (e *testEnv) close() {
	e.server.Close()
	_ = e.app.ResetBootstrapState()
}

type authUser struct {
	ID    string
	Email string
	Name  string
	Token string
}

func (e *testEnv) registerAndLogin(email, password, name string) authUser {
	e.t.Helper()
	resp, body := e.doJSON(http.MethodPost, "/api/collections/users/records", "", map[string]any{
		"email":           email,
		"password":        password,
		"passwordConfirm": password,
		"name":            name,
	})
	if resp.StatusCode != http.StatusOK && resp.StatusCode != http.StatusCreated {
		e.t.Fatalf("register %s failed (%d): %s", email, resp.StatusCode, string(body))
	}

	resp, body = e.doJSON(http.MethodPost, "/api/collections/users/auth-with-password", "", map[string]any{
		"identity": email,
		"password": password,
	})
	if resp.StatusCode != http.StatusOK {
		e.t.Fatalf("login %s failed (%d): %s", email, resp.StatusCode, string(body))
	}
	var res struct {
		Token  string `json:"token"`
		Record struct {
			ID    string `json:"id"`
			Email string `json:"email"`
			Name  string `json:"name"`
		} `json:"record"`
	}
	if err := json.Unmarshal(body, &res); err != nil {
		e.t.Fatalf("decode login response: %v", err)
	}
	return authUser{
		ID:    res.Record.ID,
		Email: res.Record.Email,
		Name:  res.Record.Name,
		Token: res.Token,
	}
}

func (e *testEnv) doJSON(method, path, token string, payload any) (*http.Response, []byte) {
	e.t.Helper()
	var bodyReader io.Reader
	if payload != nil {
		b, err := json.Marshal(payload)
		if err != nil {
			e.t.Fatalf("marshal payload: %v", err)
		}
		bodyReader = bytes.NewReader(b)
	}
	req, err := http.NewRequest(method, e.server.URL+path, bodyReader)
	if err != nil {
		e.t.Fatalf("new request: %v", err)
	}
	if payload != nil {
		req.Header.Set("Content-Type", "application/json")
	}
	if token != "" {
		req.Header.Set("Authorization", "Bearer "+token)
	}
	resp, err := http.DefaultClient.Do(req)
	if err != nil {
		e.t.Fatalf("do request %s %s: %v", method, path, err)
	}
	defer resp.Body.Close()
	data, err := io.ReadAll(resp.Body)
	if err != nil {
		e.t.Fatalf("read response: %v", err)
	}
	return resp, data
}

func (e *testEnv) doMultipartRecord(projectID, token string, fields map[string]string, fileName string, fileBytes []byte) (*http.Response, []byte) {
	e.t.Helper()
	var buf bytes.Buffer
	mw := multipart.NewWriter(&buf)
	for k, v := range fields {
		if err := mw.WriteField(k, v); err != nil {
			e.t.Fatalf("write field: %v", err)
		}
	}
	if fileName != "" {
		part, err := mw.CreateFormFile("files", fileName)
		if err != nil {
			e.t.Fatalf("create form file: %v", err)
		}
		if _, err := part.Write(fileBytes); err != nil {
			e.t.Fatalf("write file bytes: %v", err)
		}
	}
	if err := mw.Close(); err != nil {
		e.t.Fatalf("close multipart: %v", err)
	}

	req, err := http.NewRequest(http.MethodPost, e.server.URL+"/api/renovation/v1/projects/"+projectID+"/records", &buf)
	if err != nil {
		e.t.Fatalf("new multipart req: %v", err)
	}
	req.Header.Set("Content-Type", mw.FormDataContentType())
	if token != "" {
		req.Header.Set("Authorization", "Bearer "+token)
	}
	resp, err := http.DefaultClient.Do(req)
	if err != nil {
		e.t.Fatalf("do multipart req: %v", err)
	}
	defer resp.Body.Close()
	data, err := io.ReadAll(resp.Body)
	if err != nil {
		e.t.Fatalf("read multipart resp: %v", err)
	}
	return resp, data
}

func (e *testEnv) getFileToken(token string) string {
	e.t.Helper()
	resp, body := e.doJSON(http.MethodPost, "/api/files/token", token, map[string]any{})
	if resp.StatusCode != http.StatusOK {
		e.t.Fatalf("get file token failed (%d): %s", resp.StatusCode, string(body))
	}
	var out struct {
		Token string `json:"token"`
	}
	if err := json.Unmarshal(body, &out); err != nil || out.Token == "" {
		e.t.Fatalf("invalid file token response: %s", string(body))
	}
	return out.Token
}

func makeSamplePNG(t *testing.T) []byte {
	t.Helper()
	img := image.NewRGBA(image.Rect(0, 0, 16, 16))
	for y := 0; y < 16; y++ {
		for x := 0; x < 16; x++ {
			img.Set(x, y, color.RGBA{R: 40, G: 120, B: 180, A: 255})
		}
	}
	var buf bytes.Buffer
	if err := png.Encode(&buf, img); err != nil {
		t.Fatalf("encode png: %v", err)
	}
	return buf.Bytes()
}

type sseClient struct {
	events chan string
	cancel func()
}

func (e *testEnv) connectSSE(token string, topics []string) *sseClient {
	e.t.Helper()
	req, err := http.NewRequest(http.MethodGet, e.server.URL+"/api/realtime", nil)
	if err != nil {
		e.t.Fatalf("new sse req: %v", err)
	}
	resp, err := http.DefaultClient.Do(req)
	if err != nil {
		e.t.Fatalf("connect sse: %v", err)
	}
	if resp.StatusCode != http.StatusOK {
		e.t.Fatalf("sse status = %d", resp.StatusCode)
	}

	clientIDCh := make(chan string, 1)
	events := make(chan string, 32)
	done := make(chan struct{})

	go func() {
		defer close(done)
		scanner := bufio.NewScanner(resp.Body)
		var eventName string
		for scanner.Scan() {
			line := scanner.Text()
			if strings.HasPrefix(line, "event:") {
				eventName = strings.TrimSpace(strings.TrimPrefix(line, "event:"))
			} else if strings.HasPrefix(line, "data:") {
				data := strings.TrimSpace(strings.TrimPrefix(line, "data:"))
				if eventName == "PB_CONNECT" {
					var m struct {
						ClientID string `json:"clientId"`
					}
					if json.Unmarshal([]byte(data), &m) == nil && m.ClientID != "" {
						select {
						case clientIDCh <- m.ClientID:
						default:
						}
					}
				} else {
					select {
					case events <- eventName + "|" + data:
					default:
					}
				}
			}
		}
	}()

	var clientID string
	select {
	case clientID = <-clientIDCh:
	case <-time.After(3 * time.Second):
		resp.Body.Close()
		e.t.Fatalf("timed out waiting for PB_CONNECT")
	}

	subResp, subBody := e.doJSON(http.MethodPost, "/api/realtime", token, map[string]any{
		"clientId":      clientID,
		"subscriptions": topics,
	})
	if subResp.StatusCode != http.StatusNoContent {
		resp.Body.Close()
		e.t.Fatalf("subscribe sse failed (%d): %s", subResp.StatusCode, string(subBody))
	}

	return &sseClient{
		events: events,
		cancel: func() {
			_ = resp.Body.Close()
			<-done
		},
	}
}

func TestM0HealthMigrationReplayAndRestartPersistence(t *testing.T) {
	dataDir := t.TempDir()
	env := startTestEnv(t, dataDir)

	// 1. Health check
	resp, body := env.doJSON(http.MethodGet, "/api/renovation/v1/health", "", nil)
	if resp.StatusCode != http.StatusOK {
		t.Fatalf("health status = %d, body = %s", resp.StatusCode, string(body))
	}
	if !strings.Contains(string(body), `"renojot-server"`) {
		t.Fatalf("unexpected health payload: %s", string(body))
	}

	// 2. Migration replay check (re-running RunAllMigrations is idempotent)
	if err := env.app.RunAllMigrations(); err != nil {
		t.Fatalf("replay RunAllMigrations failed: %v", err)
	}

	// 3. Persist project and record, then restart on same dataDir
	userA := env.registerAndLogin("owner_m0@example.test", "Pass123456!", "家人甲")
	resp, body = env.doJSON(http.MethodPost, "/api/renovation/v1/projects", userA.Token, map[string]any{
		"name": "测试新家",
	})
	if resp.StatusCode != http.StatusCreated {
		t.Fatalf("create project failed (%d): %s", resp.StatusCode, string(body))
	}
	var proj struct {
		ID string `json:"id"`
	}
	_ = json.Unmarshal(body, &proj)

	resp, body = env.doJSON(http.MethodPost, "/api/renovation/v1/projects/"+proj.ID+"/records", userA.Token, map[string]any{
		"content": "水电交底留档",
	})
	if resp.StatusCode != http.StatusCreated {
		t.Fatalf("create record failed (%d): %s", resp.StatusCode, string(body))
	}
	env.close()

	// Restart against the same dataDir
	env2 := startTestEnv(t, dataDir)
	defer env2.close()

	resp, body = env2.doJSON(http.MethodPost, "/api/collections/users/auth-with-password", "", map[string]any{
		"identity": "owner_m0@example.test",
		"password": "Pass123456!",
	})
	if resp.StatusCode != http.StatusOK {
		t.Fatalf("login after restart failed (%d): %s", resp.StatusCode, string(body))
	}
	var loginRes struct {
		Token string `json:"token"`
	}
	_ = json.Unmarshal(body, &loginRes)

	resp, body = env2.doJSON(http.MethodGet, "/api/renovation/v1/projects/"+proj.ID+"/records", loginRes.Token, nil)
	if resp.StatusCode != http.StatusOK || !strings.Contains(string(body), "水电交底留档") {
		t.Fatalf("record lost after restart (%d): %s", resp.StatusCode, string(body))
	}
}

func TestM1TwoUsersSyncRecordsAttachmentsAndConflicts(t *testing.T) {
	env := startTestEnv(t, "")
	defer env.close()

	userA := env.registerAndLogin("jia@example.test", "Pass123456!", "家人甲")
	userB := env.registerAndLogin("yi@example.test", "Pass123456!", "家人乙")

	// 甲建项目
	resp, body := env.doJSON(http.MethodPost, "/api/renovation/v1/projects", userA.Token, map[string]any{
		"name": "幸福里 1202",
	})
	if resp.StatusCode != http.StatusCreated {
		t.Fatalf("create project: %d %s", resp.StatusCode, string(body))
	}
	var proj struct {
		ID string `json:"id"`
	}
	_ = json.Unmarshal(body, &proj)

	// 甲生成家庭管理员邀请码
	resp, body = env.doJSON(http.MethodPost, "/api/renovation/v1/projects/"+proj.ID+"/invitations", userA.Token, map[string]any{
		"role": "family_admin",
	})
	if resp.StatusCode != http.StatusCreated {
		t.Fatalf("create invitation: %d %s", resp.StatusCode, string(body))
	}
	var inv struct {
		ID   string `json:"id"`
		Code string `json:"code"`
	}
	_ = json.Unmarshal(body, &inv)
	if inv.Code == "" {
		t.Fatalf("expected non-empty invite code")
	}

	// 乙预览邀请
	resp, body = env.doJSON(http.MethodPost, "/api/renovation/v1/invitations/preview", userB.Token, map[string]any{
		"code": inv.Code,
	})
	if resp.StatusCode != http.StatusOK || !strings.Contains(string(body), "幸福里 1202") || !strings.Contains(string(body), "family_admin") {
		t.Fatalf("preview invitation failed (%d): %s", resp.StatusCode, string(body))
	}

	// 乙接受邀请
	resp, body = env.doJSON(http.MethodPost, "/api/renovation/v1/invitations/accept", userB.Token, map[string]any{
		"code": inv.Code,
	})
	if resp.StatusCode != http.StatusOK {
		t.Fatalf("accept invitation failed (%d): %s", resp.StatusCode, string(body))
	}

	// 单次使用：再次接受同一邀请必须失败
	resp, _ = env.doJSON(http.MethodPost, "/api/renovation/v1/invitations/accept", userB.Token, map[string]any{
		"code": inv.Code,
	})
	if resp.StatusCode == http.StatusOK {
		t.Fatalf("expected reused invitation to fail")
	}

	// 已是成员时尝试接受新邀请不会重复加入或提权
	resp, body = env.doJSON(http.MethodPost, "/api/renovation/v1/projects/"+proj.ID+"/invitations", userA.Token, map[string]any{
		"role": "family_admin",
	})
	var inv2 struct {
		Code string `json:"code"`
	}
	_ = json.Unmarshal(body, &inv2)
	resp, body = env.doJSON(http.MethodPost, "/api/renovation/v1/invitations/accept", userB.Token, map[string]any{
		"code": inv2.Code,
	})
	if resp.StatusCode != http.StatusConflict {
		t.Fatalf("expected 409 already_member, got %d: %s", resp.StatusCode, string(body))
	}

	// 两端开启 SSE 订阅
	sseA := env.connectSSE(userA.Token, []string{"records"})
	defer sseA.cancel()
	sseB := env.connectSSE(userB.Token, []string{"records"})
	defer sseB.cancel()

	// 乙提交 “餐岛 4500” + 图片 + clientOpId
	pngBytes := makeSamplePNG(t)
	resp, body = env.doMultipartRecord(proj.ID, userB.Token, map[string]string{
		"content":    "餐岛 4500",
		"clientOpId": "op-island-4500",
	}, "island.png", pngBytes)
	if resp.StatusCode != http.StatusCreated {
		t.Fatalf("create multipart record failed (%d): %s", resp.StatusCode, string(body))
	}
	var rec1 struct {
		ID          string `json:"id"`
		Revision    int    `json:"revision"`
		AuthorName  string `json:"authorName"`
		Attachments []struct {
			ID           string `json:"id"`
			CollectionID string `json:"collectionId"`
			FileName     string `json:"fileName"`
		} `json:"attachments"`
	}
	_ = json.Unmarshal(body, &rec1)
	if rec1.ID == "" || rec1.Revision != 1 || len(rec1.Attachments) != 1 {
		t.Fatalf("unexpected record payload: %s", string(body))
	}

	// 验证甲通过 SSE 自动收到乙的记录
	select {
	case evt := <-sseA.events:
		if !strings.Contains(evt, "餐岛 4500") {
			t.Fatalf("unexpected SSE event for A: %s", evt)
		}
	case <-time.After(3 * time.Second):
		t.Fatalf("timed out waiting for user A SSE create event")
	}

	// 重试相同 clientOpId 必须幂等返回同一条记录，不产生重复数据
	resp, body = env.doMultipartRecord(proj.ID, userB.Token, map[string]string{
		"content":    "餐岛 4500",
		"clientOpId": "op-island-4500",
	}, "island.png", pngBytes)
	if resp.StatusCode != http.StatusOK {
		t.Fatalf("expected 200 on idempotent retry, got %d: %s", resp.StatusCode, string(body))
	}
	var retryRec struct {
		ID string `json:"id"`
	}
	_ = json.Unmarshal(body, &retryRec)
	if retryRec.ID != rec1.ID {
		t.Fatalf("idempotent retry created duplicate record: %s vs %s", retryRec.ID, rec1.ID)
	}

	// 仅图可保存、仅字可保存、全空拒绝、非法类型拒绝
	resp, _ = env.doMultipartRecord(proj.ID, userB.Token, map[string]string{}, "only_photo.png", pngBytes)
	if resp.StatusCode != http.StatusCreated {
		t.Fatalf("photo-only record should succeed, got %d", resp.StatusCode)
	}
	resp, _ = env.doJSON(http.MethodPost, "/api/renovation/v1/projects/"+proj.ID+"/records", userA.Token, map[string]any{
		"content": "仅文字记录",
	})
	if resp.StatusCode != http.StatusCreated {
		t.Fatalf("text-only record should succeed, got %d", resp.StatusCode)
	}
	resp, _ = env.doJSON(http.MethodPost, "/api/renovation/v1/projects/"+proj.ID+"/records", userA.Token, map[string]any{
		"content": "   ",
	})
	if resp.StatusCode != http.StatusBadRequest {
		t.Fatalf("empty record should fail 400, got %d", resp.StatusCode)
	}
	resp, _ = env.doMultipartRecord(proj.ID, userB.Token, map[string]string{"content": "bad file"}, "evil.html", []byte("<html><script>alert(1)</script></html>"))
	if resp.StatusCode != http.StatusUnsupportedMediaType {
		t.Fatalf("disallowed mime should fail 415, got %d", resp.StatusCode)
	}

	// Drain any earlier events on sseB before testing A's note append
	for len(sseB.events) > 0 {
		<-sseB.events
	}

	// 甲补备注，expectedRevision = 1 -> revision = 2，乙通过 SSE 收到更新
	resp, body = env.doJSON(http.MethodPatch, "/api/renovation/v1/projects/"+proj.ID+"/records/"+rec1.ID, userA.Token, map[string]any{
		"appendNote":       "确认岩板台面厚度 20mm",
		"expectedRevision": 1,
	})
	if resp.StatusCode != http.StatusOK || !strings.Contains(string(body), "确认岩板台面厚度 20mm") {
		t.Fatalf("append note failed (%d): %s", resp.StatusCode, string(body))
	}

	select {
	case evt := <-sseB.events:
		if !strings.Contains(evt, "确认岩板台面厚度 20mm") {
			t.Fatalf("unexpected SSE update event for B: %s", evt)
		}
	case <-time.After(3 * time.Second):
		t.Fatalf("timed out waiting for user B SSE update event")
	}

	// 乐观并发冲突：旧 expectedRevision = 1 必须返回 409 并携带 latest
	resp, body = env.doJSON(http.MethodPatch, "/api/renovation/v1/projects/"+proj.ID+"/records/"+rec1.ID, userB.Token, map[string]any{
		"content":          "并发冲突草稿",
		"expectedRevision": 1,
	})
	if resp.StatusCode != http.StatusConflict || !strings.Contains(string(body), `"revision_conflict"`) || !strings.Contains(string(body), `"latest"`) {
		t.Fatalf("expected 409 revision_conflict with latest, got %d: %s", resp.StatusCode, string(body))
	}

	// 成员可通过受保护 file token 下载原图和缩略图
	att := rec1.Attachments[0]
	ftA := env.getFileToken(userA.Token)
	origURL := fmt.Sprintf("/api/files/%s/%s/%s?token=%s", att.CollectionID, att.ID, att.FileName, ftA)
	resp, origBytes := env.doJSON(http.MethodGet, origURL, "", nil)
	if resp.StatusCode != http.StatusOK || len(origBytes) == 0 {
		t.Fatalf("member original file download failed: %d", resp.StatusCode)
	}
	thumbURL := origURL + "&thumb=320x320"
	resp, thumbBytes := env.doJSON(http.MethodGet, thumbURL, "", nil)
	if resp.StatusCode != http.StatusOK || len(thumbBytes) == 0 {
		t.Fatalf("member thumb download failed: %d", resp.StatusCode)
	}

	// 按记录人筛选
	resp, body = env.doJSON(http.MethodGet, "/api/renovation/v1/projects/"+proj.ID+"/records?createdBy="+userB.ID, userA.Token, nil)
	if resp.StatusCode != http.StatusOK || strings.Contains(string(body), "仅文字记录") || !strings.Contains(string(body), "餐岛 4500") {
		t.Fatalf("filter by createdBy failed (%d): %s", resp.StatusCode, string(body))
	}

	// 项目改名：仅所有者允许，家庭管理员拒绝
	resp, _ = env.doJSON(http.MethodPatch, "/api/renovation/v1/projects/"+proj.ID, userB.Token, map[string]any{"name": "乙尝试改名"})
	if resp.StatusCode != http.StatusForbidden {
		t.Fatalf("family_admin should not rename project, got %d", resp.StatusCode)
	}
	resp, body = env.doJSON(http.MethodPatch, "/api/renovation/v1/projects/"+proj.ID, userA.Token, map[string]any{"name": "幸福里 1202（精装）"})
	if resp.StatusCode != http.StatusOK || !strings.Contains(string(body), "幸福里 1202（精装）") {
		t.Fatalf("owner rename project failed (%d): %s", resp.StatusCode, string(body))
	}
}

func TestM1NonMemberIsolationAndRevocation(t *testing.T) {
	env := startTestEnv(t, "")
	defer env.close()

	userA := env.registerAndLogin("owner_sec@example.test", "Pass123456!", "业主甲")
	userB := env.registerAndLogin("family_sec@example.test", "Pass123456!", "家人乙")
	userC := env.registerAndLogin("outsider@example.test", "Pass123456!", "非成员丙")

	// 甲建项目并邀请乙加入
	_, projBody := env.doJSON(http.MethodPost, "/api/renovation/v1/projects", userA.Token, map[string]any{
		"name": "私密家庭项目",
	})
	var proj struct {
		ID string `json:"id"`
	}
	_ = json.Unmarshal(projBody, &proj)

	_, invBody := env.doJSON(http.MethodPost, "/api/renovation/v1/projects/"+proj.ID+"/invitations", userA.Token, map[string]any{
		"role": "family_admin",
	})
	var inv struct {
		Code string `json:"code"`
	}
	_ = json.Unmarshal(invBody, &inv)

	resp, joinBody := env.doJSON(http.MethodPost, "/api/renovation/v1/invitations/accept", userB.Token, map[string]any{
		"code": inv.Code,
	})
	if resp.StatusCode != http.StatusOK {
		t.Fatalf("user B join failed: %d %s", resp.StatusCode, string(joinBody))
	}
	var joinRes struct {
		MembershipID string `json:"membershipId"`
	}
	_ = json.Unmarshal(joinBody, &joinRes)

	// 乙上传记录与图片
	pngBytes := makeSamplePNG(t)
	resp, recBody := env.doMultipartRecord(proj.ID, userB.Token, map[string]string{
		"content": "秘密报价 8800",
	}, "quote.png", pngBytes)
	if resp.StatusCode != http.StatusCreated {
		t.Fatalf("create record failed: %d %s", resp.StatusCode, string(recBody))
	}
	var rec struct {
		ID          string `json:"id"`
		Attachments []struct {
			ID           string `json:"id"`
			CollectionID string `json:"collectionId"`
			FileName     string `json:"fileName"`
		} `json:"attachments"`
	}
	_ = json.Unmarshal(recBody, &rec)
	att := rec.Attachments[0]

	// ===== 1. 非成员丙全方位越权测试 =====
	sseC := env.connectSSE(userC.Token, []string{"records", "records/" + rec.ID, "attachments", "access_" + userB.ID + "_" + proj.ID})
	defer sseC.cancel()

	// 猜 ID 访问自定义路由（错误消息不得泄漏项目名或家庭资料）
	for _, path := range []string{
		"/api/renovation/v1/projects/" + proj.ID,
		"/api/renovation/v1/projects/" + proj.ID + "/members",
		"/api/renovation/v1/projects/" + proj.ID + "/records",
		"/api/renovation/v1/projects/" + proj.ID + "/records/" + rec.ID,
	} {
		r, b := env.doJSON(http.MethodGet, path, userC.Token, nil)
		if r.StatusCode != http.StatusNotFound && r.StatusCode != http.StatusForbidden {
			t.Fatalf("outsider GET %s should be denied, got %d: %s", path, r.StatusCode, string(b))
		}
		if strings.Contains(string(b), "私密家庭项目") || strings.Contains(string(b), "秘密报价") {
			t.Fatalf("error message leaked private data on %s: %s", path, string(b))
		}
	}

	// 非成员写记录被拒绝
	r, _ := env.doJSON(http.MethodPost, "/api/renovation/v1/projects/"+proj.ID+"/records", userC.Token, map[string]any{"content": "入侵"})
	if r.StatusCode != http.StatusNotFound && r.StatusCode != http.StatusForbidden {
		t.Fatalf("outsider POST record should fail, got %d", r.StatusCode)
	}

	// PocketBase 原生集合 API：列表、详情、展开、用户目录、直接写入
	for _, col := range []string{"projects", "project_members", "records", "attachments"} {
		r, b := env.doJSON(http.MethodGet, "/api/collections/"+col+"/records", userC.Token, nil)
		if r.StatusCode == http.StatusOK && !strings.Contains(string(b), `"items":[]`) {
			t.Fatalf("outsider listed %s: %s", col, string(b))
		}
	}
	// 猜 ID + expand
	r, b := env.doJSON(http.MethodGet, "/api/collections/records/records/"+rec.ID+"?expand=project,createdBy,attachments_via_record", userC.Token, nil)
	if r.StatusCode != http.StatusNotFound && r.StatusCode != http.StatusForbidden {
		t.Fatalf("outsider expand record should be denied, got %d: %s", r.StatusCode, string(b))
	}
	// 用户目录不公开
	r, b = env.doJSON(http.MethodGet, "/api/collections/users/records", userC.Token, nil)
	if strings.Contains(string(b), userA.Email) || strings.Contains(string(b), userB.Email) {
		t.Fatalf("users directory leaked other users: %s", string(b))
	}
	r, _ = env.doJSON(http.MethodGet, "/api/collections/users/records/"+userA.ID, userC.Token, nil)
	if r.StatusCode != http.StatusNotFound && r.StatusCode != http.StatusForbidden {
		t.Fatalf("outsider viewed userA record: %d", r.StatusCode)
	}
	// 禁止绕过自定义路由直接写集合
	r, _ = env.doJSON(http.MethodPost, "/api/collections/project_members/records", userC.Token, map[string]any{
		"project": proj.ID,
		"user":    userC.ID,
		"role":    "owner",
		"status":  "active",
	})
	if r.StatusCode != http.StatusForbidden {
		t.Fatalf("direct create on project_members should be 403, got %d", r.StatusCode)
	}

	// 非成员下载原图与缩略图（无 token 与持丙的 file token 均须拒绝）
	baseFilePath := fmt.Sprintf("/api/files/%s/%s/%s", att.CollectionID, att.ID, att.FileName)
	r, _ = env.doJSON(http.MethodGet, baseFilePath, "", nil)
	if r.StatusCode == http.StatusOK {
		t.Fatalf("protected file accessible without token!")
	}
	ftC := env.getFileToken(userC.Token)
	for _, u := range []string{baseFilePath + "?token=" + ftC, baseFilePath + "?token=" + ftC + "&thumb=320x320"} {
		r, _ = env.doJSON(http.MethodGet, u, "", nil)
		if r.StatusCode == http.StatusOK {
			t.Fatalf("outsider downloaded file via %s", u)
		}
	}

	// 触发一条新记录，确认丙未收到任何 SSE 事件
	r, _ = env.doJSON(http.MethodPost, "/api/renovation/v1/projects/"+proj.ID+"/records", userA.Token, map[string]any{
		"content": "仅家庭可见新记录",
	})
	if r.StatusCode != http.StatusCreated {
		t.Fatalf("userA create record failed: %d", r.StatusCode)
	}
	select {
	case evt := <-sseC.events:
		t.Fatalf("outsider C received SSE event: %s", evt)
	case <-time.After(350 * time.Millisecond):
		// 预期：无事件
	}

	// ===== 2. 移除乙后的撤权与旧文件链接验证 =====
	// 移除前先让乙持有旧 file token 和活跃 SSE 连接
	oldFileTokenB := env.getFileToken(userB.Token)
	r, _ = env.doJSON(http.MethodGet, baseFilePath+"?token="+oldFileTokenB, "", nil)
	if r.StatusCode != http.StatusOK {
		t.Fatalf("user B should download before removal, got %d", r.StatusCode)
	}
	topic := "access_" + userB.ID + "_" + proj.ID
	sseB := env.connectSSE(userB.Token, []string{"records", "attachments", topic})
	defer sseB.cancel()

	// 家庭管理员乙不能移除自己或他人（非所有者无权移除成员）
	r, _ = env.doJSON(http.MethodDelete, "/api/renovation/v1/projects/"+proj.ID+"/members/"+joinRes.MembershipID, userB.Token, nil)
	if r.StatusCode != http.StatusForbidden {
		t.Fatalf("family_admin should not remove members, got %d", r.StatusCode)
	}

	// 所有者甲移除乙
	r, b = env.doJSON(http.MethodDelete, "/api/renovation/v1/projects/"+proj.ID+"/members/"+joinRes.MembershipID, userA.Token, nil)
	if r.StatusCode != http.StatusOK {
		t.Fatalf("owner remove member failed (%d): %s", r.StatusCode, string(b))
	}

	select {
	case evt := <-sseB.events:
		if evt != topic+"|{}" {
			t.Fatalf("unexpected revocation event %s", evt)
		}
	case <-time.After(3 * time.Second):
		t.Fatal("missing access invalidation")
	}
	// 撤权后乙旧账号无法读/写/列表
	r, _ = env.doJSON(http.MethodGet, "/api/renovation/v1/projects/"+proj.ID+"/records", userB.Token, nil)
	if r.StatusCode != http.StatusNotFound && r.StatusCode != http.StatusForbidden {
		t.Fatalf("removed user B still read records: %d", r.StatusCode)
	}
	r, _ = env.doJSON(http.MethodPost, "/api/renovation/v1/projects/"+proj.ID+"/records", userB.Token, map[string]any{"content": "撤权后写入"})
	if r.StatusCode != http.StatusNotFound && r.StatusCode != http.StatusForbidden {
		t.Fatalf("removed user B still wrote records: %d", r.StatusCode)
	}

	// 撤权后乙移除前拿到的旧文件链接（原图与缩略图）立即失效
	for _, u := range []string{
		baseFilePath + "?token=" + oldFileTokenB,
		baseFilePath + "?token=" + oldFileTokenB + "&thumb=320x320",
	} {
		r, _ = env.doJSON(http.MethodGet, u, "", nil)
		if r.StatusCode == http.StatusOK {
			t.Fatalf("removed user B old file link still works: %s", u)
		}
	}

	// 撤权后甲新建记录，乙原本开着的 SSE 连接不得收到事件
	r, _ = env.doJSON(http.MethodPost, "/api/renovation/v1/projects/"+proj.ID+"/records", userA.Token, map[string]any{
		"content": "移除乙之后的新记录",
	})
	if r.StatusCode != http.StatusCreated {
		t.Fatalf("userA post-removal record failed: %d", r.StatusCode)
	}
	select {
	case evt := <-sseB.events:
		t.Fatalf("removed user B still received SSE event: %s", evt)
	case evt := <-sseC.events:
		t.Fatalf("outsider received revocation event: %s", evt)
	case <-time.After(350 * time.Millisecond):
		// 预期：无事件
	}
}

func TestM1InvitationRevokeExpireAndConcurrentAccept(t *testing.T) {
	env := startTestEnv(t, "")
	defer env.close()

	owner := env.registerAndLogin("owner_inv@example.test", "Pass123456!", "业主")
	_, projBody := env.doJSON(http.MethodPost, "/api/renovation/v1/projects", owner.Token, map[string]any{
		"name": "并发验证项目",
	})
	var proj struct {
		ID string `json:"id"`
	}
	_ = json.Unmarshal(projBody, &proj)

	// 1. 撤销邀请测试
	_, invBody := env.doJSON(http.MethodPost, "/api/renovation/v1/projects/"+proj.ID+"/invitations", owner.Token, map[string]any{
		"role": "family_admin",
	})
	var invRevoke struct {
		ID   string `json:"id"`
		Code string `json:"code"`
	}
	_ = json.Unmarshal(invBody, &invRevoke)

	resp, _ := env.doJSON(http.MethodPost, "/api/renovation/v1/projects/"+proj.ID+"/invitations/"+invRevoke.ID+"/revoke", owner.Token, nil)
	if resp.StatusCode != http.StatusOK {
		t.Fatalf("revoke invitation failed: %d", resp.StatusCode)
	}
	tester := env.registerAndLogin("tester_rev@example.test", "Pass123456!", "测试者")
	resp, _ = env.doJSON(http.MethodPost, "/api/renovation/v1/invitations/accept", tester.Token, map[string]any{
		"code": invRevoke.Code,
	})
	if resp.StatusCode != http.StatusNotFound {
		t.Fatalf("revoked invite should fail 404, got %d", resp.StatusCode)
	}

	// 2. 过期邀请测试
	_, invExpBody := env.doJSON(http.MethodPost, "/api/renovation/v1/projects/"+proj.ID+"/invitations", owner.Token, map[string]any{
		"role": "family_admin",
	})
	var invExp struct {
		ID   string `json:"id"`
		Code string `json:"code"`
	}
	_ = json.Unmarshal(invExpBody, &invExp)
	past := time.Now().UTC().Add(-2 * time.Hour).Format("2006-01-02 15:04:05.000Z")
	if _, err := env.app.DB().NewQuery("UPDATE invitations SET expiresAt = {:past} WHERE id = {:id}").Bind(dbx.Params{
		"past": past,
		"id":   invExp.ID,
	}).Execute(); err != nil {
		t.Fatalf("backdate expiresAt: %v", err)
	}
	resp, _ = env.doJSON(http.MethodPost, "/api/renovation/v1/invitations/accept", tester.Token, map[string]any{
		"code": invExp.Code,
	})
	if resp.StatusCode != http.StatusNotFound {
		t.Fatalf("expired invite should fail 404, got %d", resp.StatusCode)
	}

	// 3. 并发接受同一单次邀请：8 人同时提交，严格仅 1 人成功
	_, invConcBody := env.doJSON(http.MethodPost, "/api/renovation/v1/projects/"+proj.ID+"/invitations", owner.Token, map[string]any{
		"role": "family_admin",
	})
	var invConc struct {
		Code string `json:"code"`
	}
	_ = json.Unmarshal(invConcBody, &invConc)

	const racers = 8
	users := make([]authUser, racers)
	for i := 0; i < racers; i++ {
		users[i] = env.registerAndLogin(fmt.Sprintf("racer_%d@example.test", i), "Pass123456!", fmt.Sprintf("并发用户%d", i))
	}

	var (
		wg        sync.WaitGroup
		start     = make(chan struct{})
		succeeded int32
		failed    int32
	)
	for i := 0; i < racers; i++ {
		wg.Add(1)
		go func(u authUser) {
			defer wg.Done()
			<-start
			r, _ := env.doJSON(http.MethodPost, "/api/renovation/v1/invitations/accept", u.Token, map[string]any{
				"code": invConc.Code,
			})
			if r.StatusCode == http.StatusOK {
				atomic.AddInt32(&succeeded, 1)
			} else {
				atomic.AddInt32(&failed, 1)
			}
		}(users[i])
	}
	close(start)
	wg.Wait()

	if succeeded != 1 || failed != racers-1 {
		t.Fatalf("concurrent invite accept invariant broken: succeeded=%d, failed=%d", succeeded, failed)
	}

	members, err := env.app.FindAllRecords("project_members", dbx.HashExp{"project": proj.ID})
	if err != nil {
		t.Fatalf("query project_members: %v", err)
	}
	if len(members) != 2 {
		t.Fatalf("expected exactly 2 project members (owner + 1 winner), got %d", len(members))
	}
}

func TestWebStaticFiles(t *testing.T) {
	dir := t.TempDir()
	for _, name := range []string{"index.html", "main.dart.js"} {
		if err := os.WriteFile(filepath.Join(dir, name), []byte(name), 0600); err != nil {
			t.Fatal(err)
		}
	}
	t.Setenv("RENOJOT_WEB_DIR", dir)
	env := startTestEnv(t, "")
	defer env.close()
	for path, expected := range map[string]string{"/": "index.html", "/main.dart.js": "main.dart.js"} {
		resp, body := env.doJSON(http.MethodGet, path, "", nil)
		if resp.StatusCode != 200 || string(body) != expected {
			t.Fatalf("%s: %d %s", path, resp.StatusCode, body)
		}
	}
	for _, path := range []string{"/data.db", "/api/missing", "/api/renovation/v1/projects"} {
		resp, _ := env.doJSON(http.MethodGet, path, "", nil)
		if resp.StatusCode < 400 || resp.StatusCode >= 500 {
			t.Fatalf("%s: %d", path, resp.StatusCode)
		}
	}
}
