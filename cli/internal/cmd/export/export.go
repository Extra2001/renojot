package export

import (
	"net/url"
	"strings"

	"github.com/Extra2001/renojot/cli/internal/core"
	"github.com/spf13/cobra"
)

// New builds the export command group.
func New(app *core.App) *cobra.Command {
	cmd := &cobra.Command{
		Use:   "export",
		Short: "导出项目数据（表格、归档与 CSV）",
		Long: "以 GET 下载方式导出项目数据：XLSX 工作簿、项目归档 zip、采购清单 CSV、账本流水 CSV 与阶段施工报告 CSV。\n" +
			"每条命令支持 --out 指定保存路径（默认按服务端 Content-Disposition 文件名保存到当前目录），--out - 输出原始字节到标准输出。\n" +
			"权限由服务端校验：除阶段报告外仅家庭成员可导出。",
	}
	cmd.AddCommand(
		newXLSXCmd(app),
		newArchiveCmd(app),
		newItemsCSVCmd(app),
		newTransactionsCSVCmd(app),
		newStageReportCSVCmd(app),
	)
	return cmd
}

func runDownload(app *core.App, path string, query url.Values, out, fallback string) error {
	res, err := app.Download(path, query, out, fallback, false)
	if err != nil {
		return err
	}
	if res.Stdout {
		return nil
	}
	return app.Emit(res)
}

func newXLSXCmd(app *core.App) *cobra.Command {
	var out string
	cmd := &cobra.Command{
		Use:   "xlsx <project-id>",
		Short: "导出完整项目 XLSX 工作簿",
		Long: "下载项目完整 XLSX 工作表（预算总览、采购清单、账本流水、施工验收与整改），仅家庭成员可导出。\n" +
			"默认保存为服务端返回的文件名（renojot-project.xlsx）；--out - 输出原始字节到标准输出。",
		Args: core.ExactArgs(1),
		Example: "  renojot export xlsx p_123\n" +
			"  renojot export xlsx p_123 --out 项目汇总.xlsx\n" +
			"  renojot export xlsx p_123 --out - > project.xlsx",
		RunE: func(cmd *cobra.Command, args []string) error {
			return runDownload(app, core.APIPath("projects", args[0], "export", "project.xlsx"), nil, out, "renojot-project.xlsx")
		},
	}
	cmd.Flags().StringVar(&out, "out", "", "保存路径（选填，默认服务端文件名；- 表示输出到标准输出）")
	return cmd
}

func newArchiveCmd(app *core.App) *cobra.Command {
	var out string
	cmd := &cobra.Command{
		Use:   "archive <project-id>",
		Short: "导出完整项目归档压缩包（zip）",
		Long: "下载项目完整归档 zip（含数据快照与附件），仅家庭成员可导出。\n" +
			"服务端同一项目并发归档时可能返回 429 archive_busy（稍后重试即可）；临时磁盘空间不足时返回 507 archive_storage_full。\n" +
			"默认保存为 renojot-archive.zip；--out - 输出原始字节到标准输出。",
		Args: core.ExactArgs(1),
		Example: "  renojot export archive p_123\n" +
			"  renojot export archive p_123 --out 项目归档.zip\n" +
			"  renojot export archive p_123 --out - > archive.zip",
		RunE: func(cmd *cobra.Command, args []string) error {
			return runDownload(app, core.APIPath("projects", args[0], "export", "archive.zip"), nil, out, "renojot-archive.zip")
		},
	}
	cmd.Flags().StringVar(&out, "out", "", "保存路径（选填，默认服务端文件名；- 表示输出到标准输出）")
	return cmd
}

func newItemsCSVCmd(app *core.App) *cobra.Command {
	var out string
	cmd := &cobra.Command{
		Use:   "items-csv <project-id>",
		Short: "导出采购清单 CSV",
		Long: "下载项目采购清单 CSV（UTF-8 BOM），含来源行ID、类别、房间、名称、来源、进度、计划、预算/成交/已付/预留（元）与备注；\n" +
			"仅家庭成员可导出。默认保存为 renojot-items.csv；--out - 输出原始字节到标准输出。",
		Args: core.ExactArgs(1),
		Example: "  renojot export items-csv p_123\n" +
			"  renojot export items-csv p_123 --out 采购清单.csv",
		RunE: func(cmd *cobra.Command, args []string) error {
			return runDownload(app, core.APIPath("projects", args[0], "export", "items.csv"), nil, out, "renojot-items.csv")
		},
	}
	cmd.Flags().StringVar(&out, "out", "", "保存路径（选填，默认服务端文件名；- 表示输出到标准输出）")
	return cmd
}

func newTransactionsCSVCmd(app *core.App) *cobra.Command {
	var out string
	cmd := &cobra.Command{
		Use:   "transactions-csv <project-id>",
		Short: "导出账本流水 CSV",
		Long: "下载项目账本流水 CSV（UTF-8 BOM），金额以元显示、退款为负数；仅家庭成员可导出。\n" +
			"默认保存为 renojot-transactions.csv；--out - 输出原始字节到标准输出。",
		Args: core.ExactArgs(1),
		Example: "  renojot export transactions-csv p_123\n" +
			"  renojot export transactions-csv p_123 --out 流水.csv",
		RunE: func(cmd *cobra.Command, args []string) error {
			return runDownload(app, core.APIPath("projects", args[0], "export", "transactions.csv"), nil, out, "renojot-transactions.csv")
		},
	}
	cmd.Flags().StringVar(&out, "out", "", "保存路径（选填，默认服务端文件名；- 表示输出到标准输出）")
	return cmd
}

func newStageReportCSVCmd(app *core.App) *cobra.Command {
	var out, stage string
	cmd := &cobra.Command{
		Use:   "stage-report-csv <project-id>",
		Short: "按施工阶段导出记录、验收与整改 CSV",
		Long: "下载施工阶段报告 CSV（UTF-8 BOM），含现场记录、节点验收/复验与整改事项。\n" +
			"任意项目成员可导出；工长等外部角色只能看到 visibility=shared 的内容（家庭私密记录与价格对其不可见）。\n" +
			"--stage 非空时作为 stageName 查询参数按阶段精确筛选。默认保存为 renojot-stage-report.csv；--out - 输出原始字节到标准输出。",
		Args: core.ExactArgs(1),
		Example: "  renojot export stage-report-csv p_123\n" +
			"  renojot export stage-report-csv p_123 --stage 水电 --out 水电报告.csv",
		RunE: func(cmd *cobra.Command, args []string) error {
			query := url.Values{}
			if v := strings.TrimSpace(stage); v != "" {
				query.Set("stageName", v)
			}
			return runDownload(app, core.APIPath("projects", args[0], "export", "stage-report.csv"), query, out, "renojot-stage-report.csv")
		},
	}
	cmd.Flags().StringVar(&out, "out", "", "保存路径（选填，默认服务端文件名；- 表示输出到标准输出）")
	cmd.Flags().StringVar(&stage, "stage", "", "施工阶段名称（选填，精确匹配查询参数 stageName）")
	return cmd
}
