package main

import "testing"

func TestPlanPortalURLFixes(t *testing.T) {
	docs := []profileDoc{
		{ID: "adeco", Slug: "adeco", PortalURL: "http://localhost:3000/portal/adeco"},
		{ID: "unilever", Slug: "unilever", PortalURL: "https://www.data.sw-point.com/portal/unilever"},
		{ID: "pepsi", Slug: "", PortalURL: ""},
		{ID: "", Slug: "", PortalURL: "x"},
	}
	fixes := planPortalURLFixes(docs, "https://www.data.sw-point.com/")
	if len(fixes) != 2 {
		t.Fatalf("want 2 fixes, got %+v", fixes)
	}
	if fixes[0].ID != "adeco" || fixes[0].To != "https://www.data.sw-point.com/portal/adeco" {
		t.Errorf("adeco fix wrong: %+v", fixes[0])
	}
	if fixes[1].ID != "pepsi" || fixes[1].To != "https://www.data.sw-point.com/portal/pepsi" {
		t.Errorf("pepsi fix must fall back to the doc id: %+v", fixes[1])
	}
}
