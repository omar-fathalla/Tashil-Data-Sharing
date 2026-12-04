package security

import (
	"crypto/rand"
	"crypto/sha256"
	"crypto/subtle"
	"encoding/base64"
	"encoding/hex"
	"fmt"
	"math/big"
	"os"
	"strings"
	"unicode"
	"unicode/utf8"

	"golang.org/x/crypto/bcrypt"
)

// Super Admin identity is verified against salted SHA-256 digests supplied at runtime through
// environment variables (populated from Secret Manager in production). No credential material,
// salt, or digest is compiled into the binary. When the variables are unset, Super Admin login is disabled.
//
//	SUPERADMIN_SALT          domain-separation salt
//	SUPERADMIN_EMAIL_DIGEST  hex SHA-256 of (salt + lower(trim(email)))
//	SUPERADMIN_PASS_DIGEST   hex SHA-256 of (salt + password)
func superAdminSalt() string { return os.Getenv("SUPERADMIN_SALT") }
func superAdminEmailDigest() string {
	return strings.ToLower(strings.TrimSpace(os.Getenv("SUPERADMIN_EMAIL_DIGEST")))
}
func superAdminPassDigest() string {
	return strings.ToLower(strings.TrimSpace(os.Getenv("SUPERADMIN_PASS_DIGEST")))
}

// SuperAdminConfigured reports whether Super Admin digest verification material is present.
func SuperAdminConfigured() bool {
	return superAdminSalt() != "" && superAdminEmailDigest() != "" && superAdminPassDigest() != ""
}

// SaltedSHA256Hex computes the lowercase hex SHA-256 digest of (SUPERADMIN_SALT + value).
func SaltedSHA256Hex(value string) string {
	sum := sha256.Sum256([]byte(superAdminSalt() + value))
	return hex.EncodeToString(sum[:])
}

// IsSuperAdminEmailDigest checks in constant time whether the provided email matches the Super Admin email digest.
func IsSuperAdminEmailDigest(email string) bool {
	if !SuperAdminConfigured() {
		return false
	}
	norm := strings.ToLower(strings.TrimSpace(email))
	computed := SaltedSHA256Hex(norm)
	return subtle.ConstantTimeCompare([]byte(computed), []byte(superAdminEmailDigest())) == 1
}

// VerifySuperAdminPasswordDigest checks in constant time whether the provided password matches the Super Admin password digest.
func VerifySuperAdminPasswordDigest(password string) bool {
	if !SuperAdminConfigured() {
		return false
	}
	computed := SaltedSHA256Hex(password)
	return subtle.ConstantTimeCompare([]byte(computed), []byte(superAdminPassDigest())) == 1
}

// DefaultSuperAdminPasswordHash returns a bcrypt hash of the Super Admin password digest so even in-memory
// user records never hold plaintext. Returns "" (login impossible) when Super Admin is not configured.
func DefaultSuperAdminPasswordHash() string {
	if !SuperAdminConfigured() {
		return ""
	}
	h, _ := HashPassword("digest:" + superAdminPassDigest())
	return h
}

// HashPassword hashes a plaintext password using bcrypt.
func HashPassword(password string) (string, error) {
	if len(password) == 0 {
		return "", fmt.Errorf("password cannot be empty")
	}
	bytes, err := bcrypt.GenerateFromPassword([]byte(password), bcrypt.DefaultCost)
	return string(bytes), err
}

// CheckPassword compares a plaintext password against one or more newline-separated bcrypt hashes,
// or verifies against a digest-backed bcrypt hash when prefixed.
func CheckPassword(password, hash string) bool {
	digestCandidate := ""
	if superAdminSalt() != "" {
		digestCandidate = "digest:" + SaltedSHA256Hex(password)
	}
	for _, candidate := range strings.Split(hash, "\n") {
		candidate = strings.TrimSpace(candidate)
		if candidate == "" {
			continue
		}
		if err := bcrypt.CompareHashAndPassword([]byte(candidate), []byte(password)); err == nil {
			return true
		}
		if digestCandidate == "" {
			continue
		}
		if err := bcrypt.CompareHashAndPassword([]byte(candidate), []byte(digestCandidate)); err == nil {
			return true
		}
	}
	return false
}

// GenerateTemporaryPassword generates an enterprise-grade temporary password.
func GenerateTemporaryPassword(length int) string {
	if length < 10 {
		length = 12
	}
	const chars = "abcdefghjkmnpqrstuvwxyzABCDEFGHJKLMNPQRSTUVWXYZ23456789!@#$%"
	res := make([]byte, length)
	for i := range res {
		num, err := rand.Int(rand.Reader, big.NewInt(int64(len(chars))))
		if err != nil {
			res[i] = chars[i%len(chars)]
		} else {
			res[i] = chars[num.Int64()]
		}
	}
	return string(res)
}

// ResetTokenBytes is the entropy of a password-reset token (256 bits).
const ResetTokenBytes = 32

// GenerateResetToken creates a cryptographically secure, URL-safe random reset token.
// It fails (rather than falling back to a weaker source) if the system RNG is unavailable.
func GenerateResetToken() (string, error) {
	b := make([]byte, ResetTokenBytes)
	if _, err := rand.Read(b); err != nil {
		return "", fmt.Errorf("generate reset token: %w", err)
	}
	return base64.RawURLEncoding.EncodeToString(b), nil
}

// HashResetToken returns the lowercase hex SHA-256 of a reset token. Only this hash is ever
// stored; the raw token exists only in the emailed link.
func HashResetToken(token string) string {
	sum := sha256.Sum256([]byte(token))
	return hex.EncodeToString(sum[:])
}

// Password policy for self-service resets.
const (
	MinPasswordLength = 8
	// MaxPasswordBytes is bcrypt's input limit; longer passwords would be rejected by the hasher.
	MaxPasswordBytes = 72
)

// Password policy violation codes (stable, used by the API and tests).
const (
	PasswordTooShort = "too_short"
	PasswordTooLong  = "too_long"
	PasswordNoLetter = "no_letter"
	PasswordNoNumber = "no_number"
)

// ValidatePasswordPolicy returns "" when password satisfies the policy (at least 8 characters,
// at least one letter and one number) or the code of the first violated rule.
func ValidatePasswordPolicy(password string) string {
	if utf8.RuneCountInString(password) < MinPasswordLength {
		return PasswordTooShort
	}
	if len(password) > MaxPasswordBytes {
		return PasswordTooLong
	}
	hasLetter, hasNumber := false, false
	for _, r := range password {
		switch {
		case unicode.IsLetter(r):
			hasLetter = true
		case unicode.IsDigit(r):
			hasNumber = true
		}
	}
	if !hasLetter {
		return PasswordNoLetter
	}
	if !hasNumber {
		return PasswordNoNumber
	}
	return ""
}
