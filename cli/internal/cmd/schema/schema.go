package schema

import (
	"fmt"
	"sort"
	"strings"

	"github.com/Extra2001/renojot/cli/internal/core"
	"github.com/spf13/cobra"
	"github.com/spf13/pflag"
)

const (
	annotationPermission    = "renojot_permission"
	annotationConfirmPhrase = "renojot_confirm_phrase"
	annotationEnum          = "renojot_enum"
	annotationRequired      = "renojot_required"
)

type flagSchema struct {
	Name        string   `json:"name"`
	Type        string   `json:"type"`
	Required    bool     `json:"required"`
	Default     string   `json:"default,omitempty"`
	Enum        []string `json:"enum,omitempty"`
	Unit        string   `json:"unit,omitempty"`
	Description string   `json:"description,omitempty"`
}

type argSchema struct {
	Name            string `json:"name"`
	Type            string `json:"type"`
	Required        bool   `json:"required"`
	ContextOptional bool   `json:"contextOptional,omitempty"`
	Description     string `json:"description,omitempty"`
}

type commandFull struct {
	Path         string       `json:"path"`
	Summary      string       `json:"summary"`
	Description  string       `json:"description,omitempty"`
	Permission   string       `json:"permission"`
	RequiresHold bool         `json:"requiresHumanConfirmation"`
	Confirm      string       `json:"confirmPhrase,omitempty"`
	Args         []argSchema  `json:"args,omitempty"`
	Flags        []flagSchema `json:"flags,omitempty"`
	Examples     []string     `json:"examples,omitempty"`
}

type commandBrief struct {
	Path       string   `json:"path"`
	Summary    string   `json:"summary"`
	Permission string   `json:"permission"`
	Confirm    bool     `json:"requiresHumanConfirmation,omitempty"`
	Args       []string `json:"args,omitempty"`
	Flags      []string `json:"flags,omitempty"`
}

type groupBrief struct {
	Path         string `json:"path"`
	Summary      string `json:"summary"`
	CommandCount int    `json:"commandCount"`
}

type groupSchema struct {
	Path        string         `json:"path"`
	Summary     string         `json:"summary"`
	Description string         `json:"description,omitempty"`
	Subgroups   []groupBrief   `json:"subgroups,omitempty"`
	Commands    []commandBrief `json:"commands"`
}

type rootGroup struct {
	Name      string   `json:"name"`
	Path      string   `json:"path"`
	Summary   string   `json:"summary"`
	Commands  []string `json:"leafCommands,omitempty"`
	Subgroups []string `json:"subgroups,omitempty"`
}

type rootSchema struct {
	Version     string         `json:"version"`
	Usage       string         `json:"usage"`
	GlobalFlags []flagSchema   `json:"globalFlags"`
	Groups      []rootGroup    `json:"groups"`
	Commands    []commandBrief `json:"commands,omitempty"`
	Notes       []string       `json:"notes,omitempty"`
}

// New builds the schema introspection command against the already-built root command.
func New(app *core.App, root *cobra.Command) *cobra.Command {
	cmd := &cobra.Command{
		Use:     "schema [group|command...]",
		Short:   "输出机器可读的命令与参数 Schema",
		Long:    "从现有命令定义生成机器可读 JSON：\n  renojot schema                  查看命令分组与全局参数\n  renojot schema items            查看分组内命令列表\n  renojot schema items create     查看单条命令的完整参数、枚举、单位、权限级别与示例\n配合 --compact 可进一步减少 Token 消耗。",
		Args:    cobra.ArbitraryArgs,
		Example: "  renojot schema --compact\n  renojot schema items\n  renojot schema items create --compact",
		RunE: func(cmd *cobra.Command, args []string) error {
			target := root
			for _, arg := range args {
				next := findChild(target, arg)
				if next == nil {
					return core.UsageError("unknown_command", fmt.Sprintf("未知命令路径: %s", strings.Join(args, " ")))
				}
				target = next
			}
			if target == root {
				return app.Emit(buildRootSchema(root))
			}
			if isGroup(target) {
				return app.Emit(buildGroupSchema(target))
			}
			return app.Emit(buildCommandFull(target))
		},
	}
	core.MarkPermission(cmd, "read")
	return cmd
}

func findChild(parent *cobra.Command, name string) *cobra.Command {
	for _, c := range parent.Commands() {
		if skipMeta(c) {
			continue
		}
		if c.Name() == name {
			return c
		}
		for _, alias := range c.Aliases {
			if alias == name {
				return c
			}
		}
	}
	return nil
}

func skipMeta(c *cobra.Command) bool {
	if c.Hidden || len(c.Deprecated) > 0 {
		return true
	}
	switch c.Name() {
	case "help", "completion", "schema", "__complete", "__completeNoDesc":
		return true
	}
	return false
}

func visibleChildren(c *cobra.Command) []*cobra.Command {
	out := make([]*cobra.Command, 0, len(c.Commands()))
	for _, child := range c.Commands() {
		if skipMeta(child) {
			continue
		}
		out = append(out, child)
	}
	sort.Slice(out, func(i, j int) bool { return out[i].Name() < out[j].Name() })
	return out
}

func isGroup(c *cobra.Command) bool {
	if c == nil {
		return false
	}
	// A command with a RunE is executable even if it also has subcommands (none currently).
	if c.RunE != nil || c.Run != nil {
		return false
	}
	return len(visibleChildren(c)) > 0
}

func commandPath(c *cobra.Command) string {
	p := c.CommandPath()
	return strings.TrimPrefix(p, "renojot ")
}

func permissionOf(c *cobra.Command) string {
	if c.Annotations != nil {
		if p := strings.TrimSpace(c.Annotations[annotationPermission]); p != "" {
			return p
		}
	}
	path := commandPath(c)
	parts := strings.Fields(path)
	if len(parts) > 0 && parts[0] == "auth" {
		return "auth"
	}
	leaf := c.Name()
	switch leaf {
	case "list", "get", "members", "invitations", "preview-invitation", "quota", "audit-logs", "token", "download",
		"xlsx", "archive", "items-csv", "transactions-csv", "stage-report-csv", "preview", "show", "health":
		return "read"
	}
	return "write"
}

func parseArgsFromUse(use string) []argSchema {
	fields := strings.Fields(use)
	out := make([]argSchema, 0)
	for _, f := range fields {
		if strings.HasPrefix(f, "<") && strings.HasSuffix(f, ">") {
			name := strings.TrimSuffix(strings.TrimPrefix(f, "<"), ">")
			if name == "" {
				continue
			}
			a := argSchema{Name: name, Type: "string", Required: true}
			if name == "project-id" {
				a.ContextOptional = true
				a.Description = "项目 id；已运行 renojot context use 设置默认项目时可省略"
			}
			out = append(out, a)
		}
	}
	return out
}

func parseExamples(example string) []string {
	if strings.TrimSpace(example) == "" {
		return nil
	}
	lines := strings.Split(example, "\n")
	out := make([]string, 0, len(lines))
	for _, line := range lines {
		line = strings.TrimSpace(line)
		if line != "" {
			out = append(out, line)
		}
	}
	return out
}

func normalizeType(t string) string {
	switch t {
	case "int", "int64", "int32", "uint", "uint64":
		return "integer"
	case "bool":
		return "boolean"
	case "stringArray", "stringSlice":
		return "string[]"
	case "duration":
		return "duration"
	default:
		return t
	}
}

func inferUnit(name string) string {
	switch {
	case strings.HasSuffix(name, "-cents"):
		return "cents"
	case strings.HasSuffix(name, "-mm"):
		return "mm"
	case name == "expected-revision":
		return "revision"
	case name == "timeout":
		return "duration"
	default:
		return ""
	}
}

func flagSchemaFrom(f *pflag.Flag, includeDescription bool) flagSchema {
	required := false
	if f.Annotations != nil {
		if vals := f.Annotations[annotationRequired]; len(vals) > 0 && vals[0] == "true" {
			required = true
		}
	}
	if !required && includeDescription && strings.Contains(f.Usage, "必填") {
		required = true
	}
	fs := flagSchema{
		Name:     f.Name,
		Type:     normalizeType(f.Value.Type()),
		Required: required,
		Unit:     inferUnit(f.Name),
	}
	if includeDescription {
		fs.Description = f.Usage
	}
	if f.Annotations != nil {
		if vals := f.Annotations[annotationEnum]; len(vals) > 0 {
			fs.Enum = append([]string(nil), vals...)
		}
	}
	switch f.DefValue {
	case "", "false", "0", "[]", "0s", "<nil>":
	default:
		fs.Default = f.DefValue
	}
	return fs
}

func localFlags(c *cobra.Command) []flagSchema {
	flags := c.NonInheritedFlags()
	out := make([]flagSchema, 0, flags.NFlag())
	flags.VisitAll(func(f *pflag.Flag) {
		if f.Name == "help" {
			return
		}
		out = append(out, flagSchemaFrom(f, true))
	})
	sort.Slice(out, func(i, j int) bool { return out[i].Name < out[j].Name })
	return out
}

func buildCommandFull(c *cobra.Command) commandFull {
	perm := permissionOf(c)
	confirm := ""
	if c.Annotations != nil {
		confirm = c.Annotations[annotationConfirmPhrase]
	}
	args := parseArgsFromUse(c.Use)
	flags := localFlags(c)
	desc := c.Long
	if strings.TrimSpace(desc) == "" {
		desc = c.Short
	}
	return commandFull{
		Path:         commandPath(c),
		Summary:      c.Short,
		Description:  desc,
		Permission:   perm,
		RequiresHold: perm == "confirm",
		Confirm:      confirm,
		Args:         args,
		Flags:        flags,
		Examples:     parseExamples(c.Example),
	}
}

func buildCommandBrief(c *cobra.Command) commandBrief {
	perm := permissionOf(c)
	brief := commandBrief{
		Path:       commandPath(c),
		Summary:    c.Short,
		Permission: perm,
		Confirm:    perm == "confirm",
	}
	for _, a := range parseArgsFromUse(c.Use) {
		brief.Args = append(brief.Args, "<"+a.Name+">")
	}
	for _, f := range localFlags(c) {
		brief.Flags = append(brief.Flags, "--"+f.Name)
	}
	return brief
}

func collectLeafPaths(c *cobra.Command, prefix string, out *[]string) {
	for _, child := range visibleChildren(c) {
		path := commandPath(child)
		if path == "" {
			path = strings.TrimSpace(prefix + " " + child.Name())
		}
		if isGroup(child) {
			collectLeafPaths(child, path, out)
		} else {
			*out = append(*out, path)
		}
	}
}

func collectSubgroupPaths(c *cobra.Command, out *[]string) {
	for _, child := range visibleChildren(c) {
		if isGroup(child) {
			*out = append(*out, commandPath(child))
			collectSubgroupPaths(child, out)
		}
	}
}

func buildGroupSchema(c *cobra.Command) groupSchema {
	gs := groupSchema{
		Path:        commandPath(c),
		Summary:     c.Short,
		Description: c.Long,
		Commands:    make([]commandBrief, 0),
	}
	for _, child := range visibleChildren(c) {
		if isGroup(child) {
			var leaves []*cobra.Command
			collectLeaves(child, &leaves)
			gs.Subgroups = append(gs.Subgroups, groupBrief{
				Path:         commandPath(child),
				Summary:      child.Short,
				CommandCount: len(leaves),
			})
			continue
		}
		gs.Commands = append(gs.Commands, buildCommandBrief(child))
	}
	return gs
}

func collectLeaves(c *cobra.Command, out *[]*cobra.Command) {
	for _, child := range visibleChildren(c) {
		if isGroup(child) {
			collectLeaves(child, out)
		} else {
			*out = append(*out, child)
		}
	}
}

func buildRootSchema(root *cobra.Command) rootSchema {
	rs := rootSchema{
		Version: core.Version,
		Usage:   "renojot <group> <action> [args] [flags]；所有命令支持 --compact、--fields、--dry-run、--server/--token/--config",
		Notes: []string{
			"查询/新增/编辑直接执行；删除、冲正、作废、审批、结算等破坏性操作必须在真实交互终端人工输入确认短语，不支持 --yes，非交互环境会拒绝执行。",
			"已运行 renojot context use <project-id> 时，业务命令可省略第一个 <project-id> 参数；显式传入时覆盖默认项目。",
			"用 renojot schema <group> 查看分组命令，用 renojot schema <group> <action> 查看单条命令完整参数。",
		},
	}
	pf := root.PersistentFlags()
	pf.VisitAll(func(f *pflag.Flag) {
		if f.Name == "help" {
			return
		}
		rs.GlobalFlags = append(rs.GlobalFlags, flagSchemaFrom(f, true))
	})
	sort.Slice(rs.GlobalFlags, func(i, j int) bool { return rs.GlobalFlags[i].Name < rs.GlobalFlags[j].Name })
	for _, child := range visibleChildren(root) {
		if isGroup(child) {
			rg := rootGroup{
				Name:    child.Name(),
				Path:    commandPath(child),
				Summary: child.Short,
			}
			var leaves []*cobra.Command
			collectLeaves(child, &leaves)
			for _, leaf := range leaves {
				rg.Commands = append(rg.Commands, commandPath(leaf))
			}
			collectSubgroupPaths(child, &rg.Subgroups)
			rs.Groups = append(rs.Groups, rg)
			continue
		}
		rs.Commands = append(rs.Commands, buildCommandBrief(child))
	}
	return rs
}
