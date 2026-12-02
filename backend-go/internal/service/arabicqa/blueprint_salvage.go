package arabicqa

import (
	"fmt"
	"strings"
)

// isMaxTokensStop reports whether a provider stop reason means the reply was cut off at the output cap
// (Anthropic "max_tokens", Gemini "MAX_TOKENS").
func isMaxTokensStop(stop string) bool {
	return strings.EqualFold(strings.TrimSpace(stop), "max_tokens")
}

// parseModelBlueprintMaybeTruncated parses the model's JSON report. When the reply was cut off at the
// output cap and does not parse, it salvages the complete prefix of the JSON object instead of
// discarding the whole answer.
func parseModelBlueprintMaybeTruncated(raw, stopReason string) (ModelReportBlueprint, bool, error) {
	bp, err := parseModelBlueprint(raw)
	if err == nil {
		return bp, false, nil
	}
	if !isMaxTokensStop(stopReason) {
		return ModelReportBlueprint{}, false, err
	}
	repaired, ok := salvageTruncatedJSONObject(stripMarkdownJSONFence(raw))
	if !ok {
		return ModelReportBlueprint{}, false, fmt.Errorf("%w (truncated reply could not be salvaged)", err)
	}
	salvaged, sErr := parseModelBlueprint(repaired)
	if sErr != nil {
		return ModelReportBlueprint{}, false, fmt.Errorf("%w (salvage failed: %v)", err, sErr)
	}
	return salvaged, true, nil
}

// salvageTruncatedJSONObject cuts a truncated JSON object back to its last completed nested value
// (an object or array element that was fully closed) and appends the closers still open at that point.
// Anything after that point - including the half-written value the cap interrupted - is dropped.
func salvageTruncatedJSONObject(s string) (string, bool) {
	start := strings.Index(s, "{")
	if start < 0 {
		return "", false
	}
	s = s[start:]

	var (
		stack    []byte
		inString bool
		escaped  bool
		cut      = -1
		cutStack []byte
	)
	for i := 0; i < len(s); i++ {
		c := s[i]
		if inString {
			switch {
			case escaped:
				escaped = false
			case c == '\\':
				escaped = true
			case c == '"':
				inString = false
			}
			continue
		}
		switch c {
		case '"':
			inString = true
		case '{':
			stack = append(stack, '}')
		case '[':
			stack = append(stack, ']')
		case '}', ']':
			if len(stack) == 0 || stack[len(stack)-1] != c {
				return "", false
			}
			stack = stack[:len(stack)-1]
			if len(stack) == 0 {
				return s[:i+1], true // the object was complete after all
			}
			cut = i + 1
			cutStack = append(cutStack[:0], stack...)
		}
	}
	if cut < 0 {
		return "", false
	}
	var b strings.Builder
	b.WriteString(s[:cut])
	for i := len(cutStack) - 1; i >= 0; i-- {
		b.WriteByte(cutStack[i])
	}
	return b.String(), true
}
