import 'package:flutter/material.dart';

import '../../../../core/data/data_refresh_mixin.dart';
import '../../../../core/design/components/tashil_banner.dart';
import '../../../../core/design/components/tashil_button_group.dart';
import '../../../../core/design/components/tashil_card.dart';
import '../../../../core/design/components/tashil_filter_chip_group.dart';
import '../../../../core/design/components/tashil_kpi_card.dart';
import '../../../../core/design/components/tashil_search_field.dart';
import '../../../../core/design/components/tashil_states.dart';
import '../../../../core/design/components/tashil_status_tag.dart';
import '../../../../core/design/layout.dart';
import '../../../../core/design/tokens.dart';
import '../../../../core/network/api_client.dart';
import '../../../../core/testing/test_semantics.dart';
import '../../../../core/utils/excel_export_service.dart';
import '../../../../core/utils/export_columns.dart';
import '../../data/unit_index_repository.dart';
import '../../domain/compare_panel_logic.dart';
import '../../domain/unit_index_models.dart';
import '../widgets/compare_index_tables.dart';
import '../widgets/compare_offers_table.dart';
import '../widgets/compare_price_ladder.dart';
import '../widgets/compare_quality_panel.dart';
import '../widgets/compare_sku_panel.dart';
import '../widgets/competitor_suggestions_review.dart';

/// Status tone of a position: cheaper reads as good value, dearer as a warning.
TashilStatusTone comparePositionTone(ComparePosition p) => switch (p) {
      ComparePosition.cheaper => TashilStatusTone.success,
      ComparePosition.equal => TashilStatusTone.info,
      ComparePosition.dearer => TashilStatusTone.warning,
      ComparePosition.none => TashilStatusTone.neutral,
    };

/// CSV rows for [ExportColumns.compareUnitIndex]: every Adeco SKU in scope, by category.
List<List<Object>> buildCompareCsvRows(UnitIndexReport r) {
  String n(double? v) => v == null ? '' : v.toStringAsFixed(2);
  return [
    for (final c in r.result.categories)
      for (final s in c.skus)
        [
          c.category,
          s.barcode,
          s.name,
          s.size,
          compareUnitLabel(s.unit),
          compareQtyText(s.units),
          s.revenue.toStringAsFixed(2),
          n(s.packPrice),
          n(s.unitPrice),
          n(s.refWavg),
          n(s.refMedian),
          s.index == null ? '' : s.index!.toStringAsFixed(1),
          s.indexMedian == null ? '' : s.indexMedian!.toStringAsFixed(1),
          s.indexLeader == null ? '' : s.indexLeader!.toStringAsFixed(1),
          s.matched ? comparePositionLabel(s.position) : '',
          '${s.nPeers}',
          s.refSource == 'chain' ? 'سعر السلسلة' : (s.refSource == 'branch' ? 'الفرع' : ''),
          compareStatusLabel(s.status),
        ],
  ];
}

enum CompareTab { comparison, ladder, offers, quality, ai }

/// مقارنة المنافسين: Adeco's price per kg / L against competitor SKUs of an equivalent
/// size (0.5×–2× the pack) in the same branch and month, as an index (100 = same price).
class CompetitorComparisonScreen extends StatefulWidget {
  final ApiClient apiClient;

  /// Optional injected repository (tests); defaults to one wrapping [apiClient].
  final UnitIndexRepository? repository;

  const CompetitorComparisonScreen({super.key, required this.apiClient, this.repository});

  @override
  State<CompetitorComparisonScreen> createState() => _CompetitorComparisonScreenState();
}

class _CompetitorComparisonScreenState extends State<CompetitorComparisonScreen>
    with DataRefreshMixin<CompetitorComparisonScreen> {
  @override
  void onBackendDataChanged() => _load(silent: true);

  late UnitIndexRepository _repo;
  late String _lastTenantId;

  /// null until the server resolves its default (the chain with the most Adeco revenue).
  String? _chain;
  String? _defaultChain;
  String _store = '';

  /// null = the latest complete month; [_month] 0 = «كل الشهور».
  int? _year;
  int? _month;
  String _category = '';
  String _search = '';
  bool _branchOnly = false;
  CompareTab _tab = CompareTab.comparison;

  bool _isLoading = true;
  String? _error;
  UnitIndexReport _report = const UnitIndexReport();

  /// Bumped per request so an older response never overwrites a newer one.
  int _requestSeq = 0;

  final TextEditingController _branchSearch = TextEditingController();
  final TextEditingController _skuSearch = TextEditingController();
  String _branchQuery = '';

  int? _sortColumn;
  bool _sortAscending = false;

  @override
  void initState() {
    super.initState();
    _repo = widget.repository ?? ApiUnitIndexRepository(widget.apiClient);
    _lastTenantId = widget.apiClient.tenantId;
    _load();
  }

  @override
  void didUpdateWidget(covariant CompetitorComparisonScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.apiClient != widget.apiClient || _lastTenantId != widget.apiClient.tenantId) {
      _lastTenantId = widget.apiClient.tenantId;
      _repo = widget.repository ?? ApiUnitIndexRepository(widget.apiClient);
      _resetFilterState();
      _defaultChain = null;
      _report = const UnitIndexReport();
      _load();
    }
  }

  @override
  void dispose() {
    _branchSearch.dispose();
    _skuSearch.dispose();
    super.dispose();
  }

  bool get _isKam {
    final u = widget.apiClient.currentUser;
    return u?.role == 'chain_kam' && (u?.assignedChain ?? '').isNotEmpty;
  }

  /// Roles the backend lets pin / exclude competitors and edit pack sizes.
  bool get _canEdit {
    const roles = {'super_admin', 'vendor_admin', 'admin', 'national_sales_manager', 'chain_kam', 'executive'};
    return roles.contains(widget.apiClient.currentUser?.role);
  }

  bool get _canRunSuggestions {
    final u = widget.apiClient.currentUser;
    return u != null && (u.isSuperAdmin || u.role == 'vendor_admin');
  }

  bool get _hasFilters =>
      (!_isKam && _chain != null && _chain != _defaultChain) ||
      _store.isNotEmpty ||
      _year != null ||
      _month != null ||
      _category.isNotEmpty ||
      _search.isNotEmpty ||
      _branchOnly;

  void _resetBranch() {
    _store = '';
    _branchOnly = false;
    _branchQuery = '';
    _branchSearch.clear();
  }

  void _resetFilterState() {
    _chain = null;
    _year = null;
    _month = null;
    _category = '';
    _search = '';
    _skuSearch.clear();
    _resetBranch();
  }

  UnitIndexQuery get _query => UnitIndexQuery(
        chain: _isKam ? null : _chain,
        store: _store,
        year: _year,
        month: _month,
        category: _category,
        search: _search,
        branchOnly: _branchOnly,
      );

  Future<void> _load({bool forceRefresh = false, bool silent = false}) async {
    final seq = ++_requestSeq;
    setState(() {
      _isLoading = !silent || _report.isEmpty;
      _error = null;
    });
    final result = await _repo.load(_query, forceRefresh: forceRefresh);
    if (!mounted || seq != _requestSeq) return;
    result.when(
      success: (r) {
        // A category that does not exist in the new chain / period falls back to all.
        if (_category.isNotEmpty && !r.options.categories.contains(_category)) {
          _category = '';
          _load(forceRefresh: forceRefresh, silent: silent);
          return;
        }
        setState(() {
          _report = r;
          _isLoading = false;
          if (_skuByBarcode(_expandedSku) == null) _expandedSku = null;
          final s = r.scope;
          if (_chain == null) _defaultChain = s.chain;
          _chain = s.chain;
          _store = s.store;
          _branchOnly = s.branchOnly;
          if (!s.isDefault) {
            _year = s.year;
            _month = s.month;
          }
        });
      },
      failure: (error) => setState(() {
        _report = const UnitIndexReport();
        _isLoading = false;
        _error = error.toString();
      }),
    );
  }

  void _setFilter(VoidCallback change) {
    setState(change);
    _load();
  }

  void _clearFilters() {
    setState(() {
      _resetFilterState();
      _expandedSku = null;
    });
    _load();
  }

  void _export() {
    final r = _report;
    final csv = ExcelExportService.generateCsv(headers: ExportColumns.compareUnitIndex, rows: buildCompareCsvRows(r));
    final s = r.scope;
    final month = s.month > 0 ? s.month.toString().padLeft(2, '0') : 'all';
    final store = s.store.isEmpty ? '' : '_${TestIds.fileToken(s.store)}';
    ExcelExportService.downloadCsv('compare_${s.chain}$store${'_${s.year}_$month'}.csv', csv);
  }

  /// Barcode of the SKU whose panel is open. Kept here, not in the table, so a refresh or
  /// rebuild never closes it; only one SKU is open at a time.
  String? _expandedSku;
  final GlobalKey _panelKey = GlobalKey();

  void _toggleSku(UnitIndexSku sku) {
    final open = _expandedSku != sku.barcode;
    setState(() => _expandedSku = open ? sku.barcode : null);
    if (open) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final ctx = _panelKey.currentContext;
        if (!mounted || ctx == null) return;
        Scrollable.ensureVisible(ctx, duration: const Duration(milliseconds: 320), curve: Curves.easeOutCubic, alignment: 0.04);
      });
    }
  }

  UnitIndexSku? _skuByBarcode(String? barcode) {
    if (barcode == null) return null;
    for (final c in _report.result.categories) {
      for (final s in c.skus) {
        if (s.barcode == barcode) return s;
      }
    }
    return null;
  }

  Widget? _panelFor(UnitIndexSku sku) {
    final category = _report.result.categories.where((c) => c.skus.any((x) => x.barcode == sku.barcode)).firstOrNull?.category ?? '';
    return CompareSkuPanel(
      key: _panelKey,
      repository: _repo,
      query: _query,
      scope: _report.scope,
      rules: _report.rules,
      initial: sku,
      canEdit: _canEdit,
      onClose: () => setState(() => _expandedSku = null),
      offersCount: _report.result.offers.where((o) => o.category == category).length,
      outliersCount: _report.result.quality.outliers.where((o) => o.category == category).length,
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final margin = TashilLayout.of(context).margin;
    return SingleChildScrollView(
      padding: EdgeInsets.all(margin),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _header(theme),
          TashilGap.xl,
          _filters(theme),
          TashilGap.xl,
          if (_error != null)
            TashilCard(
              key: const ValueKey('compare_error'),
              child: TashilErrorState(
                title: 'تعذّر تحميل مقارنة المنافسين',
                message: _error,
                onRetry: () => _load(forceRefresh: true),
              ),
            )
          else ...[
            if (!_isLoading) ..._scopeBanners(),
            _kpis(theme),
            TashilGap.xl,
            _tabs(),
            TashilGap.lg,
            _tabBody(),
          ],
        ],
      ),
    );
  }

  Widget _header(ThemeData theme) {
    final title = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('مقارنة المنافسين', style: theme.textTheme.headlineSmall),
        TashilGap.xs,
        Text(
          'سعر أدكو للكيلو أو اللتر مقابل المنافسين بحجم قريب، في نفس الفرع ونفس الشهر. 100 يعني نفس متوسط سعر المنافسين',
          style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
        ),
      ],
    );
    final actions = TashilButtonGroup(
      items: [
        TashilButtonItem(
          key: const ValueKey('compare_refresh'),
          semanticsIdentifier: TestIds.compareRefresh,
          label: 'تحديث',
          icon: Icons.refresh_rounded,
          kind: TashilButtonKind.tonal,
          isLoading: _isLoading,
          onPressed: () => _load(forceRefresh: true),
        ),
        TashilButtonItem(
          key: const ValueKey('compare_export'),
          semanticsIdentifier: TestIds.compareExport,
          label: 'تصدير',
          tooltip: 'تصدير بصيغة CSV',
          icon: Icons.download_rounded,
          kind: TashilButtonKind.outlined,
          onPressed: _isLoading || _error != null || _report.isEmpty ? null : _export,
        ),
        TashilButtonItem(
          key: const ValueKey('compare_clear_filters'),
          semanticsIdentifier: TestIds.compareClearFilters,
          label: 'مسح الفلاتر',
          icon: Icons.filter_alt_off_rounded,
          kind: TashilButtonKind.text,
          onPressed: _hasFilters ? _clearFilters : null,
        ),
      ],
    );
    return LayoutBuilder(
      builder: (context, c) => c.maxWidth < TashilBreakpoint.expanded.minWidth
          ? Column(crossAxisAlignment: CrossAxisAlignment.start, children: [title, TashilGap.lg, actions])
          : Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [Expanded(child: title), TashilGap.hLg, actions],
            ),
    );
  }

  Widget _filterRow(ThemeData theme, Key key, String label, Widget control) => Column(
        key: key,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [Text(label, style: theme.textTheme.labelLarge), TashilGap.sm, control],
      );

  /// Branches of the selected chain only (the API lists the chain's stores), shown as a
  /// child of the chain filter: an indented, always-visible block with its own search.
  Widget _branchPicker(ThemeData theme, {required bool wide}) {
    final muted = theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    final chainName = _report.scope.chainLabel.isEmpty ? _report.scope.chain : _report.scope.chainLabel;
    final stale = _isLoading && _report.scope.chain != (_chain ?? _report.scope.chain);
    final stores = _report.options.stores;
    final q = compareFold(_branchQuery);
    final matches = q.isEmpty
        ? stores
        : stores.where((o) => compareFold(o.name).contains(q) || compareFold(o.id).contains(q)).toList();
    final branchLevel = _report.scope.competitorBranchLevel;
    const all = '\u0000all';
    final options = <TashilChipOption<String>>[
      const TashilChipOption(all, 'كل الفروع'),
      for (final o in matches)
        TashilChipOption(
          o.id,
          branchLevel && o.competitorSkus > 0
              ? '${compareShort(o.name.isEmpty ? o.id : o.name, 28)} · ${o.competitorSkus} منافس'
              : compareShort(o.name.isEmpty ? o.id : o.name, 28),
        ),
    ];
    final chipList = ConstrainedBox(
      constraints: const BoxConstraints(maxHeight: 152),
      child: Scrollbar(
        child: SingleChildScrollView(
          key: const ValueKey('compare_branch_list'),
          child: Semantics(
            container: true,
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: TashilFilterChipGroup<String>(
                singleSelect: true,
                options: options,
                selected: {_store.isEmpty ? all : _store},
                onChanged: (s) {
                  final v = s.first;
                  _branchSearch.clear();
                  _setFilter(() {
                    _branchQuery = '';
                    _store = v == all ? '' : v;
                    if (_store.isEmpty) _branchOnly = false;
                  });
                },
              ),
            ),
          ),
        ),
      ),
    );
    final scope = TashilConnectedButtonGroup<bool>(
      key: const ValueKey('compare_branch_only'),
      segments: const [
        TashilSegment(value: false, label: 'مع سعر السلسلة'),
        TashilSegment(value: true, label: 'الفرع فقط', semanticsIdentifier: TestIds.compareBranchOnly),
      ],
      selected: _branchOnly,
      onChanged: (v) => _setFilter(() => _branchOnly = v),
    );
    final Widget body;
    if (stale) {
      body = const TashilSkeleton(height: TashilSpacing.xxl);
    } else if (stores.isEmpty) {
      body = Text('مفيش فروع مسجّلة لسلسلة $chainName', key: const ValueKey('compare_branch_none'), style: muted);
    } else {
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TashilSearchField(
            key: const ValueKey('compare_filter_branch_search'),
            semanticsIdentifier: TestIds.compareFilterBranch,
            controller: _branchSearch,
            hintText: 'ابحث باسم الفرع أو كوده (${stores.length} فرع)',
            onChanged: (v) => setState(() => _branchQuery = v),
            onCleared: () => setState(() => _branchQuery = ''),
          ),
          TashilGap.sm,
          if (_store.isEmpty || !branchLevel)
            chipList
          else if (wide)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [Expanded(child: chipList), TashilGap.hLg, scope],
            )
          else ...[
            chipList,
            TashilGap.md,
            Align(alignment: AlignmentDirectional.centerStart, child: scope),
          ],
          if (q.isNotEmpty && matches.isEmpty) ...[
            TashilGap.xs,
            Text('مفيش فرع مطابق', style: muted),
          ],
          if (_store.isNotEmpty) ...[
            TashilGap.xs,
            Text(
              !branchLevel
                  ? 'مبيعات أدكو للفرع. المنافسين والسوق على مستوى السلسلة بس'
                  : _branchOnly
                      ? 'أسعار منافسين الفرع بس. الصنف اللي منافسينه في الفرع أقل من ${_report.rules.lowCoverageN} بيتعلّم «تغطية قليلة»'
                      : 'الصنف اللي منافسينه في الفرع أقل من ${_report.rules.lowCoverageN} بيتقارن بسعر السلسلة',
              key: const ValueKey('compare_branch_caption'),
              style: muted,
            ),
          ],
        ],
      );
    }
    return Padding(
      key: const ValueKey('compare_branch_child'),
      padding: const EdgeInsetsDirectional.only(start: TashilSpacing.xl),
      child: Container(
        decoration: BoxDecoration(
          border: BorderDirectional(start: BorderSide(color: theme.colorScheme.outlineVariant, width: 2)),
        ),
        padding: const EdgeInsetsDirectional.only(start: TashilSpacing.lg),
        child: _filterRow(
          theme,
          const ValueKey('compare_filter_branch'),
          'الفرع (من فروع $chainName)',
          body,
        ),
      ),
    );
  }

  Widget _filters(ThemeData theme) {
    final r = _report;
    final s = r.scope;
    final periods = [...r.options.periods]..sort((a, b) => b.year.compareTo(a.year));
    final year = s.year;
    final months = r.options.monthsOf(year);
    final chainOptions = [
      for (final c in r.options.chains)
        TashilChipOption(c.key, c.label.isEmpty ? c.key : c.label),
    ];
    const allCategories = '\u0000all';
    final categoryOptions = <TashilChipOption<String>>[
      const TashilChipOption(allCategories, 'كل التصنيفات'),
      for (final c in r.options.categories) TashilChipOption(c, compareShort(c, 28)),
    ];
    final chain = _isKam || chainOptions.isEmpty
        ? null
        : _filterRow(
            theme,
            const ValueKey('compare_filter_chain'),
            'السلسلة',
            Semantics(
              identifier: TestIds.compareFilterChain,
              container: true,
              child: TashilFilterChipGroup<String>(
                singleSelect: true,
                options: chainOptions,
                selected: {s.chain},
                onChanged: (v) => _setFilter(() {
                  _chain = v.first;
                  _resetBranch();
                }),
              ),
            ),
          );
    final yearRow = periods.isEmpty
        ? null
        : _filterRow(
            theme,
            const ValueKey('compare_filter_year'),
            'السنة',
            TashilConnectedButtonGroup<int>(
              shape: TashilConnectedShape.pill,
              segments: [
                for (final p in periods.take(5))
                  TashilSegment(value: p.year, label: '${p.year}', semanticsIdentifier: '${TestIds.compareFilterYear}-${p.year}'),
              ],
              selected: year,
              onChanged: (y) => _setFilter(() {
                _year = y;
                _month = 0;
              }),
            ),
          );
    return TashilCard(
      key: const ValueKey('compare_filters'),
      padding: TashilInsets.allLg,
      child: LayoutBuilder(
        builder: (context, box) {
          final wide = box.maxWidth >= TashilBreakpoint.expanded.minWidth;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (chain != null || yearRow != null) ...[
                // «السلسلة» and «السنة» share the first row on wide cards (chain at the start, year
                // at the end); they stack when narrow, and a KAM (no chain filter) gets «السنة» alone.
                if (chain != null && yearRow != null && wide)
                  Row(
                    key: const ValueKey('compare_filter_chain_year'),
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [Expanded(child: chain), TashilGap.hLg, Expanded(child: yearRow)],
                  )
                else ...[
                  if (chain != null) chain,
                  if (chain != null && yearRow != null) TashilGap.lg,
                  if (yearRow != null) yearRow,
                ],
                TashilGap.md,
              ],
              _branchPicker(theme, wide: wide),
              if (periods.isNotEmpty) ...[
                TashilGap.lg,
                _filterRow(
                  theme,
                  const ValueKey('compare_filter_month'),
                  'الشهر',
                  Semantics(
                    identifier: TestIds.compareFilterMonth,
                    container: true,
                    child: TashilFilterChipGroup<int>(
                      singleSelect: true,
                      options: [
                        const TashilChipOption(0, 'كل الشهور'),
                        for (final m in months) TashilChipOption(m, compareMonthName(m)),
                      ],
                      selected: {s.month},
                      onChanged: (v) => _setFilter(() {
                        _year = year;
                        _month = v.first;
                      }),
                    ),
                  ),
                ),
              ],
              if (r.options.categories.isNotEmpty) ...[
                TashilGap.lg,
                _filterRow(
                  theme,
                  const ValueKey('compare_filter_category'),
                  'التصنيف',
                  Semantics(
                    identifier: TestIds.compareFilterCategory,
                    container: true,
                    child: TashilFilterChipGroup<String>(
                      singleSelect: true,
                      options: categoryOptions,
                      selected: {_category.isEmpty ? allCategories : _category},
                      onChanged: (v) => _setFilter(() => _category = v.first == allCategories ? '' : v.first),
                    ),
                  ),
                ),
              ],
              TashilGap.lg,
              _filterRow(
                theme,
                const ValueKey('compare_filter_search'),
                'الصنف',
                TashilSearchField(
                  key: const ValueKey('compare_search'),
                  semanticsIdentifier: TestIds.compareSearch,
                  controller: _skuSearch,
                  hintText: 'ابحث باسم صنف أدكو أو الباركود',
                  onDebouncedChanged: (v) {
                    final next = v.trim();
                    if (next == _search) return;
                    _setFilter(() => _search = next);
                  },
                  onCleared: () {
                    if (_search.isEmpty) return;
                    _setFilter(() => _search = '');
                  },
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  List<Widget> _scopeBanners() {
    final s = _report.scope;
    final rules = _report.rules;
    final k = _report.result.kpis;
    final where = s.store.isEmpty ? 'كل الفروع' : (s.storeName.isEmpty ? s.store : s.storeName);
    final period = s.isDefault ? '${s.periodLabel} (آخر شهر مكتمل)' : s.periodLabel;
    final band = '${compareQtyText(rules.bandMin)}× لـ ${compareQtyText(rules.bandMax)}×';
    return [
      Semantics(
        identifier: TestIds.compareScopeBanner,
        container: true,
        child: TashilBanner(
          key: const ValueKey('compare_scope_banner'),
          tone: TashilStatusTone.info,
          icon: Icons.info_rounded,
          title: [s.chainLabel.isEmpty ? s.chain : s.chainLabel, where, period].where((e) => e.isNotEmpty).join(' · '),
          message: 'الأسعار ${rules.vatLabel} زي ما هي في بيانات البيع. المنافس بيدخل المقارنة لو حجمه من $band حجم عبوة أدكو، '
              'والكيلو بيساوي اللتر في السوائل والجل بس. المتوسط مرجّح بالكمية المباعة، والسعر الشاذ جدًا (أقل من الوسيط ÷ ${compareQtyText(rules.outlierFactor)} أو أكتر من الوسيط × ${compareQtyText(rules.outlierFactor)} ومعزول عن باقي الأسعار) مستبعد.',
        ),
      ),
      if (s.store.isNotEmpty && s.competitorBranchLevel && !s.branchOnly && k.chainFallback > 0) ...[
        TashilGap.md,
        TashilBanner(
          key: const ValueKey('compare_chain_fallback_banner'),
          tone: TashilStatusTone.warning,
          title: 'سعر السلسلة',
          message: '${k.chainFallback} من أصناف الفرع منافسينها في الفرع أقل من ${rules.lowCoverageN}، فاتقارنت بسعر السلسلة. '
              'اختار «الفرع فقط» عشان تشوف أسعار الفرع بس.',
          actionLabel: 'الفرع فقط',
          onAction: () => _setFilter(() => _branchOnly = true),
        ),
      ],
      if (s.store.isNotEmpty && !s.competitorBranchLevel) ...[
        TashilGap.md,
        TashilBanner(
          key: const ValueKey('compare_competitor_chain_only_banner'),
          tone: TashilStatusTone.warning,
          icon: Icons.store_rounded,
          title: compareCompetitorChainOnlyNote,
          message: s.competitorNoteAr.isEmpty
              ? 'مبيعات أدكو هنا للفرع المختار، لكن أسعار المنافسين والسوق بتتحسب على مستوى السلسلة كلها.'
              : 'مبيعات أدكو هنا للفرع المختار، لكن أسعار المنافسين والسوق بتتحسب على مستوى السلسلة كلها. ${s.competitorNoteAr}.',
        ),
      ],
      TashilGap.lg,
    ];
  }

  Widget _kpis(ThemeData theme) {
    final r = _report;
    final k = r.result.kpis;
    final s = r.scope;
    final none = r.isEmpty;
    String value(String v) => none ? compareNoValue : v;
    final position = comparePositionForIndex(k.index, r.rules.equalBand);
    final leaderPosition = comparePositionForIndex(k.indexLeader, r.rules.equalBand);

    final String deltaNote;
    if (s.month == 0) {
      deltaNote = 'كل الشهور مجمّعة';
    } else if (k.indexDelta != null) {
      deltaNote = '${compareDeltaText(k.indexDelta!)} نقطة عن ${compareMonthKeyLabel(k.prevMonth)}';
    } else {
      deltaNote = 'مفيش مقارنة لشهر ${compareMonthKeyLabel(k.prevMonth)}';
    }
    final chainLabel = s.chainLabel.isEmpty ? s.chain : s.chainLabel;

    Widget card({
      required String id,
      required String identifier,
      required String title,
      required String value,
      required String detail,
      Widget? tag,
      bool hasNote = false,
    }) =>
        Semantics(
          identifier: identifier,
          container: true,
          child: TashilKpiCard(
            key: ValueKey('compare_kpi_$id'),
            title: title,
            value: value,
            tag: tag,
            detail: detail,
            detailMaxLines: 3,
            isLoading: _isLoading,
            valueKey: ValueKey('compare_kpi_${id}_value'),
            detailKey: hasNote ? ValueKey('compare_kpi_${id}_note') : null,
          ),
        );
    final cards = <Widget>[
      card(
        id: 'index',
        identifier: TestIds.compareKpiIndex,
        title: 'مؤشر السعر',
        tag: none || k.index == null
            ? null
            : TashilStatusTag(label: comparePositionLabel(position), tone: comparePositionTone(position)),
        value: value(compareIndexText(k.index)),
        detail: none ? 'مفيش بيانات في الفترة دي' : '$deltaNote · الوسيط ${compareIndexText(k.indexMedian)}',
        hasNote: true,
      ),
      card(
        id: 'coverage',
        identifier: TestIds.compareKpiCoverage,
        title: 'التغطية',
        value: value('${k.matched} من ${k.sold}'),
        detail: none ? 'مفيش أصناف مباعة' : '${comparePctText(k.coverageRevenuePct)} من مبيعات أدكو ليها منافس بحجم قريب',
      ),
      card(
        id: 'position',
        identifier: TestIds.compareKpiPosition,
        title: 'أرخص / مساوي / أغلى',
        value: value('${k.cheaper} · ${k.equal} · ${k.dearer}'),
        detail: 'مساوي يعني المؤشر بين ${compareIndexText(100 - r.rules.equalBand)} و${compareIndexText(100 + r.rules.equalBand)}',
      ),
      card(
        id: 'leader',
        identifier: TestIds.compareKpiLeader,
        title: 'مقابل المنافس الأول',
        tag: none || k.indexLeader == null
            ? null
            : TashilStatusTag(label: comparePositionLabel(leaderPosition), tone: comparePositionTone(leaderPosition)),
        value: value(compareIndexText(k.indexLeader)),
        detail: 'الماركة الأولى في كل تصنيف · ${k.leaderMatched} صنف',
      ),
      card(
        id: 'share',
        identifier: TestIds.compareKpiShare,
        title: 'حصة أدكو من الحجم',
        value: value(comparePctText(k.volumeShare)),
        detail: 'من مبيعات $chainLabel للتصنيف (كجم / لتر)',
      ),
    ];
    return LayoutBuilder(
      builder: (context, box) {
        if (box.maxWidth < TashilBreakpoint.medium.minWidth) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < cards.length; i++) ...[if (i > 0) TashilGap.md, cards[i]],
            ],
          );
        }
        final perRow = box.maxWidth < TashilBreakpoint.large.minWidth ? 2 : 5;
        final rows = <Widget>[];
        for (var i = 0; i < cards.length; i += perRow) {
          final slice = cards.sublist(i, (i + perRow).clamp(0, cards.length));
          rows.add(Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (var j = 0; j < perRow; j++) ...[
                if (j > 0) TashilGap.hLg,
                Expanded(child: j < slice.length ? slice[j] : const SizedBox.shrink()),
              ],
            ],
          ));
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < rows.length; i++) ...[if (i > 0) TashilGap.lg, rows[i]],
          ],
        );
      },
    );
  }

  Widget _tabs() {
    final res = _report.result;
    final issues = res.quality.ownIssues.length;
    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: TashilConnectedButtonGroup<CompareTab>(
          key: const ValueKey('compare_tabs'),
          segments: [
            const TashilSegment(
                value: CompareTab.comparison, label: 'المقارنة', icon: Icons.balance_rounded, semanticsIdentifier: TestIds.compareTabIndex),
            const TashilSegment(
              value: CompareTab.ladder,
              label: 'سلّم الأسعار',
              icon: Icons.stacked_bar_chart_rounded,
              semanticsIdentifier: TestIds.compareTabLadder,
            ),
            TashilSegment(
              value: CompareTab.offers,
              label: _isLoading ? 'العروض والشرنك' : 'العروض والشرنك (${res.offers.length})',
              icon: Icons.local_offer_rounded,
              semanticsIdentifier: TestIds.compareTabOffers,
            ),
            TashilSegment(
              value: CompareTab.quality,
              label: _isLoading || issues == 0 ? 'جودة البيانات' : 'جودة البيانات ($issues)',
              icon: Icons.fact_check_rounded,
              semanticsIdentifier: TestIds.compareTabQuality,
            ),
            const TashilSegment(
              value: CompareTab.ai,
              label: 'اقتراحات الذكاء الاصطناعي',
              icon: Icons.auto_awesome_rounded,
              semanticsIdentifier: TestIds.compareTabAi,
            ),
          ],
          selected: _tab,
          onChanged: (t) => setState(() => _tab = t),
        ),
      ),
    );
  }

  Widget _emptyAction() => TashilButtonGroup(
        items: [
          TashilButtonItem(
            key: const ValueKey('compare_empty_clear'),
            label: 'مسح الفلاتر',
            icon: Icons.filter_alt_off_rounded,
            kind: TashilButtonKind.tonal,
            onPressed: _clearFilters,
          ),
        ],
      );

  Widget _tabBody() {
    final r = _report;
    switch (_tab) {
      case CompareTab.comparison:
        return CompareIndexTables(
          report: r,
          isLoading: _isLoading,
          hasFilters: _hasFilters,
          emptyAction: _hasFilters ? _emptyAction() : null,
          sortColumn: _sortColumn,
          sortAscending: _sortAscending,
          onSort: (c, asc) => setState(() {
            _sortColumn = c;
            _sortAscending = asc;
          }),
          expandedBarcode: _skuByBarcode(_expandedSku) == null ? null : _expandedSku,
          onOpen: _toggleSku,
          panelBuilder: _panelFor,
        );
      case CompareTab.ladder:
        return ComparePriceLadder(report: r, isLoading: _isLoading, emptyAction: _hasFilters ? _emptyAction() : null);
      case CompareTab.offers:
        return CompareOffersTable(report: r, isLoading: _isLoading, emptyAction: _hasFilters ? _emptyAction() : null);
      case CompareTab.quality:
        return CompareQualityPanel(
          report: r,
          repository: _repo,
          isLoading: _isLoading,
          canEdit: _canEdit,
        );
      case CompareTab.ai:
        if (r.scope.chain.isEmpty) {
          return const TashilCard(
            child: TashilEmptyState(
              icon: Icons.auto_awesome_rounded,
              title: 'اختار سلسلة الأول',
              message: 'الاقتراحات بتتعمل لكل سلسلة لوحدها',
            ),
          );
        }
        return CompetitorSuggestionsReview(
          key: ValueKey('compare_ai_${r.scope.chain}_${r.scope.year}'),
          apiClient: widget.apiClient,
          chain: r.scope.chain,
          year: r.scope.year,
          isOwner: _canRunSuggestions,
          onMappingsChanged: () => _load(forceRefresh: true, silent: true),
        );
    }
  }
}

String compareShort(String s, [int max = 32]) => s.length <= max ? s : '${s.substring(0, max - 1)}…';
