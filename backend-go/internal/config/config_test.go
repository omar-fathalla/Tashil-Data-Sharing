package config

import (
	"strings"
	"testing"
)

func TestLoadTrimsGeminiSecretNewlines(t *testing.T) {
	t.Setenv("GEMINI_API_KEY", "AIzaSyTestKeyWithNewline\n")
	t.Setenv("GEMINI_MODEL", " gemini-3.8-flash\n")
	t.Setenv("GEMINI_TIER2_MODEL", "gemini-pro-latest\r\n")
	t.Setenv("USE_MOCK_SERVICES", "true")

	cfg := Load()
	if cfg.GeminiAPIKey != "AIzaSyTestKeyWithNewline" {
		t.Fatalf("GEMINI_API_KEY not trimmed: %q", cfg.GeminiAPIKey)
	}
	if strings.ContainsAny(cfg.GeminiAPIKey, "\r\n\t ") {
		t.Fatalf("GEMINI_API_KEY still has whitespace: %q", cfg.GeminiAPIKey)
	}
	if cfg.GeminiModel != "gemini-3.8-flash" {
		t.Fatalf("GEMINI_MODEL not trimmed: %q", cfg.GeminiModel)
	}
	if cfg.GeminiTier2Model != "gemini-pro-latest" {
		t.Fatalf("GEMINI_TIER2_MODEL not trimmed: %q", cfg.GeminiTier2Model)
	}
}

func TestLoadChatDefaultsAndOverrides(t *testing.T) {
	t.Setenv("USE_MOCK_SERVICES", "true")
	cfg := Load()
	if cfg.ChatGeminiModel != "gemini-3.8-flash" {
		t.Fatalf("want default ChatGeminiModel=gemini-3.8-flash, got %q", cfg.ChatGeminiModel)
	}
	if cfg.ChatServiceAccount != "tashil-chat-ro@tashil-data-sharing.iam.gserviceaccount.com" {
		t.Fatalf("want ChatServiceAccount=tashil-chat-ro@tashil-data-sharing.iam.gserviceaccount.com, got %q", cfg.ChatServiceAccount)
	}
	if cfg.ChatBQLocation != "europe-west1" {
		t.Fatalf("want ChatBQLocation=europe-west1, got %q", cfg.ChatBQLocation)
	}
	if cfg.ChatBQDataset != "tashil_analytics" {
		t.Fatalf("want ChatBQDataset=tashil_analytics, got %q", cfg.ChatBQDataset)
	}
	if cfg.ChatDailyQuestionCap != 50 {
		t.Fatalf("want ChatDailyQuestionCap=50, got %d", cfg.ChatDailyQuestionCap)
	}
	if cfg.ChatBQMaxBytesPerQuery != 512<<20 {
		t.Fatalf("want ChatBQMaxBytesPerQuery=536870912, got %d", cfg.ChatBQMaxBytesPerQuery)
	}
	if cfg.ChatBQQueryTimeoutSec != 15 {
		t.Fatalf("want ChatBQQueryTimeoutSec=15, got %d", cfg.ChatBQQueryTimeoutSec)
	}
	if cfg.ChatBQImpersonateSA != "" {
		t.Fatalf("want empty default ChatBQImpersonateSA before deploy-time switch, got %q", cfg.ChatBQImpersonateSA)
	}

	t.Setenv("CHAT_GEMINI_MODEL", " gemini-3.5-flash \n")
	t.Setenv("CHAT_GEMINI_FALLBACK_MODEL", " gemini-2.5-flash ")
	t.Setenv("CHAT_DAILY_QUESTION_CAP", "75")
	t.Setenv("CHAT_BQ_ENABLED", "true")
	t.Setenv("CHAT_BQ_IMPERSONATE_SA", "tashil-chat-ro@tashil-data-sharing.iam.gserviceaccount.com\n")
	cfg2 := Load()
	if cfg2.ChatGeminiModel != "gemini-3.5-flash" || cfg2.ChatGeminiFallbackModel != "gemini-2.5-flash" {
		t.Fatalf("unexpected model overrides: %+v", cfg2)
	}
	if cfg2.ChatDailyQuestionCap != 75 || !cfg2.ChatBQEnabled {
		t.Fatalf("unexpected cap/enabled overrides: %+v", cfg2)
	}
	if cfg2.ChatBQImpersonateSA != "tashil-chat-ro@tashil-data-sharing.iam.gserviceaccount.com" {
		t.Fatalf("unexpected impersonate SA: %q", cfg2.ChatBQImpersonateSA)
	}
}

func TestLoadOOSChatProviderDefaultsAndOverrides(t *testing.T) {
	t.Setenv("USE_MOCK_SERVICES", "true")
	cfg := Load()
	if cfg.ChatProvider != "anthropic" || cfg.ChatModel != "claude-sonnet-5-5" {
		t.Fatalf("defaults: provider=%q model=%q", cfg.ChatProvider, cfg.ChatModel)
	}
	if cfg.ChatMaxOutputTokens != 1500 || cfg.ChatMonthlyBudgetUSD != 180 || cfg.ChatMaxInputTokensPerQuestion != 100_000 {
		t.Fatalf("cap defaults: out=%d budget=%v in=%d", cfg.ChatMaxOutputTokens, cfg.ChatMonthlyBudgetUSD, cfg.ChatMaxInputTokensPerQuestion)
	}
	if cfg.ChatDailyQuestionCap != 50 {
		t.Fatalf("daily cap = %d, want 50", cfg.ChatDailyQuestionCap)
	}

	t.Setenv("OOS_CHAT_PROVIDER", " Gemini ")
	t.Setenv("OOS_CHAT_MODEL", "")
	t.Setenv("ANTHROPIC_API_KEY", "sk-ant-secret\n")
	cfg = Load()
	if cfg.ChatProvider != "gemini" || cfg.ChatModel != "" {
		t.Fatalf("gemini selection: provider=%q model=%q", cfg.ChatProvider, cfg.ChatModel)
	}
	if cfg.AnthropicAPIKey != "sk-ant-secret" {
		t.Fatalf("ANTHROPIC_API_KEY not trimmed: %q", cfg.AnthropicAPIKey)
	}

	t.Setenv("OOS_CHAT_PROVIDER", "anthropic")
	t.Setenv("OOS_CHAT_MODEL", "claude-opus-5-5")
	t.Setenv("OOS_CHAT_MAX_OUTPUT_TOKENS", "900")
	t.Setenv("OOS_CHAT_MONTHLY_BUDGET_USD", "150.5")
	t.Setenv("OOS_CHAT_PRICE_OUTPUT_USD_PER_MTOK", "bogus")
	cfg = Load()
	if cfg.ChatModel != "claude-opus-5-5" || cfg.ChatMaxOutputTokens != 900 || cfg.ChatMonthlyBudgetUSD != 150.5 || cfg.ChatOutputUSDPerMTok != 10 {
		t.Fatalf("overrides: %+v", cfg)
	}

	t.Setenv("OOS_CHAT_PROVIDER", "openai")
	if got := Load().ChatProvider; got != "anthropic" {
		t.Fatalf("unknown provider must default to anthropic, got %q", got)
	}
}

func TestLoadSMTPSettings(t *testing.T) {
	t.Setenv("SMTP_HOST", " smtp.example.test ")
	t.Setenv("SMTP_PORT", "465")
	t.Setenv("SMTP_USER", "mailer")
	t.Setenv("SMTP_PASS", "s3cret\n")
	t.Setenv("MAIL_FROM", "Tashil <no-reply@example.test>")
	c := Load()
	if c.SMTPHost != "smtp.example.test" || c.SMTPPort != 465 || c.SMTPUser != "mailer" ||
		c.SMTPPass != "s3cret" || c.MailFrom != "Tashil <no-reply@example.test>" {
		t.Fatalf("unexpected SMTP config: %+v", c)
	}
}

func TestLoadSMTPDefaultsAreEmpty(t *testing.T) {
	for _, k := range []string{"SMTP_HOST", "SMTP_PORT", "SMTP_USER", "SMTP_PASS", "MAIL_FROM"} {
		t.Setenv(k, "")
	}
	c := Load()
	if c.SMTPHost != "" || c.MailFrom != "" || c.SMTPPort != 587 {
		t.Fatalf("unexpected defaults: %+v", c)
	}
}
