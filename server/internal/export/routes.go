package export

import (
	"encoding/json"
	"fmt"
	"strings"

	"github.com/Extra2001/renojot/server/internal/authz"
	"github.com/Extra2001/renojot/server/internal/finance"
	"github.com/Extra2001/renojot/server/internal/ops"
	"github.com/pocketbase/dbx"
	"github.com/pocketbase/pocketbase/apis"
	"github.com/pocketbase/pocketbase/core"
)

// RegisterRoutes mounts M4 XLSX workbook and full project archive (.zip) export endpoints.
func RegisterRoutes(se *core.ServeEvent) {
	authed := se.Router.Group("/api/renovation/v1")
	authed.Bind(apis.RequireAuth("users"))

	authed.GET("/projects/{id}/export/project.xlsx", handleExportProjectXLSX)
	authed.GET("/projects/{id}/export/archive.zip", handleExportProjectArchive)
}

func handleExportProjectXLSX(e *core.RequestEvent) error {
	projectID := e.Request.PathValue("id")
	if _, err := authz.RequireFamilyMember(e, projectID); err != nil {
		return err
	}

	xlsxBytes, err := buildProjectWorkbook(e.App, projectID)
	if err != nil {
		return e.InternalServerError("生成 XLSX 工作簿失败", err)
	}

	ops.WriteAuditLog(
		e.App,
		projectID,
		e.Auth.Id,
		authz.DisplayNameForUser(e.Auth),
		"export_xlsx",
		"project",
		projectID,
		"导出完整项目 XLSX 表格",
	)

	e.Response.Header().Set("Content-Type", "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet")
	e.Response.Header().Set("Content-Disposition", `attachment; filename="renojot-project.xlsx"`)
	_, err = e.Response.Write(xlsxBytes)
	return err
}

func buildProjectWorkbook(app core.App, projectID string) ([]byte, error) {
	proj, err := app.FindRecordById("projects", projectID)
	if err != nil {
		return nil, err
	}
	budget, err := finance.LoadProjectBudgetSummary(app, projectID)
	if err != nil {
		return nil, err
	}
	items, err := app.FindRecordsByFilter("items", "project = {:p}", "category,name", 5000, 0, dbx.Params{"p": projectID})
	if err != nil {
		return nil, err
	}
	txs, err := app.FindRecordsByFilter("transactions", "project = {:p}", "-occurredAt,-created", 5000, 0, dbx.Params{"p": projectID})
	if err != nil {
		return nil, err
	}
	contracts, err := app.FindRecordsByFilter("contracts", "project = {:p}", "created", 200, 0, dbx.Params{"p": projectID})
	if err != nil {
		return nil, err
	}
	changes, err := app.FindRecordsByFilter("changes", "project = {:p}", "created", 1000, 0, dbx.Params{"p": projectID})
	if err != nil {
		return nil, err
	}
	inspections, err := app.FindRecordsByFilter("inspections", "project = {:p}", "-created", 1000, 0, dbx.Params{"p": projectID})
	if err != nil {
		return nil, err
	}
	issues, err := app.FindRecordsByFilter("issues", "project = {:p}", "-created", 1000, 0, dbx.Params{"p": projectID})
	if err != nil {
		return nil, err
	}

	// Sheet 1: 预算总览与合同
	budgetRows := [][]string{
		{"项目名称", proj.GetString("name")},
		{"总预算上限（元）", formatOptCents(budget.BudgetCapCents)},
		{"已付净额（元）", formatCents(budget.NetPaidCents)},
		{"待退金额（元）", formatCents(budget.PendingRefundCents)},
		{"可用余额（元）", formatOptCents(budget.AvailableBalanceCents)},
		{"尚需预留（元）", formatCents(budget.RemainingReserveCents)},
		{"预计最终支出（元）", formatCents(budget.ProjectedFinalSpendCents)},
		{"预计结余（元）", formatOptCents(budget.ProjectedBalanceCents)},
	}
	if len(contracts) > 0 {
		budgetRows = append(budgetRows, []string{"", ""})
		budgetRows = append(budgetRows, []string{"【合同与变更单】", ""})
		for _, c := range contracts {
			budgetRows = append(budgetRows, []string{
				"合同：" + c.GetString("title"),
				"基础价 " + formatCents(int64(c.GetInt("baseAmountCents"))) + " 元（含软装额度 " + formatCents(int64(c.GetInt("softFurnishingAllowanceCents"))) + " 元）· 状态：" + contractStatusZh(c.GetString("status")),
			})
		}
		for _, ch := range changes {
			budgetRows = append(budgetRows, []string{
				"变更单：" + ch.GetString("title"),
				"价差 " + formatCents(int64(ch.GetInt("deltaCents"))) + " 元 · 状态：" + changeStatusZh(ch.GetString("status")),
			})
		}
	}

	// Sheet 2: 采购清单
	itemRows := make([][]string, 0, len(items))
	itemNameByID := make(map[string]string, len(items))
	for _, it := range items {
		itemNameByID[it.Id] = it.GetString("name")
		itemRows = append(itemRows, []string{
			it.GetString("category"),
			it.GetString("name"),
			it.GetString("roomName"),
			it.GetString("source"),
			it.GetString("planStatus"),
			it.GetString("progress"),
			formatStrCents(it.GetString("budgetCentsStr")),
			formatStrCents(it.GetString("confirmedTotalCentsStr")),
			it.GetString("notes"),
		})
	}

	// Sheet 3: 账本流水
	contractNameByID := make(map[string]string, len(contracts))
	for _, c := range contracts {
		contractNameByID[c.Id] = c.GetString("title")
	}
	txRows := make([][]string, 0, len(txs))
	for _, tx := range txs {
		target := itemNameByID[tx.GetString("item")]
		if target == "" {
			target = contractNameByID[tx.GetString("contract")]
		}
		amt := int64(tx.GetInt("amountCents"))
		if tx.GetString("txType") == "refund" {
			amt = -amt
		}
		txRows = append(txRows, []string{
			tx.GetString("occurredAt"),
			tx.GetString("txType"),
			tx.GetString("paymentStage"),
			exportTxStatusZh(tx.GetString("status")),
			tx.GetString("category"),
			target,
			formatCents(amt),
			tx.GetString("authorName"),
			tx.GetString("note"),
		})
	}

	// Sheet 4: 施工验收与整改
	siteRows := make([][]string, 0, len(inspections)+len(issues))
	for _, ins := range inspections {
		kind := "节点验收"
		if ins.GetBool("isReinspection") {
			kind = "节点复验"
		}
		siteRows = append(siteRows, []string{
			kind,
			ins.GetString("stageName"),
			ins.GetString("roomName"),
			ins.GetString("wallLabel"),
			ins.GetString("title"),
			ins.GetString("result"),
			ins.GetString("authorName"),
			ins.GetString("notes"),
			ins.GetString("created"),
		})
	}
	for _, iss := range issues {
		siteRows = append(siteRows, []string{
			"整改事项",
			iss.GetString("stageName"),
			iss.GetString("roomName"),
			iss.GetString("wallLabel"),
			iss.GetString("title"),
			iss.GetString("status"),
			iss.GetString("assigneeName"),
			iss.GetString("description"),
			iss.GetString("created"),
		})
	}

	return BuildXLSX([]Sheet{
		{
			Name:    "预算总览",
			Headers: []string{"指标", "数值"},
			Rows:    budgetRows,
		},
		{
			Name:    "采购清单",
			Headers: []string{"分类", "物品名称", "房间", "来源", "计划状态", "采购进度", "预算（元）", "最终成交价（元）", "备注"},
			Rows:    itemRows,
		},
		{
			Name:    "账本流水",
			Headers: []string{"发生时间", "类型", "阶段", "状态", "分类", "关联物品或合同", "金额（元）", "记录人", "备注"},
			Rows:    txRows,
		},
		{
			Name:    "施工验收与整改",
			Headers: []string{"类别", "施工阶段", "房间", "墙面", "事项", "结论或状态", "经手或负责人", "说明", "创建时间"},
			Rows:    siteRows,
		},
	})
}

func buildProjectJSONSnapshot(app core.App, proj *core.Record) ([]byte, []*core.Record, error) {
	pid := proj.Id
	collections := []string{
		"records", "attachments", "items", "candidates", "quotes",
		"handoffs", "record_links", "contracts", "changes", "transactions",
		"stages", "tasks", "inspections", "issues",
	}

	data := map[string]any{
		"project": proj.PublicExport(),
	}
	var attachments []*core.Record
	for _, name := range collections {
		recs, err := app.FindAllRecords(name, dbx.HashExp{"project": pid})
		if err != nil {
			return nil, nil, err
		}
		if name == "attachments" {
			attachments = recs
		}
		exported := make([]map[string]any, 0, len(recs))
		for _, r := range recs {
			exported = append(exported, r.PublicExport())
		}
		data[name] = exported
	}

	raw, err := json.MarshalIndent(data, "", "  ")
	return raw, attachments, err
}

func formatCents(c int64) string {
	sign := ""
	if c < 0 {
		sign = "-"
		c = -c
	}
	return fmt.Sprintf("%s%d.%02d", sign, c/100, c%100)
}

func formatOptCents(c *int64) string {
	if c == nil {
		return "未设置"
	}
	return formatCents(*c)
}

func formatStrCents(raw string) string {
	raw = strings.TrimSpace(raw)
	if raw == "" {
		return "待定"
	}
	var v int64
	if _, err := fmt.Sscanf(raw, "%d", &v); err != nil {
		return raw
	}
	return formatCents(v)
}

func contractStatusZh(s string) string {
	switch s {
	case "completed":
		return "已完工"
	case "cancelled":
		return "已作废"
	default:
		return "履约中"
	}
}

func changeStatusZh(s string) string {
	switch s {
	case "approved":
		return "已批准"
	case "rejected":
		return "已拒绝"
	case "voided":
		return "已作废"
	default:
		return "待审批"
	}
}

func exportTxStatusZh(s string) string {
	switch s {
	case "pending_refund":
		return "待退"
	case "reversed":
		return "已冲正"
	default:
		return "已入账"
	}
}
