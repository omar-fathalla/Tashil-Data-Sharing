package domain

import (
	"regexp"
	"strings"
)

var tenantSlugPattern = regexp.MustCompile(`^[a-z0-9-]{3,32}$`)

// reservedTenantSlugs cannot be company slugs: the web app routes /<slug>/<page>, so a slug equal
// to a page slug or a system path would shadow it. Keep in sync with AppPageRoute.pageSlugs and
// legacySlugAliases in tashil_web/lib/features/navigation/app_page_route.dart.
var reservedTenantSlugs = map[string]bool{
	"dashboard": true, "sell-out": true, "sell-in": true, "returns": true, "ask-data": true,
	"store-matrix": true, "pricing": true, "compare": true, "trade-marketing": true, "cpfr": true,
	"upload": true, "product-master": true, "data-errors": true, "oos": true,
	"admin": true, "portal": true, "api": true, "system": true, "reset-password": true,
	"forgot-password": true,
}

// ValidateTenantSlug reports why slug cannot be a company slug ("" when it can).
func ValidateTenantSlug(slug string) string {
	if !tenantSlugPattern.MatchString(slug) {
		return "slug must be 3-32 characters of a-z, 0-9 and '-'"
	}
	if reservedTenantSlugs[slug] {
		return "slug '" + slug + "' is reserved"
	}
	return ""
}

// TenantPortalURL is the portal link of a company slug under the public web base URL.
func TenantPortalURL(baseURL, slug string) string {
	return strings.TrimRight(strings.TrimSpace(baseURL), "/") + "/portal/" + slug
}

// MinAdminPasswordLength is the shortest admin password accepted on tenant create / reset.
const MinAdminPasswordLength = 8
