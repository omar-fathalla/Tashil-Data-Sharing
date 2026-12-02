package arabicqa

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"log"
	"net/http"
	"strings"
	"time"
)

const (
	// DefaultAnthropicModel is the Claude model used when OOS_CHAT_MODEL is not set.
	DefaultAnthropicModel = "claude-sonnet-5-5"
	defaultAnthropicBase  = "https://api.anthropic.com"
	anthropicAPIVersion   = "2023-06-01"

	// DefaultAnthropicMaxOutputTokens caps max_tokens on tool-planning Anthropic calls.
	DefaultAnthropicMaxOutputTokens = 1500
	// DefaultAnthropicFinalMaxOutputTokens caps max_tokens on calls that may carry the final report. The
	// structured Arabic report routinely needs more than 1500 tokens.
	DefaultAnthropicFinalMaxOutputTokens = 4096
	// DefaultMaxInputTokensPerQuestion stops extra tool rounds once a question has used this many input tokens.
	DefaultMaxInputTokensPerQuestion int64 = 100_000
	// DefaultMonthlyBudgetUSD is deliberately below the owner's $200/month credit to leave headroom for
	// in-flight questions, estimate error, and anything else billed to the same key.
	DefaultMonthlyBudgetUSD = 180.0
	// Default prices (USD per million tokens) for the cost estimate: Claude Sonnet 5.5 base input/output
	// rates from https://docs.anthropic.com/en/docs/about-claude/pricing (checked 2026-12-02). Override with
	// OOS_CHAT_PRICE_INPUT_USD_PER_MTOK / OOS_CHAT_PRICE_OUTPUT_USD_PER_MTOK when OOS_CHAT_MODEL is another
	// model. Prompt caching is not used, so cache read/write rates do not apply.
	DefaultInputUSDPerMTok  = 2.0
	DefaultOutputUSDPerMTok = 10.0

	anthropicSystemSuffix = "\n\nحافظ على إيجاز التقرير لأن طول الرد محدود: بحد أقصى ثلاث ملاحظات (findings) وتوصيتان (recommendations) وجدولان ورسمان بيانيان، وملخص من فقرة قصيرة. الجداول والرسوم تُبنى على الخادم من result_id، لذا لا تكرر الصفوف في النص؛ اذكر أهم ١٠ إلى ٢٠ صفًا فقط في الجداول (columns) ولا تتجاوز ستة أعمدة. عند استدعاء الأدوات استخدم limit بين 10 و20. أرجع كائن JSON واحدًا فقط بدون أي نص أو Markdown قبله أو بعده."
)

type anthropicHTTPStatusError struct {
	StatusCode int
	Model      string
	ErrType    string
	Message    string
}

func (e *anthropicHTTPStatusError) Error() string {
	return fmt.Sprintf("anthropic chat model %s returned HTTP %d type=%s msg=%s", e.Model, e.StatusCode, e.ErrType, e.Message)
}

func (e *anthropicHTTPStatusError) retriable() bool {
	return e.StatusCode == http.StatusTooManyRequests || e.StatusCode == 529 || e.StatusCode >= 500
}

type anthropicProvider struct {
	s   *Service
	cfg AnthropicConfig
}

func (p *anthropicProvider) Name() string         { return ProviderAnthropic }
func (p *anthropicProvider) Model() string        { return p.cfg.Model }
func (p *anthropicProvider) SystemSuffix() string { return anthropicSystemSuffix }

func (p *anthropicProvider) MaxInputTokensPerQuestion() int64 { return p.cfg.MaxInputTokensPerQuestion }

func (p *anthropicProvider) UserText(text string) (json.RawMessage, error) {
	return json.Marshal(map[string]interface{}{"role": "user", "content": text})
}

func (p *anthropicProvider) ToolResults(calls []GeminiFunctionCall, responses []map[string]interface{}) (json.RawMessage, error) {
	blocks := make([]map[string]interface{}, 0, len(calls))
	for i, fc := range calls {
		if strings.TrimSpace(fc.ID) == "" {
			return nil, fmt.Errorf("anthropic tool_use %q has no id", fc.Name)
		}
		payload, err := marshalNoHTMLEscape(responses[i])
		if err != nil {
			return nil, err
		}
		_, isErr := responses[i]["error"]
		block := map[string]interface{}{
			"type":        "tool_result",
			"tool_use_id": fc.ID,
			"content":     payload,
		}
		if isErr {
			block["is_error"] = true
		}
		blocks = append(blocks, block)
	}
	return json.Marshal(map[string]interface{}{"role": "user", "content": blocks})
}

func marshalNoHTMLEscape(v interface{}) (string, error) {
	var buf bytes.Buffer
	enc := json.NewEncoder(&buf)
	enc.SetEscapeHTML(false)
	if err := enc.Encode(v); err != nil {
		return "", err
	}
	return strings.TrimSpace(buf.String()), nil
}

// anthropicTools converts the fixed Gemini function declarations (the same 11 vetted tools) to Anthropic
// tool definitions with lowercase JSON-schema types.
func anthropicTools() []map[string]interface{} {
	decls := GeminiFunctionDeclarations()
	out := make([]map[string]interface{}, 0, len(decls))
	for _, d := range decls {
		out = append(out, map[string]interface{}{
			"name":         d["name"],
			"description":  d["description"],
			"input_schema": lowerSchemaTypes(d["parameters"]),
		})
	}
	return out
}

func lowerSchemaTypes(v interface{}) interface{} {
	switch t := v.(type) {
	case map[string]interface{}:
		out := make(map[string]interface{}, len(t))
		for k, val := range t {
			if k == "type" {
				if s, ok := val.(string); ok {
					out[k] = strings.ToLower(s)
					continue
				}
			}
			out[k] = lowerSchemaTypes(val)
		}
		return out
	default:
		return v
	}
}

func (p *anthropicProvider) Turn(ctx context.Context, req ChatTurnRequest) (*ChatTurnResponse, error) {
	model := strings.TrimSpace(req.Model)
	if model == "" {
		model = p.cfg.Model
	}
	resp, err := p.once(ctx, req, model)
	if err == nil {
		return resp, nil
	}
	var he *anthropicHTTPStatusError
	if !errors.As(err, &he) || !(he.retriable() || he.StatusCode == http.StatusNotFound) {
		return nil, err
	}
	if fb := p.cfg.FallbackModel; fb != "" && fb != model {
		if fbResp, fbErr := p.once(ctx, req, fb); fbErr == nil {
			return fbResp, nil
		}
		return nil, err
	}
	if he.retriable() {
		select {
		case <-time.After(750 * time.Millisecond):
		case <-ctx.Done():
			return nil, err
		}
		if retryResp, retryErr := p.once(ctx, req, model); retryErr == nil {
			return retryResp, nil
		}
	}
	return nil, err
}

type anthropicResponse struct {
	Content    json.RawMessage `json:"content"`
	StopReason string          `json:"stop_reason"`
	Usage      struct {
		InputTokens              int64 `json:"input_tokens"`
		OutputTokens             int64 `json:"output_tokens"`
		CacheCreationInputTokens int64 `json:"cache_creation_input_tokens"`
		CacheReadInputTokens     int64 `json:"cache_read_input_tokens"`
	} `json:"usage"`
}

type anthropicBlock struct {
	Type  string                 `json:"type"`
	Text  string                 `json:"text"`
	ID    string                 `json:"id"`
	Name  string                 `json:"name"`
	Input map[string]interface{} `json:"input"`
}

func (p *anthropicProvider) once(ctx context.Context, req ChatTurnRequest, model string) (*ChatTurnResponse, error) {
	started := time.Now()
	system := req.SystemInstruction
	maxTokens := p.cfg.MaxOutputTokens
	if req.FinalSynthesis {
		maxTokens = p.cfg.FinalMaxOutputTokens
	}
	wire := map[string]interface{}{
		"model":      model,
		"max_tokens": maxTokens,
		"messages":   req.Contents,
		// Tools are always declared: Anthropic rejects histories containing tool_use/tool_result blocks
		// without them. Turns that must not call tools use tool_choice none.
		"tools": anthropicTools(),
	}
	if strings.TrimSpace(system) != "" {
		wire["system"] = system
	}
	if len(req.FunctionDecls) == 0 {
		wire["tool_choice"] = map[string]string{"type": "none"}
	}
	body, err := json.Marshal(wire)
	if err != nil {
		return nil, err
	}
	httpReq, err := http.NewRequestWithContext(ctx, http.MethodPost, p.cfg.APIBase+"/v1/messages", bytes.NewReader(body))
	if err != nil {
		return nil, err
	}
	httpReq.Header.Set("Content-Type", "application/json")
	httpReq.Header.Set("x-api-key", p.cfg.APIKey)
	httpReq.Header.Set("anthropic-version", anthropicAPIVersion)

	httpResp, err := p.s.httpClient.Do(httpReq)
	if err != nil {
		safeErr := fmt.Errorf("anthropic oos-chat request failed: %s", redactKey(err.Error(), p.cfg.APIKey))
		logChatAICall(ProviderAnthropic, model, started, false, safeErr, 0, 0, "")
		return nil, safeErr
	}
	defer httpResp.Body.Close()

	if httpResp.StatusCode != http.StatusOK {
		raw, _ := io.ReadAll(io.LimitReader(httpResp.Body, 4096))
		var env struct {
			Error struct {
				Type    string `json:"type"`
				Message string `json:"message"`
			} `json:"error"`
		}
		_ = json.Unmarshal(raw, &env)
		stErr := &anthropicHTTPStatusError{
			StatusCode: httpResp.StatusCode,
			Model:      model,
			ErrType:    env.Error.Type,
			Message:    redactKey(env.Error.Message, p.cfg.APIKey),
		}
		logChatAICall(ProviderAnthropic, model, started, false, stErr, 0, 0, "")
		return nil, stErr
	}

	var ar anthropicResponse
	if err := json.NewDecoder(httpResp.Body).Decode(&ar); err != nil {
		logChatAICall(ProviderAnthropic, model, started, false, err, 0, 0, "")
		return nil, err
	}
	in := ar.Usage.InputTokens + ar.Usage.CacheCreationInputTokens + ar.Usage.CacheReadInputTokens
	out := ar.Usage.OutputTokens

	var blocks []anthropicBlock
	if err := json.Unmarshal(ar.Content, &blocks); err != nil {
		logChatAICall(ProviderAnthropic, model, started, false, err, in, out, ar.StopReason)
		return nil, err
	}
	resp := &ChatTurnResponse{ModelUsed: model, InputTokens: in, OutputTokens: out, StopReason: ar.StopReason}
	var texts []string
	for _, b := range blocks {
		switch b.Type {
		case "tool_use":
			if strings.TrimSpace(b.Name) == "" {
				continue
			}
			args := b.Input
			if args == nil {
				args = map[string]interface{}{}
			}
			resp.FunctionCalls = append(resp.FunctionCalls, GeminiFunctionCall{ID: b.ID, Name: b.Name, Args: args})
		case "text":
			if strings.TrimSpace(b.Text) != "" {
				texts = append(texts, b.Text)
			}
		}
	}
	resp.Text = strings.TrimSpace(strings.Join(texts, "\n"))

	// The call is billed whatever its content, so charge before validating it.
	if p.s != nil {
		resp.CostMicroUSD = p.s.chargeUsage(context.WithoutCancel(ctx), p.cfg, resp, p.s.nowUTC())
	}

	switch {
	case ar.StopReason == "max_tokens" && len(resp.FunctionCalls) > 0:
		err := fmt.Errorf("anthropic oos-chat reply truncated at max_tokens=%d while calling tools", maxTokens)
		logChatAICall(ProviderAnthropic, model, started, false, err, in, out, ar.StopReason)
		return nil, err
	case len(blocks) == 0 || (len(resp.FunctionCalls) == 0 && resp.Text == ""):
		err := fmt.Errorf("anthropic oos-chat returned no usable content (stop_reason=%s)", ar.StopReason)
		logChatAICall(ProviderAnthropic, model, started, false, err, in, out, ar.StopReason)
		return nil, err
	}

	raw, err := json.Marshal(map[string]interface{}{"role": "assistant", "content": json.RawMessage(ar.Content)})
	if err != nil {
		return nil, err
	}
	resp.RawContent = raw
	if ar.StopReason == "max_tokens" {
		// Partial text is kept: the caller salvages the complete part of a truncated report.
		log.Printf("[oos-chat-ai-truncated] provider=%s model=%s max_tokens=%d out=%d text_bytes=%d", ProviderAnthropic, model, maxTokens, out, len(resp.Text))
	}
	logChatAICall(ProviderAnthropic, model, started, true, nil, in, out, ar.StopReason)
	return resp, nil
}
