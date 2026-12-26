package core

import (
	"fmt"
	"io"
	"net/http"
	"os"
	"strings"
	"time"
)

// App holds global CLI options and lazily resolved config/client state.
type App struct {
	Out        io.Writer
	Err        io.Writer
	In         io.Reader
	ConfigPath string
	ServerFlag string
	TokenFlag  string
	DryRun     bool
	Compact    bool
	Yes        bool
	Timeout    time.Duration

	loaded          bool
	cfg             Config
	resolvedServer  string
	resolvedToken   string
	tokenFromConfig bool
	httpClient      *http.Client
}

// NewApp returns an App wired to the process standard streams.
func NewApp() *App {
	return &App{
		Out:     os.Stdout,
		Err:     os.Stderr,
		In:      os.Stdin,
		Timeout: 60 * time.Second,
	}
}

func (a *App) ensureLoaded() error {
	if a.loaded {
		return nil
	}
	if a.ConfigPath == "" {
		a.ConfigPath = ResolveConfigPath("")
	}
	cfg, err := LoadConfig(a.ConfigPath)
	if err != nil {
		return &Error{Code: "config_error", Message: fmt.Sprintf("读取配置失败 (%s): %v", a.ConfigPath, err), ExitCode: 1}
	}
	server := strings.TrimSpace(a.ServerFlag)
	if server == "" {
		server = strings.TrimSpace(os.Getenv("RENOJOT_URL"))
	}
	if server == "" {
		server = strings.TrimSpace(cfg.Server)
	}
	if server == "" {
		server = DefaultServer
	}
	server = strings.TrimRight(server, "/")

	token := strings.TrimSpace(a.TokenFlag)
	if token == "" {
		token = strings.TrimSpace(os.Getenv("RENOJOT_TOKEN"))
	}
	fromConfig := false
	if token == "" && strings.TrimSpace(cfg.Token) != "" {
		token = strings.TrimSpace(cfg.Token)
		fromConfig = true
	}

	if a.Timeout <= 0 {
		a.Timeout = 60 * time.Second
	}
	a.cfg = cfg
	a.resolvedServer = server
	a.resolvedToken = token
	a.tokenFromConfig = fromConfig
	a.httpClient = &http.Client{Timeout: a.Timeout}
	a.loaded = true
	return nil
}

// ServerURL returns the resolved server base URL.
func (a *App) ServerURL() (string, error) {
	if err := a.ensureLoaded(); err != nil {
		return "", err
	}
	return a.resolvedServer, nil
}

// ConfigFilePath returns the resolved config file path.
func (a *App) ConfigFilePath() string {
	if err := a.ensureLoaded(); err == nil {
		return a.ConfigPath
	}
	return ResolveConfigPath(a.ConfigPath)
}

// ConfigSnapshot returns a copy of the loaded config.
func (a *App) ConfigSnapshot() (Config, error) {
	if err := a.ensureLoaded(); err != nil {
		return Config{}, err
	}
	return a.cfg, nil
}

// UpdateConfig mutates and persists the config file.
func (a *App) UpdateConfig(mut func(*Config)) (Config, error) {
	if err := a.ensureLoaded(); err != nil {
		return Config{}, err
	}
	cfg := a.cfg
	mut(&cfg)
	if err := SaveConfig(a.ConfigPath, cfg); err != nil {
		return Config{}, &Error{
			Code:     "config_write_failed",
			Message:  fmt.Sprintf("保存配置失败 (%s): %v", a.ConfigPath, err),
			ExitCode: 1,
		}
	}
	a.cfg = cfg
	a.loaded = false
	return cfg, nil
}

// SaveSession stores a successful login session and server URL.
func (a *App) SaveSession(server, token, email, userID, userName string, expires time.Time) error {
	_, err := a.UpdateConfig(func(c *Config) {
		c.Server = strings.TrimRight(server, "/")
		c.Token = token
		c.Email = email
		c.UserID = userID
		c.UserName = userName
		c.TokenExpires = formatExpiry(expires)
	})
	return err
}

// ClearSession removes the stored token and user identity, keeping the server URL.
func (a *App) ClearSession() error {
	_, err := a.UpdateConfig(func(c *Config) {
		c.Token = ""
		c.Email = ""
		c.UserID = ""
		c.UserName = ""
		c.TokenExpires = ""
	})
	return err
}

// RequireConfirm blocks irreversible operations unless --yes or --dry-run is set.
func (a *App) RequireConfirm(action string) error {
	if a.Yes || a.DryRun {
		return nil
	}
	return UsageError("confirmation_required", fmt.Sprintf("该操作不可撤销（%s），请加 --yes 确认后重试；可先用 --dry-run 查看请求", action))
}

// ReadPassword obtains a password from --password-stdin / RENOJOT_PASSWORD / interactive prompt.
func (a *App) ReadPassword(passwordPipe bool, passwordFlag, prompt string, required bool) (string, error) {
	if passwordFlag != "" {
		return passwordFlag, nil
	}
	if passwordPipe {
		data, err := io.ReadAll(a.In)
		if err != nil {
			return "", UsageError("read_password_failed", fmt.Sprintf("读取标准输入失败: %v", err))
		}
		pw := strings.TrimRight(string(data), "\r\n")
		if pw == "" && required {
			return "", UsageError("missing_password", "标准输入中没有密码")
		}
		return pw, nil
	}
	if pw := os.Getenv("RENOJOT_PASSWORD"); pw != "" {
		return pw, nil
	}
	if !required {
		return "", nil
	}
	if f, ok := a.In.(*os.File); ok {
		fmt.Fprint(a.Err, prompt)
		pw, err := readTerminalLine(f)
		fmt.Fprintln(a.Err)
		if err != nil {
			return "", UsageError("read_password_failed", fmt.Sprintf("读取密码失败: %v", err))
		}
		return strings.TrimRight(pw, "\r\n"), nil
	}
	return "", UsageError("missing_password", "缺少密码：请通过 --password-stdin、环境变量 RENOJOT_PASSWORD 或交互输入提供")
}
