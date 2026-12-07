package domain

import "strings"

// StoreFilterKey normalises a branch filter value or a stored branch ID/name for exact comparison
// (trimmed, case-insensitive).
func StoreFilterKey(s string) string {
	return strings.ToLower(strings.TrimSpace(s))
}

// IsAllStoreFilter is true for an empty filter and the "all branches" sentinels.
func IsAllStoreFilter(filter string) bool {
	f := StoreFilterKey(filter)
	return f == "" || f == "all" || f == "الكل" || f == "كل الفروع"
}

// StoreFilterMatches is the one branch-filter rule: a filter selects a branch by its exact ID (the
// pickers send the store ID); the exact store name is accepted for rows without a usable ID and for
// free-text callers. There is no substring match in either direction, so "سموحة" never pulls in
// "سموحة ميني" and an ID such as "2" never matches every ID that contains a 2. An empty or "all"
// filter matches every row.
func StoreFilterMatches(filter, storeID, storeName string) bool {
	if IsAllStoreFilter(filter) {
		return true
	}
	f := StoreFilterKey(filter)
	return StoreFilterKey(storeID) == f || StoreFilterKey(storeName) == f
}

func normalizedFilter(s string) string { return strings.ToLower(strings.TrimSpace(s)) }

// StoreScope resolves a target's free-text branch scope ("الرحاب", "الإسكندرية") against the stores
// that exist. When the text is exactly one store's ID or name it selects that store only (so a
// target on "سموحة" never absorbs "سموحة ميني"); otherwise it is an area label and keeps matching
// every store whose name or ID contains it.
type StoreScope struct {
	key   string
	exact bool
}

// NewStoreScope builds the scope; hasExact reports whether any known store has exactly this ID or
// name (it is only called for a non-empty scope).
func NewStoreScope(filter string, hasExact func(key string) bool) StoreScope {
	if IsAllStoreFilter(filter) {
		return StoreScope{}
	}
	k := StoreFilterKey(filter)
	return StoreScope{key: k, exact: hasExact != nil && hasExact(k)}
}

// Active is true when the scope restricts anything.
func (s StoreScope) Active() bool { return s.key != "" }

// Matches reports whether a store (ID and name) is inside the scope.
func (s StoreScope) Matches(storeID, storeName string) bool {
	if s.key == "" {
		return true
	}
	if StoreFilterKey(storeID) == s.key || StoreFilterKey(storeName) == s.key {
		return true
	}
	if s.exact {
		return false
	}
	return strings.Contains(StoreFilterKey(storeName), s.key) || strings.Contains(StoreFilterKey(storeID), s.key)
}
