package core

import (
	"encoding/json"
	"errors"
	"fmt"
	"io"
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
func (a *App) Emit(v any) error {
	enc := json.NewEncoder(a.Out)
	enc.SetEscapeHTML(false)
	if !a.Compact {
		enc.SetIndent("", "  ")
	}
	return enc.Encode(v)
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
