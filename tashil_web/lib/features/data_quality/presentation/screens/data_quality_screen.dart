import 'dart:async';

import 'package:flutter/material.dart';

import '../../../../core/data/data_refresh_mixin.dart';
import '../../../../core/design/components/tashil_banner.dart';
import '../../../../core/design/components/tashil_button_group.dart';
import '../../../../core/design/components/tashil_card.dart';
import '../../../../core/design/components/tashil_data_table.dart';
import '../../../../core/design/components/tashil_dialogs.dart';
import '../../../../core/design/components/tashil_filter_chip_group.dart';
import '../../../../core/design/components/tashil_kpi_card.dart';
import '../../../../core/design/components/tashil_money_text.dart';
import '../../../../core/design/components/tashil_search_field.dart';
import '../../../../core/design/components/tashil_sheets.dart';
import '../../../../core/design/components/tashil_states.dart';
import '../../../../core/design/components/tashil_status_tag.dart';
import '../../../../core/design/components/tashil_text_field.dart';
import '../../../../core/design/layout.dart';
import '../../../../core/design/tokens.dart';
import '../../../../core/network/api_client.dart';
import '../../../../core/utils/arabic_plural.dart';
import '../../../../core/utils/currency_formatter.dart';
import '../../../../core/utils/excel_export_service.dart';
import '../../../../core/widgets/app_icons.dart';
import '../../../../core/widgets/hyphenated_code_text.dart';
import '../../../customer_registry/presentation/pending_customers_screen.dart';
import '../../../product_match/presentation/screens/product_match_review_screen.dart';
import '../../../sellin_assist/presentation/sellin_assist_screen.dart';
import '../../data/data_quality_repository.dart';

String _d(DateTime? t) => t == null
    ? ''
    : '${t.toLocal().year}-${t.toLocal().month.toString().padLeft(2, '0')}-${t.toLocal().day.toString().padLeft(2, '0')}';

/// "الأخطاء": per-tenant data-quality issues. Auto-refreshes when the backend re-runs checks.
class DataQualityScreen extends StatefulWidget {
  final ApiClient? apiClient;
  final DataQualityDataSource? dataSource;
  final Duration pollInterval;

  const DataQualityScreen({
    super.key,
    this.apiClient,
    this.dataSource,
    this.pollInterval = const Duration(seconds: 30),
  }) : assert(apiClient != null || dataSource != null);

  @override
  State<DataQualityScreen> createState() => _DataQualityScreenState();
}

class _DataQualityScreenState extends State<DataQualityScreen>
    with DataRefreshMixin<DataQualityScreen> {
  @override
  void onBackendDataChanged() {
    _load();
  }

  late final DataQualityDataSource _repo =
      widget.dataSource ?? DataQualityRepository(widget.apiClient!);
  DataQualitySummary _summary = const DataQualitySummary();
  List<DataQualityIssue> _issues = const [];
  DataQualityFilter _filter = const DataQualityFilter();
  bool _loading = true;
  String? _error;
  DateTime? _version;
  Timer? _poll;
  final _searchController = TextEditingController();
  String _searchQuery = '';

  @override
  void initState() {
    super.initState();
    _load();
    _poll = Timer.periodic(widget.pollInterval, (_) => _checkForUpdates());
  }

  @override
  void dispose() {
    _poll?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final s = await _repo.summary();
      final i = await _repo.issues(_filter);
      if (!mounted) return;
      setState(() {
        _summary = s;
        _issues = i;
        _version = s.updatedAt;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      debugPrint('data quality load failed: $e');
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  Future<void> _checkForUpdates() async {
    try {
      final s = await _repo.summary();
      if (!mounted || s.updatedAt == _version) return;
      final i = await _repo.issues(_filter);
      if (!mounted) return;
      setState(() {
        _summary = s;
        _issues = i;
        _version = s.updatedAt;
      });
    } catch (_) {}
  }

  void _setFilter(DataQualityFilter f) {
    _filter = f;
    _load();
  }

  List<DataQualityIssue> get _visibleIssues {
    final q = _searchQuery.trim().toLowerCase();
    if (q.isEmpty) return _issues;
    bool hit(DataQualityIssue i) => [
          i.itemName,
          i.itemCode,
          i.barcode,
          i.typeLabel,
          i.foundValue,
          i.expectedValue,
          i.sheet,
          dqSourceLabel(i.source),
        ].any((s) => s.toLowerCase().contains(q));
    return _issues.where(hit).toList();
  }

  Future<void> _changeStatus(DataQualityIssue issue) async {
    final result = await showTashilDialog<(String, String)>(
      context: context,
      builder: (_) => _StatusDialog(issue: issue),
    );
    if (result == null) return;
    try {
      await _repo.updateStatus(issue.id, result.$1, result.$2);
      await _load();
    } catch (e) {
      debugPrint('data quality status update failed: $e');
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تعذر حفظ الحالة. جرّب تاني.')),
      );
    }
  }

  void _export() {
    final csv = ExcelExportService.generateCsv(
      headers: const [
        'المصدر',
        'النوع',
        'الخطورة',
        'الشيت',
        'الصف',
        'العمود',
        'كود الصنف',
        'الباركود',
        'اسم الصنف',
        'القيمة الموجودة',
        'القيمة المتوقعة',
        'التأثير (ج.م)',
        'الحالة',
        'السبب',
        'أول ظهور',
        'تاريخ الحل',
      ],
      rows: _visibleIssues
          .map(
            (i) => [
              dqSourceLabel(i.source),
              i.typeLabel,
              i.severity,
              i.sheet,
              i.row,
              i.column,
              i.itemCode,
              i.barcode,
              i.itemName,
              i.foundValue,
              i.expectedValue,
              i.impactEgp?.toStringAsFixed(2) ?? '',
              i.status,
              i.statusReason,
              _d(i.firstSeen),
              _d(i.resolvedAt),
            ],
          )
          .toList(),
    );
    ExcelExportService.downloadCsv('data_quality_issues.csv', csv);
  }

  bool get _hasFilters =>
      _searchQuery.trim().isNotEmpty ||
      _filter.status.isNotEmpty ||
      _filter.severity.isNotEmpty ||
      _filter.source.isNotEmpty ||
      _filter.type.isNotEmpty;

  void _clearFilters() {
    _searchController.clear();
    _searchQuery = '';
    _setFilter(const DataQualityFilter());
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final visible = _visibleIssues;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: EdgeInsets.all(TashilLayout.of(context).margin),
          children: [
            _header(theme, visible.isNotEmpty),
            TashilGap.xl,
            _SummaryRow(
              summary: _summary,
              isLoading: _loading && _version == null,
            ),
            TashilGap.xl,
            _Filters(
              summary: _summary,
              filter: _filter,
              searchController: _searchController,
              onSearch: (v) => setState(() => _searchQuery = v),
              onChanged: _setFilter,
            ),
            TashilGap.xl,
            if (_error != null)
              TashilCard(
                key: const ValueKey('dq_error'),
                child: TashilErrorState(
                  title: 'تعذر تحميل الأخطاء',
                  message:
                      'حصلت مشكلة وإحنا بنجيب البيانات. جرّب تاني بعد شوية.',
                  onRetry: _load,
                ),
              )
            else
              _IssuesTable(
                issues: visible,
                isLoading: _loading,
                onChangeStatus: _changeStatus,
                onClearFilters: _hasFilters ? _clearFilters : null,
              ),
          ],
        ),
      ),
    );
  }

  Widget _header(ThemeData theme, bool canExport) {
    final title = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('الأخطاء وجودة البيانات', style: theme.textTheme.headlineSmall),
        TashilGap.xs,
        Text(
          'مشاكل بيانات الأصناف والمبيعات والتوريد: راجعها وصلّحها أو تجاهلها بسبب واضح',
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
    final apiClient = widget.apiClient;
    void open(Widget screen) => Navigator.of(
          context,
        ).push(MaterialPageRoute<void>(builder: (_) => screen));
    final actions = TashilButtonGroup(
      items: [
        TashilButtonItem(
          key: const ValueKey('dq_refresh'),
          label: 'تحديث',
          icon: AppIcons.refresh,
          kind: TashilButtonKind.tonal,
          isLoading: _loading,
          tooltip: 'تحديث',
          onPressed: _load,
        ),
        if (apiClient != null)
          TashilButtonItem(
            key: const ValueKey('dq_pending_customers'),
            label: 'عملاء معلّقون',
            icon: AppIcons.pendingCustomers,
            kind: TashilButtonKind.tonal,
            tooltip: 'عملاء محتاجين تأكيد',
            onPressed: () => open(PendingCustomersScreen(apiClient: apiClient)),
          ),
        if (apiClient != null)
          TashilButtonItem(
            key: const ValueKey('dq_sellin_assist'),
            label: 'مساعدة التوريد',
            icon: AppIcons.sellInAssist,
            kind: TashilButtonKind.tonal,
            tooltip: 'مساعدة Gemini للتوريد',
            onPressed: () => open(SellInAssistScreen(apiClient: apiClient)),
          ),
        if (apiClient != null)
          TashilButtonItem(
            key: const ValueKey('dq_product_match_review'),
            label: 'مطابقة الأصناف',
            icon: AppIcons.productMatchReview,
            kind: TashilButtonKind.tonal,
            tooltip: 'مراجعة مطابقة الأصناف',
            onPressed: () =>
                open(ProductMatchReviewScreen(apiClient: apiClient)),
          ),
        TashilButtonItem(
          key: const ValueKey('dq_export'),
          label: 'تصدير',
          tooltip: 'تصدير بصيغة CSV',
          icon: AppIcons.download,
          kind: TashilButtonKind.outlined,
          onPressed: canExport ? _export : null,
        ),
        TashilButtonItem(
          key: const ValueKey('dq_clear_filters'),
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
              children: [
                Expanded(child: title),
                TashilGap.hLg,
                actions,
              ],
            ),
    );
  }
}

class _SummaryRow extends StatelessWidget {
  final DataQualitySummary summary;
  final bool isLoading;
  const _SummaryRow({required this.summary, required this.isLoading});

  static Widget _kpiGrid(List<Widget> cards, double width) {
    final columns = width >= TashilBreakpoint.expanded.minWidth
        ? 4
        : (width >= TashilBreakpoint.medium.minWidth ? 2 : 1);
    final rows = <Widget>[];
    for (var i = 0; i < cards.length; i += columns) {
      final slice = cards.skip(i).take(columns).toList();
      rows.add(
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var j = 0; j < columns; j++) ...[
                if (j > 0) TashilGap.hLg,
                Expanded(child: j < slice.length ? slice[j] : const SizedBox()),
              ],
            ],
          ),
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < rows.length; i++) ...[
          if (i > 0) TashilGap.lg,
          rows[i],
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    // Defensive empty-state UI. Backend row totals when Runs are missing are
    // fixed in PR #86 / TDS-76 — keep this guard so 0 rows never show 100%.
    final hasRows = summary.totalRows > 0;
    // Cleanliness = (total − rows with any open issue) / total. A summary with
    // open issues but no issue_rows predates that formula; its 100% would
    // contradict «مفتوحة», so it shows «—» until the next run.
    final staleFormula = summary.open > 0 && summary.issueRows == 0;
    final showPct = hasRows && !staleFormula;
    final cleanlinessValue =
        showPct ? '${summary.cleanlinessPct.toStringAsFixed(1)}%' : '—';
    // Short on-card (≤1 line at 1024/4-col); full wording in tooltip.
    final cleanlinessSubtitle = !hasRows
        ? 'مفيش صفوف اتفحصت'
        : staleFormula
            ? 'محتاجة فحص جديد — ${summary.open} مفتوحة'
            : '${CurrencyFormatter.formatNumber(summary.issueRows)} صف بأخطاء مفتوحة';
    final cleanlinessSubtitleTooltip = showPct
        ? 'محسوبة على كل الأخطاء المفتوحة (حرجة وتحذيرات) — ${summary.issueRows} صف من ${summary.totalRows}، منها ${summary.criticalRows} حرجة'
        : null;
    final openSubtitle = countError(summary.open);
    final typesWithRows = summary.types.where((t) => t.total > 0).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LayoutBuilder(
          builder: (context, constraints) => KeyedSubtree(
            key: const ValueKey('dq_kpi_grid'),
            child: _kpiGrid([
              TashilKpiCard(
                key: const ValueKey('dq_cleanliness_card'),
                valueKey: const ValueKey('dq_cleanliness'),
                detailKey: const ValueKey('dq_cleanliness_subtitle'),
                title: 'نظافة البيانات',
                value: cleanlinessValue,
                detail: cleanlinessSubtitle,
                tooltip: cleanlinessSubtitleTooltip,
                icon: AppIcons.verified,
                isLoading: isLoading,
                iconColor: !showPct
                    ? cs.onSurfaceVariant
                    : (summary.cleanlinessPct >= 95
                        ? cs.primary
                        : (summary.cleanlinessPct >= 85
                            ? cs.tertiary
                            : cs.error)),
              ),
              TashilKpiCard(
                key: const ValueKey('dq_open_card'),
                valueKey: const ValueKey('dq_value_open'),
                titleKey: const ValueKey('dq_title_open'),
                title: 'مفتوحة',
                value: CurrencyFormatter.formatNumber(summary.open),
                detail: openSubtitle,
                icon: AppIcons.error,
                iconColor: cs.error,
                isLoading: isLoading,
              ),
              TashilKpiCard(
                key: const ValueKey('dq_resolved_card'),
                valueKey: const ValueKey('dq_value_resolved'),
                title: 'اتصلّحت',
                value: CurrencyFormatter.formatNumber(summary.resolved),
                detail: countError(summary.resolved),
                icon: AppIcons.verified,
                iconColor: cs.primary,
                isLoading: isLoading,
              ),
              TashilKpiCard(
                key: const ValueKey('dq_ignored_card'),
                valueKey: const ValueKey('dq_value_ignored'),
                title: 'متجاهلة',
                value: CurrencyFormatter.formatNumber(summary.ignored),
                detail: countError(summary.ignored),
                icon: AppIcons.block,
                iconColor: cs.onSurfaceVariant,
                isLoading: isLoading,
              ),
            ], constraints.maxWidth),
          ),
        ),
        if (summary.notFeedingOpen > 0) ...[
          TashilGap.lg,
          TashilBanner(
            key: const ValueKey('dq_not_feeding_banner'),
            tone: TashilStatusTone.info,
            icon: Icons.inventory_2_rounded,
            message:
                '${countError(summary.notFeedingOpen)} من ملف الخطة غير محسوبة في «مفتوحة». '
                '${summary.notFeedingNote.isEmpty ? 'ملف الخطة لا يغذي أي أرقام حاليًا.' : '${summary.notFeedingNote}.'}',
          ),
        ],
        if (typesWithRows.isNotEmpty) ...[
          TashilGap.lg,
          TashilCard(
            key: const ValueKey('dq_type_summary_strip'),
            variant: TashilCardVariant.filled,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('الأخطاء حسب النوع', style: theme.textTheme.titleSmall),
                TashilGap.md,
                _TypeChips(types: typesWithRows),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

TashilStatusTone _severityTone(String severity) =>
    severity == kDqCritical ? TashilStatusTone.error : TashilStatusTone.warning;

class _TypeChips extends StatelessWidget {
  final List<DataQualityTypeSummary> types;
  const _TypeChips({required this.types});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final caption = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    return Wrap(
      spacing: TashilSpacing.lg,
      runSpacing: TashilSpacing.lg,
      crossAxisAlignment: WrapCrossAlignment.start,
      children: [
        for (final t in types)
          ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 168.0, maxWidth: 280.0),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                TashilStatusTag(
                  key: ValueKey('dq_type_chip_${t.type}'),
                  label: dqTypeShort(t.type, t.typeLabel),
                  tone: _severityTone(t.severity),
                ),
                TashilGap.xs,
                Text(
                  t.typeLabel,
                  key: ValueKey('dq_type_desc_${t.type}'),
                  maxLines: 3,
                  softWrap: true,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: caption,
                ),
                Text(
                  [
                    if (t.notFeedingNumbers)
                      '${countError(t.notFeedingOpen)} — ملف الخطة (غير محسوبة)'
                    else
                      countError(t.open),
                    if (t.impactEgp > 0)
                      CurrencyFormatter.formatCompactEGP(t.impactEgp),
                  ].join(' · '),
                  key: ValueKey('dq_type_meta_${t.type}'),
                  maxLines: 2,
                  softWrap: true,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: caption,
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _Filters extends StatelessWidget {
  final DataQualitySummary summary;
  final DataQualityFilter filter;
  final TextEditingController searchController;
  final ValueChanged<String> onSearch;
  final ValueChanged<DataQualityFilter> onChanged;
  const _Filters({
    required this.summary,
    required this.filter,
    required this.searchController,
    required this.onSearch,
    required this.onChanged,
  });

  Widget _row(ThemeData theme, String label, Widget control) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: theme.textTheme.labelLarge),
          TashilGap.sm,
          control,
        ],
      );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final types = <String, String>{
      for (final t in summary.types) t.type: t.typeLabel,
    };
    final sources = <String>{for (final t in summary.types) t.source};
    return TashilCard(
      key: const ValueKey('dq_filters'),
      padding: TashilInsets.allLg,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _row(
            theme,
            'الحالة',
            TashilConnectedButtonGroup<String>(
              key: const ValueKey('dq_filter_status'),
              shape: TashilConnectedShape.pill,
              segments: const [
                TashilSegment(value: '', label: kDqOpen),
                TashilSegment(value: kDqResolved, label: kDqResolved),
                TashilSegment(value: kDqIgnored, label: kDqIgnored),
                TashilSegment(value: 'all', label: 'الكل'),
              ],
              selected: filter.status,
              onChanged: (v) => onChanged(filter.copyWith(status: v)),
            ),
          ),
          TashilGap.lg,
          _row(
            theme,
            'الخطورة',
            TashilConnectedButtonGroup<String>(
              key: const ValueKey('dq_filter_severity'),
              shape: TashilConnectedShape.pill,
              segments: const [
                TashilSegment(value: '', label: 'الكل'),
                TashilSegment(value: kDqCritical, label: kDqCritical),
                TashilSegment(value: kDqWarning, label: kDqWarning),
              ],
              selected: filter.severity,
              onChanged: (v) => onChanged(filter.copyWith(severity: v)),
            ),
          ),
          TashilGap.lg,
          _row(
            theme,
            'المصدر',
            TashilFilterChipGroup<String>(
              key: const ValueKey('dq_filter_source'),
              singleSelect: true,
              options: [
                const TashilChipOption('', 'الكل'),
                for (final s in sources) TashilChipOption(s, dqSourceLabel(s)),
              ],
              selected: {filter.source},
              onChanged: (s) => onChanged(filter.copyWith(source: s.first)),
            ),
          ),
          TashilGap.lg,
          _row(
            theme,
            'النوع',
            TashilFilterChipGroup<String>(
              key: const ValueKey('dq_filter_type'),
              singleSelect: true,
              options: [
                const TashilChipOption('', 'الكل'),
                for (final e in types.entries) TashilChipOption(e.key, e.value),
              ],
              selected: {filter.type},
              onChanged: (s) => onChanged(filter.copyWith(type: s.first)),
            ),
          ),
          TashilGap.lg,
          TashilSearchField(
            key: const ValueKey('dq_search'),
            controller: searchController,
            hintText: 'ابحث بالصنف أو الكود أو الباركود أو النوع',
            onDebouncedChanged: onSearch,
          ),
        ],
      ),
    );
  }
}

class _IssuesTable extends StatelessWidget {
  final List<DataQualityIssue> issues;
  final bool isLoading;
  final ValueChanged<DataQualityIssue> onChangeStatus;
  final VoidCallback? onClearFilters;
  const _IssuesTable({
    required this.issues,
    required this.isLoading,
    required this.onChangeStatus,
    required this.onClearFilters,
  });

  static const double _typeWidth = 116.0;
  static const double _codeCell = 120.0;
  static const double _nameCell = 110.0;
  static const double _valuesCell = 120.0;
  static const double _statusWidth = 96.0;

  DataCell _codeAndBarcode(BuildContext context, DataQualityIssue i) {
    final theme = Theme.of(context);
    return DataCell(
      ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: _codeCell),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: TashilSpacing.sm),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              HyphenatedCodeText(
                i.itemCode,
                key: ValueKey('dq_item_code_${i.itemCode}'),
                maxWidth: _codeCell,
              ),
              if (i.barcode.isNotEmpty) ...[
                TashilGap.xs,
                Text(
                  i.barcode,
                  key: ValueKey('dq_barcode_${i.id}'),
                  maxLines: 1,
                  softWrap: false,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  DataCell _foundExpectedCell(BuildContext context, DataQualityIssue i) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    Widget line(Key key, String label, String value) => Text.rich(
          TextSpan(
            children: [
              TextSpan(text: '$label: ', style: muted),
              TextSpan(text: value.isEmpty ? '—' : value),
            ],
          ),
          key: key,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.bodyMedium,
        );
    return DataCell(
      ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: _valuesCell),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: TashilSpacing.sm),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              line(ValueKey('dq_found_${i.id}'), 'الموجود', i.foundValue),
              TashilGap.xs,
              line(ValueKey('dq_expected_${i.id}'), 'المتوقع', i.expectedValue),
            ],
          ),
        ),
      ),
    );
  }

  DataCell _nameCellFor(BuildContext context, DataQualityIssue i) => DataCell(
        ConstrainedBox(
          key: const ValueKey('dq_item_name'),
          constraints: const BoxConstraints(maxWidth: _nameCell),
          child: TashilTableCells.text(i.itemName).child,
        ),
        onTap: () => _openDetails(context, i),
      );

  void _openDetails(BuildContext context, DataQualityIssue i) {
    showTashilSideSheet<void>(
      context: context,
      title: i.typeLabel,
      builder: (ctx) => _IssueDetails(issue: i, onChangeStatus: onChangeStatus),
    );
  }

  DataCell _typeCell(BuildContext context, DataQualityIssue i) {
    final caption = Theme.of(context).textTheme.bodySmall?.copyWith(
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        );
    return DataCell(
      ConstrainedBox(
        key: ValueKey('dq_row_type_strip_${i.id}'),
        constraints: const BoxConstraints(maxWidth: _typeWidth),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: TashilSpacing.sm),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              TashilStatusTag(
                key: ValueKey('dq_row_type_chip_${i.id}'),
                label: dqTypeShort(i.type, i.typeLabel),
                tone: _severityTone(i.severity),
              ),
              TashilGap.xs,
              Text(
                i.typeLabel,
                maxLines: 3,
                softWrap: true,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: caption,
              ),
            ],
          ),
        ),
      ),
    );
  }

  DataCell _statusCell(BuildContext context, DataQualityIssue i) {
    final theme = Theme.of(context);
    final planOpen = i.notFeedingNumbers && i.status == kDqOpen;
    final tone = planOpen
        ? TashilStatusTone.neutral
        : i.status == kDqOpen
        ? TashilStatusTone.error
        : (i.status == kDqResolved
            ? TashilStatusTone.success
            : TashilStatusTone.neutral);
    final desc = [
      if (planOpen) 'لا يغذي أرقام',
      if (i.autoClosed) 'تلقائي',
      if (i.statusReason.isNotEmpty) i.statusReason,
    ].join(' · ');
    return DataCell(
      ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: _statusWidth),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: TashilSpacing.sm),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              TashilStatusTag(
                label: planOpen ? 'ملف الخطة' : i.status,
                tone: tone,
              ),
              if (desc.isNotEmpty) ...[
                TashilGap.xs,
                Text(
                  desc,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  DataCell _impactCell(DataQualityIssue i) {
    final key = ValueKey('dq_impact_chip_${i.id}');
    final impact = i.impactEgp;
    if (impact == null) {
      return DataCell(Center(child: Text('—', key: key)));
    }
    return DataCell(
      Center(
        child: TashilMoneyText(
          impact,
          key: key,
          display: TashilMoneyStyle.compact,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    const headings = <(String, bool)>[
      ('الخطورة', false),
      ('النوع', false),
      ('كود الصنف', false),
      ('اسم الصنف', false),
      ('الموجود / المتوقع', false),
      ('التأثير', true),
      ('الحالة', false),
      ('', false),
    ];
    final columns = [
      for (final (label, numeric) in headings)
        TashilTableCells.column(label, numeric: numeric),
    ];
    final theme = Theme.of(context);
    // Type and status cells stack a tag over a wrapped description, so rows
    // grow past the theme's 56dp cap.
    return KeyedSubtree(
      key: const ValueKey('dq_table_tonal_surface'),
      child: Theme(
        data: theme.copyWith(
          dataTableTheme: theme.dataTableTheme.copyWith(
            dataRowMinHeight: 64.0,
            dataRowMaxHeight: double.infinity,
          ),
        ),
        child: TashilDataTable(
          key: const ValueKey('dq_table'),
          title: 'قائمة الأخطاء',
          subtitle: isLoading ? 'جارٍ التحميل' : countError(issues.length),
          semanticsLabel: 'جدول الأخطاء',
          isLoading: isLoading,
          emptyState: TashilEmptyState(
            key: const ValueKey('dq_empty'),
            icon: Icons.fact_check_rounded,
            title: 'مفيش أخطاء مطابقة للفلاتر',
            message: 'جرّب تغيّر الفلاتر أو تمسح البحث',
            action: onClearFilters == null
                ? null
                : FilledButton.tonal(
                    onPressed: onClearFilters,
                    child: const Text('مسح الفلاتر'),
                  ),
          ),
          columns: columns,
          rows: [
            for (final i in issues)
              DataRow(
                cells: [
                  TashilTableCells.status(
                    i.severity,
                    tone: _severityTone(i.severity),
                  ),
                  _typeCell(context, i),
                  _codeAndBarcode(context, i),
                  _nameCellFor(context, i),
                  _foundExpectedCell(context, i),
                  _impactCell(i),
                  _statusCell(context, i),
                  DataCell(
                    IconButton(
                      key: ValueKey('dq_status_${i.id}'),
                      tooltip: 'تغيير الحالة',
                      icon: const Icon(AppIcons.edit),
                      onPressed: () => onChangeStatus(i),
                    ),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

class _IssueDetails extends StatelessWidget {
  final DataQualityIssue issue;
  final ValueChanged<DataQualityIssue> onChangeStatus;
  const _IssueDetails({required this.issue, required this.onChangeStatus});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final i = issue;
    String v(String x) => x.isEmpty ? '—' : x;
    final position = i.row > 0
        ? '${i.row}${i.column.isNotEmpty ? ' · ${i.column}' : ''}'
        : '—';
    final reason = [
      if (i.autoClosed) 'تلقائي',
      if (i.statusReason.isNotEmpty) i.statusReason,
    ].join(' · ');
    final lines = <(String, Widget)>[
      (
        'الخطورة',
        TashilStatusTag(label: i.severity, tone: _severityTone(i.severity)),
      ),
      ('الحالة', Text(v(i.status))),
      if (reason.isNotEmpty) ('سبب الحالة', Text(reason)),
      ('كود الصنف', Text(v(i.itemCode))),
      ('الباركود', Text(v(i.barcode))),
      ('اسم الصنف', Text(v(i.itemName))),
      ('الموجود', Text(v(i.foundValue))),
      ('المتوقع', Text(v(i.expectedValue))),
      (
        'التأثير',
        i.impactEgp == null
            ? const Text('—')
            : TashilMoneyText(i.impactEgp!, display: TashilMoneyStyle.compact),
      ),
      if (i.sheet.isNotEmpty) ('الشيت', Text(i.sheet)),
      ('الصف', Text(position)),
    ];
    return Column(
      key: ValueKey('dq_details_${i.id}'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (label, value) in lines) ...[
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: 110.0,
                child: Text(
                  label,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
              TashilGap.hMd,
              Expanded(
                child: DefaultTextStyle.merge(
                  style: theme.textTheme.bodyLarge,
                  child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: value,
                  ),
                ),
              ),
            ],
          ),
          TashilGap.md,
        ],
        TashilButtonGroup(
          items: [
            TashilButtonItem(
              key: ValueKey('dq_details_status_${i.id}'),
              label: 'تغيير الحالة',
              icon: AppIcons.edit,
              kind: TashilButtonKind.tonal,
              onPressed: () {
                Navigator.of(context).pop();
                onChangeStatus(i);
              },
            ),
          ],
        ),
      ],
    );
  }
}

class _StatusDialog extends StatefulWidget {
  final DataQualityIssue issue;
  const _StatusDialog({required this.issue});
  @override
  State<_StatusDialog> createState() => _StatusDialogState();
}

class _StatusDialogState extends State<_StatusDialog> {
  late String _status = widget.issue.status == kDqOpen ? kDqIgnored : kDqOpen;
  final _reason = TextEditingController();
  String? _err;

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return TashilDialog(
      title: 'تغيير حالة الخطأ',
      content: SizedBox(
        width: double.maxFinite,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              '${widget.issue.typeLabel} — ${widget.issue.itemCode}',
              maxLines: 3,
              softWrap: true,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodyMedium,
            ),
            if (widget.issue.itemName.isNotEmpty) ...[
              TashilGap.sm,
              Text(
                widget.issue.itemName,
                maxLines: 3,
                softWrap: true,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
            TashilGap.lg,
            Text('الحالة الجديدة', style: theme.textTheme.labelLarge),
            TashilGap.sm,
            TashilConnectedButtonGroup<String>(
              key: const ValueKey('dq_status_select'),
              shape: TashilConnectedShape.pill,
              segments: const [
                TashilSegment(value: kDqOpen, label: kDqOpen),
                TashilSegment(value: kDqResolved, label: kDqResolved),
                TashilSegment(value: kDqIgnored, label: kDqIgnored),
              ],
              selected: _status,
              onChanged: (v) => setState(() => _status = v),
            ),
            TashilGap.lg,
            TashilTextField(
              key: const ValueKey('dq_status_reason'),
              controller: _reason,
              label: 'السبب',
              maxLines: 3,
              errorText: _err,
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('إلغاء'),
        ),
        FilledButton(
          key: const ValueKey('dq_status_save'),
          onPressed: () {
            final r = _reason.text.trim();
            if (_status == kDqIgnored && r.isEmpty) {
              setState(() => _err = 'السبب مطلوب عند التجاهل');
              return;
            }
            Navigator.pop(context, (_status, r));
          },
          child: const Text('حفظ'),
        ),
      ],
    );
  }
}
