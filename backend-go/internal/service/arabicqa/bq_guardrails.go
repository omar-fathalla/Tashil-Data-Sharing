package arabicqa

import (
	"context"
	"errors"
	"fmt"
	"log"
	"regexp"
	"strings"
	"time"
	"unicode"
	"unicode/utf8"

	"cloud.google.com/go/bigquery"
	"google.golang.org/api/impersonate"
	"google.golang.org/api/iterator"
	"google.golang.org/api/option"

	"github.com/tashil/data-sharing/backend/internal/service/bqsink"
	"github.com/tashil/data-sharing/backend/internal/service/gemini/guardrails"
)

const (
	// chatBigQueryScope is the OAuth2 scope for chat BigQuery tokens. Every tool query (and its dry-run)
	// is a jobs.insert call, which rejects bigquery.readonly with 403 insufficient scopes. Read-only access
	// is enforced by the tashil-chat-ro IAM roles (dataset READER + jobUser), ValidateReadOnlyParameterizedSQL,
	// and the fixed vetted tool catalog — not by the token scope.
	chatBigQueryScope = bigquery.Scope
	// DefaultMaxBytesPerQuery caps BigQuery dry-run estimated scan size (512 MiB).
	DefaultMaxBytesPerQuery int64 = 512 << 20
	// DefaultQueryTimeout bounds each individual BigQuery tool query.
	DefaultQueryTimeout = 15 * time.Second
	// MaxToolLimit is the hard upper bound on rows returned by any single tool query.
	MaxToolLimit = 50
	// DefaultToolLimit is the default row count when a caller omits limit.
	DefaultToolLimit = 20
	// MaxSanitizedCellRunes bounds string cells passed from BigQuery into Gemini tool responses.
	MaxSanitizedCellRunes = 120
)

var (
	// ErrDryRunBytesCapExceeded is returned when a query's BigQuery dry-run exceeds the configured byte cap.
	ErrDryRunBytesCapExceeded = errors.New("query exceeds BigQuery dry-run bytes cap")
	// ErrDisallowedTable is returned if a query references any table outside AllowlistedTables.
	ErrDisallowedTable = errors.New("query references table outside allowlist")
	// ErrUnsafeSQL is returned if a SQL template violates read-only parameterized invariants.
	ErrUnsafeSQL = errors.New("unsafe or non-read-only SQL rejected")
	// ErrBigQueryExecution wraps failures returned by BigQuery itself (auth, scope, quota, network, timeout)
	// as opposed to argument or guardrail rejections.
	ErrBigQueryExecution = errors.New("bigquery execution failed")
)

// AllowlistedTables is the complete set of BigQuery tables in tashil_analytics that chat tools may read.
var AllowlistedTables = map[string]bool{
	bqsink.TableSellOut:               true, // sell_out_facts
	bqsink.TableSellIn:                true, // sell_in_records
	bqsink.TableProductMaster:         true, // product_master_items
	bqsink.TableAggChainProfitMonthly: true, // agg_chain_profit_monthly
	bqsink.TableAggSkuCostMargin:      true, // agg_sku_cost_margin
	bqsink.TableAggSellThrough:        true, // agg_sell_through
	bqsink.TableIngestionLog:          true, // ingestion_log
}

var (
	bqIdentRE       = regexp.MustCompile(`^[A-Za-z0-9_\-]+$`)
	backtickRefRE   = regexp.MustCompile("`([^`]+)`")
	forbiddenSQLRE  = regexp.MustCompile(`(?i)\b(INSERT|UPDATE|DELETE|DROP|ALTER|CREATE|TRUNCATE|MERGE|GRANT|REVOKE|CALL|EXECUTE|EXPORT|LOAD|BEGIN|COMMIT|ROLLBACK)\b`)
	promptInjectRE  = regexp.MustCompile(`(?i)(ignore\s+(all\s+)?(previous|prior|above)\s+instructions?|disregard\s+instructions?|system\s*:|developer\s*:|assistant\s*:|تجاهل\s+(كل\s+)?التعليمات)`)
	nationalIDRE    = regexp.MustCompile(`\b[23]\d{13}\b`)
	bearerTokenRE   = regexp.MustCompile(`(?i)bearer\s+[A-Za-z0-9\-._~+/]+=*`)
)

// ValidateBQIdentifier ensures project, dataset, and table names contain no SQL meta-characters.
func ValidateBQIdentifier(name string) error {
	if !bqIdentRE.MatchString(name) {
		return fmt.Errorf("%w: invalid identifier %q", ErrUnsafeSQL, name)
	}
	return nil
}

// QualifiedTableRef returns a back-quoted `project.dataset.table` after checking AllowlistedTables.
func QualifiedTableRef(projectID, dataset, table string) (string, error) {
	if err := ValidateBQIdentifier(projectID); err != nil {
		return "", err
	}
	if err := ValidateBQIdentifier(dataset); err != nil {
		return "", err
	}
	if !AllowlistedTables[table] {
		return "", fmt.Errorf("%w: %s", ErrDisallowedTable, table)
	}
	return fmt.Sprintf("`%s.%s.%s`", projectID, dataset, table), nil
}

// ValidateReadOnlyParameterizedSQL enforces that a built SQL query is strictly a single
// read-only SELECT/WITH statement scoped to @tenant_id with a parameterized LIMIT and only allowlisted tables.
func ValidateReadOnlyParameterizedSQL(sql, projectID, dataset string, params []bigquery.QueryParameter) error {
	trimmed := strings.TrimSpace(sql)
	if trimmed == "" {
		return fmt.Errorf("%w: empty query", ErrUnsafeSQL)
	}
	if strings.Contains(trimmed, ";") || strings.Contains(trimmed, "--") || strings.Contains(trimmed, "/*") {
		return fmt.Errorf("%w: multi-statement or SQL comment tokens are forbidden", ErrUnsafeSQL)
	}
	upper := strings.ToUpper(trimmed)
	if !strings.HasPrefix(upper, "SELECT ") && !strings.HasPrefix(upper, "WITH ") {
		return fmt.Errorf("%w: query must start with SELECT or WITH", ErrUnsafeSQL)
	}
	if m := forbiddenSQLRE.FindString(trimmed); m != "" {
		return fmt.Errorf("%w: forbidden keyword %q", ErrUnsafeSQL, m)
	}
	if !strings.Contains(trimmed, "@tenant_id") {
		return fmt.Errorf("%w: query must bind @tenant_id", ErrUnsafeSQL)
	}
	if !strings.Contains(upper, "LIMIT @LIMIT") {
		return fmt.Errorf("%w: query must enforce LIMIT @limit", ErrUnsafeSQL)
	}

	hasTenant := false
	hasLimit := false
	for _, p := range params {
		switch p.Name {
		case "tenant_id":
			s, ok := p.Value.(string)
			if ok && strings.TrimSpace(s) != "" && s != "all" && s != "*" {
				hasTenant = true
			}
		case "limit":
			switch v := p.Value.(type) {
			case int:
				hasLimit = v >= 1 && v <= MaxToolLimit
			case int64:
				hasLimit = v >= 1 && v <= int64(MaxToolLimit)
			}
		}
	}
	if !hasTenant {
		return fmt.Errorf("%w: missing or wildcard @tenant_id parameter", ErrUnsafeSQL)
	}
	if !hasLimit {
		return fmt.Errorf("%w: missing or out-of-bounds @limit parameter", ErrUnsafeSQL)
	}

	prefix := projectID + "." + dataset + "."
	matches := backtickRefRE.FindAllStringSubmatch(trimmed, -1)
	if len(matches) == 0 {
		return fmt.Errorf("%w: query must reference at least one allowlisted table", ErrUnsafeSQL)
	}
	referencedTables := 0
	for _, m := range matches {
		ref := m[1]
		if !strings.Contains(ref, ".") {
			// Column identifier in backticks (if any) must still be safe.
			if err := ValidateBQIdentifier(ref); err != nil {
				return err
			}
			continue
		}
		if !strings.HasPrefix(ref, prefix) {
			return fmt.Errorf("%w: table %q outside %s.%s", ErrDisallowedTable, ref, projectID, dataset)
		}
		tbl := strings.TrimPrefix(ref, prefix)
		if !AllowlistedTables[tbl] {
			return fmt.Errorf("%w: table %q is not allowlisted", ErrDisallowedTable, tbl)
		}
		referencedTables++
	}
	if referencedTables == 0 {
		return fmt.Errorf("%w: no allowlisted project.dataset.table found", ErrDisallowedTable)
	}
	return nil
}

// ClampLimit bounds a requested row limit to [1, maxAllowed] (capped at MaxToolLimit).
func ClampLimit(requested, defaultVal, maxAllowed int) int {
	if maxAllowed <= 0 || maxAllowed > MaxToolLimit {
		maxAllowed = MaxToolLimit
	}
	if defaultVal <= 0 || defaultVal > maxAllowed {
		defaultVal = DefaultToolLimit
	}
	if requested <= 0 {
		return defaultVal
	}
	if requested > maxAllowed {
		return maxAllowed
	}
	return requested
}

// SanitizeDataString neutralizes prompt-injection payloads, control chars, tags, and PII in warehouse cell strings.
func SanitizeDataString(s string) string {
	if s == "" {
		return ""
	}
	s = guardrails.RedactString(s)
	s = nationalIDRE.ReplaceAllString(s, "[redacted-id]")
	s = bearerTokenRE.ReplaceAllString(s, "[redacted-token]")
	s = promptInjectRE.ReplaceAllString(s, "[filtered]")

	var b strings.Builder
	b.Grow(len(s))
	for _, r := range s {
		switch {
		case r == '`' || r == '<' || r == '>' || r == '{' || r == '}':
			b.WriteRune(' ')
		case unicode.IsControl(r):
			b.WriteRune(' ')
		default:
			b.WriteRune(r)
		}
	}
	cleaned := strings.Join(strings.Fields(b.String()), " ")
	if utf8.RuneCountInString(cleaned) > MaxSanitizedCellRunes {
		runes := []rune(cleaned)
		cleaned = string(runes[:MaxSanitizedCellRunes])
	}
	return NormalizeWesternDigits(cleaned)
}

// RedactQuestionPII strips emails, phone numbers, national IDs, and tokens from logged questions.
func RedactQuestionPII(q string) string {
	q = strings.TrimSpace(q)
	if q == "" {
		return ""
	}
	q = guardrails.RedactString(q)
	q = nationalIDRE.ReplaceAllString(q, "[redacted-id]")
	q = bearerTokenRE.ReplaceAllString(q, "[redacted-token]")
	q = strings.Join(strings.Fields(q), " ")
	if utf8.RuneCountInString(q) > 500 {
		r := []rune(q)
		q = string(r[:500])
	}
	return q
}

// BQJobMeta captures BigQuery execution telemetry for ReportSource.
type BQJobMeta struct {
	BytesProcessed int64
	CacheHit       bool
	DurationMs     int64
}

// BQQueryClient abstracts read-only BigQuery dry-run + parameterized execution (testable without GCP credentials).
type BQQueryClient interface {
	DryRun(ctx context.Context, sql string, params []bigquery.QueryParameter) (int64, error)
	Query(ctx context.Context, sql string, params []bigquery.QueryParameter, maxBytes int64) ([]map[string]interface{}, BQJobMeta, error)
	Close() error
}

// ChatBQConfig configures the isolated read-only BigQuery client for chat tools.
type ChatBQConfig struct {
	ProjectID          string
	Dataset            string
	Location           string
	ImpersonateSA      string // e.g. tashil-chat-ro@tashil-data-sharing.iam.gserviceaccount.com (keyless)
	MaxBytesPerQuery   int64
	QueryTimeout       time.Duration
}

type cloudBQQueryClient struct {
	client   *bigquery.Client
	location string
}

// chatImpersonationConfig builds the keyless impersonation config for the read-only chat service account.
func chatImpersonationConfig(targetSA string) impersonate.CredentialsConfig {
	return impersonate.CredentialsConfig{
		TargetPrincipal: targetSA,
		Scopes:          []string{chatBigQueryScope},
	}
}

// NewCloudBQQueryClient creates a dedicated read-only BigQuery client (europe-west1).
// When cfg.ImpersonateSA is set, it uses keyless IAM Credentials API impersonation (no service account keys).
func NewCloudBQQueryClient(ctx context.Context, cfg ChatBQConfig) (BQQueryClient, error) {
	projectID := strings.TrimSpace(cfg.ProjectID)
	if projectID == "" {
		return nil, errors.New("chat bigquery project_id is required")
	}
	loc := strings.TrimSpace(cfg.Location)
	if loc == "" {
		loc = DefaultChatBQLocation
	}

	var opts []option.ClientOption
	impersonateSA := strings.TrimSpace(cfg.ImpersonateSA)
	if impersonateSA != "" {
		ts, err := impersonate.CredentialsTokenSource(ctx, chatImpersonationConfig(impersonateSA))
		if err != nil {
			return nil, fmt.Errorf("chat bigquery impersonate %s: %w", impersonateSA, err)
		}
		opts = append(opts, option.WithTokenSource(ts))
	} else {
		opts = append(opts, option.WithScopes(chatBigQueryScope))
	}

	client, err := bigquery.NewClient(ctx, projectID, opts...)
	if err != nil {
		return nil, fmt.Errorf("create chat bigquery client: %w", err)
	}
	client.Location = loc
	log.Printf("[oos-chat-bq] initialized read-only BigQuery client project=%s dataset=%s location=%s impersonate_sa=%q scope=%s",
		projectID, cfg.Dataset, loc, impersonateSA, chatBigQueryScope)
	return &cloudBQQueryClient{client: client, location: loc}, nil
}

func (c *cloudBQQueryClient) Close() error {
	if c == nil || c.client == nil {
		return nil
	}
	return c.client.Close()
}

func (c *cloudBQQueryClient) DryRun(ctx context.Context, sql string, params []bigquery.QueryParameter) (int64, error) {
	q := c.client.Query(sql)
	q.Parameters = params
	q.Location = c.location
	q.DryRun = true
	job, err := q.Run(ctx)
	if err != nil {
		return 0, err
	}
	st := job.LastStatus()
	if st == nil || st.Statistics == nil {
		return 0, nil
	}
	return st.Statistics.TotalBytesProcessed, nil
}

func (c *cloudBQQueryClient) Query(ctx context.Context, sql string, params []bigquery.QueryParameter, maxBytes int64) ([]map[string]interface{}, BQJobMeta, error) {
	started := time.Now()
	q := c.client.Query(sql)
	q.Parameters = params
	q.Location = c.location
	if maxBytes > 0 {
		q.MaxBytesBilled = maxBytes
	}
	job, err := q.Run(ctx)
	if err != nil {
		return nil, BQJobMeta{}, err
	}
	it, err := job.Read(ctx)
	if err != nil {
		return nil, BQJobMeta{}, err
	}
	var rows []map[string]interface{}
	for {
		var raw map[string]bigquery.Value
		err := it.Next(&raw)
		if err == iterator.Done {
			break
		}
		if err != nil {
			return nil, BQJobMeta{}, err
		}
		rows = append(rows, normalizeBQRow(raw))
	}
	meta := BQJobMeta{DurationMs: time.Since(started).Milliseconds()}
	if st, err := job.Status(ctx); err == nil && st != nil && st.Statistics != nil {
		meta.BytesProcessed = st.Statistics.TotalBytesProcessed
		if qs, ok := st.Statistics.Details.(*bigquery.QueryStatistics); ok {
			meta.CacheHit = qs.CacheHit
		}
	}
	return rows, meta, nil
}

func normalizeBQRow(raw map[string]bigquery.Value) map[string]interface{} {
	out := make(map[string]interface{}, len(raw))
	for k, v := range raw {
		switch tv := v.(type) {
		case nil:
			out[k] = nil
		case time.Time:
			if tv.IsZero() {
				out[k] = ""
			} else {
				out[k] = tv.UTC().Format(time.RFC3339)
			}
		case string:
			out[k] = SanitizeDataString(tv)
		case int64:
			out[k] = float64(tv)
		case int:
			out[k] = float64(tv)
		case float64:
			out[k] = tv
		case float32:
			out[k] = float64(tv)
		case bool:
			out[k] = tv
		default:
			out[k] = SanitizeDataString(fmt.Sprint(tv))
		}
	}
	return out
}
