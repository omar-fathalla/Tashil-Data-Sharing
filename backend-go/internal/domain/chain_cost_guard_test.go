package domain

import (
	"bufio"
	"os"
	"path/filepath"
	"regexp"
	"strconv"
	"strings"
	"testing"
)

// Cost discounts come from the chain profile via ChainCostTerms only: no hard-coded 0.90 / 0.81 /
// (1 − 0.1) factor may come back anywhere in the backend's non-test code.
var hardCodedDiscountRe = regexp.MustCompile(`\* *0\.90?\b|\* *0\.81\b|\b1(\.0)? *- *0\.10?\b`)

func TestNoHardCodedChainDiscountFactors(t *testing.T) {
	var hits []string
	for _, root := range []string{".", "../service", "../handlers", "../../cmd"} {
		err := filepath.WalkDir(root, func(path string, d os.DirEntry, err error) error {
			if err != nil {
				return err
			}
			if d.IsDir() || !strings.HasSuffix(path, ".go") || strings.HasSuffix(path, "_test.go") || filepath.Base(path) == "chain_cost.go" {
				return nil
			}
			f, err := os.Open(path)
			if err != nil {
				return err
			}
			defer f.Close()
			sc := bufio.NewScanner(f)
			sc.Buffer(make([]byte, 1024*1024), 1024*1024)
			for n := 1; sc.Scan(); n++ {
				line := sc.Text()
				if i := strings.Index(line, "//"); i >= 0 {
					line = line[:i]
				}
				if hardCodedDiscountRe.MatchString(line) {
					hits = append(hits, path+":"+strconv.Itoa(n)+": "+strings.TrimSpace(sc.Text()))
				}
			}
			return sc.Err()
		})
		if err != nil {
			t.Fatal(err)
		}
	}
	if len(hits) > 0 {
		t.Fatalf("hard-coded discount factors (use ChainCostTerms):\n%s", strings.Join(hits, "\n"))
	}
}
