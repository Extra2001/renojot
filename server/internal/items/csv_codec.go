package items

import (
	"bufio"
	"bytes"
	"encoding/csv"
	"fmt"
	"io"
	"strconv"
	"strings"
)

// ParsedCSVRow represents one normalized row from a UTF-8 purchase CSV.
type ParsedCSVRow struct {
	LineNumber   int    `json:"lineNumber"`
	SourceRowID  string `json:"sourceRowId"`
	Category     string `json:"category"`
	Name         string `json:"name"`
	BudgetCents  *int64 `json:"budgetCents"`
	IsPurchased  bool   `json:"isPurchased"`
	Notes        string `json:"notes"`
	Duplicate    bool   `json:"duplicate"`
	ErrorMessage string `json:"errorMessage,omitempty"`
}

// CSVPreviewResult summarizes a parsed purchase CSV prior to commit.
type CSVPreviewResult struct {
	Currency         string         `json:"currency"`
	ColumnsDetected  []string       `json:"columnsDetected"`
	TotalRows        int            `json:"totalRows"`
	ImportableRows   int            `json:"importableRows"`
	DuplicateRows    int            `json:"duplicateRows"`
	ErrorRows        int            `json:"errorRows"`
	TotalBudgetCents int64          `json:"totalBudgetCents"`
	Rows             []ParsedCSVRow `json:"rows"`
}

// ParsePurchaseCSV parses UTF-8 CSV (with optional BOM) into normalized rows.
// Empty prices stay nil (never filled with 0). Payments are NOT auto-imported from CSV.
func ParsePurchaseCSV(raw []byte, existingSourceRowIDs map[string]bool) (*CSVPreviewResult, error) {
	return parsePurchaseCSV(bytes.NewReader(raw), existingSourceRowIDs)
}

func parsePurchaseCSV(src io.Reader, existingSourceRowIDs map[string]bool) (*CSVPreviewResult, error) {
	input := bufio.NewReader(src)
	if head, _ := input.Peek(3); string(head) == "\xef\xbb\xbf" {
		input.Discard(3)
	}
	r := csv.NewReader(input)
	r.FieldsPerRecord = -1
	r.TrimLeadingSpace = true

	header, err := r.Read()
	if err != nil {
		if err == io.EOF {
			return nil, fmt.Errorf("CSV 文件为空")
		}
		return nil, fmt.Errorf("解析 CSV 表头失败: %w", err)
	}

	colIdx := mapHeaders(header)
	if colIdx.name < 0 {
		return nil, fmt.Errorf("未找到「采购项目」或「名称」列，请检查表头")
	}

	seenInFile := make(map[string]bool)
	result := &CSVPreviewResult{
		Currency:        "CNY",
		ColumnsDetected: header,
		Rows:            make([]ParsedCSVRow, 0),
	}

	lineNum := 1
	for {
		rec, err := r.Read()
		if err == io.EOF {
			break
		}
		lineNum++
		if err != nil {
			result.TotalRows++
			result.ErrorRows++
			result.Rows = append(result.Rows, ParsedCSVRow{
				LineNumber:   lineNum,
				ErrorMessage: "行格式解析失败",
			})
			continue
		}

		name := getCell(rec, colIdx.name)
		if name == "" {
			// Skip completely blank lines
			if isBlankRow(rec) {
				continue
			}
			result.TotalRows++
			result.ErrorRows++
			result.Rows = append(result.Rows, ParsedCSVRow{
				LineNumber:   lineNum,
				ErrorMessage: "缺少物品名称",
			})
			continue
		}

		// Skip obvious summary rows (e.g. 合计/总计)
		if name == "合计" || name == "总计" {
			continue
		}

		result.TotalRows++
		category := getCell(rec, colIdx.category)
		rowID := getCell(rec, colIdx.sourceRowID)
		if rowID == "" {
			rowID = fmt.Sprintf("csv-row-%d-%s", lineNum, name)
		}
		notes := getCell(rec, colIdx.notes)
		purchased := parseChineseBool(getCell(rec, colIdx.purchased))

		budgetStr := getCell(rec, colIdx.budget)
		budgetCents, parseErr := parseYuanToCents(budgetStr)
		if parseErr != nil {
			result.ErrorRows++
			result.Rows = append(result.Rows, ParsedCSVRow{
				LineNumber:   lineNum,
				SourceRowID:  rowID,
				Category:     category,
				Name:         name,
				Notes:        notes,
				ErrorMessage: "预算金额格式不正确：" + budgetStr,
			})
			continue
		}

		dup := existingSourceRowIDs[rowID] || seenInFile[rowID]
		seenInFile[rowID] = true

		row := ParsedCSVRow{
			LineNumber:  lineNum,
			SourceRowID: rowID,
			Category:    category,
			Name:        name,
			BudgetCents: budgetCents,
			IsPurchased: purchased,
			Notes:       notes,
			Duplicate:   dup,
		}
		result.Rows = append(result.Rows, row)

		if dup {
			result.DuplicateRows++
		} else {
			result.ImportableRows++
			if budgetCents != nil {
				result.TotalBudgetCents += *budgetCents
			}
		}
	}

	return result, nil
}

type headerMap struct {
	sourceRowID int
	category    int
	name        int
	budget      int
	purchased   int
	notes       int
}

func mapHeaders(header []string) headerMap {
	hm := headerMap{
		sourceRowID: -1,
		category:    -1,
		name:        -1,
		budget:      -1,
		purchased:   -1,
		notes:       -1,
	}
	for i, raw := range header {
		h := strings.TrimSpace(strings.ToLower(raw))
		switch {
		case h == "来源行id" || h == "sourcerowid" || h == "行id" || h == "id":
			hm.sourceRowID = i
		case h == "类别" || h == "分类" || h == "category":
			hm.category = i
		case h == "采购项目" || h == "物品" || h == "名称" || h == "name":
			hm.name = i
		case strings.Contains(h, "预算") || h == "budget":
			hm.budget = i
		case strings.Contains(h, "已购") || h == "purchased":
			hm.purchased = i
		case strings.Contains(h, "备注") || strings.Contains(h, "选型") || h == "notes":
			hm.notes = i
		}
	}
	return hm
}

func getCell(rec []string, idx int) string {
	if idx < 0 || idx >= len(rec) {
		return ""
	}
	return strings.TrimSpace(rec[idx])
}

func isBlankRow(rec []string) bool {
	for _, c := range rec {
		if strings.TrimSpace(c) != "" {
			return false
		}
	}
	return true
}

func parseChineseBool(raw string) bool {
	switch strings.ToLower(strings.TrimSpace(raw)) {
	case "是", "true", "yes", "1", "已购", "√":
		return true
	default:
		return false
	}
}

// parseYuanToCents parses a Yuan decimal string (e.g. "5,299", "5299.50", "") into integer cents without binary float!
func parseYuanToCents(raw string) (*int64, error) {
	cleaned := strings.TrimSpace(raw)
	if cleaned == "" {
		return nil, nil
	}
	cleaned = strings.ReplaceAll(cleaned, ",", "")
	cleaned = strings.ReplaceAll(cleaned, "¥", "")
	cleaned = strings.ReplaceAll(cleaned, "￥", "")
	cleaned = strings.TrimSpace(cleaned)
	if cleaned == "" {
		return nil, nil
	}
	if strings.HasPrefix(cleaned, "-") {
		return nil, fmt.Errorf("金额不能为负数")
	}

	parts := strings.Split(cleaned, ".")
	if len(parts) > 2 {
		return nil, fmt.Errorf("无效金额")
	}
	yuanPart := parts[0]
	if yuanPart == "" {
		yuanPart = "0"
	}
	yuan, err := strconv.ParseInt(yuanPart, 10, 64)
	if err != nil || yuan < 0 {
		return nil, fmt.Errorf("无效金额")
	}

	var cent int64
	if len(parts) == 2 {
		frac := parts[1]
		if len(frac) == 0 {
			cent = 0
		} else if len(frac) == 1 {
			d, err := strconv.ParseInt(frac, 10, 64)
			if err != nil || d < 0 {
				return nil, fmt.Errorf("无效小数位")
			}
			cent = d * 10
		} else if len(frac) == 2 {
			d, err := strconv.ParseInt(frac, 10, 64)
			if err != nil || d < 0 {
				return nil, fmt.Errorf("无效小数位")
			}
			cent = d
		} else {
			return nil, fmt.Errorf("最多支持两位小数")
		}
	}

	total := yuan*100 + cent
	return &total, nil
}

// SanitizeCSVCell prevents spreadsheet formula execution (CSV injection) on export.
func SanitizeCSVCell(s string) string {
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

// FormatCentsToYuan formats integer cents to a 2-decimal Yuan string (nil => "").
func FormatCentsToYuan(c *int64) string {
	if c == nil {
		return ""
	}
	v := *c
	sign := ""
	if v < 0 {
		sign = "-"
		v = -v
	}
	return fmt.Sprintf("%s%d.%02d", sign, v/100, v%100)
}
