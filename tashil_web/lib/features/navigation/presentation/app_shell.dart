import 'dart:ui' show SemanticsHitTestBehavior;

import 'package:flutter/material.dart';
import 'package:tashil_web/core/design/components/tashil_dialogs.dart';
import 'package:tashil_web/core/theme/m3_typography.dart';
import '../../../core/storage/session_storage.dart';
import '../app_page_route.dart';
import '../nav_catalog.dart';
import '../../../core/design/components/tashil_sheets.dart';
import '../../../core/design/tokens.dart';
import '../../../core/theme/m3_shape.dart';
import 'package:flutter/services.dart';
import '../../../../core/design/layout.dart';
import '../../../../core/network/api_client.dart';
import '../../../../core/testing/test_semantics.dart';
import '../../../../core/theme/m3_motion.dart';
import '../../../../core/widgets/app_icons.dart';
import '../../../../core/widgets/data_sharing_logo.dart';
import '../../../../core/widgets/deferred_screen_loader.dart';
import '../../data_ingestion/presentation/screens/upload_portal_screen.dart'
    deferred as upload_lib;
import '../../executive_dashboard/presentation/screens/executive_screen.dart';
import '../../oos_monitor/presentation/screens/oos_dashboard_screen.dart'
    deferred as oos_lib;
import '../../sell_out_analytics/presentation/screens/sell_in_explorer_screen.dart'
    deferred as sell_in_lib;
import '../../sell_out_analytics/presentation/screens/sell_out_explorer_screen.dart'
    deferred as sell_out_lib;
import '../../sell_in_returns/presentation/screens/sell_in_returns_screen.dart'
    deferred as returns_lib;
import '../../auth/presentation/widgets/user_profile_dialog.dart';
import '../../competitor_comparison/presentation/screens/competitor_comparison_screen.dart'
    deferred as compare_lib;
import '../../competitor_comparison/data/unit_index_repository.dart';
import '../../pricing_compliance/presentation/screens/pricing_compliance_screen.dart'
    deferred as pricing_lib;
import '../../store_benchmark/presentation/screens/store_matrix_screen.dart'
    deferred as store_matrix_lib;
import '../../cpfr_replenishment/presentation/screens/cpfr_dashboard_screen.dart'
    deferred as cpfr_lib;
import '../../product_master/presentation/screens/product_master_screen.dart'
    deferred as product_master_lib;
import '../../data_quality/presentation/screens/data_quality_screen.dart'
    deferred as data_quality_lib;
import '../../trade_marketing/presentation/screens/trade_marketing_roi_screen.dart'
    deferred as trade_roi_lib;
import 'desktop_sidebar.dart';
import 'narrow_sidebar.dart';
import 'not_found_page.dart';

/// AppShell hosts the adaptive navigation layout (Sidebar on Desktop, Rail on Medium, 5-item Bar + "More" sheet on Compact)
/// and handles top-level routing and multi-tenant branding switches.
class AppShell extends StatefulWidget {
  final ApiClient apiClient;
  final String activeTenant;
  final ValueChanged<String> onTenantChanged;
  final VoidCallback? onNavigateToAdmin;
  final VoidCallback? onLogout;

  /// Opens this route when the browser path has no page slug (widget tests
  /// and non-web). A real URL such as `/adeco/upload` still wins.
  final int? initialPageIndex;

  /// Replaces the competitor comparison data source (widget tests and screenshots).
  @visibleForTesting
  final UnitIndexRepository? compareRepository;

  const AppShell({
    super.key,
    required this.apiClient,
    required this.activeTenant,
    required this.onTenantChanged,
    this.onNavigateToAdmin,
    this.onLogout,
    this.initialPageIndex,
    this.compareRepository,
  });

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  int _selectedIndex = 0;

  /// Set when the URL has an unknown page slug. The sidebar stays
  /// visible and no destination is highlighted until the user picks
  /// a real page or taps back to Dashboard.
  String? _unknownSlug;

  @override
  void initState() {
    super.initState();
    final path = SessionStorage.currentBrowserPath();
    _unknownSlug = AppPageRoute.unknownPageSlugFromPath(path);
    if (_unknownSlug == null) {
      final slug = AppPageRoute.pageSlugFromPath(path);
      final initial = widget.initialPageIndex;
      if (slug.isEmpty &&
          initial != null &&
          initial >= 0 &&
          initial < AppPageRoute.pageSlugs.length) {
        _selectedIndex = initial;
      } else {
        _selectedIndex = AppPageRoute.indexForSlug(slug);
      }
    }
    // The Navigator may report `/` after the first frame; re-assert the
    // current page so the address bar (and the next refresh) keep it.
    // Unknown slugs are left as-is so the Not Found page stays reachable.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (_unknownSlug != null) {
        SessionStorage.replaceBrowserUrl(
          AppPageRoute.pathFor(widget.activeTenant, _unknownSlug!),
        );
        return;
      }
      SessionStorage.replaceBrowserUrl(
        AppPageRoute.pathFor(
          widget.activeTenant,
          AppPageRoute.slugForIndex(_selectedIndex),
        ),
      );
    });
  }

  /// Tab the Sell-Out explorer opens on (0 data, 2 targets).
  int _sellOutInitialTab = 0;

  void _selectPage(int index, {int sellOutTab = 0}) {
    setState(() {
      _selectedIndex = index;
      _sellOutInitialTab = sellOutTab;
      _unknownSlug = null;
    });
    SessionStorage.replaceBrowserUrl(
      AppPageRoute.pathFor(
        widget.activeTenant,
        AppPageRoute.slugForIndex(index),
      ),
    );
  }

  int? get _navHighlightIndex => _unknownSlug != null ? null : _selectedIndex;

  void _openUserProfile() {
    showTashilDialog<void>(
      context: context,
      builder: (ctx) => UserProfileDialog(
        apiClient: widget.apiClient,
        tenantSlug: widget.activeTenant,
        onLogout: widget.onLogout,
        onRoleChanged: () {
          if (mounted) {
            setState(() {});
          }
        },
      ),
    );
  }

  void _openMobileModulesSheet() {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final user = widget.apiClient.currentUser;

    showTashilBottomSheet<void>(
      context: context,
      builder: (sheetCtx) => Directionality(
        textDirection: TextDirection.rtl,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const DataSharingLogo(size: 32.0, showShadow: false),
                const SizedBox(width: TashilSpacing.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('أقسام تسهيل',
                          style: theme.textTheme.titleMedium),
                      Text(
                        ApiClient.getEnglishDisplayNameForTenant(
                            widget.activeTenant),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: TashilSpacing.md),
            const Divider(height: 1.0),
            const SizedBox(height: TashilSpacing.sm),
            ...navSectionChildren(
              itemBuilder: (dest) =>
                  _moduleSheetTile(sheetCtx, theme, colorScheme, dest),
            ),
            const SizedBox(height: TashilSpacing.sm),
            const Divider(height: 1.0),
            const SizedBox(height: TashilSpacing.sm),
            ListTile(
              dense: true,
              shape: const RoundedRectangleBorder(
                borderRadius: M3Shape.radiusMd,
              ),
              leading: const Icon(Icons.manage_accounts_rounded),
              title: Text(
                user?.fullName ?? user?.email ?? 'حسابي',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              subtitle: Text(user?.roleDisplayAr ?? 'مستخدم'),
              onTap: () {
                Navigator.pop(sheetCtx);
                _openUserProfile();
              },
            ),
            if (widget.onNavigateToAdmin != null && user?.isSuperAdmin == true)
              ListTile(
                dense: true,
                shape: const RoundedRectangleBorder(
                  borderRadius: M3Shape.radiusMd,
                ),
                leading: const Icon(Icons.admin_panel_settings_rounded),
                title: const Text('لوحة مدير النظام'),
                onTap: () {
                  Navigator.pop(sheetCtx);
                  widget.onNavigateToAdmin!();
                },
              ),
            if (widget.onLogout != null)
              TestSemantics(
                identifier: TestIds.logout,
                label: 'تسجيل الخروج',
                button: true,
                child: ListTile(
                  dense: true,
                  shape: const RoundedRectangleBorder(
                    borderRadius: M3Shape.radiusMd,
                  ),
                  leading: Icon(
                    Icons.logout_rounded,
                    color: colorScheme.error,
                  ),
                  title: Text(
                    'تسجيل الخروج',
                    style: TextStyle(color: colorScheme.error),
                  ),
                  onTap: () {
                    Navigator.pop(sheetCtx);
                    widget.onLogout!();
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _moduleSheetTile(
    BuildContext sheetCtx,
    ThemeData theme,
    ColorScheme colorScheme,
    AppNavItem dest,
  ) {
    final isSelected = _selectedIndex == dest.routeIndex;
    final navId = TestIds.navIdForIndex(dest.routeIndex);
    // Compact bottom bar already owns Dashboard / Sell-Out /
    // Pricing / OOS ids — only tag destinations missing there
    // (notably Sell-In / Returns) so each nav-* id stays unique in the tree.
    const primaryCompactIndexes = {0, 1, 4, 6};
    final attachNavId =
        navId != null && !primaryCompactIndexes.contains(dest.routeIndex);
    Widget title = Text(
      dest.labelAr,
      style: theme.textTheme.bodyMedium?.copyWith(
        fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
        color: isSelected
            ? colorScheme.onSecondaryContainer
            : colorScheme.onSurface,
      ),
    );
    if (attachNavId) {
      title = TestSemantics.navTarget(
        identifier: navId,
        label: dest.shortLabel,
        child: title,
      );
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 4.0),
      child: ListTile(
        dense: true,
        shape: const RoundedRectangleBorder(
          borderRadius: M3Shape.radiusLg,
        ),
        tileColor:
            isSelected ? colorScheme.secondaryContainer : Colors.transparent,
        leading: Icon(
          isSelected ? dest.selectedIcon : dest.icon,
          color: isSelected
              ? colorScheme.onSecondaryContainer
              : colorScheme.onSurfaceVariant,
        ),
        title: title,
        trailing: isSelected
            ? Icon(
                Icons.check_circle_rounded,
                size: 20.0,
                color: colorScheme.primary,
              )
            : const Icon(AppIcons.chevronEnd, size: 18.0),
        onTap: () {
          Navigator.pop(sheetCtx);
          _selectPage(dest.routeIndex);
        },
      ),
    );
  }

  /// Browser tab / task-switcher title for the open page.
  String get _documentTitle {
    if (_unknownSlug == null && _selectedIndex == AppPageRoute.askDataIndex) {
      return 'اسأل بياناتك | Tashil Data Sharing';
    }
    return 'Tashil Data Sharing';
  }

  @override
  Widget build(BuildContext context) {
    return Title(
      title: _documentTitle,
      color: Theme.of(context).colorScheme.primary,
      child: _buildShell(context),
    );
  }

  Widget _buildShell(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    // Shell direction is derived from the locale (see shellTextDirectionFor).
    final shellDirection =
        shellTextDirectionFor(Localizations.maybeLocaleOf(context));

    final tenantKey = ApiClient.normalizeTenantSlug(widget.activeTenant);
    final user = widget.apiClient.currentUser;
    final roleKey =
        '${user?.role ?? 'default'}_${user?.assignedChain ?? ''}_${user?.assignedRegion ?? ''}';
    final stateKey = '${tenantKey}_$roleKey';

    // Only build the active destination; secondary screens load lazily via
    // Dart deferred libraries so they stay out of the initial main.dart.js (TDS-36).
    Widget buildSelectedScreen() {
      switch (_selectedIndex) {
        case 0:
          return ExecutiveScreen(
            key: ValueKey('exec_$stateKey'),
            apiClient: widget.apiClient,
          );
        case 1:
          return DeferredScreenLoader(
            key: ValueKey('sellout_$stateKey'),
            libraryKey: 'sell_out_explorer',
            loadLibrary: sell_out_lib.loadLibrary,
            builder: (_) => sell_out_lib.SellOutExplorerScreen(
              apiClient: widget.apiClient,
              initialTab: _sellOutInitialTab,
            ),
          );
        case 2:
          return DeferredScreenLoader(
            key: ValueKey('sellin_$stateKey'),
            libraryKey: 'sell_in_explorer',
            loadLibrary: sell_in_lib.loadLibrary,
            builder: (_) => sell_in_lib.SellInExplorerScreen(
              apiClient: widget.apiClient,
              onOpenSellOutTargets: () => _selectPage(1, sellOutTab: 2),
            ),
          );
        case 3:
          return DeferredScreenLoader(
            key: ValueKey('returns_$stateKey'),
            libraryKey: 'sell_in_returns',
            loadLibrary: returns_lib.loadLibrary,
            builder: (_) => returns_lib.SellInReturnsScreen(
              apiClient: widget.apiClient,
            ),
          );
        case 4:
          return DeferredScreenLoader(
            key: ValueKey('oos_$stateKey'),
            libraryKey: 'oos_dashboard',
            loadLibrary: oos_lib.loadLibrary,
            builder: (_) => oos_lib.OOSDashboardScreen(
              apiClient: widget.apiClient,
            ),
          );
        case 5:
          return DeferredScreenLoader(
            key: ValueKey('matrix_$stateKey'),
            libraryKey: 'store_matrix',
            loadLibrary: store_matrix_lib.loadLibrary,
            builder: (_) => store_matrix_lib.StoreMatrixScreen(
              apiClient: widget.apiClient,
            ),
          );
        case 6:
          return DeferredScreenLoader(
            key: ValueKey('pricing_$stateKey'),
            libraryKey: 'pricing_compliance',
            loadLibrary: pricing_lib.loadLibrary,
            builder: (_) => pricing_lib.PricingComplianceScreen(
              apiClient: widget.apiClient,
            ),
          );
        case 7:
          return DeferredScreenLoader(
            key: ValueKey('compare_$stateKey'),
            libraryKey: 'competitor_comparison',
            loadLibrary: compare_lib.loadLibrary,
            builder: (_) => compare_lib.CompetitorComparisonScreen(
              apiClient: widget.apiClient,
              repository: widget.compareRepository,
            ),
          );
        case 8:
          return DeferredScreenLoader(
            key: ValueKey('trade_roi_$stateKey'),
            libraryKey: 'trade_marketing_roi',
            loadLibrary: trade_roi_lib.loadLibrary,
            builder: (_) => trade_roi_lib.TradeMarketingRoiScreen(
              apiClient: widget.apiClient,
            ),
          );
        case 9:
          return DeferredScreenLoader(
            key: ValueKey('cpfr_$stateKey'),
            libraryKey: 'cpfr_dashboard',
            loadLibrary: cpfr_lib.loadLibrary,
            builder: (_) => cpfr_lib.CPFRDashboardScreen(
              apiClient: widget.apiClient,
              onOpenUpload: () => _selectPage(10),
            ),
          );
        case 10:
          return DeferredScreenLoader(
            key: ValueKey('upload_$stateKey'),
            libraryKey: 'upload_portal',
            loadLibrary: upload_lib.loadLibrary,
            builder: (_) => upload_lib.UploadPortalScreen(
              apiClient: widget.apiClient,
            ),
          );
        case 11:
          return DeferredScreenLoader(
            key: ValueKey('product_master_$stateKey'),
            libraryKey: 'product_master',
            loadLibrary: product_master_lib.loadLibrary,
            builder: (_) => product_master_lib.ProductMasterScreen(
              apiClient: widget.apiClient,
            ),
          );
        case 12:
          return DeferredScreenLoader(
            key: ValueKey('data_quality_$stateKey'),
            libraryKey: 'data_quality',
            loadLibrary: data_quality_lib.loadLibrary,
            builder: (_) => data_quality_lib.DataQualityScreen(
              apiClient: widget.apiClient,
            ),
          );
        default:
          return ExecutiveScreen(
            key: ValueKey('exec_$stateKey'),
            apiClient: widget.apiClient,
          );
      }
    }

    // The outgoing page leaves at once and the new one fades in alone: a
    // cross-fade would keep the old page header visible over the new page.
    final currentScreen = M3FadeThroughSwitcher(
      duration: M3Motion.medium2,
      reverseDuration: Duration.zero,
      alignment: Alignment.topCenter,
      fit: StackFit.expand,
      child: KeyedSubtree(
        key: ValueKey(
          _unknownSlug != null
              ? 'nav_dest_not_found_${_unknownSlug}_$stateKey'
              : 'nav_dest_${_selectedIndex}_$stateKey',
        ),
        child: _unknownSlug != null
            ? NotFoundPage(
                attemptedSlug: _unknownSlug,
                onBackToDashboard: () => _selectPage(0),
              )
            : buildSelectedScreen(),
      ),
    );

    // Rail (>= 600dp): collapsed 96dp below 840dp, extended 240dp from 840dp
    // (guide 4.8 allows the extended rail on expanded windows, and the 13
    // destinations plus section labels only fit a 800dp-high window there). Stack (not Row): the rail is painted and hit-tested
    // above clipped content, so page overflow or web flt-semantics from
    // Pricing (etc.) cannot swallow the Compare row. Fade-through outgoing
    // pages stay IgnorePointer.
    final navMode =
        TashilLayout.of(context).navigationMode(allowExtended: true);
    if (navMode != TashilNavigationMode.bottomBar) {
      final extended = navMode == TashilNavigationMode.railExtended;
      final railWidth = extended ? DesktopSidebar.width : NarrowSidebar.width;
      return Scaffold(
        body: Directionality(
          textDirection: shellDirection,
          child: Stack(
            fit: StackFit.expand,
            children: [
              Positioned(
                left: 0,
                right: railWidth,
                top: 0,
                bottom: 0,
                child: Directionality(
                  textDirection: TextDirection.rtl,
                  child: ColoredBox(
                    color: colorScheme.surface,
                    child: ClipRect(
                      child: Align(
                        alignment: Alignment.topCenter,
                        child: currentScreen,
                      ),
                    ),
                  ),
                ),
              ),
              Positioned(
                right: 0,
                top: 0,
                bottom: 0,
                width: railWidth,
                // Opaque web flt-semantics strip (same pattern as dialogs /
                // bottom sheets): when automation forces ensureSemantics(),
                // Pricing chips near Compare's Y must not steal rail hits.
                child: Semantics(
                  container: true,
                  explicitChildNodes: true,
                  hitTestBehavior: SemanticsHitTestBehavior.opaque,
                  child: extended
                      ? DesktopSidebar(
                          selectedIndex: _navHighlightIndex ?? -1,
                          onDestinationSelected: (index) => _selectPage(index),
                          activeTenant: widget.activeTenant,
                          currentUser: widget.apiClient.currentUser,
                          tenantLogoUrl:
                              widget.apiClient.currentTenantProfile?.logoUrl,
                          onTenantChanged: widget.onTenantChanged,
                          onOpenProfile: _openUserProfile,
                          onNavigateToAdmin: widget.onNavigateToAdmin,
                          isSuperAdmin:
                              widget.apiClient.currentUser?.isSuperAdmin ==
                                  true,
                        )
                      : NarrowSidebar(
                          selectedRouteIndex: _navHighlightIndex,
                          onDestinationSelected: _selectPage,
                          activeTenant: widget.activeTenant,
                          tenantLogoUrl:
                              widget.apiClient.currentTenantProfile?.logoUrl,
                          onOpenProfile: _openUserProfile,
                          onNavigateToAdmin: widget.onNavigateToAdmin,
                          onLogout: widget.onLogout,
                          isSuperAdmin:
                              widget.apiClient.currentUser?.isSuperAdmin ==
                                  true,
                        ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    // 3. Compact Mobile Experience (< 600dp)
    // Strictly follows M3 Bottom Navigation Bar limit (5 destinations max):
    // 4 primary destinations: Dashboard (0), Sell-Out (1), Pricing (6), OOS (4)
    // + 5th dynamic 'More' destination (Sell-In, Returns, Matrix, CPFR, …).
    final activeItem = AppNavCatalog.byRoute(_selectedIndex);
    // Hidden routes (Upload) stay reachable but are not advertised on the bar.
    final bool isSecondarySelected = activeItem.showInMenu &&
        _selectedIndex != 0 &&
        _selectedIndex != 1 &&
        _selectedIndex != 6 &&
        _selectedIndex != 4;
    final int bottomNavIndex;
    if (_selectedIndex == 0) {
      bottomNavIndex = 0;
    } else if (_selectedIndex == 1) {
      bottomNavIndex = 1;
    } else if (_selectedIndex == 6) {
      bottomNavIndex = 2; // Pricing
    } else if (_selectedIndex == 4) {
      bottomNavIndex = 3; // OOS
    } else {
      bottomNavIndex = 4; // More / Secondary
    }

    return Scaffold(
      appBar: AppBar(
        backgroundColor: colorScheme.surfaceContainer,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        systemOverlayStyle: SystemUiOverlayStyle(
          statusBarColor: colorScheme.surfaceContainer,
          statusBarIconBrightness: Brightness.dark,
          systemNavigationBarColor: colorScheme.surfaceContainer,
          systemNavigationBarIconBrightness: Brightness.dark,
        ),
        automaticallyImplyLeading: false,
        titleSpacing: 0,
        title: Directionality(
          textDirection: shellDirection,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12.0),
            child: Row(
              children: [
                // Left: Logo + Tashil Data Sharing + Company Adeco in English only
                const DataSharingLogo(size: 32.0, showShadow: false),
                const SizedBox(width: TashilSpacing.sm),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'Tashil Data Sharing',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.2,
                        ),
                      ),
                      Text(
                        _getCompanyEnglishSubtitle(widget.activeTenant),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                          fontSize: M3FontSize.labelSmall,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                ),
                // Right: User Profile Icon placed to the left of the Menu Icon
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (widget.onNavigateToAdmin != null &&
                        widget.apiClient.currentUser?.isSuperAdmin == true)
                      IconButton(
                        icon: const Icon(Icons.admin_panel_settings_rounded),
                        tooltip: 'لوحة مدير النظام',
                        visualDensity: VisualDensity.compact,
                        onPressed: widget.onNavigateToAdmin,
                      ),
                    IconButton(
                      icon: const Icon(Icons.manage_accounts_rounded),
                      tooltip: 'Profile & Account',
                      visualDensity: VisualDensity.compact,
                      onPressed: _openUserProfile,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
      body: Directionality(
        textDirection: TextDirection.rtl,
        child: Container(
          color: colorScheme.surface,
          alignment: Alignment.topCenter,
          child: currentScreen,
        ),
      ),
      bottomNavigationBar: Directionality(
        textDirection: shellDirection,
        child: NavigationBar(
          backgroundColor: colorScheme.surfaceContainer,
          surfaceTintColor: Colors.transparent,
          elevation: 0,
          selectedIndex: bottomNavIndex,
          labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
          onDestinationSelected: (idx) {
            if (idx == 0) {
              _selectPage(0);
            } else if (idx == 1) {
              _selectPage(1);
            } else if (idx == 2) {
              _selectPage(6); // Pricing & Promos
            } else if (idx == 3) {
              _selectPage(4); // Ask your data
            } else {
              _openMobileModulesSheet();
            }
          },
          destinations: [
            const NavigationDestination(
              icon: Icon(Icons.dashboard_rounded),
              selectedIcon: Icon(Icons.dashboard_rounded),
              label: 'القيادة',
            ),
            // NavigationBar swaps icon ↔ selectedIcon; tag both so
            // nav-sell-out stays present in selected and unselected states.
            // Only one of the two is built at a time.
            const NavigationDestination(
              icon: TestSemantics.navTarget(
                identifier: TestIds.navSellOut,
                label: 'المبيعات',
                child: Icon(Icons.analytics_rounded),
              ),
              selectedIcon: TestSemantics.navTarget(
                identifier: TestIds.navSellOut,
                label: 'المبيعات',
                child: Icon(Icons.analytics_rounded),
              ),
              label: 'المبيعات',
            ),
            const NavigationDestination(
              icon: Icon(Icons.price_change_rounded),
              selectedIcon: Icon(Icons.price_change_rounded),
              label: 'الأسعار',
            ),
            const NavigationDestination(
              icon: Icon(Icons.auto_awesome_rounded),
              selectedIcon: Icon(Icons.auto_awesome_rounded),
              label: 'اسأل بياناتك',
            ),
            NavigationDestination(
              icon: Icon(
                isSecondarySelected ? activeItem.icon : Icons.apps_rounded,
              ),
              selectedIcon: Icon(
                isSecondarySelected
                    ? activeItem.selectedIcon
                    : Icons.apps_rounded,
              ),
              label: isSecondarySelected ? activeItem.shortLabel : 'المزيد',
            ),
          ],
        ),
      ),
    );
  }

  String _getCompanyEnglishSubtitle(String tenantSlug) {
    final clean = ApiClient.normalizeTenantSlug(tenantSlug).trim();
    if (clean.toLowerCase() == 'adeco' || clean.isEmpty) {
      return 'Company Adeco';
    }
    return 'Company ${clean[0].toUpperCase()}${clean.substring(1)}';
  }
}

/// The shell's text direction. All page content is Arabic, so the navigation
/// chrome is RTL (sidebar/rail on the start = right side) for both supported
/// locales ('ar' and the 'en' default) to stay consistent with the content.
TextDirection shellTextDirectionFor(Locale? locale) => TextDirection.rtl;
