package core

import (
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"strings"
)

// ErrDryRun signals that a mutating request was only printed, not sent.
var ErrDryRun = errors.New("dry run")

// Error is the structured CLI error written as JSON to stderr.
type Error struct {
	Code     string `json:"code"`
	Message  string `json:"message"`
	Status   int    `json:"status,omitempty"`
	Details  any    `json:"details,omitempty"`
	ExitCode int    `json:"-"`
}

func (e *Error) Error() string {
	return e.Message
}

// UsageError returns a CLI usage error (exit code 2).
func UsageError(code, message string) *Error {
	return &Error{Code: code, Message: message, ExitCode: 2}
}

// Emit writes JSON to stdout using pretty or compact formatting.
// When --fields is set, stdout JSON is projected to the requested dotted paths.
func (a *App) Emit(v any) error {
	if fields := ParseFieldPaths(a.Fields); len(fields) > 0 {
		projected, err := projectFields(v, fields)
		if err != nil {
			return &Error{Code: "output_error", Message: "字段过滤失败: " + err.Error(), ExitCode: 1}
		}
		v = projected
	}
	return a.emitRaw(v)
}

func (a *App) emitRaw(v any) error {
	enc := json.NewEncoder(a.Out)
	enc.SetEscapeHTML(false)
	if !a.Compact {
		enc.SetIndent("", "  ")
	}
	return enc.Encode(v)
}

type fieldNode struct {
	leaf     bool
	children map[string]*fieldNode
}

// ParseFieldPaths splits a --fields value into non-empty dotted paths.
func ParseFieldPaths(spec string) [][]string {
	parts := strings.Split(spec, ",")
	out := make([][]string, 0, len(parts))
	for _, raw := range parts {
		raw = strings.TrimSpace(raw)
		if raw == "" {
			continue
		}
		segs := strings.Split(raw, ".")
		clean := make([]string, 0, len(segs))
		for _, seg := range segs {
			if seg = strings.TrimSpace(seg); seg != "" {
				clean = append(clean, seg)
			}
		}
		if len(clean) > 0 {
			out = append(out, clean)
		}
	}
	return out
}

func projectFields(v any, paths [][]string) (any, error) {
	root := &fieldNode{children: map[string]*fieldNode{}}
	for _, path := range paths {
		node := root
		for _, seg := range path {
			if node.children == nil {
				node.children = map[string]*fieldNode{}
			}
			child := node.children[seg]
			if child == nil {
				child = &fieldNode{}
				node.children[seg] = child
			}
			node = child
		}
		node.leaf = true
	}
	raw, err := json.Marshal(v)
	if err != nil {
		return nil, err
	}
	decoded, err := decodeJSON(raw)
	if err != nil {
		return nil, err
	}
	return applyFieldNode(decoded, root), nil
}

func applyFieldNode(v any, node *fieldNode) any {
	if node == nil {
		return nil
	}
	if node.leaf {
		return v
	}
	switch t := v.(type) {
	case map[string]any:
		out := make(map[string]any, len(node.children))
		for key, child := range node.children {
			val, ok := t[key]
			if !ok {
				continue
			}
			out[key] = applyFieldNode(val, child)
		}
		return out
	case []any:
		out := make([]any, 0, len(t))
		for _, item := range t {
			out = append(out, applyFieldNode(item, node))
		}
		return out
	default:
		return v
	}
}

type errorEnvelope struct {
	Error *Error `json:"error"`
}

// WriteError formats err as a JSON error envelope and returns the process exit code.
func WriteError(w io.Writer, err error) int {
	var ce *Error
	enc := json.NewEncoder(w)
	enc.SetEscapeHTML(false)
	if errors.As(err, &ce) {
		code := ce.Code
		if code == "" {
			code = "error"
		}
		exit := ce.ExitCode
		if exit == 0 {
			exit = 1
		}
		_ = enc.Encode(errorEnvelope{Error: &Error{
			Code:    code,
			Message: ce.Message,
			Status:  ce.Status,
			Details: ce.Details,
		}})
		return exit
	}
	_ = enc.Encode(errorEnvelope{Error: &Error{
		Code:    "usage_error",
		Message: err.Error(),
	}})
	return 2
}

// DecodeInto converts a decoded JSON value into a typed destination.
func DecodeInto(v any, dst any) error {
	raw, err := json.Marshal(v)
	if err != nil {
		return err
	}
	if err := json.Unmarshal(raw, dst); err != nil {
		return fmt.Errorf("解析响应失败: %w", err)
	}
	return nil
}
