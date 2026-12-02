/// Maps AppShell page indexes to URL path segments so a browser refresh
/// keeps the user on the same page, e.g. `/adeco/sell-in`.
class AppPageRoute {
  AppPageRoute._();

  /// True for `/`, empty path, or `/index.html` — the site root entry.
  /// Root must show company login (or redirect a valid session to the
  /// tenant portal); it must never resolve to a blank route.
  static bool isBareRoot(String path) {
    final p = path.trim().toLowerCase();
    return p.isEmpty || p == '/' || p == '/index.html';
  }

  static const List<String> pageSlugs = [
    'dashboard',
    'sell-out',
    'sell-in',
    'returns',
    'ask-data',
    'store-matrix',
    'pricing',
    'compare',
    'trade-marketing',
    'cpfr',
    'upload',
    'product-master',
    'data-errors',
  ];

  /// Shell index of the "ask your data" chat page.
  static const int askDataIndex = 4;

  /// Retired page slugs that still resolve, mapped to their current slug.
  /// `/adeco/oos` (the old OOS Monitor URL) opens `/adeco/ask-data`; the
  /// shell then rewrites the address bar to the new slug.
  static const Map<String, String> legacySlugAliases = {
    'oos': 'ask-data',
  };

  static String _canonicalSlug(String slug) => legacySlugAliases[slug] ?? slug;

  /// Page slug for [index]; empty for the Dashboard (index 0) or unknown.
  static String slugForIndex(int index) {
    if (index <= 0 || index >= pageSlugs.length) return '';
    return pageSlugs[index];
  }

  /// Page index for [slug], or 0 (Dashboard) when unknown.
  static int indexForSlug(String? slug) {
    final s = _canonicalSlug((slug ?? '').trim().toLowerCase());
    if (s.isEmpty) return 0;
    final i = pageSlugs.indexOf(s);
    return i < 0 ? 0 : i;
  }

  /// Path segments after stripping a leading `/portal/` prefix.
  static List<String> _segments(String path) {
    final segments = path
        .toLowerCase()
        .split('/')
        .where((s) => s.trim().isNotEmpty)
        .toList();
    if (segments.isNotEmpty && segments.first == 'portal') {
      segments.removeAt(0);
    }
    return segments;
  }

  /// Extracts the page slug from a URL path like `/adeco/sell-in` or
  /// `/portal/adeco/sell-in`. Returns '' when there is none or the
  /// segment is not a known page (see [unknownPageSlugFromPath]).
  static String pageSlugFromPath(String path) {
    final segments = _segments(path);
    if (segments.length < 2) return '';
    final candidate = _canonicalSlug(segments[1].trim());
    return pageSlugs.contains(candidate) ? candidate : '';
  }

  /// The unknown page segment of `/{tenant}/{slug}` (or `/portal/...`),
  /// or null when the path has no page or the page is a known slug.
  /// `/adeco` and `/adeco/` are valid Dashboard URLs, not unknown.
  static String? unknownPageSlugFromPath(String path) {
    final segments = _segments(path);
    if (segments.length < 2) return null;
    final candidate = segments[1].trim();
    if (candidate.isEmpty || pageSlugs.contains(_canonicalSlug(candidate))) {
      return null;
    }
    return candidate;
  }

  /// Known page slug, or the unknown segment if present, so a refresh
  /// or a post-login redirect can keep `/adeco/nope` on the Not Found
  /// page instead of silently rewriting to Dashboard.
  static String slugToPreserveFromPath(String path) {
    return unknownPageSlugFromPath(path) ?? pageSlugFromPath(path);
  }

  /// The page slug when the FIRST path segment is itself a page, e.g. the
  /// bare `/ask-data` or the legacy `/oos`, and '' otherwise (including
  /// `/adeco/ask-data`, where the first segment is the tenant).
  ///
  /// Such a URL names no tenant: reading `ask-data` as a tenant slug would
  /// make a signed-in user hit the cross-tenant (RLS) guard. Page slugs are
  /// reserved and never tenant slugs, so this does not touch real tenants.
  static String tenantlessPageSlugFromPath(String path) {
    final segments = _segments(path);
    if (segments.length != 1) return '';
    final candidate = _canonicalSlug(segments.first.trim());
    return pageSlugs.contains(candidate) ? candidate : '';
  }

  /// Which tenant and page a site-entry URL asks for.
  ///
  /// [tenantSlug] is '' when the URL names no tenant (site root, `/index.html`,
  /// or a tenantless page URL such as `/ask-data`); the caller then falls back
  /// to the signed-in user's own tenant, or the company login.
  /// [pageSlug] is the known page to open ('' = Dashboard / unknown page).
  static ({String tenantSlug, String pageSlug}) entryFromLocation(
    String path,
    String fragment,
  ) {
    final cleanPath = path.toLowerCase().trim();
    final tenantlessPage = tenantlessPageSlugFromPath(cleanPath);
    if (tenantlessPage.isNotEmpty) {
      return (tenantSlug: '', pageSlug: tenantlessPage);
    }

    var clean = cleanPath;
    if (clean.startsWith('/portal/')) {
      clean = clean.substring('/portal/'.length);
    } else if (clean.startsWith('/')) {
      clean = clean.substring(1);
    }
    var candidate = clean.split('/').first.trim();
    if (isBareRoot(cleanPath) ||
        candidate.isEmpty ||
        candidate == 'index.html' ||
        candidate == 'favicon.png') {
      var frag = fragment.toLowerCase().trim();
      if (frag.startsWith('/portal/')) {
        frag = frag.substring('/portal/'.length);
      } else if (frag.startsWith('/')) {
        frag = frag.substring(1);
      }
      candidate = frag.split('/').first.trim();
    }
    return (
      tenantSlug: candidate,
      pageSlug: slugToPreserveFromPath(cleanPath),
    );
  }

  /// Builds the browser path for [tenant] and optional [pageSlug].
  static String pathFor(String tenant, [String pageSlug = '']) {
    final p = pageSlug.trim();
    return p.isEmpty ? '/$tenant' : '/$tenant/$p';
  }
}
