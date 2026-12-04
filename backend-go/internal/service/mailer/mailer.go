// Package mailer sends transactional email (password reset) through a pluggable Sender.
//
// SMTP is configured by environment variables (SMTP_HOST, SMTP_PORT, SMTP_USER, SMTP_PASS,
// MAIL_FROM). When they are not set, a log-only sender is used: it records that an email was
// requested and never logs the recipient, subject details beyond the fixed subject, the body,
// or any link/token it contains.
package mailer

import (
	"context"
	"errors"
	"fmt"
	"log"
	"net/mail"
	"strings"
)

// Message is one outbound email.
type Message struct {
	To       string
	Subject  string
	TextBody string
	HTMLBody string
}

// Sender delivers a Message.
type Sender interface {
	Send(ctx context.Context, msg Message) error
	// Configured reports whether Send actually delivers mail (false for the log-only fallback).
	Configured() bool
}

// Config holds SMTP settings (see config.Config).
type Config struct {
	Host string
	Port int
	User string
	Pass string
	// From is the envelope/header sender, e.g. "Tashil <no-reply@sw-point.com>".
	From string
}

// Ready reports whether the SMTP settings are complete enough to send mail.
func (c Config) Ready() bool {
	return strings.TrimSpace(c.Host) != "" && strings.TrimSpace(c.From) != ""
}

// New returns an SMTP sender when cfg is complete, otherwise the log-only fallback.
func New(cfg Config) Sender {
	if !cfg.Ready() {
		return LogSender{}
	}
	s, err := NewSMTPSender(cfg)
	if err != nil {
		log.Printf("[mailer] invalid SMTP configuration (%v); falling back to log-only sender", err)
		return LogSender{}
	}
	return s
}

// LogSender is the fallback used when SMTP is not configured. It never delivers mail.
type LogSender struct{}

// Send logs that an email could not be delivered. It deliberately omits the recipient and body,
// because the body of a password-reset email contains the secret reset link.
func (LogSender) Send(_ context.Context, msg Message) error {
	log.Printf("[mailer] email delivery is not configured; %q was NOT sent (set SMTP_HOST, SMTP_PORT, SMTP_USER, SMTP_PASS, MAIL_FROM)", msg.Subject)
	return nil
}

// Configured is false: nothing is delivered.
func (LogSender) Configured() bool { return false }

var errInvalidAddress = errors.New("invalid email address")

// parseAddress validates a single mailbox and rejects anything that could inject headers.
func parseAddress(raw string) (*mail.Address, error) {
	if strings.ContainsAny(raw, "\r\n") {
		return nil, errInvalidAddress
	}
	addr, err := mail.ParseAddress(strings.TrimSpace(raw))
	if err != nil {
		return nil, fmt.Errorf("%w: %v", errInvalidAddress, err)
	}
	return addr, nil
}
