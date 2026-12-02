import 'package:flutter/material.dart';

import '../../../../core/design/semantic_colors.dart';
import '../../../../core/theme/m3_shape.dart';
import '../../../../core/theme/m3_spacing.dart';
import '../../../../core/utils/cairo_time.dart';
import '../../../../core/widgets/m3_button.dart';
import '../../../../core/widgets/m3_card.dart';
import '../../../../core/widgets/m3_data_table.dart';
import '../../../../core/widgets/m3_section_title.dart';
import '../../../../core/widgets/m3_states.dart';
import '../../../../core/widgets/m3_summary_kpi_card.dart';
import '../../data/ai_usage_models.dart';
import '../../data/ai_usage_repository.dart';

const String _pricingSourceHost = 'console.anthropic.com';

/// Super Admin page: AI API usage and money spent by the "اسأل بياناتك" chat.
class AiUsageScreen extends StatefulWidget {
  const AiUsageScreen({
    super.key,
    required this.repository,
    this.now,
    this.onBack,
  });

  final AiUsageRepository repository;

  /// Clock for the month selector (tests).
  final DateTime Function()? now;
  final VoidCallback? onBack;

  @override
  State<AiUsageScreen> createState() => _AiUsageScreenState();
}

class _AiUsageScreenState extends State<AiUsageScreen> {
  late String _month;
  late final String _currentMonth;
  AiUsageSummary? _data;
  AiUsageFailureKind? _error;
  bool _loading = true;
  int _seq = 0;

  @override
  void initState() {
    super.initState();
    final now = (widget.now ?? DateTime.now)().toUtc();
    _currentMonth = _monthKey(now);
    _month = _currentMonth;
    _load();
  }

  static String _monthKey(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}';

  static String _shiftMonth(String month, int delta) {
    final y = int.parse(month.substring(0, 4));
    final m = int.parse(month.substring(5, 7));
    return _monthKey(DateTime.utc(y, m + delta));
  }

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
        _error = e.kind;
        _loading = false;
      });
    } catch (_) {
      if (!mounted || seq != _seq) return;
      setState(() {
        _error = AiUsageFailureKind.server;
        _loading = false;
      });
    }
  }

  void _setMonth(String month) {
    if (month == _month) return;
    setState(() => _month = month);
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        key: const ValueKey('ai_usage_screen'),
        backgroundColor: cs.surface,
        body: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(M3Spacing.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                M3PageHeader(
                  title: 'استهلاك الذكاء الاصطناعي',
                  subtitle: 'AI Usage',
                  description:
                      'تكلفة واستهلاك واجهات الذكاء الاصطناعي لمحادثة «اسأل بياناتك» لكل الشركات',
                  leading: widget.onBack == null
                      ? null
                      : IconButton(
                          key: const ValueKey('ai_usage_back'),
                          tooltip: 'رجوع',
                          icon: const Icon(Icons.arrow_forward_rounded),
                          onPressed: widget.onBack,
                        ),
                  actions: M3ActionButtonGroup(
                    actions: [
                      M3ActionItem(
                        label: 'تحديث',
                        icon: Icons.refresh_rounded,
                        onPressed: _load,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: M3Spacing.sm),
                _MonthSelector(
                  month: _month,
                  canGoNext: _month.compareTo(_currentMonth) < 0,
                  onPrev: () => _setMonth(_shiftMonth(_month, -1)),
                  onNext: () => _setMonth(_shiftMonth(_month, 1)),
                ),
                const SizedBox(height: M3Spacing.sm),
                _body(context),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _body(BuildContext context) {
    if (_loading && _data == null) {
      return const Padding(
        padding: EdgeInsets.all(M3Spacing.xl),
        child: M3LoadingState(message: 'جارٍ تحميل بيانات الاستهلاك…'),
      );
    }
    if (_error != null && _data == null) {
      final forbidden = _error == AiUsageFailureKind.forbidden;
      return M3ErrorState(
        title: forbidden
            ? 'هذه الصفحة للمشرف العام فقط'
            : 'تعذّر تحميل بيانات الاستهلاك',
        message: forbidden ? null : 'تحقق من الاتصال ثم أعد المحاولة.',
        onRetry: forbidden ? null : _load,
      );
    }
    final d = _data!;
    return Opacity(
      opacity: _loading ? 0.5 : 1,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(bottom: M3Spacing.sm),
              child: Text(
                'تعذّر تحديث البيانات، المعروض آخر نتيجة ناجحة.',
                key: const ValueKey('ai_usage_stale'),
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
          if (d.truncated)
            const _Notice(
              key: ValueKey('ai_usage_truncated'),
              text: 'عدد الأسئلة كبير؛ قد تكون الأرقام التفصيلية جزئية.',
            ),
          if (d.spend.switchedToGemini)
            _Notice(
              key: const ValueKey('ai_usage_switched'),
              text:
                  'بلغ الاستهلاك ميزانية التحويل (${_usd(d.spend.switchBudgetUsd)}) فتُجاب الأسئلة بنموذج Gemini البديل حتى بداية الشهر القادم.',
              isWarning: true,
            ),
          _KpiRow(data: d),
          const SizedBox(height: M3Spacing.sm),
          _DailySpendCard(days: d.byDay),
          const SizedBox(height: M3Spacing.sm),
          _TenantTable(rows: d.byTenant),
          const SizedBox(height: M3Spacing.sm),
          _ModelTable(rows: d.byModel),
          const SizedBox(height: M3Spacing.sm),
          _RecentTable(rows: d.recent),
          const SizedBox(height: M3Spacing.sm),
          _PricingNote(data: d),
        ],
      ),
    );
  }
}

String _usd(double v, {int? digits}) {
  final abs = v.abs();
  final d = digits ?? (abs == 0 || abs >= 1 ? 2 : (abs >= 0.01 ? 3 : 4));
  return '\$${v.toStringAsFixed(d)}';
}

String _int(int v) {
  final s = v.abs().toString();
  final b = StringBuffer(v < 0 ? '-' : '');
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) b.write(',');
    b.write(s[i]);
  }
  return b.toString();
}

const _monthNamesAr = [
  'يناير',
  'فبراير',
  'مارس',
  'أبريل',
  'مايو',
  'يونيو',
  'يوليو',
  'أغسطس',
  'سبتمبر',
  'أكتوبر',
  'نوفمبر',
  'ديسمبر',
];

String _monthLabel(String month) {
  final y = month.substring(0, 4);
  final m = int.parse(month.substring(5, 7));
  return '${_monthNamesAr[m - 1]} $y';
}

String _outcomeLabel(String o) => switch (o) {
      'ok' => 'ناجح',
      'fallback' => 'بديل',
      'error' => 'خطأ',
      _ => o.isEmpty ? 'ناجح' : o,
    };

String _modelLabel(String provider, String model) {
  if (provider == 'none' || provider.isEmpty) {
    return model.isEmpty ? 'بدون نموذج' : model;
  }
  final name = model.isEmpty ? provider : model;
  return provider == 'gemini' ? '$name (Gemini)' : name;
}

class _MonthSelector extends StatelessWidget {
  const _MonthSelector({
    required this.month,
    required this.canGoNext,
    required this.onPrev,
    required this.onNext,
  });

  final String month;
  final bool canGoNext;
  final VoidCallback onPrev;
  final VoidCallback onNext;

  @override
  Widget build(BuildContext context) {
    return Row(
      key: const ValueKey('ai_usage_month_selector'),
      children: [
        // RTL: "previous" sits to the right and points right.
        IconButton.outlined(
          key: const ValueKey('ai_usage_prev_month'),
          tooltip: 'الشهر السابق',
          icon: const Icon(Icons.chevron_right_rounded),
          onPressed: onPrev,
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: M3Spacing.sm),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                _monthLabel(month),
                key: const ValueKey('ai_usage_month_label'),
                style: Theme.of(context).textTheme.titleMedium,
              ),
              Text(
                month,
                key: const ValueKey('ai_usage_month_key'),
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
              ),
            ],
          ),
        ),
        IconButton.outlined(
          key: const ValueKey('ai_usage_next_month'),
          tooltip: 'الشهر التالي',
          icon: const Icon(Icons.chevron_left_rounded),
          onPressed: canGoNext ? onNext : null,
        ),
      ],
    );
  }
}

class _Notice extends StatelessWidget {
  const _Notice({super.key, required this.text, this.isWarning = false});

  final String text;
  final bool isWarning;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: M3Spacing.sm),
      child: Container(
        padding: const EdgeInsets.all(M3Spacing.s12),
        decoration: BoxDecoration(
          color: isWarning ? cs.errorContainer : cs.surfaceContainerHigh,
          borderRadius: M3Shape.radiusMd,
        ),
        child: Row(
          children: [
            Icon(
              isWarning
                  ? Icons.warning_amber_rounded
                  : Icons.info_outline_rounded,
              color: isWarning ? cs.onErrorContainer : cs.onSurfaceVariant,
            ),
            const SizedBox(width: M3Spacing.xs),
            Expanded(
              child: Text(
                text,
                style: TextStyle(
                  color: isWarning ? cs.onErrorContainer : cs.onSurface,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _KpiRow extends StatelessWidget {
  const _KpiRow({required this.data});

  final AiUsageSummary data;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final sem = TashilSemanticColors.of(context);
    final s = data.spend;
    final cards = <Widget>[
      M3SummaryKpiCard(
        valueKey: const ValueKey('ai_usage_kpi_spend'),
        title: data.isCurrentMonth ? 'المصروف هذا الشهر' : 'المصروف في الشهر',
        value: _usd(s.monthSpendUsd),
        subtitle: s.ledgerAvailable
            ? 'من سجل الاستهلاك الشهري'
            : 'مجموع الأسئلة المسجلة',
        icon: Icons.payments_rounded,
        color: cs.primary,
      ),
      _RemainingCard(spend: s),
      M3SummaryKpiCard(
        valueKey: const ValueKey('ai_usage_kpi_questions'),
        title: 'عدد الأسئلة',
        value: _int(data.questions.month),
        subtitle: data.isCurrentMonth
            ? 'اليوم: ${_int(data.questions.today)} · استدعاءات: ${_int(data.tokens.aiCalls)}'
            : 'استدعاءات: ${_int(data.tokens.aiCalls)}',
        icon: Icons.forum_rounded,
        color: sem.info.color,
      ),
      M3SummaryKpiCard(
        valueKey: const ValueKey('ai_usage_kpi_avg'),
        title: 'متوسط تكلفة السؤال',
        value: _usd(data.questions.avgCostUsd),
        subtitle:
            'رموز: ${_int(data.tokens.input)} إدخال / ${_int(data.tokens.output)} إخراج',
        icon: Icons.calculate_rounded,
        color: cs.tertiary,
      ),
    ];
    return LayoutBuilder(builder: (context, c) {
      final cols = c.maxWidth >= 1000 ? 4 : (c.maxWidth >= 560 ? 2 : 1);
      const gap = M3Spacing.sm;
      final w = (c.maxWidth - gap * (cols - 1)) / cols;
      return Wrap(
        spacing: gap,
        runSpacing: gap,
        children: [for (final card in cards) SizedBox(width: w, child: card)],
      );
    });
  }
}

class _RemainingCard extends StatelessWidget {
  const _RemainingCard({required this.spend});

  final AiUsageSpend spend;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final sem = TashilSemanticColors.of(context);
    final credit = spend.monthlyCreditUsd;
    final fraction = credit <= 0
        ? 0.0
        : (spend.monthSpendUsd / credit).clamp(0.0, 1.0).toDouble();
    final danger = fraction >= 0.9;
    final accent = danger ? cs.error : sem.success.color;
    final valueStyle = M3SummaryKpiStyle.valueStyle(context);
    final subStyle = M3SummaryKpiStyle.subtitleStyle(context);
    return Container(
      key: const ValueKey('ai_usage_kpi_remaining'),
      padding: M3SummaryKpiStyle.padding,
      decoration: BoxDecoration(
        color: cs.surfaceContainerLow,
        borderRadius: M3SummaryKpiStyle.radius,
        border: Border.all(color: cs.outlineVariant.withValues(alpha: 0.5)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Container(
              padding: M3SummaryKpiStyle.iconPadding,
              decoration: BoxDecoration(
                color: accent.withValues(alpha: 0.12),
                borderRadius: M3SummaryKpiStyle.iconRadius,
              ),
              child: Icon(Icons.savings_rounded,
                  color: accent, size: M3SummaryKpiStyle.iconSize),
            ),
            const SizedBox(width: M3SummaryKpiStyle.iconGap),
            Expanded(
              child: M3SectionTitle(
                'المتبقي من ${_usd(credit).replaceAll('.00', '')}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ]),
          M3Spacing.gapSM,
          Text(
            _usd(spend.creditRemainingUsd),
            key: const ValueKey('ai_usage_remaining_value'),
            style: valueStyle,
          ),
          const SizedBox(height: M3SummaryKpiStyle.valueGap),
          ClipRRect(
            borderRadius: M3Shape.radiusSm,
            child: LinearProgressIndicator(
              key: const ValueKey('ai_usage_credit_progress'),
              value: fraction,
              minHeight: 8,
              color: accent,
              backgroundColor: cs.surfaceContainerHighest,
            ),
          ),
          const SizedBox(height: M3SummaryKpiStyle.valueGap),
          Text(
            'مستهلك ${spend.creditUsedPct.toStringAsFixed(1)}% · التحويل إلى Gemini عند ${_usd(spend.switchBudgetUsd).replaceAll('.00', '')} (متبقٍ ${_usd(spend.switchBudgetRemainingUsd)})',
            key: const ValueKey('ai_usage_switch_budget'),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: subStyle,
          ),
        ],
      ),
    );
  }
}

class _DailySpendCard extends StatelessWidget {
  const _DailySpendCard({required this.days});

  final List<AiUsageBucket> days;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final maxCost =
        days.fold<double>(0, (m, d) => d.costUsd > m ? d.costUsd : m);
    return M3Card(
      key: const ValueKey('ai_usage_daily_chart'),
      padding: M3Spacing.pSm,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const M3SectionTitle('المصروف اليومي (بالدولار، بتوقيت UTC)'),
          const SizedBox(height: M3Spacing.xs),
          if (days.isEmpty || maxCost == 0)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: M3Spacing.md),
              child: Text(
                'لا استهلاك مسجل في هذا الشهر.',
                key: const ValueKey('ai_usage_daily_empty'),
                style: theme.textTheme.bodyMedium
                    ?.copyWith(color: cs.onSurfaceVariant),
              ),
            )
          else ...[
            SizedBox(
              height: 140,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  for (final d in days)
                    Expanded(
                      child: Tooltip(
                        message:
                            '${d.key}\n${_usd(d.costUsd)} · ${_int(d.questions)} سؤال',
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 1),
                          child: Align(
                            alignment: Alignment.bottomCenter,
                            child: FractionallySizedBox(
                              widthFactor: 1.0,
                              heightFactor: d.costUsd <= 0
                                  ? 0.0
                                  : (d.costUsd / maxCost).clamp(0.02, 1.0),
                              child: DecoratedBox(
                                key: ValueKey('ai_usage_bar_${d.key}'),
                                decoration: BoxDecoration(
                                  color: cs.primary,
                                  borderRadius: const BorderRadius.vertical(
                                    top: Radius.circular(3),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: M3Spacing.xxs),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(days.first.key.substring(5),
                    style: theme.textTheme.bodySmall),
                Text('الأعلى: ${_usd(maxCost)}',
                    key: const ValueKey('ai_usage_daily_max'),
                    style: theme.textTheme.bodySmall),
                Text(days.last.key.substring(5),
                    style: theme.textTheme.bodySmall),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

DataColumn _col(String label, {bool numeric = false}) =>
    DataColumn(label: Text(label), numeric: numeric);

class _TenantTable extends StatelessWidget {
  const _TenantTable({required this.rows});

  final List<AiUsageBucket> rows;

  @override
  Widget build(BuildContext context) {
    return M3DataTable(
      key: const ValueKey('ai_usage_tenant_table'),
      title: 'حسب الشركة',
      columns: [
        _col('الشركة'),
        _col('الأسئلة', numeric: true),
        _col('رموز الإدخال', numeric: true),
        _col('رموز الإخراج', numeric: true),
        _col('التكلفة', numeric: true),
      ],
      rows: [
        for (final r in rows)
          DataRow(cells: [
            DataCell(Text(r.key)),
            DataCell(Text(_int(r.questions))),
            DataCell(Text(_int(r.inputTokens))),
            DataCell(Text(_int(r.outputTokens))),
            DataCell(Text(_usd(r.costUsd))),
          ]),
      ],
    );
  }
}

class _ModelTable extends StatelessWidget {
  const _ModelTable({required this.rows});

  final List<AiUsageBucket> rows;

  @override
  Widget build(BuildContext context) {
    return M3DataTable(
      key: const ValueKey('ai_usage_model_table'),
      title: 'حسب النموذج (Claude مقابل Gemini البديل)',
      columns: [
        _col('النموذج'),
        _col('الأسئلة', numeric: true),
        _col('الاستدعاءات', numeric: true),
        _col('رموز الإدخال', numeric: true),
        _col('رموز الإخراج', numeric: true),
        _col('التكلفة', numeric: true),
      ],
      rows: [
        for (final r in rows)
          DataRow(cells: [
            DataCell(Text(_modelLabel(r.provider, r.model))),
            DataCell(Text(_int(r.questions))),
            DataCell(Text(_int(r.aiCalls))),
            DataCell(Text(_int(r.inputTokens))),
            DataCell(Text(_int(r.outputTokens))),
            DataCell(Text(_usd(r.costUsd))),
          ]),
      ],
    );
  }
}

class _RecentTable extends StatelessWidget {
  const _RecentTable({required this.rows});

  final List<AiUsageRecent> rows;

  @override
  Widget build(BuildContext context) {
    return M3DataTable(
      key: const ValueKey('ai_usage_recent_table'),
      title: 'آخر الأسئلة',
      subtitle: 'الوقت بتوقيت القاهرة',
      columns: [
        _col('الوقت'),
        _col('الشركة'),
        _col('المستخدم'),
        _col('النموذج'),
        _col('الرموز (إدخال / إخراج)', numeric: true),
        _col('التكلفة', numeric: true),
        _col('الحالة'),
      ],
      rows: [
        for (final r in rows)
          DataRow(cells: [
            DataCell(Text(CairoTime.format(r.createdAt))),
            DataCell(Text(r.tenantId)),
            DataCell(Text(r.userId)),
            DataCell(Text(_modelLabel(r.provider, r.model))),
            DataCell(Text('${_int(r.inputTokens)} / ${_int(r.outputTokens)}')),
            DataCell(Text(_usd(r.costUsd, digits: 4))),
            DataCell(Tooltip(
              message: r.questionPreview.isEmpty
                  ? r.status
                  : '${r.status}\n${r.questionPreview}',
              child: Text(_outcomeLabel(r.outcome)),
            )),
          ]),
      ],
    );
  }
}

class _PricingNote extends StatelessWidget {
  const _PricingNote({required this.data});

  final AiUsageSummary data;

  @override
  Widget build(BuildContext context) {
    final p = data.pricing;
    String rate(double v) => v == v.roundToDouble()
        ? '\$${v.toStringAsFixed(0)}'
        : '\$${v.toStringAsFixed(2)}';
    return M3Card(
      key: const ValueKey('ai_usage_pricing_note'),
      padding: M3Spacing.pSm,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Icon(Icons.info_outline_rounded,
                color: Theme.of(context).colorScheme.onSurfaceVariant),
            const SizedBox(width: M3Spacing.xs),
            const M3SectionTitle('ملاحظة عن التكلفة'),
          ]),
          const SizedBox(height: M3Spacing.xs),
          Text(
            'التكاليف تقديرية وتُحسب من عدد الرموز بحسب الأسعار المستخدمة في الكود'
            '${p.model.isEmpty ? '' : ' (${p.model})'}: '
            'الإدخال ${rate(p.inputUsdPerMTok)} لكل مليون رمز، '
            'والإخراج ${rate(p.outputUsdPerMTok)} لكل مليون رمز. '
            'تكلفة Gemini البديل غير محسوبة (تظهر كصفر). '
            'الفاتورة الرسمية والمرجع النهائي هو $_pricingSourceHost.',
            key: const ValueKey('ai_usage_pricing_text'),
          ),
        ],
      ),
    );
  }
}
