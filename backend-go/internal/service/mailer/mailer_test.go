package mailer

import (
	"bufio"
	"bytes"
	"context"
	"io"
	"log"
	"mime"
	"mime/multipart"
	"mime/quotedprintable"
	"net"
	"net/mail"
	"os"
	"strconv"
	"strings"
	"testing"
	"time"
)

func TestBuildResetLink(t *testing.T) {
	cases := []struct {
		base, token, portal, want string
	}{
		{"https://www.data.sw-point.com", "abc", "adeco", "https://www.data.sw-point.com/reset-password?token=abc&portal=adeco"},
		{"https://www.data.sw-point.com/", "abc", "", "https://www.data.sw-point.com/reset-password?token=abc"},
		{" https://x.test// ", "a-b_c", "admin", "https://x.test/reset-password?token=a-b_c&portal=admin"},
		{"https://x.test", "a b&c", "p", "https://x.test/reset-password?token=a+b%26c&portal=p"},
	}
	for _, tc := range cases {
		if got := BuildResetLink(tc.base, tc.token, tc.portal); got != tc.want {
			t.Errorf("BuildResetLink(%q,%q,%q) = %q, want %q", tc.base, tc.token, tc.portal, got, tc.want)
		}
	}
}

func TestPasswordResetMessageContent(t *testing.T) {
	link := "https://www.data.sw-point.com/reset-password?token=TOK&portal=adeco"
	m, err := PasswordResetMessage("user@example.test", link, 30*time.Minute)
	if err != nil {
		t.Fatal(err)
	}
	if m.To != "user@example.test" || m.Subject != ResetSubject {
		t.Fatalf("unexpected envelope: %+v", m)
	}
	// html/template escapes & inside the attribute.
	wantHref := `href="https://www.data.sw-point.com/reset-password?token=TOK&amp;portal=adeco"`
	for _, want := range []string{
		`dir="rtl"`, `lang="ar"`, "تسهيل", "منصة مشاركة البيانات", "طلبت تعيين كلمة مرور جديدة",
		"تعيين كلمة مرور جديدة", "هذا الرابط صالح لمدة 30 دقيقة فقط", "لم تطلب تغيير كلمة المرور؟",
		"يمكنك تجاهل هذه الرسالة بأمان", "تسهيل — بيانات مترابطة لقرارات أذكى",
		"هذه رسالة تلقائية، يرجى عدم الرد عليها.", "Reset your Tashil password", "30 minutes",
		"ignore this email", wantHref,
		`src="https://www.data.sw-point.com/email/tashil-logo.png"`,
		`src="https://www.data.sw-point.com/email/tashil-lock.png"`,
		`bgcolor="#1e3827"`,
	} {
		if !strings.Contains(m.HTMLBody, want) {
			t.Errorf("html missing %q", want)
		}
	}
	// The raw link is also printed as visible text under the button (clients that block buttons).
	if strings.Count(m.HTMLBody, wantHref) < 2 {
		t.Errorf("html must carry the button link and the plain-text fallback link")
	}
	if m.Subject != "استعادة كلمة المرور | تسهيل" {
		t.Errorf("subject = %q", m.Subject)
	}
	for _, want := range []string{link, "30 دقيقة", "30 minutes", "تجاهل هذه الرسالة", "ignore this email"} {
		if !strings.Contains(m.TextBody, want) {
			t.Errorf("text missing %q", want)
		}
	}
}

func TestPasswordResetFallbackLinkIsSmallMutedAndWraps(t *testing.T) {
	long := "https://www.data.sw-point.com/reset-password?token=" + strings.Repeat("A1b2C3d4", 8) + "&portal=adeco"
	m, err := PasswordResetMessage("u@example.test", long, 30*time.Minute)
	if err != nil {
		t.Fatal(err)
	}
	html := m.HTMLBody
	const intro = "إذا لم يعمل الزر، انسخ الرابط التالي والصقه في المتصفح:"
	const introEN = "If the button doesn't work, copy and paste this link into your browser:"
	for _, want := range []string{intro, introEN} {
		if !strings.Contains(html, want) {
			t.Fatalf("html missing intro line %q", want)
		}
	}
	// The fallback block sits after the button and before the expiry note.
	btn := strings.Index(html, "تعيين كلمة مرور جديدة</a>")
	introAt := strings.Index(html, intro)
	linkAt := strings.LastIndex(html, ">"+strings.ReplaceAll(long, "&", "&amp;")+"</a>")
	expiry := strings.Index(html, "هذا الرابط صالح لمدة")
	if !(btn >= 0 && btn < introAt && introAt < linkAt && linkAt < expiry) {
		t.Fatalf("fallback order wrong: button=%d intro=%d link=%d expiry=%d", btn, introAt, linkAt, expiry)
	}
	block := html[introAt:linkAt]
	for _, want := range []string{"font-size:12px", "color:#6b7280", "word-break:break-all", "overflow-wrap:anywhere"} {
		if !strings.Contains(block, want) {
			t.Errorf("fallback block missing style %q", want)
		}
	}
	// The visible link is grey, not the brand green, and the button keeps the brand colour.
	if strings.Contains(block, "#426834") {
		t.Errorf("fallback link must be muted grey, found brand colour in %q", block)
	}
	if !strings.Contains(html[:btn], "background:#426834") {
		t.Errorf("button lost its brand colour")
	}
	// The plain-text part is unchanged: the full link on its own line.
	if !strings.Contains(m.TextBody, "\n"+long+"\n") {
		t.Errorf("plain-text part must carry the full link on its own line")
	}
	if strings.Contains(m.TextBody, "#6b7280") || strings.Contains(m.TextBody, "<") {
		t.Errorf("plain-text part must stay plain")
	}
}

func TestPasswordResetMessageEscapesHTML(t *testing.T) {
	m, err := PasswordResetMessage("u@x.test", `https://x.test/?a="><script>alert(1)</script>`, time.Minute)
	if err != nil {
		t.Fatal(err)
	}
	if strings.Contains(m.HTMLBody, "<script>") {
		t.Fatalf("link must be HTML-escaped")
	}
}

func TestLogSenderNeverLogsRecipientOrBody(t *testing.T) {
	var buf bytes.Buffer
	log.SetOutput(&buf)
	defer log.SetOutput(os.Stderr)

	s := LogSender{}
	if s.Configured() {
		t.Fatal("log sender must report unconfigured")
	}
	msg, _ := PasswordResetMessage("victim@example.test", "https://x.test/reset-password?token=SECRETTOKEN", 30*time.Minute)
	if err := s.Send(context.Background(), msg); err != nil {
		t.Fatal(err)
	}
	out := buf.String()
	if !strings.Contains(out, "NOT sent") {
		t.Fatalf("expected a not-sent log line, got %q", out)
	}
	for _, secret := range []string{"SECRETTOKEN", "victim@example.test", "reset-password", "https://"} {
		if strings.Contains(out, secret) {
			t.Fatalf("log leaked %q: %s", secret, out)
		}
	}
}

func TestNewFallsBackToLogSender(t *testing.T) {
	for _, cfg := range []Config{
		{},
		{Host: "smtp.example.test"},
		{From: "no-reply@example.test"},
		{Host: "smtp.example.test", From: "not an address"},
	} {
		if New(cfg).Configured() {
			t.Errorf("config %+v must fall back to the log sender", cfg)
		}
	}
	if !New(Config{Host: "smtp.example.test", Port: 587, From: "Tashil <no-reply@example.test>"}).Configured() {
		t.Error("complete config must produce an SMTP sender")
	}
}

func TestNewSMTPSenderValidation(t *testing.T) {
	if _, err := NewSMTPSender(Config{Host: "h", From: "a@b.test", Port: 70000}); err == nil {
		t.Error("port out of range must be rejected")
	}
	if _, err := NewSMTPSender(Config{Host: "h", From: "a@b.test\r\nBcc: x@y.test"}); err == nil {
		t.Error("CRLF in MAIL_FROM must be rejected")
	}
	s, err := NewSMTPSender(Config{Host: "h", From: "a@b.test"})
	if err != nil || s.port != 587 {
		t.Errorf("default port: %+v %v", s, err)
	}
}

// fakeSMTP is a minimal plaintext SMTP server that records one message.
type fakeSMTP struct {
	ln       net.Listener
	from     string
	rcpts    []string
	data     string
	gotAuth  bool
	done     chan struct{}
	rejectTo bool
}

func startFakeSMTP(t *testing.T) *fakeSMTP {
	t.Helper()
	ln, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	f := &fakeSMTP{ln: ln, done: make(chan struct{})}
	t.Cleanup(func() { _ = ln.Close() })
	go f.serve()
	return f
}

func (f *fakeSMTP) port() int { return f.ln.Addr().(*net.TCPAddr).Port }

func (f *fakeSMTP) serve() {
	defer close(f.done)
	conn, err := f.ln.Accept()
	if err != nil {
		return
	}
	defer conn.Close()
	_ = conn.SetDeadline(time.Now().Add(10 * time.Second))
	r := bufio.NewReader(conn)
	say := func(s string) { _, _ = conn.Write([]byte(s + "\r\n")) }
	say("220 fake ESMTP")
	for {
		line, err := r.ReadString('\n')
		if err != nil {
			return
		}
		line = strings.TrimRight(line, "\r\n")
		upper := strings.ToUpper(line)
		switch {
		case strings.HasPrefix(upper, "EHLO"):
			_, _ = conn.Write([]byte("250-fake\r\n250-AUTH PLAIN\r\n250 8BITMIME\r\n"))
		case strings.HasPrefix(upper, "AUTH PLAIN"):
			f.gotAuth = true
			say("235 ok")
		case strings.HasPrefix(upper, "MAIL FROM:"):
			f.from = line
			say("250 ok")
		case strings.HasPrefix(upper, "RCPT TO:"):
			if f.rejectTo {
				say("550 no such user")
				continue
			}
			f.rcpts = append(f.rcpts, line)
			say("250 ok")
		case upper == "DATA":
			say("354 go ahead")
			var b strings.Builder
			for {
				l, err := r.ReadString('\n')
				if err != nil {
					return
				}
				if l == ".\r\n" {
					break
				}
				b.WriteString(l)
			}
			f.data = b.String()
			say("250 queued")
		case upper == "QUIT":
			say("221 bye")
			return
		default:
			say("250 ok")
		}
	}
}

func TestSMTPSenderDeliversMultipartUTF8(t *testing.T) {
	srv := startFakeSMTP(t)
	s, err := NewSMTPSender(Config{Host: "127.0.0.1", Port: srv.port(), User: "u", Pass: "p", From: "Tashil <no-reply@sw-point.test>"})
	if err != nil {
		t.Fatal(err)
	}
	link := "https://www.data.sw-point.com/reset-password?token=TOK&portal=adeco"
	msg, _ := PasswordResetMessage("user@example.test", link, 30*time.Minute)
	if err := s.Send(context.Background(), msg); err != nil {
		t.Fatalf("send: %v", err)
	}
	<-srv.done

	if !srv.gotAuth {
		t.Error("expected AUTH PLAIN")
	}
	if !strings.Contains(srv.from, "no-reply@sw-point.test") {
		t.Errorf("MAIL FROM = %q", srv.from)
	}
	if len(srv.rcpts) != 1 || !strings.Contains(srv.rcpts[0], "user@example.test") {
		t.Errorf("RCPT = %v", srv.rcpts)
	}

	parsed, err := mail.ReadMessage(strings.NewReader(srv.data))
	if err != nil {
		t.Fatalf("parse sent message: %v", err)
	}
	if got := parsed.Header.Get("To"); !strings.Contains(got, "user@example.test") {
		t.Errorf("To = %q", got)
	}
	subj, err := new(mime.WordDecoder).DecodeHeader(parsed.Header.Get("Subject"))
	if err != nil || subj != ResetSubject {
		t.Errorf("Subject = %q (%v), want %q", subj, err, ResetSubject)
	}
	mediaType, params, err := mime.ParseMediaType(parsed.Header.Get("Content-Type"))
	if err != nil || mediaType != "multipart/alternative" {
		t.Fatalf("content type = %q %v", mediaType, err)
	}
	mr := multipart.NewReader(parsed.Body, params["boundary"])
	var types []string
	for {
		p, err := mr.NextPart()
		if err == io.EOF {
			break
		}
		if err != nil {
			t.Fatal(err)
		}
		body, _ := io.ReadAll(quotedprintable.NewReader(p))
		types = append(types, p.Header.Get("Content-Type"))
		if !strings.Contains(string(body), "reset-password?token=TOK") || !strings.Contains(string(body), "تسهيل") {
			t.Errorf("part %s lost link or Arabic text", p.Header.Get("Content-Type"))
		}
	}
	if len(types) != 2 || !strings.HasPrefix(types[0], "text/plain") || !strings.HasPrefix(types[1], "text/html") {
		t.Errorf("parts = %v", types)
	}
}

func TestSMTPSenderRecipientRejected(t *testing.T) {
	srv := startFakeSMTP(t)
	srv.rejectTo = true
	s, _ := NewSMTPSender(Config{Host: "127.0.0.1", Port: srv.port(), From: "no-reply@sw-point.test"})
	err := s.Send(context.Background(), Message{To: "user@example.test", Subject: "x", TextBody: "hi"})
	if err == nil || !strings.Contains(err.Error(), "RCPT") {
		t.Fatalf("expected RCPT error, got %v", err)
	}
}

func TestSMTPSenderRejectsHeaderInjection(t *testing.T) {
	s, _ := NewSMTPSender(Config{Host: "127.0.0.1", Port: 9, From: "no-reply@sw-point.test"})
	for _, msg := range []Message{
		{To: "a@b.test\r\nBcc: evil@x.test", Subject: "x", TextBody: "t"},
		{To: "a@b.test", Subject: "x\r\nBcc: evil@x.test", TextBody: "t"},
		{To: "not-an-email", Subject: "x", TextBody: "t"},
	} {
		if err := s.Send(context.Background(), msg); err == nil {
			t.Errorf("message %+v must be rejected before any network I/O", msg)
		}
	}
}

func TestSMTPSenderDialFailure(t *testing.T) {
	ln, _ := net.Listen("tcp", "127.0.0.1:0")
	port := ln.Addr().(*net.TCPAddr).Port
	_ = ln.Close()
	s, _ := NewSMTPSender(Config{Host: "127.0.0.1", Port: port, From: "no-reply@sw-point.test"})
	if err := s.Send(context.Background(), Message{To: "a@b.test", Subject: "x", TextBody: "t"}); err == nil {
		t.Fatal("expected dial error for " + strconv.Itoa(port))
	}
}

// RENDER_EMAIL_PREVIEW=/tmp/reset-email.html RENDER_EMAIL_BASE=http://localhost:8099 go test -run TestRenderEmailPreview
// writes the rendered reset email so it can be opened or screenshotted.
func TestRenderEmailPreview(t *testing.T) {
	path := os.Getenv("RENDER_EMAIL_PREVIEW")
	if path == "" {
		t.Skip("set RENDER_EMAIL_PREVIEW to write the rendered email")
	}
	base := os.Getenv("RENDER_EMAIL_BASE")
	if base == "" {
		base = "https://www.data.sw-point.com"
	}
	m, err := PasswordResetMessage("user@example.test", BuildResetLink(base, "PREVIEWTOKENPREVIEWTOKENPREVIEWTOKEN0123456", "adeco"), 30*time.Minute)
	if err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(path, []byte(m.HTMLBody), 0o600); err != nil {
		t.Fatal(err)
	}
}
