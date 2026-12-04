import 'package:flutter/material.dart';

import '../../../../core/design/components/tashil_banner.dart';
import '../../../../core/design/components/tashil_button_group.dart';
import '../../../../core/design/components/tashil_card.dart';
import '../../../../core/design/components/tashil_data_table.dart';
import '../../../../core/design/components/tashil_dialogs.dart';
import '../../../../core/design/components/tashil_line_chart.dart';
import '../../../../core/design/components/tashil_search_field.dart';
import '../../../../core/design/components/tashil_states.dart';
import '../../../../core/design/components/tashil_status_tag.dart';
import '../../../../core/design/tokens.dart';
import '../../../../core/design/typography.dart';
import '../../../../core/testing/test_semantics.dart';
import '../../../../core/utils/excel_export_service.dart';
import '../../../../core/widgets/m3_table_text.dart';
import '../../data/unit_index_repository.dart';
import '../../domain/compare_panel_logic.dart';
import '../../domain/unit_index_models.dart';
import '../screens/competitor_comparison_screen.dart';

/// Brand groups shown before «عرض الكل».
const int compareTopBrands = 5;

/// Fixed widths of the competitor table columns, so it fits a 1030dp page.
const double _wName = 170;
const double _wSize = 80;
const double _wUnits = 60;
const double _wPrice = 96;
const double _wGap = 96;
const double _wMom = 70;
const double _wStatus = 104;
const double _wActions = 164;

/// The inline SKU detail panel under a row of the comparison table: head-to-head against
/// the leading and the cheapest brand, coverage, the summary, the price chart, every
/// competitor grouped by brand (with the owner's pin / exclude actions), the size-band
/// price ladder, the monthly trend and the branches.
class CompareSkuPanel extends StatefulWidget {
  const CompareSkuPanel({
    super.key,
    required this.repository,
    required this.query,
    required this.scope,
    required this.rules,
    required this.initial,
    required this.canEdit,
    required this.onClose,
    this.offersCount = 0,
    this.outliersCount = 0,
  });

  final UnitIndexRepository repository;
  final UnitIndexQuery query;
  final UnitIndexScope scope;
  final UnitIndexRules rules;
  final UnitIndexSku initial;
  final bool canEdit;
  final VoidCallback onClose;
  final int offersCount;
  final int outliersCount;

  @override
  State<CompareSkuPanel> createState() => _CompareSkuPanelState();
}

class _CompareSkuPanelState extends State<CompareSkuPanel> {
  UnitIndexDetail? _detail;
  bool _loading = true;
  String? _error;
  String? _actionError;
  String? _busyBarcode;
  final TextEditingController _search = TextEditingController();
  bool _showAllBrands = false;
  final Set<String> _openBrands = {};
  List<String> _chartLines = [];
  bool _defaultsApplied = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant CompareSkuPanel old) {
    super.didUpdateWidget(old);
    final a = old.scope, b = widget.scope;
    if (a.chain != b.chain ||
        a.store != b.store ||
        a.year != b.year ||
        a.month != b.month ||
        old.query.branchOnly != widget.query.branchOnly) {
      _defaultsApplied = false;
      _load(forceRefresh: true);
    } else if (!identical(old.initial, widget.initial)) {
      // The page reloaded its report (a silent refresh): re-read the detail behind the
      // open panel, keeping what the user chose to draw and which brands are open.
      _load(forceRefresh: true);
    }
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  /// The panel pins the page's resolved period so a default page and its panel always
  /// read the same month.
  UnitIndexQuery get _query {
    final q = widget.query;
    final s = widget.scope;
    return UnitIndexQuery(
      chain: s.chain,
      store: q.store,
      year: s.year,
      month: s.month,
      category: q.category,
      search: q.search,
      branchOnly: q.branchOnly,
    );
  }

  Future<void> _load({bool forceRefresh = false}) async {
    setState(() {
      _loading = _detail == null;
      _error = null;
    });
    final r = await widget.repository.loadSku(_query, widget.initial.barcode, forceRefresh: forceRefresh);
    if (!mounted) return;
    r.when(
      success: (d) => setState(() {
        _detail = d;
        _loading = false;
        if (!_defaultsApplied) {
          _defaultsApplied = true;
          final groups = compareGroupByBrand(d.candidates, d.competitors);
          _chartLines = compareDefaultChartLines(groups, d.competitors, d.sku.qty);
          _openBrands
            ..clear()
            ..addAll(groups.where((g) => g.leader).map((g) => g.brand));
        }
      }),
      failure: (e) => setState(() {
        _loading = false;
        _error = e.toString();
      }),
    );
  }

  Future<void> _choose(UnitIndexPeer p, String? kind) async {
    final c = _detail?.competitors[p.barcode];
    if (!await _confirm(p, kind, c) || !mounted) return;
    setState(() {
      _busyBarcode = p.barcode;
      _actionError = null;
    });
    final r = await widget.repository.setCompetitorChoice(
      chain: widget.scope.chain,
      ownBarcode: widget.initial.barcode,
      competitorBarcode: p.barcode,
      kind: kind,
      competitorName: c?.name ?? '',
      competitorBrand: c?.brand ?? '',
    );
    if (!mounted) return;
    await r.when(
      success: (_) => _load(forceRefresh: true),
      failure: (e) async => setState(() => _actionError = e.toString()),
    );
    if (mounted) setState(() => _busyBarcode = null);
  }

  /// Pin / exclude (and undoing them) change the reference price for everyone who
  /// uses the page, so each one is confirmed before anything is written.
  Future<bool> _confirm(UnitIndexPeer p, String? kind, UnitIndexCompetitor? c) async {
    final name = (c?.name ?? '').isEmpty ? p.barcode : c!.name;
    final scope = widget.scope.chainLabel.isEmpty ? widget.scope.chain : widget.scope.chainLabel;
    final undo = kind == null;
    final (title, what, label, danger) = switch (kind) {
      'pin' => ('تثبيت المنافس', 'هيدخل المقارنة حتى لو حجمه خارج النطاق', 'ثبّت', false),
      'exclude' => ('استبعاد المنافس', 'هيتشال من المقارنة', 'استبعد', true),
      _ => p.pinned
          ? ('إلغاء التثبيت', 'هيرجع للقاعدة العادية (يدخل المقارنة حسب حجمه)', 'إلغاء التثبيت', false)
          : ('إلغاء الاستبعاد', 'هيرجع للقاعدة العادية (يدخل المقارنة حسب حجمه)', 'إلغاء الاستبعاد', false),
    };
    final ok = await showTashilDialog<bool>(
      context: context,
      builder: (ctx) => TashilConfirmDialog(
        title: title,
        message: '$name $what في $scope لكل أصناف أدكو. '
            '${undo ? 'التغيير' : 'الاختيار'} بيتسجّل ويظهر لكل اللي بيستخدموا الصفحة دي، مش ليك لوحدك.',
        confirmLabel: label,
        danger: danger,
        confirmKey: const ValueKey('compare_peer_confirm'),
      ),
    );
    return ok == true;
  }

  void _toggleLine(String barcode) {
    setState(() {
      if (_chartLines.contains(barcode)) {
        _chartLines = [..._chartLines]..remove(barcode);
      } else if (_chartLines.length < compareMaxChartLines) {
        _chartLines = [..._chartLines, barcode];
      }
    });
  }

  String get _monthKey {
    final s = widget.scope;
    return s.month > 0 ? '${s.year}-${s.month.toString().padLeft(2, '0')}' : '';
  }

  void _export(UnitIndexDetail d) {
    final months = [for (final t in d.trend) t.month];
    String n(double? v) => v == null ? '' : v.toStringAsFixed(2);
    final s = d.sku;
    final rows = <List<Object>>[
      [
        'أدكو',
        s.name,
        s.barcode,
        s.size,
        compareQtyText(s.units),
        n(s.unitPrice),
        n(s.packPrice),
        '',
        'صنف أدكو',
        for (final t in d.trend) n(t.unitPrice),
      ],
      [
        'متوسط المنافسين',
        '',
        '',
        '',
        '',
        n(s.refWavg),
        '',
        '',
        'مرجّح بالكمية',
        for (final t in d.trend) n(t.refWavg),
      ],
      for (final g in compareGroupByBrand(d.candidates, d.competitors))
        for (final p in g.peers)
          [
            g.brand,
            d.competitors[p.barcode]?.name ?? '',
            p.barcode,
            d.competitors[p.barcode]?.size ?? '',
            compareQtyText(p.units),
            n(p.unitPrice),
            n(p.packPrice),
            comparePositionLabel(compareGapPosition(s.unitPrice, p.unitPrice, widget.rules.equalBand)),
            _statusText(p),
            for (final m in months) n(d.competitorTrend[p.barcode]?.where((x) => x.month == m).firstOrNull?.unitPrice),
          ],
    ];
    final csv = ExcelExportService.generateCsv(
      headers: [
        'الماركة',
        'الصنف',
        'الباركود',
        'الحجم',
        'المباع',
        'سعر الوحدة',
        'سعر العبوة',
        'موقع أدكو مقابله',
        'الحالة',
        for (final m in months) 'سعر الوحدة ${compareMonthKeyLabel(m)}',
      ],
      rows: rows,
    );
    ExcelExportService.downloadCsv('compare_sku_${TestIds.fileToken(s.barcode)}_${widget.scope.year}.csv', csv);
  }

  String _statusText(UnitIndexPeer p) {
    if (p.excluded) return 'مستبعد';
    if (p.pinned) return 'مثبّت';
    if (p.outlier) return 'سعر شاذ';
    if (p.outOfBand) return 'الحجم خارج النطاق';
    return 'في المقارنة';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final id = widget.initial.barcode;
    return Semantics(
      identifier: TestIds.comparePanel(id),
      container: true,
      child: TashilCard(
        key: ValueKey('compare_panel_$id'),
        padding: TashilInsets.allLg,
        child: _body(context, theme),
      ),
    );
  }

  Widget _body(BuildContext context, ThemeData theme) {
    if (_loading) {
      return const Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TashilSkeleton(height: TashilSpacing.xxl),
          TashilGap.md,
          TashilSkeleton(),
          TashilGap.md,
          TashilSkeleton(),
        ],
      );
    }
    final d = _detail;
    if (_error != null || d == null) {
      return TashilErrorState(
        key: const ValueKey('compare_sku_error'),
        title: 'تعذّر تحميل تفاصيل الصنف',
        message: _error,
        onRetry: () => _load(forceRefresh: true),
      );
    }
    final s = d.sku;
    final groups = compareGroupByBrand(d.candidates, d.competitors);
    final leader = groups.where((g) => g.leader).firstOrNull;
    final cheapest = groups.where((g) => g.cheapest).firstOrNull;
    return Column(
      key: ValueKey('compare_sku_panel_${s.barcode}'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _header(theme, d),
        TashilGap.lg,
        _headToHead(theme, s, leader, cheapest),
        TashilGap.lg,
        _coverage(d, groups),
        TashilGap.lg,
        _summary(theme, d, groups, leader),
        TashilGap.xl,
        _chart(theme, d),
        TashilGap.xl,
        _competitors(context, theme, d),
        TashilGap.xl,
        _ladder(d),
        TashilGap.xl,
        _trendAndBranches(d),
      ],
    );
  }

  Widget _header(ThemeData theme, UnitIndexDetail d) {
    final s = d.sku;
    final actions = TashilButtonGroup(items: [
      TashilButtonItem(
        key: const ValueKey('compare_panel_export'),
        semanticsIdentifier: TestIds.comparePanelExport,
        label: 'تصدير',
        tooltip: 'تصدير بصيغة CSV',
        icon: Icons.download_rounded,
        kind: TashilButtonKind.outlined,
        onPressed: () => _export(d),
      ),
      TashilButtonItem(
        key: const ValueKey('compare_panel_close'),
        semanticsIdentifier: TestIds.comparePanelClose,
        label: 'إغلاق',
        icon: Icons.close_rounded,
        kind: TashilButtonKind.text,
        onPressed: widget.onClose,
      ),
    ]);
    final tags = Wrap(
      spacing: TashilSpacing.sm,
      runSpacing: TashilSpacing.xs,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (s.matched)
          TashilStatusTag(label: comparePositionLabel(s.position), tone: comparePositionTone(s.position))
        else
          TashilStatusTag(label: compareStatusLabel(s.status), tone: TashilStatusTone.warning),
        if (s.kind == 'multipack') TashilStatusTag(label: compareKindLabel(s.kind)),
        TashilStatusTag(label: widget.rules.vatLabel),
      ],
    );
    return LayoutBuilder(
      builder: (context, box) {
        final title = Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(s.name.isEmpty ? s.barcode : s.name, style: theme.textTheme.titleMedium),
            TashilGap.sm,
            tags,
          ],
        );
        return box.maxWidth < 700
            ? Column(crossAxisAlignment: CrossAxisAlignment.start, children: [title, TashilGap.md, actions])
            : Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [Expanded(child: title), TashilGap.hLg, actions],
              );
      },
    );
  }

  Widget _gapChip(double? own, double? ref) {
    final p = compareGapPosition(own, ref, widget.rules.equalBand);
    final pct = compareGapPct(own, ref);
    if (p == ComparePosition.none || pct == null) return const Text(compareNoValue);
    final label = p == ComparePosition.equal ? 'مساوي' : '${comparePositionLabel(p)} ${comparePctText(pct.abs())}';
    return TashilStatusTag(label: label, tone: comparePositionTone(p));
  }

  Widget _headToHead(ThemeData theme, UnitIndexSku s, CompareBrandGroup? leader, CompareBrandGroup? cheapest) {
    Widget tile(String key, String title, CompareBrandGroup? g) {
      final muted = theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant);
      return TashilCard.filled(
        key: ValueKey(key),
        padding: TashilInsets.allMd,
        child: g == null || g.weightedPrice == null
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: theme.textTheme.labelLarge),
                  TashilGap.xs,
                  Text('مفيش ماركة للمقارنة', style: muted)
                ],
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: TashilSpacing.sm,
                    runSpacing: TashilSpacing.xs,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(title, style: theme.textTheme.labelLarge),
                      _gapChip(s.unitPrice, g.weightedPrice),
                    ],
                  ),
                  TashilGap.xs,
                  Text(
                    'أدكو ${compareUnitPriceText(s.unitPrice, s.unit)}  ·  ${g.brand} ${compareUnitPriceText(g.weightedPrice, s.unit)}',
                    style: TashilType.tabular(TashilType.emphasized(theme.textTheme, TashilTextRole.bodyMedium)),
                  ),
                  TashilGap.xs,
                  Text(
                    compareGapPct(s.unitPrice, g.weightedPrice) == null
                        ? compareNoValue
                        : 'الفرق ${compareDeltaText(compareGapPct(s.unitPrice, g.weightedPrice)!)}% عن ${g.brand}',
                    style: TashilType.tabular(muted ?? const TextStyle()),
                  ),
                ],
              ),
      );
    }

    return Semantics(
      identifier: TestIds.comparePanelHeadToHead,
      container: true,
      child: LayoutBuilder(
        builder: (context, box) {
          final a = tile(
              'compare_h2h_leader', 'أدكو مقابل المنافس الأول${leader == null ? '' : ' (${leader.brand})'}', leader);
          final b = tile(
              'compare_h2h_cheapest', 'أدكو مقابل الأرخص${cheapest == null ? '' : ' (${cheapest.brand})'}', cheapest);
          if (box.maxWidth < 700) {
            return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [a, TashilGap.md, b]);
          }
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [Expanded(child: a), TashilGap.hMd, Expanded(child: b)],
          );
        },
      ),
    );
  }

  Widget _coverage(UnitIndexDetail d, List<CompareBrandGroup> groups) {
    final s = d.sku;
    final counted = d.candidates.where((p) => p.counted).toList();
    final brands = {
      for (final p in counted.isEmpty ? d.candidates : counted) (d.competitors[p.barcode]?.brand ?? '').trim(),
    }.where((b) => b.isNotEmpty).length;
    return Semantics(
      identifier: TestIds.comparePanelCoverage,
      container: true,
      child: Wrap(
        key: const ValueKey('compare_coverage_strip'),
        spacing: TashilSpacing.sm,
        runSpacing: TashilSpacing.sm,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          TashilStatusTag(label: '${s.nPeers} منتج منافس', tone: TashilStatusTone.info),
          TashilStatusTag(label: '$brands ماركة'),
          TashilStatusTag(label: '${widget.offersCount} عرض في التصنيف'),
          TashilStatusTag(
            label: '${widget.outliersCount} سعر شاذ مستبعد',
            tone: widget.outliersCount > 0 ? TashilStatusTone.warning : TashilStatusTone.neutral,
          ),
          if (s.chainFallback) const TashilStatusTag(label: 'سعر السلسلة', tone: TashilStatusTone.info),
          if (s.lowCoverage && !s.chainFallback && s.unitPrice != null)
            const TashilStatusTag(label: 'تغطية قليلة', tone: TashilStatusTone.warning),
        ],
      ),
    );
  }

  Widget _tile(ThemeData theme, String label, String value, {String? key}) => SizedBox(
        key: key == null ? null : ValueKey(key),
        child: TashilCard.filled(
          padding: TashilInsets.allMd,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(label, style: theme.textTheme.labelMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
              TashilGap.xs,
              Text(value,
                  style: TashilType.tabular(TashilType.emphasized(theme.textTheme, TashilTextRole.bodyMedium)),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis),
            ],
          ),
        ),
      );

  Widget _summary(ThemeData theme, UnitIndexDetail d, List<CompareBrandGroup> groups, CompareBrandGroup? leader) {
    final s = d.sku;
    final counted = d.candidates.where((p) => p.counted).toList();
    final brands = {
      for (final p in counted.isEmpty ? d.candidates : counted) (d.competitors[p.barcode]?.brand ?? '').trim(),
    }.where((b) => b.isNotEmpty).length;
    final source = s.refSource == 'chain' ? 'سعر السلسلة' : 'سعر الفرع';
    final tiles = <Widget>[
      _tile(theme, 'الفترة', widget.scope.periodLabel),
      _tile(theme, 'الحجم', s.size.isEmpty ? compareNoValue : s.size),
      _tile(theme, 'سعر العبوة', comparePriceText(s.packPrice)),
      _tile(theme, 'سعر أدكو للوحدة', compareUnitPriceText(s.unitPrice, s.unit)),
      _tile(theme, 'متوسط المنافسين (مرجّح)', compareUnitPriceText(s.refWavg, s.unit)),
      _tile(theme, 'وسيط المنافسين', compareUnitPriceText(s.refMedian, s.unit)),
      if (s.refLeader != null)
        _tile(theme, leader == null ? 'المنافس الأول' : 'المنافس الأول (${leader.brand})',
            compareUnitPriceText(s.refLeader, s.unit)),
      _tile(theme, 'المؤشر', compareIndexText(s.index)),
      _tile(theme, 'المؤشر مقابل الوسيط', compareIndexText(s.indexMedian)),
      _tile(theme, 'المنافسين في المقارنة', '${s.nPeers} منتج من $brands ماركة · $source'),
    ];
    return LayoutBuilder(
      builder: (context, box) {
        final perRow = box.maxWidth >= 900 ? 5 : (box.maxWidth >= 600 ? 3 : 2);
        final w = (box.maxWidth - (perRow - 1) * TashilSpacing.md) / perRow;
        return Wrap(
          key: const ValueKey('compare_summary_tiles'),
          spacing: TashilSpacing.md,
          runSpacing: TashilSpacing.md,
          children: [for (final t in tiles) SizedBox(width: w, child: t)],
        );
      },
    );
  }

  Widget _chart(ThemeData theme, UnitIndexDetail d) {
    final s = d.sku;
    final months = [for (final t in d.trend) t.month];
    final categories = [for (final m in months) compareMonthName(int.tryParse(m.substring(5)) ?? 0)];
    String pack(double? unitPrice, double qty) =>
        unitPrice == null || qty <= 0 ? compareNoValue : comparePriceText(unitPrice * qty);
    final ownByMonth = {for (final t in d.trend) t.month: t};
    final series = <TashilChartSeries>[
      TashilChartSeries(
        id: 'own',
        label: 'أدكو',
        tone: TashilChartTone.emphasis,
        emphasized: true,
        points: [
          for (final t in d.trend)
            t.unitPrice == null || t.units <= 0
                ? TashilChartPoint.gap
                : TashilChartPoint(t.unitPrice, details: [
                    'سعر العبوة ${pack(t.unitPrice, s.qty)}',
                    'الكمية المباعة ${compareQtyText(t.units)}',
                    'المؤشر ${compareIndexText(t.index)}',
                  ]),
        ],
      ),
      TashilChartSeries(
        id: 'avg',
        label: 'متوسط المنافسين',
        tone: TashilChartTone.reference,
        dashed: true,
        points: [
          for (final t in d.trend)
            t.refWavg == null
                ? TashilChartPoint.gap
                : TashilChartPoint(t.refWavg,
                    details: ['${t.nPeers} منتج منافس', 'المؤشر ${compareIndexText(t.index)}']),
        ],
      ),
      for (var i = 0; i < _chartLines.length; i++)
        _competitorSeries(d, _chartLines[i], months, ownByMonth, TashilChartTone.values[2 + i]),
    ];
    return TashilChartCard(
      key: const ValueKey('compare_chart_card'),
      title: 'سعر الكيلو / اللتر شهر بشهر',
      subtitle: 'خط أدكو، ومتوسط المنافسين، والمنافسين اللي علّمت عليهم «رسم» في الجدول (لحد $compareMaxChartLines). '
          'الشهر اللي مفيهوش بيع بيظهر فجوة مش صفر.',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TashilLineChart(
            key: const ValueKey('compare_price_chart'),
            categories: categories,
            series: series,
            semanticsLabel: 'رسم سعر الكيلو أو اللتر شهر بشهر لـ ${s.name}',
            axisCaption: 'ج.م لكل ${compareUnitLabel(s.unit)}',
            valueLabel: (v) => v.toStringAsFixed(2),
            emptyMessage: 'مفيش مبيعات شهرية للرسم',
          ),
          TashilGap.lg,
          _volumeStrip(d, categories),
        ],
      ),
    );
  }

  TashilChartSeries _competitorSeries(
    UnitIndexDetail d,
    String barcode,
    List<String> months,
    Map<String, UnitIndexTrendPoint> ownByMonth,
    TashilChartTone tone,
  ) {
    final info = d.competitors[barcode];
    final byMonth = {for (final m in d.competitorTrend[barcode] ?? const <UnitIndexCompetitorMonth>[]) m.month: m};
    final name = (info?.name ?? '').isEmpty ? barcode : info!.name;
    final label = (info?.brand ?? '').isEmpty ? name : '${info!.brand} · $name';
    return TashilChartSeries(
      id: 'peer_$barcode',
      label: label,
      tone: tone,
      points: [
        for (final m in months)
          if (byMonth[m] == null)
            TashilChartPoint.gap
          else
            TashilChartPoint(byMonth[m]!.unitPrice, details: [
              if ((info?.qty ?? 0) > 0) 'سعر العبوة ${comparePriceText(byMonth[m]!.unitPrice * info!.qty)}',
              'الكمية المباعة ${compareQtyText(byMonth[m]!.units)}',
              if (ownByMonth[m]?.unitPrice != null)
                'المؤشر ${compareIndexText(ownByMonth[m]!.unitPrice! / byMonth[m]!.unitPrice * 100)}',
            ]),
      ],
    );
  }

  Widget _volumeStrip(UnitIndexDetail d, List<String> categories) {
    final s = d.sku;
    if (d.trend.isEmpty) return const SizedBox.shrink();
    return TashilDataTable(
      key: const ValueKey('compare_volume_table'),
      density: TashilTableDensity.compact,
      columnSpacing: TashilSpacing.md,
      horizontalMargin: TashilSpacing.md,
      semanticsLabel: 'كمية أدكو المباعة شهر بشهر',
      columns: [
        TashilTableCells.column('مبيعات أدكو'),
        for (final c in categories) TashilTableCells.column(c),
      ],
      rows: [
        DataRow(cells: [
          TashilTableCells.text('عبوات'),
          for (final t in d.trend) TashilTableCells.number(t.units > 0 ? compareQtyText(t.units) : compareNoValue),
        ]),
        DataRow(cells: [
          TashilTableCells.text(compareUnitLabel(s.unit)),
          for (final t in d.trend)
            TashilTableCells.number(t.units > 0 && s.qty > 0 ? compareQtyText(t.units * s.qty) : compareNoValue),
        ]),
      ],
    );
  }

  DataCell _cell(double w, Widget child, {VoidCallback? onTap}) =>
      DataCell(SizedBox(width: w, child: Center(child: child)), onTap: onTap);

  Widget _num(BuildContext context, String v) => Text(v,
      maxLines: 1,
      softWrap: false,
      textAlign: TextAlign.center,
      style: TashilType.tabular(DefaultTextStyle.of(context).style));

  Widget _competitors(BuildContext context, ThemeData theme, UnitIndexDetail d) {
    final s = d.sku;
    final groups = compareGroupByBrand(d.candidates, d.competitors, search: _search.text);
    final searching = _search.text.trim().isNotEmpty;
    final visible = searching || _showAllBrands ? groups : groups.take(compareTopBrands).toList();
    final hidden = groups.length - visible.length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('المنافسين (${d.candidates.length} منتج)', style: theme.textTheme.titleSmall),
        TashilGap.xs,
        Text(
          'دي كل منتجات المنافسين المباعة في نفس التصنيف والفترة، مقسّمة بالماركة: المنافس الأول ثم الأرخص ثم الأكبر مبيعًا. '
          'اللي حجمه من ${compareQtyText(widget.rules.bandMin)}× لـ ${compareQtyText(widget.rules.bandMax)}× حجم أدكو بيدخل المقارنة. '
          '«ثبّت» بيدخّل المنافس حتى لو حجمه خارج النطاق، و«استبعد» بيطلّعه من المقارنة في السلسلة دي. '
          'أي تغيير بيتسجّل ويسري على كل اللي بيستخدموا الصفحة.',
          key: const ValueKey('compare_peer_help'),
          style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
        ),
        TashilGap.md,
        if (_actionError != null) ...[
          TashilBanner(
            key: const ValueKey('compare_sku_action_error'),
            tone: TashilStatusTone.error,
            message: _actionError!,
            onDismiss: () => setState(() => _actionError = null),
          ),
          TashilGap.md,
        ],
        if (d.candidates.isEmpty)
          const TashilEmptyState(
            icon: Icons.search_off_rounded,
            title: 'مفيش منافسين',
            message: 'مفيش منافس متباع في نفس التصنيف والفترة',
          )
        else ...[
          TashilSearchField(
            key: const ValueKey('compare_peer_search'),
            controller: _search,
            hintText: 'ابحث باسم المنافس أو الماركة',
            onChanged: (_) => setState(() {}),
            onCleared: () => setState(() {}),
          ),
          TashilGap.md,
          if (groups.isEmpty)
            const TashilEmptyState(
              key: ValueKey('compare_peer_search_empty'),
              icon: Icons.search_off_rounded,
              title: 'مفيش نتيجة',
              message: 'جرّب اسم تاني أو ماركة تانية',
            )
          else
            TashilDataTable(
              key: const ValueKey('compare_peer_table'),
              density: TashilTableDensity.compact,
              columnSpacing: TashilSpacing.sm,
              horizontalMargin: TashilSpacing.md,
              rowMaxHeight: 168,
              semanticsLabel: 'جدول المنافسين بالماركة',
              columns: [
                TashilTableCells.column('الاسم'),
                TashilTableCells.column('الحجم'),
                TashilTableCells.column('المباع', tooltip: 'الكمية المباعة'),
                TashilTableCells.column('سعر الوحدة', tooltip: 'ج.م لكل كجم أو لتر'),
                TashilTableCells.column('أدكو مقابله',
                    tooltip: 'موقع أدكو مقارنةً بالمنافس ده، بنفس نطاق ±${compareQtyText(widget.rules.equalBand)}%'),
                TashilTableCells.column('شهريًا', tooltip: 'تغيير سعر المنافس عن الشهر اللي قبله'),
                TashilTableCells.column('الحالة'),
                if (widget.canEdit) TashilTableCells.column('إجراء'),
              ],
              rows: [
                for (final g in visible) ...[
                  _brandRow(context, theme, g, s, searching),
                  if (searching || _openBrands.contains(g.brand))
                    for (final p in g.peers) _peerRow(context, theme, d, p),
                ],
              ],
            ),
          if (hidden > 0) ...[
            TashilGap.md,
            TashilButtonGroup(items: [
              TashilButtonItem(
                key: const ValueKey('compare_brands_show_all'),
                label: 'عرض الكل ($hidden ماركة تانية)',
                icon: Icons.expand_more_rounded,
                kind: TashilButtonKind.tonal,
                onPressed: () => setState(() => _showAllBrands = true),
              ),
            ]),
          ] else if (_showAllBrands && !searching && groups.length > compareTopBrands) ...[
            TashilGap.md,
            TashilButtonGroup(items: [
              TashilButtonItem(
                key: const ValueKey('compare_brands_show_less'),
                label: 'عرض أكبر $compareTopBrands بس',
                icon: Icons.expand_less_rounded,
                kind: TashilButtonKind.text,
                onPressed: () => setState(() => _showAllBrands = false),
              ),
            ]),
          ],
        ],
      ],
    );
  }

  DataRow _brandRow(BuildContext context, ThemeData theme, CompareBrandGroup g, UnitIndexSku s, bool searching) {
    final open = searching || _openBrands.contains(g.brand);
    void toggle() => setState(() {
          if (!_openBrands.remove(g.brand)) _openBrands.add(g.brand);
        });
    final tags = <Widget>[
      if (g.leader) const TashilStatusTag(label: 'المنافس الأول', tone: TashilStatusTone.info),
      if (g.cheapest) const TashilStatusTag(label: 'الأرخص', tone: TashilStatusTone.success),
    ];
    return DataRow(
      color: WidgetStatePropertyAll(theme.colorScheme.surfaceContainerHighest),
      cells: [
        _cell(
          _wName,
          Semantics(
            identifier: TestIds.compareBrand(g.brand),
            button: true,
            child: KeyedSubtree(
              key: ValueKey('compare_brand_${g.brand}'),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(open ? Icons.expand_more_rounded : Icons.chevron_left_rounded, size: 20),
                      TashilGap.hXs,
                      Flexible(
                        child: Text(g.brand,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TashilType.emphasized(theme.textTheme, TashilTextRole.bodyMedium)),
                      ),
                    ],
                  ),
                  if (tags.isNotEmpty) ...[
                    const SizedBox(height: TashilSpacing.xs),
                    Wrap(
                        spacing: TashilSpacing.xs,
                        runSpacing: TashilSpacing.xs,
                        alignment: WrapAlignment.center,
                        children: tags),
                  ],
                ],
              ),
            ),
          ),
          onTap: toggle,
        ),
        _cell(
          _wSize,
          Column(mainAxisSize: MainAxisSize.min, children: [
            Text('${g.skuCount} منتج', maxLines: 1, softWrap: false),
            if (g.cheapestPack != null)
              Text('أرخص عبوة ${comparePriceText(g.cheapestPack!)}',
                  maxLines: 2,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
          ]),
        ),
        _cell(_wUnits, _num(context, compareQtyText(g.units))),
        _cell(_wPrice, _num(context, compareUnitPriceText(g.weightedPrice, s.unit))),
        _cell(_wGap, _gapChip(s.unitPrice, g.weightedPrice)),
        _cell(_wMom, const Text(compareNoValue)),
        _cell(_wStatus,
            Text('${g.countedCount} في المقارنة', maxLines: 1, softWrap: false, style: theme.textTheme.labelMedium)),
        if (widget.canEdit) _cell(_wActions, const SizedBox.shrink()),
      ],
    );
  }

  DataRow _peerRow(BuildContext context, ThemeData theme, UnitIndexDetail d, UnitIndexPeer p) {
    final s = d.sku;
    final info = d.competitors[p.barcode];
    final name = (info?.name ?? '').isEmpty ? p.barcode : info!.name;
    final promos = compareInferPromos(info?.name ?? '');
    final mom = compareMonthOverMonth(d.competitorTrend[p.barcode], _monthKey);
    final busy = _busyBarcode == p.barcode;
    final inChart = _chartLines.contains(p.barcode);
    final chartFull = !inChart && _chartLines.length >= compareMaxChartLines;
    final tags = <Widget>[
      if (p.leader) const TashilStatusTag(label: 'المنافس الأول', tone: TashilStatusTone.info),
      for (final w in promos) TashilStatusTag(label: w, dense: true),
    ];
    final status = <Widget>[
      if (p.counted) const TashilStatusTag(label: 'في المقارنة', tone: TashilStatusTone.success),
      if (p.pinned) const TashilStatusTag(label: 'مثبّت', tone: TashilStatusTone.info),
      if (p.excluded) const TashilStatusTag(label: 'مستبعد', tone: TashilStatusTone.error),
      if (p.outOfBand && !p.pinned) const TashilStatusTag(label: 'الحجم خارج النطاق'),
      if (p.outlier && !p.excluded) const TashilStatusTag(label: 'سعر شاذ', tone: TashilStatusTone.warning),
    ];
    return DataRow(
      cells: [
        _cell(
          _wName,
          KeyedSubtree(
            key: ValueKey('compare_peer_${p.barcode}'),
            child: Padding(
              padding: const EdgeInsetsDirectional.only(start: TashilSpacing.lg),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                M3TableText(name, maxLines: 2),
                if (tags.isNotEmpty) ...[
                  const SizedBox(height: TashilSpacing.xs),
                  Wrap(
                      spacing: TashilSpacing.xs,
                      runSpacing: TashilSpacing.xs,
                      alignment: WrapAlignment.center,
                      children: tags),
                ],
                if (promos.isNotEmpty)
                  Text('مستنتج من الاسم',
                      key: ValueKey('compare_peer_promo_${p.barcode}'),
                      style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
              ]),
            ),
          ),
        ),
        _cell(_wSize, M3TableText((info?.size ?? '').isEmpty ? compareNoValue : info!.size, maxLines: 2)),
        _cell(_wUnits, _num(context, compareQtyText(p.units))),
        _cell(
          _wPrice,
          Column(mainAxisSize: MainAxisSize.min, children: [
            _num(context, compareUnitPriceText(p.unitPrice, s.unit)),
            Text('عبوة ${comparePriceText(p.packPrice)}',
                maxLines: 1,
                softWrap: false,
                style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
          ]),
        ),
        _cell(_wGap, _gapChip(s.unitPrice, p.unitPrice)),
        _cell(_wMom, _num(context, mom == null ? compareNoValue : '${compareDeltaText(mom)}%')),
        _cell(
          _wStatus,
          Wrap(
              spacing: TashilSpacing.xs,
              runSpacing: TashilSpacing.xs,
              alignment: WrapAlignment.center,
              children: status),
        ),
        if (widget.canEdit)
          _cell(
            _wActions,
            TashilButtonGroup(items: [
              TashilButtonItem(
                key: ValueKey('compare_peer_chart_${p.barcode}'),
                semanticsIdentifier: TestIds.comparePeerAction('chart', p.barcode),
                label: 'رسم',
                tooltip: chartFull
                    ? 'الحد الأقصى $compareMaxChartLines منافسين في الرسم'
                    : 'إضافة أو إزالة المنافس من رسم الأسعار',
                kind: TashilButtonKind.text,
                selected: inChart,
                onPressed: chartFull ? null : () => _toggleLine(p.barcode),
              ),
              if (p.pinned)
                TashilButtonItem(
                  key: ValueKey('compare_peer_unpin_${p.barcode}'),
                  semanticsIdentifier: TestIds.comparePeerAction('unpin', p.barcode),
                  label: 'إلغاء التثبيت',
                  kind: TashilButtonKind.text,
                  isLoading: busy,
                  onPressed: busy ? null : () => _choose(p, null),
                )
              else if (!p.excluded)
                TashilButtonItem(
                  key: ValueKey('compare_peer_pin_${p.barcode}'),
                  semanticsIdentifier: TestIds.comparePeerAction('pin', p.barcode),
                  label: 'ثبّت',
                  kind: TashilButtonKind.text,
                  isLoading: busy,
                  onPressed: busy ? null : () => _choose(p, 'pin'),
                ),
              if (p.excluded)
                TashilButtonItem(
                  key: ValueKey('compare_peer_unexclude_${p.barcode}'),
                  semanticsIdentifier: TestIds.comparePeerAction('unexclude', p.barcode),
                  label: 'إلغاء الاستبعاد',
                  kind: TashilButtonKind.text,
                  isLoading: busy,
                  onPressed: busy ? null : () => _choose(p, null),
                )
              else
                TashilButtonItem(
                  key: ValueKey('compare_peer_exclude_${p.barcode}'),
                  semanticsIdentifier: TestIds.comparePeerAction('exclude', p.barcode),
                  label: 'استبعد',
                  kind: TashilButtonKind.text,
                  onPressed: busy ? null : () => _choose(p, 'exclude'),
                ),
            ]),
          ),
      ],
    );
  }

  Widget _ladder(UnitIndexDetail d) {
    final s = d.sku;
    final bands = compareLadder(peers: d.candidates, info: d.competitors, ownQty: s.qty, ownUnitPrice: s.unitPrice);
    final theme = Theme.of(context);
    return TashilDataTable(
      key: const ValueKey('compare_ladder_table'),
      title: 'سلّم الأسعار بالحجم',
      subtitle:
          'شرايح حجم العبوة (${compareUnitLabel(s.unit)}) وسعر الكيلو / اللتر في كل شريحة. الصف المظلّل فيه عبوة أدكو، والعروض والشرنك معدودة لكل شريحة',
      semanticsLabel: 'سلّم الأسعار بالحجم',
      density: TashilTableDensity.compact,
      columnSpacing: TashilSpacing.md,
      horizontalMargin: TashilSpacing.md,
      emptyState: const TashilEmptyState(
        icon: Icons.stacked_bar_chart_rounded,
        title: 'مفيش شرايح',
        message: 'مفيش منافسين بحجم مقروء',
      ),
      columns: [
        TashilTableCells.column('شريحة الحجم'),
        TashilTableCells.column('المنافسين', numeric: true),
        TashilTableCells.column('الأرخص', numeric: true),
        TashilTableCells.column('المتوسط المرجّح', numeric: true),
        TashilTableCells.column('عروض', numeric: true),
        TashilTableCells.column('أدكو', numeric: true),
      ],
      rows: [
        for (final b in bands)
          DataRow(
            color: b.own == null ? null : WidgetStatePropertyAll(theme.colorScheme.secondaryContainer),
            cells: [
              TashilTableCells.text(b.own == null ? b.label : '${b.label} · شريحة أدكو'),
              TashilTableCells.number('${b.competitors}'),
              TashilTableCells.number(compareUnitPriceText(b.cheapest, s.unit)),
              TashilTableCells.number(compareUnitPriceText(b.weighted, s.unit)),
              TashilTableCells.number(b.offers == 0 ? compareNoValue : '${b.offers}'),
              TashilTableCells.number(b.own == null ? compareNoValue : compareUnitPriceText(b.own, s.unit)),
            ],
          ),
      ],
    );
  }

  Widget _trendAndBranches(UnitIndexDetail d) {
    final s = d.sku;
    final trend = TashilDataTable(
      key: const ValueKey('compare_trend_table'),
      title: 'شهر بشهر',
      semanticsLabel: 'سعر أدكو والمؤشر شهر بشهر',
      density: TashilTableDensity.compact,
      columnSpacing: TashilSpacing.md,
      horizontalMargin: TashilSpacing.md,
      emptyState: const TashilEmptyState(icon: Icons.timeline_rounded, title: 'مفيش بيانات شهرية'),
      columns: [
        TashilTableCells.column('الشهر'),
        TashilTableCells.column('سعر الوحدة', numeric: true),
        TashilTableCells.column('المؤشر', numeric: true),
      ],
      rows: [
        for (final t in d.trend)
          DataRow(cells: [
            TashilTableCells.text(compareMonthKeyLabel(t.month)),
            TashilTableCells.number(compareUnitPriceText(t.unitPrice, s.unit)),
            TashilTableCells.number(compareIndexText(t.index)),
          ]),
      ],
    );
    final branches = TashilDataTable(
      key: const ValueKey('compare_branch_table'),
      title: 'الفروع',
      subtitle: 'الفترة المختارة',
      semanticsLabel: 'أسعار أدكو والمؤشر في كل فرع',
      density: TashilTableDensity.compact,
      columnSpacing: TashilSpacing.sm,
      horizontalMargin: TashilSpacing.md,
      rowMaxHeight: 56,
      emptyState:
          const TashilEmptyState(icon: Icons.store_rounded, title: 'مفيش فروع', message: 'مفيش مبيعات للصنف في فرع'),
      columns: [
        TashilTableCells.column('الفرع'),
        TashilTableCells.column('سعر الوحدة', numeric: true),
        TashilTableCells.column('المباع', numeric: true),
        TashilTableCells.column('المؤشر', numeric: true),
        TashilTableCells.column('المرجع'),
      ],
      rows: [
        for (final b in d.branches)
          DataRow(cells: [
            TashilTableCells.text(b.storeName.isEmpty ? b.storeId : b.storeName, maxWidth: 110),
            TashilTableCells.number(compareUnitPriceText(b.unitPrice, s.unit)),
            TashilTableCells.number(compareQtyText(b.units)),
            TashilTableCells.number(compareIndexText(b.index)),
            b.refSource == 'chain'
                ? TashilTableCells.status('سعر السلسلة', tone: TashilStatusTone.info)
                : TashilTableCells.status('الفرع'),
          ]),
      ],
    );
    return LayoutBuilder(
      builder: (context, box) {
        if (box.maxWidth < 900) {
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [trend, TashilGap.xl, branches]);
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [Expanded(flex: 2, child: trend), TashilGap.hLg, Expanded(flex: 3, child: branches)],
        );
      },
    );
  }
}
