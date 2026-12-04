part of 'cpfr_dashboard_screen.dart';

typedef _Key<T> = Comparable<dynamic>? Function(T);

int _statusRank(String s) => switch (s) {
      'urgent_replenishment' => 0,
      'overstock' => 1,
      'optimal' => 2,
      _ => 3,
    };

TashilStatusTone _healthTone(String status) => switch (status) {
      'accumulation' => TashilStatusTone.warning,
      'drawdown' || 'balanced' => TashilStatusTone.success,
      _ => TashilStatusTone.neutral,
    };

extension _CpfrSections on _CPFRDashboardScreenState {
  CPFRDashboardModel get _d => _data ?? const CPFRDashboardModel();

  TextStyle _big(ThemeData t) => TashilType.emphasized(t.textTheme, TashilTextRole.headlineSmall);
  TextStyle? _muted(ThemeData t) => t.textTheme.bodyMedium?.copyWith(color: t.colorScheme.onSurfaceVariant);
  TextStyle _sheetValue(ThemeData t) => TashilType.tabular(t.textTheme.bodyLarge ?? const TextStyle());

  Widget _estimatedTag(String key) => TashilStatusTag(
        key: ValueKey(key),
        label: 'تقديري',
        tone: TashilStatusTone.warning,
        icon: Icons.info_outline_rounded,
      );

  Widget _moneyValue(ThemeData theme, double? v, String key, {bool signed = false}) => v == null || _data == null
      ? Text(cpfrNoValue, key: ValueKey(key), style: TashilType.tabular(_big(theme)))
      : TashilMoneyText(v, key: ValueKey(key), style: _big(theme), negativeIsError: signed);

  Widget _textValue(ThemeData theme, String v, String key) =>
      Text(_data == null ? cpfrNoValue : v, key: ValueKey(key), style: TashilType.tabular(_big(theme)));

  Widget _rateValue(ThemeData theme, CpfrReturnRate r, String key) {
    final text = _textValue(theme, r.text, key);
    final tip = r.tooltip;
    return tip == null || _data == null ? text : Tooltip(message: tip, child: text);
  }

  Widget _note(ThemeData theme, String text, [String? key]) =>
      Text(text, key: key == null ? null : ValueKey(key), style: _muted(theme));

  DataCell _dash() => TashilTableCells.number(cpfrNoValue);

  /// Long Arabic names wrap (up to 3 lines) instead of widening the table.
  DataCell _nameCell(String value) {
    final cell = TashilTableCells.text(value);
    return DataCell(ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: TashilSizes.navRailExtended),
      child: cell.child,
    ));
  }

  DataCell _pctCell(double? pct, {double? warnBelow}) {
    if (pct == null) return _dash();
    if (warnBelow != null && pct < warnBelow) {
      return TashilTableCells.status(cpfrPctText(pct), tone: TashilStatusTone.warning);
    }
    return TashilTableCells.number(cpfrPctText(pct));
  }

  CpfrReturnRate _repRate(SalesRepScorecardModel r) =>
      cpfrReturnRate(r.returnRatePct, grossEgp: r.grossValueEgp, returnsEgp: r.returnValueEgp);

  CpfrReturnRate _itemRate(ReturnItemSummaryModel r) =>
      cpfrReturnRate(r.returnRatePct, grossEgp: r.grossValueEgp, returnsEgp: r.returnValueEgp);

  /// A return rate in a table cell: capped or withheld values carry a tooltip saying why.
  DataCell _rateCell(CpfrReturnRate r) {
    final cell = TashilTableCells.number(r.text);
    final tip = r.tooltip;
    if (tip == null) return cell;
    return DataCell(Tooltip(message: tip, child: cell.child));
  }

  Widget _rateText(CpfrReturnRate r, ThemeData theme) {
    final text = Text(r.text, style: _sheetValue(theme));
    final tip = r.tooltip;
    return tip == null ? text : Tooltip(message: tip, child: text);
  }

  String _sectorLabel(String code) {
    for (final o in _d.sectorOptions) {
      if (o.value == code) return o.label;
    }
    return code;
  }

  void _openSheet(String title, Widget Function(ThemeData theme, TextStyle value) body) {
    showTashilSideSheet<void>(
      context: context,
      title: title,
      builder: (ctx) {
        final theme = Theme.of(ctx);
        return body(theme, _sheetValue(theme));
      },
    );
  }

  // ---------------------------------------------------------------- التوريد والكاشير

  List<_Key<ReconciliationMonthModel>?> get _monthKeys => [
        (m) => m.year * 100 + m.monthNum,
        (m) => m.sellInValueEgp,
        (m) => m.hasActualSellOut ? m.sellOutValueEgp : null,
        (m) => m.sellThroughDefined ? m.sellThroughRatePct : null,
        (m) => m.closingKnown ? m.closingStockCases : null,
        if (_showFinancials) (m) => m.closingKnown ? m.closingStockValueEgp : null,
        if (_showFinancials) (m) => m.marginKnown ? m.chainGrossMarginEgp : null,
        (m) => m.yoyDefined ? m.yoySellOutGrowthPct : null,
        (m) => m.stockHealthLabelAr,
        null,
      ];

  List<ReconciliationMonthModel> get _monthRows => _sorted('monthly', _d.monthlyReconciliation, _monthKeys);

  Widget _reconciliationSection(ThemeData theme) {
    final s = _d.summary;
    final thr = _d.sellThroughThresholdPct;
    final fin = _showFinancials;
    final none = _data == null;
    const money = TashilMoneyText.format;
    final st = s.sellThroughPct;
    final cards = <Widget>[
      CpfrKpiCard(
        key: const ValueKey('cpfr_kpi_sell_in'),
        label: 'صافي التوريد',
        isLoading: _showSkeleton,
        tags: [if (s.estimated) _estimatedTag('cpfr_kpi_sell_in_estimated')],
        value: _moneyValue(theme, none ? null : s.sellInNetEgp, 'cpfr_kpi_sell_in_value'),
        note: _note(theme, 'إجمالي ${money(s.sellInGrossEgp)} ناقص مرتجعات ${money(s.sellInReturnsEgp)}'),
      ),
      CpfrKpiCard(
        key: const ValueKey('cpfr_kpi_sell_out'),
        label: 'مبيعات الكاشير',
        isLoading: _showSkeleton,
        value: _moneyValue(theme, s.sellOutEgp, 'cpfr_kpi_sell_out_value'),
        note: _note(
          theme,
          s.sellOutEgp == null
              ? 'مفيش مبيعات كاشير في الفترة دي'
              : '${cpfrQtyText(s.sellOutCases ?? 0)} كرتونة · ${s.matchedMonths} شهر فيه توريد وكاشير',
        ),
      ),
      CpfrKpiCard(
        key: const ValueKey('cpfr_kpi_sell_through'),
        label: 'نسبة التصريف',
        isLoading: _showSkeleton,
        tags: [
          if (st != null && st < thr)
            TashilStatusTag(label: 'أقل من ${thr.toStringAsFixed(0)}%', tone: TashilStatusTone.warning),
        ],
        value: _textValue(theme, cpfrPctText(st), 'cpfr_kpi_sell_through_value'),
        note: _note(theme, 'كراتين الكاشير ÷ صافي كراتين التوريد في الشهور اللي فيها الاتنين'),
      ),
      CpfrKpiCard(
        key: const ValueKey('cpfr_kpi_closing'),
        label: 'الرصيد عند السلسلة',
        isLoading: _showSkeleton,
        tags: [if (s.closingStockCases != null && s.estimated) _estimatedTag('cpfr_kpi_closing_estimated')],
        value: _textValue(
          theme,
          s.closingStockCases == null ? cpfrNoValue : '${cpfrQtyText(s.closingStockCases!)} كرتونة',
          'cpfr_kpi_closing_value',
        ),
        note: _note(
          theme,
          s.closingMonth > 0
              ? 'آخر ${arabicMonth(s.closingMonth)} ${_d.year}'
                  '${fin && s.closingStockEgp != null ? ' · بقيمة ${money(s.closingStockEgp!)}' : ''}'
              : 'مفيش شهر فيه توريد وكاشير مع بعض',
        ),
      ),
    ];
    final second = <Widget>[
      if (fin)
        CpfrKpiCard(
          key: const ValueKey('cpfr_kpi_margin'),
          label: 'هامش السلسلة',
          isLoading: _showSkeleton,
          value: _moneyValue(theme, s.chainMarginEgp, 'cpfr_kpi_margin_value', signed: true),
          note: _note(
            theme,
            s.chainMarginPct == null
                ? 'مفيش مبيعات كاشير بتكلفة معروفة'
                : [
                    'نسبة الهامش ${cpfrPctText(s.chainMarginPct)}',
                    costCoverageLabel(s.chainMarginFrom, s.chainMarginTo),
                  ].where((p) => p.isNotEmpty).join(' • '),
          ),
        ),
      CpfrKpiCard(
        key: const ValueKey('cpfr_kpi_return_rate'),
        label: 'نسبة المرتجع',
        isLoading: _showSkeleton,
        value: _textValue(theme, cpfrPctText(s.returnRatePct), 'cpfr_kpi_return_rate_value'),
        note: _note(theme, 'مرتجعات ${money(s.sellInReturnsEgp)} من إجمالي توريد ${money(s.sellInGrossEgp)}'),
      ),
      CpfrKpiCard(
        key: const ValueKey('cpfr_kpi_yoy'),
        label: 'النمو عن السنة اللي فاتت',
        isLoading: _showSkeleton,
        value: _textValue(
          theme,
          s.yoySellOutPct == null ? cpfrNoValue : CurrencyFormatter.formatSignedPct(s.yoySellOutPct!),
          'cpfr_kpi_yoy_value',
        ),
        note: _note(
          theme,
          s.yoySellOutPct == null
              ? 'مفيش مبيعات كاشير السنة اللي فاتت في نفس الشهور'
              : 'مبيعات الكاشير قصاد نفس الشهور السنة اللي فاتت',
        ),
      ),
      CpfrKpiCard(
        key: const ValueKey('cpfr_kpi_active_skus'),
        label: 'الأصناف النشطة',
        isLoading: _showSkeleton,
        value: _textValue(theme, cpfrIntText(s.activeSkus), 'cpfr_kpi_active_skus_value'),
        note: _note(theme, '${_sectorLabel('MT')} ${money(s.mtNetEgp)} · ${_sectorLabel('CC')} ${money(s.ccNetEgp)}'),
      ),
    ];

    final rows = _monthRows;
    final keys = _monthKeys;
    final onSort = _onSort('monthly');
    final sort = _sort['monthly'];
    final anyNote = rows.any((m) => m.estimated || m.partial);
    final headings = <(String, bool)>[
      ('الشهر', false),
      ('صافي التوريد', true),
      ('مبيعات الكاشير', true),
      ('نسبة التصريف', true),
      ('الرصيد آخر الشهر (كرتونة)', true),
      if (fin) ('قيمة الرصيد', true),
      if (fin) ('هامش السلسلة', true),
      ('النمو السنوي', true),
      ('حالة الشهر', false),
      ('ملاحظة', false),
    ];
    return Column(
      key: const ValueKey('cpfr_section_reconciliation'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        CpfrKpiGrid(cards: cards),
        TashilGap.lg,
        CpfrKpiGrid(cards: second),
        TashilGap.xl,
        TashilDataTable(
          key: const ValueKey('cpfr_monthly_table'),
          title: 'التوريد قصاد الكاشير شهر بشهر',
          subtitle: _tableLoading
              ? 'جارٍ التحميل'
              : '${_d.year > 0 ? 'سنة ${_d.year}' : ''} · التصريف المستهدف ${thr.toStringAsFixed(0)}% · '
                  'الرصيد بيتحسب بس في الشهور اللي فيها توريد وكاشير',
          semanticsLabel: 'جدول التوريد ومبيعات الكاشير الشهري',
          isLoading: _tableLoading,
          sortColumnIndex: sort?.$1,
          sortAscending: sort?.$2 ?? true,
          emptyState: _emptyState('مفيش شهور', 'مفيش توريد ولا مبيعات كاشير في السنة دي', 'cpfr_monthly_empty'),
          columns: [
            for (var i = 0; i < headings.length; i++)
              TashilTableCells.column(headings[i].$1,
                  numeric: headings[i].$2, onSort: keys[i] == null ? null : onSort),
          ],
          rows: [
            for (final m in rows)
              DataRow(
                key: ValueKey('cpfr_month_${m.year}_${m.monthNum}'),
                selected: _month == m.monthNum,
                onSelectChanged: (_) => _openMonth(m),
                cells: [
                  TashilTableCells.text(arabicMonth(m.monthNum)),
                  TashilTableCells.money(m.sellInValueEgp),
                  m.hasActualSellOut ? TashilTableCells.money(m.sellOutValueEgp) : _dash(),
                  m.sellThroughDefined ? _pctCell(m.sellThroughRatePct, warnBelow: thr) : _dash(),
                  m.closingKnown ? TashilTableCells.number(cpfrQtyText(m.closingStockCases)) : _dash(),
                  if (fin) m.closingKnown ? TashilTableCells.money(m.closingStockValueEgp) : _dash(),
                  if (fin)
                    m.marginKnown
                        ? TashilTableCells.money(m.chainGrossMarginEgp, negativeIsError: true)
                        : _dash(),
                  m.yoyDefined ? TashilTableCells.number(CurrencyFormatter.formatSignedPct(m.yoySellOutGrowthPct)) : _dash(),
                  TashilTableCells.status(m.stockHealthLabelAr, tone: _healthTone(m.stockHealthStatus)),
                  !anyNote
                      ? TashilTableCells.text('')
                      : m.estimated
                          ? TashilTableCells.status('تقديري', tone: TashilStatusTone.warning)
                          : m.partial
                              ? TashilTableCells.status('الشهر لسه ما خلصش',
                                  tone: TashilStatusTone.info, icon: Icons.schedule_rounded)
                              : TashilTableCells.text(''),
                ],
              ),
          ],
        ),
        if (_d.chainBreakdown.length > 1) ...[
          TashilGap.xl,
          _chainsTable(),
        ],
      ],
    );
  }

  List<_Key<CPFRChainBreakdownModel>?> get _chainKeys => [
        (b) => cpfrArabicLabel(b.label),
        (b) => b.sellInNetEgp,
        (b) => b.sellInSharePct,
        (b) => b.sellOutEgp,
        (b) => b.matchedMonths,
        (b) => b.sellThroughPct,
      ];

  Widget _chainsTable() => _table<CPFRChainBreakdownModel>(
        id: 'chains',
        title: 'التوريد والكاشير لكل سلسلة',
        semantics: 'جدول التوريد ومبيعات الكاشير لكل سلسلة',
        headings: const [
          ('السلسلة', false),
          ('صافي التوريد', true),
          ('نصيبها من التوريد', true),
          ('مبيعات الكاشير', true),
          ('شهور فيها توريد وكاشير', true),
          ('نسبة التصريف', true),
        ],
        keys: _chainKeys,
        rows: _sorted('chains', _d.chainBreakdown, _chainKeys),
        empty: _emptyState('مفيش سلاسل', 'مفيش توريد ولا مبيعات كاشير في الفترة دي', 'cpfr_chains_empty'),
        row: (b) => DataRow(
          key: ValueKey('cpfr_chain_${b.chain}'),
          selected: b.selected,
          onSelectChanged: (_) => _openChain(b),
          cells: [
            TashilTableCells.text(cpfrArabicLabel(b.label)),
            TashilTableCells.money(b.sellInNetEgp),
            _pctCell(b.sellInSharePct),
            b.sellOutEgp == null ? _dash() : TashilTableCells.money(b.sellOutEgp!),
            TashilTableCells.number(cpfrIntText(b.matchedMonths)),
            _pctCell(b.sellThroughPct, warnBelow: _d.sellThroughThresholdPct),
          ],
        ),
      );

  void _openChain(CPFRChainBreakdownModel b) {
    _openSheet(cpfrArabicLabel(b.label), (theme, value) {
      Widget t(String v) => Text(v, style: value);
      return CpfrDetailsList(
        key: ValueKey('cpfr_chain_details_${b.chain}'),
        lines: [
          ('الفترة', t(_periodLabel)),
          ('صافي التوريد', TashilMoneyText(b.sellInNetEgp, style: value)),
          ('نصيبها من التوريد', t(cpfrPctText(b.sellInSharePct))),
          ('مبيعات الكاشير', b.sellOutEgp == null ? t(cpfrNoValue) : TashilMoneyText(b.sellOutEgp!, style: value)),
          ('نصيبها من الكاشير', t(cpfrPctText(b.sellOutSharePct))),
          ('شهور فيها توريد وكاشير', t(cpfrIntText(b.matchedMonths))),
          ('نسبة التصريف', t(cpfrPctText(b.sellThroughPct))),
        ],
        footer: [
          Text('محسوبة بكل الفلاتر ما عدا السلسلة. التصريف بيتحسب بس في الشهور اللي فيها توريد وكاشير للسلسلة نفسها.',
              style: _muted(theme)),
        ],
      );
    });
  }

  void _openMonth(ReconciliationMonthModel m) {
    final fin = _showFinancials;
    _openSheet('${arabicMonth(m.monthNum)} ${m.year}', (theme, value) {
      Widget t(String v) => Text(v, style: value);
      Widget money(double v, {bool signed = false}) => TashilMoneyText(v, style: value, negativeIsError: signed);
      return CpfrDetailsList(
        key: ValueKey('cpfr_month_details_${m.monthNum}'),
        lines: [
          ('صافي التوريد', money(m.sellInValueEgp)),
          ('إجمالي التوريد', money(m.sellInGrossEgp)),
          ('مرتجعات التوريد', money(m.sellInReturnsEgp)),
          ('صافي التوريد (كرتونة)', t(cpfrQtyText(m.sellInCases))),
          ('مبيعات الكاشير', m.hasActualSellOut ? money(m.sellOutValueEgp) : t(cpfrNoValue)),
          ('مبيعات الكاشير (كرتونة)', t(m.hasActualSellOut ? cpfrQtyText(m.sellOutEstCases) : cpfrNoValue)),
          ('نسبة التصريف', t(m.sellThroughDefined ? cpfrPctText(m.sellThroughRatePct) : cpfrNoValue)),
          ('رصيد أول الشهر (كرتونة)', t(m.closingKnown ? cpfrQtyText(m.openingStockCases) : cpfrNoValue)),
          ('الرصيد آخر الشهر (كرتونة)', t(m.closingKnown ? cpfrQtyText(m.closingStockCases) : cpfrNoValue)),
          if (fin) ('قيمة الرصيد', m.closingKnown ? money(m.closingStockValueEgp) : t(cpfrNoValue)),
          if (fin) ('تكلفة المصنع للمبيعات', m.marginKnown ? money(m.sellOutFactoryCostExclVatEgp) : t(cpfrNoValue)),
          if (fin) ('هامش السلسلة', m.marginKnown ? money(m.chainGrossMarginEgp, signed: true) : t(cpfrNoValue)),
          if (fin) ('نسبة الهامش', t(m.marginKnown ? cpfrPctText(m.chainGrossMarginPct) : cpfrNoValue)),
          ('مبيعات الكاشير السنة اللي فاتت', m.yoyDefined ? money(m.prevYearSellOutValueEgp) : t(cpfrNoValue)),
          ('النمو السنوي', t(m.yoyDefined ? CurrencyFormatter.formatSignedPct(m.yoySellOutGrowthPct) : cpfrNoValue)),
          ('حالة الشهر', TashilStatusTag(label: m.stockHealthLabelAr, tone: _healthTone(m.stockHealthStatus))),
          if (m.estimated) ('دقة الرقم', _estimatedTag('cpfr_month_details_estimated')),
        ],
      );
    });
  }

  // ---------------------------------------------------------------- الرصيد وأمر الشراء

  List<_Key<SKUBranchInventoryModel>?> get _poKeys => [
        (it) => it.skuName,
        (it) => it.brand,
        (it) => it.regionLabel.isNotEmpty ? it.regionLabel : it.regionCode,
        (it) => it.estimatedStockCases,
        (it) => it.dailyRunRateCases,
        (it) => it.doiDefined ? it.daysOfInventory : null,
        (it) => _statusRank(it.stockStatus),
        (it) => it.suggestedPoCases,
        (it) => it.suggestedPoValueEgp,
        null,
      ];

  List<SKUBranchInventoryModel> get _poRows =>
      _sorted('po', _d.inventoryAndPoItems.where((it) => cpfrItemMatches(it, _query)).toList(), _poKeys);

  Widget _stockSection(ThemeData theme) {
    final c = _d.stockCounts;
    final fin = _showFinancials;
    const money = TashilMoneyText.format;
    final cards = <Widget>[
      CpfrKpiCard(
        key: const ValueKey('cpfr_kpi_urgent'),
        label: 'أصناف محتاجة توريد عاجل',
        isLoading: _showSkeleton,
        value: _textValue(theme, cpfrIntText(c.urgentSkus), 'cpfr_kpi_urgent_value'),
        note: _note(theme, 'من ${cpfrIntText(c.distinctSkus)} صنف · ${cpfrIntText(c.urgent)} صف صنف × منطقة',
            'cpfr_kpi_urgent_note'),
      ),
      CpfrKpiCard(
        key: const ValueKey('cpfr_kpi_po'),
        label: 'أمر الشراء المقترح',
        isLoading: _showSkeleton,
        tags: [if (_d.isEstimated) _estimatedTag('cpfr_kpi_po_estimated')],
        value: _moneyValue(theme, _d.totalSuggestedPoEgp, 'cpfr_kpi_po_value'),
        note: _note(theme, '${cpfrIntText(_d.totalSuggestedPoCases)} كرتونة · توريد $_lead يوم + أمان $_safety يوم'),
      ),
      CpfrKpiCard(
        key: const ValueKey('cpfr_kpi_stock'),
        label: 'الرصيد التقديري',
        isLoading: _showSkeleton,
        tags: [if (_d.isEstimated) _estimatedTag('cpfr_kpi_stock_estimated')],
        value: _textValue(theme, '${cpfrQtyText(_d.totalEstimatedStockCases)} كرتونة', 'cpfr_kpi_stock_value'),
        note: _note(theme, fin ? 'بقيمة ${money(_d.totalEstimatedStockEgp)}' : 'كل الأصناف والمناطق في الفلاتر'),
      ),
      CpfrKpiCard(
        key: const ValueKey('cpfr_kpi_overstock'),
        label: 'تكدس',
        isLoading: _showSkeleton,
        value: _textValue(theme, cpfrIntText(c.overstock), 'cpfr_kpi_overstock_value'),
        note: _note(theme,
            'صف تغطيته أكتر من ${c.overstockDoiDays} يوم · ${cpfrIntText(c.noSales)} صف من غير مبيعات كاشير'),
      ),
    ];

    final statusOptions = <TashilChipOption<String>>[
      TashilChipOption('', 'الكل (${cpfrIntText(c.rows)})'),
      TashilChipOption('urgent_replenishment', 'نفاد ونفاد قريب (${cpfrIntText(c.urgent)})'),
      TashilChipOption('optimal', 'رصيد آمن (${cpfrIntText(c.optimal)})'),
      TashilChipOption('overstock', 'تكدس (${cpfrIntText(c.overstock)})'),
      TashilChipOption('no_sales', 'مفيش مبيعات كاشير (${cpfrIntText(c.noSales)})'),
    ];
    List<TashilSegment<int>> days(List<int> options, int current) => [
          for (final d in {...options, current}.toList()..sort()) TashilSegment(value: d, label: '$d'),
        ];

    final rows = _poRows;
    final total = rows.length;
    final visible = rows.take(_visibleCount('po', total)).toList();
    final keys = _poKeys;
    final sort = _sort['po'];
    final onSort = _onSort('po');
    const headings = <(String, bool)>[
      ('الصنف', false),
      ('العلامة', false),
      ('المنطقة', false),
      ('الرصيد (كرتونة)', true),
      ('السحب اليومي (كرتونة)', true),
      ('أيام التغطية', true),
      ('الحالة', false),
      ('أمر الشراء (كرتونة)', true),
      ('قيمة أمر الشراء', true),
      ('ملاحظة', false),
    ];

    return Column(
      key: const ValueKey('cpfr_section_stock'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        CpfrKpiGrid(cards: cards),
        TashilGap.xl,
        TashilCard(
          key: const ValueKey('cpfr_po_controls'),
          padding: TashilInsets.allLg,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _filterRow(
                theme,
                const ValueKey('cpfr_filter_status'),
                'حالة الرصيد',
                TashilFilterChipGroup<String>(
                  singleSelect: true,
                  options: statusOptions,
                  selected: {_status},
                  onChanged: (s) => _setFilter(() => _status = s.first),
                ),
              ),
              TashilGap.lg,
              Wrap(
                spacing: TashilSpacing.xl,
                runSpacing: TashilSpacing.lg,
                children: [
                  _filterRow(
                    theme,
                    const ValueKey('cpfr_filter_lead'),
                    'مدة التوريد (يوم)',
                    TashilConnectedButtonGroup<int>(
                      segments: days(_leadTimeOptions, _lead),
                      selected: _lead,
                      onChanged: (v) => _setFilter(() => _lead = v),
                    ),
                  ),
                  _filterRow(
                    theme,
                    const ValueKey('cpfr_filter_safety'),
                    'مخزون الأمان (يوم)',
                    TashilConnectedButtonGroup<int>(
                      segments: days(_safetyOptions, _safety),
                      selected: _safety,
                      onChanged: (v) => _setFilter(() => _safety = v),
                    ),
                  ),
                ],
              ),
              TashilGap.lg,
              TashilSearchField(
                key: const ValueKey('cpfr_po_search'),
                controller: _search,
                hintText: 'ابحث بكود الصنف أو اسمه أو العلامة${fin ? ' أو المندوب' : ''}',
                onChanged: (v) => _set(() {
                  _query = v;
                  _shown.remove('po');
                }),
                onCleared: () => _set(() {
                  _query = '';
                  _shown.remove('po');
                }),
              ),
            ],
          ),
        ),
        TashilGap.xl,
        TashilDataTable(
          key: const ValueKey('cpfr_po_table'),
          title: 'أمر الشراء المقترح لكل صنف ومنطقة',
          subtitle: _tableLoading ? 'جارٍ التحميل' : '${_shownText('po', total)} · $_periodLabel',
          semanticsLabel: 'جدول الرصيد وأمر الشراء المقترح',
          isLoading: _tableLoading,
          sortColumnIndex: sort?.$1,
          sortAscending: sort?.$2 ?? true,
          emptyState: _query.trim().isNotEmpty
              ? const TashilEmptyState(
                  key: ValueKey('cpfr_po_search_empty'),
                  icon: Icons.search_off_rounded,
                  title: 'مفيش أصناف مطابقة للبحث',
                  message: 'جرّب كود أو اسم تاني',
                )
              : _emptyState('مفيش أصناف', 'مفيش توريد أصناف في الفترة دي', 'cpfr_po_empty'),
          columns: [
            for (var i = 0; i < headings.length; i++)
              TashilTableCells.column(headings[i].$1,
                  numeric: headings[i].$2, onSort: keys[i] == null ? null : onSort),
          ],
          rows: [
            for (final it in visible)
              DataRow(
                key: ValueKey('cpfr_po_${it.productKey}_${it.regionCode}'),
                onSelectChanged: (_) => _openItem(it),
                cells: [
                  _nameCell(it.skuName.isEmpty ? it.itemCode : it.skuName),
                  _nameCell(it.brand),
                  TashilTableCells.text(it.regionLabel.isNotEmpty ? it.regionLabel : it.regionCode),
                  it.oversold
                      ? TashilTableCells.status(cpfrQtyText(it.estimatedStockCases), tone: TashilStatusTone.error)
                      : TashilTableCells.number(cpfrQtyText(it.estimatedStockCases)),
                  TashilTableCells.number(cpfrQtyText(it.dailyRunRateCases)),
                  it.doiDefined ? TashilTableCells.number(cpfrQtyText(it.daysOfInventory)) : _dash(),
                  TashilTableCells.status(it.stockStatusAr, tone: cpfrStatusTone(it.stockStatus)),
                  TashilTableCells.number(cpfrIntText(it.suggestedPoCases)),
                  TashilTableCells.money(it.suggestedPoValueEgp),
                  it.estimated
                      ? TashilTableCells.status('تقديري', tone: TashilStatusTone.warning)
                      : TashilTableCells.text(''),
                ],
              ),
          ],
        ),
        _moreButtons('po', total),
      ],
    );
  }

  void _openItem(SKUBranchInventoryModel it) {
    final fin = _showFinancials;
    _openSheet(it.skuName.isEmpty ? it.itemCode : it.skuName, (theme, value) {
      Widget t(String v) => Text(v, style: value);
      Widget money(double v) => TashilMoneyText(v, style: value);
      return CpfrDetailsList(
        key: ValueKey('cpfr_item_details_${it.productKey}_${it.regionCode}'),
        lines: [
          ('الفترة', t(_periodLabel)),
          if (it.itemCode.isNotEmpty) ('كود الصنف', t(it.itemCode)),
          if (it.barcode.isNotEmpty) ('الباركود', t(it.barcode)),
          ('العلامة التجارية', t(it.brand)),
          ('القطاع', t(it.sectorLabel.isNotEmpty ? it.sectorLabel : it.sector)),
          ('المنطقة', t(it.regionLabel.isNotEmpty ? it.regionLabel : it.regionCode)),
          if (fin && it.salesRep.isNotEmpty) ('المندوب', t(it.salesRep)),
          ('التوريد (كرتونة)', t(cpfrQtyText(it.sellInCases))),
          ('منه في شهور فيها كاشير', t(cpfrQtyText(it.matchedSellInCases))),
          ('مبيعات الكاشير (كرتونة)', t(cpfrQtyText(it.sellOutEstCases))),
          ('المرتجعات (كرتونة)', t(cpfrQtyText(it.returnCases))),
          ('الرصيد التقديري (كرتونة)', t(cpfrQtyText(it.estimatedStockCases))),
          if (fin) ('قيمة الرصيد', money(it.estimatedStockValueEgp)),
          ('السحب اليومي (كرتونة)', t(cpfrQtyText(it.dailyRunRateCases))),
          ('أيام التغطية', t(it.doiDefined ? cpfrQtyText(it.daysOfInventory) : cpfrNoValue)),
          ('نسبة التصريف', t(it.sellThroughDefined ? cpfrPctText(it.sellThroughPct) : cpfrNoValue)),
          ('الحالة', TashilStatusTag(label: it.stockStatusAr, tone: cpfrStatusTone(it.stockStatus))),
          ('أمر الشراء (كرتونة)', t(cpfrIntText(it.suggestedPoCases))),
          ('قيمة أمر الشراء', money(it.suggestedPoValueEgp)),
          ('قيمة أمر الشراء بالضريبة', money(it.suggestedPoGrossInclVatEgp)),
          if (it.estimated) ('دقة الرقم', _estimatedTag('cpfr_item_details_estimated')),
        ],
        footer: [
          if (it.estimated && it.estimateReason.isNotEmpty)
            Text(it.estimateReason, key: const ValueKey('cpfr_item_details_reason'), style: _muted(theme)),
        ],
      );
    });
  }

  // ---------------------------------------------------------------- التوقع والعلامات

  List<_Key<BrandForecastModel>?> get _brandKeys => [
        (b) => b.brand,
        (b) => b.sectorNameAr.isNotEmpty ? b.sectorNameAr : b.sector,
        (b) => b.activeSkusCount,
        (b) => b.actualValueEgp,
        (b) => b.expectedValueEgp,
        (b) => b.achievementRatePct,
        (b) => b.shareOfTotalPct,
      ];

  List<BrandForecastModel> get _brandRows => _sorted('brands', _d.brandForecasts, _brandKeys);

  Widget _forecastSection(ThemeData theme) {
    final f = _d.forecast;
    final has = f.hasData;
    final cards = <Widget>[
      CpfrKpiCard(
        key: const ValueKey('cpfr_kpi_forecast'),
        label: f.periodLabel.isEmpty ? 'المتوقع لآخر الشهر' : 'المتوقع لآخر ${f.periodLabel}',
        isLoading: _showSkeleton,
        tags: [
          if (has && f.partial)
            const TashilStatusTag(
              key: ValueKey('cpfr_kpi_forecast_partial'),
              label: 'الشهر لسه ما خلصش',
              tone: TashilStatusTone.info,
              icon: Icons.schedule_rounded,
            ),
          if (has && f.basis == 'run_rate') _estimatedTag('cpfr_kpi_forecast_estimated'),
        ],
        value: _moneyValue(theme, has ? f.projectedEgp : null, 'cpfr_kpi_forecast_value'),
        note: _note(theme, has ? f.basisLabel : 'مفيش توريد في الشهر ده', 'cpfr_kpi_forecast_note'),
      ),
      CpfrKpiCard(
        key: const ValueKey('cpfr_kpi_forecast_actual'),
        label: 'الفعلي لحد دلوقتي',
        isLoading: _showSkeleton,
        value: _moneyValue(theme, has ? f.actualEgp : null, 'cpfr_kpi_forecast_actual_value'),
        note: _note(theme, has ? '${cpfrQtyText(f.actualCases)} كرتونة' : 'مفيش توريد في الشهر ده'),
      ),
      CpfrKpiCard(
        key: const ValueKey('cpfr_kpi_forecast_cases'),
        label: 'المتوقع بالكرتونة',
        isLoading: _showSkeleton,
        value: _textValue(theme, has ? cpfrQtyText(f.projectedCases) : cpfrNoValue, 'cpfr_kpi_forecast_cases_value'),
        note: _note(theme, 'كرتونة لآخر الشهر'),
      ),
    ];

    final rows = _brandRows;
    final total = rows.length;
    final visible = rows.take(_visibleCount('brands', total)).toList();
    final keys = _brandKeys;
    final sort = _sort['brands'];
    final onSort = _onSort('brands');
    const headings = <(String, bool)>[
      ('العلامة التجارية', false),
      ('القطاع', false),
      ('عدد الأصناف', true),
      ('صافي التوريد', true),
      ('المستهدف', true),
      ('نسبة التحقيق', true),
      ('النصيب من الإجمالي', true),
    ];
    return Column(
      key: const ValueKey('cpfr_section_forecast'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        CpfrKpiGrid(cards: cards),
        TashilGap.xl,
        TashilDataTable(
          key: const ValueKey('cpfr_brands_table'),
          title: 'العلامات التجارية',
          subtitle: _tableLoading ? 'جارٍ التحميل' : '${_shownText('brands', total)} · $_periodLabel',
          semanticsLabel: 'جدول التوريد لكل علامة تجارية',
          isLoading: _tableLoading,
          sortColumnIndex: sort?.$1,
          sortAscending: sort?.$2 ?? true,
          emptyState: _emptyState('مفيش علامات', 'مفيش توريد في الفترة دي', 'cpfr_brands_empty'),
          columns: [
            for (var i = 0; i < headings.length; i++)
              TashilTableCells.column(headings[i].$1,
                  numeric: headings[i].$2, onSort: keys[i] == null ? null : onSort),
          ],
          rows: [
            for (final b in visible)
              DataRow(
                key: ValueKey('cpfr_brand_${b.sector}_${b.brand}'),
                onSelectChanged: (_) => _openBrand(b),
                cells: [
                  _nameCell(b.brand),
                  TashilTableCells.text(b.sectorNameAr.isNotEmpty ? b.sectorNameAr : b.sector),
                  TashilTableCells.number(cpfrIntText(b.activeSkusCount)),
                  TashilTableCells.money(b.actualValueEgp),
                  b.expectedValueEgp > 0 ? TashilTableCells.money(b.expectedValueEgp) : _dash(),
                  _pctCell(b.achievementRatePct),
                  _pctCell(b.shareOfTotalPct),
                ],
              ),
          ],
        ),
        _moreButtons('brands', total),
      ],
    );
  }

  void _openBrand(BrandForecastModel b) {
    _openSheet(b.brand, (theme, value) {
      Widget t(String v) => Text(v, style: value);
      return CpfrDetailsList(
        key: ValueKey('cpfr_brand_details_${b.brand}'),
        lines: [
          ('الفترة', t(_periodLabel)),
          ('القطاع', t(b.sectorNameAr.isNotEmpty ? b.sectorNameAr : b.sector)),
          ('عدد الأصناف', t(cpfrIntText(b.activeSkusCount))),
          ('صافي التوريد', TashilMoneyText(b.actualValueEgp, style: value)),
          ('صافي التوريد (كرتونة)', t(cpfrQtyText(b.actualCases))),
          ('المستهدف', b.expectedValueEgp > 0 ? TashilMoneyText(b.expectedValueEgp, style: value) : t(cpfrNoValue)),
          ('نسبة التحقيق', t(cpfrPctText(b.achievementRatePct))),
          ('النصيب من الإجمالي', t(cpfrPctText(b.shareOfTotalPct))),
        ],
      );
    });
  }

  // ---------------------------------------------------------------- المناطق والمرتجعات

  CpfrBreakdown get _activeBreakdown =>
      _breakdown == CpfrBreakdown.reps && !_showFinancials ? CpfrBreakdown.regions : _breakdown;

  List<_Key<RegionPerformanceModel>?> get _regionKeys => [
        (r) => r.label,
        (r) => r.actualValueEgp,
        (r) => r.expectedValueEgp,
        (r) => r.achievementPct,
        (r) => r.sharePct,
      ];

  List<RegionPerformanceModel> get _regionRows => _sorted('regions', _d.regionPerformances, _regionKeys);

  List<_Key<SalesRepScorecardModel>?> get _repKeys => [
        (r) => r.salesRep,
        (r) => r.regionLabel.isNotEmpty ? r.regionLabel : r.regionCode,
        (r) => r.servedBranchesCount,
        (r) => r.actualValueEgp,
        (r) => r.expectedValueEgp,
        (r) => r.achievementPct,
        (r) => r.returnValueEgp,
        (r) => _repRate(r).value,
      ];

  List<SalesRepScorecardModel> get _repRows => _sorted('reps', _d.salesRepScorecards, _repKeys);

  List<_Key<ReturnItemSummaryModel>?> get _returnKeys => [
        (r) => r.itemName,
        (r) => r.brand,
        (r) => r.regionLabel.isNotEmpty ? r.regionLabel : r.regionCode,
        (r) => r.returnValueEgp,
        (r) => r.returnCases,
        (r) => r.grossValueEgp,
        (r) => _itemRate(r).value,
      ];

  Widget _breakdownSection(ThemeData theme) {
    final p = _d.promoAndReturns;
    const money = TashilMoneyText.format;
    final overall = cpfrReturnRate(p.overallReturnPct, grossEgp: p.grossSalesValueEgp, returnsEgp: p.totalReturnValueEgp);
    final cards = <Widget>[
      CpfrKpiCard(
        key: const ValueKey('cpfr_kpi_promo'),
        label: 'توريد العروض',
        isLoading: _showSkeleton,
        value: _moneyValue(theme, p.promoValueEgp, 'cpfr_kpi_promo_value'),
        note: _note(theme, 'نصيب العروض ${cpfrPctText(p.promoValueSharePct)} من قيمة التوريد'),
      ),
      CpfrKpiCard(
        key: const ValueKey('cpfr_kpi_returns'),
        label: 'قيمة المرتجعات',
        isLoading: _showSkeleton,
        value: _moneyValue(theme, p.totalReturnValueEgp, 'cpfr_kpi_returns_value'),
        note: _note(theme, '${cpfrQtyText(p.totalReturnCases)} كرتونة'),
      ),
      CpfrKpiCard(
        key: const ValueKey('cpfr_kpi_overall_return'),
        label: 'نسبة المرتجع',
        isLoading: _showSkeleton,
        value: _rateValue(theme, overall, 'cpfr_kpi_overall_return_value'),
        note: _note(theme, 'من إجمالي توريد ${money(p.grossSalesValueEgp)}'),
      ),
    ];
    final view = _activeBreakdown;
    return Column(
      key: const ValueKey('cpfr_section_breakdown'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        CpfrKpiGrid(cards: cards),
        TashilGap.xl,
        TashilConnectedButtonGroup<CpfrBreakdown>(
          key: const ValueKey('cpfr_breakdown_switch'),
          segments: [
            const TashilSegment(value: CpfrBreakdown.regions, label: 'المناطق'),
            if (_showFinancials) const TashilSegment(value: CpfrBreakdown.reps, label: 'المندوبين'),
            const TashilSegment(value: CpfrBreakdown.returns, label: 'أكتر الأصناف مرتجعات'),
          ],
          selected: view,
          onChanged: (v) => _set(() => _breakdown = v),
        ),
        TashilGap.lg,
        switch (view) {
          CpfrBreakdown.regions => _regionsTable(),
          CpfrBreakdown.reps => _repsTable(),
          CpfrBreakdown.returns => _returnsTable(),
        },
      ],
    );
  }

  Widget _table<T>({
    required String id,
    required String title,
    required String semantics,
    required List<(String, bool)> headings,
    required List<_Key<T>?> keys,
    required List<T> rows,
    required Widget empty,
    required DataRow Function(T) row,
  }) {
    final total = rows.length;
    final visible = rows.take(_visibleCount(id, total)).toList();
    final sort = _sort[id];
    final onSort = _onSort(id);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TashilDataTable(
          key: ValueKey('cpfr_${id}_table'),
          title: title,
          subtitle: _tableLoading ? 'جارٍ التحميل' : '${_shownText(id, total)} · $_periodLabel',
          semanticsLabel: semantics,
          isLoading: _tableLoading,
          sortColumnIndex: sort?.$1,
          sortAscending: sort?.$2 ?? true,
          emptyState: empty,
          columns: [
            for (var i = 0; i < headings.length; i++)
              TashilTableCells.column(headings[i].$1,
                  numeric: headings[i].$2, onSort: keys[i] == null ? null : onSort),
          ],
          rows: [for (final r in visible) row(r)],
        ),
        _moreButtons(id, total),
      ],
    );
  }

  Widget _regionsTable() => _table<RegionPerformanceModel>(
        id: 'regions',
        title: 'التوريد لكل منطقة',
        semantics: 'جدول التوريد لكل منطقة',
        headings: const [
          ('المنطقة', false),
          ('صافي التوريد', true),
          ('المستهدف', true),
          ('نسبة التحقيق', true),
          ('النصيب', true),
        ],
        keys: _regionKeys,
        rows: _regionRows,
        empty: _emptyState('مفيش مناطق', 'مفيش توريد في الفترة دي', 'cpfr_regions_empty'),
        row: (r) => DataRow(
          key: ValueKey('cpfr_region_${r.regionCode}'),
          onSelectChanged: (_) => _openRegion(r),
          cells: [
            TashilTableCells.text(r.label),
            TashilTableCells.money(r.actualValueEgp),
            r.expectedValueEgp > 0 ? TashilTableCells.money(r.expectedValueEgp) : _dash(),
            _pctCell(r.achievementPct),
            _pctCell(r.sharePct),
          ],
        ),
      );

  void _openRegion(RegionPerformanceModel r) {
    _openSheet(r.label, (theme, value) {
      Widget t(String v) => Text(v, style: value);
      return CpfrDetailsList(
        key: ValueKey('cpfr_region_details_${r.regionCode}'),
        lines: [
          ('الفترة', t(_periodLabel)),
          ('كود المنطقة', t(r.regionCode)),
          ('صافي التوريد', TashilMoneyText(r.actualValueEgp, style: value)),
          ('صافي التوريد (كرتونة)', t(cpfrQtyText(r.actualCases))),
          ('المستهدف', r.expectedValueEgp > 0 ? TashilMoneyText(r.expectedValueEgp, style: value) : t(cpfrNoValue)),
          ('نسبة التحقيق', t(cpfrPctText(r.achievementPct))),
          ('النصيب', t(cpfrPctText(r.sharePct))),
        ],
      );
    });
  }

  Widget _repsTable() => !_d.repDataAvailable && _data != null && !_isLoading
      ? TashilCard(
          key: const ValueKey('cpfr_reps_no_data'),
          child: TashilEmptyState(
            icon: Icons.groups_rounded,
            title: 'مفيش بيانات مندوبين',
            message: 'ملفات التوريد المرفوعة مفيهاش اسم مندوب لكل صف، فمفيش مندوبين نعرضهم. '
                'ارفع شيت توريد فيه عمود المندوب عشان الجدول ده يظهر.',
            action: widget.onOpenUpload == null
                ? null
                : TashilButtonGroup(
                    items: [
                      TashilButtonItem(
                        key: const ValueKey('cpfr_reps_no_data_upload'),
                        label: 'رفع البيانات',
                        icon: Icons.upload_rounded,
                        kind: TashilButtonKind.tonal,
                        onPressed: widget.onOpenUpload,
                      ),
                    ],
                  ),
          ),
        )
      : _repsTableData();

  Widget _repsTableData() => _table<SalesRepScorecardModel>(
        id: 'reps',
        title: 'المندوبين',
        semantics: 'جدول أداء المندوبين',
        headings: const [
          ('المندوب', false),
          ('المنطقة', false),
          ('عدد الفروع', true),
          ('صافي التوريد', true),
          ('المستهدف', true),
          ('نسبة التحقيق', true),
          ('قيمة المرتجعات', true),
          ('نسبة المرتجع', true),
        ],
        keys: _repKeys,
        rows: _repRows,
        empty: _emptyState('مفيش مندوبين', 'مفيش توريد مسجل بمندوب في الفترة دي', 'cpfr_reps_empty'),
        row: (r) => DataRow(
          key: ValueKey('cpfr_rep_${r.salesRep}'),
          onSelectChanged: (_) => _openRep(r),
          cells: [
            _nameCell(r.salesRep),
            TashilTableCells.text(r.regionLabel.isNotEmpty ? r.regionLabel : r.regionCode),
            TashilTableCells.number(cpfrIntText(r.servedBranchesCount)),
            TashilTableCells.money(r.actualValueEgp),
            r.expectedValueEgp > 0 ? TashilTableCells.money(r.expectedValueEgp) : _dash(),
            _pctCell(r.achievementPct),
            TashilTableCells.money(r.returnValueEgp),
            _rateCell(_repRate(r)),
          ],
        ),
      );

  void _openRep(SalesRepScorecardModel r) {
    _openSheet(r.salesRep, (theme, value) {
      Widget t(String v) => Text(v, style: value);
      Widget money(double v) => TashilMoneyText(v, style: value);
      return CpfrDetailsList(
        key: ValueKey('cpfr_rep_details_${r.salesRep}'),
        lines: [
          ('الفترة', t(_periodLabel)),
          ('المنطقة', t(r.regionLabel.isNotEmpty ? r.regionLabel : r.regionCode)),
          if (r.salesManager.isNotEmpty) ('مدير المبيعات', t(r.salesManager)),
          if (r.kaOfficer.isNotEmpty) ('مسؤول كبار العملاء', t(r.kaOfficer)),
          ('عدد الفروع', t(cpfrIntText(r.servedBranchesCount))),
          ('عدد الأصناف', t(cpfrIntText(r.activeSkusCount))),
          ('صافي التوريد', money(r.actualValueEgp)),
          ('المستهدف', r.expectedValueEgp > 0 ? money(r.expectedValueEgp) : t(cpfrNoValue)),
          ('نسبة التحقيق', t(cpfrPctText(r.achievementPct))),
          ('توريد العروض', money(r.promoValueEgp)),
          ('إجمالي التوريد', money(r.grossValueEgp)),
          ('قيمة المرتجعات', money(r.returnValueEgp)),
          ('نسبة المرتجع', _rateText(_repRate(r), theme)),
        ],
      );
    });
  }

  Widget _returnsTable() => _table<ReturnItemSummaryModel>(
        id: 'returns',
        title: 'أكتر الأصناف مرتجعات',
        semantics: 'جدول أكتر الأصناف مرتجعات',
        headings: const [
          ('الصنف', false),
          ('العلامة', false),
          ('المنطقة', false),
          ('قيمة المرتجعات', true),
          ('المرتجعات (كرتونة)', true),
          ('إجمالي التوريد', true),
          ('نسبة المرتجع', true),
        ],
        keys: _returnKeys,
        rows: _sorted('returns', _d.promoAndReturns.topReturnItems, _returnKeys),
        empty: _emptyState('مفيش مرتجعات', 'مفيش أصناف عليها مرتجعات في الفترة دي', 'cpfr_returns_empty'),
        row: (r) => DataRow(
          key: ValueKey('cpfr_return_${r.productKey}_${r.regionCode}'),
          onSelectChanged: (_) => _openReturn(r),
          cells: [
            _nameCell(r.itemName),
            _nameCell(r.brand),
            TashilTableCells.text(r.regionLabel.isNotEmpty ? r.regionLabel : r.regionCode),
            TashilTableCells.money(r.returnValueEgp),
            TashilTableCells.number(cpfrQtyText(r.returnCases)),
            TashilTableCells.money(r.grossValueEgp),
            _rateCell(_itemRate(r)),
          ],
        ),
      );

  void _openReturn(ReturnItemSummaryModel r) {
    _openSheet(r.itemName, (theme, value) {
      Widget t(String v) => Text(v, style: value);
      return CpfrDetailsList(
        key: ValueKey('cpfr_return_details_${r.productKey}_${r.regionCode}'),
        lines: [
          ('الفترة', t(_periodLabel)),
          ('العلامة التجارية', t(r.brand)),
          ('المنطقة', t(r.regionLabel.isNotEmpty ? r.regionLabel : r.regionCode)),
          if (_showFinancials && r.salesRep.isNotEmpty) ('المندوب', t(r.salesRep)),
          ('قيمة المرتجعات', TashilMoneyText(r.returnValueEgp, style: value)),
          ('المرتجعات (كرتونة)', t(cpfrQtyText(r.returnCases))),
          ('إجمالي التوريد', TashilMoneyText(r.grossValueEgp, style: value)),
          ('نسبة المرتجع', _rateText(_itemRate(r), theme)),
        ],
      );
    });
  }
}
