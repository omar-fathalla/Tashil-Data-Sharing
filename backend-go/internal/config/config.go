package config

import (
	"os"
	"strconv"
	"strings"
)

// DefaultChatReadOnlyServiceAccount is the keyless read-only GCP service account provisioned in
// project tashil-data-sharing (564362209163) for BigQuery dataset tashil_analytics (europe-west1).
const DefaultChatReadOnlyServiceAccount = "tashil-chat-ro@tashil-data-sharing.iam.gserviceaccount.com"

// DefaultPublicBaseURL is the production web app origin used to build tenant portal links.
const DefaultPublicBaseURL = "https://www.data.sw-point.com"

// Config holds runtime configuration parameters for the Tashil Cloud Run service.
type Config struct {
	Port                    string
	ProjectID               string
	BigQueryDataset         string
	FirestoreDatabase       string
	GeminiAPIKey            string
	GeminiModel             string
	GeminiTier2Model        string
	ChatGeminiModel         string
	ChatGeminiFallbackModel string
	ChatDailyQuestionCap    int
	// OOS data-chat model provider ("anthropic" default, or "gemini") and Anthropic settings.
	ChatProvider                  string
	ChatModel                     string
	AnthropicAPIKey               string
	AnthropicFallbackModel        string
	ChatMaxOutputTokens           int
	ChatFinalMaxOutputTokens      int
	ChatMaxInputTokensPerQuestion int64
	ChatMonthlyBudgetUSD          float64
	ChatMonthlyCreditUSD          float64
	ChatInputUSDPerMTok           float64
	ChatOutputUSDPerMTok          float64
	ChatBQEnabled                 bool
	ChatBQProjectID               string
	ChatBQDataset                 string
	ChatBQLocation                string
	ChatServiceAccount            string
	ChatBQImpersonateSA           string
	ChatBQMaxBytesPerQuery        int64
	ChatBQQueryTimeoutSec         int
	JWTSecret                     string
	Environment                   string
	UseMockServices               bool
	// PublicBaseURL is the web app origin (no trailing slash) for portal links (PUBLIC_BASE_URL).
	PublicBaseURL string
	// CORSExtraOrigins are browser origins allowed on top of the production allow-list
	// (CORS_EXTRA_ORIGINS, comma-separated; e.g. a local Flutter dev server). Empty in production.
	CORSExtraOrigins []string
	// SMTP settings for transactional email (password reset). All optional: when SMTP_HOST or
	// MAIL_FROM is missing, mail is not sent and the request is only logged (without any link).
	SMTPHost string
	SMTPPort int
	SMTPUser string
	SMTPPass string
	MailFrom string
}

// Load reads configuration from environment variables with sensible production defaults.
func Load() *Config {
	port := getEnv("PORT", "8080")
	projectID := getEnv("PROJECT_ID", "tashil-data-sharing")
	dataset := getEnv("BIGQUERY_DATASET", "tashil_analytics")
	firestoreDB := getEnv("FIRESTORE_DATABASE", "(default)")
	// Secret Manager / Cloud Run secret mounts often append a trailing newline.
	// Go's net/http rejects header values with \n (x-goog-api-key), which made
	// Gemini calls fail before any network I/O and surfaced as empty /run batches.
	geminiKey := strings.TrimSpace(getEnv("GEMINI_API_KEY", ""))
	geminiModel := strings.TrimSpace(getEnv("GEMINI_MODEL", "gemini-pro-latest"))
	geminiTier2Model := strings.TrimSpace(getEnv("GEMINI_TIER2_MODEL", "gemini-pro-latest"))
	if geminiModel == "" {
		geminiModel = "gemini-pro-latest"
	}
	if geminiTier2Model == "" {
		geminiTier2Model = "gemini-pro-latest"
	}
	chatGeminiModel := strings.TrimSpace(getEnv("CHAT_GEMINI_MODEL", "gemini-3.8-flash"))
	if chatGeminiModel == "" {
		chatGeminiModel = "gemini-3.8-flash"
	}
	chatGeminiFallback := strings.TrimSpace(getEnv("CHAT_GEMINI_FALLBACK_MODEL", ""))
	chatDailyCap := getIntEnv("CHAT_DAILY_QUESTION_CAP", 50)
	chatProvider := strings.ToLower(strings.TrimSpace(getEnv("OOS_CHAT_PROVIDER", "anthropic")))
	if chatProvider != "anthropic" && chatProvider != "gemini" {
		chatProvider = "anthropic"
	}
	chatModel := strings.TrimSpace(getEnv("OOS_CHAT_MODEL", ""))
	if chatModel == "" && chatProvider == "anthropic" {
		chatModel = "claude-sonnet-5-5"
	}
	// Same trailing-newline hazard as GEMINI_API_KEY for Secret Manager mounts.
	anthropicKey := strings.TrimSpace(getEnv("ANTHROPIC_API_KEY", ""))
	chatBQProject := strings.TrimSpace(getEnv("CHAT_BQ_PROJECT_ID", projectID))
	chatBQDataset := strings.TrimSpace(getEnv("CHAT_BQ_DATASET", dataset))
	chatBQLocation := strings.TrimSpace(getEnv("CHAT_BQ_LOCATION", strings.TrimSpace(getEnv("BIGQUERY_LOCATION", "europe-west1"))))
	if chatBQLocation == "" {
		chatBQLocation = "europe-west1"
	}
	chatServiceAccount := strings.TrimSpace(getEnv("CHAT_SERVICE_ACCOUNT", DefaultChatReadOnlyServiceAccount))
	if chatServiceAccount == "" {
		chatServiceAccount = DefaultChatReadOnlyServiceAccount
	}
	chatBQImpersonateSA := strings.TrimSpace(getEnv("CHAT_BQ_IMPERSONATE_SA", ""))
	chatBQMaxBytes := getInt64Env("CHAT_BQ_MAX_BYTES_PER_QUERY", 512<<20) // 512 MiB default dry-run cap
	chatBQTimeoutSec := getIntEnv("CHAT_BQ_QUERY_TIMEOUT_SEC", 15)
	jwtSecret := getEnv("JWT_SECRET", "tashil-enterprise-secret-key-adeco-2026")
	env := getEnv("ENVIRONMENT", "development")

	// Default to mock services only in local development unless USE_MOCK_SERVICES is explicitly configured
	useMock := true
	if val, ok := os.LookupEnv("USE_MOCK_SERVICES"); ok {
		parsed, err := strconv.ParseBool(val)
		if err == nil {
			useMock = parsed
		}
	} else if env == "production" {
		useMock = false
	}

	chatBQEnabled := false
	if val, ok := os.LookupEnv("CHAT_BQ_ENABLED"); ok {
		if parsed, err := strconv.ParseBool(strings.TrimSpace(val)); err == nil {
			chatBQEnabled = parsed
		}
	} else if val, ok := os.LookupEnv("BIGQUERY_SINK_ENABLED"); ok && !useMock {
		if parsed, err := strconv.ParseBool(strings.TrimSpace(val)); err == nil {
			chatBQEnabled = parsed
		}
	}

	return &Config{
		Port:                          port,
		ProjectID:                     projectID,
		BigQueryDataset:               dataset,
		FirestoreDatabase:             firestoreDB,
		GeminiAPIKey:                  geminiKey,
		GeminiModel:                   geminiModel,
		GeminiTier2Model:              geminiTier2Model,
		ChatGeminiModel:               chatGeminiModel,
		ChatGeminiFallbackModel:       chatGeminiFallback,
		ChatDailyQuestionCap:          chatDailyCap,
		ChatProvider:                  chatProvider,
		ChatModel:                     chatModel,
		AnthropicAPIKey:               anthropicKey,
		AnthropicFallbackModel:        strings.TrimSpace(getEnv("OOS_CHAT_FALLBACK_MODEL", "")),
		ChatMaxOutputTokens:           getIntEnv("OOS_CHAT_MAX_OUTPUT_TOKENS", 1500),
		ChatFinalMaxOutputTokens:      getIntEnv("OOS_CHAT_FINAL_MAX_OUTPUT_TOKENS", 4096),
		ChatMaxInputTokensPerQuestion: getInt64Env("OOS_CHAT_MAX_INPUT_TOKENS_PER_QUESTION", 100_000),
		ChatMonthlyBudgetUSD:          getFloatEnv("OOS_CHAT_MONTHLY_BUDGET_USD", 180),
		ChatMonthlyCreditUSD:          getFloatEnv("OOS_CHAT_MONTHLY_CREDIT_USD", 200),
		ChatInputUSDPerMTok:           getFloatEnv("OOS_CHAT_PRICE_INPUT_USD_PER_MTOK", 2),
		ChatOutputUSDPerMTok:          getFloatEnv("OOS_CHAT_PRICE_OUTPUT_USD_PER_MTOK", 10),
		ChatBQEnabled:                 chatBQEnabled,
		ChatBQProjectID:               chatBQProject,
		ChatBQDataset:                 chatBQDataset,
		ChatBQLocation:                chatBQLocation,
		ChatServiceAccount:            chatServiceAccount,
		ChatBQImpersonateSA:           chatBQImpersonateSA,
		ChatBQMaxBytesPerQuery:        chatBQMaxBytes,
		ChatBQQueryTimeoutSec:         chatBQTimeoutSec,
		JWTSecret:                     jwtSecret,
		Environment:                   env,
		UseMockServices:               useMock,
		PublicBaseURL:                 PublicBaseURL(getEnv("PUBLIC_BASE_URL", "")),
		CORSExtraOrigins:              splitList(getEnv("CORS_EXTRA_ORIGINS", "")),
		SMTPHost:                      strings.TrimSpace(getEnv("SMTP_HOST", "")),
		SMTPPort:                      getIntEnv("SMTP_PORT", 587),
		SMTPUser:                      strings.TrimSpace(getEnv("SMTP_USER", "")),
		// Secret Manager mounts often append a trailing newline.
		SMTPPass: strings.TrimSpace(getEnv("SMTP_PASS", "")),
		MailFrom: strings.TrimSpace(getEnv("MAIL_FROM", "")),
	}
}

func splitList(raw string) []string {
	var out []string
	for _, part := range strings.Split(raw, ",") {
		if part = strings.TrimSpace(part); part != "" {
			out = append(out, part)
		}
	}
	return out
}

// PublicBaseURL normalizes PUBLIC_BASE_URL: trimmed, no trailing slash, DefaultPublicBaseURL when empty.
func PublicBaseURL(raw string) string {
	u := strings.TrimRight(strings.TrimSpace(raw), "/")
	if u == "" {
		return DefaultPublicBaseURL
	}
	return u
}

func getIntEnv(key string, defaultVal int) int {
	val, ok := os.LookupEnv(key)
	if !ok || strings.TrimSpace(val) == "" {
		return defaultVal
	}
	n, err := strconv.Atoi(strings.TrimSpace(val))
	if err != nil {
		return defaultVal
	}
	return n
}

func getInt64Env(key string, defaultVal int64) int64 {
	val, ok := os.LookupEnv(key)
	if !ok || strings.TrimSpace(val) == "" {
		return defaultVal
	}
	n, err := strconv.ParseInt(strings.TrimSpace(val), 10, 64)
	if err != nil || n <= 0 {
		return defaultVal
	}
	return n
}

func getEnv(key, defaultVal string) string {
	if val, ok := os.LookupEnv(key); ok && val != "" {
		return val
	}
	return defaultVal
}

func getFloatEnv(key string, defaultVal float64) float64 {
	val, ok := os.LookupEnv(key)
	if !ok || strings.TrimSpace(val) == "" {
		return defaultVal
	}
	n, err := strconv.ParseFloat(strings.TrimSpace(val), 64)
	if err != nil || n <= 0 {
		return defaultVal
	}
	return n
}
