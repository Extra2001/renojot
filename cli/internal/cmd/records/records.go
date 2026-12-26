package records

import (
	"fmt"
	"net/http"
	"net/url"
	"strconv"
	"strings"

	"github.com/Extra2001/renojot/cli/internal/core"
	"github.com/spf13/cobra"
)

// New builds the records command group for site records and attachments.
func New(app *core.App) *cobra.Command {
	cmd := &cobra.Command{
		Use:   "records",
		Short: "现场记录与附件",
		Long: "查看、创建、更新和删除项目现场记录，以及上传或删除记录附件。\n" +
			"所有接口都要求项目成员身份；外部协作者与访客只能读写明确共享（shared）的记录，家庭私密（family）记录仅家庭成员可见。",
	}
	cmd.AddCommand(
		newListCmd(app),
		newGetCmd(app),
		newCreateCmd(app),
		newUpdateCmd(app),
		newDeleteCmd(app),
		newAddAttachmentsCmd(app),
		newDeleteAttachmentCmd(app),
	)
	return cmd
}

func newListCmd(app *core.App) *cobra.Command {
	var visibility, createdBy, room, wall, stage, q string
	var limit int
	cmd := &cobra.Command{
		Use:   "list <project-id>",
		Short: "列出项目现场记录",
		Long: "按创建时间倒序列出项目现场记录（默认最多 50 条，limit 有效范围 1-200，越界会被服务端忽略）。\n" +
			"需要项目成员身份；外部协作者与访客无论传入什么 visibility，都只能看到 visibility=shared 的记录。\n" +
			"visibility 枚举：family（家庭私密）/ shared（与协作者共享）；筛选参数均按精确匹配（q 为模糊搜索）。",
		Args: core.ExactArgs(1),
		Example: "  renojot records list p_123\n" +
			"  renojot records list p_123 --visibility shared --room 客厅 --stage 水电 --q 插座 --limit 20\n" +
			"  renojot records list p_123 --created-by u_456 --wall 东墙",
		RunE: func(cmd *cobra.Command, args []string) error {
			query := url.Values{}
			setIfNonEmpty(query, "visibility", visibility)
			setIfNonEmpty(query, "createdBy", createdBy)
			setIfNonEmpty(query, "roomName", room)
			setIfNonEmpty(query, "wallLabel", wall)
			setIfNonEmpty(query, "stageName", stage)
			setIfNonEmpty(query, "q", q)
			if limit > 0 {
				query.Set("limit", strconv.Itoa(limit))
			}
			data, err := app.CallJSON(http.MethodGet,
				core.APIPath("projects", args[0], "records"), nil,
				&core.CallOptions{Query: query})
			if err != nil {
				return err
			}
			return app.Emit(data)
		},
	}
	cmd.Flags().StringVar(&visibility, "visibility", "", "可见性筛选：family / shared（外部协作者固定只能看到 shared）")
	cmd.Flags().StringVar(&createdBy, "created-by", "", "按创建者用户 id 筛选")
	cmd.Flags().StringVar(&room, "room", "", "按房间名称筛选（对应 roomName）")
	cmd.Flags().StringVar(&wall, "wall", "", "按墙面标签筛选（对应 wallLabel）")
	cmd.Flags().StringVar(&stage, "stage", "", "按施工阶段名称筛选（对应 stageName）")
	cmd.Flags().StringVar(&q, "q", "", "关键词模糊搜索（正文、房间、墙面、阶段）")
	cmd.Flags().IntVar(&limit, "limit", 0, "返回条数上限（1-200，默认 50；仅正整数时携带）")
	core.EnumFlag(cmd, "visibility", "family", "shared")
	return cmd
}

func newGetCmd(app *core.App) *cobra.Command {
	return &cobra.Command{
		Use:     "get <project-id> <record-id>",
		Short:   "查看单条现场记录",
		Long:    "读取现场记录详情（含附件列表）。需要项目成员身份；外部协作者与访客只能读取 visibility=shared 的记录，否则返回 404 not_found。",
		Args:    core.ExactArgs(2),
		Example: "  renojot records get p_123 r_456",
		RunE: func(cmd *cobra.Command, args []string) error {
			data, err := app.DoJSON(http.MethodGet,
				core.APIPath("projects", args[0], "records", args[1]), nil)
			if err != nil {
				return err
			}
			return app.Emit(data)
		},
	}
}

func newCreateCmd(app *core.App) *cobra.Command {
	var content, room, wall, stage, visibility, clientOpID string
	var files []string
	cmd := &cobra.Command{
		Use:   "create <project-id>",
		Short: "创建现场记录（可同时上传附件）",
		Long: "创建一条现场记录。正文与照片至少提供其一，均为空时服务端返回 400 empty_record；正文最长 10000 字（content_too_long）。\n" +
			"字段均可后补：--room/--wall/--stage 对应 roomName/wallLabel/stageName。未传 --file 时发送 JSON；传入 --file 时发送 multipart，文件字段名为 files，最多 9 个。\n" +
			"权限：项目成员且可写入共享内容；访客返回 403 forbidden。非家庭成员创建的记录 visibility 会被服务端强制设为 shared。\n" +
			"幂等：相同 clientOpId 重复提交会返回已保存记录。可能错误：empty_record、content_too_long、invalid_multipart、empty_file、file_too_large、unsupported_file_type、too_many_files、request_too_large、storage_quota_exceeded。",
		Args: core.ExactArgs(1),
		Example: "  renojot records create p_123 --content \"客厅墙面发现空鼓\" --room 客厅 --wall 东墙 --stage 水电\n" +
			"  renojot records create p_123 --content \"现场照片\" --file ./site.jpg --file ./detail.png --client-op-id op_001\n" +
			"  cat ./site.jpg | renojot records create p_123 --file - --visibility shared",
		RunE: func(cmd *cobra.Command, args []string) error {
			path := core.APIPath("projects", args[0], "records")
			if len(files) == 0 {
				body := map[string]any{}
				core.SetIfChanged(cmd, body, "content", "content", content)
				core.SetIfChanged(cmd, body, "room", "roomName", room)
				core.SetIfChanged(cmd, body, "wall", "wallLabel", wall)
				core.SetIfChanged(cmd, body, "stage", "stageName", stage)
				core.SetIfChanged(cmd, body, "visibility", "visibility", visibility)
				core.SetIfChanged(cmd, body, "client-op-id", "clientOpId", clientOpID)
				data, err := app.DoJSON(http.MethodPost, path, body)
				if err != nil {
					return err
				}
				return app.Emit(data)
			}

			fields := map[string]string{}
			setMultipartField(cmd, fields, "content", "content", content)
			setMultipartField(cmd, fields, "room", "roomName", room)
			setMultipartField(cmd, fields, "wall", "wallLabel", wall)
			setMultipartField(cmd, fields, "stage", "stageName", stage)
			setMultipartField(cmd, fields, "visibility", "visibility", visibility)
			setMultipartField(cmd, fields, "client-op-id", "clientOpId", clientOpID)
			uploads, err := buildUploads(app, "files", files)
			if err != nil {
				return err
			}
			data, err := app.CallMultipart(http.MethodPost, path, fields, uploads)
			if err != nil {
				return err
			}
			return app.Emit(data)
		},
	}
	cmd.Flags().StringVar(&content, "content", "", "记录正文（与 --file 至少提供其一，最长 10000 字）")
	cmd.Flags().StringVar(&room, "room", "", "房间名称（选填，对应 roomName）")
	cmd.Flags().StringVar(&wall, "wall", "", "墙面标签（选填，对应 wallLabel）")
	cmd.Flags().StringVar(&stage, "stage", "", "施工阶段名称（选填，对应 stageName）")
	cmd.Flags().StringVar(&visibility, "visibility", "", "可见性：family / shared（选填；非家庭成员强制 shared）")
	cmd.Flags().StringVar(&clientOpID, "client-op-id", "", "客户端幂等操作 id（选填）")
	cmd.Flags().StringArrayVar(&files, "file", nil, "附件文件路径，可重复指定，最多 9 个；传 - 从标准输入读取")
	core.EnumFlag(cmd, "visibility", "family", "shared")
	return cmd
}

func newUpdateCmd(app *core.App) *cobra.Command {
	var expectedRevision int64
	var content, appendNote, room, wall, stage, visibility string
	cmd := &cobra.Command{
		Use:   "update <project-id> <record-id>",
		Short: "更新现场记录（乐观锁修订号）",
		Long: "按 expectedRevision 乐观锁更新现场记录；仅当指定了对应参数时才修改字段，显式传空字符串可清空房间/墙面/阶段等字段。\n" +
			"必须提供 --expected-revision（服务端要求 >=1，否则返回 400 missing_revision）；修订号不一致返回 409 revision_conflict（details.latest 为最新记录）。\n" +
			"没有任何有效修改返回 400 empty_update；把正文清空且记录没有附件时同样返回 400 empty_update。\n" +
			"--append-note 会以带作者与 UTC 时间的格式追加到正文末尾。visibility 枚举 family / shared，仅家庭成员可修改。\n" +
			"权限：项目成员且可写入共享内容；非家庭成员只能修改自己创建的 shared 记录，否则返回 404 not_found。",
		Args: core.ExactArgs(2),
		Example: "  renojot records update p_123 r_456 --expected-revision 1 --content \"已确认空鼓范围\"\n" +
			"  renojot records update p_123 r_456 --expected-revision 2 --append-note \"已联系物业\" --visibility shared\n" +
			"  renojot records update p_123 r_456 --expected-revision 3 --room \"\"",
		RunE: func(cmd *cobra.Command, args []string) error {
			if err := core.RequireFlags(cmd, "expected-revision"); err != nil {
				return err
			}
			body := map[string]any{"expectedRevision": expectedRevision}
			core.SetIfChanged(cmd, body, "content", "content", content)
			core.SetIfChanged(cmd, body, "append-note", "appendNote", appendNote)
			core.SetIfChanged(cmd, body, "room", "roomName", room)
			core.SetIfChanged(cmd, body, "wall", "wallLabel", wall)
			core.SetIfChanged(cmd, body, "stage", "stageName", stage)
			core.SetIfChanged(cmd, body, "visibility", "visibility", visibility)
			data, err := app.DoJSON(http.MethodPatch,
				core.APIPath("projects", args[0], "records", args[1]), body)
			if err != nil {
				return err
			}
			return app.Emit(data)
		},
	}
	cmd.Flags().Int64Var(&expectedRevision, "expected-revision", 0, "期望的当前修订号（必填，>=1）")
	cmd.Flags().StringVar(&content, "content", "", "新的记录正文（选填，可显式传空字符串）")
	cmd.Flags().StringVar(&appendNote, "append-note", "", "追加到正文末尾的补充说明（选填，对应 appendNote）")
	cmd.Flags().StringVar(&room, "room", "", "房间名称（选填，对应 roomName）")
	cmd.Flags().StringVar(&wall, "wall", "", "墙面标签（选填，对应 wallLabel）")
	cmd.Flags().StringVar(&stage, "stage", "", "施工阶段名称（选填，对应 stageName）")
	cmd.Flags().StringVar(&visibility, "visibility", "", "可见性：family / shared（选填，仅家庭成员生效）")
	core.EnumFlag(cmd, "visibility", "family", "shared")
	return cmd
}

func newDeleteCmd(app *core.App) *cobra.Command {
	cmd := &cobra.Command{
		Use:   "delete <project-id> <record-id>",
		Short: "永久删除现场记录（需人工确认）",
		Long: "永久删除一条现场记录及其关联附件，不可恢复。执行前会读取目标记录并在交互式终端展示详情，要求人工输入 DELETE 确认；非交互环境会拒绝执行。\n" +
			"--dry-run 只预览删除请求，不读取目标、不要求确认，也不发送任何请求。\n" +
			"权限：项目成员且可写入共享内容；非家庭成员只能删除自己创建的 shared 记录，否则返回 404 not_found。",
		Args:    core.ExactArgs(2),
		Example: "  renojot records delete p_123 r_456\n  renojot records delete p_123 r_456 --dry-run",
		RunE: func(cmd *cobra.Command, args []string) error {
			if !app.DryRun {
				detailData, err := app.DoJSON(http.MethodGet,
					core.APIPath("projects", args[0], "records", args[1]), nil)
				if err != nil {
					return err
				}
				record, _ := detailData.(map[string]any)
				if err := app.RequireHumanConfirm("删除现场记录", "DELETE",
					deleteRecordDetails(args[0], args[1], record)...); err != nil {
					return err
				}
			}
			data, err := app.DoJSON(http.MethodDelete,
				core.APIPath("projects", args[0], "records", args[1]), nil)
			if err != nil {
				return err
			}
			return app.Emit(data)
		},
	}
	core.MarkHumanConfirm(cmd, "DELETE")
	return cmd
}

func newAddAttachmentsCmd(app *core.App) *cobra.Command {
	var files []string
	var clientOpID string
	cmd := &cobra.Command{
		Use:   "add-attachments <project-id> <record-id>",
		Short: "为现场记录追加附件",
		Long: "向已有现场记录追加附件，服务端会递增记录修订号并返回更新后的记录（含附件列表）。\n" +
			"必须通过 --file 至少提供一个文件（最多 9 个，字段名 files）；未提供返回 missing_file。\n" +
			"权限：项目成员且可写入共享内容；非家庭成员只能修改自己创建的 shared 记录，否则返回 404 not_found。\n" +
			"可能错误：missing_file、invalid_multipart、empty_file、file_too_large、unsupported_file_type、too_many_files、request_too_large、storage_quota_exceeded。",
		Args: core.ExactArgs(2),
		Example: "  renojot records add-attachments p_123 r_456 --file ./detail.jpg\n" +
			"  renojot records add-attachments p_123 r_456 --file ./a.png --file ./b.pdf --client-op-id op_002",
		RunE: func(cmd *cobra.Command, args []string) error {
			if len(files) == 0 {
				return core.UsageError("missing_file", "请通过 --file 至少提供一个附件文件")
			}
			fields := map[string]string{}
			setMultipartField(cmd, fields, "client-op-id", "clientOpId", clientOpID)
			uploads, err := buildUploads(app, "files", files)
			if err != nil {
				return err
			}
			data, err := app.CallMultipart(http.MethodPost,
				core.APIPath("projects", args[0], "records", args[1], "attachments"),
				fields, uploads)
			if err != nil {
				return err
			}
			return app.Emit(data)
		},
	}
	cmd.Flags().StringArrayVar(&files, "file", nil, "附件文件路径，至少一个，最多 9 个；传 - 从标准输入读取（必填）")
	cmd.Flags().StringVar(&clientOpID, "client-op-id", "", "客户端幂等操作 id（选填，对应 clientOpId）")
	return cmd
}

func newDeleteAttachmentCmd(app *core.App) *cobra.Command {
	cmd := &cobra.Command{
		Use:   "delete-attachment <project-id> <record-id> <attachment-id>",
		Short: "删除现场记录附件（需人工确认）",
		Long: "删除记录下的单个附件，服务端会递增记录修订号并返回更新后的记录。执行前会读取目标记录并在交互式终端展示详情，要求人工输入 DELETE 确认；非交互环境会拒绝执行。\n" +
			"--dry-run 只预览删除请求，不读取目标、不要求确认，也不发送任何请求。\n" +
			"若记录正文为空且这是最后一个附件，服务端返回 400 empty_record（记录至少需要保留一句话或一张照片）。\n" +
			"权限：项目成员且可写入共享内容；非家庭成员只能操作自己创建的 shared 记录，否则返回 404 not_found。",
		Args: core.ExactArgs(3),
		Example: "  renojot records delete-attachment p_123 r_456 att_789\n" +
			"  renojot records delete-attachment p_123 r_456 att_789 --dry-run",
		RunE: func(cmd *cobra.Command, args []string) error {
			if !app.DryRun {
				detailData, err := app.DoJSON(http.MethodGet,
					core.APIPath("projects", args[0], "records", args[1]), nil)
				if err != nil {
					return err
				}
				if err := app.RequireHumanConfirm("删除记录附件", "DELETE",
					deleteAttachmentDetails(args[0], args[1], args[2], detailData)...); err != nil {
					return err
				}
			}
			data, err := app.DoJSON(http.MethodDelete,
				core.APIPath("projects", args[0], "records", args[1], "attachments", args[2]), nil)
			if err != nil {
				return err
			}
			return app.Emit(data)
		},
	}
	core.MarkHumanConfirm(cmd, "DELETE")
	return cmd
}

func deleteRecordDetails(projectID, recordID string, record map[string]any) []string {
	content, room, stage := "", "", ""
	if record != nil {
		content = core.StringValue(record, "content")
		room = core.StringValue(record, "roomName")
		stage = core.StringValue(record, "stageName")
	}
	attachments := attachmentCount(record)
	roomLine, stageLine := "", ""
	if room != "" {
		roomLine = "房间: " + room
	}
	if stage != "" {
		stageLine = "阶段: " + stage
	}
	return core.SummaryLines(
		"项目: "+projectID,
		"记录: "+recordID,
		"内容: "+core.TruncateText(content, 80),
		roomLine,
		stageLine,
		fmt.Sprintf("附件数量: %d", attachments),
		fmt.Sprintf("影响: 将永久删除该记录及其 %d 个附件，不可恢复", attachments),
	)
}

func deleteAttachmentDetails(projectID, recordID, attachmentID string, data any) []string {
	att := core.FindByID(data, attachmentID)
	name := ""
	sizeLine := ""
	if att != nil {
		for _, key := range []string{"originalName", "fileName", "name"} {
			if v := core.StringValue(att, key); v != "" {
				name = v
				break
			}
		}
		if size, ok := core.Int64Value(att, "sizeBytes"); ok {
			sizeLine = fmt.Sprintf("大小: %d 字节", size)
		}
	}
	nameLine := ""
	if name != "" {
		nameLine = "文件名: " + name
	}
	return core.SummaryLines(
		"项目: "+projectID,
		"记录: "+recordID,
		"附件: "+attachmentID,
		nameLine,
		sizeLine,
		"影响: 将永久删除该附件，不可恢复，记录修订号递增",
	)
}

func attachmentCount(record map[string]any) int {
	if record == nil {
		return 0
	}
	switch v := record["attachments"].(type) {
	case []any:
		return len(v)
	case []map[string]any:
		return len(v)
	default:
		return 0
	}
}

func setIfNonEmpty(query url.Values, key, value string) {
	if v := strings.TrimSpace(value); v != "" {
		query.Set(key, v)
	}
}

func setMultipartField(cmd *cobra.Command, fields map[string]string, flagName, key, value string) {
	if cmd.Flags().Changed(flagName) && strings.TrimSpace(value) != "" {
		fields[key] = value
	}
}

func buildUploads(app *core.App, field string, paths []string) ([]core.FileUpload, error) {
	uploads := make([]core.FileUpload, 0, len(paths))
	for _, p := range paths {
		overrideName := ""
		if p == "-" {
			overrideName = "upload.bin"
		}
		upload, err := app.NewFileUpload(field, p, overrideName)
		if err != nil {
			return nil, err
		}
		uploads = append(uploads, upload)
	}
	return uploads, nil
}
