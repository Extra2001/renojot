package items

import "fmt"

// DimensionInput holds the three sets of millimeter dimensions (nil = 未知).
type DimensionInput struct {
	BodyWidthMm          *int64 `json:"bodyWidthMm"`
	BodyDepthMm          *int64 `json:"bodyDepthMm"`
	BodyHeightMm         *int64 `json:"bodyHeightMm"`
	MinClearanceWidthMm  *int64 `json:"minClearanceWidthMm"`
	MinClearanceDepthMm  *int64 `json:"minClearanceDepthMm"`
	MinClearanceHeightMm *int64 `json:"minClearanceHeightMm"`
	CabinetNetWidthMm    *int64 `json:"cabinetNetWidthMm"`
	CabinetNetDepthMm    *int64 `json:"cabinetNetDepthMm"`
	CabinetNetHeightMm   *int64 `json:"cabinetNetHeightMm"`
}

// AxisCheckResult describes clearance check on a single dimension axis (width / depth / height).
type AxisCheckResult struct {
	Axis         string `json:"axis"`         // width, depth, height
	Label        string `json:"label"`        // 宽, 深, 高
	Status       string `json:"status"`       // ok, insufficient, pending
	RequiredMm   *int64 `json:"requiredMm"`   // 厂家最小预留优先，否则机身尺寸
	CabinetNetMm *int64 `json:"cabinetNetMm"` // 柜内净尺寸
	DiffMm       *int64 `json:"diffMm"`       // cabinetNet - required (负数表示不足)
	Message      string `json:"message"`
}

// DimensionCheckResult summarizes millimeter clearance verification across all three axes.
type DimensionCheckResult struct {
	Status  string            `json:"status"` // ok, insufficient, pending
	Summary string            `json:"summary"`
	Axes    []AxisCheckResult `json:"axes"`
}

// EvaluateDimensions verifies millimeter clearances:
// - If cabinet net size OR required size (minClearance preferred, else body) is missing -> "待核对"
// - If cabinet net size < required size -> explicitly reports which axis is short by how many mm
// - Otherwise -> "净空满足"
func EvaluateDimensions(d DimensionInput) DimensionCheckResult {
	axes := []AxisCheckResult{
		checkAxis("width", "宽", d.BodyWidthMm, d.MinClearanceWidthMm, d.CabinetNetWidthMm),
		checkAxis("depth", "深", d.BodyDepthMm, d.MinClearanceDepthMm, d.CabinetNetDepthMm),
		checkAxis("height", "高", d.BodyHeightMm, d.MinClearanceHeightMm, d.CabinetNetHeightMm),
	}

	var shortages []string
	hasPending := false
	for _, a := range axes {
		switch a.Status {
		case "insufficient":
			shortages = append(shortages, a.Message)
		case "pending":
			hasPending = true
		}
	}

	if len(shortages) > 0 {
		msg := shortages[0]
		for i := 1; i < len(shortages); i++ {
			msg += "，" + shortages[i]
		}
		if hasPending {
			msg += "（另有维度待核对）"
		}
		return DimensionCheckResult{
			Status:  "insufficient",
			Summary: "净空不足：" + msg,
			Axes:    axes,
		}
	}
	if hasPending {
		return DimensionCheckResult{
			Status:  "pending",
			Summary: "尺寸数据不全，待核对",
			Axes:    axes,
		}
	}
	return DimensionCheckResult{
		Status:  "ok",
		Summary: "三向净空均满足安装要求",
		Axes:    axes,
	}
}

func checkAxis(axis, label string, body, minClearance, cabinetNet *int64) AxisCheckResult {
	// 若有厂家最小预留，则按最小预留（且不小于机身）；否则用机身尺寸
	var required *int64
	if minClearance != nil && body != nil {
		req := *minClearance
		if *body > req {
			req = *body
		}
		required = &req
	} else if minClearance != nil {
		v := *minClearance
		required = &v
	} else if body != nil {
		v := *body
		required = &v
	}

	if required == nil || cabinetNet == nil {
		return AxisCheckResult{
			Axis:         axis,
			Label:        label,
			Status:       "pending",
			RequiredMm:   required,
			CabinetNetMm: cabinetNet,
			Message:      fmt.Sprintf("%s待核对", label),
		}
	}

	diff := *cabinetNet - *required
	if diff < 0 {
		shortage := -diff
		return AxisCheckResult{
			Axis:         axis,
			Label:        label,
			Status:       "insufficient",
			RequiredMm:   required,
			CabinetNetMm: cabinetNet,
			DiffMm:       &diff,
			Message:      fmt.Sprintf("%s差 %d mm", label, shortage),
		}
	}

	return AxisCheckResult{
		Axis:         axis,
		Label:        label,
		Status:       "ok",
		RequiredMm:   required,
		CabinetNetMm: cabinetNet,
		DiffMm:       &diff,
		Message:      fmt.Sprintf("%s余量 %d mm", label, diff),
	}
}
