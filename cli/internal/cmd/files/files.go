package files

import (
	"net/http"
	"net/url"
	"strings"

	"github.com/Extra2001/renojot/cli/internal/core"
	"github.com/spf13/cobra"
)

const filesTokenPath = "/api/files/token"

// New builds the files command group for protected attachment download tokens and downloads.
func New(app *core.App) *cobra.Command {
	cmd := &cobra.Command{
		Use:   "files",
		Short: "受保护附件令牌与下载",
		Long: "获取受保护附件的短期下载令牌，并按服务端权限下载原图、缩略图或 PDF 附件。\n" +
			"下载权限由附件所属记录/实体的可见性决定：家庭私密记录附件仅家庭成员可下载，共享记录附件协作者可下载。所有接口都需要登录。",
	}
	cmd.AddCommand(
		newTokenCmd(app),
		newDownloadCmd(app),
	)
	return cmd
}

func newTokenCmd(app *core.App) *cobra.Command {
	return &cobra.Command{
		Use:   "token",
		Short: "获取受保护文件下载令牌",
		Long: "调用 POST /api/files/token 获取短期文件下载令牌（PocketBase protected files）。\n" +
			"需要登录；令牌用于在下载 URL 的 token 查询参数中鉴权，请勿泄露。\n" +
			"该请求是内部读取辅助操作，不受 --dry-run 影响（总是真实获取）。可能错误：not_logged_in、unauthorized、network_error。",
		Args:    core.ExactArgs(0),
		Example: "  renojot files token",
		RunE: func(cmd *cobra.Command, args []string) error {
			data, err := app.CallJSON(http.MethodPost, filesTokenPath, nil, &core.CallOptions{SkipDryRun: true})
			if err != nil {
				return err
			}
			return app.Emit(data)
		},
	}
}

func newDownloadCmd(app *core.App) *cobra.Command {
	var collectionID, recordID, fileName, thumb, out string
	cmd := &cobra.Command{
		Use:   "download",
		Short: "下载受保护附件（原图或缩略图）",
		Long: "先内部获取文件下载令牌（POST /api/files/token），再调用 GET /api/files/{collectionId}/{recordId}/{fileName}?token=...下载受保护附件。\n" +
			"路径中的 recordId 是附件集合中的记录 id（即附件 DTO 的 id，不是父级记录 DTO 的 recordId）。\n" +
			"需要登录；权限不足或附件不存在时返回服务端错误（如 404 not_found）。\n" +
			"--thumb 可指定缩略图尺寸（如 320x320）；--out 省略时按服务端 Content-Disposition 文件名保存到当前目录，传 - 则把文件字节输出到标准输出（不输出 JSON）。\n" +
			"下载文件写入失败时返回 download_failed。该命令为只读下载，不适用 --dry-run（令牌请求也不会被跳过）。",
		Args: core.ExactArgs(0),
		Example: "  renojot files download --collection-id c_att --record-id rec_1 --file-name photo.png\n" +
			"  renojot files download --collection-id c_att --record-id rec_1 --file-name photo.png --thumb 320x320 --out ./thumb.png\n" +
			"  renojot files download --collection-id c_att --record-id rec_1 --file-name photo.png --out - > photo.png",
		RunE: func(cmd *cobra.Command, args []string) error {
			if err := core.RequireFlags(cmd, "collection-id", "record-id", "file-name"); err != nil {
				return err
			}
			tokenData, err := app.CallJSON(http.MethodPost, filesTokenPath, nil, &core.CallOptions{SkipDryRun: true})
			if err != nil {
				return err
			}
			payload, ok := tokenData.(map[string]any)
			if !ok {
				return &core.Error{Code: "invalid_response", Message: "文件令牌响应格式不正确", ExitCode: 1}
			}
			token, _ := payload["token"].(string)
			token = strings.TrimSpace(token)
			if token == "" {
				return &core.Error{Code: "invalid_response", Message: "文件令牌响应缺少 token", ExitCode: 1}
			}

			path := "/api/files/" + url.PathEscape(collectionID) + "/" + url.PathEscape(recordID) + "/" + url.PathEscape(fileName)
			query := url.Values{}
			query.Set("token", token)
			if v := strings.TrimSpace(thumb); v != "" {
				query.Set("thumb", v)
			}
			res, err := app.Download(path, query, out, fileName, true)
			if err != nil {
				return err
			}
			if res.Stdout {
				return nil
			}
			return app.Emit(res)
		},
	}
	cmd.Flags().StringVar(&collectionID, "collection-id", "", "附件集合 id（必填，对应附件 DTO 的 collectionId）")
	cmd.Flags().StringVar(&recordID, "record-id", "", "附件集合记录 id（必填，对应附件 DTO 的 id，不是父记录的 recordId）")
	cmd.Flags().StringVar(&fileName, "file-name", "", "附件存储文件名（必填，对应附件 DTO 的 fileName）")
	cmd.Flags().StringVar(&thumb, "thumb", "", "缩略图尺寸，如 320x320（选填）")
	cmd.Flags().StringVar(&out, "out", "", "输出文件路径（选填；默认按 Content-Disposition 文件名，- 表示输出到标准输出）")
	return cmd
}
