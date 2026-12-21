package export

import (
	"archive/zip"
	"bytes"
	"context"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net/http"
	"os"
	"path"
	"strconv"
	"strings"
	"syscall"
	"time"

	"github.com/Extra2001/renojot/server/internal/authz"
	"github.com/Extra2001/renojot/server/internal/ops"
	"github.com/pocketbase/pocketbase/core"
)

var archiveSlot = make(chan struct{}, 1)

type archiveManifestEntry struct {
	Path      string `json:"path"`
	SizeBytes int64  `json:"sizeBytes"`
	SHA256    string `json:"sha256"`
}

func handleExportProjectArchive(e *core.RequestEvent) error {
	pid := e.Request.PathValue("id")
	if _, err := authz.RequireFamilyMember(e, pid); err != nil {
		return err
	}
	select {
	case archiveSlot <- struct{}{}:
		defer func() { <-archiveSlot }()
	default:
		e.Response.Header().Set("Retry-After", "10")
		return authz.WriteError(e, http.StatusTooManyRequests, "archive_busy", "已有项目正在归档，请稍后再试", nil)
	}
	proj, err := e.App.FindRecordById("projects", pid)
	if err != nil {
		return e.NotFoundError("项目不存在", nil)
	}

	f, err := os.CreateTemp("", "renojot-*.zip")
	if err != nil {
		return archiveError(e, err)
	}
	defer func() {
		f.Close()
		if err := os.Remove(f.Name()); err != nil {
			e.App.Logger().Error("cleanup archive", "error", err)
		}
	}()
	ctx := e.Request.Context()
	actor := authz.DisplayNameForUser(e.Auth)
	buf := make([]byte, 64<<10)
	count, size, err := buildArchive(ctx, e.App, proj, actor, f, buf)
	if err != nil {
		return archiveError(e, err)
	}
	if err := ctx.Err(); err != nil {
		return err
	}
	// The export may have taken minutes. Check membership again before delivery.
	if _, err := authz.RequireFamilyMember(e, pid); err != nil {
		return err
	}
	ops.WriteAuditLog(e.App, pid, e.Auth.Id, actor, "export_archive", "project", pid,
		fmt.Sprintf("导出完整项目档案（含 %d 个原始附件）", count))
	h := e.Response.Header()
	h.Set("Content-Type", "application/zip")
	h.Set("Content-Disposition", `attachment; filename="renojot-archive.zip"`)
	h.Set("Content-Length", strconv.FormatInt(size, 10))
	_, err = io.CopyBuffer(e.Response, contextReader{ctx, io.NewSectionReader(f, 0, size)}, buf)
	return err
}

func archiveError(e *core.RequestEvent, err error) error {
	if errors.Is(err, syscall.ENOSPC) {
		return authz.WriteError(e, http.StatusInsufficientStorage, "archive_storage_full", "临时磁盘空间不足，归档已中止", nil)
	}
	return e.InternalServerError("归档失败，请检查附件原件和临时磁盘空间", err)
}

type contextReader struct {
	ctx context.Context
	src io.Reader
}

func (r contextReader) Read(p []byte) (int, error) {
	if err := r.ctx.Err(); err != nil {
		return 0, err
	}
	return r.src.Read(p)
}

func buildArchive(ctx context.Context, app core.App, proj *core.Record, actor string, f *os.File, buf []byte) (int, int64, error) {
	xlsx, err := buildProjectWorkbook(app, proj.Id)
	if err != nil {
		return 0, 0, err
	}
	snapshot, atts, err := buildProjectJSONSnapshot(app, proj)
	if err != nil {
		return 0, 0, err
	}
	fs, err := app.NewFilesystem()
	if err != nil {
		return 0, 0, err
	}
	defer fs.Close()
	fs.SetContext(ctx)
	zw := zip.NewWriter(f)
	manifest := make([]archiveManifestEntry, 0, len(atts)+2)
	add := func(name string, method uint16, src io.Reader, want int64) error {
		w, err := zw.CreateHeader(&zip.FileHeader{Name: name, Method: method})
		if err != nil {
			return err
		}
		hash := sha256.New()
		n, err := io.CopyBuffer(io.MultiWriter(w, hash), contextReader{ctx, src}, buf)
		if err != nil {
			return err
		}
		if n != want {
			return fmt.Errorf("%s: got %d bytes, expected %d", name, n, want)
		}
		manifest = append(manifest, archiveManifestEntry{name, n, hex.EncodeToString(hash.Sum(nil))})
		return nil
	}
	if err := add("project.xlsx", zip.Store, bytes.NewReader(xlsx), int64(len(xlsx))); err != nil {
		return 0, 0, err
	}
	if err := add("data/snapshot.json", zip.Deflate, bytes.NewReader(snapshot), int64(len(snapshot))); err != nil {
		return 0, 0, err
	}
	for _, att := range atts {
		if err := ctx.Err(); err != nil {
			return 0, 0, err
		}
		stored := att.GetString("file")
		if stored == "" || att.GetInt("sizeBytes") <= 0 {
			return 0, 0, errors.New("incomplete attachment metadata")
		}
		orig := path.Base(strings.ReplaceAll(strings.TrimSpace(att.GetString("originalName")), "\\", "/"))
		if orig == "" || orig == "." || orig == "/" || orig == ".." {
			orig = stored
		}
		reader, err := fs.GetReader(att.BaseFilesPath() + "/" + stored)
		if err != nil {
			return 0, 0, err
		}
		// All accepted images and PDF originals are already encoded. The record
		// id is unique even when different uploads have the same original name.
		err = add("attachments/"+att.Id+"_"+orig, zip.Store, reader, int64(att.GetInt("sizeBytes")))
		if err = errors.Join(err, reader.Close()); err != nil {
			return 0, 0, err
		}
	}
	raw, err := json.MarshalIndent(map[string]any{
		"projectId": proj.Id, "projectName": proj.GetString("name"), "exportedAt": time.Now().UTC().Format(time.RFC3339),
		"exportedBy": actor, "attachmentCount": len(atts), "files": manifest,
	}, "", "  ")
	if err != nil {
		return 0, 0, err
	}
	w, err := zw.Create("manifest.json")
	if err != nil {
		return 0, 0, err
	}
	if _, err = w.Write(raw); err != nil {
		return 0, 0, err
	}
	if err = zw.Close(); err != nil {
		return 0, 0, err
	}
	if err = f.Sync(); err != nil {
		return 0, 0, err
	}
	info, err := f.Stat()
	if err != nil {
		return 0, 0, err
	}
	// Check the finalized central directory before committing HTTP headers.
	// Payload digests and CRCs were computed in the one pass above.
	zr, err := zip.NewReader(f, info.Size())
	if err != nil {
		return 0, 0, err
	}
	expected := append(manifest, archiveManifestEntry{Path: "manifest.json", SizeBytes: int64(len(raw))})
	if len(zr.File) != len(expected) {
		return 0, 0, zip.ErrFormat
	}
	for i, file := range zr.File {
		if file.Name != expected[i].Path || file.UncompressedSize64 != uint64(expected[i].SizeBytes) {
			return 0, 0, zip.ErrFormat
		}
	}
	return len(atts), info.Size(), nil
}
