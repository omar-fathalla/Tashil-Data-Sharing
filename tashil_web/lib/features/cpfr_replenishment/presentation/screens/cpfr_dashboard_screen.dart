import 'dart:async';

import 'package:flutter/material.dart';

import '../../../../core/data/data_refresh_mixin.dart';
import '../../../../core/design/components/tashil_banner.dart';
import '../../../../core/design/components/tashil_button_group.dart';
import '../../../../core/design/components/tashil_card.dart';
import '../../../../core/design/components/tashil_data_table.dart';
import '../../../../core/design/components/tashil_filter_chip_group.dart';
import '../../../../core/design/components/tashil_money_text.dart';
import '../../../../core/design/components/tashil_search_field.dart';
import '../../../../core/design/components/tashil_sheets.dart';
import '../../../../core/design/components/tashil_states.dart';
import '../../../../core/design/components/tashil_status_tag.dart';
import '../../../../core/design/layout.dart';
import '../../../../core/design/tokens.dart';
import '../../../../core/design/typography.dart';
import '../../../../core/network/api_client.dart';
import '../../../../core/utils/currency_formatter.dart';
import '../../../../core/utils/cost_coverage.dart';
import '../../../../core/utils/excel_export_service.dart';
import '../../../../core/utils/export_columns.dart';
import '../../../sell_in_returns/domain/sell_in_returns_models.dart' show arabicMonth;
import '../../../sell_out_analytics/presentation/widgets/chain_default_terms_note.dart';
import '../../data/cpfr_repository.dart';
import '../../domain/cpfr_export.dart';
import '../../domain/cpfr_models.dart';
import '../widgets/cpfr_kpi_card.dart';

part 'cpfr_sections.dart';

/// The four parts of the page, switched by one connected button group.
enum CpfrSection { reconciliation, stock, forecast, breakdown }

/// The table shown in [CpfrSection.breakdown].
enum CpfrBreakdown { regions, reps, returns }

const _sectionLabels = {
  CpfrSection.reconciliation: 'التوريد والكاشير',
  CpfrSection.stock: 'الرصيد وأمر الشراء',
  CpfrSection.forecast: 'التوقع والعلامات',
  CpfrSection.breakdown: 'المناطق والمرتجعات',
};

const _leadTimeOptions = [2, 4, 7, 14];
const _safetyOptions = [0, 3, 7, 14];
const _defaultLead = 4;
const _defaultSafety = 7;

/// Rows shown per table before «عرض المزيد».
const cpfrPageSize = 50;

/// Quiet time after a filter chip before the page reloads, so a run of taps sends one request.
const cpfrFilterDebounce = Duration(milliseconds: 300);

/// A chain holding at least this share of the period's supply gets the «all supply is here» banner.
const cpfrWholeSupplySharePct = 99.95;

/// «بيت الجملة (Beet El Gomla)» → «بيت الجملة». Latin-only labels stay.
String cpfrArabicLabel(String label) {
  final cleaned = label.replaceAll(RegExp(r'\s*\([^)]*[A-Za-z][^)]*\)'), '').trim();
  return cleaned.isEmpty ? label.trim() : cleaned;
}

/// Tone of a SKU × region stock status.
TashilStatusTone cpfrStatusTone(String status) => switch (status) {
      'urgent_replenishment' => TashilStatusTone.error,
      'overstock' => TashilStatusTone.warning,
      'optimal' => TashilStatusTone.success,
      _ => TashilStatusTone.neutral,
    };

/// CPFR: Sell-In vs. Cashier Sell-Out per month, the stock left at the chain, the suggested
/// purchase order per SKU × region, the month-end forecast, brands, regions, reps and returns.
/// Read-only: data comes from the Upload page.
class CPFRDashboardScreen extends StatefulWidget {
  final ApiClient apiClient;

  /// Optional injected repository (tests); defaults to one wrapping [apiClient].
  final CpfrRepository? repository;

  /// Opens the Upload page (the only place CPFR data is added).
  final VoidCallback? onOpenUpload;

  /// Clock for export filenames (tests).
  final DateTime Function()? now;

  const CPFRDashboardScreen({
    super.key,
    required this.apiClient,
    this.repository,
    this.onOpenUpload,
    this.now,
  });

  @override
  State<CPFRDashboardScreen> createState() => _CPFRDashboardScreenState();
}

class _CPFRDashboardScreenState extends State<CPFRDashboardScreen> with DataRefreshMixin<CPFRDashboardScreen> {
  @override
  void onBackendDataChanged() => _load();

  late CpfrRepository _repo;
  late String _lastTenantId;

  /// null = latest year / latest month of the year (resolved by the backend). Month 0 = whole year.
  int? _year;
  int? _month;
  int? _defaultYear;
  int? _defaultMonth;

  /// '' = all.
  String _chain = '';
  String _sector = '';
  String _region = '';
  String _status = '';
  int _lead = _defaultLead;
  int _safety = _defaultSafety;

  CpfrSection _section = CpfrSection.reconciliation;
  CpfrBreakdown _breakdown = CpfrBreakdown.regions;

  /// Set when the picked filters left the selected year without data and the page moved to the
  /// latest year that has some (e.g. a chain with 2025 data only); explained by a banner.
  int? _yearJumpFrom;

  bool _isLoading = true;
  String? _error;
  CPFRDashboardModel? _data;

  /// Bumped per request and per filter change so an older response never overwrites a newer one.
  int _requestSeq = 0;
  Timer? _debounce;

  final TextEditingController _search = TextEditingController();
  String _query = '';

  /// Per table: sorted column and direction.
  final Map<String, (int, bool)> _sort = {};

  /// Per table: rows currently shown.
  final Map<String, int> _shown = {};

  @override
  void initState() {
    super.initState();
    _repo = widget.repository ?? ApiCpfrRepository(widget.apiClient);
    _lastTenantId = widget.apiClient.tenantId;
    _load();
  }

  @override
  void didUpdateWidget(covariant CPFRDashboardScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.apiClient != widget.apiClient || _lastTenantId != widget.apiClient.tenantId) {
      _lastTenantId = widget.apiClient.tenantId;
      _repo = widget.repository ?? ApiCpfrRepository(widget.apiClient);
      _resetFilterState();
      _defaultYear = null;
      _defaultMonth = null;
      _data = null;
      _load();
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    super.dispose();
  }

  /// Skeletons only before the first response; a refetch keeps the page and shows a progress bar.
  bool get _showSkeleton => _isLoading && _data == null;
  bool get _refreshing => _isLoading && _data != null;

  /// The reconciliation section uses only what every response carries.
  bool _sectionReady(CpfrSection s) =>
      _data != null && (s == CpfrSection.reconciliation || _data!.hasSection(s.name));

  /// A table shows skeletons while its own rows are not loaded yet.
  bool get _tableLoading => _isLoading && !_sectionReady(_section);

  String get _role => widget.apiClient.currentUser?.role ?? '';
  CPFRScopeModel get _scope => _data?.scope ?? const CPFRScopeModel();
  bool get _chainLocked => _data?.scope.chainLocked ?? _role == 'chain_kam';
  bool get _regionLocked => _data?.scope.regionLocked ?? _role == 'field_supervisor';
  bool get _showFinancials => _scope.showFinancials;

  /// Something besides the data filters differs from a fresh page: section, table view or a sort.
  bool get _viewChanged =>
      _section != CpfrSection.reconciliation || _breakdown != CpfrBreakdown.regions || _sort.isNotEmpty;

  bool get _hasFilters =>
      (_year != null && _year != _defaultYear) ||
      (_month != null && _month != _defaultMonth) ||
      (!_chainLocked && _chain.isNotEmpty) ||
      _sector.isNotEmpty ||
      (!_regionLocked && _region.isNotEmpty) ||
      _status.isNotEmpty ||
      _lead != _defaultLead ||
      _safety != _defaultSafety ||
      _query.trim().isNotEmpty;

  void _resetFilterState() {
    _year = null;
    _month = null;
    _chain = '';
    _sector = '';
    _region = '';
    _status = '';
    _lead = _defaultLead;
    _safety = _defaultSafety;
    _query = '';
    _search.clear();
    _sort.clear();
    _shown.clear();
    _section = CpfrSection.reconciliation;
    _breakdown = CpfrBreakdown.regions;
    _yearJumpFrom = null;
  }

  CpfrQuery get _q => CpfrQuery(
        year: _year,
        month: _month,
        chain: _chainLocked || _chain.isEmpty ? null : _chain,
        sector: _sector.isEmpty ? null : _sector,
        region: _regionLocked || _region.isEmpty ? null : _region,
        stockStatus: _status.isEmpty ? null : _status,
        leadTimeDays: _lead,
        safetyStockDays: _safety,
        section: _section.name,
      );

  Future<void> _load({bool forceRefresh = false}) async {
    _debounce?.cancel();
    final seq = ++_requestSeq;
    setState(() {
      _isLoading = true;
      _error = null;
    });
    final result = await _repo.load(_q, forceRefresh: forceRefresh);
    if (!mounted || seq != _requestSeq) return;
    result.when(
      success: (r) {
        // A year that no longer has data (e.g. after a re-upload) falls back to the latest.
        if (_year != null && r.availableYears.isNotEmpty && !r.availableYears.contains(_year)) {
          _yearJumpFrom = _year;
          _year = null;
          _month = null;
          _load(forceRefresh: forceRefresh);
          return;
        }
        setState(() {
          _data = r;
          _isLoading = false;
          if (_year == null && r.year > 0) {
            _year = r.year;
            _defaultYear ??= r.year;
          }
          if (_month == null) {
            _month = r.month;
            if (_year == _defaultYear) _defaultMonth ??= r.month;
          }
          // Mirror what the server applied so a dropped or pinned value never lingers.
          _month = r.applied.month;
          if (!r.scope.chainLocked) _chain = r.applied.chain;
          _sector = r.applied.sector;
          if (!r.scope.regionLocked) _region = r.applied.region;
          _status = r.applied.stockStatus;
          _shown.clear();
        });
      },
      failure: (error) => setState(() {
        _data = null;
        _isLoading = false;
        _error = error.toString();
      }),
    );
  }

  void _set(VoidCallback change) => setState(change);

  /// Applies a filter at once on screen and reloads after [cpfrFilterDebounce] of quiet.
  void _setFilter(VoidCallback change) {
    _requestSeq++;
    setState(() {
      change();
      _isLoading = true;
      _error = null;
    });
    _debounce?.cancel();
    _debounce = Timer(cpfrFilterDebounce, _load);
  }

  void _setSection(CpfrSection s) {
    setState(() => _section = s);
    if (!_sectionReady(s) && _debounce?.isActive != true) _load();
  }

  void _clearFilters() {
    final reload = _hasFilters;
    setState(_resetFilterState);
    if (reload) _load();
  }

  String get _periodLabel => _data?.periodLabel ?? '';

  // ---- table helpers ----

  /// Sorts [rows] by the key of the table's sorted column (nulls last), keeping server order otherwise.
  List<T> _sorted<T>(String table, List<T> rows, List<Comparable<dynamic>? Function(T)?> keys) {
    final s = _sort[table];
    if (s == null || s.$1 >= keys.length || keys[s.$1] == null) return rows;
    final key = keys[s.$1]!;
    final out = [...rows];
    final idx = {for (var i = 0; i < out.length; i++) out[i]: i};
    out.sort((a, b) {
      final ka = key(a), kb = key(b);
      if (ka == null && kb == null) return idx[a]!.compareTo(idx[b]!);
      if (ka == null) return 1;
      if (kb == null) return -1;
      final c = ka.compareTo(kb);
      if (c != 0) return s.$2 ? c : -c;
      return idx[a]!.compareTo(idx[b]!);
    });
    return out;
  }

  void Function(int, bool) _onSort(String table) => (column, ascending) => setState(() {
        _sort[table] = (column, ascending);
      });

  int _visibleCount(String table, int total) => total < (_shown[table] ?? cpfrPageSize) ? total : (_shown[table] ?? cpfrPageSize);

  String _shownText(String table, int total) => 'ظاهر ${cpfrIntText(_visibleCount(table, total))} من ${cpfrIntText(total)}';

  Widget _moreButtons(String table, int total) {
    final visible = _visibleCount(table, total);
    if (_tableLoading || visible >= total) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: TashilSpacing.md),
      child: TashilButtonGroup(
        items: [
          TashilButtonItem(
            key: ValueKey('${table}_more'),
            label: 'عرض ${total - visible < cpfrPageSize ? total - visible : cpfrPageSize} كمان',
            icon: Icons.expand_more_rounded,
            kind: TashilButtonKind.tonal,
            onPressed: () => setState(() => _shown[table] = visible + cpfrPageSize),
          ),
          TashilButtonItem(
            key: ValueKey('${table}_all'),
            label: 'عرض الكل',
            icon: Icons.unfold_more_rounded,
            kind: TashilButtonKind.text,
            onPressed: () => setState(() => _shown[table] = total),
          ),
        ],
      ),
    );
  }

  Widget _emptyState(String title, String message, String keyName) => TashilEmptyState(
        key: ValueKey(keyName),
        icon: Icons.inventory_2_rounded,
        title: title,
        message: _hasFilters ? 'مفيش بيانات مطابقة للفلاتر الحالية' : message,
        action: _hasFilters
            ? TashilButtonGroup(
                items: [
                  TashilButtonItem(
                    key: ValueKey('${keyName}_clear'),
                    label: 'مسح الفلاتر',
                    icon: Icons.filter_alt_off_rounded,
                    kind: TashilButtonKind.tonal,
                    onPressed: _clearFilters,
                  ),
                ],
              )
            : null,
      );

  // ---- export ----

  /// The rows of the table on screen for the active section, in display order (search applied).
  ({String name, List<String> headers, List<List<Object>> rows}) get _exportData {
    final d = _data ?? const CPFRDashboardModel();
    final fin = _showFinancials;
    switch (_section) {
      case CpfrSection.reconciliation:
        return (name: 'التوريد_والكاشير', headers: ExportColumns.cpfrMonthly, rows: cpfrMonthlyCsvRows(_monthRows, showFinancials: fin));
      case CpfrSection.stock:
        return (name: 'أمر_الشراء', headers: ExportColumns.cpfrReplenishment, rows: cpfrPoCsvRows(_poRows, showFinancials: fin));
      case CpfrSection.forecast:
        return (name: 'العلامات', headers: ExportColumns.cpfrBrands, rows: cpfrBrandCsvRows(_brandRows));
      case CpfrSection.breakdown:
        return switch (_activeBreakdown) {
          CpfrBreakdown.regions => (name: 'المناطق', headers: ExportColumns.cpfrRegions, rows: cpfrRegionCsvRows(_regionRows)),
          CpfrBreakdown.reps => (name: 'المندوبين', headers: ExportColumns.cpfrReps, rows: cpfrRepCsvRows(_repRows)),
          CpfrBreakdown.returns => (
              name: 'المرتجعات',
              headers: ExportColumns.cpfrReturns,
              rows: cpfrReturnCsvRows(_sorted('returns', d.promoAndReturns.topReturnItems, _returnKeys)),
            ),
        };
    }
  }

  bool get _canExport => !_isLoading && _error == null && _data != null && _exportData.rows.isNotEmpty;

  void _export() {
    final e = _exportData;
    if (e.rows.isEmpty) return;
    final d = _data!;
    final csv = ExcelExportService.generateCsv(headers: e.headers, rows: e.rows);
    ExcelExportService.downloadCsv(cpfrCsvFilename(e.name, d.year, d.month, (widget.now ?? DateTime.now)()), csv);
  }

  // ---- build ----

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final margin = TashilLayout.of(context).margin;
    final d = _data;
    return SingleChildScrollView(
      padding: EdgeInsets.all(margin),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _header(theme),
          TashilGap.md,
          _sourceLine(theme),
          TashilGap.lg,
          SizedBox(
            height: TashilSpacing.xs,
            child: _refreshing ? const TashilLoadingState(key: ValueKey('cpfr_refreshing'), linear: true) : null,
          ),
          TashilGap.lg,
          if (_error != null)
            TashilCard(
              key: const ValueKey('cpfr_error'),
              child: TashilErrorState(
                title: 'تعذّر تحميل بيانات CPFR',
                message: _error,
                onRetry: () => _load(forceRefresh: true),
              ),
            )
          else if (!_isLoading && d != null && !d.dataReady)
            TashilCard(
              key: const ValueKey('cpfr_no_data'),
              child: TashilEmptyState(
                icon: Icons.upload_file_rounded,
                title: 'مفيش بيانات توريد أو كاشير لسه',
                message: 'ارفع شيت التوريد ومبيعات الكاشير من صفحة رفع البيانات عشان تظهر المقارنة وأمر الشراء.',
                action: widget.onOpenUpload == null
                    ? null
                    : TashilButtonGroup(
                        items: [
                          TashilButtonItem(
                            key: const ValueKey('cpfr_no_data_upload'),
                            label: 'رفع البيانات',
                            icon: Icons.upload_rounded,
                            kind: TashilButtonKind.tonal,
                            onPressed: widget.onOpenUpload,
                          ),
                        ],
                      ),
              ),
            )
          else ...[
            _filters(theme),
            TashilGap.xl,
            ..._banners(),
            TashilConnectedButtonGroup<CpfrSection>(
              key: const ValueKey('cpfr_sections'),
              segments: [
                for (final s in CpfrSection.values) TashilSegment(value: s, label: _sectionLabels[s]!),
              ],
              selected: _section,
              onChanged: _setSection,
            ),
            TashilGap.xl,
            switch (_section) {
              CpfrSection.reconciliation => _reconciliationSection(theme),
              CpfrSection.stock => _stockSection(theme),
              CpfrSection.forecast => _forecastSection(theme),
              CpfrSection.breakdown => _breakdownSection(theme),
            },
          ],
        ],
      ),
    );
  }

  Widget _header(ThemeData theme) {
    final title = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('التجديد وأوامر الشراء', style: theme.textTheme.headlineSmall),
        TashilGap.xs,
        Text(
          'التوريد قصاد مبيعات الكاشير شهر بشهر، والرصيد التقديري عند السلسلة، وأمر الشراء المقترح لكل صنف ومنطقة',
          style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
        ),
      ],
    );
    final actions = TashilButtonGroup(
      items: [
        TashilButtonItem(
          key: const ValueKey('cpfr_refresh'),
          label: 'تحديث',
          icon: Icons.refresh_rounded,
          kind: TashilButtonKind.tonal,
          isLoading: _isLoading,
          onPressed: () => _load(forceRefresh: true),
        ),
        TashilButtonItem(
          key: const ValueKey('cpfr_export'),
          label: 'تصدير',
          tooltip: 'تصدير بصيغة CSV',
          icon: Icons.download_rounded,
          kind: TashilButtonKind.outlined,
          onPressed: _canExport ? _export : null,
        ),
        TashilButtonItem(
          key: const ValueKey('cpfr_clear_filters'),
          label: 'مسح الفلاتر',
          icon: Icons.filter_alt_off_rounded,
          kind: TashilButtonKind.text,
          onPressed: _hasFilters || _viewChanged ? _clearFilters : null,
        ),
      ],
    );
    return LayoutBuilder(
      builder: (context, c) => c.maxWidth < TashilBreakpoint.expanded.minWidth
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [title, TashilGap.lg, actions],
            )
          : Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [Expanded(child: title), TashilGap.hLg, actions],
            ),
    );
  }

  /// Read-only data source: CPFR never uploads or seeds; it points to the Upload page.
  Widget _sourceLine(ThemeData theme) {
    final muted = theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    final file = _data?.sourceFilename ?? '';
    final text = Text(
      'المصدر: شيتات التوريد ومبيعات الكاشير المرفوعة على المنصة'
      '${file.isNotEmpty && file != cpfrNoValue ? ' · آخر ملف: $file' : ''}',
      key: const ValueKey('cpfr_source_line'),
      style: muted,
    );
    if (widget.onOpenUpload == null) return text;
    return Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: TashilSpacing.sm,
      runSpacing: TashilSpacing.xs,
      children: [
        text,
        TashilButtonGroup(
          items: [
            TashilButtonItem(
              key: const ValueKey('cpfr_open_upload'),
              label: 'رفع البيانات',
              icon: Icons.upload_rounded,
              kind: TashilButtonKind.text,
              onPressed: widget.onOpenUpload,
            ),
          ],
        ),
      ],
    );
  }

  Widget _filterRow(ThemeData theme, Key key, String label, Widget control) => Column(
        key: key,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: theme.textTheme.labelLarge),
          TashilGap.sm,
          control,
        ],
      );

  Widget _lockedValue(ThemeData theme, String value) => Wrap(
        spacing: TashilSpacing.sm,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(value, style: theme.textTheme.bodyLarge),
          const TashilStatusTag(label: 'حسب صلاحيتك', tone: TashilStatusTone.info, icon: Icons.lock_rounded, dense: true),
        ],
      );

  String _optionLabel(List<CPFROptionModel> options, String value) {
    for (final o in options) {
      if (o.value.toLowerCase() == value.toLowerCase()) return cpfrArabicLabel(o.label);
    }
    return value;
  }

  Widget _filters(ThemeData theme) {
    final d = _data ?? const CPFRDashboardModel();
    final years = [...d.availableYears]..sort((a, b) => b.compareTo(a));
    final selectedYear = _year ?? (years.isEmpty ? 0 : years.first);
    final yearSegments = <TashilSegment<int>>[
      for (final y in years.take(5)) TashilSegment(value: y, label: '$y'),
    ];
    if (years.isNotEmpty && selectedYear > 0 && !years.take(5).contains(selectedYear)) {
      yearSegments.add(TashilSegment(value: selectedYear, label: '$selectedYear'));
    }
    final months = [...d.availableMonths]..sort();
    final monthOptions = <TashilChipOption<int>>[
      const TashilChipOption(0, 'السنة كلها'),
      for (final m in months) TashilChipOption(m, arabicMonth(m)),
    ];
    final chainOptions = <TashilChipOption<String>>[
      const TashilChipOption('', 'كل السلاسل'),
      for (final c in d.chainOptions) TashilChipOption(c.value, cpfrArabicLabel(c.label)),
    ];
    final sectorOptions = <TashilChipOption<String>>[
      const TashilChipOption('', 'كل القطاعات'),
      for (final s in d.sectorOptions) TashilChipOption(s.value, s.label),
    ];
    final regionOptions = <TashilChipOption<String>>[
      const TashilChipOption('', 'كل المناطق'),
      for (final r in d.regionOptions) TashilChipOption(r.value, r.label),
    ];

    final rows = <Widget>[
      if (yearSegments.isNotEmpty)
        _filterRow(
          theme,
          const ValueKey('cpfr_filter_year'),
          'السنة',
          TashilConnectedButtonGroup<int>(
            shape: TashilConnectedShape.pill,
            segments: yearSegments,
            selected: selectedYear,
            onChanged: (y) => _setFilter(() {
              _year = y;
              _month = null;
              _yearJumpFrom = null;
            }),
          ),
        ),
      if (months.isNotEmpty)
        _filterRow(
          theme,
          const ValueKey('cpfr_filter_month'),
          'الشهر',
          TashilFilterChipGroup<int>(
            singleSelect: true,
            options: monthOptions,
            selected: {_month ?? 0},
            onChanged: (s) => _setFilter(() => _month = s.first),
          ),
        ),
      if (_chainLocked)
        _filterRow(theme, const ValueKey('cpfr_filter_chain_locked'), 'السلسلة',
            _lockedValue(theme, _optionLabel(d.chainOptions, _scope.chain)))
      else if (d.chainOptions.isNotEmpty)
        _filterRow(
          theme,
          const ValueKey('cpfr_filter_chain'),
          'السلسلة',
          TashilFilterChipGroup<String>(
            singleSelect: true,
            options: chainOptions,
            selected: {_chain},
            onChanged: (s) => _setFilter(() {
              _chain = s.first;
              _yearJumpFrom = null;
            }),
          ),
        ),
      if (d.sectorOptions.isNotEmpty)
        _filterRow(
          theme,
          const ValueKey('cpfr_filter_sector'),
          'القطاع',
          TashilFilterChipGroup<String>(
            singleSelect: true,
            options: sectorOptions,
            selected: {_sector},
            onChanged: (s) => _setFilter(() => _sector = s.first),
          ),
        ),
      if (_regionLocked)
        _filterRow(theme, const ValueKey('cpfr_filter_region_locked'), 'المنطقة',
            _lockedValue(theme, _optionLabel(d.regionOptions, _scope.region)))
      else if (d.regionOptions.isNotEmpty)
        _filterRow(
          theme,
          const ValueKey('cpfr_filter_region'),
          'المنطقة',
          TashilFilterChipGroup<String>(
            singleSelect: true,
            options: regionOptions,
            selected: {_region},
            onChanged: (s) => _setFilter(() => _region = s.first),
          ),
        ),
    ];

    return TashilCard(
      key: const ValueKey('cpfr_filters'),
      padding: TashilInsets.allLg,
      child: rows.isEmpty && _isLoading
          ? const Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                FractionallySizedBox(widthFactor: 0.3, child: TashilSkeleton()),
                TashilGap.md,
                FractionallySizedBox(widthFactor: 0.6, child: TashilSkeleton(height: TashilSpacing.xxl)),
              ],
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < rows.length; i++) ...[
                  if (i > 0) TashilGap.lg,
                  rows[i],
                ],
              ],
            ),
    );
  }

  List<Widget> _banners() {
    final d = _data;
    if (d == null) return const [];
    final out = <Widget>[];
    void add(Widget w) => out
      ..add(w)
      ..add(TashilGap.lg);
    if (d.isEstimated) {
      add(TashilBanner(
        key: const ValueKey('cpfr_estimate_banner'),
        tone: TashilStatusTone.warning,
        title: 'أرقام تقديرية',
        message: d.estimateNotes.join('\n'),
      ));
    }
    final jump = _yearJumpBanner(d);
    if (jump != null) add(jump);
    _chainBanners(d).forEach(add);
    if (d.pendingSellOutMonths.isNotEmpty) {
      final names = d.pendingSellOutMonths.map(arabicMonth).join('، ');
      add(TashilBanner(
        key: const ValueKey('cpfr_pending_banner'),
        tone: TashilStatusTone.info,
        title: 'شهور بانتظار مبيعات الكاشير',
        message: '$names ${d.year}: فيها توريد بس مفيش مبيعات كاشير لسه، فالرصيد آخر الشهر مش معروف '
            'ومش داخلة في نسبة التصريف.',
      ));
    }
    if (d.rejectedSellOutRows > 0) {
      add(TashilBanner(
        key: const ValueKey('cpfr_rejected_banner'),
        tone: TashilStatusTone.warning,
        title: 'صفوف كاشير مش محسوبة',
        message: '${cpfrIntText(d.rejectedSellOutRows)} صف كاشير تاريخه مش مفهوم فاتشال من الحساب. '
            'صحّح التاريخ في الشيت وارفعه تاني.',
      ));
    }
    if (_showFinancials && d.chainsWithoutDiscountProfile.isNotEmpty) {
      add(ChainDefaultTermsNote(
        chains: d.chainsWithoutDiscountProfile,
        singleChainView: _chain.isNotEmpty && _chain != 'all',
      ));
    }
    if (_showFinancials && d.missingCostItems.isNotEmpty) {
      add(TashilBanner(
        key: const ValueKey('cpfr_missing_cost_banner'),
        tone: TashilStatusTone.info,
        title: 'أصناف مالهاش تكلفة مصنع',
        message: '${cpfrIntText(d.missingCostItems.length)} صنف مبيعاتهم '
            '${TashilMoneyText.format(d.missingCostItems.fold<double>(0, (a, m) => a + m.salesValueEgp))} '
            'مش داخلين في هامش السلسلة لحد ما تتسجل تكلفتهم في كارتة الأصناف.',
        actionLabel: 'عرض الأصناف',
        onAction: _openMissingCost,
      ));
    }
    if (!_showFinancials) {
      add(const TashilBanner(
        key: ValueKey('cpfr_financials_hidden_banner'),
        tone: TashilStatusTone.info,
        message: 'التكلفة والهامش وأسماء المندوبين ظاهرة للإدارة بس.',
      ));
    }
    return out;
  }

  /// Why the page is on another year than the one the user was on: the picked chain has no data
  /// there (e.g. Beet El-Gomla has 2025 only).
  Widget? _yearJumpBanner(CPFRDashboardModel d) {
    final from = _yearJumpFrom;
    if (from == null || d.year <= 0 || d.year == from || _chain.isEmpty) return null;
    final label = _optionLabel(d.chainOptions, _chain);
    final years = ([...d.availableYears]..sort()).map((y) => '$y').join(' و');
    return TashilBanner(
      key: const ValueKey('cpfr_chain_year_banner'),
      tone: TashilStatusTone.info,
      title: '$label ليها بيانات $years بس',
      message: 'مفيش توريد ولا كاشير للسلسلة دي في $from، فالصفحة اتحوّلت لآخر فترة فيها بيانات: ${d.periodLabel}. '
          'اختار «كل السلاسل» عشان ترجع لـ $from.',
    );
  }

  /// Where the period's supply is recorded when it explains why a chain's figures look the way
  /// they do: one chain holds all of it, the picked chain has none, or some Cashier has no Sell-In.
  List<Widget> _chainBanners(CPFRDashboardModel d) {
    final out = <Widget>[];
    final breakdown = d.chainBreakdown;
    if (!_chainLocked && _chain.isNotEmpty && breakdown.length > 1) {
      CPFRChainBreakdownModel? picked;
      for (final b in breakdown) {
        if (b.selected) picked = b;
      }
      final label = _optionLabel(d.chainOptions, _chain);
      final suppliers = breakdown.where((b) => b.sellInNetEgp > 0).toList();
      if (picked != null && (picked.sellInSharePct ?? 0) >= cpfrWholeSupplySharePct) {
        out.add(TashilBanner(
          key: const ValueKey('cpfr_chain_all_supply_banner'),
          tone: TashilStatusTone.info,
          title: 'كل التوريد في الفترة دي متسجل على $label',
          message: 'السلاسل التانية مالهاش شيت توريد في الفترة دي، فصافي التوريد هنا هو نفسه بتاع كل السلاسل. '
              'مبيعات الكاشير ونسبة التصريف والرصيد والهامش محسوبين على $label بس.',
        ));
      } else if ((picked == null || picked.sellInNetEgp == 0) && suppliers.isNotEmpty) {
        final where = suppliers.map((b) => '${cpfrArabicLabel(b.label)} (${cpfrPctText(b.sellInSharePct)})').join('، ');
        out.add(TashilBanner(
          key: const ValueKey('cpfr_chain_no_supply_banner'),
          tone: TashilStatusTone.info,
          title: 'مفيش توريد متسجل على $label في الفترة دي',
          message: 'التوريد متسجل على: $where. عشان كده نسبة التصريف والرصيد مش معروفين للسلسلة دي.',
        ));
      }
    }
    final unmatched = d.summary.unmatchedSellOutEgp;
    if (_chain.isEmpty && unmatched != null && unmatched > 0) {
      final chains = d.summary.unmatchedSellOutChains.map(cpfrArabicLabel).join('، ');
      out.add(TashilBanner(
        key: const ValueKey('cpfr_unmatched_sell_out_banner'),
        tone: TashilStatusTone.info,
        title: 'مبيعات كاشير من غير توريد في نفس الشهر',
        message: '${TashilMoneyText.format(unmatched)} مبيعات كاشير${chains.isEmpty ? '' : ' لـ $chains'} '
            'داخلة في إجمالي الكاشير بس، ومش داخلة في نسبة التصريف والرصيد والهامش '
            'لأن مفيش توريد متسجل على نفس السلسلة في نفس الشهر.',
      ));
    }
    return out;
  }

  void _openMissingCost() {
    final items = _data?.missingCostItems ?? const <MissingCostItemModel>[];
    showTashilSideSheet<void>(
      context: context,
      title: 'أصناف مالهاش تكلفة مصنع',
      builder: (ctx) {
        final theme = Theme.of(ctx);
        final value = TashilType.tabular(theme.textTheme.bodyLarge ?? const TextStyle());
        return CpfrDetailsList(
          key: const ValueKey('cpfr_missing_cost_details'),
          lines: [
            for (final m in items)
              (
                m.skuName.isEmpty ? (m.itemCode.isEmpty ? m.barcode : m.itemCode) : m.skuName,
                TashilMoneyText(m.salesValueEgp, style: value),
              ),
          ],
        );
      },
    );
  }
}
