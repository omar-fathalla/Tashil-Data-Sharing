import 'package:flutter/material.dart';
import 'package:tashil_web/core/theme/m3_typography.dart';
import '../../../../core/widgets/m3_dropdown.dart';
import '../../../../core/theme/m3_shape.dart';
import '../../../../core/layout/m3_content_boundary.dart';
import '../../../../core/network/api_client.dart';
import '../../../../core/theme/m3_motion.dart';
import '../../../../core/theme/m3_spacing.dart';
import '../../../../core/utils/arabic_plural.dart';
import '../../../../core/utils/shared_display_prefix.dart';
import '../../../../core/utils/currency_formatter.dart';
import '../../../../core/theme/m3_palette.dart';
import '../../../../core/widgets/m3_button.dart';
import '../../../../core/widgets/m3_button_group.dart';
import '../../../../core/widgets/m3_chip_surface.dart';
import '../../../../core/widgets/m3_equal_height_grid.dart';
import '../../../../core/widgets/m3_search_field.dart';
import '../../../../core/widgets/m3_summary_kpi_card.dart';
import '../../../../core/widgets/m3_table_surface.dart';
import '../../../../core/widgets/table_scroll_container.dart';
import '../../../../core/data/data_refresh_mixin.dart';
import '../../../oos_chat/data/oos_chat_repository.dart';
import '../../../oos_chat/presentation/oos_chat_workspace.dart';

/// OOSDashboardScreen provides real-time alerting for out-of-stock items across retail chains,
/// powered by Gemini AI Root-Cause Intelligence and Brand/Branch breakdown analytics.
class OOSDashboardScreen extends StatefulWidget {
  final ApiClient apiClient;

  const OOSDashboardScreen({
    super.key,
    required this.apiClient,
  });

  @override
  State<OOSDashboardScreen> createState() => _OOSDashboardScreenState();
}

class _OOSDashboardScreenState extends State<OOSDashboardScreen>
    with DataRefreshMixin<OOSDashboardScreen> {
  @override
  void onBackendDataChanged() {
    _loadAlerts();
  }

  bool isLoading = true;

  /// True after a successful executive-KPI fetch (never invent OSA% / 0).
  bool _hasExecutiveKpis = false;

  /// True after a successful OOS monitor fetch (never invent 0 ج.م loss).
  bool _hasMonitorReport = false;
  List<OOSAlertModel> alerts = [];
  double osaRatePct = 0;
  double oosRatePct = 0;

  // Filter States
  String _selectedBrand = 'الكل';
  String _selectedBranch = 'الكل';
  String _selectedSeverity = 'الكل';
  String _searchQuery = '';
  final TextEditingController _searchController = TextEditingController();

  // UI States
  int _selectedViewMode = 0; // 0: Alert Cards, 1: Branch Matrix

  late final OosChatRepository _chatRepository =
      HttpOosChatRepository(widget.apiClient);

  late String _lastTenantId;
  String? _lastRole;
  String? _lastAssignedChain;

  @override
  void initState() {
    super.initState();
    _lastTenantId = widget.apiClient.tenantId;
    _lastRole = widget.apiClient.currentUser?.role;
    _lastAssignedChain = widget.apiClient.currentUser?.assignedChain;
    _loadAlerts();
  }

  @override
  void didUpdateWidget(covariant OOSDashboardScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.apiClient != widget.apiClient ||
        _lastTenantId != widget.apiClient.tenantId ||
        _lastRole != widget.apiClient.currentUser?.role ||
        _lastAssignedChain != widget.apiClient.currentUser?.assignedChain) {
      _lastTenantId = widget.apiClient.tenantId;
      _lastRole = widget.apiClient.currentUser?.role;
      _lastAssignedChain = widget.apiClient.currentUser?.assignedChain;
      _loadAlerts();
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadAlerts() async {
    setState(() => isLoading = true);
    try {
      final results = await Future.wait([
        widget.apiClient.getOOSMonitorReport(),
        widget.apiClient.getExecutiveKPIs(),
      ]);
      final report = results[0] as OOSMonitorResponseModel;
      final kpis = results[1] as ExecutiveKPIsModel;
      if (mounted) {
        setState(() {
          alerts = report.alerts;
          osaRatePct = kpis.osaRatePct;
          oosRatePct = kpis.oosRatePct;
          _hasExecutiveKpis = true;
          _hasMonitorReport = true;
          isLoading = false;
        });
      }
    } catch (e) {
      debugPrint('[OOSDashboardScreen] Error loading OOS report: $e');
      if (mounted) {
        setState(() {
          _hasExecutiveKpis = false;
          _hasMonitorReport = false;
          alerts = [];
          isLoading = false;
        });
      }
    }
  }

  List<String> get _availableBrands {
    final set = <String>{};
    for (final a in alerts) {
      if (a.brand.trim().isNotEmpty) {
        set.add(a.brand.trim());
      }
    }
    final sorted = set.toList()..sort();
    return ['الكل', ...sorted];
  }

  List<String> get _availableBranches {
    final set = <String>{};
    for (final a in alerts) {
      final name = a.storeName.isNotEmpty ? a.storeName : a.storeId;
      if (name.trim().isNotEmpty) {
        set.add(name.trim());
      }
    }
    final sorted = set.toList()..sort();
    return ['الكل', ...sorted];
  }

  Map<String, String> get _branchDisplay {
    final names = <String>{
      for (final a in alerts)
        if ((a.storeName.isNotEmpty ? a.storeName : a.storeId)
            .trim()
            .isNotEmpty)
          (a.storeName.isNotEmpty ? a.storeName : a.storeId).trim(),
    };
    return displayNamesWithoutSharedPrefix(names);
  }

  String _displayBranch(String raw) {
    if (raw.isEmpty || raw == 'الكل' || raw == '—') return raw;
    return _branchDisplay[raw] ?? raw;
  }

  List<OOSAlertModel> get _filteredAlerts {
    return alerts.where((a) {
      if (_selectedBrand != 'الكل') {
        final matchesBrand =
            a.brand.toLowerCase().contains(_selectedBrand.toLowerCase()) ||
                _selectedBrand.toLowerCase().contains(a.brand.toLowerCase());
        if (!matchesBrand) return false;
      }
      if (_selectedBranch != 'الكل') {
        final bName = a.storeName.isNotEmpty ? a.storeName : a.storeId;
        if (!bName.contains(_selectedBranch) &&
            !_selectedBranch.contains(bName)) {
          return false;
        }
      }
      if (_selectedSeverity != 'الكل') {
        if (_selectedSeverity == 'حرج جداً' && a.severity != 'critical') {
          return false;
        }
        if (_selectedSeverity == 'أولوية مرتفعة' &&
            a.severity != 'high' &&
            a.severity != 'critical') {
          return false;
        }
      }
      if (_searchQuery.trim().isNotEmpty) {
        final match = ApiClient.matchesProductSearch(
          _searchQuery,
          itemCode: a.itemCode,
          barcode: a.barcode,
          skuName: a.skuName,
          brand: a.brand,
          storeName: a.storeName,
        );
        if (!match) return false;
      }
      return true;
    }).toList();
  }

  List<String> get _branchesMissingSelectedBrand {
    if (_selectedBrand == 'الكل') return [];
    final set = <String>{};
    for (final a in alerts) {
      final matchesBrand =
          a.brand.toLowerCase().contains(_selectedBrand.toLowerCase()) ||
              _selectedBrand.toLowerCase().contains(a.brand.toLowerCase());
      if (matchesBrand) {
        final name = a.storeName.isNotEmpty ? a.storeName : a.storeId;
        if (name.isNotEmpty) set.add(name);
      }
    }
    return set.toList();
  }

  double get _selectedBrandTotalLostCost {
    if (_selectedBrand == 'الكل') return 0.0;
    return alerts.where((a) {
      return a.brand.toLowerCase().contains(_selectedBrand.toLowerCase()) ||
          _selectedBrand.toLowerCase().contains(a.brand.toLowerCase());
    }).fold<double>(0.0, (sum, a) => sum + a.estimatedLostDailyCost);
  }

  Map<String, List<OOSAlertModel>> get _branchGroupedAlerts {
    final map = <String, List<OOSAlertModel>>{};
    for (final a in _filteredAlerts) {
      final bName = a.storeName.isNotEmpty ? a.storeName : a.storeId;
      map.putIfAbsent(bName, () => []).add(a);
    }
    return map;
  }

  @override
  Widget build(BuildContext context) {
    final isCompact = MediaQuery.sizeOf(context).width < 768.0;

    final filtered = _filteredAlerts;
    final totalLostCost =
        filtered.fold<double>(0.0, (sum, a) => sum + a.estimatedLostDailyCost);
    final criticalCount =
        filtered.where((a) => a.severity == 'critical').length;

    final impactedBranchesSet = <String>{};
    for (final a in filtered) {
      final name = a.storeName.isNotEmpty ? a.storeName : a.storeId;
      if (name.isNotEmpty) impactedBranchesSet.add(name);
    }

    return SingleChildScrollView(
      padding: isCompact ? M3Spacing.pSm : M3Spacing.pMd,
      child: M3ContentBoundary(
        maxWidth: 1440.0,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Page Header (MD3 Standard) — same titleEn / subtitleAr as Errors / Returns.
            M3PageHeader(
              titleEn: 'OOS Monitor',
              subtitleAr: 'مراقب النواقص',
              description:
                  'اسأل بياناتك بالعربي وتابع تنبيهات النواقص المباشرة',
              actions: M3ButtonGroup(
                items: [
                  M3GroupItem(
                    label: 'تحديث البيانات',
                    icon: Icons.refresh_rounded,
                    kind: M3GroupItemKind.tonal,
                    onPressed: isLoading ? null : _loadAlerts,
                  ),
                ],
              ),
            ),

            M3Spacing.gapMD,

            OosChatWorkspace(
              key: const ValueKey('oos_chat'),
              repository: _chatRepository,
            ),

            M3Spacing.gapMD,

            // Executive KPI Cards (Symmetrical Grid / Row)
            _buildExecutiveKPICards(
              context: context,
              totalLostCost: totalLostCost,
              criticalCount: criticalCount,
              impactedBranchesCount: impactedBranchesSet.length,
              totalFilteredSKUs: filtered.length,
              isCompact: isCompact,
            ),

            M3Spacing.gapMD,

            // Brand Missing-in-Branches Dedicated Banner (User specific requirement)
            if (_selectedBrand != 'الكل')
              _buildBrandMissingBranchesBanner(context),

            if (_selectedBrand != 'الكل') M3Spacing.gapMD,

            // Filters & View Mode Toolbar
            _buildFilterToolbar(context, isCompact),

            M3Spacing.gapMD,

            // Quick Brand Filter Chips
            _buildBrandQuickChips(context),

            M3Spacing.gapMD,

            // View Content (Cards vs Branch Matrix)
            M3FadeThroughSwitcher(
              duration: M3Motion.medium1,
              child: isLoading
                  ? const Center(
                      key: ValueKey('oos_loading'),
                      child: Padding(
                        padding: EdgeInsets.all(40.0),
                        child: CircularProgressIndicator(),
                      ),
                    )
                  : filtered.isEmpty
                      ? _buildEmptyState(context)
                      : _selectedViewMode == 0
                          ? _buildAlertCardsList(context, filtered, isCompact)
                          : _buildBranchMatrixList(context, isCompact),
            ),
          ],
        ),
      ),
    );
  }

  /// Executive KPI cards — shared [M3SummaryKpiCard] (Sell-Out geometry).
  /// Values stay on one line (compact EGP / arabic plural), like Sell-Out.
  Widget _buildExecutiveKPICards({
    required BuildContext context,
    required double totalLostCost,
    required int criticalCount,
    required int impactedBranchesCount,
    required int totalFilteredSKUs,
    required bool isCompact,
  }) {
    final colorScheme = Theme.of(context).colorScheme;
    final osaAvailable = _hasExecutiveKpis;
    final lossAvailable = _hasMonitorReport;
    return LayoutBuilder(
      builder: (context, constraints) {
        // Even fill: 5 cards → 3+2 (not a lonely 4+1). Keep 3+2 rather than
        // 5-across so long single-line Arabic titles stay uncut at ≤1024.
        final columns = M3KpiGridColumns.forWidthAndCount(
          constraints.maxWidth,
          5,
        );
        return M3EqualHeightGrid(
          key: const ValueKey('oos_kpi_grid'),
          columns: columns,
          spacing: M3Spacing.sm,
          runSpacing: M3Spacing.sm,
          children: [
            M3SummaryKpiCard(
              key: const ValueKey('osa_summary_card'),
              title: 'نسبة التوافر OSA%',
              titleTooltip: 'مؤشر التوافر على الرفوف OSA%',
              titleMaxLines: 1,
              subtitleMaxLines: 1,
              isLoading: isLoading && !osaAvailable,
              value: osaAvailable ? '${osaRatePct.toStringAsFixed(1)}%' : '—',
              subtitle: osaAvailable
                  ? 'كفاءة التوافر الفعلي عبر الفروع النشطة'
                  : 'لا توجد بيانات للتوافر',
              icon: Icons.fact_check_rounded,
              color: colorScheme.primary,
              valueKey: const ValueKey('kpi_value_OSA'),
              subtitleKey: const ValueKey('kpi_subtitle_OSA'),
            ),
            M3SummaryKpiCard(
              key: const ValueKey('kpi_card_Total OOS SKUs'),
              title: 'الأصناف المنعدمة',
              titleTooltip: 'إجمالي الأصناف المنعدمة',
              titleMaxLines: 1,
              subtitleMaxLines: 1,
              isLoading: isLoading && !lossAvailable,
              value: lossAvailable ? countSku(totalFilteredSKUs) : '—',
              subtitle: !lossAvailable
                  ? 'لا توجد بيانات للنواقص'
                  : (criticalCount == 0
                      ? 'لا توجد أصناف حرجة'
                      : '${countSku(criticalCount)} ذات خطورة حرجة'),
              icon: Icons.inventory_2_rounded,
              color: colorScheme.error,
              valueKey: const ValueKey('kpi_value_Total OOS SKUs'),
              subtitleKey: const ValueKey('kpi_subtitle_Total OOS SKUs'),
            ),
            M3SummaryKpiCard(
              key: const ValueKey('kpi_card_Impacted Branches'),
              title: 'الفروع المتأثرة',
              titleTooltip: 'الفروع المتأثرة بالنواقص',
              titleMaxLines: 1,
              subtitleMaxLines: 1,
              isLoading: isLoading && !lossAvailable,
              value: lossAvailable ? countBranches(impactedBranchesCount) : '—',
              subtitle: lossAvailable
                  ? 'فروع وهايبر ماركت بها عجز على الرف'
                  : 'لا توجد بيانات للفروع',
              icon: Icons.store_rounded,
              color: colorScheme.tertiary,
              valueKey: const ValueKey('kpi_value_Impacted Branches'),
              subtitleKey: const ValueKey('kpi_subtitle_Impacted Branches'),
            ),
            M3SummaryKpiCard(
              key: const ValueKey('kpi_card_Daily Lost Revenue'),
              title: 'الخسارة اليومية',
              titleTooltip: 'الخسارة اليومية المقدرة',
              titleMaxLines: 1,
              subtitleMaxLines: 1,
              isLoading: isLoading && !lossAvailable,
              value: lossAvailable
                  ? CurrencyFormatter.formatCompactEGP(totalLostCost)
                  : '—',
              subtitle: lossAvailable
                  ? 'فاقد مبيعات يومي بسبب نفاد المخزون'
                  : 'لا توجد بيانات للفاقد',
              icon: Icons.trending_down_rounded,
              color: colorScheme.error,
              valueKey: const ValueKey('kpi_value_Daily Lost Revenue'),
              subtitleKey: const ValueKey('kpi_subtitle_Daily Lost Revenue'),
            ),
            M3SummaryKpiCard(
              key: const ValueKey('kpi_card_Monthly Projected Loss'),
              title: 'الخسارة الشهرية',
              titleTooltip: 'الخسارة الشهرية المتوقعة',
              titleMaxLines: 1,
              subtitleMaxLines: 1,
              isLoading: isLoading && !lossAvailable,
              value: lossAvailable
                  ? CurrencyFormatter.formatCompactEGP(totalLostCost * 30.0)
                  : '—',
              subtitle: lossAvailable
                  ? 'تقدير الفاقد الشهري في حال تأخر التوريد'
                  : 'لا توجد بيانات للفاقد',
              icon: Icons.calendar_month_rounded,
              color: colorScheme.onSurfaceVariant,
              valueKey: const ValueKey('kpi_value_Monthly Projected Loss'),
              subtitleKey:
                  const ValueKey('kpi_subtitle_Monthly Projected Loss'),
            ),
          ],
        );
      },
    );
  }

  /// Dedicated Brand Missing-in-Branches Operational Banner (Direct user request)
  Widget _buildBrandMissingBranchesBanner(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final branches = _branchesMissingSelectedBrand;
    final lostCost = _selectedBrandTotalLostCost;

    return Container(
      padding: const EdgeInsets.all(16.0),
      decoration: BoxDecoration(
        color: colorScheme.errorContainer.withValues(alpha: 0.35),
        borderRadius: M3Shape.radiusLg,
        border: Border.all(
            color: colorScheme.error.withValues(alpha: 0.4), width: 1.2),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8.0),
                decoration: BoxDecoration(
                  color: colorScheme.error,
                  shape: BoxShape.circle,
                ),
                child: Icon(Icons.storefront_rounded,
                    color: colorScheme.onError, size: 20.0),
              ),
              const SizedBox(width: 10.0),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'تحليل انعدام الماركة: ماركة "$_selectedBrand"',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                        color: colorScheme.onErrorContainer,
                      ),
                    ),
                    const SizedBox(height: 2.0),
                    Text(
                      'منعدمة حالياً في ${branches.length} فروع • إجمالي الفاقد اليومي المقدر: ${CurrencyFormatter.formatEGP(lostCost)} يومياً',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colorScheme.onErrorContainer
                            .withValues(alpha: 0.85),
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12.0),
          Text(
            'قائمة الفروع التي تعاني من انعدام ماركة $_selectedBrand:',
            style: theme.textTheme.labelMedium?.copyWith(
              fontWeight: FontWeight.bold,
              color: colorScheme.onErrorContainer,
            ),
          ),
          const SizedBox(height: 8.0),
          Wrap(
            spacing: M3Spacing.xs,
            runSpacing: M3Spacing.xs,
            children: branches.map((bName) {
              return M3ChipSurface(
                color: colorScheme.surface,
                borderColor: colorScheme.error.withValues(alpha: 0.3),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.location_on_rounded,
                        size: 14.0, color: colorScheme.error),
                    const SizedBox(width: M3Spacing.xxs),
                    Flexible(
                      child: Text(
                        _displayBranch(bName),
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: M3FontSize.labelSmallPlus,
                          fontWeight: FontWeight.w800,
                          color: colorScheme.onSurface,
                        ),
                      ),
                    ),
                  ],
                ),
              );
            }).toList(),
          ),
        ],
      ),
    );
  }

  /// Filter Toolbar (Search + Brand dropdown + Branch dropdown + Severity + View Mode)
  Widget _buildFilterToolbar(BuildContext context, bool isCompact) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Card(
      elevation: 0,
      color: colorScheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: M3Shape.radiusLg,
        side: BorderSide(
            color: colorScheme.outlineVariant.withValues(alpha: 0.5)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12.0),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final isNarrow = constraints.maxWidth < 1100.0;

            const searchHint =
                'بحث بالصنف أو الكرتونة أو الباركود أو اسم الفرع...';
            final searchField = M3SearchFieldWidth(
              hintText: searchHint,
              child: TextField(
                controller: _searchController,
                onChanged: (val) => setState(() => _searchQuery = val),
                decoration: InputDecoration(
                  hintText: searchHint,
                  hintStyle: TextStyle(
                      fontSize: M3FontSize.labelMediumPlus,
                      color:
                          colorScheme.onSurfaceVariant.withValues(alpha: 0.6)),
                  prefixIcon: const Icon(Icons.search_rounded, size: 20.0),
                  suffixIcon: _searchQuery.isNotEmpty
                      ? IconButton(
                          icon: const Icon(Icons.clear_rounded, size: 18.0),
                          onPressed: () {
                            _searchController.clear();
                            setState(() => _searchQuery = '');
                          },
                        )
                      : null,
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(
                      horizontal: 12.0, vertical: 10.0),
                  border:
                      const OutlineInputBorder(borderRadius: M3Shape.radiusSm),
                ),
              ),
            );

            final brandDropdown = M3Dropdown<String>(
              value: _availableBrands.contains(_selectedBrand)
                  ? _selectedBrand
                  : 'الكل',
              label: 'الماركة (Brand)',
              expand: true,
              fitOptions: true,
              options: m3OptionsFromMenuItems<String>(_availableBrands.map((b) {
                return DropdownMenuItem<String>(
                  value: b,
                  child: Text(
                    b,
                    style: const TextStyle(fontSize: M3FontSize.bodySmall),
                    maxLines: 1,
                  ),
                );
              }).toList()),
              onChanged: m3Legacy<String>((val) {
                if (val != null) setState(() => _selectedBrand = val);
              }),
            );

            final branchDropdown = M3Dropdown<String>(
              value: _availableBranches.contains(_selectedBranch)
                  ? _selectedBranch
                  : 'الكل',
              label: 'الفرع (Branch)',
              expand: true,
              fitOptions: true,
              options:
                  m3OptionsFromMenuItems<String>(_availableBranches.map((b) {
                return DropdownMenuItem<String>(
                  value: b,
                  child: Text(
                    _displayBranch(b),
                    style: const TextStyle(fontSize: M3FontSize.bodySmall),
                    maxLines: 1,
                  ),
                );
              }).toList()),
              onChanged: m3Legacy<String>((val) {
                if (val != null) setState(() => _selectedBranch = val);
              }),
            );

            final severityDropdown = M3Dropdown<String>(
              value: _selectedSeverity,
              label: 'مستوى الخطورة',
              expand: true,
              fitOptions: true,
              options: m3OptionsFromMenuItems<String>([
                const DropdownMenuItem(
                    value: 'الكل',
                    child: Text('الكل',
                        style: TextStyle(fontSize: M3FontSize.bodySmall))),
                DropdownMenuItem(
                  value: 'حرج جداً',
                  child: Text(
                    'حرج جداً',
                    style: TextStyle(
                      fontSize: M3FontSize.bodySmall,
                      color: colorScheme.error,
                    ),
                  ),
                ),
                const DropdownMenuItem(
                  value: 'أولوية مرتفعة',
                  child: Text(
                    'أولوية مرتفعة',
                    style: TextStyle(
                      fontSize: M3FontSize.bodySmall,
                      color: M3Palette.warning,
                    ),
                  ),
                ),
              ]),
              onChanged: m3Legacy<String>((val) {
                if (val != null) setState(() => _selectedSeverity = val);
              }),
            );

            final resetButton = (_selectedBrand != 'الكل' ||
                    _selectedBranch != 'الكل' ||
                    _selectedSeverity != 'الكل' ||
                    _searchQuery.isNotEmpty)
                ? IconButton(
                    icon: const Icon(Icons.filter_alt_off_rounded),
                    tooltip: 'إعادة تعيين الفلاتر',
                    onPressed: () {
                      _searchController.clear();
                      setState(() {
                        _selectedBrand = 'الكل';
                        _selectedBranch = 'الكل';
                        _selectedSeverity = 'الكل';
                        _searchQuery = '';
                      });
                    },
                  )
                : const SizedBox.shrink();

            return Column(
              children: [
                if (isNarrow) ...[
                  Row(
                    children: [
                      Expanded(child: searchField),
                      if (resetButton is! SizedBox) ...[
                        const SizedBox(width: 4.0),
                        resetButton,
                      ],
                    ],
                  ),
                  const SizedBox(height: 8.0),
                  Row(
                    children: [
                      Expanded(child: brandDropdown),
                      const SizedBox(width: 6.0),
                      Expanded(child: branchDropdown),
                      const SizedBox(width: 6.0),
                      Expanded(child: severityDropdown),
                    ],
                  ),
                ] else ...[
                  Row(
                    children: [
                      Expanded(flex: 3, child: searchField),
                      const SizedBox(width: 8.0),
                      Expanded(flex: 2, child: brandDropdown),
                      const SizedBox(width: 8.0),
                      Expanded(flex: 2, child: branchDropdown),
                      const SizedBox(width: 8.0),
                      Expanded(flex: 2, child: severityDropdown),
                      if (resetButton is! SizedBox) ...[
                        const SizedBox(width: 4.0),
                        resetButton,
                      ],
                    ],
                  ),
                ],
                const SizedBox(height: 10.0),
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 12.0,
                  runSpacing: 8.0,
                  children: [
                    Text(
                      'عدد النتائج المطابقة: ${countSku(_filteredAlerts.length)} منعدم',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colorScheme.onSurfaceVariant,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    SegmentedButton<int>(
                      segments: const [
                        ButtonSegment(
                          value: 0,
                          label: Text('بطاقات التنبيهات'),
                          icon: Icon(Icons.view_agenda_rounded, size: 16.0),
                        ),
                        ButtonSegment(
                          value: 1,
                          label: Text('مصفوفة الفروع والنواقص'),
                          icon: Icon(Icons.grid_view_rounded, size: 16.0),
                        ),
                      ],
                      selected: {_selectedViewMode},
                      onSelectionChanged: (set) {
                        setState(() => _selectedViewMode = set.first);
                      },
                    ),
                  ],
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  /// Quick Brand Filter Chips (Responsive Wrap)
  Widget _buildBrandQuickChips(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final brands = _availableBrands;

    return Wrap(
      spacing: M3Spacing.xs,
      runSpacing: M3Spacing.xs,
      children: brands.map((b) {
        final isSelected = _selectedBrand == b;
        int count = 0;
        if (b == 'الكل') {
          count = alerts.length;
        } else {
          count = alerts.where((a) {
            return a.brand.toLowerCase().contains(b.toLowerCase()) ||
                b.toLowerCase().contains(a.brand.toLowerCase());
          }).length;
        }

        return FilterChip(
          selected: isSelected,
          showCheckmark: false,
          visualDensity: VisualDensity.standard,
          shape: const RoundedRectangleBorder(borderRadius: M3ChipStyle.radius),
          label: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(b, maxLines: 3),
              const SizedBox(width: 8.0),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 6.0, vertical: 1.5),
                decoration: BoxDecoration(
                  color: isSelected
                      ? colorScheme.onPrimary
                      : colorScheme.surfaceContainerHighest,
                  borderRadius: M3ChipStyle.radius,
                ),
                child: Text(
                  '$count',
                  style: TextStyle(
                    fontSize: M3FontSize.tinyPlus,
                    fontWeight: FontWeight.bold,
                    color: isSelected
                        ? colorScheme.primary
                        : colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
          onSelected: (selected) {
            setState(() {
              _selectedBrand = selected ? b : 'الكل';
            });
          },
        );
      }).toList(),
    );
  }

  /// Severity palette matching Errors summary/row strips (visible at wide shells).
  (Color bg, Color fg) _severityColors(ColorScheme cs, bool critical) =>
      critical
          ? (cs.errorContainer, cs.onErrorContainer)
          : (cs.tertiaryContainer, cs.onTertiaryContainer);

  String _severityShort(bool critical) => critical ? 'حرج' : 'مرتفع';

  String _severityDescription(bool critical) => critical
      ? 'انعدام ممتد يؤثر على المبيعات اليومية'
      : 'نواقص تحتاج إعادة توريد سريع';

  /// Short chip ([M3ChipSurface]) + description underneath (TM / Errors).
  /// No in-chip icon — Errors 52-flex budget / one-line short word.
  Widget _buildShortStatus(
    BuildContext context, {
    required String short,
    required String description,
    required Color bgColor,
    required Color fgColor,
    Key? key,
    CrossAxisAlignment crossAxisAlignment = CrossAxisAlignment.start,
    Key? chipKey,
  }) {
    final colorScheme = Theme.of(context).colorScheme;
    return Column(
      key: key,
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: crossAxisAlignment,
      children: [
        UnconstrainedBox(
          child: M3ChipSurface(
            key: chipKey,
            color: bgColor,
            child: Text(
              short,
              maxLines: 1,
              softWrap: true,
              overflow: TextOverflow.clip,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: fgColor,
                fontWeight: FontWeight.w800,
                fontSize: M3FontSize.labelSmallPlus,
              ),
            ),
          ),
        ),
        const SizedBox(height: M3Spacing.xxs),
        Text(
          description,
          maxLines: 3,
          softWrap: true,
          overflow: TextOverflow.clip,
          textAlign: crossAxisAlignment == CrossAxisAlignment.center
              ? TextAlign.center
              : TextAlign.start,
          style: TextStyle(
            color: colorScheme.onSurfaceVariant,
            fontWeight: FontWeight.w600,
            fontSize: M3FontSize.bodySmall,
          ),
        ),
      ],
    );
  }

  /// 4dp start-edge strip + short severity chip (Errors row-type strip).
  Widget _buildSeverityStripCell(
    BuildContext context, {
    required String alertId,
    required bool critical,
  }) {
    final cs = Theme.of(context).colorScheme;
    final (bg, fg) = _severityColors(cs, critical);
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: M3Spacing.xxs,
        vertical: M3Spacing.xs,
      ),
      child: DecoratedBox(
        key: ValueKey('oos_row_severity_strip_$alertId'),
        decoration: BoxDecoration(
          border: BorderDirectional(
            start: BorderSide(color: bg, width: 4.0),
          ),
        ),
        child: _buildShortStatus(
          context,
          key: ValueKey('oos_severity_$alertId'),
          chipKey: ValueKey('oos_row_severity_chip_$alertId'),
          short: _severityShort(critical),
          description: _severityDescription(critical),
          bgColor: bg,
          fgColor: fg,
          crossAxisAlignment: CrossAxisAlignment.center,
        ),
      ),
    );
  }

  /// View 1: Alert Cards List
  Widget _buildAlertCardsList(
      BuildContext context, List<OOSAlertModel> list, bool isCompact) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return ListView.separated(
      key: ValueKey('oos_list_${list.length}'),
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: list.length,
      separatorBuilder: (_, __) => const SizedBox(height: M3Spacing.xs),
      itemBuilder: (context, index) {
        final alert = list[index];
        final isCritical = alert.severity == 'critical';
        final (sevBg, sevFg) = _severityColors(colorScheme, isCritical);
        final severityChip = _buildShortStatus(
          context,
          key: ValueKey('oos_severity_${alert.alertId}'),
          chipKey: ValueKey('oos_card_severity_chip_${alert.alertId}'),
          short: _severityShort(isCritical),
          description: _severityDescription(isCritical),
          bgColor: sevBg,
          fgColor: sevFg,
        );
        final brandChip = M3ChipSurface(
          color: colorScheme.primaryContainer,
          child: Text(
            alert.brand,
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: colorScheme.onPrimaryContainer,
              fontSize: M3FontSize.labelSmallPlus,
              fontWeight: FontWeight.w800,
            ),
          ),
        );

        final skuTitle = Text(
          alert.skuName,
          key: const ValueKey('oos_sku_name'),
          style: theme.textTheme.titleSmall?.copyWith(
            fontWeight: FontWeight.bold,
          ),
          maxLines: 3,
        );
        final storeLine = Text(
          'المنفذ: ${_displayBranch(alert.storeName)} (${alert.retailerChain.toUpperCase()}) • ${alert.itemCode.isNotEmpty ? "كود: ${alert.itemCode} • " : ""}الباركود: ${alert.barcode}',
          key: const ValueKey('oos_store_name'),
          style: theme.textTheme.bodySmall?.copyWith(
            color: colorScheme.onSurfaceVariant,
          ),
          maxLines: 3,
        );
        final daysLine = Text(
          '${countDay(alert.consecutiveDaysOOS)} بدون بيع',
          style: theme.textTheme.bodySmall?.copyWith(
            color: colorScheme.onSurfaceVariant,
            fontWeight: FontWeight.w600,
          ),
          maxLines: 3,
        );
        final lossLine = Text(
          '${CurrencyFormatter.formatCompactEGP(alert.estimatedLostDailyCost)} يومياً',
          style: theme.textTheme.titleSmall?.copyWith(
            color: colorScheme.error,
            fontWeight: FontWeight.bold,
          ),
          maxLines: 1,
        );

        return Card(
          elevation: 0,
          color: colorScheme.surfaceContainerLow,
          shape: RoundedRectangleBorder(
            borderRadius: M3Shape.radiusLg,
            side: BorderSide(
              color: isCritical
                  ? colorScheme.error.withValues(alpha: 0.3)
                  : colorScheme.outlineVariant.withValues(alpha: 0.5),
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: DecoratedBox(
            key: ValueKey('oos_card_severity_strip_${alert.alertId}'),
            decoration: BoxDecoration(
              border: BorderDirectional(
                start: BorderSide(color: sevBg, width: 4.0),
              ),
            ),
            child: Padding(
              padding: isCompact ? M3Spacing.pSm : M3Spacing.pMd,
              child: LayoutBuilder(
                builder: (context, itemConstraints) {
                  final isMobileCard = itemConstraints.maxWidth < 620.0;
                  final iconWell = Container(
                    padding: const EdgeInsets.all(8.0),
                    decoration: BoxDecoration(
                      color: sevBg,
                      borderRadius: M3Shape.radiusMd,
                    ),
                    child: Icon(
                      isCritical
                          ? Icons.warning_rounded
                          : Icons.info_outline_rounded,
                      color: sevFg,
                      size: 20.0,
                    ),
                  );
                  if (isMobileCard) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            iconWell,
                            const SizedBox(width: 10.0),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  skuTitle,
                                  const SizedBox(height: 8.0),
                                  Wrap(
                                    spacing: M3Spacing.xs,
                                    runSpacing: M3Spacing.xs,
                                    children: [brandChip, severityChip],
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8.0),
                        storeLine,
                        const Padding(
                          padding: EdgeInsets.symmetric(vertical: 8.0),
                          child: Divider(height: 1.0),
                        ),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Flexible(child: daysLine),
                            const SizedBox(width: 8.0),
                            Flexible(child: lossLine),
                          ],
                        ),
                      ],
                    );
                  }

                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      iconWell,
                      const SizedBox(width: 8.0),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            skuTitle,
                            const SizedBox(height: 8.0),
                            Wrap(
                              spacing: M3Spacing.xs,
                              runSpacing: M3Spacing.xs,
                              children: [brandChip, severityChip],
                            ),
                            const SizedBox(height: 8.0),
                            storeLine,
                          ],
                        ),
                      ),
                      const SizedBox(width: 12.0),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          lossLine,
                          const SizedBox(height: 4.0),
                          daysLine,
                        ],
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
        );
      },
    );
  }

  /// View 2: Branch Matrix (grouped by branch, Sell-Out table rules).
  Widget _buildBranchMatrixList(BuildContext context, bool isCompact) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final branchMap = _branchGroupedAlerts;

    return Column(
      children: branchMap.entries.map((entry) {
        final branchName = entry.key;
        final branchAlerts = entry.value;
        final branchTotalCost = branchAlerts.fold<double>(
            0.0, (s, a) => s + a.estimatedLostDailyCost);
        final distinctBrands =
            branchAlerts.map((a) => a.brand).toSet().toList();

        // Card uses `surface` so the inner M3TableSurface
        // (`surfaceContainerLow`) reads as a clear tonal table plane —
        // same Sell-Out / Errors contrast, without a second border that
        // would leave a 2dp horizontal scroll remainder at 1024.
        return Card(
          margin: const EdgeInsets.only(bottom: 16.0),
          elevation: 0,
          color: colorScheme.surface,
          shape: RoundedRectangleBorder(
            borderRadius: M3Shape.radiusLg,
            side: BorderSide(
                color: colorScheme.outlineVariant.withValues(alpha: 0.5)),
          ),
          child: Padding(
            padding: const EdgeInsets.all(16.0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8.0),
                      decoration: BoxDecoration(
                        color: colorScheme.tertiaryContainer,
                        borderRadius: M3Shape.radiusMd,
                      ),
                      child: Icon(Icons.storefront_rounded,
                          color: colorScheme.onTertiaryContainer, size: 20.0),
                    ),
                    const SizedBox(width: 10.0),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _displayBranch(branchName),
                            key: const ValueKey('oos_branch_name'),
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.bold,
                            ),
                            maxLines: 3,
                          ),
                          const SizedBox(height: 2.0),
                          Text(
                            'الماركات المتأثرة: ${distinctBrands.join(" • ")}',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: colorScheme.onSurfaceVariant,
                            ),
                            maxLines: 3,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8.0),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(
                          'إجمالي الفاقد: ${CurrencyFormatter.formatCompactEGP(branchTotalCost)} يومياً',
                          style: theme.textTheme.titleSmall?.copyWith(
                            color: colorScheme.error,
                            fontWeight: FontWeight.bold,
                          ),
                          maxLines: 2,
                        ),
                        Text(
                          countMissingInBranch(branchAlerts.length),
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colorScheme.onSurfaceVariant,
                          ),
                          maxLines: 2,
                        ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 12.0),
                const Divider(height: 1.0),
                const SizedBox(height: 8.0),
                LayoutBuilder(
                  builder: (context, tableConstraints) {
                    // Severity + product + brand + days + loss — full-width
                    // flex like Errors; severity column carries the tonal strip.
                    // Branch card already draws the outer border — tonal surface
                    // is fill-only so we do not add a second 1+1dp edge that
                    // leaves a 2dp horizontal scroll remainder at 1024.
                    const flex = <double>[1.15, 1.75, 0.8, 0.65, 0.8];
                    const spacing = M3Spacing.xs;
                    const margin = M3Spacing.xs;
                    final availableWidth = tableConstraints.maxWidth.isFinite
                        ? tableConstraints.maxWidth
                        : MediaQuery.sizeOf(context).width;
                    final flexSum = flex.fold<double>(0, (a, b) => a + b);
                    final inner = availableWidth -
                        (2 * margin) -
                        ((flex.length - 1) * spacing);
                    double colMax(int i) => (inner * flex[i] / flexSum)
                        .clamp(48.0, double.infinity);
                    Widget cellBox(int i, Widget child) => SizedBox(
                          width: colMax(i),
                          child: child,
                        );
                    Widget cellText(int i, String text,
                        {Key? key, TextAlign align = TextAlign.center}) {
                      return cellBox(
                        i,
                        Text(
                          text,
                          key: key,
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          textAlign: align,
                          softWrap: true,
                        ),
                      );
                    }

                    final columns = [
                      DataColumn(
                        headingRowAlignment: MainAxisAlignment.center,
                        label: cellText(0, 'الخطورة'),
                      ),
                      DataColumn(
                        headingRowAlignment: MainAxisAlignment.center,
                        label: cellText(1, 'الصنف'),
                      ),
                      DataColumn(
                        headingRowAlignment: MainAxisAlignment.center,
                        label: cellText(2, 'الماركة'),
                      ),
                      DataColumn(
                        headingRowAlignment: MainAxisAlignment.center,
                        label: cellText(3, 'أيام الانعدام'),
                      ),
                      DataColumn(
                        headingRowAlignment: MainAxisAlignment.center,
                        label: cellText(4, 'الفاقد اليومي'),
                      ),
                    ];

                    // Sell-Out / Errors symmetry: tonal surface so rows are
                    // not bare white at wide shells (~1920 / 1280 logical).
                    return SizedBox(
                      width: availableWidth,
                      child: Container(
                        key: ValueKey('oos_matrix_tonal_surface_$branchName'),
                        decoration: BoxDecoration(
                          color: M3TableSurface.color(colorScheme),
                          borderRadius: M3Shape.radiusLg,
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: TableScrollContainer(
                          key: ValueKey('oos_matrix_table_$branchName'),
                          showSwipeHint: true,
                          columnFlex: flex,
                          child: DataTable(
                            key: ValueKey('oos_matrix_data_$branchName'),
                            headingRowHeight: 72,
                            // Chip + gap + ≤3-line description + vertical pad.
                            dataRowMinHeight: 72,
                            dataRowMaxHeight: double.infinity,
                            columnSpacing: spacing,
                            horizontalMargin: margin,
                            headingTextStyle: theme.textTheme.labelLarge
                                ?.copyWith(fontWeight: FontWeight.w700),
                            columns: columns,
                            rows: centerCellsUnderCenteredHeadings(
                              columns,
                              [
                                for (final item in branchAlerts)
                                  DataRow(
                                    cells: [
                                      DataCell(cellBox(
                                        0,
                                        _buildSeverityStripCell(
                                          context,
                                          alertId: item.alertId,
                                          critical: item.severity == 'critical',
                                        ),
                                      )),
                                      DataCell(cellText(1, item.skuName,
                                          key: const ValueKey('oos_sku_name'))),
                                      DataCell(cellText(2, item.brand)),
                                      DataCell(cellText(3,
                                          countDay(item.consecutiveDaysOOS))),
                                      DataCell(cellText(
                                        4,
                                        CurrencyFormatter.formatCompactEGP(
                                            item.estimatedLostDailyCost),
                                      )),
                                    ],
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ],
            ),
          ),
        );
      }).toList(),
    );
  }

  /// Empty State when no alerts match filters
  Widget _buildEmptyState(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Center(
      child: Padding(
        padding: const EdgeInsets.all(40.0),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.check_circle_outline_rounded,
                size: 64.0, color: colorScheme.primary),
            const SizedBox(height: 16.0),
            Text(
              'لا توجد نواقص مطابقة للفلاتر المحددة',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 8.0),
            Text(
              'جميع المنتجات متوفرة على الأرفف وفق معايير البحث المحددة',
              style: theme.textTheme.bodySmall?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 16.0),
            OutlinedButton(
              onPressed: () {
                _searchController.clear();
                setState(() {
                  _selectedBrand = 'الكل';
                  _selectedBranch = 'الكل';
                  _selectedSeverity = 'الكل';
                  _searchQuery = '';
                });
              },
              child: const Text('إعادة تعيين الفلاتر'),
            ),
          ],
        ),
      ),
    );
  }
}
