import 'package:flutter/material.dart';

import '../../../../core/data/data_refresh_mixin.dart';
import '../../../../core/design/components/tashil_banner.dart';
import '../../../../core/design/components/tashil_button_group.dart';
import '../../../../core/design/components/tashil_card.dart';
import '../../../../core/design/components/tashil_filter_chip_group.dart';
import '../../../../core/design/components/tashil_search_field.dart';
import '../../../../core/design/components/tashil_sheets.dart';
import '../../../../core/design/components/tashil_states.dart';
import '../../../../core/design/components/tashil_status_tag.dart';
import '../../../../core/design/layout.dart';
import '../../../../core/design/tokens.dart';
import '../../../../core/design/typography.dart';
import '../../../../core/network/api_client.dart';
import '../../../../core/testing/test_semantics.dart';
import '../../../../core/utils/excel_export_service.dart';
import '../../../../core/utils/export_columns.dart';
import '../../data/unit_index_repository.dart';
import '../../domain/unit_index_models.dart';
import '../widgets/compare_index_tables.dart';
import '../widgets/compare_offers_table.dart';
import '../widgets/compare_quality_panel.dart';
import '../widgets/compare_sku_sheet.dart';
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

enum CompareTab { comparison, offers, quality, ai }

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
    setState(_resetFilterState);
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

  void _openSku(UnitIndexSku sku) {
    showTashilSideSheet<void>(
      context: context,
      title: sku.name.isEmpty ? sku.barcode : sku.name,
      width: TashilSizes.paneFixedLarge,
      builder: (ctx) => CompareSkuSheet(
        repository: _repo,
        query: _query,
        scope: _report.scope,
        rules: _report.rules,
        initial: sku,
        canEdit: _canEdit,
      ),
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

  Widget _branchPicker(ThemeData theme) {
    final stores = _report.options.stores;
    final q = compareFold(_branchQuery);
    final matches =
        q.isEmpty ? const <UnitIndexStoreOption>[] : stores.where((o) => compareFold(o.name).contains(q) || compareFold(o.id).contains(q)).toList();
    final selected = stores.where((o) => o.id == _store).firstOrNull;
    const all = '\u0000all';
    final options = <TashilChipOption<String>>[
      const TashilChipOption(all, 'كل الفروع'),
      if (selected != null && !matches.take(8).contains(selected)) TashilChipOption(selected.id, compareShort(selected.name)),
      for (final o in matches.take(8)) TashilChipOption(o.id, compareShort(o.name)),
    ];
    final muted = theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    return _filterRow(
      theme,
      const ValueKey('compare_filter_branch'),
      'الفرع',
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TashilSearchField(
            key: const ValueKey('compare_filter_branch_search'),
            semanticsIdentifier: TestIds.compareFilterBranch,
            controller: _branchSearch,
            hintText: 'ابحث باسم الفرع أو كوده',
            onChanged: (v) => setState(() => _branchQuery = v),
            onCleared: () => setState(() => _branchQuery = ''),
          ),
          TashilGap.sm,
          TashilFilterChipGroup<String>(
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
          if (q.isNotEmpty && matches.isEmpty) ...[
            TashilGap.xs,
            Text('مفيش فرع مطابق', style: muted),
          ] else if (matches.length > 8) ...[
            TashilGap.xs,
            Text('ظاهر 8 من ${matches.length}، كمّل كتابة عشان تضيّق البحث', style: muted),
          ],
          if (_store.isNotEmpty) ...[
            TashilGap.md,
            TashilConnectedButtonGroup<bool>(
              key: const ValueKey('compare_branch_only'),
              segments: const [
                TashilSegment(value: false, label: 'مع سعر السلسلة'),
                TashilSegment(value: true, label: 'الفرع فقط', semanticsIdentifier: TestIds.compareBranchOnly),
              ],
              selected: _branchOnly,
              onChanged: (v) => _setFilter(() => _branchOnly = v),
            ),
            TashilGap.xs,
            Text(
              _branchOnly
                  ? 'أسعار منافسين الفرع بس. الصنف اللي منافسينه في الفرع أقل من ${_report.rules.lowCoverageN} بيتعلّم «تغطية قليلة»'
                  : 'الصنف اللي منافسينه في الفرع أقل من ${_report.rules.lowCoverageN} بيتقارن بسعر السلسلة',
              style: muted,
            ),
          ],
        ],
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
    return TashilCard(
      key: const ValueKey('compare_filters'),
      padding: TashilInsets.allLg,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!_isKam && chainOptions.isNotEmpty) ...[
            _filterRow(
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
            ),
            TashilGap.lg,
          ],
          _branchPicker(theme),
          if (periods.isNotEmpty) ...[
            TashilGap.lg,
            _filterRow(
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
            ),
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
              'والكيلو بيساوي اللتر في السوائل والجل بس. المتوسط مرجّح بالكمية المباعة، والأسعار الشاذة (أقل من ربع الوسيط أو أكتر من ${compareQtyText(rules.outlierFactor)} أضعافه) مستبعدة.',
        ),
      ),
      if (s.store.isNotEmpty && !s.branchOnly && k.chainFallback > 0) ...[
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
      TashilGap.lg,
    ];
  }

  Widget _kpis(ThemeData theme) {
    final r = _report;
    final k = r.result.kpis;
    final s = r.scope;
    final muted = theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    final big = TashilType.tabular(TashilType.emphasized(theme.textTheme, TashilTextRole.headlineSmall));
    final none = r.isEmpty;
    Text value(String v, String key) => Text(none ? compareNoValue : v, key: ValueKey(key), style: big);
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

    final cards = <Widget>[
      _KpiCard(
        key: const ValueKey('compare_kpi_index'),
        identifier: TestIds.compareKpiIndex,
        label: 'مؤشر السعر',
        isLoading: _isLoading,
        tag: none || k.index == null
            ? null
            : TashilStatusTag(label: comparePositionLabel(position), tone: comparePositionTone(position)),
        value: value(compareIndexText(k.index), 'compare_kpi_index_value'),
        note: Text(
          none ? 'مفيش بيانات في الفترة دي' : '$deltaNote · الوسيط ${compareIndexText(k.indexMedian)}',
          key: const ValueKey('compare_kpi_index_note'),
          style: muted,
        ),
      ),
      _KpiCard(
        key: const ValueKey('compare_kpi_coverage'),
        identifier: TestIds.compareKpiCoverage,
        label: 'التغطية',
        isLoading: _isLoading,
        value: value('${k.matched} من ${k.sold}', 'compare_kpi_coverage_value'),
        note: Text(
          none ? 'مفيش أصناف مباعة' : '${comparePctText(k.coverageRevenuePct)} من مبيعات أدكو ليها منافس بحجم قريب',
          style: muted,
        ),
      ),
      _KpiCard(
        key: const ValueKey('compare_kpi_position'),
        identifier: TestIds.compareKpiPosition,
        label: 'أرخص / مساوي / أغلى',
        isLoading: _isLoading,
        value: value('${k.cheaper} · ${k.equal} · ${k.dearer}', 'compare_kpi_position_value'),
        note: Text('مساوي يعني المؤشر بين ${compareIndexText(100 - r.rules.equalBand)} و${compareIndexText(100 + r.rules.equalBand)}',
            style: muted),
      ),
      _KpiCard(
        key: const ValueKey('compare_kpi_leader'),
        identifier: TestIds.compareKpiLeader,
        label: 'مقابل المنافس الأول',
        isLoading: _isLoading,
        tag: none || k.indexLeader == null
            ? null
            : TashilStatusTag(label: comparePositionLabel(leaderPosition), tone: comparePositionTone(leaderPosition)),
        value: value(compareIndexText(k.indexLeader), 'compare_kpi_leader_value'),
        note: Text('الماركة الأولى في كل تصنيف · ${k.leaderMatched} صنف', style: muted),
      ),
      _KpiCard(
        key: const ValueKey('compare_kpi_share'),
        identifier: TestIds.compareKpiShare,
        label: 'حصة أدكو من الحجم',
        isLoading: _isLoading,
        value: value(comparePctText(k.volumeShare), 'compare_kpi_share_value'),
        note: Text('من مبيعات $chainLabel للتصنيف (كجم / لتر)', style: muted),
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
          onOpen: _openSku,
        );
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

/// Folds Arabic spelling variants for the branch picker.
String compareFold(String q) => q
    .replaceAll(RegExp('[\u064B-\u065F\u0670]'), '')
    .replaceAll('\u0640', '')
    .replaceAll(RegExp('[أإآٱ]'), 'ا')
    .replaceAll('ة', 'ه')
    .replaceAll('ى', 'ي')
    .toLowerCase()
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();

String compareShort(String s, [int max = 32]) => s.length <= max ? s : '${s.substring(0, max - 1)}…';

class _KpiCard extends StatelessWidget {
  const _KpiCard({
    super.key,
    required this.identifier,
    required this.label,
    required this.value,
    required this.note,
    required this.isLoading,
    this.tag,
  });

  final String identifier;
  final String label;
  final Widget value;
  final Widget note;
  final Widget? tag;
  final bool isLoading;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Semantics(
      identifier: identifier,
      container: true,
      child: TashilCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: TashilSpacing.sm,
              runSpacing: TashilSpacing.xs,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(label, style: theme.textTheme.titleSmall),
                if (!isLoading && tag != null) tag!,
              ],
            ),
            TashilGap.md,
            if (isLoading) ...[
              const FractionallySizedBox(widthFactor: 0.6, child: TashilSkeleton(height: TashilSpacing.xxl)),
              TashilGap.sm,
              const FractionallySizedBox(widthFactor: 0.4, child: TashilSkeleton()),
            ] else ...[
              value,
              TashilGap.xs,
              note,
            ],
          ],
        ),
      ),
    );
  }
}
