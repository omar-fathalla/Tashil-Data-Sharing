package domain

import "testing"

func TestIsQATestName(t *testing.T) {
	for name, want := range map[string]bool{
		"QA":              true,
		"QA Test Chain":   true,
		"qa_test":         true,
		"qa-test":         true,
		" QA عميل تجريبي": true,
		"QAعميل":          true,
		"Qatar Market":    false,
		"Qaha":            false,
		"منظف QA":         false,
		"fathalla":        false,
		"":                false,
	} {
		if got := IsQATestName(name); got != want {
			t.Errorf("IsQATestName(%q)=%v, want %v", name, got, want)
		}
	}
	if !HidesQATestData("tenant-adeco") || HidesQATestData("tenant-unilever") {
		t.Fatal("QA hiding is tenant-adeco only")
	}
}
