package core

import (
	"encoding/json"
	"fmt"
	"strings"

	"github.com/spf13/cobra"
)

const (
	annotationPermission    = "renojot_permission"
	annotationConfirmPhrase = "renojot_confirm_phrase"
	annotationEnum          = "renojot_enum"
	annotationRequired      = "renojot_required"
)

// MarkHumanConfirm marks a destructive/high-impact command for human confirmation and schema metadata.
func MarkHumanConfirm(cmd *cobra.Command, phrase string) {
	if cmd.Annotations == nil {
		cmd.Annotations = map[string]string{}
	}
	cmd.Annotations[annotationPermission] = "confirm"
	cmd.Annotations[annotationConfirmPhrase] = phrase
}

// MarkPermission marks a non-confirm command's permission level for schema metadata.
func MarkPermission(cmd *cobra.Command, permission string) {
	if cmd.Annotations == nil {
		cmd.Annotations = map[string]string{}
	}
	cmd.Annotations[annotationPermission] = permission
}

// EnumFlag annotates a flag with its allowed values for schema generation.
func EnumFlag(cmd *cobra.Command, name string, values ...string) {
	if f := cmd.Flags().Lookup(name); f != nil {
		if f.Annotations == nil {
			f.Annotations = map[string][]string{}
		}
		f.Annotations[annotationEnum] = values
	}
}

// RequiredFlag annotates a flag as required for schema generation.
func RequiredFlag(cmd *cobra.Command, name string) {
	if f := cmd.Flags().Lookup(name); f != nil {
		if f.Annotations == nil {
			f.Annotations = map[string][]string{}
		}
		f.Annotations[annotationRequired] = []string{"true"}
	}
}

// FindByID searches nested maps/slices for an object whose "id" equals id.
func FindByID(data any, id string) map[string]any {
	switch t := data.(type) {
	case map[string]any:
		if s, _ := t["id"].(string); s == id {
			return t
		}
		for _, v := range t {
			if found := FindByID(v, id); found != nil {
				return found
			}
		}
	case []any:
		for _, v := range t {
			if found := FindByID(v, id); found != nil {
				return found
			}
		}
	}
	return nil
}

// StringValue renders a JSON field value as a trimmed string.
func StringValue(m map[string]any, key string) string {
	v, ok := m[key]
	if !ok || v == nil {
		return ""
	}
	switch t := v.(type) {
	case string:
		return strings.TrimSpace(t)
	case json.Number:
		return t.String()
	case bool:
		if t {
			return "true"
		}
		return "false"
	default:
		return strings.TrimSpace(fmt.Sprintf("%v", t))
	}
}

// Int64Value reads a JSON number/bool field as int64 when possible.
func Int64Value(m map[string]any, key string) (int64, bool) {
	v, ok := m[key]
	if !ok || v == nil {
		return 0, false
	}
	switch t := v.(type) {
	case json.Number:
		n, err := t.Int64()
		return n, err == nil
	case float64:
		return int64(t), true
	case int64:
		return t, true
	case int:
		return int64(t), true
	case bool:
		if t {
			return 1, true
		}
		return 0, true
	default:
		return 0, false
	}
}

// BoolValue reads a JSON boolean field.
func BoolValue(m map[string]any, key string) bool {
	v, _ := m[key].(bool)
	return v
}

// TruncateText shortens text for confirmation prompts.
func TruncateText(s string, maxRunes int) string {
	s = strings.TrimSpace(s)
	if s == "" {
		return "(空)"
	}
	r := []rune(s)
	if len(r) <= maxRunes {
		return s
	}
	return string(r[:maxRunes]) + "…"
}

// NotFoundError returns a standard not-found error.
func NotFoundError(target string) *Error {
	return &Error{Code: "not_found", Message: target + "不存在或无权访问", Status: 404, ExitCode: 1}
}

// SummaryLines formats optional key/value pairs for confirmation details.
func SummaryLines(pairs ...string) []string {
	out := make([]string, 0, len(pairs))
	for _, p := range pairs {
		if strings.TrimSpace(p) != "" {
			out = append(out, p)
		}
	}
	return out
}
