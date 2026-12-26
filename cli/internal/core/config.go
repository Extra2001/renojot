package core

import (
	"encoding/base64"
	"encoding/json"
	"errors"
	"fmt"
	"net/url"
	"os"
	"path/filepath"
	"runtime"
	"strings"
	"time"
)

// Version is overridden at release build time with -ldflags -X.
var Version = "0.2.0"

const DefaultServer = "http://127.0.0.1:8090"

const configVersion = 2

// Profile stores credentials and the default project for one server origin.
type Profile struct {
	Token        string `json:"token,omitempty"`
	Email        string `json:"email,omitempty"`
	UserID       string `json:"user_id,omitempty"`
	UserName     string `json:"name,omitempty"`
	TokenExpires string `json:"token_expires,omitempty"`
	ProjectID    string `json:"project_id,omitempty"`
	ProjectName  string `json:"project_name,omitempty"`
}

// Config is stored locally at ConfigPath with 0600 permissions.
// Legacy flat fields are read and migrated into Profiles on load/save.
type Config struct {
	Version       int                `json:"version,omitempty"`
	CurrentServer string             `json:"current_server,omitempty"`
	Profiles      map[string]Profile `json:"profiles,omitempty"`

	Server       string `json:"server,omitempty"`
	Token        string `json:"token,omitempty"`
	Email        string `json:"email,omitempty"`
	UserID       string `json:"user_id,omitempty"`
	UserName     string `json:"name,omitempty"`
	TokenExpires string `json:"token_expires,omitempty"`
}

// NormalizeServer canonicalizes a server base URL for token binding.
func NormalizeServer(raw string) string {
	s := strings.TrimSpace(raw)
	if s == "" {
		return ""
	}
	if u, err := url.Parse(s); err == nil && u.Scheme != "" && u.Host != "" {
		u.Scheme = strings.ToLower(u.Scheme)
		u.Host = strings.ToLower(u.Host)
		u.Path = strings.TrimRight(u.Path, "/")
		u.RawQuery = ""
		u.Fragment = ""
		return strings.TrimRight(u.String(), "/")
	}
	return strings.TrimRight(s, "/")
}

// Normalize migrates legacy flat config and returns a v2 config.
func (c Config) Normalize() Config {
	out := Config{
		Version:       configVersion,
		CurrentServer: NormalizeServer(c.CurrentServer),
		Profiles:      make(map[string]Profile, len(c.Profiles)),
	}
	for server, p := range c.Profiles {
		key := NormalizeServer(server)
		if key == "" {
			continue
		}
		out.Profiles[key] = p
	}
	if out.CurrentServer == "" {
		out.CurrentServer = NormalizeServer(c.Server)
	}
	if len(out.Profiles) == 0 && (strings.TrimSpace(c.Token) != "" || strings.TrimSpace(c.Email) != "" || strings.TrimSpace(c.Server) != "") {
		key := NormalizeServer(c.Server)
		if key == "" {
			key = NormalizeServer(DefaultServer)
		}
		out.Profiles[key] = Profile{
			Token:        strings.TrimSpace(c.Token),
			Email:        strings.TrimSpace(c.Email),
			UserID:       strings.TrimSpace(c.UserID),
			UserName:     strings.TrimSpace(c.UserName),
			TokenExpires: strings.TrimSpace(c.TokenExpires),
		}
		if out.CurrentServer == "" {
			out.CurrentServer = key
		}
	}
	return out
}

// ProfileFor returns the stored profile bound to server.
func (c Config) ProfileFor(server string) Profile {
	key := NormalizeServer(server)
	if c.Profiles == nil {
		return Profile{}
	}
	return c.Profiles[key]
}

// ActiveProfile returns the profile for the current server.
func (c Config) ActiveProfile() Profile {
	return c.ProfileFor(c.CurrentServer)
}

// ResolveConfigPath chooses --config, RENOJOT_CONFIG, or the OS config directory.
func ResolveConfigPath(flagValue string) string {
	if v := strings.TrimSpace(flagValue); v != "" {
		return v
	}
	if v := strings.TrimSpace(os.Getenv("RENOJOT_CONFIG")); v != "" {
		return v
	}
	dir, err := os.UserConfigDir()
	if err != nil || strings.TrimSpace(dir) == "" {
		home, _ := os.UserHomeDir()
		dir = filepath.Join(home, ".config")
	}
	return filepath.Join(dir, "renojot", "config.json")
}

// LoadConfig reads the local config file; a missing file is not an error.
func LoadConfig(path string) (Config, error) {
	info, statErr := os.Stat(path)
	data, err := os.ReadFile(path)
	if errors.Is(err, os.ErrNotExist) {
		return Config{}, nil
	}
	if err != nil {
		return Config{}, err
	}
	if statErr == nil && runtime.GOOS != "windows" {
		if perm := info.Mode().Perm(); perm&0o077 != 0 {
			return Config{}, fmt.Errorf("配置文件权限过宽（%o），为保护登录令牌请执行 chmod 600 %s", perm, path)
		}
	}
	var cfg Config
	if err := json.Unmarshal(data, &cfg); err != nil {
		return Config{}, fmt.Errorf("配置文件格式不正确: %w", err)
	}
	return cfg.Normalize(), nil
}

// SaveConfig writes the config atomically with 0600 permissions.
func SaveConfig(path string, cfg Config) error {
	dir := filepath.Dir(path)
	if err := os.MkdirAll(dir, 0o700); err != nil {
		return err
	}
	normalized := cfg.Normalize()
	data, err := json.MarshalIndent(normalized, "", "  ")
	if err != nil {
		return err
	}
	data = append(data, '\n')
	tmp, err := os.CreateTemp(dir, ".renojot-config-*")
	if err != nil {
		return err
	}
	tmpName := tmp.Name()
	defer func() { _ = os.Remove(tmpName) }()
	if err := tmp.Chmod(0o600); err != nil {
		_ = tmp.Close()
		return err
	}
	if _, err := tmp.Write(data); err != nil {
		_ = tmp.Close()
		return err
	}
	if err := tmp.Close(); err != nil {
		return err
	}
	return os.Rename(tmpName, path)
}

// TokenExpiry decodes the exp claim of a PocketBase JWT without verifying it.
func TokenExpiry(token string) time.Time {
	parts := strings.Split(token, ".")
	if len(parts) != 3 {
		return time.Time{}
	}
	payload, err := base64.RawURLEncoding.DecodeString(parts[1])
	if err != nil {
		return time.Time{}
	}
	var claims struct {
		Exp int64 `json:"exp"`
	}
	if json.Unmarshal(payload, &claims) != nil || claims.Exp <= 0 {
		return time.Time{}
	}
	return time.Unix(claims.Exp, 0)
}

func formatExpiry(t time.Time) string {
	if t.IsZero() {
		return ""
	}
	return t.UTC().Format(time.RFC3339)
}
