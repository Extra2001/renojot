package main_test

import (
	"archive/zip"
	"bytes"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"image"
	"image/color"
	"image/png"
	"io"
	"mime/multipart"
	"net/http"
	"os"
	"path/filepath"
	"strings"
	"testing"

	"github.com/Extra2001/renojot/server/internal/ops"
)

func TestM4XLSXAndFullArchiveIntegrityAndRoleIsolation(t *testing.T) {
	ops.ResetRateLimiter()
	env := startTestEnv(t, "")
	defer env.close()

	owner := env.registerAndLogin("m4_owner@example.test", "Pass123456!", "业主甲")
	foreman := env.registerAndLogin("m4_foreman@example.test", "Pass123456!", "工长丙")
	guest := env.registerAndLogin("m4_guest@example.test", "Pass123456!", "访客丁")
	outsider := env.registerAndLogin("m4_out@example.test", "Pass123456!", "非成员戊")

	projID := m4CreateProject(t, env, owner.Token, "M4完整档案测试房")

	// 邀请工长与访客
	fCode := m4CreateInvite(t, env, owner.Token, projID, "collaborator")
	m4AcceptInvite(t, env, foreman.Token, fCode)
	gCode := m4CreateInvite(t, env, owner.Token, projID, "guest")
	m4AcceptInvite(t, env, guest.Token, gCode)

	// 写入带潜在公式注入字符的物品、预算上限与一张受保护原图
	resp, _ := env.doJSON(http.MethodPatch, "/api/renovation/v1/projects/"+projID+"/budget", owner.Token, map[string]any{
		"budgetCapCents": int64(21500000),
	})
	if resp.StatusCode != http.StatusOK {
		t.Fatalf("set budget failed: %d", resp.StatusCode)
	}
	resp, itBody := env.doJSON(http.MethodPost, "/api/renovation/v1/projects/"+projID+"/items", owner.Token, map[string]any{
		"name":        "=SUM(A1:A2)洗烘一体机",
		"category":    "家电",
		"roomName":    "阳台",
		"source":      "self_buy",
		"budgetCents": int64(529900),
	})
	if resp.StatusCode != http.StatusCreated {
		t.Fatalf("create item failed: %d %s", resp.StatusCode, string(itBody))
	}

	origPNG := m4MakeTinyPNG(t)
	origHash := sha256Hex(origPNG)
	recSt, recBody := m4PostMultipart(t, env, owner.Token, "/api/renovation/v1/projects/"+projID+"/records", map[string]string{
		"content":    "主卧北墙封槽前底图",
		"roomName":   "主卧",
		"wallLabel":  "北墙",
		"stageName":  "水电",
		"visibility": "family",
		"clientOpId": "m4-rec-img-1",
	}, "north_wall.png", origPNG)
	if recSt != http.StatusCreated {
		t.Fatalf("create multipart record failed: %d %s", recSt, string(recBody))
	}

	// 1. 导出 XLSX 并用标准 zip 解包校验工作表和防公式注入
	xlsxBytes, xlsxStatus := m4RawGet(t, env, "/api/renovation/v1/projects/"+projID+"/export/project.xlsx", owner.Token)
	if xlsxStatus != http.StatusOK {
		t.Fatalf("owner export xlsx failed: %d %s", xlsxStatus, string(xlsxBytes))
	}
	zr, err := zip.NewReader(bytes.NewReader(xlsxBytes), int64(len(xlsxBytes)))
	if err != nil {
		t.Fatalf("xlsx is not valid zip: %v", err)
	}
	files := readZipTextFiles(t, zr)
	wb := files["xl/workbook.xml"]
	for _, sheetName := range []string{"预算总览", "采购清单", "账本流水", "施工验收与整改"} {
		if !strings.Contains(wb, sheetName) {
			t.Fatalf("xlsx missing sheet %q in workbook.xml: %s", sheetName, wb)
		}
	}
	sheet2 := files["xl/worksheets/sheet2.xml"]
	if !strings.Contains(sheet2, "&#39;=SUM(A1:A2)洗烘一体机") && !strings.Contains(sheet2, "'=SUM(A1:A2)洗烘一体机") {
		t.Fatalf("expected formula-sanitized item name in sheet2.xml, got: %s", sheet2)
	}

	// 2. 导出完整档案 ZIP，验证包含 XLSX、JSON 快照、manifest.json 与原图 SHA-256 完全一致
	zipBytes, zipStatus := m4RawGet(t, env, "/api/renovation/v1/projects/"+projID+"/export/archive.zip", owner.Token)
	if zipStatus != http.StatusOK {
		t.Fatalf("owner export archive failed: %d %s", zipStatus, string(zipBytes))
	}
	azr, err := zip.NewReader(bytes.NewReader(zipBytes), int64(len(zipBytes)))
	if err != nil {
		t.Fatalf("archive is not valid zip: %v", err)
	}
	var hasXLSX, hasSnapshot, hasManifest, matchedImg bool
	for _, f := range azr.File {
		rc, err := f.Open()
		if err != nil {
			t.Fatalf("open archive entry %s: %v", f.Name, err)
		}
		data, _ := io.ReadAll(rc)
		_ = rc.Close()

		switch {
		case f.Name == "project.xlsx":
			hasXLSX = len(data) > 100
		case f.Name == "data/snapshot.json":
			hasSnapshot = strings.Contains(string(data), "主卧北墙封槽前底图")
		case f.Name == "manifest.json":
			hasManifest = strings.Contains(string(data), origHash)
		case strings.HasPrefix(f.Name, "attachments/") && strings.HasSuffix(f.Name, "north_wall.png"):
			if sha256Hex(data) == origHash {
				matchedImg = true
			}
		}
	}
	if !hasXLSX || !hasSnapshot || !hasManifest || !matchedImg {
		t.Fatalf("archive integrity check failed: xlsx=%v snapshot=%v manifest=%v img=%v", hasXLSX, hasSnapshot, hasManifest, matchedImg)
	}

	// 3. 权限隔离：工长、访客、非成员均不得导出 XLSX 或完整项目档案
	for _, tc := range []struct {
		name  string
		token string
	}{
		{"foreman", foreman.Token},
		{"guest", guest.Token},
		{"outsider", outsider.Token},
	} {
		for _, ep := range []string{"/export/project.xlsx", "/export/archive.zip"} {
			_, st := m4RawGet(t, env, "/api/renovation/v1/projects/"+projID+ep, tc.token)
			if st != http.StatusForbidden && st != http.StatusNotFound {
				t.Fatalf("%s unexpectedly accessed %s: status=%d", tc.name, ep, st)
			}
		}
	}
}

func TestM4QuotaRateLimitAndInviteOnlyRegistration(t *testing.T) {
	ops.ResetRateLimiter()
	t.Setenv("RENOJOT_MAX_PROJECT_STORAGE_BYTES", "500")
	env := startTestEnv(t, "")
	defer env.close()

	owner := env.registerAndLogin("m4_quota@example.test", "Pass123456!", "配额业主")
	projID := m4CreateProject(t, env, owner.Token, "配额测试项目")

	// 查询配额
	resp, qBody := env.doJSON(http.MethodGet, "/api/renovation/v1/projects/"+projID+"/quota", owner.Token, nil)
	if resp.StatusCode != http.StatusOK || !strings.Contains(string(qBody), `"limitBytes":500`) {
		t.Fatalf("unexpected quota response: %d %s", resp.StatusCode, string(qBody))
	}

	// 上传一张小于 500 字节的图片应成功
	smallPNG := m4MakeTinyPNG(t)
	stSmall, bodySmall := m4PostMultipart(t, env, owner.Token, "/api/renovation/v1/projects/"+projID+"/records", map[string]string{
		"content":    "第一张小图",
		"clientOpId": "q-1",
	}, "small.png", smallPNG)
	if stSmall != http.StatusCreated {
		t.Fatalf("small upload failed: %d %s", stSmall, string(bodySmall))
	}

	// 上传超出剩余配额的大图（> 500 字节）应返回 413 storage_quota_exceeded
	bigPNG := append(append([]byte{}, smallPNG...), bytes.Repeat([]byte{0x00}, 600)...)
	stBig, bodyBig := m4PostMultipart(t, env, owner.Token, "/api/renovation/v1/projects/"+projID+"/records", map[string]string{
		"content":    "超额大图",
		"clientOpId": "q-2",
	}, "big.png", bigPNG)
	if stBig != http.StatusRequestEntityTooLarge || !strings.Contains(string(bodyBig), "storage_quota_exceeded") {
		t.Fatalf("expected 413 storage_quota_exceeded, got %d %s", stBig, string(bodyBig))
	}

	// 切换为 invite_only 注册模式：直注 users 或无邀请码注册均被拒，带有效邀请码成功
	t.Setenv("RENOJOT_REGISTRATION_MODE", "invite_only")
	respDirect, _ := env.doJSON(http.MethodPost, "/api/collections/users/records", "", map[string]any{
		"email":           "blocked_direct@example.test",
		"password":        "Pass123456!",
		"passwordConfirm": "Pass123456!",
	})
	if respDirect.StatusCode != http.StatusForbidden {
		t.Fatalf("expected direct users registration blocked in invite_only mode, got %d", respDirect.StatusCode)
	}
	respNoInv, _ := env.doJSON(http.MethodPost, "/api/renovation/v1/auth/register", "", map[string]any{
		"email":    "blocked_noinv@example.test",
		"password": "Pass123456!",
		"name":     "无邀请码",
	})
	if respNoInv.StatusCode != http.StatusForbidden {
		t.Fatalf("expected register without invite blocked, got %d", respNoInv.StatusCode)
	}
	validInv := m4CreateInvite(t, env, owner.Token, projID, "family_admin")
	respWithInv, bodyWithInv := env.doJSON(http.MethodPost, "/api/renovation/v1/auth/register", "", map[string]any{
		"email":      "invited_ok@example.test",
		"password":   "Pass123456!",
		"name":       "受邀用户",
		"inviteCode": validInv,
	})
	if respWithInv.StatusCode != http.StatusCreated {
		t.Fatalf("expected invite_only registration with valid invite to succeed, got %d %s", respWithInv.StatusCode, string(bodyWithInv))
	}

	// 密码重置请求返回 200 且不枚举账号
	respReset, _ := env.doJSON(http.MethodPost, "/api/renovation/v1/auth/password-reset/request", "", map[string]any{
		"email": "not_exist@example.test",
	})
	if respReset.StatusCode != http.StatusOK {
		t.Fatalf("expected password reset request 200, got %d", respReset.StatusCode)
	}

	// 限流测试：阈值设为 2 次/分钟，第 3 次返回 429
	ops.ResetRateLimiter()
	t.Setenv("RENOJOT_AUTH_RATE_LIMIT_PER_MIN", "2")
	for i := 0; i < 2; i++ {
		r, _ := env.doJSON(http.MethodPost, "/api/renovation/v1/auth/password-reset/request", "", map[string]any{
			"email": "rate@example.test",
		})
		if r.StatusCode != http.StatusOK {
			t.Fatalf("call %d expected 200, got %d", i+1, r.StatusCode)
		}
	}
	respLimit, limitBody := env.doJSON(http.MethodPost, "/api/renovation/v1/auth/password-reset/request", "", map[string]any{
		"email": "rate@example.test",
	})
	if respLimit.StatusCode != http.StatusTooManyRequests || !strings.Contains(string(limitBody), "rate_limited") {
		t.Fatalf("expected 429 rate_limited on 3rd call, got %d %s", respLimit.StatusCode, string(limitBody))
	}
	ops.ResetRateLimiter()
}

func TestM4OwnershipTransferProjectDeleteAccountDeleteAndOpsIsolation(t *testing.T) {
	ops.ResetRateLimiter()
	env := startTestEnv(t, "")
	defer env.close()

	owner := env.registerAndLogin("m4_own@example.test", "Pass123456!", "原所有者")
	admin := env.registerAndLogin("m4_adm@example.test", "Pass123456!", "家庭管理员")
	foreman := env.registerAndLogin("m4_fm@example.test", "Pass123456!", "工长")

	projID := m4CreateProject(t, env, owner.Token, "转让注销测试房")
	admInv := m4CreateInvite(t, env, owner.Token, projID, "family_admin")
	m4AcceptInvite(t, env, admin.Token, admInv)
	fmInv := m4CreateInvite(t, env, owner.Token, projID, "collaborator")
	m4AcceptInvite(t, env, foreman.Token, fmInv)

	// 1. 普通账号（含所有者/管理员/工长）绝不能访问 PocketBase 运维管理接口
	opsPaths := []string{"/api/backups", "/api/settings", "/api/logs", "/api/collections"}
	for _, u := range []authUser{owner, admin, foreman} {
		for _, p := range opsPaths {
			r, _ := env.doJSON(http.MethodGet, p, u.Token, nil)
			if r.StatusCode != http.StatusUnauthorized && r.StatusCode != http.StatusForbidden {
				t.Fatalf("ordinary user %s accessed ops endpoint %s with status %d", u.Email, p, r.StatusCode)
			}
		}
	}

	// 2. 原所有者名下尚有负责项目时，直接注销账号应被阻止（409 owns_active_projects）
	rBlocked, delBody := env.doJSON(http.MethodPost, "/api/renovation/v1/auth/delete-account", owner.Token, map[string]any{
		"password": "Pass123456!",
	})
	if rBlocked.StatusCode != http.StatusConflict || !strings.Contains(string(delBody), "owns_active_projects") {
		t.Fatalf("expected owner account deletion blocked while owning project, got %d %s", rBlocked.StatusCode, string(delBody))
	}

	// 3. 查成员列表找到家庭管理员的 membershipId，将所有权转让给家庭管理员
	_, memBody := env.doJSON(http.MethodGet, "/api/renovation/v1/projects/"+projID+"/members", owner.Token, nil)
	var memResp struct {
		Items []struct {
			ID     string `json:"id"`
			UserID string `json:"userId"`
			Role   string `json:"role"`
		} `json:"items"`
	}
	_ = json.Unmarshal(memBody, &memResp)
	var adminMemberID string
	for _, m := range memResp.Items {
		if m.UserID == admin.ID {
			adminMemberID = m.ID
		}
	}
	if adminMemberID == "" {
		t.Fatalf("admin membership not found")
	}

	rTransfer, trBody := env.doJSON(http.MethodPost, "/api/renovation/v1/projects/"+projID+"/transfer-ownership", owner.Token, map[string]any{
		"targetMemberId": adminMemberID,
	})
	if rTransfer.StatusCode != http.StatusOK {
		t.Fatalf("transfer ownership failed: %d %s", rTransfer.StatusCode, string(trBody))
	}

	// 验证审计日志记录了转让事件；工长不得查看审计日志
	rAudit, auditBody := env.doJSON(http.MethodGet, "/api/renovation/v1/projects/"+projID+"/audit-logs", admin.Token, nil)
	if rAudit.StatusCode != http.StatusOK || !strings.Contains(string(auditBody), "transfer_ownership") {
		t.Fatalf("expected transfer_ownership audit log, got %d %s", rAudit.StatusCode, string(auditBody))
	}
	rFmAudit, _ := env.doJSON(http.MethodGet, "/api/renovation/v1/projects/"+projID+"/audit-logs", foreman.Token, nil)
	if rFmAudit.StatusCode != http.StatusForbidden {
		t.Fatalf("foreman should not read audit logs, got %d", rFmAudit.StatusCode)
	}

	// 4. 原所有者降级为家庭管理员后，可以顺利注销自己的账号
	rDelOk, delOkBody := env.doJSON(http.MethodPost, "/api/renovation/v1/auth/delete-account", owner.Token, map[string]any{
		"password": "Pass123456!",
	})
	if rDelOk.StatusCode != http.StatusOK {
		t.Fatalf("expected demoted owner account deletion to succeed, got %d %s", rDelOk.StatusCode, string(delOkBody))
	}

	// 5. 新所有者删除项目：确认名错误被拒，确认名正确则彻底删除
	rWrongName, _ := env.doJSON(http.MethodDelete, "/api/renovation/v1/projects/"+projID, admin.Token, map[string]any{
		"confirmName": "写错了",
	})
	if rWrongName.StatusCode != http.StatusBadRequest {
		t.Fatalf("expected 400 on wrong confirmName, got %d", rWrongName.StatusCode)
	}
	rDelProj, delProjBody := env.doJSON(http.MethodDelete, "/api/renovation/v1/projects/"+projID, admin.Token, map[string]any{
		"confirmName": "转让注销测试房",
	})
	if rDelProj.StatusCode != http.StatusOK {
		t.Fatalf("expected project deletion 200, got %d %s", rDelProj.StatusCode, string(delProjBody))
	}
	rAfterDel, _ := env.doJSON(http.MethodGet, "/api/renovation/v1/projects/"+projID+"/records", admin.Token, nil)
	if rAfterDel.StatusCode != http.StatusNotFound && rAfterDel.StatusCode != http.StatusForbidden {
		t.Fatalf("expected deleted project inaccessible, got %d", rAfterDel.StatusCode)
	}
}

func TestM4BackupRestoreAndUpgradeDrill(t *testing.T) {
	ops.ResetRateLimiter()
	sourceDir := t.TempDir()
	env1 := startTestEnv(t, sourceDir)

	owner := env1.registerAndLogin("drill@example.test", "Pass123456!", "演练业主")
	projID := m4CreateProject(t, env1, owner.Token, "备份恢复演练房")

	origPNG := m4MakeTinyPNG(t)
	origHash := sha256Hex(origPNG)
	stRec, recBody := m4PostMultipart(t, env1, owner.Token, "/api/renovation/v1/projects/"+projID+"/records", map[string]string{
		"content":    "恢复演练必查记录",
		"roomName":   "主卧",
		"clientOpId": "drill-op-1",
	}, "drill.png", origPNG)
	if stRec != http.StatusCreated {
		t.Fatalf("create drill record failed: %d %s", stRec, string(recBody))
	}
	var createdRec struct {
		Attachments []struct {
			ID           string `json:"id"`
			CollectionID string `json:"collectionId"`
			FileName     string `json:"fileName"`
		} `json:"attachments"`
	}
	_ = json.Unmarshal(recBody, &createdRec)
	if len(createdRec.Attachments) != 1 {
		t.Fatalf("expected 1 attachment, got %d", len(createdRec.Attachments))
	}
	att0 := createdRec.Attachments[0]

	// 停止源实例并将完整数据目录（SQLite + 受保护本地附件）备份复制到全新隔离恢复目录
	env1.close()

	restoredDir := t.TempDir()
	if err := copyDirRecursive(sourceDir, restoredDir); err != nil {
		t.Fatalf("copy backup dir failed: %v", err)
	}

	// 在隔离恢复目录拉起新实例（同时验证迁移幂等重放）
	env2 := startTestEnv(t, restoredDir)
	defer env2.close()

	// 重新登录并验证数据与受保护原图 SHA-256 完整性
	rLogin, loginBody := env2.doJSON(http.MethodPost, "/api/collections/users/auth-with-password", "", map[string]any{
		"identity": "drill@example.test",
		"password": "Pass123456!",
	})
	if rLogin.StatusCode != http.StatusOK {
		t.Fatalf("login after restore failed: %d %s", rLogin.StatusCode, string(loginBody))
	}
	var loginRes struct {
		Token string `json:"token"`
	}
	_ = json.Unmarshal(loginBody, &loginRes)

	rList, listBody := env2.doJSON(http.MethodGet, "/api/renovation/v1/projects/"+projID+"/records", loginRes.Token, nil)
	if rList.StatusCode != http.StatusOK || !strings.Contains(string(listBody), "恢复演练必查记录") {
		t.Fatalf("restored records mismatch: %d %s", rList.StatusCode, string(listBody))
	}

	rTok, tokBody := env2.doJSON(http.MethodPost, "/api/files/token", loginRes.Token, nil)
	if rTok.StatusCode != http.StatusOK {
		t.Fatalf("fetch file token after restore failed: %d %s", rTok.StatusCode, string(tokBody))
	}
	var tokRes struct {
		Token string `json:"token"`
	}
	_ = json.Unmarshal(tokBody, &tokRes)

	fileURL := "/api/files/" + att0.CollectionID + "/" + att0.ID + "/" + att0.FileName + "?token=" + tokRes.Token
	imgBytes, imgSt := m4RawGet(t, env2, fileURL, "")
	if imgSt != http.StatusOK {
		t.Fatalf("restored attachment download failed: %d", imgSt)
	}
	if sha256Hex(imgBytes) != origHash {
		t.Fatalf("restored attachment hash mismatch: got %s want %s", sha256Hex(imgBytes), origHash)
	}
}

func m4CreateProject(t *testing.T, env *testEnv, token, name string) string {
	t.Helper()
	resp, body := env.doJSON(http.MethodPost, "/api/renovation/v1/projects", token, map[string]any{"name": name})
	if resp.StatusCode != http.StatusCreated {
		t.Fatalf("create project failed: %d %s", resp.StatusCode, string(body))
	}
	var out struct {
		ID string `json:"id"`
	}
	_ = json.Unmarshal(body, &out)
	return out.ID
}

func m4CreateInvite(t *testing.T, env *testEnv, token, projID, role string) string {
	t.Helper()
	resp, body := env.doJSON(http.MethodPost, "/api/renovation/v1/projects/"+projID+"/invitations", token, map[string]any{"role": role})
	if resp.StatusCode != http.StatusCreated {
		t.Fatalf("create invite failed: %d %s", resp.StatusCode, string(body))
	}
	var out struct {
		Code string `json:"code"`
	}
	_ = json.Unmarshal(body, &out)
	return out.Code
}

func m4AcceptInvite(t *testing.T, env *testEnv, token, code string) {
	t.Helper()
	resp, body := env.doJSON(http.MethodPost, "/api/renovation/v1/invitations/accept", token, map[string]any{"code": code})
	if resp.StatusCode != http.StatusOK {
		t.Fatalf("accept invite failed: %d %s", resp.StatusCode, string(body))
	}
}

func m4PostMultipart(t *testing.T, env *testEnv, token, path string, fields map[string]string, filename string, data []byte) (int, []byte) {
	t.Helper()
	var buf bytes.Buffer
	mw := multipart.NewWriter(&buf)
	for k, v := range fields {
		_ = mw.WriteField(k, v)
	}
	fw, err := mw.CreateFormFile("files", filename)
	if err != nil {
		t.Fatalf("create form file: %v", err)
	}
	_, _ = fw.Write(data)
	_ = mw.Close()

	req, err := http.NewRequest(http.MethodPost, env.server.URL+path, &buf)
	if err != nil {
		t.Fatalf("new multipart req: %v", err)
	}
	req.Header.Set("Content-Type", mw.FormDataContentType())
	req.Header.Set("Authorization", "Bearer "+token)
	resp, err := http.DefaultClient.Do(req)
	if err != nil {
		t.Fatalf("do multipart req: %v", err)
	}
	defer resp.Body.Close()
	body, _ := io.ReadAll(resp.Body)
	return resp.StatusCode, body
}

func m4RawGet(t *testing.T, env *testEnv, path, token string) ([]byte, int) {
	t.Helper()
	req, err := http.NewRequest(http.MethodGet, env.server.URL+path, nil)
	if err != nil {
		t.Fatalf("new req: %v", err)
	}
	if token != "" {
		req.Header.Set("Authorization", "Bearer "+token)
	}
	resp, err := http.DefaultClient.Do(req)
	if err != nil {
		t.Fatalf("do req: %v", err)
	}
	defer resp.Body.Close()
	body, _ := io.ReadAll(resp.Body)
	return body, resp.StatusCode
}

func sha256Hex(b []byte) string {
	sum := sha256.Sum256(b)
	return hex.EncodeToString(sum[:])
}

func m4MakeTinyPNG(t *testing.T) []byte {
	t.Helper()
	img := image.NewRGBA(image.Rect(0, 0, 2, 2))
	img.Set(0, 0, color.RGBA{R: 46, G: 107, B: 94, A: 255})
	var buf bytes.Buffer
	if err := png.Encode(&buf, img); err != nil {
		t.Fatalf("encode png: %v", err)
	}
	return buf.Bytes()
}

func readZipTextFiles(t *testing.T, zr *zip.Reader) map[string]string {
	t.Helper()
	out := make(map[string]string, len(zr.File))
	for _, f := range zr.File {
		rc, err := f.Open()
		if err != nil {
			t.Fatalf("open zip entry %s: %v", f.Name, err)
		}
		b, _ := io.ReadAll(rc)
		_ = rc.Close()
		out[f.Name] = string(b)
	}
	return out
}

func copyDirRecursive(src, dst string) error {
	return filepath.Walk(src, func(path string, info os.FileInfo, err error) error {
		if err != nil {
			return err
		}
		rel, err := filepath.Rel(src, path)
		if err != nil {
			return err
		}
		target := filepath.Join(dst, rel)
		if info.IsDir() {
			return os.MkdirAll(target, 0o755)
		}
		data, err := os.ReadFile(path)
		if err != nil {
			return err
		}
		return os.WriteFile(target, data, info.Mode())
	})
}
