package arabicqa

import (
	"strings"
	"testing"
)

// jobsInsertScopes are the OAuth scopes BigQuery v2 jobs.insert accepts, copied from the
// discovery document vendored with google.golang.org/api v0.304.0 (bigquery/v2/bigquery-api.json).
// bigquery.readonly is not among them, which is why every chat query failed with 403.
var jobsInsertScopes = map[string]bool{
	"https://www.googleapis.com/auth/bigquery":                true,
	"https://www.googleapis.com/auth/cloud-platform":          true,
	"https://www.googleapis.com/auth/devstorage.full_control": true,
	"https://www.googleapis.com/auth/devstorage.read_only":    true,
	"https://www.googleapis.com/auth/devstorage.read_write":   true,
}

func TestChatBigQueryScopeIsAcceptedByJobsInsert(t *testing.T) {
	if strings.HasSuffix(chatBigQueryScope, "bigquery.readonly") {
		t.Fatalf("chat BigQuery scope must not be bigquery.readonly (jobs.insert rejects it): %s", chatBigQueryScope)
	}
	if !jobsInsertScopes[chatBigQueryScope] {
		t.Fatalf("chat BigQuery scope %q is not accepted by jobs.insert", chatBigQueryScope)
	}

	cfg := chatImpersonationConfig("tashil-chat-ro@tashil-data-sharing.iam.gserviceaccount.com")
	if cfg.TargetPrincipal != "tashil-chat-ro@tashil-data-sharing.iam.gserviceaccount.com" {
		t.Fatalf("unexpected impersonation target: %q", cfg.TargetPrincipal)
	}
	if len(cfg.Scopes) == 0 {
		t.Fatal("impersonation config has no scopes")
	}
	for _, s := range cfg.Scopes {
		if !jobsInsertScopes[s] {
			t.Fatalf("impersonated token scope %q is not accepted by jobs.insert", s)
		}
	}
}
