import 'package:flutter/material.dart';

import '../../../../core/design/components/tashil_banner.dart';
import '../../../../core/design/components/tashil_button_group.dart';
import '../../../../core/design/components/tashil_card.dart';
import '../../../../core/design/components/tashil_filter_chip_group.dart';
import '../../../../core/design/components/tashil_kpi_card.dart';
import '../../../../core/design/components/tashil_search_field.dart';
import '../../../../core/design/components/tashil_states.dart';
import '../../../../core/design/components/tashil_status_tag.dart';
import '../../../../core/design/semantic_colors.dart';
import '../../../../core/design/tokens.dart';
import '../../../../core/design/typography.dart';
import '../../../../core/network/api_client.dart' show TenantProfileModel;
import '../../../../core/utils/excel_export_service.dart';
import '../../data/ai_usage_models.dart';
import '../../data/ai_usage_repository.dart';
import '../widgets/ai_usage_daily_chart.dart';
import '../widgets/ai_usage_format.dart';
import '../widgets/ai_usage_tables.dart';

enum _DayRange { month, week, today }

enum _Section { tenants, models, recent }

/// Super Admin page: AI API usage and money spent by the «اسأل بياناتك» chat,
/// for one month. Every figure comes from the backend; the filters narrow the
/// returned rows on the client.
class AiUsageScreen extends StatefulWidget {
  const AiUsageScreen({
    super.key,
    required this.repository,
    this.loadTenants,
    this.now,
    this.onBack,
  });

  final AiUsageRepository repository;

  /// Companies for turning tenant ids into names (the admin tenants call).
  /// Ids are shown as they are when it is null or fails.
  final Future<List<TenantProfileModel>> Function()? loadTenants;

  /// Clock for the month selector (tests).
  final DateTime Function()? now;
  final VoidCallback? onBack;

  /// Widths at which the KPI row becomes two and four columns, and below which
  /// the page switches to the phone layout.
  static const double compactWidth = 600;
  static const double wideWidth = 960;

  @override
  State<AiUsageScreen> createState() => _AiUsageScreenState();
}

class _AiUsageScreenState extends State<AiUsageScreen> {
  late String _month;
  late final String _currentMonth;
  late final DateTime _nowUtc;
  AiUsageSummary? _data;
  AiUsageException? _error;
  bool _loading = true;
  int _seq = 0;

  final Map<String, String> _names = {};

  _DayRange _range = _DayRange.month;
  String? _tenant;
  String _provider = 'all';
  String? _outcome;
  String _query = '';
  String _companyQuery = '';
  _Section _section = _Section.tenants;
  final _search = TextEditingController();

  @override
  void initState() {
    super.initState();
    _nowUtc = (widget.now ?? DateTime.now)().toUtc();
    _currentMonth = _monthKey(_nowUtc);
    _month = _currentMonth;
    _load();
    _loadNames();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  static String _monthKey(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}';

  static String _dayKey(DateTime d) =>
      '${_monthKey(d)}-${d.day.toString().padLeft(2, '0')}';

  static String _shiftMonth(String month, int delta) {
    final y = int.parse(month.substring(0, 4));
    final m = int.parse(month.substring(5, 7));
    return _monthKey(DateTime.utc(y, m + delta));
  }

  Future<void> _loadNames() async {
    final load = widget.loadTenants;
    if (load == null) return;
    try {
      final tenants = await load();
      if (!mounted) return;
      setState(() {
        for (final t in tenants) {
          final name = t.displayName.trim();
          if (name.isEmpty) continue;
          for (final k in [
            t.tenantId,
            t.slug,
            if (t.slug.startsWith('tenant-')) t.slug.substring(7),
          ]) {
            if (k.trim().isNotEmpty) _names[k.trim().toLowerCase()] = name;
          }
        }
      });
    } catch (_) {
      // Names are a nicety; the ids stay readable without them.
    }
  }

  String _nameOf(String key) => _names[key.trim().toLowerCase()] ?? key;

  Future<void> _load() async {
    final seq = ++_seq;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final data = await widget.repository.load(month: _month);
      if (!mounted || seq != _seq) return;
      setState(() {
        _data = data;
        _loading = false;
      });
    } on AiUsageException catch (e) {
      if (!mounted || seq != _seq) return;
      setState(() {
        _error = e;
        _loading = false;
      });
    } catch (_) {
      if (!mounted || seq != _seq) return;
      setState(() {
        _error = const AiUsageException(AiUsageFailureKind.server);
        _loading = false;
      });
    }
  }

  void _setMonth(String month) {
    if (month == _month) return;
    setState(() {
      _month = month;
      // Never show one month's figures under another month's name.
      _data = null;
      _tenant = null;
      _range = _DayRange.month;
    });
    _load();
  }

  bool get _filtersActive =>
      _tenant != null ||
      _provider != 'all' ||
      _outcome != null ||
      _query.isNotEmpty ||
      _range != _DayRange.month;

  String get _filterSignature =>
      '$_month|$_range|$_tenant|$_provider|$_outcome|$_query';

  void _clearFilters() {
    setState(() {
      _tenant = null;
      _provider = 'all';
      _outcome = null;
      _query = '';
      _companyQuery = '';
      _range = _DayRange.month;
      _search.clear();
    });
  }

  void _toggleTenant(String key) =>
      setState(() => _tenant = _tenant == key ? null : key);

  void _showGemini() => setState(() {
        _provider = 'gemini';
        _section = _Section.recent;
      });

  // ---------------------------------------------------------------- data ---

  /// UTC days of the selected range inside the month (up to today in the
  /// current month).
  List<String> _rangeDays(AiUsageSummary d) {
    final y = int.parse(_month.substring(0, 4));
    final m = int.parse(_month.substring(5, 7));
    final lastOfMonth = DateTime.utc(y, m + 1, 0).day;
    final last = d.isCurrentMonth && _month == _currentMonth
        ? _nowUtc.day.clamp(1, lastOfMonth)
        : lastOfMonth;
    final first = switch (_range) {
      _DayRange.month => 1,
      _DayRange.week => (last - 6).clamp(1, last),
      _DayRange.today => last,
    };
    return [for (var i = first; i <= last; i++) _dayKey(DateTime.utc(y, m, i))];
  }

  List<AiUsageDay> _chartDays(AiUsageSummary d) {
    final byKey = {for (final b in d.byDay) b.key: b};
    final days = _rangeDays(d);
    // Keep days the backend reports beyond "today" (clock skew) visible.
    final extra = d.byDay
        .where((b) => !days.contains(b.key) && b.key.startsWith(_month))
        .where((b) => _range == _DayRange.month)
        .map((b) => b.key);
    final all = {...days, ...extra}.toList()..sort();
    return [
      for (final k in all)
        AiUsageDay(k,
            costUsd: byKey[k]?.costUsd ?? 0,
            questions: byKey[k]?.questions ?? 0),
    ];
  }

  List<AiUsageBucket> _tenantRows(AiUsageSummary d) => [
        for (final b in d.byTenant)
          if (_tenant == null || b.key == _tenant) b,
      ];

  List<AiUsageBucket> _modelRows(AiUsageSummary d) => [
        for (final b in d.byModel)
          if (_provider == 'all' ||
              AiUsageFormat.providerKey(b.provider) == _provider)
            b,
      ];

  List<AiUsageRecent> _recentRows(AiUsageSummary d) {
    final days = _range == _DayRange.month ? null : _rangeDays(d).toSet();
    final q = _query.trim().toLowerCase();
    return [
      for (final r in d.recent)
        if ((_tenant == null || r.tenantId == _tenant) &&
            (_provider == 'all' ||
                AiUsageFormat.providerKey(r.provider) == _provider) &&
            (_outcome == null ||
                (r.outcome.isEmpty ? 'ok' : r.outcome) == _outcome) &&
            (days == null || days.contains(_dayKey(r.createdAt))) &&
            (q.isEmpty ||
                r.questionPreview.toLowerCase().contains(q) ||
                r.userId.toLowerCase().contains(q) ||
                r.tenantId.toLowerCase().contains(q) ||
                _nameOf(r.tenantId).toLowerCase().contains(q) ||
                r.reportId.toLowerCase().contains(q)))
          r,
    ];
  }

  void _exportCsv() {
    final d = _data;
    if (d == null) return;
    final rows = _recentRows(d);
    final csv = ExcelExportService.generateCsv(
      headers: const [
        'الوقت (القاهرة)',
        'الشركة',
        'المستخدم',
        'السؤال',
        'المزوّد',
        'النموذج',
        'الاستدعاءات',
        'رموز الإدخال',
        'رموز الإخراج',
        'المدة (مللي ثانية)',
        'التكلفة (دولار)',
        'النتيجة',
        'حالة التنفيذ',
        'معرّف التقرير',
      ],
      rows: [
        for (final r in rows)
          [
            '${AiUsageFormat.cairo(r.createdAt).$1} ${AiUsageFormat.cairo(r.createdAt).$2}',
            _nameOf(r.tenantId),
            r.userId,
            r.questionPreview,
            AiUsageFormat.providerName(r.provider),
            AiUsageFormat.modelName(r.provider, r.model),
            r.aiCalls,
            r.inputTokens,
            r.outputTokens,
            r.durationMs,
            r.costUsd.toStringAsFixed(4),
            AiUsageFormat.outcome(r.outcome).$1,
            AiUsageFormat.status(r.status),
            r.reportId,
          ],
      ],
    );
    ExcelExportService.downloadCsv('ai_usage_$_month.csv', csv);
  }

  // -------------------------------------------------------------- layout ---

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        key: const ValueKey('ai_usage_screen'),
        backgroundColor: cs.surface,
        body: SafeArea(
          child: LayoutBuilder(builder: (context, c) {
            final margin = TashilSpacing.pageMarginForWidth(c.maxWidth);
            final compact = c.maxWidth < AiUsageScreen.compactWidth;
            return SingleChildScrollView(
              padding: EdgeInsets.symmetric(
                  horizontal: margin, vertical: TashilSpacing.xl),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1280),
                  child: LayoutBuilder(builder: (context, inner) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _header(context, compact),
                        TashilGap.xl,
                        _filters(context, compact),
                        if (_loading && _data != null) ...[
                          TashilGap.lg,
                          const TashilLoadingState(
                            key: ValueKey('ai_usage_refreshing'),
                            linear: true,
                            message: 'جارٍ تحديث بيانات الشهر المختار…',
                          ),
                        ],
                        ..._body(context, compact, inner.maxWidth),
                      ],
                    );
                  }),
                ),
              ),
            );
          }),
        ),
      ),
    );
  }

  Widget _header(BuildContext context, bool compact) {
    final theme = Theme.of(context);
    final titleBlock = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('استهلاك الذكاء الاصطناعي',
            style: TashilType.emphasized(
                theme.textTheme, TashilTextRole.headlineSmall)),
        TashilGap.xs,
        Text(
          'متابعة تكلفة واستهلاك واجهات الذكاء الاصطناعي لمحادثة «اسأل بياناتك» عبر جميع الشركات',
          style: theme.textTheme.bodyMedium
              ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
        ),
      ],
    );
    final back = widget.onBack == null
        ? null
        : IconButton(
            key: const ValueKey('ai_usage_back'),
            tooltip: 'رجوع إلى بوابة الإدارة',
            icon: const Icon(Icons.arrow_back_rounded),
            onPressed: widget.onBack,
          );
    final actions = TashilButtonGroup(items: [
      TashilButtonItem(
        key: const ValueKey('ai_usage_refresh'),
        label: 'تحديث',
        icon: Icons.refresh_rounded,
        kind: TashilButtonKind.tonal,
        isLoading: _loading,
        onPressed: _load,
      ),
      TashilButtonItem(
        key: const ValueKey('ai_usage_export'),
        label: 'تصدير CSV',
        icon: Icons.download_rounded,
        kind: TashilButtonKind.outlined,
        tooltip: 'تصدير سجل الأسئلة الظاهر',
        onPressed: _data == null || _data!.recent.isEmpty ? null : _exportCsv,
      ),
      if (_filtersActive)
        TashilButtonItem(
          key: const ValueKey('ai_usage_clear_filters'),
          label: 'مسح الفلاتر',
          icon: Icons.filter_alt_off_rounded,
          kind: TashilButtonKind.text,
          onPressed: _clearFilters,
        ),
    ]);
    final head = Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (back != null) ...[back, TashilGap.hSm],
        Expanded(child: titleBlock),
        if (!compact) ...[TashilGap.hLg, actions],
      ],
    );
    if (!compact) return head;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [head, TashilGap.md, actions],
    );
  }

  Widget _filterRow(
      BuildContext context, bool compact, String label, Widget child) {
    final style = Theme.of(context)
        .textTheme
        .labelLarge
        ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant);
    if (compact) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [Text(label, style: style), TashilGap.xs, child],
      );
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        SizedBox(width: 72, child: Text(label, style: style)),
        TashilGap.hMd,
        Expanded(child: child),
      ],
    );
  }

  Widget _monthSelector(BuildContext context) {
    final theme = Theme.of(context);
    final canGoNext = _month.compareTo(_currentMonth) < 0;
    return Row(
      key: const ValueKey('ai_usage_month_selector'),
      mainAxisSize: MainAxisSize.min,
      children: [
        // RTL: «previous» sits on the right and points right.
        IconButton.outlined(
          key: const ValueKey('ai_usage_prev_month'),
          tooltip: 'الشهر السابق',
          icon: const Icon(Icons.chevron_right_rounded),
          onPressed: () => _setMonth(_shiftMonth(_month, -1)),
        ),
        Padding(
          padding: TashilInsets.hMd,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                AiUsageFormat.monthLabel(_month),
                key: const ValueKey('ai_usage_month_label'),
                style: TashilType.emphasized(
                    theme.textTheme, TashilTextRole.titleMedium),
              ),
              Text(
                _month,
                key: const ValueKey('ai_usage_month_key'),
                textDirection: TextDirection.ltr,
                style: TashilType.tabular(
                        theme.textTheme.bodySmall ?? const TextStyle())
                    .copyWith(color: theme.colorScheme.onSurfaceVariant),
              ),
            ],
          ),
        ),
        IconButton.outlined(
          key: const ValueKey('ai_usage_next_month'),
          tooltip: 'الشهر التالي',
          icon: const Icon(Icons.chevron_left_rounded),
          onPressed: canGoNext ? () => _setMonth(_shiftMonth(_month, 1)) : null,
        ),
      ],
    );
  }

  Widget _filters(BuildContext context, bool compact) {
    final d = _data;
    final isCurrent = _month == _currentMonth;
    final range = TashilConnectedButtonGroup<_DayRange>(
      shape: TashilConnectedShape.pill,
      segments: [
        const TashilSegment(value: _DayRange.month, label: 'الشهر كاملًا'),
        const TashilSegment(value: _DayRange.week, label: 'آخر 7 أيام'),
        if (isCurrent)
          const TashilSegment(value: _DayRange.today, label: 'اليوم'),
      ],
      selected: _range,
      onChanged: (r) => setState(() => _range = r),
    );

    final children = <Widget>[
      Wrap(
        spacing: TashilSpacing.xl,
        runSpacing: TashilSpacing.md,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [_monthSelector(context), if (d != null) range],
      ),
    ];

    if (d != null) {
      final companies = [...d.byTenant]
        ..sort((a, b) => b.costUsd.compareTo(a.costUsd));
      final many = companies.length > 6;
      final cq = _companyQuery.trim().toLowerCase();
      final shown = many
          ? [
              ...companies.where((b) =>
                  cq.isEmpty ||
                  _nameOf(b.key).toLowerCase().contains(cq) ||
                  b.key.toLowerCase().contains(cq)),
            ].take(8).toList()
          : companies;
      if (_tenant != null && !shown.any((b) => b.key == _tenant)) {
        final sel = companies.where((b) => b.key == _tenant);
        shown.insertAll(0, sel);
      }
      String short(String s) => s.length > 20 ? '${s.substring(0, 19)}…' : s;

      final providers = <String>{'anthropic', 'gemini'};
      for (final b in d.byModel) {
        providers.add(AiUsageFormat.providerKey(b.provider));
      }
      final outcomes = d.byOutcome;

      children.addAll([
        TashilGap.lg,
        _filterRow(
          context,
          compact,
          'الشركة',
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (many) ...[
                SizedBox(
                  width: compact ? double.infinity : 320,
                  child: TashilSearchField(
                    key: const ValueKey('ai_usage_company_search'),
                    hintText: 'ابحث عن شركة',
                    onChanged: (v) => setState(() => _companyQuery = v),
                  ),
                ),
                TashilGap.sm,
              ],
              TashilFilterChipGroup<String>(
                key: const ValueKey('ai_usage_company_filter'),
                singleSelect: true,
                options: [
                  const TashilChipOption('company:*', 'الكل'),
                  for (final b in shown)
                    TashilChipOption('company:${b.key}', short(_nameOf(b.key))),
                ],
                selected: {'company:${_tenant ?? '*'}'},
                onChanged: (s) {
                  final v = s.first.substring('company:'.length);
                  setState(() => _tenant = v == '*' ? null : v);
                },
              ),
            ],
          ),
        ),
        TashilGap.md,
        Wrap(
          spacing: TashilSpacing.xl,
          runSpacing: TashilSpacing.md,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            _filterRowInline(
              context,
              compact,
              'النموذج',
              TashilConnectedButtonGroup<String>(
                key: const ValueKey('ai_usage_model_filter'),
                shape: TashilConnectedShape.pill,
                segments: [
                  const TashilSegment(value: 'all', label: 'الكل'),
                  for (final p in providers)
                    TashilSegment(
                        value: p, label: AiUsageFormat.providerName(p)),
                ],
                selected: _provider,
                onChanged: (p) => setState(() => _provider = p),
              ),
            ),
            _filterRowInline(
              context,
              compact,
              'الحالة',
              TashilFilterChipGroup<String>(
                key: const ValueKey('ai_usage_outcome_filter'),
                singleSelect: true,
                options: [
                  const TashilChipOption('outcome:*', 'الكل'),
                  for (final o in const ['ok', 'fallback', 'error'])
                    TashilChipOption('outcome:$o',
                        '${AiUsageFormat.outcome(o).$1} (${AiUsageFormat.count(outcomes[o] ?? 0)})'),
                ],
                selected: {'outcome:${_outcome ?? '*'}'},
                onChanged: (s) {
                  final v = s.first.substring('outcome:'.length);
                  setState(() => _outcome = v == '*' ? null : v);
                },
              ),
            ),
          ],
        ),
        TashilGap.md,
        Wrap(
          spacing: TashilSpacing.lg,
          runSpacing: TashilSpacing.sm,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            SizedBox(
              width: compact ? double.infinity : 400,
              child: TashilSearchField(
                key: const ValueKey('ai_usage_search'),
                controller: _search,
                hintText: 'ابحث في نص السؤال أو المستخدم أو الشركة…',
                onChanged: (v) => setState(() => _query = v),
                onCleared: () => setState(() => _query = ''),
              ),
            ),
            if (_filtersActive)
              const TashilStatusTag(
                key: ValueKey('ai_usage_filtered_tag'),
                label: 'نتائج مفلترة',
                tone: TashilStatusTone.info,
                icon: Icons.filter_alt_rounded,
              ),
          ],
        ),
        if (_filtersActive) ...[
          TashilGap.sm,
          Text(
            'تُطبَّق الفلاتر على الجداول وسجل الأسئلة، ويتبع الرسم اليومي نطاق الأيام فقط. مؤشرات الميزانية في الأعلى للشهر كاملًا.',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant),
          ),
        ],
      ]);
    }

    return TashilCard(
      key: const ValueKey('ai_usage_filters'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      ),
    );
  }

  Widget _filterRowInline(
      BuildContext context, bool compact, String label, Widget child) {
    if (compact) return _filterRow(context, true, label, child);
    final style = Theme.of(context)
        .textTheme
        .labelLarge
        ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(width: 72, child: Text(label, style: style)),
        TashilGap.hMd,
        Flexible(child: child),
      ],
    );
  }

  List<Widget> _body(BuildContext context, bool compact, double width) {
    final d = _data;
    if (d == null && _error != null) {
      return [TashilGap.xl, _errorState()];
    }
    if (d == null) {
      return [
        TashilGap.xl,
        Semantics(
          label: 'جارٍ تحميل بيانات استهلاك الذكاء الاصطناعي…',
          liveRegion: true,
          child: _kpis(context, null, width),
        ),
        TashilGap.xl,
        const AiUsageDailyChart(days: [], isLoading: true),
        TashilGap.xl,
        if (!compact)
          AiUsageTenantTable(
            rows: const [],
            shareBase: 0,
            nameOf: _nameOf,
            selected: null,
            onSelect: (_) {},
            compact: false,
            isLoading: true,
          ),
      ];
    }

    final emptyMonth =
        d.questions.month == 0 && d.byTenant.isEmpty && d.recent.isEmpty;
    final filteredEmpty = TashilEmptyState(
      icon: Icons.filter_alt_off_rounded,
      title: 'لا توجد نتائج مطابقة للفلاتر',
      message: 'جرّب تغيير الشركة أو النموذج أو مسح البحث.',
      action: TashilButtonGroup(items: [
        TashilButtonItem(
          label: 'مسح الفلاتر',
          icon: Icons.filter_alt_off_rounded,
          onPressed: _clearFilters,
        ),
      ]),
    );

    return [
      ..._banners(d),
      TashilGap.xl,
      _kpis(context, d, width),
      TashilGap.xl,
      if (emptyMonth)
        TashilCard(
          key: const ValueKey('ai_usage_empty_month'),
          child: TashilEmptyState(
            icon: Icons.insights_rounded,
            title:
                'لا يوجد استهلاك مسجّل في شهر ${AiUsageFormat.monthLabel(_month)}',
            message:
                'لم تُسجَّل أي أسئلة في محادثة «اسأل بياناتك» خلال هذا الشهر.',
            action: _month == _currentMonth
                ? null
                : TashilButtonGroup(items: [
                    TashilButtonItem(
                      key: const ValueKey('ai_usage_back_to_current'),
                      label: 'العودة إلى الشهر الحالي',
                      icon: Icons.today_rounded,
                      onPressed: () => _setMonth(_currentMonth),
                    ),
                  ]),
          ),
        )
      else ...[
        AiUsageDailyChart(days: _chartDays(d)),
        TashilGap.xl,
        ..._tables(d, compact, filteredEmpty),
      ],
      TashilGap.xl,
      _pricingNote(context, d),
    ];
  }

  Widget _errorState() {
    final e = _error!;
    final (title, message, retry) = switch (e.kind) {
      AiUsageFailureKind.forbidden => (
          'هذه الصفحة للمشرف العام فقط',
          'سجّل الدخول بحساب مشرف النظام للوصول إلى تقارير الاستهلاك.',
          false
        ),
      AiUsageFailureKind.network => (
          'تعذّر الاتصال بالخادم',
          'تحقق من الاتصال بالإنترنت ثم أعد المحاولة.',
          true
        ),
      AiUsageFailureKind.server when e.statusCode == 503 => (
          'خدمة تقارير الاستهلاك غير مفعّلة',
          'لم يُضبط مخزن سجلات الاستهلاك على الخادم بعد. أعد المحاولة لاحقًا.',
          true
        ),
      AiUsageFailureKind.server => (
          'تعذّر تحميل بيانات الاستهلاك',
          'حدث خطأ غير متوقع في الخادم. أعد المحاولة بعد قليل.',
          true
        ),
    };
    return TashilCard(
      key: const ValueKey('ai_usage_error'),
      child: TashilErrorState(
        title: title,
        message: message,
        onRetry: retry ? _load : null,
      ),
    );
  }

  List<Widget> _banners(AiUsageSummary d) {
    final out = <Widget>[];
    void add(Widget w) => out
      ..add(TashilGap.lg)
      ..add(w);
    if (_error != null) {
      add(TashilBanner(
        key: const ValueKey('ai_usage_stale'),
        tone: TashilStatusTone.error,
        message: 'تعذّر تحديث البيانات، وتظهر حاليًا آخر نتيجة ناجحة.',
        actionLabel: 'إعادة المحاولة',
        onAction: _load,
      ));
    }
    if (d.spend.switchedToGemini) {
      final over = d.spend.monthSpendUsd >= d.spend.monthlyCreditUsd &&
          d.spend.monthlyCreditUsd > 0;
      add(TashilBanner(
        key: const ValueKey('ai_usage_switched'),
        tone: over ? TashilStatusTone.error : TashilStatusTone.warning,
        title: 'تم التحويل إلى Gemini',
        message:
            'بلغ استهلاك هذا الشهر حد التحويل (${AiUsageFormat.ltr(AiUsageFormat.usd(d.spend.switchBudgetUsd))})، وتُجاب الأسئلة الجديدة تلقائيًا بنموذج Gemini البديل حتى بداية الشهر القادم.',
        actionLabel: 'عرض أسئلة Gemini',
        onAction: _showGemini,
      ));
    }
    if (d.truncated) {
      add(const TashilBanner(
        key: ValueKey('ai_usage_truncated'),
        tone: TashilStatusTone.info,
        message:
            'عدد الأسئلة كبير هذا الشهر (تجاوز 20,000 سجل)؛ قد تكون الجداول التفصيلية جزئية بينما يظل إجمالي المصروف في البطاقة من سجل الفوترة الشهري.',
      ));
    }
    return out;
  }

  Widget _kpis(BuildContext context, AiUsageSummary? d, double width) {
    final cs = Theme.of(context).colorScheme;
    final sem = TashilSemanticColors.of(context);
    final loading = d == null;
    final cards = <Widget>[];

    if (d == null) {
      for (final (t, icon) in const [
        ('مصروف الشهر', Icons.payments_rounded),
        ('المتبقي من الرصيد الشهري', Icons.account_balance_wallet_rounded),
        ('الأسئلة والاستدعاءات', Icons.forum_rounded),
        ('متوسط تكلفة السؤال', Icons.calculate_rounded),
      ]) {
        cards.add(TashilKpiCard(
            title: t, value: '—', icon: icon, isLoading: loading));
      }
    } else {
      final s = d.spend;
      final credit = s.monthlyCreditUsd;
      final used =
          credit <= 0 ? 0.0 : (s.monthSpendUsd / credit).clamp(0.0, 1.0);
      final pct = credit <= 0 ? 0.0 : s.monthSpendUsd / credit * 100;
      final (
        stateLabel,
        stateTone,
        stateColor
      ) = s.switchedToGemini || pct >= 90
          ? ('تم التحويل لـ Gemini', TashilStatusTone.error, cs.error)
          : pct >= 75
              ? ('اقترب من الحد', TashilStatusTone.warning, sem.warning.color)
              : ('وضع طبيعي', TashilStatusTone.success, sem.success.color);

      final logged = s.ledgerAvailable &&
          (s.loggedSpendUsd - s.monthSpendUsd).abs() >= 0.01;
      cards.add(TashilKpiCard(
        key: const ValueKey('ai_usage_kpi_spend_card'),
        title: _filtersActive ? 'مصروف الشهر (كامل)' : 'مصروف الشهر',
        value: AiUsageFormat.usd(s.monthSpendUsd),
        valueKey: const ValueKey('ai_usage_kpi_spend'),
        icon: Icons.payments_rounded,
        iconColor: cs.primary,
        tag: TashilStatusTag(
            label:
                'من أصل ${AiUsageFormat.ltr(AiUsageFormat.usd(credit, digits: 0))}'),
        detail: [
          s.ledgerAvailable
              ? 'من سجل الفوترة الشهري'
              : 'من مجموع الأسئلة المسجلة',
          'أسئلة الذكاء: ${AiUsageFormat.count(d.questions.aiQuestions)}',
          if (logged)
            'المسجّل بالأسئلة: ${AiUsageFormat.ltr(AiUsageFormat.usd(s.loggedSpendUsd))}',
        ].join(' · '),
        detailKey: const ValueKey('ai_usage_kpi_spend_detail'),
      ));

      cards.add(TashilKpiCard(
        key: const ValueKey('ai_usage_kpi_remaining'),
        title: 'المتبقي من الرصيد الشهري',
        icon: Icons.account_balance_wallet_rounded,
        iconColor: stateColor,
        tag: TashilStatusTag(
          key: const ValueKey('ai_usage_credit_state'),
          label: stateLabel,
          tone: stateTone,
        ),
        valueWidget: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              AiUsageFormat.usd(s.creditRemainingUsd),
              key: const ValueKey('ai_usage_remaining_value'),
              maxLines: 1,
              softWrap: false,
              style: TashilType.tabular(TashilType.emphasized(
                  Theme.of(context).textTheme, TashilTextRole.headlineSmall)),
            ),
            TashilGap.sm,
            SizedBox(
              width: 200,
              child: ClipRRect(
                borderRadius: TashilRadius.fullBorder,
                child: LinearProgressIndicator(
                  key: const ValueKey('ai_usage_credit_progress'),
                  value: used,
                  minHeight: 6,
                  color: stateColor,
                  backgroundColor: cs.surfaceContainerHighest,
                  semanticsLabel: 'نسبة استهلاك الرصيد الشهري',
                ),
              ),
            ),
          ],
        ),
        detail:
            'مستهلك ${AiUsageFormat.ltr(AiUsageFormat.percent(pct))} · حد التحويل إلى Gemini عند ${AiUsageFormat.ltr(AiUsageFormat.usd(s.switchBudgetUsd, digits: 0))} (متبقٍ ${AiUsageFormat.ltr(AiUsageFormat.usd(s.switchBudgetRemainingUsd))})',
        detailKey: const ValueKey('ai_usage_kpi_remaining_detail'),
      ));

      final ok = d.byOutcome['ok'] ?? 0;
      final outcomeTotal = d.byOutcome.values.fold<int>(0, (a, b) => a + b);
      final rate = outcomeTotal == 0 ? null : ok / outcomeTotal * 100;
      cards.add(TashilKpiCard(
        key: const ValueKey('ai_usage_kpi_questions_card'),
        title: 'الأسئلة والاستدعاءات',
        value: AiUsageFormat.count(d.questions.month),
        valueKey: const ValueKey('ai_usage_kpi_questions'),
        icon: Icons.forum_rounded,
        iconColor: sem.info.color,
        tag: rate == null
            ? null
            : TashilStatusTag(
                label:
                    'نسبة النجاح ${AiUsageFormat.ltr('${rate.toStringAsFixed(0)}%')}',
                tone: rate >= 80
                    ? TashilStatusTone.success
                    : TashilStatusTone.warning,
              ),
        detail: [
          if (d.isCurrentMonth)
            'اليوم: ${AiUsageFormat.count(d.questions.today)}',
          'استدعاءات النماذج: ${AiUsageFormat.count(d.tokens.aiCalls)}',
          'ناجح: ${AiUsageFormat.count(ok)}',
          if ((d.byOutcome['error'] ?? 0) > 0)
            'خطأ: ${AiUsageFormat.count(d.byOutcome['error']!)}',
        ].join(' · '),
        detailKey: const ValueKey('ai_usage_kpi_questions_detail'),
      ));

      cards.add(TashilKpiCard(
        key: const ValueKey('ai_usage_kpi_avg_card'),
        title: 'متوسط تكلفة السؤال',
        value: AiUsageFormat.usd(d.questions.avgCostUsd, digits: 3),
        valueKey: const ValueKey('ai_usage_kpi_avg'),
        icon: Icons.calculate_rounded,
        iconColor: cs.tertiary,
        detail:
            'الإدخال: ${AiUsageFormat.ltr(AiUsageFormat.compact(d.tokens.input))} · الإخراج: ${AiUsageFormat.ltr(AiUsageFormat.compact(d.tokens.output))} رمز',
        detailKey: const ValueKey('ai_usage_kpi_avg_detail'),
        tooltip:
            'رموز الإدخال: ${AiUsageFormat.count(d.tokens.input)} · رموز الإخراج: ${AiUsageFormat.count(d.tokens.output)}',
      ));
    }

    final columns = width >= AiUsageScreen.wideWidth
        ? 4
        : width >= AiUsageScreen.compactWidth
            ? 2
            : 1;
    final rows = <Widget>[];
    for (var i = 0; i < cards.length; i += columns) {
      if (rows.isNotEmpty) rows.add(TashilGap.lg);
      final slice = cards.sublist(i, (i + columns).clamp(0, cards.length));
      rows.add(IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var j = 0; j < slice.length; j++) ...[
              if (j > 0) TashilGap.hLg,
              Expanded(child: slice[j]),
            ],
          ],
        ),
      ));
    }
    return Column(
      key: const ValueKey('ai_usage_kpis'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: rows,
    );
  }

  List<Widget> _tables(AiUsageSummary d, bool compact, Widget filteredEmpty) {
    final shareBase = d.byTenant.fold<double>(0, (s, b) => s + b.costUsd);
    final tenants = AiUsageTenantTable(
      rows: _tenantRows(d),
      shareBase: shareBase,
      nameOf: _nameOf,
      selected: _tenant,
      onSelect: _toggleTenant,
      compact: compact,
      emptyState: filteredEmpty,
    );
    final models = AiUsageModelTable(
      rows: _modelRows(d),
      outcomes: d.byOutcome,
      compact: compact,
      emptyState: filteredEmpty,
    );
    final recent = AiUsageRecentTable(
      rows: _recentRows(d),
      total: d.recent.length,
      nameOf: _nameOf,
      compact: compact,
      filterSignature: _filterSignature,
      emptyState: filteredEmpty,
    );
    if (!compact) {
      return [tenants, TashilGap.xl, models, TashilGap.xl, recent];
    }
    return [
      TashilConnectedButtonGroup<_Section>(
        key: const ValueKey('ai_usage_mobile_tabs'),
        segments: const [
          TashilSegment(value: _Section.tenants, label: 'الشركات'),
          TashilSegment(value: _Section.models, label: 'النماذج'),
          TashilSegment(value: _Section.recent, label: 'سجل الأسئلة'),
        ],
        selected: _section,
        onChanged: (s) => setState(() => _section = s),
      ),
      TashilGap.lg,
      switch (_section) {
        _Section.tenants => tenants,
        _Section.models => models,
        _Section.recent => recent,
      },
    ];
  }

  Widget _pricingNote(BuildContext context, AiUsageSummary d) {
    final theme = Theme.of(context);
    final p = d.pricing;
    final model = p.model.isEmpty ? 'Claude' : p.model;
    final source = p.sourceUrl
        .trim()
        .replaceFirst(RegExp(r'^https?://'), '')
        .replaceFirst(RegExp(r'/$'), '');
    final text = StringBuffer(
        'التكاليف المعروضة تقديرية، وتُحسب من عدد الرموز وفق التعرفة المعتمدة حاليًا لنموذج ${AiUsageFormat.ltr(model)}: '
        '${AiUsageFormat.ltr(AiUsageFormat.rate(p.inputUsdPerMTok))} لكل مليون رمز إدخال، '
        'و${AiUsageFormat.ltr(AiUsageFormat.rate(p.outputUsdPerMTok))} لكل مليون رمز إخراج. '
        'استهلاك نموذج Gemini البديل غير مسعّر هنا ويظهر بقيمة ${AiUsageFormat.ltr(r'$0.00')}. '
        'تُحتسب المجاميع لأسئلة «اسأل بياناتك» فقط، والمرجع المالي الرسمي هو فاتورة Anthropic الشهرية.');
    if (source.isNotEmpty) {
      text.write(' مصدر التعرفة: ${AiUsageFormat.ltr(source)}');
    }
    return TashilCard.filled(
      key: const ValueKey('ai_usage_pricing_note'),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.info_rounded,
              size: TashilSizes.icon,
              color: theme.colorScheme.onSurfaceVariant),
          TashilGap.hMd,
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('ملاحظة عن التسعير والنطاق',
                    style: TashilType.emphasized(
                        theme.textTheme, TashilTextRole.titleSmall)),
                TashilGap.xs,
                Text(
                  text.toString(),
                  key: const ValueKey('ai_usage_pricing_text'),
                  style: theme.textTheme.bodyMedium,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
