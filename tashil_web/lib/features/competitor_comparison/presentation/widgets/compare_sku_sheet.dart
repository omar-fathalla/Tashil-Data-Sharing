import 'package:flutter/material.dart';

import '../../../../core/design/components/tashil_banner.dart';
import '../../../../core/design/components/tashil_button_group.dart';
import '../../../../core/design/components/tashil_card.dart';
import '../../../../core/design/components/tashil_dialogs.dart';
import '../../../../core/design/components/tashil_search_field.dart';
import '../../../../core/design/components/tashil_states.dart';
import '../../../../core/design/components/tashil_status_tag.dart';
import '../../../../core/design/tokens.dart';
import '../../../../core/design/typography.dart';
import '../../../../core/testing/test_semantics.dart';
import '../../data/unit_index_repository.dart';
import '../../domain/unit_index_models.dart';
import '../screens/competitor_comparison_screen.dart';

/// Candidates in the order the sheet lists them: counted peers first (by volume),
/// then pinned / out-of-band, outliers and excluded last.
List<UnitIndexPeer> compareOrderCandidates(List<UnitIndexPeer> peers) {
  int rank(UnitIndexPeer p) {
    if (p.excluded) return 3;
    if (p.outlier) return 2;
    if (p.outOfBand && !p.pinned) return 1;
    return 0;
  }

  final out = [...peers];
  out.sort((a, b) {
    final r = rank(a).compareTo(rank(b));
    if (r != 0) return r;
    final v = b.volume.compareTo(a.volume);
    return v != 0 ? v : a.barcode.compareTo(b.barcode);
  });
  return out;
}

/// Competitors of one brand: its SKUs cheapest first, with the brand's volume
/// and its volume-weighted price per kg / L over every SKU in the list.
class CompareBrandGroup {
  final String brand;
  final List<UnitIndexPeer> peers;
  final double volume;
  final double? weightedPrice;
  final bool leader;

  /// SKU count of the brand before any search narrows [peers].
  final int skuCount;

  const CompareBrandGroup({
    required this.brand,
    required this.peers,
    required this.volume,
    required this.weightedPrice,
    required this.leader,
    required this.skuCount,
  });
}

const String compareNoBrand = 'بدون ماركة';

/// Groups candidates by brand. Groups run biggest competitor volume first, except
/// the brand behind the «المنافس الأول» line, which is always first; the no-brand
/// group is last. Inside a group SKUs are cheapest per unit first. A non-empty
/// [search] keeps only SKUs whose name or brand contains it (Arabic spelling
/// variants folded); a brand keeps its full-list volume and price.
List<CompareBrandGroup> compareGroupByBrand(
  List<UnitIndexPeer> peers,
  Map<String, UnitIndexCompetitor> competitors, {
  String search = '',
}) {
  String brandOf(UnitIndexPeer p) {
    final b = (competitors[p.barcode]?.brand ?? '').trim();
    return b.isEmpty ? compareNoBrand : b;
  }

  final byBrand = <String, List<UnitIndexPeer>>{};
  for (final p in peers) {
    byBrand.putIfAbsent(brandOf(p), () => []).add(p);
  }
  final needle = compareFold(search);
  final groups = <CompareBrandGroup>[];
  for (final e in byBrand.entries) {
    var volume = 0.0, weighted = 0.0, priced = 0.0;
    for (final p in e.value) {
      volume += p.volume;
      if (p.unitPrice > 0 && p.volume > 0) {
        weighted += p.unitPrice * p.volume;
        priced += p.volume;
      }
    }
    final shown = needle.isEmpty
        ? [...e.value]
        : [
            for (final p in e.value)
              if (compareFold('${competitors[p.barcode]?.name ?? ''} ${e.key} ${p.barcode}').contains(needle)) p,
          ];
    if (shown.isEmpty) continue;
    shown.sort((a, b) {
      final r = a.unitPrice.compareTo(b.unitPrice);
      return r != 0 ? r : a.barcode.compareTo(b.barcode);
    });
    groups.add(CompareBrandGroup(
      brand: e.key,
      peers: shown,
      volume: volume,
      weightedPrice: priced > 0 ? weighted / priced : null,
      leader: e.value.any((p) => p.leader),
      skuCount: e.value.length,
    ));
  }
  groups.sort((a, b) {
    if (a.leader != b.leader) return a.leader ? -1 : 1;
    if ((a.brand == compareNoBrand) != (b.brand == compareNoBrand)) return a.brand == compareNoBrand ? 1 : -1;
    final v = b.volume.compareTo(a.volume);
    return v != 0 ? v : a.brand.compareTo(b.brand);
  });
  return groups;
}

/// Brand groups shown before «عرض الكل».
const int compareTopBrands = 5;

/// SKU side sheet: how the index was built, every candidate competitor with the owner's
/// pin / exclude actions, the monthly trend and the per-branch breakdown.
class CompareSkuSheet extends StatefulWidget {
  const CompareSkuSheet({
    super.key,
    required this.repository,
    required this.query,
    required this.scope,
    required this.rules,
    required this.initial,
    required this.canEdit,
  });

  final UnitIndexRepository repository;
  final UnitIndexQuery query;
  final UnitIndexScope scope;
  final UnitIndexRules rules;
  final UnitIndexSku initial;
  final bool canEdit;

  @override
  State<CompareSkuSheet> createState() => _CompareSkuSheetState();
}

class _CompareSkuSheetState extends State<CompareSkuSheet> {
  UnitIndexDetail? _detail;
  bool _loading = true;
  String? _error;
  String? _actionError;
  String? _busyBarcode;
  final TextEditingController _search = TextEditingController();
  bool _showAllBrands = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  /// The sheet's query pins the page's resolved period so a default page and its
  /// sheet always read the same month.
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
    final pinned = p.pinned;
    final (title, what, label, danger) = switch (kind) {
      'pin' => ('تثبيت المنافس', 'هيدخل المقارنة حتى لو حجمه خارج النطاق', 'ثبّت', false),
      'exclude' => ('استبعاد المنافس', 'هيتشال من المقارنة', 'استبعد', true),
      _ => pinned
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

  Widget _competitors(BuildContext context, UnitIndexDetail d, UnitIndexSku s) {
    final groups = compareGroupByBrand(d.candidates, d.competitors, search: _search.text);
    final searching = _search.text.trim().isNotEmpty;
    final visible = searching || _showAllBrands ? groups : groups.take(compareTopBrands).toList();
    final hidden = groups.length - visible.length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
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
        else ...[
          for (final g in visible) ...[
            _BrandHeader(group: g, unit: s.unit),
            TashilGap.sm,
            for (final p in g.peers) ...[
              _PeerCard(
                peer: p,
                info: d.competitors[p.barcode],
                unit: s.unit,
                canEdit: widget.canEdit,
                busy: _busyBarcode == p.barcode,
                onChoose: (kind) => _choose(p, kind),
              ),
              TashilGap.sm,
            ],
            TashilGap.sm,
          ],
          if (hidden > 0)
            TashilButtonGroup(items: [
              TashilButtonItem(
                key: const ValueKey('compare_brands_show_all'),
                label: 'عرض الكل ($hidden ماركة تانية)',
                icon: Icons.expand_more_rounded,
                kind: TashilButtonKind.tonal,
                onPressed: () => setState(() => _showAllBrands = true),
              ),
            ])
          else if (_showAllBrands && !searching && groups.length > compareTopBrands)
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
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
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
    if (_error != null || _detail == null) {
      return TashilErrorState(
        key: const ValueKey('compare_sku_error'),
        title: 'تعذّر تحميل تفاصيل الصنف',
        message: _error,
        onRetry: () => _load(forceRefresh: true),
      );
    }
    final d = _detail!;
    final s = d.sku;
    final muted = theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    final value = TashilType.tabular(theme.textTheme.bodyLarge ?? const TextStyle());
    Widget line(String label, Widget child) => Padding(
          padding: const EdgeInsets.only(bottom: TashilSpacing.md),
          child: Row(
            children: [Expanded(child: Text(label, style: muted)), TashilGap.hMd, child],
          ),
        );
    Widget text(String v) => Flexible(child: Text(v, style: value, textAlign: TextAlign.end));
    final leaderBrand = d.candidates.where((p) => p.leader).map((p) => d.competitors[p.barcode]?.brand ?? '').firstOrNull ?? '';
    final counted = d.candidates.where((p) => p.counted).toList();
    final countedBrands = {
      for (final p in counted.isEmpty ? d.candidates : counted) (d.competitors[p.barcode]?.brand ?? '').trim(),
    }.where((b) => b.isNotEmpty).length;
    final source = s.refSource == 'chain' ? 'سعر السلسلة' : 'سعر الفرع';

    return Column(
      key: ValueKey('compare_sku_sheet_${s.barcode}'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: TashilSpacing.sm,
          runSpacing: TashilSpacing.xs,
          children: [
            if (s.matched)
              TashilStatusTag(label: comparePositionLabel(s.position), tone: comparePositionTone(s.position))
            else
              TashilStatusTag(label: compareStatusLabel(s.status), tone: TashilStatusTone.warning),
            if (s.chainFallback) const TashilStatusTag(label: 'سعر السلسلة', tone: TashilStatusTone.info),
            if (s.lowCoverage && !s.chainFallback && s.unitPrice != null)
              const TashilStatusTag(label: 'تغطية قليلة', tone: TashilStatusTone.warning),
            if (s.kind == 'multipack') TashilStatusTag(label: compareKindLabel(s.kind)),
          ],
        ),
        TashilGap.lg,
        line('الفترة', text(widget.scope.periodLabel)),
        line('الحجم', text(s.size.isEmpty ? compareNoValue : s.size)),
        line('سعر العبوة', text(comparePriceText(s.packPrice))),
        line('سعر أدكو للوحدة', text(compareUnitPriceText(s.unitPrice, s.unit))),
        line('متوسط المنافسين (مرجّح بالكمية)', text(compareUnitPriceText(s.refWavg, s.unit))),
        line('وسيط المنافسين', text(compareUnitPriceText(s.refMedian, s.unit))),
        if (s.refLeader != null)
          line(leaderBrand.isEmpty ? 'المنافس الأول' : 'المنافس الأول ($leaderBrand)', text(compareUnitPriceText(s.refLeader, s.unit))),
        line('المؤشر', text(compareIndexText(s.index))),
        line('المؤشر مقابل الوسيط', text(compareIndexText(s.indexMedian))),
        line('المنافسين في المقارنة', text('${s.nPeers} منتج من $countedBrands ماركة · $source')),
        line('الأسعار', text(widget.rules.vatLabel)),
        if (_actionError != null) ...[
          TashilBanner(
            key: const ValueKey('compare_sku_action_error'),
            tone: TashilStatusTone.error,
            message: _actionError!,
            onDismiss: () => setState(() => _actionError = null),
          ),
          TashilGap.md,
        ],
        TashilGap.sm,
        Text('المنافسين (${d.candidates.length} منتج)', style: theme.textTheme.titleSmall),
        TashilGap.xs,
        Text(
          'دي كل منتجات المنافسين المباعة في نفس التصنيف والفترة، مقسّمة بالماركة والأكبر مبيعًا أولًا. '
          'اللي حجمه من ${compareQtyText(widget.rules.bandMin)}× لـ ${compareQtyText(widget.rules.bandMax)}× حجم أدكو بيدخل المقارنة. '
          '«ثبّت» بيدخّل المنافس حتى لو حجمه خارج النطاق، و«استبعد» بيطلّعه من المقارنة في السلسلة دي. '
          'أي تغيير بيتسجّل ويسري على كل اللي بيستخدموا الصفحة.',
          key: const ValueKey('compare_peer_help'),
          style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
        ),
        TashilGap.md,
        if (d.candidates.isEmpty)
          const TashilEmptyState(
            icon: Icons.search_off_rounded,
            title: 'مفيش منافسين',
            message: 'مفيش منافس متباع في نفس التصنيف والفترة',
          )
        else
          _competitors(context, d, s),
        if (d.trend.isNotEmpty) ...[
          TashilGap.lg,
          Text('شهر بشهر', style: theme.textTheme.titleSmall),
          TashilGap.md,
          for (final t in d.trend)
            line(
              compareMonthKeyLabel(t.month),
              text(t.index == null
                  ? compareNoValue
                  : '${compareIndexText(t.index)} · ${compareUnitPriceText(t.unitPrice, s.unit)}'),
            ),
        ],
        if (d.branches.isNotEmpty) ...[
          TashilGap.lg,
          Text('الفروع', style: theme.textTheme.titleSmall),
          TashilGap.md,
          for (final b in d.branches)
            line(
              b.storeName.isEmpty ? b.storeId : b.storeName,
              text(b.index == null
                  ? '$compareNoValue · ${b.nPeers} منافس'
                  : '${compareIndexText(b.index)} · ${b.nPeers} منافس${b.refSource == 'chain' ? ' · سعر السلسلة' : ''}'),
            ),
        ],
      ],
    );
  }
}

class _BrandHeader extends StatelessWidget {
  const _BrandHeader({required this.group, required this.unit});

  final CompareBrandGroup group;
  final String unit;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    final stats = [
      '${group.skuCount} منتج',
      if (group.weightedPrice != null) 'متوسط ${compareUnitPriceText(group.weightedPrice, unit)}',
    ].join(' · ');
    return Semantics(
      header: true,
      child: Padding(
        key: ValueKey('compare_brand_${group.brand}'),
        padding: const EdgeInsets.only(top: TashilSpacing.sm),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: TashilSpacing.sm,
              runSpacing: TashilSpacing.xs,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(group.brand, style: TashilType.emphasized(theme.textTheme, TashilTextRole.titleSmall)),
                if (group.leader) const TashilStatusTag(label: 'المنافس الأول', tone: TashilStatusTone.info, dense: true),
              ],
            ),
            TashilGap.xs,
            Text(stats, style: TashilType.tabular(muted ?? const TextStyle())),
            const Divider(),
          ],
        ),
      ),
    );
  }
}

class _PeerCard extends StatelessWidget {
  const _PeerCard({
    required this.peer,
    required this.info,
    required this.unit,
    required this.canEdit,
    required this.busy,
    required this.onChoose,
  });

  final UnitIndexPeer peer;
  final UnitIndexCompetitor? info;
  final String unit;
  final bool canEdit;
  final bool busy;
  final ValueChanged<String?> onChoose;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final p = peer;
    final muted = theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    final tags = <Widget>[
      if (p.counted) const TashilStatusTag(label: 'في المقارنة', tone: TashilStatusTone.success, dense: true),
      if (p.pinned) const TashilStatusTag(label: 'مثبّت', tone: TashilStatusTone.info, dense: true),
      if (p.excluded) const TashilStatusTag(label: 'مستبعد', tone: TashilStatusTone.error, dense: true),
      if (p.outOfBand && !p.pinned) const TashilStatusTag(label: 'الحجم خارج النطاق', dense: true),
      if (p.outlier && !p.excluded) const TashilStatusTag(label: 'سعر شاذ', tone: TashilStatusTone.warning, dense: true),
      if (p.leader) const TashilStatusTag(label: 'المنافس الأول', tone: TashilStatusTone.info, dense: true),
    ];
    final details = [
      if ((info?.brand ?? '').isNotEmpty) info!.brand,
      if ((info?.size ?? '').isNotEmpty) info!.size,
      '${compareQtyText(p.units)} عبوة',
    ].join(' · ');
    return TashilCard.outlined(
      key: ValueKey('compare_peer_${p.barcode}'),
      padding: TashilInsets.allMd,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text((info?.name ?? '').isEmpty ? p.barcode : info!.name, style: theme.textTheme.bodyMedium),
          TashilGap.xs,
          Text(details, style: muted),
          TashilGap.xs,
          Text(compareUnitPriceText(p.unitPrice, unit),
              style: TashilType.tabular(TashilType.emphasized(theme.textTheme, TashilTextRole.bodyMedium))),
          if (tags.isNotEmpty) ...[
            TashilGap.sm,
            Wrap(spacing: TashilSpacing.xs, runSpacing: TashilSpacing.xs, children: tags),
          ],
          if (canEdit) ...[
            TashilGap.sm,
            TashilButtonGroup(items: [
              if (p.pinned)
                TashilButtonItem(
                  key: ValueKey('compare_peer_unpin_${p.barcode}'),
                  semanticsIdentifier: TestIds.comparePeerAction('unpin', p.barcode),
                  label: 'إلغاء التثبيت',
                  icon: Icons.push_pin_rounded,
                  kind: TashilButtonKind.text,
                  isLoading: busy,
                  onPressed: busy ? null : () => onChoose(null),
                )
              else if (!p.excluded)
                TashilButtonItem(
                  key: ValueKey('compare_peer_pin_${p.barcode}'),
                  semanticsIdentifier: TestIds.comparePeerAction('pin', p.barcode),
                  label: 'ثبّت',
                  icon: Icons.push_pin_rounded,
                  kind: TashilButtonKind.text,
                  isLoading: busy,
                  onPressed: busy ? null : () => onChoose('pin'),
                ),
              if (p.excluded)
                TashilButtonItem(
                  key: ValueKey('compare_peer_unexclude_${p.barcode}'),
                  semanticsIdentifier: TestIds.comparePeerAction('unexclude', p.barcode),
                  label: 'إلغاء الاستبعاد',
                  icon: Icons.undo_rounded,
                  kind: TashilButtonKind.text,
                  isLoading: busy,
                  onPressed: busy ? null : () => onChoose(null),
                )
              else
                TashilButtonItem(
                  key: ValueKey('compare_peer_exclude_${p.barcode}'),
                  semanticsIdentifier: TestIds.comparePeerAction('exclude', p.barcode),
                  label: 'استبعد',
                  icon: Icons.block_rounded,
                  kind: TashilButtonKind.text,
                  onPressed: busy ? null : () => onChoose('exclude'),
                ),
            ]),
          ],
        ],
      ),
    );
  }
}
