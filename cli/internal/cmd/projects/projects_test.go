package projects

import (
	"bytes"
	"encoding/json"
	"errors"
	"io"
	"net/http"
	"reflect"
	"testing"

	"github.com/Extra2001/renojot/cli/internal/core"
	"github.com/Extra2001/renojot/cli/internal/testutil"
)

func decodeJSON(t *testing.T, raw []byte) any {
	t.Helper()
	dec := json.NewDecoder(bytes.NewReader(raw))
	dec.UseNumber()
	var v any
	if err := dec.Decode(&v); err != nil {
		t.Fatalf("decode %q: %v", raw, err)
	}
	return v
}

func TestProjectCommandsRequestContracts(t *testing.T) {
	cases := []struct {
		name     string
		args     []string
		method   string
		path     string
		query    string
		bodyJSON string
	}{
		{"list", []string{"list"}, "GET", "/api/renovation/v1/projects", "", ""},
		{"get", []string{"get", "p1"}, "GET", "/api/renovation/v1/projects/p1", "", ""},
		{"create", []string{"create", "--name", "新家", "--currency", "CNY", "--timezone", "Asia/Shanghai"}, "POST", "/api/renovation/v1/projects", "", `{"name":"新家","currency":"CNY","timezone":"Asia/Shanghai"}`},
		{"create-minimal", []string{"create", "--name", "新家"}, "POST", "/api/renovation/v1/projects", "", `{"name":"新家"}`},
		{"update", []string{"update", "p1", "--name", "改名"}, "PATCH", "/api/renovation/v1/projects/p1", "", `{"name":"改名"}`},
		{"delete", []string{"delete", "p1", "--confirm-name", "新家", "--yes"}, "DELETE", "/api/renovation/v1/projects/p1", "", `{"confirmName":"新家"}`},
		{"members", []string{"members", "p1"}, "GET", "/api/renovation/v1/projects/p1/members", "", ""},
		{"remove-member", []string{"remove-member", "p1", "m1", "--yes"}, "DELETE", "/api/renovation/v1/projects/p1/members/m1", "", ""},
		{"invitations", []string{"invitations", "p1"}, "GET", "/api/renovation/v1/projects/p1/invitations", "", ""},
		{"invite", []string{"invite", "p1", "--role", "guest", "--ttl-hours", "48"}, "POST", "/api/renovation/v1/projects/p1/invitations", "", `{"role":"guest","ttlHours":48}`},
		{"invite-default", []string{"invite", "p1"}, "POST", "/api/renovation/v1/projects/p1/invitations", "", `{}`},
		{"revoke-invitation", []string{"revoke-invitation", "p1", "inv1", "--yes"}, "POST", "/api/renovation/v1/projects/p1/invitations/inv1/revoke", "", `{}`},
		{"preview-invitation", []string{"preview-invitation", "--code", "ABCD"}, "POST", "/api/renovation/v1/invitations/preview", "", `{"code":"ABCD"}`},
		{"accept-invitation", []string{"accept-invitation", "--code", "ABCD"}, "POST", "/api/renovation/v1/invitations/accept", "", `{"code":"ABCD"}`},
		{"transfer", []string{"transfer", "p1", "--target-member-id", "m2", "--yes"}, "POST", "/api/renovation/v1/projects/p1/transfer-ownership", "", `{"targetMemberId":"m2"}`},
		{"quota", []string{"quota", "p1"}, "GET", "/api/renovation/v1/projects/p1/quota", "", ""},
		{"audit-logs", []string{"audit-logs", "p1"}, "GET", "/api/renovation/v1/projects/p1/audit-logs", "", ""},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			res := testutil.Run(t, New, func(w http.ResponseWriter, r *http.Request) {
				_, _ = io.WriteString(w, `{"ok":true}`)
			}, tc.args, nil)
			if res.Err != nil {
				t.Fatalf("err = %v (%s)", res.Err, res.Stderr)
			}
			if len(res.Requests) != 1 {
				t.Fatalf("requests = %d", len(res.Requests))
			}
			rec := res.Requests[0]
			if rec.Method != tc.method || rec.Path != tc.path || rec.RawQuery != tc.query {
				t.Fatalf("got %s %s?%s, want %s %s?%s", rec.Method, rec.Path, rec.RawQuery, tc.method, tc.path, tc.query)
			}
			if rec.Header.Get("Authorization") != "Bearer test-token" {
				t.Fatalf("auth = %q", rec.Header.Get("Authorization"))
			}
			if tc.bodyJSON != "" {
				if got, want := decodeJSON(t, rec.Body), decodeJSON(t, []byte(tc.bodyJSON)); !reflect.DeepEqual(got, want) {
					t.Fatalf("body = %s, want %s", rec.Body, tc.bodyJSON)
				}
			}
		})
	}
}

func TestProjectConfirmationsAndDryRun(t *testing.T) {
	res := testutil.Run(t, New, func(w http.ResponseWriter, r *http.Request) {
		t.Errorf("unexpected request %s %s", r.Method, r.URL.Path)
	}, []string{"remove-member", "p1", "m1"}, nil)
	if res.Err == nil || testutil.ErrorCode(t, res.Stderr) != "confirmation_required" || len(res.Requests) != 0 {
		t.Fatalf("missing yes: err=%v stderr=%s reqs=%d", res.Err, res.Stderr, len(res.Requests))
	}

	res = testutil.Run(t, New, func(w http.ResponseWriter, r *http.Request) {
		t.Errorf("unexpected request %s %s", r.Method, r.URL.Path)
	}, []string{"delete", "p1", "--yes"}, nil)
	if res.Err == nil || testutil.ErrorCode(t, res.Stderr) != "missing_flag" || len(res.Requests) != 0 {
		t.Fatalf("missing confirm-name: err=%v stderr=%s", res.Err, res.Stderr)
	}

	res = testutil.Run(t, New, func(w http.ResponseWriter, r *http.Request) {
		t.Errorf("unexpected request %s %s", r.Method, r.URL.Path)
	}, []string{"delete", "p1", "--confirm-name", "新家", "--dry-run"}, nil)
	if !errors.Is(res.Err, core.ErrDryRun) || len(res.Requests) != 0 {
		t.Fatalf("dry-run: err=%v reqs=%d", res.Err, len(res.Requests))
	}
	dry := testutil.MustDecodeJSON(t, res.Stdout)
	if dry["dryRun"] != true || dry["method"] != "DELETE" {
		t.Fatalf("dry-run output = %s", res.Stdout)
	}
	body := dry["body"].(map[string]any)
	if body["confirmName"] != "新家" {
		t.Fatalf("dry-run body = %#v", body)
	}
}

func TestProjectErrorMapping(t *testing.T) {
	res := testutil.Run(t, New, func(w http.ResponseWriter, r *http.Request) {
		w.WriteHeader(http.StatusForbidden)
		_, _ = io.WriteString(w, `{"code":"role_not_supported","message":"该角色不支持"}`)
	}, []string{"invite", "p1", "--role", "owner"}, nil)
	if res.Err == nil || res.ExitCode != 1 {
		t.Fatalf("err=%v exit=%d", res.Err, res.ExitCode)
	}
	if code := testutil.ErrorCode(t, res.Stderr); code != "role_not_supported" {
		t.Fatalf("code = %q stderr=%s", code, res.Stderr)
	}
	var ce *core.Error
	if !errors.As(res.Err, &ce) || ce.Status != 403 {
		t.Fatalf("err = %#v", res.Err)
	}
}
