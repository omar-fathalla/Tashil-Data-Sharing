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
