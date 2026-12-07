import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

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
import '../../../../core/utils/arabic_plural.dart';
import '../../../../core/utils/currency_formatter.dart';
import '../../../../core/utils/excel_export_service.dart';
import '../../../../core/utils/export_columns.dart';
import '../../../../core/utils/shared_display_prefix.dart';
import '../../data/sell_in_returns_repository.dart';
import '../../domain/sell_in_returns_models.dart';

/// Placeholder for a rate or change that has no meaning (gross 0, no previous month).
const returnsNoValue = '—';

final _qtyDisplay = NumberFormat('#,##0.##', 'en_US');
final _qtyCsv = NumberFormat('0.##', 'en_US');

/// Cartons with up to 2 decimals, trailing zeros trimmed (same rounding as the CSV).
String returnsQtyText(double qty) => _qtyDisplay.format(qty);

/// «12.5%», or «—» when the rate is undefined (gross 0).
String returnsPctText(double? pct) => pct == null ? returnsNoValue : '${pct.toStringAsFixed(1)}%';

/// Warning at [warningPct] and above, error at [errorPct] and above; null below.
/// One scale for cells, totals, monthly rows and KPIs.
TashilStatusTone? returnsRateTone(double? pct, double warningPct, double errorPct) {
  if (pct == null) return null;
  if (pct >= errorPct) return TashilStatusTone.error;
  if (pct >= warningPct) return TashilStatusTone.warning;
  return null;
}

/// «بيت الجملة (Beet El Gomla)» → «بيت الجملة». Latin-only labels stay.
String returnsChainLabel(String label) {
  final cleaned = label.replaceAll(RegExp(r'\s*\([^)]*[A-Za-z][^)]*\)'), '').trim();
  return cleaned.isEmpty ? label.trim() : cleaned;
}

/// Folds Arabic spelling variants for the branch / product pickers.
String _fold(String q) => q
    .replaceAll(RegExp('[\u064B-\u065F\u0670]'), '')
    .replaceAll('\u0640', '')
    .replaceAll(RegExp('[أإآٱ]'), 'ا')
    .replaceAll('ة', 'ه')
    .replaceAll('ى', 'ي')
    .toLowerCase()
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();

String _short(String s, [int max = 32]) => s.length <= max ? s : '${s.substring(0, max - 1)}…';

/// CSV rows for [ExportColumns.sellInReturns]: one row per branch × visible month (empty cells
/// for months without data), the branch total, then unallocated and the branch grand total.
List<List<Object>> buildSellInReturnsCsvRows(
  SellInReturnsReport r, {
  required List<SellInReturnsBranchRow> branches,
  required String Function(SellInReturnsBranchRow) displayName,
  required String Function(String chain, String chainName) chainLabel,
}) {
  String money(double v) => v.toStringAsFixed(2);
  String pct(double? v) => v == null ? returnsNoValue : v.toStringAsFixed(2);
  List<Object> values(SellInReturnsCell? c) => c == null
      ? const ['', '', '', '', '']
      : [
          money(c.grossValueEgp),
          money(c.returnsValueEgp),
          _qtyCsv.format(c.returnsQty),
          money(c.netValueEgp),
          pct(c.returnPctOfGross),
        ];
  String monthLabel(int m) => '${arabicMonth(m)} ${r.year}';
  final rows = <List<Object>>[];
  for (final b in branches) {
    final head = [displayName(b), b.branchKey, chainLabel(b.chain, b.chainName), b.region];
    for (final m in r.months) {
      rows.add([...head, monthLabel(m), ...values(b.byMonth[m])]);
    }
    rows.add([...head, 'الإجمالي', ...values(b.total)]);
  }
  if (r.unallocated.rows > 0) {
    const head = ['غير موزع على فرع', '', '', ''];
    for (final m in r.months) {
      rows.add([...head, monthLabel(m), ...values(r.unallocated.byMonth[m])]);
    }
    rows.add([...head, 'الإجمالي', ...values(r.unallocated.total)]);
  }
  if (branches.isNotEmpty) {
    rows.add(['إجمالي الفروع', '', '', '', 'الإجمالي', ...values(r.grandTotal)]);
  }
  return rows;
}

const _all = 'الكل';

/// المرتجعات: Sell-In returns per branch and month — gross, returns, signed net and return
/// rate, with the month-over-month change of the latest (or selected) month.
class SellInReturnsScreen extends StatefulWidget {
  final ApiClient apiClient;

  /// Optional injected repository (tests); defaults to one wrapping [apiClient].
  final SellInReturnsRepository? repository;

  const SellInReturnsScreen({
    super.key,
    required this.apiClient,
    this.repository,
  });

  @override
  State<SellInReturnsScreen> createState() => _SellInReturnsScreenState();
}

class _SellInReturnsScreenState extends State<SellInReturnsScreen> with DataRefreshMixin<SellInReturnsScreen> {
  @override
  void onBackendDataChanged() => _load();

  late SellInReturnsRepository _repo;
  late String _lastTenantId;

  /// null = the latest year with data (resolved by the backend).
  int? _year;

  /// The latest year with data, i.e. the default [_year]; not an active filter.
  int? _defaultYear;
  int _month = 0;
  String _chain = _all;
  String _group = _all;

  /// Exact branch / product keys from the option lists ('' = all).
  String _branch = '';
  String _product = '';

  bool _isLoading = true;
  String? _error;
  SellInReturnsReport _report = const SellInReturnsReport();

  /// Bumped per request so an older response never overwrites a newer one.
  int _requestSeq = 0;

  final TextEditingController _branchSearch = TextEditingController();
  final TextEditingController _productSearch = TextEditingController();
  String _branchQuery = '';
  String _productQuery = '';

  bool _pivotPct = false;
  int? _pivotSortColumn;
  bool _pivotSortAscending = false;

  @override
  void initState() {
    super.initState();
    _repo = widget.repository ?? ApiSellInReturnsRepository(widget.apiClient);
    _lastTenantId = widget.apiClient.tenantId;
    _load();
  }

  @override
  void didUpdateWidget(covariant SellInReturnsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.apiClient != widget.apiClient || _lastTenantId != widget.apiClient.tenantId) {
      _lastTenantId = widget.apiClient.tenantId;
      _repo = widget.repository ?? ApiSellInReturnsRepository(widget.apiClient);
      _resetFilterState();
      _defaultYear = null;
      _report = const SellInReturnsReport();
      _load();
    }
  }

  @override
  void dispose() {
    _branchSearch.dispose();
    _productSearch.dispose();
    super.dispose();
  }

  bool get _isKam {
    final u = widget.apiClient.currentUser;
    return u?.role == 'chain_kam' && (u?.assignedChain ?? '').isNotEmpty;
  }

  bool get _hasFilters =>
      (_year ?? _defaultYear) != _defaultYear ||
      _month != 0 ||
      (!_isKam && _chain != _all) ||
      _group != _all ||
      _branch.isNotEmpty ||
      _product.isNotEmpty ||
      _branchQuery.trim().isNotEmpty ||
      _productQuery.trim().isNotEmpty;

  /// A branch belongs to the period it was picked in, so a new year starts on «كل الفروع».
  void _resetBranch() {
    _branch = '';
    _branchQuery = '';
    _branchSearch.clear();
  }

  void _resetFilterState() {
    _year = null;
    _month = 0;
    _chain = _all;
    _group = _all;
    _branch = '';
    _product = '';
    _branchQuery = '';
    _productQuery = '';
    _branchSearch.clear();
    _productSearch.clear();
    _pivotSortColumn = null;
  }

  SellInReturnsQuery get _query => SellInReturnsQuery(
        year: _year,
        month: _month == 0 ? null : _month,
        chain: _isKam || _chain == _all ? null : _chain,
        branch: _branch.isEmpty ? null : _branch,
        product: _product.isEmpty ? null : _product,
        productGroup: _group == _all ? null : _group,
      );

  Future<void> _load({bool forceRefresh = false}) async {
    final seq = ++_requestSeq;
    setState(() {
      _isLoading = true;
      _error = null;
    });
    final result = await _repo.load(_query, forceRefresh: forceRefresh);
    if (!mounted || seq != _requestSeq) return;
    result.when(
      success: (r) {
        // A year that no longer has data (e.g. after a re-upload) falls back to the latest.
        if (_year != null && r.availableYears.isNotEmpty && !r.availableYears.contains(_year)) {
          _year = null;
          _month = 0;
          _resetBranch();
          _load(forceRefresh: forceRefresh);
          return;
        }
        setState(() {
          _report = r;
          _isLoading = false;
          if (_year == null && r.year > 0) {
            _year = r.year;
            _defaultYear = r.year;
          }
          _defaultYear ??= r.availableYears.isEmpty ? null : r.availableYears.last;
          // The server drops values that are not options in the new scope; mirror it so a
          // hidden filter never stays in the state or the next query.
          _month = r.applied.month;
          if (!_isKam) _chain = r.applied.chain.isEmpty ? _all : r.applied.chain;
          _group = r.applied.productGroup.isEmpty ? _all : r.applied.productGroup;
          _branch = r.applied.branch;
          _product = r.applied.product;
          if (_pivotSortColumn != null && _pivotSortColumn! > r.months.length + 1) {
            _pivotSortColumn = null;
          }
        });
      },
      failure: (error) => setState(() {
        _report = const SellInReturnsReport();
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

  double get _warn => _report.warningPct;
  double get _err => _report.errorPct;

  Map<String, String> get _displayNames => displayNamesWithoutSharedPrefix(
        _report.branchOptions.isEmpty
            ? _report.branches.map((b) => b.branchName)
            : _report.branchOptions.map((o) => o.name),
      );

  String _branchName(SellInReturnsBranchRow b) {
    final name = b.branchName.isEmpty ? b.branchKey : b.branchName;
    return _displayNames[name] ?? name;
  }

  String _chainName(String chain, String chainName) {
    if (chainName.isNotEmpty) return returnsChainLabel(chainName);
    for (final c in _report.chains) {
      if (c.key == chain) return returnsChainLabel(c.name);
    }
    return chain;
  }

  String get _periodLabel {
    final y = _year ?? _report.year;
    final yearText = y > 0 ? '$y' : '';
    if (_month == 0) return yearText;
    return '${arabicMonth(_month)} $yearText';
  }

  SellInReturnsCell? _pivotValue(SellInReturnsBranchRow b, int column) {
    final months = _report.months;
    if (column >= 1 && column <= months.length) return b.byMonth[months[column - 1]];
    return b.total;
  }

  List<SellInReturnsBranchRow> get _pivotRows {
    final rows = [..._report.branches];
    final col = _pivotSortColumn;
    if (col == null) return rows;
    int compare(SellInReturnsBranchRow a, SellInReturnsBranchRow b) {
      if (col == 0) return _branchName(a).compareTo(_branchName(b));
      final ca = _pivotValue(a, col), cb = _pivotValue(b, col);
      final va = _pivotPct ? (ca?.returnPctOfGross ?? -1) : (ca?.returnsValueEgp ?? -1);
      final vb = _pivotPct ? (cb?.returnPctOfGross ?? -1) : (cb?.returnsValueEgp ?? -1);
      return va.compareTo(vb);
    }

    rows.sort((a, b) {
      final c = compare(a, b);
      if (c != 0) return _pivotSortAscending ? c : -c;
      return a.branchKey.compareTo(b.branchKey);
    });
    return rows;
  }

  void _export() {
    final r = _report;
    final csv = ExcelExportService.generateCsv(
      headers: ExportColumns.sellInReturns,
      rows: buildSellInReturnsCsvRows(
        r,
        branches: _pivotRows,
        displayName: _branchName,
        chainLabel: _chainName,
      ),
    );
    final month = _month > 0 ? _month.toString().padLeft(2, '0') : 'all';
    ExcelExportService.downloadCsv('returns_${r.year}_$month.csv', csv);
  }

  void _openBranch(SellInReturnsBranchRow b) {
    showTashilSideSheet<void>(
      context: context,
      title: _branchName(b),
      builder: (ctx) => _BranchDetails(
        row: b,
        months: _report.months,
        year: _report.year,
        chainLabel: _chainName(b.chain, b.chainName),
        periodLabel: _periodLabel,
        warningPct: _warn,
        errorPct: _err,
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
              key: const ValueKey('returns_error'),
              child: TashilErrorState(
                title: 'تعذّر تحميل تقرير المرتجعات',
                message: _error,
                onRetry: () => _load(forceRefresh: true),
              ),
            )
          else ...[
            if (!_isLoading && _report.unallocated.rows > 0) ...[
              _unallocatedBanner(),
              TashilGap.lg,
            ],
            _kpis(theme),
            if (_report.returnRule.isNotEmpty) ...[
              TashilGap.sm,
              Text(
                _report.returnRule,
                key: const ValueKey('returns_rule'),
                style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
              ),
            ],
            TashilGap.xl,
            _monthlyTable(theme),
            TashilGap.xl,
            _pivotTable(theme),
            TashilGap.xl,
            _topProductsTable(theme),
          ],
        ],
      ),
    );
  }

  Widget _header(ThemeData theme) {
    final title = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('المرتجعات', style: theme.textTheme.headlineSmall),
        TashilGap.xs,
        Text(
          'مرتجعات التوريد لكل فرع وشهر: الإجمالي والمرتجع والصافي ونسبة المرتجع، ومقارنة بالشهر اللي قبله',
          style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
        ),
      ],
    );
    final actions = TashilButtonGroup(
      items: [
        TashilButtonItem(
          key: const ValueKey('returns_refresh'),
          label: 'تحديث',
          icon: Icons.refresh_rounded,
          kind: TashilButtonKind.tonal,
          isLoading: _isLoading,
          onPressed: () => _load(forceRefresh: true),
        ),
        TashilButtonItem(
          key: const ValueKey('returns_export'),
          label: 'تصدير',
          tooltip: 'تصدير بصيغة CSV',
          icon: Icons.download_rounded,
          kind: TashilButtonKind.outlined,
          onPressed: _isLoading || _error != null || _report.isEmpty ? null : _export,
        ),
        TashilButtonItem(
          key: const ValueKey('returns_clear_filters'),
          label: 'مسح الفلاتر',
          icon: Icons.filter_alt_off_rounded,
          kind: TashilButtonKind.text,
          onPressed: _hasFilters ? _clearFilters : null,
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

  Widget _filterRow(ThemeData theme, Key key, String label, Widget control) => Column(
        key: key,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: theme.textTheme.labelLarge),
          TashilGap.sm,
          control,
        ],
      );

  /// Search field + up to 8 matching options as chips; picking one filters on its exact key.
  Widget _picker(
    ThemeData theme, {
    required String id,
    required String label,
    required String allLabel,
    required String hint,
    required TextEditingController controller,
    required String query,
    required ValueChanged<String> onQuery,
    required List<SellInReturnsOption> options,
    required String selected,
    required ValueChanged<String> onSelected,
    required String Function(SellInReturnsOption) optionLabel,
  }) {
    final q = _fold(query);
    final matches = q.isEmpty
        ? const <SellInReturnsOption>[]
        : options.where((o) => _fold(o.name).contains(q) || _fold(o.key).contains(q)).toList();
    final selectedOption = options.where((o) => o.key == selected).firstOrNull;
    final chipOptions = <TashilChipOption<String>>[
      TashilChipOption(_all, allLabel),
      if (selectedOption != null && !matches.take(8).contains(selectedOption))
        TashilChipOption(selectedOption.key, _short(optionLabel(selectedOption))),
      for (final o in matches.take(8)) TashilChipOption(o.key, _short(optionLabel(o))),
    ];
    final muted = theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    return _filterRow(
      theme,
      ValueKey(id),
      label,
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TashilSearchField(
            key: ValueKey('${id}_search'),
            controller: controller,
            hintText: hint,
            onChanged: (v) => setState(() => onQuery(v)),
            onCleared: () => setState(() => onQuery('')),
          ),
          TashilGap.sm,
          TashilFilterChipGroup<String>(
            singleSelect: true,
            options: chipOptions,
            selected: {selected.isEmpty ? _all : selected},
            onChanged: (s) {
              final v = s.first;
              controller.clear();
              _setFilter(() {
                onQuery('');
                onSelected(v == _all ? '' : v);
              });
            },
          ),
          if (q.isNotEmpty && matches.isEmpty) ...[
            TashilGap.xs,
            Text('مفيش نتايج مطابقة', style: muted),
          ] else if (matches.length > 8) ...[
            TashilGap.xs,
            Text('ظاهر 8 من ${matches.length}، كمّل كتابة عشان تضيّق البحث', style: muted),
          ],
        ],
      ),
    );
  }

  Widget _filters(ThemeData theme) {
    final r = _report;
    final years = [...r.availableYears]..sort((a, b) => b.compareTo(a));
    final selectedYear = _year ?? (years.isEmpty ? 0 : years.first);
    final yearSegments = <TashilSegment<int>>[
      for (final y in years.take(5)) TashilSegment(value: y, label: '$y'),
    ];
    if (years.isNotEmpty && selectedYear > 0 && !years.take(5).contains(selectedYear)) {
      yearSegments.add(TashilSegment(value: selectedYear, label: '$selectedYear'));
    }
    final monthOptions = <TashilChipOption<int>>[
      const TashilChipOption(0, 'كل الشهور'),
      for (final m in r.availableMonths) TashilChipOption(m, arabicMonth(m)),
    ];
    final chainOptions = <TashilChipOption<String>>[
      const TashilChipOption(_all, 'كل السلاسل'),
      for (final c in r.chains) TashilChipOption(c.key, returnsChainLabel(c.name)),
    ];
    final groupOptions = <TashilChipOption<String>>[
      const TashilChipOption(_all, 'كل المجموعات'),
      for (final g in r.productGroups) TashilChipOption(g.key, _short(g.name, 28)),
    ];

    return TashilCard(
      key: const ValueKey('returns_filters'),
      padding: TashilInsets.allLg,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (yearSegments.isNotEmpty) ...[
            _filterRow(
              theme,
              const ValueKey('returns_filter_year'),
              'السنة',
              TashilConnectedButtonGroup<int>(
                shape: TashilConnectedShape.pill,
                segments: yearSegments,
                selected: selectedYear,
                onChanged: (y) => _setFilter(() {
                  _year = y;
                  _month = 0;
                  _resetBranch();
                }),
              ),
            ),
            TashilGap.lg,
          ],
          _filterRow(
            theme,
            const ValueKey('returns_filter_month'),
            'الشهر',
            TashilFilterChipGroup<int>(
              singleSelect: true,
              options: monthOptions,
              selected: {_month},
              onChanged: (s) => _setFilter(() => _month = s.first),
            ),
          ),
          if (!_isKam && r.chains.isNotEmpty) ...[
            TashilGap.lg,
            _filterRow(
              theme,
              const ValueKey('returns_filter_chain'),
              'السلسلة',
              TashilFilterChipGroup<String>(
                singleSelect: true,
                options: chainOptions,
                selected: {_chain},
                onChanged: (s) => _setFilter(() => _chain = s.first),
              ),
            ),
          ],
          if (r.productGroups.isNotEmpty) ...[
            TashilGap.lg,
            _filterRow(
              theme,
              const ValueKey('returns_filter_group'),
              'مجموعة الأصناف',
              TashilFilterChipGroup<String>(
                singleSelect: true,
                options: groupOptions,
                selected: {_group},
                onChanged: (s) => _setFilter(() => _group = s.first),
              ),
            ),
          ],
          TashilGap.lg,
          _picker(
            theme,
            id: 'returns_filter_branch',
            label: 'الفرع',
            allLabel: 'كل الفروع',
            hint: 'ابحث باسم الفرع أو كوده',
            controller: _branchSearch,
            query: _branchQuery,
            onQuery: (v) => _branchQuery = v,
            options: r.branchOptions,
            selected: _branch,
            onSelected: (v) => _branch = v,
            optionLabel: (o) => _displayNames[o.name] ?? o.name,
          ),
          TashilGap.lg,
          _picker(
            theme,
            id: 'returns_filter_product',
            label: 'الصنف',
            allLabel: 'كل الأصناف',
            hint: 'ابحث باسم الصنف أو كوده',
            controller: _productSearch,
            query: _productQuery,
            onQuery: (v) => _productQuery = v,
            options: r.productOptions,
            selected: _product,
            onSelected: (v) => _product = v,
            optionLabel: (o) => o.name,
          ),
        ],
      ),
    );
  }

  Widget _unallocatedBanner() {
    final u = _report.unallocated.total;
    return TashilBanner(
      key: const ValueKey('returns_unallocated_banner'),
      tone: TashilStatusTone.info,
      title: 'توريد ومرتجعات غير موزعة على فرع',
      message: '${TashilMoneyText.format(u.returnsValueEgp)} مرتجعات و${TashilMoneyText.format(u.grossValueEgp)} توريد '
          'من غير فرع محدد. محسوبين في المؤشرات والجدول الشهري، بس مش ظاهرين في جدول الفروع.',
    );
  }

  Widget _kpis(ThemeData theme) {
    final k = _report.kpis;
    final c = k.cell;
    final muted = theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    final big = TashilType.emphasized(theme.textTheme, TashilTextRole.headlineSmall);
    final rateTone = returnsRateTone(c.returnPctOfGross, _warn, _err);
    // No data at all: «—», never a fabricated «0 ج.م».
    final none = _report.isEmpty;
    Widget money(double v, String key, {bool signed = false}) => none
        ? Text(returnsNoValue, key: ValueKey(key), style: TashilType.tabular(big))
        : TashilMoneyText(v, key: ValueKey(key), style: big, negativeIsError: signed);

    final String momNote;
    if (k.focusMonth == 0) {
      momNote = 'مفيش بيانات في الفترة دي';
    } else if (!k.prevHasData) {
      momNote = 'مفيش بيانات لشهر ${arabicMonth(k.prevMonth)} ${k.prevYear} للمقارنة';
    } else if (k.momChangePct == null) {
      momNote = 'شهر ${arabicMonth(k.prevMonth)} ${k.prevYear} مفيهوش مرتجعات للمقارنة';
    } else {
      momNote = '${arabicMonth(k.focusMonth)} ${k.focusYear} مقابل ${arabicMonth(k.prevMonth)} ${k.prevYear}';
    }

    final cards = <Widget>[
      _KpiCard(
        key: const ValueKey('returns_kpi_returns'),
        label: 'قيمة المرتجعات',
        isLoading: _isLoading,
        value: money(c.returnsValueEgp, 'returns_kpi_returns_value'),
        note: Text(
          none
              ? 'مفيش بيانات في الفترة دي'
              : c.reversalsValueEgp > 0
                  ? '${returnsQtyText(c.returnsQty)} كرتونة · إلغاء فواتير مكررة بـ${TashilMoneyText.format(c.reversalsValueEgp)} مش محسوبة كمرتجع'
                  : '${returnsQtyText(c.returnsQty)} كرتونة',
          key: const ValueKey('returns_kpi_returns_note'),
          style: muted,
        ),
      ),
      _KpiCard(
        key: const ValueKey('returns_kpi_rate'),
        label: 'نسبة المرتجع',
        isLoading: _isLoading,
        tag: rateTone == null
            ? null
            : TashilStatusTag(
                label: rateTone == TashilStatusTone.error ? 'عالية' : 'تحت الملاحظة',
                tone: rateTone,
              ),
        value: Text(returnsPctText(c.returnPctOfGross),
            key: const ValueKey('returns_kpi_rate_value'), style: TashilType.tabular(big)),
        note: Text(none ? 'مفيش توريد في الفترة دي' : 'من إجمالي توريد ${TashilMoneyText.format(c.grossValueEgp)}',
            style: muted),
      ),
      _KpiCard(
        key: const ValueKey('returns_kpi_net'),
        label: 'الصافي بعد المرتجعات',
        isLoading: _isLoading,
        value: money(c.netValueEgp, 'returns_kpi_net_value', signed: true),
        note: Text('الإجمالي ناقص المرتجعات', style: muted),
      ),
      _KpiCard(
        key: const ValueKey('returns_kpi_mom'),
        label: 'التغير عن الشهر اللي قبله',
        isLoading: _isLoading,
        tag: k.focusPartial
            ? const TashilStatusTag(
                key: ValueKey('returns_kpi_mom_partial'),
                label: 'الشهر لسه ما خلصش',
                tone: TashilStatusTone.warning,
                icon: Icons.schedule_rounded,
              )
            : null,
        value: Text(
          k.momChangePct == null ? returnsNoValue : CurrencyFormatter.formatSignedPct(k.momChangePct!),
          key: const ValueKey('returns_kpi_mom_value'),
          style: TashilType.tabular(big),
        ),
        note: Text(momNote, key: const ValueKey('returns_kpi_mom_note'), style: muted),
      ),
    ];
    return LayoutBuilder(
      builder: (context, box) {
        if (box.maxWidth < TashilBreakpoint.medium.minWidth) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < cards.length; i++) ...[
                if (i > 0) TashilGap.md,
                cards[i],
              ],
            ],
          );
        }
        if (box.maxWidth < TashilBreakpoint.large.minWidth) {
          Widget pair(int a) => Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [Expanded(child: cards[a]), TashilGap.hLg, Expanded(child: cards[a + 1])],
              );
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [pair(0), TashilGap.lg, pair(2)],
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (var i = 0; i < cards.length; i++) ...[
              if (i > 0) TashilGap.hLg,
              Expanded(child: cards[i]),
            ],
          ],
        );
      },
    );
  }

  DataCell _rateCell(double? pct) {
    final tone = returnsRateTone(pct, _warn, _err);
    if (tone == null) return TashilTableCells.number(returnsPctText(pct));
    return TashilTableCells.status(returnsPctText(pct), tone: tone);
  }

  Widget _emptyState(String title, String message, String keyName) => TashilEmptyState(
        key: ValueKey(keyName),
        icon: Icons.assignment_return_rounded,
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

  Widget _monthlyTable(ThemeData theme) {
    final months = _report.monthly;
    final anyPartial = months.any((m) => m.partial);
    final headings = <(String, bool)>[
      ('الشهر', false),
      ('إجمالي التوريد', true),
      ('قيمة المرتجع', true),
      ('الصافي', true),
      ('نسبة المرتجع', true),
      if (anyPartial) ('ملاحظة', false),
    ];
    return TashilDataTable(
      key: const ValueKey('returns_monthly_table'),
      title: 'المرتجعات شهر بشهر',
      subtitle: _isLoading ? 'جارٍ التحميل' : '${_report.year > 0 ? _report.year : ''} · كل الشهور',
      semanticsLabel: 'جدول المرتجعات الشهري',
      isLoading: _isLoading,
      emptyState: _emptyState('مفيش بيانات شهرية', 'مفيش توريد ولا مرتجعات في السنة دي', 'returns_monthly_empty'),
      columns: [
        for (final (label, numeric) in headings) TashilTableCells.column(label, numeric: numeric),
      ],
      rows: [
        for (final m in months)
          DataRow(
            key: ValueKey('returns_month_${m.month}'),
            selected: _month == m.month,
            cells: [
              TashilTableCells.text(arabicMonth(m.month)),
              TashilTableCells.money(m.cell.grossValueEgp),
              TashilTableCells.money(m.cell.returnsValueEgp),
              TashilTableCells.money(m.cell.netValueEgp, negativeIsError: true),
              _rateCell(m.cell.returnPctOfGross),
              if (anyPartial)
                m.partial
                    ? TashilTableCells.status('الشهر لسه ما خلصش',
                        tone: TashilStatusTone.warning, icon: Icons.schedule_rounded)
                    : TashilTableCells.text(''),
            ],
          ),
      ],
    );
  }

  DataCell _pivotCell(SellInReturnsCell? c) {
    if (c == null) return TashilTableCells.number(returnsNoValue);
    final tone = returnsRateTone(c.returnPctOfGross, _warn, _err);
    final label = _pivotPct ? returnsPctText(c.returnPctOfGross) : TashilMoneyText.format(c.returnsValueEgp);
    if (tone != null) return TashilTableCells.status(label, tone: tone);
    return _pivotPct ? TashilTableCells.number(label) : TashilTableCells.money(c.returnsValueEgp);
  }

  Widget _pivotTable(ThemeData theme) {
    final r = _report;
    final rows = _pivotRows;
    final strong = TashilType.emphasized(theme.textTheme, TashilTextRole.bodyMedium);
    void onSort(int column, bool ascending) => setState(() {
          _pivotSortColumn = column;
          _pivotSortAscending = ascending;
        });
    final subtitle = _isLoading
        ? 'جارٍ التحميل'
        : '${countSupplyAccounts(r.branches.length)} · $_periodLabel · '
            '${_pivotPct ? 'نسبة المرتجع من التوريد' : 'قيمة المرتجعات'} · '
            'تحت الملاحظة من ${_warn.toStringAsFixed(0)}% وعالية من ${_err.toStringAsFixed(0)}%';
    return TashilDataTable(
      key: const ValueKey('returns_pivot_table'),
      title: 'الفروع × الشهور',
      subtitle: subtitle,
      semanticsLabel: 'جدول مرتجعات الفروع لكل شهر',
      isLoading: _isLoading,
      sortColumnIndex: _pivotSortColumn,
      sortAscending: _pivotSortAscending,
      trailing: TashilConnectedButtonGroup<bool>(
        key: const ValueKey('returns_pivot_mode'),
        segments: const [
          TashilSegment(value: false, label: 'القيمة'),
          TashilSegment(value: true, label: 'النسبة'),
        ],
        selected: _pivotPct,
        onChanged: (v) => setState(() => _pivotPct = v),
      ),
      emptyState: _emptyState('مفيش فروع', 'مفيش مرتجعات فروع في الفترة دي', 'returns_pivot_empty'),
      columns: [
        TashilTableCells.column('الفرع', onSort: onSort),
        for (final m in r.months) TashilTableCells.column(arabicMonth(m), numeric: true, onSort: onSort),
        TashilTableCells.column('الإجمالي', numeric: true, onSort: onSort),
      ],
      rows: [
        for (final b in rows)
          DataRow(
            key: ValueKey('returns_branch_${b.branchKey}'),
            cells: [
              TashilTableCells.text(_branchName(b), onTap: () => _openBranch(b)),
              for (final m in r.months) _pivotCell(b.byMonth[m]),
              _pivotCell(b.total),
            ],
          ),
        if (rows.isNotEmpty)
          DataRow(
            key: const ValueKey('returns_pivot_total'),
            cells: [
              TashilTableCells.text('إجمالي الفروع', style: strong),
              for (final m in r.months) _pivotCell(r.columnTotals[m]),
              _pivotCell(r.grandTotal),
            ],
          ),
      ],
    );
  }

  Widget _topProductsTable(ThemeData theme) {
    final products = _report.topProducts;
    return TashilDataTable(
      key: const ValueKey('returns_top_products_table'),
      title: 'أكتر الأصناف مرتجعات',
      subtitle: _isLoading ? 'جارٍ التحميل' : _periodLabel,
      semanticsLabel: 'جدول أكتر الأصناف مرتجعات',
      isLoading: _isLoading,
      emptyState: _emptyState('مفيش مرتجعات أصناف', 'مفيش أصناف عليها مرتجعات في الفترة دي', 'returns_top_empty'),
      columns: [
        TashilTableCells.column('الترتيب', numeric: true),
        TashilTableCells.column('الصنف'),
        TashilTableCells.column('المجموعة'),
        TashilTableCells.column('قيمة المرتجع', numeric: true),
        TashilTableCells.column('الكمية (كرتونة)', numeric: true),
        TashilTableCells.column('نسبة المرتجع', numeric: true),
        TashilTableCells.column('من إجمالي المرتجعات', numeric: true),
      ],
      rows: [
        for (final p in products)
          DataRow(
            key: ValueKey('returns_product_${p.productCode}'),
            cells: [
              TashilTableCells.number('${p.rank}'),
              TashilTableCells.text(p.productName.isEmpty ? p.productCode : p.productName),
              TashilTableCells.text(p.productGroup),
              TashilTableCells.money(p.returnsValueEgp),
              TashilTableCells.number(returnsQtyText(p.returnsQty)),
              _rateCell(p.returnPctOfGross),
              TashilTableCells.number(returnsPctText(p.shareOfReturns)),
            ],
          ),
      ],
    );
  }
}

class _KpiCard extends StatelessWidget {
  const _KpiCard({
    super.key,
    required this.label,
    required this.value,
    required this.note,
    required this.isLoading,
    this.tag,
  });

  final String label;
  final Widget value;
  final Widget note;
  final Widget? tag;
  final bool isLoading;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return TashilCard(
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
            const FractionallySizedBox(
              widthFactor: 0.6,
              child: TashilSkeleton(height: TashilSpacing.xxl),
            ),
            TashilGap.sm,
            const FractionallySizedBox(widthFactor: 0.4, child: TashilSkeleton()),
          ] else ...[
            value,
            TashilGap.xs,
            note,
          ],
        ],
      ),
    );
  }
}

class _BranchDetails extends StatelessWidget {
  const _BranchDetails({
    required this.row,
    required this.months,
    required this.year,
    required this.chainLabel,
    required this.periodLabel,
    required this.warningPct,
    required this.errorPct,
  });

  final SellInReturnsBranchRow row;
  final List<int> months;
  final int year;
  final String chainLabel;
  final String periodLabel;
  final double warningPct;
  final double errorPct;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    final value = TashilType.tabular(theme.textTheme.bodyLarge ?? const TextStyle());
    Widget line(String label, Widget child) => Padding(
          padding: const EdgeInsets.only(bottom: TashilSpacing.md),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(child: Text(label, style: muted)),
              TashilGap.hMd,
              child,
            ],
          ),
        );
    Widget text(String v) => Text(v, style: value);
    Widget rate(double? pct) {
      final tone = returnsRateTone(pct, warningPct, errorPct);
      return tone == null ? text(returnsPctText(pct)) : TashilStatusTag(label: returnsPctText(pct), tone: tone);
    }

    final t = row.total;
    return Column(
      key: ValueKey('returns_branch_details_${row.branchKey}'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        line('الفترة', text(periodLabel)),
        if (chainLabel.isNotEmpty) line('السلسلة', text(chainLabel)),
        if (row.region.isNotEmpty) line('المنطقة', text(row.region)),
        line('كود الفرع', text(row.branchKey)),
        line('إجمالي التوريد', TashilMoneyText(t.grossValueEgp, style: value)),
        line('قيمة المرتجعات', TashilMoneyText(t.returnsValueEgp, style: value)),
        line('كمية المرتجعات', text('${returnsQtyText(t.returnsQty)} كرتونة')),
        line('الصافي بعد المرتجعات', TashilMoneyText(t.netValueEgp, style: value, negativeIsError: true)),
        line('نسبة المرتجع', rate(t.returnPctOfGross)),
        TashilGap.sm,
        Text('شهر بشهر', style: theme.textTheme.titleSmall),
        TashilGap.md,
        for (final m in months)
          line(
            '${arabicMonth(m)} $year',
            row.byMonth[m] == null
                ? text(returnsNoValue)
                : Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      TashilMoneyText(row.byMonth[m]!.returnsValueEgp, style: value),
                      TashilGap.hSm,
                      rate(row.byMonth[m]!.returnPctOfGross),
                    ],
                  ),
          ),
      ],
    );
  }
}
