import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../../core/network/api_client.dart';
import '../../../../core/theme/m3_shape.dart';
import '../../../../core/theme/m3_spacing.dart';
import '../../../../core/theme/m3_status_colors.dart';
import '../../../../core/utils/cost_coverage.dart';
import '../../../../core/utils/currency_formatter.dart';
import 'package:tashil_web/core/design/components/tashil_states.dart';
import 'package:tashil_web/core/design/components/tashil_status_tag.dart';
import 'package:tashil_web/core/design/tokens.dart';

/// «من السعر الرسمي إلى الفاتورة» for the Sell-In tab, in compact rows:
///  * إعدادات السلسلة: official − invoice discount = expected invoice (chain terms from Product
///    Master › «السلاسل — الضريبة والخصومات», else the default terms);
///  * الفعلي: − execution differences + unpriced = net supply (Excel Net V) + VAT = invoices;
///  * بعد الفاتورة (متوقع), when the chain has an extra discount: net − the off-invoice rebate =
///    net after the rebate. The rebate is never an execution difference.
///  * When part of the selected months is before the price list (TDS-20), the bridge above only covers
///    the covered months: الفعلي ends at «صافي الشهور المغطاة بقائمة الأسعار», and one more row adds the
///    net before the list (قبل قائمة الأسعار — مش محسوب في الفرق) to reach صافي التوريد, + VAT = invoices.
/// The backend rounds every line so the rows add up to the piastre.
class SellInPriceWaterfallCard extends StatelessWidget {
  const SellInPriceWaterfallCard({
    super.key,
    required this.data,
    required this.chainLabel,
    this.loading = false,
  });

  final SellInExplorerResponse data;
  final String Function(String chain) chainLabel;
  final bool loading;

  /// Floor for a chip's width; a row also never squeezes a chip below its measured label/badge.
  static const double minChipWidth = 112.0;
  static const double _opWidth = 20.0;
  static const double _rowLabelWidth = 108.0;

  /// Caption under the «قبل قائمة الأسعار» step (TDS-20).
  static const String beforeListNote = 'قبل قائمة الأسعار — مش محسوب في الفرق';

  /// Why the extra discount is not an execution difference.
  static const String rebateExplanation =
      'خصم تعاقدي بياخده السلسلة من أدكو برا الفاتورة (إشعار خصم/دعم). مش فرق تنفيذ.';

  static String pct(double v, {int decimals = 2}) {
    final s = v.toStringAsFixed(decimals).replaceFirst(RegExp(r'\.?0+$'), '');
    return '${s == '-0' ? '0' : s}%';
  }

  /// Saved terms show exactly; a weighted average is rounded to one decimal (exact in the tooltip).
  String _badge(double v) => data.termsAveraged ? 'متوسط ${pct(v, decimals: 1)}' : pct(v);

  String? _breakdown(String Function(SellInChainTerms t) line) {
    if (data.chainTerms.isEmpty) return null;
    return [for (final t in data.chainTerms) '${chainLabel(t.chain)}: ${line(t)}${t.saved ? '' : ' (افتراضي)'}']
        .join('\n');
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final ac = M3StatusColors.of(context).accents;
    final d = data;
    final expected = d.totalExpectedNetEgp;
    final net = d.totalNetExclVatEgp;
    final execution = d.totalExecutionDifferenceEgp;
    final averaged = d.termsAveraged;
    String full(double v) => CurrencyFormatter.formatEGP(v, showDecimals: true);
    String avgNote(String what) => averaged ? '\nمتوسط مرجّح بالسعر الرسمي — $what لكل سلسلة:' : '';

    final settings = <Object>[
      _Step(
        key: 'official',
        label: 'السعر الرسمي',
        value: d.totalOfficialListExclVatEgp,
        sub: 'القائمة × الكمية',
        accent: ac.neutral,
        tooltip: '${full(d.totalOfficialListExclVatEgp)}\nسعر الكرتونة الرسمي (بدون ضريبة) × كميات ملف Sell-In',
      ),
      _Op.minus,
      _Step(
        key: 'invoice',
        label: 'خصم الفاتورة',
        value: d.totalInvoiceDiscountEgp,
        badge: _badge(d.invoiceDiscountPct),
        sub: 'من السعر الرسمي',
        accent: ac.alert,
        tooltip: [
          '${full(d.totalInvoiceDiscountEgp)}${averaged ? ' • ${pct(d.invoiceDiscountPct)}' : ''}${avgNote('خصم الفاتورة')}',
          if (averaged) _breakdown((t) => pct(t.invoiceDiscountPct)),
        ].whereType<String>().join('\n'),
      ),
      _Op.equals,
      _Step(
        key: 'expected',
        label: 'الفاتورة المتوقعة',
        value: expected,
        sub: 'حسب إعدادات السلسلة',
        accent: cs.primary,
        tooltip: '${full(expected)}\nالسعر الرسمي × (1 − خصم الفاتورة)',
      ),
    ];
    final partial = d.hasBeforePriceListNet;
    final covered = d.coveredNetEgp;
    final executionStep = _Step(
      key: 'execution',
      label: 'فروق التنفيذ',
      value: execution,
      badge: expected != 0 ? pct(execution / expected * 100) : null,
      sub: execution < 0 ? 'أعلى من المتوقع' : 'عروض / انحراف سعر',
      accent: ac.caution,
      tooltip: '${full(execution)}\nالفاتورة المتوقعة − صافي الأصناف المسعّرة في الملف'
          '${partial ? ' (الشهور المغطاة بقائمة الأسعار بس)' : ''}'
          '${execution < 0 ? '\nسالب: الفعلي أعلى من المتوقع' : ''}',
    );
    final unpricedStep = _Step(
      key: 'unpriced',
      label: 'بلا سعر رسمي',
      value: d.totalUnpricedNetEgp,
      sub: 'أصناف غير مطابقة',
      accent: ac.neutral,
      tooltip: '${full(d.totalUnpricedNetEgp)}\nصافي أصناف الملف بدون سعر في قائمة الأسعار',
    );
    final netStep = _Step(
      key: 'net',
      label: 'صافي التوريد',
      value: net,
      sub: '${CurrencyFormatter.formatNumber(d.totalCases.round())} كرتونة',
      accent: cs.primary,
      emphasis: true,
      tooltip:
          '${full(net)}\n${CurrencyFormatter.formatNumber(d.totalUnitsPieces)} وحدة • بعد المرتجعات، قبل الضريبة',
    );
    final vatStep = _Step(
      key: 'vat',
      label: 'الضريبة',
      value: d.totalVat14Egp,
      badge: _badge(d.vatRatePct),
      sub: 'على صافي التوريد',
      accent: cs.secondary,
      tooltip: [
        '${full(d.totalVat14Egp)}${averaged ? ' • ${pct(d.vatRatePct)}' : ''}${avgNote('الضريبة')}',
        if (averaged) _breakdown((t) => pct(t.vatRatePct)),
      ].whereType<String>().join('\n'),
    );
    final invoicesStep = _Step(
      key: 'invoices',
      label: 'الفواتير',
      value: d.totalGrossInclVatEgp,
      sub: 'شامل الضريبة',
      accent: ac.tealStrong,
      emphasis: true,
      tooltip: full(d.totalGrossInclVatEgp),
    );

    final beforeListBreakdown = _beforeListByChain(full);
    final actual = <Object>[
      _Op.minus,
      executionStep,
      _Op.plus,
      unpricedStep,
      _Op.equals,
      if (partial)
        _Step(
          key: 'net_covered',
          label: 'صافي الشهور المغطاة بقائمة الأسعار',
          value: covered,
          sub: 'الفرق محسوب عليها بس',
          accent: cs.primary,
          emphasis: true,
          tooltip: '${full(covered)}\nالفاتورة المتوقعة − فروق التنفيذ + بلا سعر رسمي',
        )
      else ...[
        netStep,
        _Op.plus,
        vatStep,
        _Op.equals,
        invoicesStep,
      ],
    ];
    final beforeList = <Object>[
      _Step(
        key: 'covered_in',
        label: 'صافي الشهور المغطاة',
        value: covered,
        sub: 'بقائمة الأسعار',
        accent: cs.primary,
        tooltip: full(covered),
      ),
      _Op.plus,
      _Step(
        key: 'before_list',
        label: 'قبل قائمة الأسعار',
        value: d.totalBeforePriceListNetEgp,
        sub: 'مش محسوب في الفرق',
        accent: ac.neutral,
        tooltip: [
          '${full(d.totalBeforePriceListNetEgp)}\nصافي الشهور اللي قبل تاريخ قائمة الأسعار. '
              'الرسمي والمتوقع وفروق التنفيذ مش بيتحسبوا عليها.',
          if (beforeListBreakdown != null) beforeListBreakdown,
        ].join('\n'),
      ),
      _Op.equals,
      netStep,
      _Op.plus,
      vatStep,
      _Op.equals,
      invoicesStep,
    ];

    final rebate = d.totalOffInvoiceRebateEgp;
    final afterInvoice = <Object>[
      _Step(
        key: 'rebate_net',
        label: 'الصافي الفعلي',
        value: net,
        sub: 'صافي التوريد',
        accent: cs.primary,
        tooltip: full(net),
      ),
      _Op.minus,
      _Step(
        key: 'extra',
        label: 'خصم إضافي',
        value: rebate,
        badge: _badge(d.extraDiscountPct),
        sub: 'بعد الفاتورة • متوقع',
        accent: ac.neutral,
        tooltip: [
          '${full(rebate)}${averaged ? ' • ${pct(d.extraDiscountPct)}' : ''}\n'
              '${SellInPriceWaterfallCard.rebateExplanation}${avgNote('الخصم الإضافي')}',
          if (averaged) _breakdown((t) => pct(t.extraDiscountPct)),
        ].whereType<String>().join('\n'),
      ),
      _Op.equals,
      _Step(
        key: 'net_after_rebate',
        label: 'الصافي بعد الخصم',
        value: d.totalNetAfterRebateEgp,
        sub: 'بعد إشعار الخصم',
        accent: cs.primary,
        tooltip: '${full(d.totalNetAfterRebateEgp)}\nالصافي الفعلي − الخصم الإضافي بعد الفاتورة',
      ),
    ];
    final showAfterInvoice = rebate != 0 || d.extraDiscountPct > 0;

    final scope = _scopeTag();
    return Container(
      key: const ValueKey('sellin_waterfall_strip'),
      padding: const EdgeInsets.all(TashilSpacing.md),
      decoration: BoxDecoration(
        color: cs.surfaceContainerHigh,
        borderRadius: M3Shape.radiusLg,
        border: Border.all(color: cs.outlineVariant.withValues(alpha: 0.5)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: TashilSpacing.sm,
            runSpacing: TashilSpacing.xs,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Icon(Icons.account_tree_rounded, size: 18, color: cs.primary),
              Text('من السعر الرسمي إلى الفاتورة',
                  style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700, color: cs.onSurface)),
              if (scope != null)
                _Tag(
                  key: const ValueKey('sellin_waterfall_scope'),
                  text: scope,
                  bg: cs.secondaryContainer,
                  fg: cs.onSecondaryContainer,
                  tooltip: _breakdown((t) =>
                      'فاتورة ${pct(t.invoiceDiscountPct)} • إضافي ${pct(t.extraDiscountPct)} • ضريبة ${pct(t.vatRatePct)}'),
                ),
            ],
          ),
          const SizedBox(height: TashilSpacing.sm),
          _StepRow(
            key: const ValueKey('sellin_waterfall_row_settings'),
            rowLabel: 'إعدادات السلسلة',
            rowHint: 'حاسبة الطلبيات',
            items: settings,
            loading: loading,
          ),
          const SizedBox(height: TashilSpacing.sm),
          _StepRow(
            key: const ValueKey('sellin_waterfall_row_actual'),
            rowLabel: 'الفعلي',
            rowHint: partial ? 'الشهور المغطاة' : 'ملف Sell-In',
            items: actual,
            loading: loading,
          ),
          if (partial) ...[
            const SizedBox(height: TashilSpacing.sm),
            _StepRow(
              key: const ValueKey('sellin_waterfall_row_before_list'),
              rowLabel: 'كل الشهور',
              rowHint: 'قبل القائمة + بعدها',
              items: beforeList,
              loading: loading,
            ),
            if (!loading) _beforeListNote(context, beforeListBreakdown),
          ],
          if (showAfterInvoice) ...[
            const SizedBox(height: TashilSpacing.sm),
            _StepRow(
              key: const ValueKey('sellin_waterfall_row_after_invoice'),
              rowLabel: 'بعد الفاتورة (متوقع)',
              rowHint: 'إشعار خصم / دعم',
              items: afterInvoice,
              loading: loading,
            ),
          ],
        ],
      ),
    );
  }

  /// «فتح الله: 79.8M\nكارفور: …» for the chains that have months before the price list.
  String? _beforeListByChain(String Function(double) full) {
    final lines = [
      for (final t in data.chainTerms)
        if (t.beforePriceListNetEgp != 0) '${chainLabel(t.chain)}: ${full(t.beforePriceListNetEgp)}',
    ];
    return lines.isEmpty ? null : lines.join('\n');
  }

  /// One line under the «قبل قائمة الأسعار» step: why it is outside the difference, the month the
  /// price list starts from, and (several chains) each chain's share.
  Widget _beforeListNote(BuildContext context, String? byChain) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final from = priceListFromLabel(data.priceListEffectiveFrom);
    final perChain = [
      for (final t in data.chainTerms)
        if (t.beforePriceListNetEgp != 0)
          '${chainLabel(t.chain)}: ${CurrencyFormatter.formatCompactEGP(t.beforePriceListNetEgp)}',
    ];
    return Padding(
      key: const ValueKey('sellin_waterfall_before_list_note'),
      padding: const EdgeInsetsDirectional.only(
        start: SellInPriceWaterfallCard._rowLabelWidth + TashilSpacing.xs,
        top: TashilSpacing.xs,
      ),
      child: Wrap(
        spacing: TashilSpacing.sm,
        runSpacing: TashilSpacing.xs,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(
            SellInPriceWaterfallCard.beforeListNote,
            key: const ValueKey('sellin_waterfall_before_list_note_text'),
            style: theme.textTheme.labelMedium?.copyWith(color: cs.onSurfaceVariant),
          ),
          if (from.isNotEmpty)
            TashilStatusTag(
              key: const ValueKey('sellin_waterfall_price_list_from'),
              label: from,
              tone: TashilStatusTone.info,
              icon: Icons.calendar_month_rounded,
            ),
          if (data.chainTerms.length > 1 && perChain.isNotEmpty)
            Tooltip(
              message: byChain ?? '',
              child: Text(
                'قبل القائمة لكل سلسلة: ${perChain.join(' • ')}',
                key: const ValueKey('sellin_waterfall_before_list_by_chain'),
                style: theme.textTheme.labelMedium?.copyWith(color: cs.onSurfaceVariant),
              ),
            ),
        ],
      ),
    );
  }

  String? _scopeTag() {
    final terms = data.chainTerms;
    if (data.termsAveraged) return 'كل السلاسل • كل سلسلة بإعداداتها';
    if (terms.length != 1) return null;
    final t = terms.single;
    return '${chainLabel(t.chain)} • ${t.saved ? 'إعدادات محفوظة' : 'الافتراضي'}';
  }
}

enum _Op { minus, plus, equals }

class _Step {
  const _Step({
    required this.key,
    required this.label,
    required this.value,
    required this.sub,
    required this.accent,
    this.badge,
    this.emphasis = false,
    this.tooltip,
  });

  final String key;
  final String label;
  final double value;
  final String sub;
  final Color accent;
  final String? badge;
  final bool emphasis;
  final String? tooltip;
}

class _Tag extends StatelessWidget {
  const _Tag({super.key, required this.text, required this.bg, required this.fg, this.tooltip});

  final String text;
  final Color bg;
  final Color fg;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final tag = Container(
      padding: const EdgeInsets.symmetric(horizontal: TashilSpacing.sm, vertical: M3Spacing.s2),
      decoration: BoxDecoration(color: bg, borderRadius: M3Shape.radiusSm),
      child: Text(text,
          style: Theme.of(context)
              .textTheme
              .labelSmall
              ?.copyWith(fontWeight: FontWeight.w700, color: fg)),
    );
    return tooltip == null ? tag : Tooltip(message: tooltip!, child: tag);
  }
}

/// One labelled row of chips joined by − / + / = icons. When a chip would be narrower than its
/// label + badge (or sub-line) the row wraps instead of ellipsizing them.
class _StepRow extends StatelessWidget {
  const _StepRow(
      {super.key, required this.rowLabel, required this.rowHint, required this.items, required this.loading});

  final String rowLabel;
  final String rowHint;
  final List<Object> items;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    const opW = SellInPriceWaterfallCard._opWidth;
    final label = Container(
      width: SellInPriceWaterfallCard._rowLabelWidth,
      padding: const EdgeInsets.symmetric(horizontal: TashilSpacing.sm, vertical: TashilSpacing.xs),
      decoration: BoxDecoration(color: cs.surfaceContainerHighest, borderRadius: M3Shape.radiusMd),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(rowLabel,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.labelMedium?.copyWith(fontWeight: FontWeight.w700, color: cs.onSurface)),
          Text(rowHint,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.labelSmall?.copyWith(color: cs.onSurfaceVariant)),
        ],
      ),
    );
    final steps = items.whereType<_Step>().length;
    final ops = items.length - steps;
    // Row 1 starts with a chip, row 2 with an operator; the spacer keeps their chips aligned.
    final lead = items.first is _Op ? 0.0 : opW;
    final minChipWidth = items
        .whereType<_Step>()
        .fold(SellInPriceWaterfallCard.minChipWidth, (double m, s) => math.max(m, _StepChip.minWidth(context, s)));
    return LayoutBuilder(builder: (context, c) {
      final avail = c.maxWidth - SellInPriceWaterfallCard._rowLabelWidth - TashilSpacing.xs - lead;
      final fits = (avail - ops * opW) / steps >= minChipWidth;
      if (fits) {
        return IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              label,
              const SizedBox(width: TashilSpacing.xs),
              if (lead > 0) SizedBox(width: lead),
              for (final it in items)
                if (it is _Op) _OpIcon(it) else Expanded(child: _StepChip(it as _Step, loading: loading)),
            ],
          ),
        );
      }
      // Narrow: label on top, chips wrap at the minimum width (an operator stays before its chip).
      final perLine = ((c.maxWidth + opW) / (minChipWidth + opW)).floor().clamp(1, steps);
      final chipW = (c.maxWidth - perLine * opW) / perLine;
      final children = <Widget>[];
      _Op? pending;
      for (final it in items) {
        if (it is _Op) {
          pending = it;
          continue;
        }
        children.add(Row(mainAxisSize: MainAxisSize.min, children: [
          pending != null ? _OpIcon(pending) : const SizedBox(width: opW),
          SizedBox(width: chipW, child: _StepChip(it as _Step, loading: loading)),
        ]));
        pending = null;
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          label,
          const SizedBox(height: TashilSpacing.xs),
          Wrap(runSpacing: TashilSpacing.xs, children: children),
        ],
      );
    });
  }
}

class _OpIcon extends StatelessWidget {
  const _OpIcon(this.op);

  final _Op op;

  @override
  Widget build(BuildContext context) {
    final icon = switch (op) {
      _Op.minus => Icons.remove_rounded,
      _Op.plus => Icons.add_rounded,
      _Op.equals => Icons.drag_handle_rounded,
    };
    return SizedBox(
      width: SellInPriceWaterfallCard._opWidth,
      child: Center(child: Icon(icon, size: 18, color: Theme.of(context).colorScheme.onSurfaceVariant)),
    );
  }
}

class _StepChip extends StatelessWidget {
  const _StepChip(this.s, {required this.loading});

  final _Step s;
  final bool loading;

  static const double _padH = TashilSpacing.xs + M3Spacing.s2;

  static TextStyle? _labelStyle(ThemeData t) => t.textTheme.labelSmall
      ?.copyWith(fontWeight: FontWeight.w700, color: t.colorScheme.onSurfaceVariant);

  static TextStyle? _badgeStyle(ThemeData t, Color accent) =>
      t.textTheme.labelSmall?.copyWith(fontWeight: FontWeight.w700, color: accent);

  static TextStyle? _subStyle(ThemeData t) =>
      t.textTheme.labelSmall?.copyWith(color: t.colorScheme.onSurfaceVariant);

  /// Width the chip needs so its label + badge and sub-line fit on one line (the amount scales down).
  static double minWidth(BuildContext context, _Step s) {
    final theme = Theme.of(context);
    double w(String text, TextStyle? style) => (TextPainter(
          text: TextSpan(text: text, style: style),
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
          maxLines: 1,
        )..layout())
            .width;
    var head = w(s.label, _labelStyle(theme));
    if (s.badge != null) head += TashilSpacing.xs + w(s.badge!, _badgeStyle(theme, s.accent)) + 2 * TashilSpacing.xs;
    // Padding, 1dp borders and a little slack for sub-pixel layout.
    return math.max(head, w(s.sub, _subStyle(theme))) + 2 * _padH + 2 + TashilSpacing.xs;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final chip = Container(
      key: ValueKey('sellin_waterfall_${s.key}'),
      padding: const EdgeInsets.symmetric(horizontal: _padH, vertical: TashilSpacing.xs + M3Spacing.s2),
      decoration: BoxDecoration(
        color: s.emphasis ? s.accent.withValues(alpha: 0.08) : cs.surface,
        borderRadius: M3Shape.radiusMd,
        border: Border.all(color: s.accent.withValues(alpha: s.emphasis ? 0.6 : 0.3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(children: [
            Flexible(
              child: Text(s.label, maxLines: 1, overflow: TextOverflow.ellipsis, style: _labelStyle(theme)),
            ),
            if (s.badge != null) ...[
              const SizedBox(width: TashilSpacing.xs),
              Container(
                key: ValueKey('sellin_waterfall_${s.key}_badge'),
                padding: const EdgeInsets.symmetric(horizontal: TashilSpacing.xs),
                decoration: BoxDecoration(color: s.accent.withValues(alpha: 0.12), borderRadius: M3Shape.radiusXs),
                child: Text(s.badge!, maxLines: 1, style: _badgeStyle(theme, s.accent)),
              ),
            ],
          ]),
          if (loading) ...[
            const SizedBox(height: TashilSpacing.xs),
            const TashilSkeleton(key: ValueKey('sell_in_waterfall_skeleton'), width: 72.0, height: 16.0),
            const SizedBox(height: TashilSpacing.xs),
          ] else
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: AlignmentDirectional.centerStart,
              child: Text(
                CurrencyFormatter.formatCompactEGP(s.value),
                key: ValueKey('sellin_waterfall_${s.key}_value'),
                maxLines: 1,
                style: (s.emphasis
                        ? theme.textTheme.titleMedium
                        : theme.textTheme.titleSmall)
                    ?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: s.accent),
              ),
            ),
          Text(s.sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: _subStyle(theme)),
        ],
      ),
    );
    return s.tooltip == null ? chip : Tooltip(message: s.tooltip!, child: chip);
  }
}
