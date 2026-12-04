package mailer

import (
	"bytes"
	"fmt"
	htmltemplate "html/template"
	"net/url"
	"strings"
	"time"
)

// ResetSubject is the fixed subject of the password-reset email (safe to log).
const ResetSubject = "إعادة تعيين كلمة المرور | Reset your Tashil password"

// BuildResetLink returns <base>/reset-password?token=...&portal=... .
// portal is the company slug (or "admin" for the Super Admin) so the web app can send the user
// back to the right login page after the reset; it is omitted when empty.
func BuildResetLink(baseURL, token, portal string) string {
	base := strings.TrimRight(strings.TrimSpace(baseURL), "/")
	link := base + "/reset-password?token=" + url.QueryEscape(token)
	if portal != "" {
		link += "&portal=" + url.QueryEscape(portal)
	}
	return link
}

type resetEmailData struct {
	Link    string
	Minutes int
}

var resetHTMLTemplate = htmltemplate.Must(htmltemplate.New("reset").Parse(`<!DOCTYPE html>
<html lang="ar" dir="rtl">
<head>
<meta charset="UTF-8">
<meta name="viewport" content="width=device-width, initial-scale=1.0">
<title>إعادة تعيين كلمة المرور</title>
</head>
<body style="margin:0;padding:0;background:#f4f6f4;font-family:'Segoe UI',Tahoma,Arial,sans-serif;color:#1c1b1f;">
<table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="background:#f4f6f4;padding:24px 12px;">
<tr><td align="center">
<table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="max-width:560px;background:#ffffff;border-radius:16px;overflow:hidden;border:1px solid #e0e4e0;">
<tr><td style="background:#35A211;padding:20px 24px;" dir="rtl" align="right">
<table role="presentation" cellpadding="0" cellspacing="0"><tr>
<td style="width:40px;height:40px;background:#ffffff;border-radius:12px;text-align:center;font-size:22px;font-weight:700;color:#35A211;line-height:40px;">D</td>
<td style="padding-right:12px;color:#ffffff;font-size:18px;font-weight:700;" dir="rtl">تسهيل <span style="font-weight:400;font-size:14px;">| Tashil Data Sharing</span></td>
</tr></table>
</td></tr>
<tr><td style="padding:28px 24px 8px 24px;" dir="rtl" align="right">
<h1 style="margin:0 0 12px 0;font-size:20px;line-height:1.5;color:#1c1b1f;">إعادة تعيين كلمة المرور</h1>
<p style="margin:0 0 12px 0;font-size:15px;line-height:1.8;">تلقينا طلباً لإعادة تعيين كلمة المرور لحسابك في منصة تسهيل. اضغط على الزر أدناه لاختيار كلمة مرور جديدة.</p>
</td></tr>
<tr><td align="center" style="padding:12px 24px 20px 24px;">
<a href="{{.Link}}" style="display:inline-block;background:#35A211;color:#ffffff;text-decoration:none;font-size:16px;font-weight:700;padding:14px 32px;border-radius:24px;">تعيين كلمة مرور جديدة</a>
</td></tr>
<tr><td style="padding:0 24px 8px 24px;" dir="rtl" align="right">
<p style="margin:0 0 8px 0;font-size:14px;line-height:1.8;color:#49454f;">ينتهي هذا الرابط خلال {{.Minutes}} دقيقة ويمكن استخدامه مرة واحدة فقط.</p>
<p style="margin:0 0 8px 0;font-size:14px;line-height:1.8;color:#49454f;">إذا لم تطلب ذلك، تجاهل هذه الرسالة؛ لن يتغير شيء في حسابك.</p>
</td></tr>
<tr><td style="padding:12px 24px 8px 24px;border-top:1px solid #e0e4e0;" dir="ltr" align="left">
<p style="margin:0 0 8px 0;font-size:14px;line-height:1.7;color:#49454f;">We received a request to reset your Tashil password. This link expires in {{.Minutes}} minutes and works once. If you didn't request this, you can safely ignore this email.</p>
</td></tr>
<tr><td style="padding:8px 24px 24px 24px;" dir="ltr" align="left">
<p style="margin:0;font-size:12px;line-height:1.6;color:#79747e;word-break:break-all;">إذا لم يعمل الزر انسخ الرابط التالي | If the button doesn't work, copy this link:<br><a href="{{.Link}}" style="color:#35A211;">{{.Link}}</a></p>
</td></tr>
</table>
</td></tr>
</table>
</body>
</html>`))

// PasswordResetMessage builds the Arabic (RTL) + English password-reset email for link.
func PasswordResetMessage(to, link string, ttl time.Duration) (Message, error) {
	minutes := int(ttl / time.Minute)
	var html bytes.Buffer
	if err := resetHTMLTemplate.Execute(&html, resetEmailData{Link: link, Minutes: minutes}); err != nil {
		return Message{}, fmt.Errorf("render reset email: %w", err)
	}
	text := fmt.Sprintf(`إعادة تعيين كلمة المرور - تسهيل

تلقينا طلباً لإعادة تعيين كلمة المرور لحسابك في منصة تسهيل.
افتح الرابط التالي لاختيار كلمة مرور جديدة:

%[1]s

ينتهي هذا الرابط خلال %[2]d دقيقة ويمكن استخدامه مرة واحدة فقط.
إذا لم تطلب ذلك، تجاهل هذه الرسالة؛ لن يتغير شيء في حسابك.

---
Tashil Data Sharing - Reset your password

We received a request to reset your Tashil password. Open the link above to choose a new one.
The link expires in %[2]d minutes and can be used once.
If you didn't request this, you can safely ignore this email.
`, link, minutes)
	return Message{To: to, Subject: ResetSubject, TextBody: text, HTMLBody: html.String()}, nil
}
