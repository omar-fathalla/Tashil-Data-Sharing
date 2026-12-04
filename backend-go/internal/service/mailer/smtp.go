package mailer

import (
	"bytes"
	"context"
	"crypto/rand"
	"crypto/tls"
	"encoding/hex"
	"fmt"
	"mime"
	"mime/multipart"
	"mime/quotedprintable"
	"net"
	"net/mail"
	"net/smtp"
	"net/textproto"
	"strconv"
	"strings"
	"time"
)

const (
	smtpDialTimeout = 10 * time.Second
	smtpTotalBudget = 30 * time.Second
	defaultSMTPPort = 587
)

// SMTPSender delivers mail through an SMTP relay. Port 465 uses implicit TLS; other ports use
// STARTTLS when the server offers it. Credentials are only sent over TLS (or to localhost).
type SMTPSender struct {
	host string
	port int
	user string
	pass string
	from *mail.Address
	// tlsConfig is overridable in tests.
	tlsConfig *tls.Config
}

// NewSMTPSender validates cfg and builds an SMTPSender.
func NewSMTPSender(cfg Config) (*SMTPSender, error) {
	host := strings.TrimSpace(cfg.Host)
	if host == "" {
		return nil, fmt.Errorf("SMTP_HOST is empty")
	}
	from, err := parseAddress(cfg.From)
	if err != nil {
		return nil, fmt.Errorf("MAIL_FROM: %w", err)
	}
	port := cfg.Port
	if port == 0 {
		port = defaultSMTPPort
	}
	if port < 1 || port > 65535 {
		return nil, fmt.Errorf("SMTP_PORT %d out of range", port)
	}
	return &SMTPSender{
		host:      host,
		port:      port,
		user:      strings.TrimSpace(cfg.User),
		pass:      strings.TrimSpace(cfg.Pass),
		from:      from,
		tlsConfig: &tls.Config{ServerName: host, MinVersion: tls.VersionTLS12},
	}, nil
}

// Configured is true: Send delivers mail.
func (s *SMTPSender) Configured() bool { return true }

// Send delivers msg. The context bounds the whole exchange.
func (s *SMTPSender) Send(ctx context.Context, msg Message) error {
	to, err := parseAddress(msg.To)
	if err != nil {
		return fmt.Errorf("recipient: %w", err)
	}
	raw, err := s.buildMIME(to, msg)
	if err != nil {
		return err
	}

	deadline := time.Now().Add(smtpTotalBudget)
	if d, ok := ctx.Deadline(); ok && d.Before(deadline) {
		deadline = d
	}
	addr := net.JoinHostPort(s.host, strconv.Itoa(s.port))
	dialer := &net.Dialer{Timeout: smtpDialTimeout, Deadline: deadline}

	var conn net.Conn
	if s.port == 465 {
		conn, err = tls.DialWithDialer(dialer, "tcp", addr, s.tlsConfig)
	} else {
		conn, err = dialer.DialContext(ctx, "tcp", addr)
	}
	if err != nil {
		return fmt.Errorf("smtp dial: %w", err)
	}
	_ = conn.SetDeadline(deadline)

	c, err := smtp.NewClient(conn, s.host)
	if err != nil {
		_ = conn.Close()
		return fmt.Errorf("smtp greeting: %w", err)
	}
	defer c.Close()

	if s.port != 465 {
		if ok, _ := c.Extension("STARTTLS"); ok {
			if err := c.StartTLS(s.tlsConfig); err != nil {
				return fmt.Errorf("smtp starttls: %w", err)
			}
		}
	}
	if s.user != "" {
		// PlainAuth refuses to send credentials over an unencrypted, non-localhost connection.
		if err := c.Auth(smtp.PlainAuth("", s.user, s.pass, s.host)); err != nil {
			return fmt.Errorf("smtp auth: %w", err)
		}
	}
	if err := c.Mail(s.from.Address); err != nil {
		return fmt.Errorf("smtp MAIL FROM: %w", err)
	}
	if err := c.Rcpt(to.Address); err != nil {
		return fmt.Errorf("smtp RCPT TO: %w", err)
	}
	w, err := c.Data()
	if err != nil {
		return fmt.Errorf("smtp DATA: %w", err)
	}
	if _, err := w.Write(raw); err != nil {
		return fmt.Errorf("smtp write: %w", err)
	}
	if err := w.Close(); err != nil {
		return fmt.Errorf("smtp finish: %w", err)
	}
	return c.Quit()
}

func (s *SMTPSender) buildMIME(to *mail.Address, msg Message) ([]byte, error) {
	if strings.ContainsAny(msg.Subject, "\r\n") {
		return nil, fmt.Errorf("subject contains line breaks")
	}
	var body bytes.Buffer
	mp := multipart.NewWriter(&body)

	writePart := func(contentType, content string) error {
		h := textproto.MIMEHeader{}
		h.Set("Content-Type", contentType+"; charset=UTF-8")
		h.Set("Content-Transfer-Encoding", "quoted-printable")
		pw, err := mp.CreatePart(h)
		if err != nil {
			return err
		}
		qp := quotedprintable.NewWriter(pw)
		if _, err := qp.Write([]byte(content)); err != nil {
			return err
		}
		return qp.Close()
	}
	if msg.TextBody != "" {
		if err := writePart("text/plain", msg.TextBody); err != nil {
			return nil, err
		}
	}
	if msg.HTMLBody != "" {
		if err := writePart("text/html", msg.HTMLBody); err != nil {
			return nil, err
		}
	}
	if err := mp.Close(); err != nil {
		return nil, err
	}

	var idBytes [12]byte
	_, _ = rand.Read(idBytes[:])
	domain := "localhost"
	if at := strings.LastIndex(s.from.Address, "@"); at >= 0 {
		domain = s.from.Address[at+1:]
	}

	var out bytes.Buffer
	writeHeader := func(k, v string) { fmt.Fprintf(&out, "%s: %s\r\n", k, v) }
	writeHeader("From", s.from.String())
	writeHeader("To", to.String())
	writeHeader("Subject", mime.QEncoding.Encode("UTF-8", msg.Subject))
	writeHeader("Date", time.Now().UTC().Format(time.RFC1123Z))
	writeHeader("Message-ID", fmt.Sprintf("<%s@%s>", hex.EncodeToString(idBytes[:]), domain))
	writeHeader("MIME-Version", "1.0")
	writeHeader("Auto-Submitted", "auto-generated")
	writeHeader("Content-Type", fmt.Sprintf("multipart/alternative; boundary=%q", mp.Boundary()))
	out.WriteString("\r\n")
	out.Write(body.Bytes())
	return out.Bytes(), nil
}
