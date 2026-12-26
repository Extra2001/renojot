package items

import (
	"net/http"

	"github.com/Extra2001/renojot/cli/internal/core"
	"github.com/spf13/cobra"
)

type candidateFlags struct {
	modelName        string
	brand            string
	url              string
	pros             string
	cons             string
	specsText        string
	installNotes     string
	bodyWidthMm      int64
	bodyDepthMm      int64
	bodyHeightMm     int64
	minClearanceW    int64
	minClearanceD    int64
	minClearanceH    int64
	cabinetNetW      int64
	cabinetNetD      int64
	cabinetNetH      int64
	clearDimensions  bool
	expectedRevision int64
}

func (f *candidateFlags) register(cmd *cobra.Command, forUpdate bool) {
	modelDesc := "候选型号名称（必填，1-160 字）"
	if forUpdate {
		modelDesc = "候选型号名称（选填）"
	}
	cmd.Flags().StringVar(&f.modelName, "model-name", "", modelDesc)
	cmd.Flags().StringVar(&f.brand, "brand", "", "品牌（选填）")
	cmd.Flags().StringVar(&f.url, "url", "", "商品链接（选填）")
	cmd.Flags().StringVar(&f.pros, "pros", "", "优点（选填）")
	cmd.Flags().StringVar(&f.cons, "cons", "", "缺点（选填）")
	cmd.Flags().StringVar(&f.specsText, "specs-text", "", "规格参数文本（选填，字段 specsText）")
	cmd.Flags().StringVar(&f.installNotes, "install-notes", "", "安装要求说明（选填）")
	cmd.Flags().Int64Var(&f.bodyWidthMm, "body-width-mm", 0, "机身宽度，毫米（选填，0 合法）")
	cmd.Flags().Int64Var(&f.bodyDepthMm, "body-depth-mm", 0, "机身深度，毫米（选填，0 合法）")
	cmd.Flags().Int64Var(&f.bodyHeightMm, "body-height-mm", 0, "机身高度，毫米（选填，0 合法）")
	cmd.Flags().Int64Var(&f.minClearanceW, "min-clearance-width-mm", 0, "厂家最小预留宽度，毫米（选填）")
	cmd.Flags().Int64Var(&f.minClearanceD, "min-clearance-depth-mm", 0, "厂家最小预留深度，毫米（选填）")
	cmd.Flags().Int64Var(&f.minClearanceH, "min-clearance-height-mm", 0, "厂家最小预留高度，毫米（选填）")
	cmd.Flags().Int64Var(&f.cabinetNetW, "cabinet-net-width-mm", 0, "柜内净宽度，毫米（选填）")
	cmd.Flags().Int64Var(&f.cabinetNetD, "cabinet-net-depth-mm", 0, "柜内净深度，毫米（选填）")
	cmd.Flags().Int64Var(&f.cabinetNetH, "cabinet-net-height-mm", 0, "柜内净高度，毫米（选填）")
	cmd.Flags().BoolVar(&f.clearDimensions, "clear-dimensions", false, "清空全部尺寸（选填，仅更新时有效）")
	if forUpdate {
		cmd.Flags().Int64Var(&f.expectedRevision, "expected-revision", 0, "当前候选型号版本号 revision（必填）")
	}
}

func (f *candidateFlags) apply(cmd *cobra.Command, body map[string]any) {
	core.SetIfChanged(cmd, body, "model-name", "modelName", f.modelName)
	core.SetIfChanged(cmd, body, "brand", "brand", f.brand)
	core.SetIfChanged(cmd, body, "url", "url", f.url)
	core.SetIfChanged(cmd, body, "pros", "pros", f.pros)
	core.SetIfChanged(cmd, body, "cons", "cons", f.cons)
	core.SetIfChanged(cmd, body, "specs-text", "specsText", f.specsText)
	core.SetIfChanged(cmd, body, "install-notes", "installNotes", f.installNotes)
	core.SetIfChanged(cmd, body, "body-width-mm", "bodyWidthMm", f.bodyWidthMm)
	core.SetIfChanged(cmd, body, "body-depth-mm", "bodyDepthMm", f.bodyDepthMm)
	core.SetIfChanged(cmd, body, "body-height-mm", "bodyHeightMm", f.bodyHeightMm)
	core.SetIfChanged(cmd, body, "min-clearance-width-mm", "minClearanceWidthMm", f.minClearanceW)
	core.SetIfChanged(cmd, body, "min-clearance-depth-mm", "minClearanceDepthMm", f.minClearanceD)
	core.SetIfChanged(cmd, body, "min-clearance-height-mm", "minClearanceHeightMm", f.minClearanceH)
	core.SetIfChanged(cmd, body, "cabinet-net-width-mm", "cabinetNetWidthMm", f.cabinetNetW)
	core.SetIfChanged(cmd, body, "cabinet-net-depth-mm", "cabinetNetDepthMm", f.cabinetNetD)
	core.SetIfChanged(cmd, body, "cabinet-net-height-mm", "cabinetNetHeightMm", f.cabinetNetH)
	core.SetIfChanged(cmd, body, "clear-dimensions", "clearDimensions", f.clearDimensions)
}

func newCandidateCmd(app *core.App) *cobra.Command {
	cmd := &cobra.Command{
		Use:   "candidate",
		Short: "物品候选型号管理",
		Long:  "为采购物品新增、修改或删除候选型号。尺寸统一使用毫米整数，未知值不传（不传即保留未知）；--clear-dimensions 可清空全部尺寸。",
	}
	cmd.AddCommand(
		newCandidateCreateCmd(app),
		newCandidateUpdateCmd(app),
		newCandidateDeleteCmd(app),
	)
	return cmd
}

func newCandidateCreateCmd(app *core.App) *cobra.Command {
	var f candidateFlags
	cmd := &cobra.Command{
		Use:   "create <project-id> <item-id>",
		Short: "新增候选型号",
		Long: "为物品新增候选型号。尺寸单位为毫米，可选字段仅在显式传入时发送；0 为合法尺寸值。\n" +
			"净空校验使用柜内净尺寸与机身尺寸或厂家最小预留（取较大者）比较。",
		Args: core.ExactArgs(2),
		Example: "  renojot items candidate create p_123 it_456 --model-name X1 --brand 示例 --body-width-mm 600 --cabinet-net-width-mm 650\n" +
			"  renojot items candidate create p_123 it_456 --model-name Y2 --specs-text 额定功率 2000W --install-notes 需 16A 插座",
		RunE: func(cmd *cobra.Command, args []string) error {
			if err := core.RequireFlags(cmd, "model-name"); err != nil {
				return err
			}
			body := map[string]any{"modelName": f.modelName}
			f.apply(cmd, body)
			data, err := app.DoJSON(http.MethodPost, core.APIPath("projects", args[0], "items", args[1], "candidates"), body)
			if err != nil {
				return err
			}
			return app.Emit(data)
		},
	}
	f.register(cmd, false)
	return cmd
}

func newCandidateUpdateCmd(app *core.App) *cobra.Command {
	var f candidateFlags
	cmd := &cobra.Command{
		Use:   "update <project-id> <item-id> <candidate-id>",
		Short: "更新候选型号（乐观锁）",
		Long: "按 --expected-revision 乐观锁更新候选型号；版本不一致返回 409 revision_conflict。\n" +
			"可选字段仅在显式传入时发送，尺寸支持显式 0；--clear-dimensions 清空全部尺寸。\n" +
			"若该候选是物品当前选定型号且尺寸或安装要求变化，关联交底卡需重新确认。",
		Args: core.ExactArgs(3),
		Example: "  renojot items candidate update p_123 it_456 c_789 --expected-revision 1 --body-width-mm 600\n" +
			"  renojot items candidate update p_123 it_456 c_789 --expected-revision 2 --clear-dimensions",
		RunE: func(cmd *cobra.Command, args []string) error {
			if err := core.RequireFlags(cmd, "expected-revision"); err != nil {
				return err
			}
			body := map[string]any{"expectedRevision": f.expectedRevision}
			f.apply(cmd, body)
			data, err := app.DoJSON(http.MethodPatch, core.APIPath("projects", args[0], "items", args[1], "candidates", args[2]), body)
			if err != nil {
				return err
			}
			return app.Emit(data)
		},
	}
	f.register(cmd, true)
	return cmd
}

func newCandidateDeleteCmd(app *core.App) *cobra.Command {
	return &cobra.Command{
		Use:   "delete <project-id> <item-id> <candidate-id>",
		Short: "删除候选型号",
		Long:  "永久删除候选型号及其报价、关联记录；需要 --yes 确认，不可撤销。若为已选型号会清空物品选择。",
		Args:  core.ExactArgs(3),
		Example: "  renojot items candidate delete p_123 it_456 c_789 --yes\n" +
			"  renojot items candidate delete p_123 it_456 c_789 --dry-run",
		RunE: func(cmd *cobra.Command, args []string) error {
			if err := app.RequireConfirm("删除候选型号"); err != nil {
				return err
			}
			data, err := app.DoJSON(http.MethodDelete, core.APIPath("projects", args[0], "items", args[1], "candidates", args[2]), nil)
			if err != nil {
				return err
			}
			return app.Emit(data)
		},
	}
}

func newQuoteCmd(app *core.App) *cobra.Command {
	cmd := &cobra.Command{
		Use:   "quote",
		Short: "候选型号报价管理",
		Long:  "为候选型号记录或删除报价。价格一律为人民币整数分（cents）。",
	}
	cmd.AddCommand(
		newQuoteCreateCmd(app),
		newQuoteDeleteCmd(app),
	)
	return cmd
}

func newQuoteCreateCmd(app *core.App) *cobra.Command {
	var priceCents int64
	var channel, quotedDate, notes string
	cmd := &cobra.Command{
		Use:   "create <project-id> <item-id> <candidate-id>",
		Short: "为候选型号新增报价",
		Long: "为候选型号新增一条报价。--price-cents 为必填的人民币整数分，0 合法表示免费；\n" +
			"--quoted-date 不传时服务端默认使用当天日期（YYYY-MM-DD）。",
		Args: core.ExactArgs(3),
		Example: "  renojot items quote create p_123 it_456 c_789 --price-cents 129900 --channel 官方旗舰店\n" +
			"  renojot items quote create p_123 it_456 c_789 --price-cents 119900 --quoted-date 2026-01-02 --notes 含安装",
		RunE: func(cmd *cobra.Command, args []string) error {
			if err := core.RequireFlags(cmd, "price-cents"); err != nil {
				return err
			}
			body := map[string]any{"priceCents": priceCents}
			core.SetIfChanged(cmd, body, "channel", "channel", channel)
			core.SetIfChanged(cmd, body, "quoted-date", "quotedDate", quotedDate)
			core.SetIfChanged(cmd, body, "notes", "notes", notes)
			data, err := app.DoJSON(http.MethodPost, core.APIPath("projects", args[0], "items", args[1], "candidates", args[2], "quotes"), body)
			if err != nil {
				return err
			}
			return app.Emit(data)
		},
	}
	cmd.Flags().Int64Var(&priceCents, "price-cents", 0, "报价金额，人民币整数分（必填，0 合法表示免费）")
	cmd.Flags().StringVar(&channel, "channel", "", "报价渠道（选填）")
	cmd.Flags().StringVar(&quotedDate, "quoted-date", "", "报价日期 YYYY-MM-DD（选填，默认当天）")
	cmd.Flags().StringVar(&notes, "notes", "", "报价备注（选填）")
	return cmd
}

func newQuoteDeleteCmd(app *core.App) *cobra.Command {
	return &cobra.Command{
		Use:   "delete <project-id> <item-id> <candidate-id> <quote-id>",
		Short: "删除候选型号报价",
		Long:  "永久删除指定报价；需要 --yes 确认，不可撤销。",
		Args:  core.ExactArgs(4),
		Example: "  renojot items quote delete p_123 it_456 c_789 q_012 --yes\n" +
			"  renojot items quote delete p_123 it_456 c_789 q_012 --dry-run",
		RunE: func(cmd *cobra.Command, args []string) error {
			if err := app.RequireConfirm("删除报价"); err != nil {
				return err
			}
			data, err := app.DoJSON(http.MethodDelete, core.APIPath("projects", args[0], "items", args[1], "candidates", args[2], "quotes", args[3]), nil)
			if err != nil {
				return err
			}
			return app.Emit(data)
		},
	}
}
