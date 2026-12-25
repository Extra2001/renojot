package finance

import (
	"bytes"
	"database/sql"
	"encoding/csv"
	"fmt"

	"github.com/Extra2001/renojot/server/internal/authz"
	"github.com/pocketbase/dbx"
	"github.com/pocketbase/pocketbase/core"
)

func handleExportTransactionsCSV(e *core.RequestEvent) error {
	projectID := e.Request.PathValue("id")
	if _, err := authz.RequireFamilyMember(e, projectID); err != nil {
		return err
	}

	recs, err := e.App.FindRecordsByFilter(
		"transactions",
		"project = {:project}",
		"-occurredAt,-created",
		5000,
		0,
		dbx.Params{"project": projectID},
	)
	if err != nil {
		return e.InternalServerError("导出账本失败", err)
	}

	var buf bytes.Buffer
	buf.Write([]byte{0xEF, 0xBB, 0xBF})
	w := csv.NewWriter(&buf)
	_ = w.Write([]string{"日期", "类型", "付款阶段", "状态", "分类", "关联物品或合同", "金额（元）", "记录人", "备注"})
	for _, r := range recs {
		amt := int64(r.GetInt("amountCents"))
		if r.GetString("txType") == "refund" {
			amt = -amt
		}
		_ = w.Write([]string{
			sanitizeCell(r.GetString("occurredAt")),
			txTypeZh(r.GetString("txType")),
			stageZh(r.GetString("paymentStage")),
			statusZh(r.GetString("status")),
			sanitizeCell(r.GetString("category")),
			sanitizeCell(resolveTxTargetName(e.App, r)),
			formatCents(amt),
			sanitizeCell(r.GetString("authorName")),
			sanitizeCell(r.GetString("note")),
		})
	}
	w.Flush()

	e.Response.Header().Set("Content-Type", "text/csv; charset=utf-8")
	e.Response.Header().Set("Content-Disposition", `attachment; filename="renojot-transactions.csv"`)
	_, err = e.Response.Write(buf.Bytes())
	return err
}

func sanitizeCell(s string) string {
	if s == "" {
		return ""
	}
	switch s[0] {
	case '=', '+', '-', '@', '\t', '\r':
		return "'" + s
	default:
		return s
	}
}

func formatCents(c int64) string {
	sign := ""
	if c < 0 {
		sign = "-"
		c = -c
	}
	return fmt.Sprintf("%s%d.%02d", sign, c/100, c%100)
}

func txTypeZh(t string) string {
	if t == "refund" {
		return "退款"
	}
	return "支出"
}

func stageZh(s string) string {
	switch s {
	case "full":
		return "全款"
	case "deposit":
		return "定金"
	case "milestone":
		return "合同分期"
	case "balance":
		return "尾款"
	case "install":
		return "安装费"
	default:
		return "其他"
	}
}

func statusZh(s string) string {
	switch s {
	case "pending_refund":
		return "待退"
	case "reversed":
		return "已冲正"
	default:
		return "已入账"
	}
}

var _ = sql.ErrNoRows
