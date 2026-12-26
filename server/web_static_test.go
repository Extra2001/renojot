package main_test

import (
	"bytes"
	"compress/gzip"
	"io"
	"net/http"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

func gzipBody(t *testing.T, body string) []byte {
	t.Helper()
	var buf bytes.Buffer
	zw := gzip.NewWriter(&buf)
	if _, err := zw.Write([]byte(body)); err != nil {
		t.Fatal(err)
	}
	if err := zw.Close(); err != nil {
		t.Fatal(err)
	}
	return buf.Bytes()
}

func TestWebStaticCompressionAndCacheHeaders(t *testing.T) {
	dir := t.TempDir()
	write := func(name string, data []byte) {
		t.Helper()
		full := filepath.Join(dir, name)
		if err := os.MkdirAll(filepath.Dir(full), 0o700); err != nil {
			t.Fatal(err)
		}
		if err := os.WriteFile(full, data, 0o600); err != nil {
			t.Fatal(err)
		}
	}
	body := strings.Repeat("console.log('renojot');\n", 64)
	gz := gzipBody(t, body)
	write("index.html", []byte("<!doctype html>"))
	write("main.dart.js", []byte(body))
	write("main.dart.js.gz", gz)
	write("canvaskit/app.js", []byte("nested"))
	write(".hidden", []byte("secret"))

	t.Setenv("RENOJOT_WEB_DIR", dir)
	env := startTestEnv(t, "")
	defer env.close()

	client := &http.Client{Transport: &http.Transport{DisableCompression: true}}
	get := func(path, acceptEncoding, ifNoneMatch string) (*http.Response, []byte) {
		t.Helper()
		req, err := http.NewRequest(http.MethodGet, env.server.URL+path, nil)
		if err != nil {
			t.Fatal(err)
		}
		if acceptEncoding != "" {
			req.Header.Set("Accept-Encoding", acceptEncoding)
		}
		if ifNoneMatch != "" {
			req.Header.Set("If-None-Match", ifNoneMatch)
		}
		resp, err := client.Do(req)
		if err != nil {
			t.Fatal(err)
		}
		defer resp.Body.Close()
		data, err := io.ReadAll(resp.Body)
		if err != nil {
			t.Fatal(err)
		}
		return resp, data
	}

	resp, data := get("/", "", "")
	if resp.StatusCode != http.StatusOK || string(data) != "<!doctype html>" {
		t.Fatalf("root: %d %q", resp.StatusCode, data)
	}
	if got := resp.Header.Get("Cache-Control"); got != "no-cache" {
		t.Fatalf("index Cache-Control = %q", got)
	}
	if got := resp.Header.Get("Vary"); got != "Accept-Encoding" {
		t.Fatalf("index Vary = %q", got)
	}
	identityTag := resp.Header.Get("ETag")
	if identityTag == "" || strings.Contains(identityTag, "-gz") {
		t.Fatalf("index ETag = %q", identityTag)
	}

	resp, data = get("/main.dart.js", "gzip, deflate", "")
	if resp.StatusCode != http.StatusOK || !bytes.Equal(data, gz) {
		t.Fatalf("gzip asset: %d %d bytes", resp.StatusCode, len(data))
	}
	if got := resp.Header.Get("Content-Encoding"); got != "gzip" {
		t.Fatalf("gzip Content-Encoding = %q", got)
	}
	if got := resp.Header.Get("Content-Type"); !strings.HasPrefix(got, "text/javascript") {
		t.Fatalf("gzip Content-Type = %q", got)
	}
	gzipTag := resp.Header.Get("ETag")
	if gzipTag == identityTag || !strings.Contains(gzipTag, "-gz") {
		t.Fatalf("gzip ETag = %q", gzipTag)
	}

	for _, accept := range []string{"", "gzip;q=0", "br", "gzip;q=0, *;q=1"} {
		resp, data = get("/main.dart.js", accept, "")
		if resp.StatusCode != http.StatusOK || string(data) != body || resp.Header.Get("Content-Encoding") != "" {
			t.Fatalf("identity Accept-Encoding %q: %d %q", accept, resp.StatusCode, resp.Header.Get("Content-Encoding"))
		}
	}
	resp, data = get("/main.dart.js", "*;q=1", "")
	if resp.StatusCode != http.StatusOK || !bytes.Equal(data, gz) || resp.Header.Get("Content-Encoding") != "gzip" {
		t.Fatalf("wildcard gzip: %d %q", resp.StatusCode, resp.Header.Get("Content-Encoding"))
	}

	resp, data = get("/main.dart.js", "gzip", identityTag)
	if resp.StatusCode != http.StatusOK || !bytes.Equal(data, gz) {
		t.Fatalf("mismatched ETag: %d %d bytes", resp.StatusCode, len(data))
	}
	resp, data = get("/main.dart.js", "gzip", gzipTag)
	if resp.StatusCode != http.StatusNotModified || len(data) != 0 {
		t.Fatalf("matching gzip ETag: %d %d bytes", resp.StatusCode, len(data))
	}
	resp, data = get("/", "", identityTag)
	if resp.StatusCode != http.StatusNotModified || len(data) != 0 {
		t.Fatalf("matching index ETag: %d %d bytes", resp.StatusCode, len(data))
	}

	resp, data = get("/canvaskit/app.js", "", "")
	if resp.StatusCode != http.StatusOK || string(data) != "nested" {
		t.Fatalf("nested asset: %d %q", resp.StatusCode, data)
	}
	for _, path := range []string{"/.hidden", "/main.dart.js.gz", "/missing.js"} {
		resp, _ = get(path, "gzip", "")
		if resp.StatusCode != http.StatusNotFound {
			t.Fatalf("%s: expected 404, got %d", path, resp.StatusCode)
		}
	}
}
