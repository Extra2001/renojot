// Package upload bounds single-pass multipart requests before parsing.
package upload

import (
	"strings"

	"github.com/pocketbase/pocketbase/apis"
	"github.com/pocketbase/pocketbase/core"
	"github.com/pocketbase/pocketbase/tools/hook"
	"github.com/pocketbase/pocketbase/tools/router"
)

const Memory = 2 << 20

// PocketBase normally buffers a second, rewindable copy of every request.
// These routes consume multipart once. Keep the PB limit (including chunked
// bodies) around the underlying stream and normal behavior for JSON.
func Limit(maxBytes int64) *hook.Handler[*core.RequestEvent] {
	h := apis.BodyLimit(maxBytes)
	multipartLimit := h.Func
	h.Func = func(e *core.RequestEvent) error {
		if !strings.HasPrefix(e.Request.Header.Get("Content-Type"), "multipart/form-data") {
			return apis.BodyLimit(apis.DefaultMaxBodySize).Func(e)
		}
		if body, ok := e.Request.Body.(*router.RereadableReadCloser); ok {
			e.Request.Body = body.ReadCloser
		}
		defer func() {
			if form := e.Request.MultipartForm; form != nil {
				if err := form.RemoveAll(); err != nil {
					e.App.Logger().Error("cleanup multipart", "error", err)
				}
			}
		}()
		return multipartLimit(e)
	}
	return h
}
