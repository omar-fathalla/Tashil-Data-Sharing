import 'package:flutter/material.dart';

import '../../../../core/design/components/tashil_banner.dart';
import '../../../../core/design/components/tashil_button_group.dart';
import '../../../../core/design/components/tashil_card.dart';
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

  @override
  void initState() {
    super.initState();
    _load();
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
    final source = s.refSource == 'chain' ? (widget.scope.store.isEmpty ? 'السلسلة' : 'سعر السلسلة') : 'الفرع';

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
        line('عدد المنافسين', text('${s.nPeers} · من $source')),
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
        Text('المنافسين', style: theme.textTheme.titleSmall),
        TashilGap.xs,
        Text(
          'بحجم من ${compareQtyText(widget.rules.bandMin)}× لـ ${compareQtyText(widget.rules.bandMax)}× حجم أدكو. «ثبّت» بيدخّل المنافس حتى لو حجمه خارج النطاق، و«استبعد» بيطلّعه من المقارنة في السلسلة دي.',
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
          for (final p in compareOrderCandidates(d.candidates)) ...[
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
