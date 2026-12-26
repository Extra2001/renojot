package auth

import (
	"net/http"
	"strings"
	"time"

	"github.com/Extra2001/renojot/cli/internal/core"
	"github.com/spf13/cobra"
)

type authResponse struct {
	Token  string `json:"token"`
	Record struct {
		ID    string `json:"id"`
		Email string `json:"email"`
		Name  string `json:"name"`
	} `json:"record"`
}

// New builds the auth command group.
func New(app *core.App) *cobra.Command {
	cmd := &cobra.Command{
		Use:   "auth",
		Short: "登录、注册与账号管理",
		Long:  "管理 RenoJot 登录会话：交互登录、令牌校验/续期、注册、找回密码与注销账号。",
	}
	cmd.AddCommand(
		newLoginCmd(app),
		newLogoutCmd(app),
		newWhoamiCmd(app),
		newRegisterCmd(app),
		newPasswordResetCmd(app),
		newDeleteAccountCmd(app),
	)
	return cmd
}

// NewHealth builds the top-level health command.
func NewHealth(app *core.App) *cobra.Command {
	return &cobra.Command{
		Use:     "health",
		Short:   "检查服务端健康状态",
		Long:    "调用无需登录的 /api/renovation/v1/health，返回服务端版本与状态。",
		Args:    core.ExactArgs(0),
		Example: "  renojot health\n  renojot --server http://127.0.0.1:8090 health --compact",
		RunE: func(cmd *cobra.Command, args []string) error {
			data, err := app.DoPublicJSON(http.MethodGet, "/api/renovation/v1/health", nil)
			if err != nil {
				return err
			}
			return app.Emit(data)
		},
	}
}

func addPasswordFlags(cmd *cobra.Command, password *string, passwordStdin *bool) {
	cmd.Flags().StringVar(password, "password", "", "密码（不推荐：可能留在命令历史，建议用 --password-stdin 或 RENOJOT_PASSWORD）")
	cmd.Flags().BoolVar(passwordStdin, "password-stdin", false, "从标准输入读取密码")
}

func expiryString(t time.Time) string {
	if t.IsZero() {
		return ""
	}
	return t.UTC().Format(time.RFC3339)
}

func newLoginCmd(app *core.App) *cobra.Command {
	var password string
	var passwordStdin bool
	cmd := &cobra.Command{
		Use:   "login <email>",
		Short: "登录并保存会话令牌",
		Long: "使用邮箱和密码登录（PocketBase users auth-with-password），把令牌与账号信息保存到本地配置文件（0600）。\n" +
			"密码可通过交互隐藏输入、--password-stdin 或环境变量 RENOJOT_PASSWORD 提供；令牌不会打印到输出。",
		Args: core.ExactArgs(1),
		Example: "  renojot auth login you@example.com\n" +
			"  printf '%s' \"$RENOJOT_PASSWORD\" | renojot auth login you@example.com --password-stdin\n" +
			"  RENOJOT_PASSWORD='secret' renojot --server https://renojot.lab.buaaer.top auth login you@example.com",
		RunE: func(cmd *cobra.Command, args []string) error {
			email := strings.TrimSpace(args[0])
			if email == "" {
				return core.UsageError("missing_email", "邮箱不能为空")
			}
			pw, err := app.ReadPassword(passwordStdin, password, "密码: ", true)
			if err != nil {
				return err
			}
			if strings.TrimSpace(pw) == "" {
				return core.UsageError("missing_password", "密码不能为空")
			}
			data, err := app.CallJSON(http.MethodPost, "/api/collections/users/auth-with-password",
				map[string]any{"identity": email, "password": pw},
				&core.CallOptions{Public: true},
			)
			if err != nil {
				return err
			}
			var resp authResponse
			if err := core.DecodeInto(data, &resp); err != nil {
				return &core.Error{Code: "invalid_response", Message: err.Error(), ExitCode: 1}
			}
			if resp.Token == "" {
				return &core.Error{Code: "invalid_response", Message: "登录响应缺少 token", ExitCode: 1}
			}
			server, err := app.ServerURL()
			if err != nil {
				return err
			}
			expires := core.TokenExpiry(resp.Token)
			if err := app.SaveSession(server, resp.Token, resp.Record.Email, resp.Record.ID, resp.Record.Name, expires); err != nil {
				return err
			}
			return app.Emit(map[string]any{
				"loggedIn":     true,
				"server":       server,
				"user":         map[string]any{"id": resp.Record.ID, "email": resp.Record.Email, "name": resp.Record.Name},
				"tokenExpires": expiryString(expires),
				"configPath":   app.ConfigFilePath(),
			})
		},
	}
	addPasswordFlags(cmd, &password, &passwordStdin)
	return cmd
}

func newLogoutCmd(app *core.App) *cobra.Command {
	return &cobra.Command{
		Use:     "logout",
		Short:   "清除本地登录会话",
		Long:    "清除本地保存的令牌与账号信息（保留服务器地址）。服务端没有登出接口，令牌默认 5 天后自然过期。",
		Args:    core.ExactArgs(0),
		Example: "  renojot auth logout",
		RunE: func(cmd *cobra.Command, args []string) error {
			if err := app.ClearSession(); err != nil {
				return err
			}
			return app.Emit(map[string]any{"loggedOut": true, "configPath": app.ConfigFilePath()})
		},
	}
}

func newWhoamiCmd(app *core.App) *cobra.Command {
	return &cobra.Command{
		Use:     "whoami",
		Short:   "校验当前登录并刷新令牌",
		Long:    "调用 auth-refresh 校验当前令牌；有效时更新本地令牌与有效期并返回账号信息。",
		Args:    core.ExactArgs(0),
		Example: "  renojot auth whoami",
		RunE: func(cmd *cobra.Command, args []string) error {
			data, err := app.RefreshSession()
			if err != nil {
				return err
			}
			var resp authResponse
			if err := core.DecodeInto(data, &resp); err != nil {
				return &core.Error{Code: "invalid_response", Message: err.Error(), ExitCode: 1}
			}
			cfg, err := app.ConfigSnapshot()
			if err != nil {
				return err
			}
			server, err := app.ServerURL()
			if err != nil {
				return err
			}
			email := resp.Record.Email
			if email == "" {
				email = cfg.Email
			}
			name := resp.Record.Name
			if name == "" {
				name = cfg.UserName
			}
			id := resp.Record.ID
			if id == "" {
				id = cfg.UserID
			}
			return app.Emit(map[string]any{
				"loggedIn":     true,
				"server":       server,
				"user":         map[string]any{"id": id, "email": email, "name": name},
				"tokenExpires": expiryString(core.TokenExpiry(resp.Token)),
				"configPath":   app.ConfigFilePath(),
			})
		},
	}
}

func newRegisterCmd(app *core.App) *cobra.Command {
	var email, name, inviteCode, password string
	var passwordStdin bool
	cmd := &cobra.Command{
		Use:   "register",
		Short: "注册新账号",
		Long: "调用 /api/renovation/v1/auth/register 创建账号（不返回令牌）。\n" +
			"注册成功后请再运行 auth login。封闭注册或邀请制模式下可能返回 registration_closed / invite_required。",
		Args: core.ExactArgs(0),
		Example: "  renojot auth register --email you@example.com --name 小明 --password-stdin\n" +
			"  renojot auth register --email you@example.com --invite-code ABCD1234 --password-stdin",
		RunE: func(cmd *cobra.Command, args []string) error {
			if err := core.RequireFlags(cmd, "email"); err != nil {
				return err
			}
			pw, err := app.ReadPassword(passwordStdin, password, "密码: ", true)
			if err != nil {
				return err
			}
			if strings.TrimSpace(pw) == "" {
				return core.UsageError("missing_password", "密码不能为空")
			}
			body := map[string]any{
				"email":    strings.TrimSpace(email),
				"password": pw,
			}
			core.SetIfChanged(cmd, body, "name", "name", strings.TrimSpace(name))
			core.SetIfChanged(cmd, body, "invite-code", "inviteCode", strings.TrimSpace(inviteCode))
			data, err := app.DoPublicJSON(http.MethodPost, "/api/renovation/v1/auth/register", body)
			if err != nil {
				return err
			}
			return app.Emit(data)
		},
	}
	cmd.Flags().StringVar(&email, "email", "", "邮箱（必填）")
	cmd.Flags().StringVar(&name, "name", "", "显示名称（选填）")
	cmd.Flags().StringVar(&inviteCode, "invite-code", "", "邀请码（仅 invite_only 或指定邀请时使用）")
	addPasswordFlags(cmd, &password, &passwordStdin)
	return cmd
}

func newPasswordResetCmd(app *core.App) *cobra.Command {
	var email string
	cmd := &cobra.Command{
		Use:     "password-reset",
		Short:   "申请找回密码",
		Long:    "调用 /api/renovation/v1/auth/password-reset/request；无论邮箱是否存在都返回统一提示。",
		Args:    core.ExactArgs(0),
		Example: "  renojot auth password-reset --email you@example.com",
		RunE: func(cmd *cobra.Command, args []string) error {
			if err := core.RequireFlags(cmd, "email"); err != nil {
				return err
			}
			data, err := app.DoPublicJSON(http.MethodPost, "/api/renovation/v1/auth/password-reset/request",
				map[string]any{"email": strings.TrimSpace(email)})
			if err != nil {
				return err
			}
			return app.Emit(data)
		},
	}
	cmd.Flags().StringVar(&email, "email", "", "邮箱（必填）")
	return cmd
}

func newDeleteAccountCmd(app *core.App) *cobra.Command {
	var password string
	var passwordStdin bool
	cmd := &cobra.Command{
		Use:   "delete-account",
		Short: "注销当前账号",
		Long: "校验密码后永久删除账号；仍是活跃项目所有者时会返回 owns_active_projects。\n" +
			"该操作不可撤销，需要 --yes；成功后清除本地登录会话。",
		Args: core.ExactArgs(0),
		Example: "  renojot auth delete-account --password-stdin --yes\n" +
			"  renojot auth delete-account --password-stdin --dry-run",
		RunE: func(cmd *cobra.Command, args []string) error {
			pw, err := app.ReadPassword(passwordStdin, password, "密码: ", true)
			if err != nil {
				return err
			}
			if strings.TrimSpace(pw) == "" {
				return core.UsageError("missing_password", "密码不能为空")
			}
			if err := app.RequireConfirm("注销账号"); err != nil {
				return err
			}
			data, err := app.DoJSON(http.MethodPost, "/api/renovation/v1/auth/delete-account",
				map[string]any{"password": pw})
			if err != nil {
				return err
			}
			_ = app.ClearSession()
			return app.Emit(data)
		},
	}
	addPasswordFlags(cmd, &password, &passwordStdin)
	return cmd
}
