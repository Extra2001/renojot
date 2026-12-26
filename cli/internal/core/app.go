package core

import (
	"fmt"
	"io"
	"net/http"
	"os"
	"strings"
	"time"
)

// ConfirmFunc performs a human interactive confirmation for destructive actions.
type ConfirmFunc func(title, phrase string, details []string) error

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
	Fields     string
	Timeout    time.Duration
	Confirm    ConfirmFunc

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
		server = cfg.CurrentServer
	}
	if server == "" {
		server = DefaultServer
	}
	server = NormalizeServer(server)

	// Saved tokens are bound to the exact normalized server profile. A token
	// stored for server A is never sent when --server/RENOJOT_URL selects B.
	profile := cfg.ProfileFor(server)
	token := strings.TrimSpace(a.TokenFlag)
	if token == "" {
		token = strings.TrimSpace(os.Getenv("RENOJOT_TOKEN"))
	}
	fromConfig := false
	if token == "" && strings.TrimSpace(profile.Token) != "" {
		token = strings.TrimSpace(profile.Token)
		fromConfig = true
	}

	if a.Timeout <= 0 {
		a.Timeout = 60 * time.Second
	}
	a.cfg = cfg.Normalize()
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

// ActiveProfile returns the stored profile bound to the current server.
func (a *App) ActiveProfile() (Profile, error) {
	if err := a.ensureLoaded(); err != nil {
		return Profile{}, err
	}
	return a.cfg.ProfileFor(a.resolvedServer), nil
}

// UpdateConfig mutates and persists the config file.
func (a *App) UpdateConfig(mut func(*Config)) (Config, error) {
	if err := a.ensureLoaded(); err != nil {
		return Config{}, err
	}
	cfg := a.cfg
	if cfg.Profiles == nil {
		cfg.Profiles = map[string]Profile{}
	}
	mut(&cfg)
	cfg = cfg.Normalize()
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

// SaveSession stores a successful login session under its server profile.
func (a *App) SaveSession(server, token, email, userID, userName string, expires time.Time) error {
	key := NormalizeServer(server)
	_, err := a.UpdateConfig(func(c *Config) {
		if c.Profiles == nil {
			c.Profiles = map[string]Profile{}
		}
		prev := c.Profiles[key]
		next := Profile{
			Token:        token,
			Email:        email,
			UserID:       userID,
			UserName:     userName,
			TokenExpires: formatExpiry(expires),
		}
		if prev.UserID != "" && prev.UserID == userID {
			next.ProjectID = prev.ProjectID
			next.ProjectName = prev.ProjectName
		}
		c.Profiles[key] = next
		c.CurrentServer = key
	})
	return err
}

// ClearSession removes the stored token, identity, and project context for the current server.
func (a *App) ClearSession() error {
	if err := a.ensureLoaded(); err != nil {
		return err
	}
	key := a.resolvedServer
	_, err := a.UpdateConfig(func(c *Config) {
		delete(c.Profiles, key)
		c.CurrentServer = key
	})
	return err
}

// SetProjectContext saves the default project for the current server.
func (a *App) SetProjectContext(projectID, projectName string) error {
	if err := a.ensureLoaded(); err != nil {
		return err
	}
	key := a.resolvedServer
	_, err := a.UpdateConfig(func(c *Config) {
		if c.Profiles == nil {
			c.Profiles = map[string]Profile{}
		}
		p := c.Profiles[key]
		p.ProjectID = strings.TrimSpace(projectID)
		p.ProjectName = strings.TrimSpace(projectName)
		c.Profiles[key] = p
		c.CurrentServer = key
	})
	return err
}

// ClearProjectContext removes the default project for the current server.
func (a *App) ClearProjectContext() error {
	if err := a.ensureLoaded(); err != nil {
		return err
	}
	key := a.resolvedServer
	_, err := a.UpdateConfig(func(c *Config) {
		p := c.Profiles[key]
		p.ProjectID = ""
		p.ProjectName = ""
		if c.Profiles == nil {
			c.Profiles = map[string]Profile{}
		}
		c.Profiles[key] = p
		c.CurrentServer = key
	})
	return err
}

// ContextProjectID returns the default project id for the current server, or "".
func (a *App) ContextProjectID() (string, error) {
	if err := a.ensureLoaded(); err != nil {
		return "", err
	}
	return strings.TrimSpace(a.cfg.ProfileFor(a.resolvedServer).ProjectID), nil
}

// RequireHumanConfirm blocks destructive actions unless a human confirms at a real terminal.
// --dry-run only previews requests and does not execute the action; there is no flag/env/config bypass.
func (a *App) RequireHumanConfirm(title, phrase string, details ...string) error {
	if a.DryRun {
		return nil
	}
	if a.Confirm != nil {
		return a.Confirm(title, phrase, details)
	}
	return terminalConfirm(a.In, a.Err, title, phrase, details)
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
