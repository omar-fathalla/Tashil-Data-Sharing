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
//
// The English equivalent, "Reset your Tashil password", appears as the English line in the body.
const ResetSubject = "استعادة كلمة المرور | تسهيل"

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

// Hosted PNGs (served by Firebase Hosting from tashil_web/web/email/): CSS shapes are unreliable
// in email clients, so the brand tile and the lock tile are images.
const (
	emailLogoPath = "/email/tashil-logo.png"
	emailLockPath = "/email/tashil-lock.png"
)

type resetEmailData struct {
	Link    string
	Minutes int
	LogoURL string
	LockURL string
}

// assetBase returns scheme://host of link ("" when link is not an absolute URL).
func assetBase(link string) string {
	u, err := url.Parse(link)
	if err != nil || u.Scheme == "" || u.Host == "" {
		return ""
	}
	return u.Scheme + "://" + u.Host
}

// Table layout, inline CSS, dir="rtl". Colours are the design's literals (an email cannot read
// the app's theme): primary #426834, secondary container #d8e7cc, surface-low #f2f5eb.
var resetHTMLTemplate = htmltemplate.Must(htmltemplate.New("reset").Parse(`<!DOCTYPE html>
<html lang="ar" dir="rtl">
<head>
<meta charset="UTF-8">
<meta name="viewport" content="width=device-width, initial-scale=1.0">
<meta name="color-scheme" content="light">
<title>استعادة كلمة المرور | تسهيل</title>
<style>@media only screen and (max-width:420px){.btn{min-width:0 !important;padding-left:16px !important;padding-right:16px !important;}}</style>
</head>
<body style="margin:0;padding:0;background:#e9ede6;font-family:'Cairo','Segoe UI',Tahoma,Arial,sans-serif;color:#191d17;">
<table role="presentation" width="100%" cellpadding="0" cellspacing="0" dir="rtl" style="background:#e9ede6;">
<tr><td align="center" style="padding:28px 12px;">
<table role="presentation" width="640" cellpadding="0" cellspacing="0" dir="rtl" style="width:100%;max-width:640px;background:#ffffff;border:1px solid #dde2d8;border-radius:14px;overflow:hidden;">

<tr><td style="background:#f7f9f3;border-bottom:1px solid #dde2d8;padding:10px 28px;">
<table role="presentation" width="100%" cellpadding="0" cellspacing="0" dir="rtl"><tr>
<td align="right" valign="middle">
<table role="presentation" cellpadding="0" cellspacing="0" dir="rtl"><tr>
<td valign="middle"><img src="{{.LogoURL}}" width="44" height="44" alt="" style="display:block;border:0;border-radius:12px;"></td>
<td valign="middle" style="padding-right:12px;">
<div style="font-size:19px;font-weight:700;line-height:24px;color:#191d17;">تسهيل</div>
<div style="font-size:10px;line-height:14px;color:#596054;">منصة مشاركة البيانات</div>
</td>
</tr></table>
</td>
<td align="left" valign="middle" style="font-size:12px;font-weight:500;color:#596054;">استعادة كلمة المرور</td>
</tr></table>
</td></tr>

<tr><td align="right" dir="rtl" style="padding:36px 36px 8px 36px;">
<img src="{{.LockURL}}" width="66" height="66" alt="" style="display:block;border:0;border-radius:20px;margin:0 0 20px 0;">
<div style="font-size:14px;line-height:22px;color:#596054;">مرحباً،</div>
<h1 style="margin:6px 0 12px 0;font-size:26px;line-height:36px;font-weight:700;color:#191d17;">طلبت تعيين كلمة مرور جديدة</h1>
<p style="margin:0;font-size:15px;line-height:26px;color:#596054;">تلقينا طلباً لإعادة تعيين كلمة المرور الخاصة بحسابك على منصة تسهيل. اضغط على الزر التالي لإنشاء كلمة مرور جديدة.</p>
</td></tr>

<tr><td align="right" dir="rtl" style="padding:20px 36px 4px 36px;">
<table role="presentation" cellpadding="0" cellspacing="0" dir="rtl"><tr>
<td align="center" bgcolor="#426834" style="background:#426834;border-radius:9px;">
<a class="btn" href="{{.Link}}" style="display:block;min-width:240px;padding:16px 32px;font-size:15px;line-height:22px;font-weight:700;color:#ffffff;text-decoration:none;text-align:center;">تعيين كلمة مرور جديدة</a>
</td>
</tr></table>
</td></tr>

<tr><td align="right" dir="rtl" style="padding:12px 36px 0 36px;">
<p style="margin:0;font-size:12px;line-height:20px;color:#6b7280;">إذا لم يعمل الزر، انسخ الرابط التالي والصقه في المتصفح:</p>
<p dir="ltr" align="left" style="margin:0;font-size:12px;line-height:20px;color:#6b7280;">If the button doesn't work, copy and paste this link into your browser:</p>
<p dir="ltr" align="left" style="margin:2px 0 0 0;font-size:12px;line-height:18px;color:#6b7280;word-break:break-all;overflow-wrap:anywhere;"><a href="{{.Link}}" style="color:#6b7280;text-decoration:underline;word-break:break-all;overflow-wrap:anywhere;">{{.Link}}</a></p>
</td></tr>

<tr><td align="right" dir="rtl" style="padding:20px 36px 0 36px;">
<p style="margin:0;font-size:13px;line-height:22px;font-weight:500;color:#596054;">هذا الرابط صالح لمدة {{.Minutes}} دقيقة فقط، ويمكن استخدامه مرة واحدة.</p>
</td></tr>

<tr><td style="padding:16px 36px 8px 36px;">
<table role="presentation" width="100%" cellpadding="0" cellspacing="0" dir="rtl"><tr>
<td align="right" bgcolor="#f2f5eb" style="background:#f2f5eb;border-radius:10px;padding:18px 20px;">
<div style="font-size:13px;line-height:22px;font-weight:700;color:#426834;">لم تطلب تغيير كلمة المرور؟</div>
<div style="font-size:12px;line-height:20px;color:#596054;">يمكنك تجاهل هذه الرسالة بأمان. لن يتم إجراء أي تغيير على حسابك.</div>
</td>
</tr></table>
</td></tr>

<tr><td dir="ltr" align="left" style="padding:16px 36px 32px 36px;">
<p style="margin:0;font-size:13px;line-height:21px;color:#596054;"><strong style="color:#191d17;">Reset your Tashil password.</strong> We received a request to reset the password of your Tashil account. Use the button above; the link is valid for {{.Minutes}} minutes and works once. If you didn't request this, you can safely ignore this email.</p>
</td></tr>

<tr><td align="center" bgcolor="#1e3827" style="background:#1e3827;padding:24px 28px;">
<div style="font-size:13px;line-height:22px;font-weight:500;color:#ffffff;">تسهيل — بيانات مترابطة لقرارات أذكى</div>
<div style="margin-top:6px;font-size:11px;line-height:18px;color:#b9c6ba;">هذه رسالة تلقائية، يرجى عدم الرد عليها.</div>
</td></tr>

</table>
</td></tr>
</table>
</body>
</html>`))

// PasswordResetMessage builds the Arabic (RTL) + English password-reset email for link, with an
// HTML part and a plain-text part. The greeting carries no name so it reveals nothing.
func PasswordResetMessage(to, link string, ttl time.Duration) (Message, error) {
	minutes := int(ttl / time.Minute)
	base := assetBase(link)
	var html bytes.Buffer
	err := resetHTMLTemplate.Execute(&html, resetEmailData{
		Link:    link,
		Minutes: minutes,
		LogoURL: base + emailLogoPath,
		LockURL: base + emailLockPath,
	})
	if err != nil {
		return Message{}, fmt.Errorf("render reset email: %w", err)
	}
	text := fmt.Sprintf(`تسهيل — استعادة كلمة المرور

مرحباً،

طلبت تعيين كلمة مرور جديدة. تلقينا طلباً لإعادة تعيين كلمة المرور الخاصة بحسابك على منصة تسهيل.
افتح الرابط التالي لإنشاء كلمة مرور جديدة:

%[1]s

هذا الرابط صالح لمدة %[2]d دقيقة فقط، ويمكن استخدامه مرة واحدة.

لم تطلب تغيير كلمة المرور؟ يمكنك تجاهل هذه الرسالة بأمان. لن يتم إجراء أي تغيير على حسابك.

---
Reset your Tashil password

We received a request to reset the password of your Tashil account. Open the link above to choose a new one.
The link is valid for %[2]d minutes and works once.
If you didn't request this, you can safely ignore this email.

تسهيل — بيانات مترابطة لقرارات أذكى
هذه رسالة تلقائية، يرجى عدم الرد عليها.
`, link, minutes)
	return Message{To: to, Subject: ResetSubject, TextBody: text, HTMLBody: html.String()}, nil
}
