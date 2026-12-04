package security

import (
	"strings"
	"testing"
)

func TestPasswordHashingAndVerification(t *testing.T) {
	rawPassword := "test-only-hash-input"

	hash, err := HashPassword(rawPassword)
	if err != nil {
		t.Fatalf("expected no error hashing password, got %v", err)
	}

	if hash == rawPassword {
		t.Fatalf("expected hash to differ from raw password")
	}

	if !CheckPassword(rawPassword, hash) {
		t.Fatalf("expected CheckPassword to return true for matching password")
	}

	if CheckPassword("WrongPassword123!", hash) {
		t.Fatalf("expected CheckPassword to return false for incorrect password")
	}

	// Empty password should error
	_, err = HashPassword("")
	if err == nil {
		t.Fatalf("expected error when hashing empty password")
	}
}

func TestGenerateTemporaryPassword(t *testing.T) {
	pass1 := GenerateTemporaryPassword(14)
	if len(pass1) != 14 {
		t.Fatalf("expected password length 14, got %d", len(pass1))
	}

	pass2 := GenerateTemporaryPassword(14)
	if pass1 == pass2 {
		t.Fatalf("expected unique passwords across invocations")
	}
}

func TestGenerateResetToken(t *testing.T) {
	token1, err := GenerateResetToken()
	if err != nil {
		t.Fatalf("GenerateResetToken: %v", err)
	}
	token2, err := GenerateResetToken()
	if err != nil {
		t.Fatalf("GenerateResetToken: %v", err)
	}

	// 32 random bytes, base64url without padding = 43 chars (256 bits of entropy).
	if len(token1) != 43 {
		t.Fatalf("expected 43 char url-safe token, got %d (%q)", len(token1), token1)
	}
	if strings.ContainsAny(token1, "+/= ") {
		t.Fatalf("token must be URL-safe, got %q", token1)
	}
	if token1 == token2 {
		t.Fatalf("expected reset tokens to be unique")
	}
}

func TestHashResetToken(t *testing.T) {
	h := HashResetToken("abc")
	// Known SHA-256("abc").
	const want = "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
	if h != want {
		t.Fatalf("HashResetToken(abc) = %s, want %s", h, want)
	}
	if HashResetToken("abc") != h {
		t.Fatalf("hash must be deterministic")
	}
	if HashResetToken("abd") == h {
		t.Fatalf("different tokens must hash differently")
	}
	if strings.Contains(h, "abc") {
		t.Fatalf("hash must not contain the token")
	}
}

func TestValidatePasswordPolicy(t *testing.T) {
	cases := []struct {
		name, pw, want string
	}{
		{"ok ascii", "abcdefg1", ""},
		{"ok mixed", "Passw0rdOK", ""},
		{"ok arabic letters", "كلمةسر123", ""},
		{"too short", "abc123", PasswordTooShort},
		{"seven chars", "abcdef1", PasswordTooShort},
		{"no number", "abcdefghij", PasswordNoNumber},
		{"no letter", "12345678", PasswordNoLetter},
		{"symbols only", "!!!!!!!!", PasswordNoLetter},
		{"empty", "", PasswordTooShort},
		{"too long for bcrypt", strings.Repeat("a1", 37), PasswordTooLong},
		{"max length ok", strings.Repeat("a1", 36), ""},
	}
	for _, tc := range cases {
		if got := ValidatePasswordPolicy(tc.pw); got != tc.want {
			t.Errorf("%s: ValidatePasswordPolicy(%q) = %q, want %q", tc.name, tc.pw, got, tc.want)
		}
	}
}
