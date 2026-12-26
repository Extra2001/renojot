package app

import (
	"fmt"
	"io"
	"io/fs"
	"net/http"
	"strconv"
	"strings"

	"github.com/pocketbase/pocketbase/core"
	"github.com/pocketbase/pocketbase/tools/router"
)

// webStaticHandler serves the bundled Flutter Web directory. Static assets
// require revalidation on every request, and precompressed .gz siblings are
// used when the client accepts gzip.
func webStaticHandler(web fs.FS) func(*core.RequestEvent) error {
	return func(e *core.RequestEvent) error {
		name := strings.TrimPrefix(e.Request.URL.Path, "/")
		if name == "" {
			name = "index.html"
		}
		if !fs.ValidPath(name) || strings.HasPrefix(name, ".") || strings.Contains(name, "/.") || strings.HasSuffix(name, ".gz") {
			return router.ErrFileNotFound
		}
		info, err := fs.Stat(web, name)
		if err != nil || !info.Mode().IsRegular() {
			return router.ErrFileNotFound
		}

		var file fs.File
		compressed := false
		if acceptsGzip(e.Request.Header.Get("Accept-Encoding")) {
			if gzInfo, gzErr := fs.Stat(web, name+".gz"); gzErr == nil && gzInfo.Mode().IsRegular() {
				if gzFile, openErr := web.Open(name + ".gz"); openErr == nil {
					file = gzFile
					compressed = true
				}
			}
		}
		if file == nil {
			opened, openErr := web.Open(name)
			if openErr != nil {
				return router.ErrFileNotFound
			}
			file = opened
		}
		defer file.Close()
		seeker, ok := file.(io.ReadSeeker)
		if !ok {
			return router.ErrFileNotFound
		}

		etag := fmt.Sprintf(`"%x-%x`, info.Size(), info.ModTime().UnixNano())
		if compressed {
			etag += "-gz"
		}
		etag += `"`
		header := e.Response.Header()
		header.Set("Cache-Control", "no-cache")
		header.Set("Vary", "Accept-Encoding")
		header.Set("ETag", etag)
		if compressed {
			header.Set("Content-Encoding", "gzip")
		}
		http.ServeContent(e.Response, e.Request, name, info.ModTime(), seeker)
		return nil
	}
}

func acceptsGzip(header string) bool {
	gzipQ, wildcardQ := -1.0, -1.0
	for _, raw := range strings.Split(header, ",") {
		fields := strings.Split(strings.TrimSpace(raw), ";")
		encoding := strings.ToLower(strings.TrimSpace(fields[0]))
		if encoding != "gzip" && encoding != "*" {
			continue
		}
		q := 1.0
		for _, param := range fields[1:] {
			key, value, ok := strings.Cut(strings.TrimSpace(param), "=")
			if !ok || !strings.EqualFold(strings.TrimSpace(key), "q") {
				continue
			}
			parsed, err := strconv.ParseFloat(strings.TrimSpace(value), 64)
			if err != nil || parsed < 0 || parsed > 1 {
				q = 0
			} else {
				q = parsed
			}
		}
		if encoding == "gzip" {
			gzipQ = q
		} else {
			wildcardQ = q
		}
	}
	if gzipQ >= 0 {
		return gzipQ > 0
	}
	return wildcardQ > 0
}
