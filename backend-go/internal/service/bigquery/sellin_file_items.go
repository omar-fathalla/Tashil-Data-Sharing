package bigquery

import (
	"math"
	"sort"
	"strings"
)

// SellInUnknownItem is a Sell-In item without a Product Master match in one source file.
type SellInUnknownItem struct {
	ItemCode, Barcode, ItemName string
	Rows                        int
	Value                       float64
}

// SellInFileItems is one source file's counted Sell-In rows and its unknown items.
type SellInFileItems struct {
	File    string
	Rows    int
	Unknown []SellInUnknownItem
}

// SellInUnknownItemsByFile groups the tenant's counted Sell-In rows (already enriched against the
// live Product Master) by source file, with the same unknown-item key as the upload check
// (item code, else item group | barcode | name). Rows without a file name are grouped under "".
// planFiles lists files held in the Plan store, which this does not check. loaded is false when the
// tenant has no Sell-In rows in memory (e.g. still loading), so callers must not close anything.
func (c *Client) SellInUnknownItemsByFile(tenantID string) (files []SellInFileItems, planFiles []string, loaded bool) {
	c.mu.RLock()
	defer c.mu.RUnlock()
	norm := normalizeTenantKey(tenantID)
	recs := c.sellInRecords[norm]
	seenPlan := map[string]bool{}
	for _, r := range c.sellInPlanRecords[norm] {
		k := strings.ToLower(strings.TrimSpace(r.SourceFilename))
		if k != "" && !seenPlan[k] {
			seenPlan[k] = true
			planFiles = append(planFiles, strings.TrimSpace(r.SourceFilename))
		}
	}
	sort.Strings(planFiles)
	if len(recs) == 0 {
		return nil, planFiles, false
	}
	type fileAcc struct {
		name    string
		rows    int
		unknown map[string]*SellInUnknownItem
	}
	byFile := map[string]*fileAcc{}
	for i := range recs {
		r := &recs[i]
		name := strings.TrimSpace(r.SourceFilename)
		k := strings.ToLower(name)
		f := byFile[k]
		if f == nil {
			f = &fileAcc{name: name, unknown: map[string]*SellInUnknownItem{}}
			byFile[k] = f
		}
		f.rows++
		if r.PricingWaveStatus != "unmatched" {
			continue
		}
		code := r.ItemCode
		if code == "" {
			code = r.ItemGroup
		}
		ik := code + "|" + r.Barcode + "|" + r.ItemName
		u := f.unknown[ik]
		if u == nil {
			u = &SellInUnknownItem{ItemCode: code, Barcode: r.Barcode, ItemName: r.ItemName}
			f.unknown[ik] = u
		}
		u.Rows++
		u.Value += r.NetValueEGP
	}
	files = make([]SellInFileItems, 0, len(byFile))
	for _, f := range byFile {
		out := SellInFileItems{File: f.name, Rows: f.rows, Unknown: make([]SellInUnknownItem, 0, len(f.unknown))}
		for _, u := range f.unknown {
			u.Value = math.Round(u.Value*100) / 100
			out.Unknown = append(out.Unknown, *u)
		}
		sort.Slice(out.Unknown, func(i, j int) bool {
			if out.Unknown[i].Value != out.Unknown[j].Value {
				return out.Unknown[i].Value > out.Unknown[j].Value
			}
			return out.Unknown[i].ItemCode+out.Unknown[i].ItemName < out.Unknown[j].ItemCode+out.Unknown[j].ItemName
		})
		files = append(files, out)
	}
	sort.Slice(files, func(i, j int) bool { return files[i].File < files[j].File })
	return files, planFiles, true
}
