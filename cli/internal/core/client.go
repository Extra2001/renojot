package core

import (
	"bytes"
	"context"
	"encoding/json"
	"fmt"
	"io"
	"mime"
	"mime/multipart"
	"net/http"
	"net/url"
	"os"
	"path/filepath"
	"regexp"
	"sort"
	"strings"
)

// CallOptions adjusts authentication, query, headers, or public access per request.
type CallOptions struct {
	Public     bool
	SkipDryRun bool
	Query      url.Values
	Headers    map[string]string
}

// FileUpload describes one multipart file part; either Path or Data is set.
type FileUpload struct {
	Field string
	Name  string
	Path  string
	Data  []byte
	Size  int64
}

// APIPath joins and escapes segments under /api/renovation/v1.
func APIPath(segments ...string) string {
	escaped := make([]string, len(segments))
	for i, s := range segments {
		escaped[i] = url.PathEscape(s)
	}
	return "/api/renovation/v1/" + strings.Join(escaped, "/")
}

// NewFileUpload builds a file part from a path or "-" for stdin.
func (a *App) NewFileUpload(field, arg, overrideName string) (FileUpload, error) {
	if strings.TrimSpace(arg) == "" {
		return FileUpload{}, UsageError("missing_file", "缺少文件路径")
	}
	if arg == "-" {
		if overrideName == "" {
			return FileUpload{}, UsageError("missing_file_name", "从标准输入读取文件时必须提供文件名")
		}
		data, err := io.ReadAll(a.In)
		if err != nil {
			return FileUpload{}, UsageError("read_file_failed", "读取标准输入失败: "+err.Error())
		}
		return FileUpload{Field: field, Name: overrideName, Data: data, Size: int64(len(data))}, nil
	}
	info, err := os.Stat(arg)
	if err != nil {
		return FileUpload{}, UsageError("file_not_found", "无法读取文件 "+arg+": "+err.Error())
	}
	if info.IsDir() {
		return FileUpload{}, UsageError("invalid_file", "文件路径是目录: "+arg)
	}
	name := filepath.Base(arg)
	if overrideName != "" {
		name = overrideName
	}
	return FileUpload{Field: field, Name: name, Path: arg, Size: info.Size()}, nil
}

// DoJSON sends an authenticated JSON request with default options.
func (a *App) DoJSON(method, path string, body any) (any, error) {
	return a.CallJSON(method, path, body, nil)
}

// DoPublicJSON sends a JSON request without authentication.
func (a *App) DoPublicJSON(method, path string, body any) (any, error) {
	return a.CallJSON(method, path, body, &CallOptions{Public: true})
}

// CallJSON sends a JSON request, handles dry-run, auth refresh, and structured errors.
func (a *App) CallJSON(method, path string, body any, opts *CallOptions) (any, error) {
	if err := a.ensureLoaded(); err != nil {
		return nil, err
	}
	if opts == nil {
		opts = &CallOptions{}
	}
	if !opts.SkipDryRun {
		if err := a.maybeDryRunJSON(method, path, opts.Query, body); err != nil {
			return nil, err
		}
	}

	var bodyBytes []byte
	contentType := ""
	if body != nil {
		b, err := json.Marshal(body)
		if err != nil {
			return nil, UsageError("invalid_body", "无法编码请求体: "+err.Error())
		}
		bodyBytes = b
		contentType = "application/json"
	} else if method == http.MethodPost {
		bodyBytes = []byte("{}")
		contentType = "application/json"
	}

	makeBody := func() (io.ReadCloser, string, int64, error) {
		if bodyBytes == nil {
			return nil, "", 0, nil
		}
		return io.NopCloser(bytes.NewReader(bodyBytes)), contentType, int64(len(bodyBytes)), nil
	}
	resp, err := a.sendRequest(method, path, opts.Query, opts.Headers, opts.Public, makeBody)
	if err != nil {
		return nil, err
	}
	defer resp.Body.Close()
	data, err := io.ReadAll(resp.Body)
	if err != nil {
		return nil, &Error{Code: "network_error", Message: "读取响应失败: " + err.Error(), ExitCode: 1}
	}
	if resp.StatusCode < 200 || resp.StatusCode >= 300 {
		return nil, parseAPIError(resp.StatusCode, data)
	}
	if len(bytes.TrimSpace(data)) == 0 {
		return nil, nil
	}
	v, err := decodeJSON(data)
	if err != nil {
		snippet := string(data)
		if len(snippet) > 200 {
			snippet = snippet[:200] + "..."
		}
		return nil, &Error{
			Code:     "invalid_response",
			Message:  "服务端返回了无法解析的数据",
			Status:   resp.StatusCode,
			Details:  snippet,
			ExitCode: 1,
		}
	}
	return v, nil
}

// CallMultipart uploads multipart form fields and files, returning decoded JSON.
func (a *App) CallMultipart(method, path string, fields map[string]string, files []FileUpload) (any, error) {
	if err := a.ensureLoaded(); err != nil {
		return nil, err
	}
	if a.DryRun && method != http.MethodGet && method != http.MethodHead {
		fileList := make([]map[string]any, 0, len(files))
		for _, f := range files {
			item := map[string]any{"field": f.Field, "name": f.Name, "size": f.Size}
			if f.Path != "" {
				item["path"] = f.Path
			}
			fileList = append(fileList, item)
		}
		payload := map[string]any{
			"dryRun": true,
			"method": method,
			"url":    a.buildURL(path, nil),
			"multipart": map[string]any{
				"fields": redactValue(fields),
				"files":  fileList,
			},
		}
		if err := a.emitRaw(payload); err != nil {
			return nil, &Error{Code: "output_error", Message: err.Error(), ExitCode: 1}
		}
		return nil, ErrDryRun
	}

	makeBody := func() (io.ReadCloser, string, int64, error) {
		pr, pw := io.Pipe()
		mw := multipart.NewWriter(pw)
		ct := mw.FormDataContentType()
		go func() {
			err := writeMultipartParts(mw, fields, files)
			if err == nil {
				err = mw.Close()
			}
			_ = pw.CloseWithError(err)
		}()
		return pr, ct, -1, nil
	}
	resp, err := a.sendRequest(method, path, nil, nil, false, makeBody)
	if err != nil {
		return nil, err
	}
	defer resp.Body.Close()
	data, err := io.ReadAll(resp.Body)
	if err != nil {
		return nil, &Error{Code: "network_error", Message: "读取响应失败: " + err.Error(), ExitCode: 1}
	}
	if resp.StatusCode < 200 || resp.StatusCode >= 300 {
		return nil, parseAPIError(resp.StatusCode, data)
	}
	if len(bytes.TrimSpace(data)) == 0 {
		return nil, nil
	}
	v, err := decodeJSON(data)
	if err != nil {
		snippet := string(data)
		if len(snippet) > 200 {
			snippet = snippet[:200] + "..."
		}
		return nil, &Error{
			Code:     "invalid_response",
			Message:  "服务端返回了无法解析的数据",
			Status:   resp.StatusCode,
			Details:  snippet,
			ExitCode: 1,
		}
	}
	return v, nil
}

type bodyFactory func() (io.ReadCloser, string, int64, error)

func (a *App) sendRequest(method, path string, query url.Values, headers map[string]string, public bool, makeBody bodyFactory) (*http.Response, error) {
	if err := a.ensureLoaded(); err != nil {
		return nil, err
	}
	if !public && a.resolvedToken == "" {
		return nil, &Error{
			Code:     "not_logged_in",
			Message:  "未登录当前服务器：请先运行 renojot auth login，或通过 --server 与 RENOJOT_TOKEN 指定对应服务器的登录令牌",
			ExitCode: 1,
		}
	}
	for attempt := 0; attempt < 2; attempt++ {
		var body io.ReadCloser
		var contentType string
		var length int64
		if makeBody != nil {
			var err error
			body, contentType, length, err = makeBody()
			if err != nil {
				return nil, &Error{Code: "request_error", Message: "准备请求体失败: " + err.Error(), ExitCode: 1}
			}
		}
		req, err := http.NewRequestWithContext(context.Background(), method, a.buildURL(path, query), body)
		if err != nil {
			if body != nil {
				_ = body.Close()
			}
			return nil, UsageError("invalid_url", "构造请求失败: "+err.Error())
		}
		req.Header.Set("Accept", "application/json")
		req.Header.Set("User-Agent", "renojot-cli/"+Version)
		if contentType != "" {
			req.Header.Set("Content-Type", contentType)
		}
		for k, v := range headers {
			req.Header.Set(k, v)
		}
		if !public && a.resolvedToken != "" {
			req.Header.Set("Authorization", "Bearer "+a.resolvedToken)
		}
		if body != nil && length >= 0 {
			req.ContentLength = length
		}
		resp, err := a.httpClient.Do(req)
		if err != nil {
			if body != nil {
				_ = body.Close()
			}
			return nil, &Error{Code: "network_error", Message: "网络请求失败: " + sanitizeErrorMessage(err.Error()), ExitCode: 1}
		}
		if resp.StatusCode == http.StatusUnauthorized && !public && attempt == 0 && a.resolvedToken != "" {
			_ = resp.Body.Close()
			if body != nil {
				_ = body.Close()
			}
			if rerr := a.refreshToken(); rerr != nil {
				return nil, rerr
			}
			continue
		}
		return resp, nil
	}
	return nil, &Error{Code: "authentication_failed", Message: "登录已过期，请重新登录", Status: 401, ExitCode: 1}
}

// CallRaw sends a request and returns the streaming response for 2xx statuses.
func (a *App) CallRaw(method, path string, query url.Values, public bool, headers map[string]string) (*http.Response, error) {
	if err := a.ensureLoaded(); err != nil {
		return nil, err
	}
	resp, err := a.sendRequest(method, path, query, headers, public, nil)
	if err != nil {
		return nil, err
	}
	if resp.StatusCode < 200 || resp.StatusCode >= 300 {
		data, _ := io.ReadAll(resp.Body)
		_ = resp.Body.Close()
		return nil, parseAPIError(resp.StatusCode, data)
	}
	return resp, nil
}

// DownloadResult describes a completed download.
type DownloadResult struct {
	Saved       string `json:"saved,omitempty"`
	Bytes       int64  `json:"bytes"`
	ContentType string `json:"contentType,omitempty"`
	Stdout      bool   `json:"-"`
}

// Download streams a GET response to --out (default: server filename), or "-" for stdout.
func (a *App) Download(path string, query url.Values, outPath, fallbackName string, public bool) (*DownloadResult, error) {
	resp, err := a.CallRaw(http.MethodGet, path, query, public, nil)
	if err != nil {
		return nil, err
	}
	defer resp.Body.Close()
	ct := resp.Header.Get("Content-Type")
	if outPath == "" {
		name := filenameFromDisposition(resp.Header.Get("Content-Disposition"))
		if name == "" {
			name = fallbackName
		}
		if name == "" {
			name = "download.bin"
		}
		outPath = filepath.Base(name)
	}
	if outPath == "-" {
		n, err := io.Copy(a.Out, resp.Body)
		if err != nil {
			return nil, &Error{Code: "download_failed", Message: "写入标准输出失败: " + err.Error(), ExitCode: 1}
		}
		return &DownloadResult{Bytes: n, ContentType: ct, Stdout: true}, nil
	}
	dir := filepath.Dir(outPath)
	if dir != "." && dir != "" {
		if err := os.MkdirAll(dir, 0o755); err != nil {
			return nil, &Error{Code: "download_failed", Message: "创建目录失败: " + err.Error(), ExitCode: 1}
		}
	}
	tmp, err := os.CreateTemp(dir, ".renojot-download-*")
	if err != nil {
		return nil, &Error{Code: "download_failed", Message: "创建临时文件失败: " + err.Error(), ExitCode: 1}
	}
	tmpName := tmp.Name()
	defer func() { _ = os.Remove(tmpName) }()
	n, copyErr := io.Copy(tmp, resp.Body)
	closeErr := tmp.Close()
	if copyErr != nil {
		return nil, &Error{Code: "download_failed", Message: "下载中断: " + copyErr.Error(), ExitCode: 1}
	}
	if closeErr != nil {
		return nil, &Error{Code: "download_failed", Message: "写入文件失败: " + closeErr.Error(), ExitCode: 1}
	}
	if err := os.Chmod(tmpName, 0o644); err != nil {
		return nil, &Error{Code: "download_failed", Message: "设置文件权限失败: " + err.Error(), ExitCode: 1}
	}
	if err := os.Rename(tmpName, outPath); err != nil {
		return nil, &Error{Code: "download_failed", Message: "保存文件失败: " + err.Error(), ExitCode: 1}
	}
	return &DownloadResult{Saved: outPath, Bytes: n, ContentType: ct}, nil
}

// RefreshSession validates the stored token via auth-refresh and persists the new token.
func (a *App) RefreshSession() (map[string]any, error) {
	return a.doRefresh()
}

func (a *App) refreshToken() error {
	_, err := a.doRefresh()
	return err
}

func (a *App) doRefresh() (map[string]any, error) {
	if err := a.ensureLoaded(); err != nil {
		return nil, err
	}
	if a.resolvedToken == "" {
		return nil, &Error{
			Code:     "not_logged_in",
			Message:  "未登录当前服务器：请先运行 renojot auth login，或通过 --server 与 RENOJOT_TOKEN 指定对应服务器的登录令牌",
			ExitCode: 1,
		}
	}
	endpoint := a.buildURL("/api/collections/users/auth-refresh", nil)
	req, err := http.NewRequestWithContext(context.Background(), http.MethodPost, endpoint, nil)
	if err != nil {
		return nil, UsageError("invalid_url", "构造请求失败: "+sanitizeErrorMessage(err.Error()))
	}
	req.Header.Set("Accept", "application/json")
	req.Header.Set("User-Agent", "renojot-cli/"+Version)
	req.Header.Set("Authorization", "Bearer "+a.resolvedToken)
	resp, err := a.httpClient.Do(req)
	if err != nil {
		return nil, &Error{Code: "network_error", Message: "网络请求失败: " + sanitizeErrorMessage(err.Error()), ExitCode: 1}
	}
	defer resp.Body.Close()
	data, err := io.ReadAll(resp.Body)
	if err != nil {
		return nil, &Error{Code: "network_error", Message: "读取响应失败: " + err.Error(), ExitCode: 1}
	}
	if resp.StatusCode == http.StatusUnauthorized || resp.StatusCode == http.StatusForbidden {
		return nil, &Error{
			Code:     "unauthorized",
			Message:  "登录已过期或无效，请重新运行 renojot login",
			Status:   resp.StatusCode,
			ExitCode: 1,
		}
	}
	if resp.StatusCode < 200 || resp.StatusCode >= 300 {
		return nil, parseAPIError(resp.StatusCode, data)
	}
	v, err := decodeJSON(data)
	if err != nil {
		return nil, &Error{Code: "invalid_response", Message: "服务端返回了无法解析的数据", ExitCode: 1}
	}
	m, ok := v.(map[string]any)
	if !ok {
		return nil, &Error{Code: "invalid_response", Message: "刷新登录响应格式不正确", ExitCode: 1}
	}
	token, _ := m["token"].(string)
	if token == "" {
		return nil, &Error{Code: "invalid_response", Message: "刷新登录未返回 token", ExitCode: 1}
	}
	a.resolvedToken = token
	expires := TokenExpiry(token)
	rec, _ := m["record"].(map[string]any)
	email, name, id := "", "", ""
	if rec != nil {
		email, _ = rec["email"].(string)
		name, _ = rec["name"].(string)
		id, _ = rec["id"].(string)
	}
	if a.tokenFromConfig {
		key := a.resolvedServer
		cfg := a.cfg.Normalize()
		p := cfg.Profiles[key]
		p.Token = token
		p.TokenExpires = formatExpiry(expires)
		if email != "" {
			p.Email = email
		}
		if name != "" {
			p.UserName = name
		}
		if id != "" {
			p.UserID = id
		}
		cfg.Profiles[key] = p
		if err := SaveConfig(a.ConfigPath, cfg); err != nil {
			return nil, &Error{
				Code:     "config_write_failed",
				Message:  fmt.Sprintf("保存登录状态失败 (%s): %v", a.ConfigPath, err),
				ExitCode: 1,
			}
		}
		a.cfg = cfg.Normalize()
	}
	return m, nil
}

var tokenQueryPattern = regexp.MustCompile(`(?i)([?&]token=)[^&\s"'<>]+`)

// sanitizeErrorMessage strips short-lived file tokens that may appear in request URLs.
func sanitizeErrorMessage(s string) string {
	return tokenQueryPattern.ReplaceAllString(s, "${1}***")
}

func (a *App) buildURL(path string, query url.Values) string {
	full := a.resolvedServer + path
	if len(query) > 0 {
		full += "?" + query.Encode()
	}
	return full
}

func (a *App) maybeDryRunJSON(method, path string, query url.Values, body any) error {
	if !a.DryRun || method == http.MethodGet || method == http.MethodHead {
		return nil
	}
	payload := map[string]any{
		"dryRun": true,
		"method": method,
		"url":    a.buildURL(path, query),
	}
	if body != nil {
		payload["body"] = displayBody(body)
	} else if method == http.MethodPost {
		payload["body"] = map[string]any{}
	}
	if err := a.emitRaw(payload); err != nil {
		return &Error{Code: "output_error", Message: err.Error(), ExitCode: 1}
	}
	return ErrDryRun
}

func displayBody(body any) any {
	raw, err := json.Marshal(body)
	if err != nil {
		return fmt.Sprintf("%v", body)
	}
	v, err := decodeJSON(raw)
	if err != nil {
		return fmt.Sprintf("%v", body)
	}
	return redactValue(v)
}

func redactValue(v any) any {
	switch t := v.(type) {
	case map[string]any:
		out := make(map[string]any, len(t))
		for k, val := range t {
			lk := strings.ToLower(k)
			if lk == "password" || lk == "token" || lk == "passwordconfirm" {
				out[k] = "***"
				continue
			}
			out[k] = redactValue(val)
		}
		return out
	case map[string]string:
		out := make(map[string]any, len(t))
		for k, val := range t {
			lk := strings.ToLower(k)
			if lk == "password" || lk == "token" {
				out[k] = "***"
				continue
			}
			out[k] = val
		}
		return out
	case []any:
		out := make([]any, len(t))
		for i, item := range t {
			out[i] = redactValue(item)
		}
		return out
	default:
		return v
	}
}

func writeMultipartParts(mw *multipart.Writer, fields map[string]string, files []FileUpload) error {
	keys := make([]string, 0, len(fields))
	for k := range fields {
		keys = append(keys, k)
	}
	sort.Strings(keys)
	for _, k := range keys {
		if err := mw.WriteField(k, fields[k]); err != nil {
			return err
		}
	}
	for _, f := range files {
		part, err := mw.CreateFormFile(f.Field, f.Name)
		if err != nil {
			return err
		}
		if f.Data != nil {
			if _, err := part.Write(f.Data); err != nil {
				return err
			}
			continue
		}
		file, err := os.Open(f.Path)
		if err != nil {
			return err
		}
		_, copyErr := io.Copy(part, file)
		_ = file.Close()
		if copyErr != nil {
			return copyErr
		}
	}
	return nil
}

func decodeJSON(data []byte) (any, error) {
	dec := json.NewDecoder(bytes.NewReader(data))
	dec.UseNumber()
	var v any
	if err := dec.Decode(&v); err != nil {
		return nil, err
	}
	return v, nil
}

func parseAPIError(status int, body []byte) *Error {
	msg := strings.TrimSpace(string(body))
	code := fmt.Sprintf("http_%d", status)
	var details any
	if len(bytes.TrimSpace(body)) > 0 {
		if v, err := decodeJSON(body); err == nil {
			if payload, ok := v.(map[string]any); ok {
				if c, ok := payload["code"].(string); ok && strings.TrimSpace(c) != "" {
					code = c
				}
				if m, ok := payload["message"].(string); ok && strings.TrimSpace(m) != "" {
					msg = m
				} else if msg == "" {
					msg = http.StatusText(status)
				}
				rest := make(map[string]any)
				for k, val := range payload {
					if k == "code" || k == "message" || k == "status" {
						continue
					}
					rest[k] = val
				}
				if len(rest) > 0 {
					details = rest
				}
			}
		}
	}
	if strings.TrimSpace(msg) == "" {
		msg = http.StatusText(status)
	}
	if len(msg) > 500 {
		msg = msg[:500] + "..."
	}
	return &Error{Code: code, Message: msg, Status: status, Details: details, ExitCode: 1}
}

func filenameFromDisposition(cd string) string {
	if strings.TrimSpace(cd) == "" {
		return ""
	}
	_, params, err := mime.ParseMediaType(cd)
	if err != nil {
		return ""
	}
	name := strings.TrimSpace(params["filename"])
	if name == "" {
		return ""
	}
	return filepath.Base(name)
}
