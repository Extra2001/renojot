package core

import (
	"encoding/json"
	"fmt"
	"io"
	"strings"

	"github.com/spf13/cobra"
)

// ExactArgs validates the positional argument count with a Chinese usage error.
func ExactArgs(n int) cobra.PositionalArgs {
	return func(cmd *cobra.Command, args []string) error {
		if len(args) != n {
			return UsageError("invalid_args", fmt.Sprintf("需要 %d 个位置参数，实际 %d 个。用法: %s", n, len(args), cmd.UseLine()))
		}
		return nil
	}
}

// RequireFlags ensures the named local flags were explicitly provided.
func RequireFlags(cmd *cobra.Command, names ...string) error {
	var missing []string
	for _, name := range names {
		f := cmd.Flags().Lookup(name)
		if f == nil || !f.Changed {
			missing = append(missing, "--"+name)
		}
	}
	if len(missing) > 0 {
		return UsageError("missing_flag", "缺少必填参数: "+strings.Join(missing, ", "))
	}
	return nil
}

// SetIfChanged copies a flag value into a JSON body only when the flag was set.
func SetIfChanged(cmd *cobra.Command, body map[string]any, flagName, key string, value any) {
	if cmd.Flags().Changed(flagName) {
		body[key] = value
	}
}

// AddGlobalFlags registers the standard output, server, auth, and safety flags on a command tree.
func AddGlobalFlags(cmd *cobra.Command, app *App) {
	cmd.SetOut(app.Out)
	cmd.SetErr(app.Err)
	cmd.SetIn(app.In)
	cmd.SilenceErrors = true
	cmd.SilenceUsage = true
	cmd.PersistentFlags().StringVar(&app.ConfigPath, "config", app.ConfigPath, "配置文件路径（默认 $RENOJOT_CONFIG 或系统配置目录/renojot/config.json）")
	cmd.PersistentFlags().StringVar(&app.ServerFlag, "server", app.ServerFlag, "服务端地址（默认 $RENOJOT_URL、配置文件或 http://127.0.0.1:8090；令牌按服务器分别保存）")
	cmd.PersistentFlags().StringVar(&app.TokenFlag, "token", app.TokenFlag, "登录令牌（默认 $RENOJOT_TOKEN 或当前服务器配置；建议避免进入历史）")
	cmd.PersistentFlags().BoolVar(&app.DryRun, "dry-run", app.DryRun, "只打印将发送的写请求，不实际发送")
	cmd.PersistentFlags().BoolVar(&app.Compact, "compact", app.Compact, "输出紧凑单行 JSON")
	cmd.PersistentFlags().StringVar(&app.Fields, "fields", app.Fields, "仅输出指定字段（逗号分隔，支持点路径，如 items.id,items.name）")
	cmd.PersistentFlags().DurationVar(&app.Timeout, "timeout", app.Timeout, "HTTP 请求超时（例如 60s、10m）")
}

// ParseJSONFlag parses a JSON flag value preserving numbers.
func ParseJSONFlag(flagName, raw string) (any, error) {
	dec := json.NewDecoder(strings.NewReader(raw))
	dec.UseNumber()
	var v any
	if err := dec.Decode(&v); err != nil {
		return nil, UsageError("invalid_json", fmt.Sprintf("--%s 不是合法 JSON: %v", flagName, err))
	}
	var extra any
	if err := dec.Decode(&extra); err != io.EOF {
		return nil, UsageError("invalid_json", fmt.Sprintf("--%s 只能包含一个 JSON 值", flagName))
	}
	return v, nil
}
