package middleware

import (
	"context"
	"strings"

	"github.com/tashil/data-sharing/backend/internal/domain"
)

// ScopeUnassigned is the scope of a chain KAM without an assigned chain, or a field supervisor
// without an assigned region. It matches no data, so a misconfigured account sees nothing instead
// of every chain or region.
const ScopeUnassigned = "__unassigned__"

// ScopeOf returns the chain and region the claims are pinned to. Empty means unscoped. Only
// chain_kam (chain) and field_supervisor (region) are scoped; every other role reads the whole tenant.
func ScopeOf(c *domain.UserClaims) (chain, region string) {
	if c == nil {
		return "", ""
	}
	switch c.Role {
	case domain.RoleChainKAM:
		chain = strings.TrimSpace(c.AssignedChain)
		if chain == "" {
			chain = ScopeUnassigned
		}
	case domain.RoleFieldSupervisor:
		region = strings.TrimSpace(c.AssignedRegion)
		if region == "" {
			region = ScopeUnassigned
		}
	}
	return chain, region
}

// ScopeFromClaims is ScopeOf for the request's effective claims. A verified super admin previewing a
// role through X-Simulated-Role / X-Assigned-* gets that role's scope; headers never widen the scope
// of anyone else (AuthMiddleware ignores them). Requests without claims (internal callers, handler
// unit tests) are unscoped.
func ScopeFromClaims(ctx context.Context) (chain, region string) {
	c, ok := GetUserClaims(ctx)
	if !ok {
		return "", ""
	}
	return ScopeOf(c)
}
