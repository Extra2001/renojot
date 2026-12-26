package items

import (
	"net/http"

	"github.com/Extra2001/renojot/cli/internal/core"
	"github.com/spf13/cobra"
)

func newImportCmd(app *core.App) *cobra.Command {
	cmd := &cobra.Command{
		Use:   "import",
		Short: "CSV 批量导入采购物品",
		Long: "上传 UTF-8 CSV（可选 BOM）预览或提交导入采购清单。\n" +
			"表头支持「采购项目/名称」「类别」「房间」「预算」「已购」「备注」等；金额按元填写，最多两位小数。\n" +
			"空预算保持为空（不填 0）；不会导入付款或猜测成交价；按来源行ID 判重，重复提交幂等跳过。",
	}
	cmd.AddCommand(
		newImportPreviewCmd(app),
		newImportCommitCmd(app),
	)
	return cmd
}

func newImportPreviewCmd(app *core.App) *cobra.Command {
	var filePath string
	cmd := &cobra.Command{
		Use:   "preview <project-id>",
		Short: "预览 CSV 导入结果",
		Long: "调用 multipart 上传（字段名 file）解析 CSV 并返回预览：\n" +
			"列识别、总行数、可导入行数、重复行数、错误行数与明细，不写入数据。\n" +
			"--file 为文件路径，或 - 表示从标准输入读取（上传文件名为 import.csv）。",
		Args: core.ExactArgs(1),
		Example: "  renojot items import preview p_123 --file 采购清单.csv\n" +
			"  cat 采购清单.csv | renojot items import preview p_123 --file -",
		RunE: func(cmd *cobra.Command, args []string) error {
			if err := core.RequireFlags(cmd, "file"); err != nil {
				return err
			}
			upload, err := app.NewFileUpload("file", filePath, "import.csv")
			if err != nil {
				return err
			}
			data, err := app.CallMultipart(http.MethodPost,
				core.APIPath("projects", args[0], "items", "import-csv", "preview"),
				nil, []core.FileUpload{upload})
			if err != nil {
				return err
			}
			return app.Emit(data)
		},
	}
	cmd.Flags().StringVar(&filePath, "file", "", "CSV 文件路径，或 - 表示从标准输入读取（必填）")
	return cmd
}

func newImportCommitCmd(app *core.App) *cobra.Command {
	var filePath string
	cmd := &cobra.Command{
		Use:   "commit <project-id>",
		Short: "提交 CSV 导入",
		Long: "调用 multipart 上传（字段名 file）解析并导入 CSV 中非重复且无错误的行。\n" +
			"按来源行ID 判重：已存在或文件内重复的行会跳过，不重复创建物品；空预算保持为空，不导入付款。\n" +
			"--file 为文件路径，或 - 表示从标准输入读取（上传文件名为 import.csv）。",
		Args: core.ExactArgs(1),
		Example: "  renojot items import commit p_123 --file 采购清单.csv\n" +
			"  cat 采购清单.csv | renojot items import commit p_123 --file -",
		RunE: func(cmd *cobra.Command, args []string) error {
			if err := core.RequireFlags(cmd, "file"); err != nil {
				return err
			}
			upload, err := app.NewFileUpload("file", filePath, "import.csv")
			if err != nil {
				return err
			}
			data, err := app.CallMultipart(http.MethodPost,
				core.APIPath("projects", args[0], "items", "import-csv", "commit"),
				nil, []core.FileUpload{upload})
			if err != nil {
				return err
			}
			return app.Emit(data)
		},
	}
	cmd.Flags().StringVar(&filePath, "file", "", "CSV 文件路径，或 - 表示从标准输入读取（必填）")
	return cmd
}
