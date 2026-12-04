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
import '../../../../core/utils/arabic_plural.dart';
import '../../../../core/utils/bidi_text.dart';
import '../../../../core/utils/currency_formatter.dart';
import '../../../../core/utils/excel_export_service.dart';
import '../../../../core/utils/export_columns.dart';
import '../../../../core/utils/shared_display_prefix.dart';
import '../../data/store_benchmark_repository.dart';

/// Arabic-Indic (٠–٩) and Eastern Arabic-Indic (۰–۹) digits → 0–9.
String foldStoreMatrixDigits(String q) => q.replaceAllMapped(
      RegExp('[\u0660-\u0669\u06F0-\u06F9]'),
      (m) => '${m[0]!.codeUnitAt(0) & 0xF}',
    );

/// Lowercases Latin search text and collapses hyphens/underscores to spaces.
String normalizeStoreMatrixLatinQuery(String q) {
  return foldStoreMatrixDigits(q)
      .toLowerCase()
      .replaceAll(RegExp(r'[-_]+'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
}

/// Folds Arabic spelling variants so «إسكندرية», «اسكندريه» and «الإسكندرية»
/// match: أ/إ/آ→ا, ة→ه, ى→ي, no tatweel or diacritics, Arabic-Indic digits → 0–9, Latin lowercased,
/// hyphens/underscores and runs of spaces → one space.
String normalizeStoreMatrixArabicQuery(String q) {
  return foldStoreMatrixDigits(q)
      .replaceAll(RegExp('[\u064B-\u065F\u0670]'), '')
      .replaceAll('\u0640', '')
      .replaceAll(RegExp('[أإآٱ]'), 'ا')
      .replaceAll('ة', 'ه')
      .replaceAll('ى', 'ي')
      .toLowerCase()
      .replaceAll(RegExp(r'[-_]+'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
}

/// English branchnorm aliases → Arabic substrings present in Sell-Out store names.
///
/// Matching is prefix-aware (not exact-key-only): «Kafr», «kafr el», and
/// «kafr el dawar» all resolve to «كفر الدوار». KED2 is Sell-In-only, so it is
/// correctly absent from Store Matrix results.
String? storeMatrixArabicFromEnglishQuery(String qLatin) {
  if (qLatin.length < 3) return null;
  const enAliases = <String, String>{
    'kafr el dawar': 'كفر الدوار',
    'kafr eldawar': 'كفر الدوار',
  };
  for (final e in enAliases.entries) {
    final en = normalizeStoreMatrixLatinQuery(e.key);
    if (en == qLatin || en.startsWith(qLatin) || qLatin.startsWith(en)) {
      return e.value;
    }
  }
  return null;
}

/// Latin spellings of chains, regions and common branch names → the Arabic text in store names.
/// Used on top of [storeMatrixArabicFromEnglishQuery]: a Latin query matches by prefix (3+ letters).
const _latinAliases = <String, String>{
  'fathalla': 'فتح الله',
  'fathallah': 'فتح الله',
  'fath allah': 'فتح الله',
  'beet el gomla': 'بيت الجملة',
  'beet elgomla': 'بيت الجملة',
  'bet el gomla': 'بيت الجملة',
  'smouha': 'سموحة',
  'mansheya': 'المنشية',
  'mansheyah': 'المنشية',
  'manshia': 'المنشية',
  'tanta': 'طنطا',
  'october': 'اكتوبر',
  'alexandria': 'الاسكندرية',
  'cairo': 'القاهرة',
  'delta': 'الدلتا',
  'beheira': 'البحيرة',
  'behira': 'البحيرة',
  'borg el arab': 'برج العرب',
  'sidi gaber': 'سيدي جابر',
  'miami': 'ميامي',
  'agami': 'العجمي',
};

/// Every Arabic text a Latin query stands for (empty when it is not an alias).
List<String> storeMatrixArabicAliases(String rawQuery) {
  final q = normalizeStoreMatrixLatinQuery(rawQuery);
  if (q.length < 3) return const [];
  final out = <String>{};
  final kafr = storeMatrixArabicFromEnglishQuery(q);
  if (kafr != null) out.add(kafr);
  for (final e in _latinAliases.entries) {
    final en = normalizeStoreMatrixLatinQuery(e.key);
    if (en == q || en.startsWith(q) || q.startsWith(en)) out.add(e.value);
  }
  return [...out];
}

/// «بيت الجملة (Beet El Gomla)» → «بيت الجملة». Latin-only labels stay.
String storeMatrixArabicChainLabel(String label) {
  final cleaned = label.replaceAll(RegExp(r'\s*\([^)]*[A-Za-z][^)]*\)'), '').trim();
  return cleaned.isEmpty ? label.trim() : cleaned;
}

/// `Tier A` → «فئة أ».
String storeMatrixTierLabel(String tier) => switch (tier) {
      'Tier A' => 'فئة أ',
      'Tier B' => 'فئة ب',
      'Tier C' => 'فئة ج',
      _ => tier,
    };

TashilStatusTone storeMatrixTierTone(String tier) => switch (tier) {
      'Tier A' => TashilStatusTone.success,
      'Tier B' => TashilStatusTone.info,
      _ => TashilStatusTone.neutral,
    };

const _arabicMonths = <String>[
  'يناير', 'فبراير', 'مارس', 'أبريل', 'مايو', 'يونيو',
  'يوليو', 'أغسطس', 'سبتمبر', 'أكتوبر', 'نوفمبر', 'ديسمبر',
];

/// «6 شهور • من مايو» for a branch that has data in fewer months than the period
/// spans, or null when it covers the whole period (or the period is unknown).
String? storeMatrixPartialMonthsLabel(StoreBenchmarkItem store, int periodMonthCount) {
  final n = store.monthsWithData;
  if (periodMonthCount <= 0 || n <= 0 || n >= periodMonthCount) return null;
  final parts = [countMonths(n)];
  final m = int.tryParse(store.firstMonth.length >= 7 ? store.firstMonth.substring(5, 7) : '');
  if (m != null && m >= 1 && m <= 12) parts.add('من ${_arabicMonths[m - 1]}');
  return parts.join(' • ');
}

const _regions = <String>[
  'شرق الإسكندرية',
  'غرب الإسكندرية',
  'الدلتا والبحيرة',
  'القاهرة الكبرى',
];

const _tiers = <String>['Tier A', 'Tier B', 'Tier C'];

const _all = 'الكل';

/// Store Matrix: own-brand Sell-Out per branch, ranked within the active
/// filters, with tiers by monthly average revenue and daily sales velocity.
class StoreMatrixScreen extends StatefulWidget {
  final ApiClient apiClient;

  /// Optional injected repository (tests); defaults to one wrapping [apiClient].
  final StoreBenchmarkRepository? repository;

  const StoreMatrixScreen({
    super.key,
    required this.apiClient,
    this.repository,
  });

  @override
  State<StoreMatrixScreen> createState() => _StoreMatrixScreenState();
}

class _StoreMatrixScreenState extends State<StoreMatrixScreen>
    with DataRefreshMixin<StoreMatrixScreen> {
  @override
  void onBackendDataChanged() => _load();

  late StoreBenchmarkRepository _repo;
  late String _lastTenantId;

  /// null = the latest year with data (resolved by the backend).
  int? _year;

  /// The latest year with data, i.e. the default [_year]; not an active filter.
  int? _defaultYear;
  int _month = 0;
  String _chain = _all;
  String _region = _all;
  String _tier = _all;

  bool _isLoading = true;
  String? _error;
  StoreMatrixResponse _data = StoreMatrixResponse.empty;

  /// Years seen on the latest response; kept while a new request loads.
  List<int> _availableYears = const [];
  List<int> _availableMonths = const [];
  List<StoreMatrixChainOption> _chains = const [];

  /// Bumped per request so an older response never overwrites a newer one.
  int _requestSeq = 0;

  final TextEditingController _searchController = TextEditingController();
  String _query = '';

  int _sortColumn = 0;
  bool _sortAscending = true;

  /// Stable name list for display-only prefix stripping, so labels do not
  /// grow a prefix back when a filter returns a smaller set.
  final Set<String> _prefixNameCorpus = {};

  @override
  void initState() {
    super.initState();
    _repo = widget.repository ?? StoreBenchmarkRepository(widget.apiClient);
    _lastTenantId = widget.apiClient.tenantId;
    _load();
  }

  @override
  void didUpdateWidget(covariant StoreMatrixScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.apiClient != widget.apiClient ||
        _lastTenantId != widget.apiClient.tenantId) {
      _lastTenantId = widget.apiClient.tenantId;
      _repo = widget.repository ?? StoreBenchmarkRepository(widget.apiClient);
      _resetFilterState();
      _defaultYear = null;
      _availableYears = const [];
      _availableMonths = const [];
      _chains = const [];
      _prefixNameCorpus.clear();
      _load();
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  bool get _isKam {
    final u = widget.apiClient.currentUser;
    return u?.role == 'chain_kam' && (u?.assignedChain ?? '').isNotEmpty;
  }

  bool get _isRegionScoped {
    final u = widget.apiClient.currentUser;
    return u?.role == 'field_supervisor' && (u?.assignedRegion ?? '').isNotEmpty;
  }

  bool get _hasFilters =>
      (_year ?? _defaultYear) != _defaultYear ||
      _month != 0 ||
      _chain != _all ||
      _region != _all ||
      _tier != _all ||
      _query.trim().isNotEmpty;

  void _resetFilterState() {
    _year = null;
    _month = 0;
    _chain = _all;
    _region = _all;
    _tier = _all;
    _query = '';
    _searchController.clear();
  }

  Future<void> _load({bool forceRefresh = false}) async {
    final seq = ++_requestSeq;
    setState(() {
      _isLoading = true;
      _error = null;
    });
    final result = await _repo.loadMatrix(
      region: _region == _all ? null : _region,
      tier: _tier == _all ? null : _tier,
      chain: _chain == _all ? null : _chain,
      year: (_year ?? 0) > 0 ? _year : null,
      latestYear: _year == null,
      month: _month == 0 ? null : _month,
      forceRefresh: forceRefresh,
    );
    if (!mounted || seq != _requestSeq) return;
    result.when(
      success: (res) => setState(() {
        _data = res;
        _isLoading = false;
        if (_year == null && res.period.year > 0) {
          _year = res.period.year;
          _defaultYear = res.period.year;
        }
        _availableYears = res.period.availableYears;
        _availableMonths = res.period.availableMonths;
        _chains = res.chains;
        if (_region == _all && _tier == _all && _chain == _all) {
          _prefixNameCorpus
            ..clear()
            ..addAll(res.stores.map((s) => s.storeName));
        } else {
          _prefixNameCorpus.addAll(res.stores.map((s) => s.storeName));
        }
      }),
      failure: (error) => setState(() {
        _data = StoreMatrixResponse.empty;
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
    _resetFilterState();
    _load();
  }

  Map<String, String> get _displayNames => displayNamesWithoutSharedPrefix(
        _prefixNameCorpus.isEmpty
            ? _data.stores.map((s) => s.storeName)
            : _prefixNameCorpus,
      );

  String _displayName(StoreBenchmarkItem s) =>
      _displayNames[s.storeName] ?? s.storeName;

  String _chainLabel(StoreBenchmarkItem s) {
    if (s.retailerChainName.isNotEmpty) {
      return storeMatrixArabicChainLabel(s.retailerChainName);
    }
    final key = canonicalStoreMatrixChainKey(s.retailerChain);
    for (final c in _chains) {
      if (c.key == key) return storeMatrixArabicChainLabel(c.displayName);
    }
    return s.retailerChain;
  }

  /// The chain's name as the backend lists it, with its Latin part («Beet El Gomla») kept for search.
  String _chainLatinName(StoreBenchmarkItem s) {
    final key = canonicalStoreMatrixChainKey(s.retailerChain);
    for (final c in _chains) {
      if (c.key == key) return c.displayName;
    }
    return '';
  }

  List<StoreBenchmarkItem> get _visibleStores {
    final raw = _query.trim();
    var rows = _data.stores;
    if (raw.isNotEmpty) {
      final q = normalizeStoreMatrixArabicQuery(raw);
      final aliasKeys = storeMatrixArabicAliases(raw).map(normalizeStoreMatrixArabicQuery).toList();
      bool matches(StoreBenchmarkItem s) {
        final fields = [
          s.storeName,
          _displayName(s),
          s.storeId,
          s.region,
          _chainLabel(s),
          s.retailerChain,
          s.retailerChainName,
          _chainLatinName(s),
          storeMatrixTierLabel(s.tier),
        ].map(normalizeStoreMatrixArabicQuery);
        return fields.any((f) => f.contains(q) || aliasKeys.any(f.contains));
      }

      rows = rows.where(matches).toList();
    }
    final sorted = [...rows];
    int byColumn(StoreBenchmarkItem a, StoreBenchmarkItem b) => switch (_sortColumn) {
          1 => _displayName(a).compareTo(_displayName(b)),
          2 => _chainLabel(a).compareTo(_chainLabel(b)),
          3 => a.region.compareTo(b.region),
          4 => a.tier.compareTo(b.tier),
          5 => a.totalRevenue.compareTo(b.totalRevenue),
          6 => a.totalUnits.compareTo(b.totalUnits),
          7 => a.velocityUnitsPerDay.compareTo(b.velocityUnitsPerDay),
          _ => a.rank.compareTo(b.rank),
        };
    sorted.sort((a, b) {
      final c = byColumn(a, b);
      if (c != 0) return _sortAscending ? c : -c;
      return a.rank.compareTo(b.rank);
    });
    return sorted;
  }

  void _onSort(int column, bool ascending) => setState(() {
        _sortColumn = column;
        _sortAscending = ascending;
      });

  String get _periodLabel {
    final y = _year ?? _data.period.year;
    final yearText = y > 0 ? '$y' : 'كل السنوات';
    if (_month == 0) return yearText;
    return '${_arabicMonths[_month - 1]} $yearText';
  }

  /// A real .xlsx of the rows on screen (filters and search applied), numbers as numbers.
  void _export() {
    final y = _year ?? _data.period.year;
    ExcelExportService.downloadXlsx(
      filename: 'store_matrix_${y > 0 ? y : 'all'}_${_month > 0 ? _month.toString().padLeft(2, '0') : 'all'}.xlsx',
      sheetName: 'مصفوفة الفروع',
      headers: ExportColumns.storeMatrix,
      rows: [
        for (final s in _visibleStores)
          [
            s.rank,
            _displayName(s),
            _chainLabel(s),
            s.region,
            storeMatrixTierLabel(s.tier),
            double.parse(s.totalRevenue.toStringAsFixed(2)),
            double.parse(s.monthlyAvgRevenue.toStringAsFixed(2)),
            s.totalUnits,
            double.parse(s.velocityUnitsPerDay.toStringAsFixed(1)),
            s.monthsWithData,
            s.daysCovered,
          ],
      ],
    );
  }

  void _openBranch(StoreBenchmarkItem s) {
    showTashilSideSheet<void>(
      context: context,
      title: _displayName(s),
      builder: (ctx) => _BranchDetails(
        store: s,
        chainLabel: _chainLabel(s),
        periodLabel: _periodLabel,
        tierRule: _data.tierRuleAr,
        periodMonthCount: _data.period.months.length,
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
              key: const ValueKey('store_matrix_error'),
              child: TashilErrorState(
                title: 'تعذر تحميل مصفوفة الفروع',
                message: _error,
                onRetry: () => _load(forceRefresh: true),
              ),
            )
          else ...[
            if (!_isLoading && _data.unallocated.totalRevenue > 0) ...[
              TashilBanner(
                key: const ValueKey('store_matrix_unallocated_banner'),
                tone: TashilStatusTone.info,
                title: 'مبيعات غير موزعة على فرع',
                message:
                    '${TashilMoneyText.format(_data.unallocated.totalRevenue)} من ملفات السلاسل بدون فرع محدد. '
                    'المبلغ ده خارج الترتيب والفئات وعدد الفروع.',
              ),
              TashilGap.lg,
            ],
            _tierCards(theme),
            if (_data.tierRuleAr.isNotEmpty) ...[
              TashilGap.sm,
              Text(
                _data.tierRuleAr,
                key: const ValueKey('store_matrix_tier_rule'),
                style: theme.textTheme.bodySmall
                    ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
              ),
            ],
            TashilGap.xl,
            _table(theme),
          ],
        ],
      ),
    );
  }

  Widget _header(ThemeData theme) {
    final title = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('مصفوفة الفروع', style: theme.textTheme.headlineSmall),
        TashilGap.xs,
        Text(
          'ترتيب الفروع حسب مبيعات أصناف الشركة، وتصنيفها لفئات حسب متوسط المبيعات الشهري، مع متوسط البيع اليومي',
          style: theme.textTheme.bodyMedium
              ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
        ),
      ],
    );
    final actions = TashilButtonGroup(
      items: [
        TashilButtonItem(
          key: const ValueKey('store_matrix_refresh'),
          label: 'تحديث',
          icon: Icons.refresh_rounded,
          kind: TashilButtonKind.tonal,
          isLoading: _isLoading,
          onPressed: () => _load(forceRefresh: true),
        ),
        TashilButtonItem(
          key: const ValueKey('store_matrix_export'),
          label: 'تصدير إكسل',
          icon: Icons.download_rounded,
          kind: TashilButtonKind.outlined,
          onPressed: _isLoading || _error != null || _visibleStores.isEmpty ? null : _export,
        ),
        TashilButtonItem(
          key: const ValueKey('store_matrix_clear_filters'),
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

  Widget _filterRow(ThemeData theme, String label, Widget control) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: theme.textTheme.labelLarge),
          TashilGap.sm,
          control,
        ],
      );

  Widget _filters(ThemeData theme) {
    final years = [..._availableYears]..sort((a, b) => b.compareTo(a));
    final yearSegments = <TashilSegment<int>>[
      const TashilSegment(value: 0, label: 'كل السنوات'),
      for (final y in years.take(4)) TashilSegment(value: y, label: '$y'),
    ];
    final selectedYear = _year ?? (years.isEmpty ? 0 : years.first);
    final monthOptions = <TashilChipOption<int>>[
      const TashilChipOption(0, 'كل الشهور'),
      for (final m in _availableMonths)
        if (m >= 1 && m <= 12) TashilChipOption(m, _arabicMonths[m - 1]),
    ];
    final chainOptions = <TashilChipOption<String>>[
      const TashilChipOption(_all, 'كل السلاسل'),
      for (final c in _chains)
        TashilChipOption(c.key, storeMatrixArabicChainLabel(c.displayName)),
    ];
    final regionOptions = <TashilChipOption<String>>[
      const TashilChipOption(_all, 'كل المناطق'),
      for (final r in _regions) TashilChipOption(r, r),
    ];
    final tierSegments = <TashilSegment<String>>[
      const TashilSegment(value: _all, label: 'كل الفئات'),
      for (final t in _tiers) TashilSegment(value: t, label: storeMatrixTierLabel(t)),
    ];

    return TashilCard(
      key: const ValueKey('store_matrix_filters'),
      padding: TashilInsets.allLg,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _filterRow(
            theme,
            'السنة',
            TashilConnectedButtonGroup<int>(
              shape: TashilConnectedShape.pill,
              segments: yearSegments,
              selected: selectedYear,
              onChanged: (y) => _setFilter(() {
                _year = y;
                _month = 0;
              }),
            ),
          ),
          TashilGap.lg,
          _filterRow(
            theme,
            'الشهر',
            TashilFilterChipGroup<int>(
              singleSelect: true,
              options: monthOptions,
              selected: {_month},
              onChanged: (s) => _setFilter(() => _month = s.first),
            ),
          ),
          if (!_isKam && _chains.isNotEmpty) ...[
            TashilGap.lg,
            _filterRow(
              theme,
              'السلسلة',
              TashilFilterChipGroup<String>(
                singleSelect: true,
                options: chainOptions,
                selected: {_chain},
                onChanged: (s) => _setFilter(() => _chain = s.first),
              ),
            ),
          ],
          if (!_isRegionScoped) ...[
            TashilGap.lg,
            _filterRow(
              theme,
              'المنطقة',
              TashilFilterChipGroup<String>(
                singleSelect: true,
                options: regionOptions,
                selected: {_region},
                onChanged: (s) => _setFilter(() => _region = s.first),
              ),
            ),
          ],
          TashilGap.lg,
          _filterRow(
            theme,
            'الفئة',
            TashilConnectedButtonGroup<String>(
              shape: TashilConnectedShape.pill,
              segments: tierSegments,
              selected: _tier,
              onChanged: (t) => _setFilter(() => _tier = t),
            ),
          ),
          TashilGap.lg,
          TashilSearchField(
            key: const ValueKey('store_matrix_search'),
            controller: _searchController,
            hintText: 'ابحث باسم الفرع أو السلسلة أو المنطقة',
            onChanged: (v) => setState(() => _query = v),
            onCleared: () => setState(() => _query = ''),
          ),
        ],
      ),
    );
  }

  Widget _tierCards(ThemeData theme) {
    final byTier = {for (final t in _data.tiers) t.tier: t};
    final cards = [
      for (final t in _tiers)
        _TierKpiCard(
          key: ValueKey('store_matrix_kpi_$t'),
          tier: t,
          summary: byTier[t],
          isLoading: _isLoading,
        ),
    ];
    return LayoutBuilder(
      builder: (context, c) {
        if (c.maxWidth < TashilBreakpoint.medium.minWidth) {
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

  DataCell _branchCell(ThemeData theme, StoreBenchmarkItem s) {
    final partial = storeMatrixPartialMonthsLabel(s, _data.period.months.length);
    if (partial == null) return TashilTableCells.text(_displayName(s), onTap: () => _openBranch(s));
    return DataCell(
      Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TashilTableCells.text(_displayName(s)).child,
          Text(
            rtlIsolate(partial),
            key: ValueKey('store_partial_months_${s.storeId}'),
            textDirection: TextDirection.rtl,
            textAlign: TextAlign.center,
            style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
          ),
        ],
      ),
      onTap: () => _openBranch(s),
    );
  }

  Widget _table(ThemeData theme) {
    final rows = _visibleStores;
    final searching = _query.trim().isNotEmpty;
    final subtitle = _isLoading
        ? 'جارٍ التحميل'
        : searching
            ? '${countBranches(rows.length)} من ${countBranches(_data.total)} · $_periodLabel'
            : '${countBranches(_data.total)} · $_periodLabel';
    const headings = <(String, bool)>[
      ('الترتيب', true),
      ('الفرع', false),
      ('السلسلة', false),
      ('المنطقة', false),
      ('الفئة', false),
      ('المبيعات', true),
      ('الوحدات', true),
      ('البيع اليومي', true),
    ];
    final columns = [
      for (final (label, numeric) in headings)
        TashilTableCells.column(label, numeric: numeric, onSort: _onSort),
    ];
    return TashilDataTable(
      key: const ValueKey('store_matrix_table'),
      title: 'ترتيب الفروع',
      subtitle: subtitle,
      semanticsLabel: 'جدول ترتيب الفروع',
      isLoading: _isLoading,
      sortColumnIndex: _sortColumn,
      sortAscending: _sortAscending,
      emptyState: TashilEmptyState(
        key: const ValueKey('store_matrix_empty'),
        icon: Icons.storefront_rounded,
        title: 'مفيش فروع',
        message: _hasFilters
            ? 'مفيش فروع مطابقة للفلاتر أو البحث الحالي'
            : 'مفيش مبيعات فروع في الفترة دي',
        action: _hasFilters
            ? FilledButton.tonal(
                key: const ValueKey('store_matrix_empty_clear'),
                onPressed: _clearFilters,
                child: const Text('مسح الفلاتر'),
              )
            : null,
      ),
      columns: columns,
      rows: [
        for (final s in rows)
          DataRow(
            key: ValueKey('store_row_${s.storeId}'),
            cells: [
              TashilTableCells.number('${s.rank}'),
              _branchCell(theme, s),
              TashilTableCells.text(_chainLabel(s), onTap: () => _openBranch(s)),
              TashilTableCells.text(s.region, onTap: () => _openBranch(s)),
              TashilTableCells.status(storeMatrixTierLabel(s.tier), tone: storeMatrixTierTone(s.tier)),
              TashilTableCells.money(s.totalRevenue),
              TashilTableCells.number(CurrencyFormatter.formatUnits(s.totalUnits)),
              TashilTableCells.number(s.velocityUnitsPerDay.toStringAsFixed(1)),
            ],
          ),
      ],
    );
  }
}

class _TierKpiCard extends StatelessWidget {
  const _TierKpiCard({
    super.key,
    required this.tier,
    required this.summary,
    required this.isLoading,
  });

  final String tier;
  final StoreMatrixTierSummary? summary;
  final bool isLoading;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final count = summary?.stores ?? 0;
    return TashilCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TashilStatusTag(label: storeMatrixTierLabel(tier), tone: storeMatrixTierTone(tier)),
          TashilGap.md,
          if (isLoading) ...[
            const TashilSkeleton(width: 160, height: 32),
            TashilGap.sm,
            const TashilSkeleton(width: 96),
          ] else ...[
            TashilMoneyText(
              summary?.totalRevenue ?? 0,
              key: ValueKey('store_matrix_kpi_value_$tier'),
              style: TashilType.emphasized(theme.textTheme, TashilTextRole.headlineSmall),
            ),
            TashilGap.xs,
            Text(
              count == 0 ? 'مفيش فروع في الفئة دي' : countBranches(count),
              key: ValueKey('store_matrix_kpi_count_$tier'),
              style: theme.textTheme.bodyMedium
                  ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
          ],
        ],
      ),
    );
  }
}

class _BranchDetails extends StatelessWidget {
  const _BranchDetails({
    required this.store,
    required this.chainLabel,
    required this.periodLabel,
    required this.tierRule,
    this.periodMonthCount = 0,
  });

  final int periodMonthCount;
  final StoreBenchmarkItem store;
  final String chainLabel;
  final String periodLabel;
  final String tierRule;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    final value = TashilType.tabular(theme.textTheme.bodyLarge ?? const TextStyle());
    Widget row(String label, Widget child) => Padding(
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
    return Column(
      key: ValueKey('store_matrix_branch_${store.storeId}'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        row('الفترة', text(periodLabel)),
        row('السلسلة', text(chainLabel)),
        row('المنطقة', text(store.region)),
        row('الفئة', TashilStatusTag(label: storeMatrixTierLabel(store.tier), tone: storeMatrixTierTone(store.tier))),
        row('الترتيب', text('${store.rank}')),
        row('المبيعات', TashilMoneyText(store.totalRevenue, style: value)),
        row('متوسط المبيعات الشهري', TashilMoneyText(store.monthlyAvgRevenue, style: value)),
        row('الوحدات المباعة', text(CurrencyFormatter.formatUnits(store.totalUnits))),
        row('متوسط البيع اليومي', text('${store.velocityUnitsPerDay.toStringAsFixed(1)} وحدة')),
        row('شهور فيها بيانات', text('${store.monthsWithData}')),
        if (storeMatrixPartialMonthsLabel(store, periodMonthCount) case final partial?)
          row(
            'تغطية الفترة',
            TashilStatusTag(
              key: ValueKey('store_matrix_partial_tag_${store.storeId}'),
              label: rtlIsolate(partial),
              tone: TashilStatusTone.warning,
            ),
          ),
        row('أيام محسوبة', text('${store.daysCovered}')),
        if (tierRule.isNotEmpty) ...[
          TashilGap.sm,
          Text(tierRule, style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
        ],
      ],
    );
  }
}
