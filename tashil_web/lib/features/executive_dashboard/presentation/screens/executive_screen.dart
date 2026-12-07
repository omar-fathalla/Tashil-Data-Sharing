import 'package:tashil_web/core/widgets/app_icons.dart';
import 'package:flutter/material.dart';
import '../../../../core/layout/m3_content_boundary.dart';
import '../../../../core/network/api_client.dart';
import '../../data/executive_dashboard_repository.dart';
import '../../../../core/theme/m3_motion.dart';
import '../../../../core/widgets/m3_feedback.dart';
import '../widgets/bento_kpi_grid.dart';
import '../widgets/chain_share_pie.dart';
import '../widgets/monthly_summary_card.dart';
import '../widgets/pareto_category_section.dart';
import '../widgets/sellout_trend_chart.dart';
import '../widgets/market_share_section.dart';
import '../../../cpfr_replenishment/domain/cpfr_models.dart';
import '../../../../core/data/data_refresh_mixin.dart';
import '../../../../core/data/available_years.dart';
import 'package:tashil_web/core/design/tokens.dart';
import 'package:tashil_web/core/design/components/tashil_button_group.dart';
import 'package:tashil_web/core/design/components/tashil_card.dart';
import 'package:tashil_web/core/design/components/tashil_filter_chip_group.dart';
import 'package:tashil_web/core/design/components/tashil_states.dart';
import 'package:tashil_web/features/sell_out_analytics/presentation/widgets/chain_default_terms_note.dart';

/// ExecutiveScreen is the primary executive management overview.
class ExecutiveScreen extends StatefulWidget {
  final ApiClient apiClient;

  /// Optional injected repository (tests); defaults to one wrapping [apiClient].
  final ExecutiveDashboardRepository? repository;

  const ExecutiveScreen({
    super.key,
    required this.apiClient,
    this.repository,
  });

  /// The years list normally answers in well under a second; on a cold backend
  /// it can take its full 12 s timeout, so the KPI fetch waits at most this long.
  static const Duration yearsWait = Duration(seconds: 3);

  @override
  State<ExecutiveScreen> createState() => _ExecutiveScreenState();
}

class _ExecutiveScreenState extends State<ExecutiveScreen>
    with DataRefreshMixin<ExecutiveScreen> {
  @override
  void onBackendDataChanged() {
    _loadData();
  }

  String selectedPeriod = 'YTD';
  int selectedYear = AvailableYears.current.defaultYear;
  bool _yearTouched = false;
  int selectedMonth = 0;
  String selectedChain = 'all';
  bool isLoading = true;
  String? loadError;

  /// Period granularity for the Market Share overview: monthly | quarterly | yearly.
  String _periodMode = 'yearly';
  int _selectedQuarter = 1;
  CPFRDashboardModel? _cpfr;
  bool _cpfrLoading = false;
  String? _cpfrError;
  int _cpfrRequestId = 0;
  ExecutiveKPIsModel? kpis;
  late String _lastTenantId;
  String? _lastRole;
  String? _lastAssignedChain;
  int _loadRequestId = 0;
  late ExecutiveDashboardRepository _repo;

  /// Below-fold cards (trend / chain pie / Pareto) mount after the first KPI
  /// paint so the summary grid is interactive sooner on cold loads.
  bool _belowFoldReady = false;

  static const List<({int number, String nameAr})> _months = [
    (number: 0, nameAr: 'الكل'),
    (number: 1, nameAr: 'يناير'),
    (number: 2, nameAr: 'فبراير'),
    (number: 3, nameAr: 'مارس'),
    (number: 4, nameAr: 'أبريل'),
    (number: 5, nameAr: 'مايو'),
    (number: 6, nameAr: 'يونيو'),
    (number: 7, nameAr: 'يوليو'),
    (number: 8, nameAr: 'أغسطس'),
    (number: 9, nameAr: 'سبتمبر'),
    (number: 10, nameAr: 'أكتوبر'),
    (number: 11, nameAr: 'نوفمبر'),
    (number: 12, nameAr: 'ديسمبر'),
  ];

  List<int> get _years => AvailableYears.current.including(selectedYear);

  List<({String code, String shortName, String fullName})>
      get _availableChains {
    final list = <({String code, String shortName, String fullName})>[
      (code: 'all', shortName: 'All', fullName: 'كل السلاسل'),
    ];

    final items = (kpis?.availableChains.isNotEmpty == true)
        ? kpis!.availableChains
        : (kpis?.chainShares ?? const <ChainShareItem>[]);

    final seen = <String>{};
    for (final item in items) {
      final code = item.retailerChain.trim().toLowerCase();
      if (code.isEmpty ||
          code == 'all' ||
          code == 'nda_redacted' ||
          seen.contains(code)) {
        continue;
      }
      seen.add(code);

      final resolvedLabel = ChainSharePie.labelForChain(code);
      final fullName = (item.displayName.isNotEmpty &&
              item.displayName.toLowerCase() != code)
          ? item.displayName
          : resolvedLabel;

      String shortName;
      if (code == 'beet-elgomla' ||
          code == 'beet_elgomla' ||
          code == 'beet elgomla') {
        shortName = 'Beet El Gomla';
      } else if (code == 'gomla') {
        shortName = 'Gomla';
      } else if (code == 'fathalla') {
        shortName = 'Fathalla';
      } else if (code == 'carrefour') {
        shortName = 'Carrefour';
      } else if (code == 'spinneys') {
        shortName = 'Spinneys';
      } else if (code == 'metro') {
        shortName = 'Metro';
      } else if (code == 'seoudi') {
        shortName = 'Seoudi';
      } else if (code == 'kazyon') {
        shortName = 'Kazyon';
      } else {
        shortName = fullName.split('(').first.trim();
        if (shortName.isEmpty) shortName = code;
      }

      list.add((code: code, shortName: shortName, fullName: fullName));
    }

    return list;
  }

  @override
  void initState() {
    super.initState();
    _repo = widget.repository ?? ExecutiveDashboardRepository(widget.apiClient);
    _lastTenantId = widget.apiClient.tenantId;
    _lastRole = widget.apiClient.currentUser?.role;
    _lastAssignedChain = widget.apiClient.currentUser?.assignedChain;
    // Sync tenant custom retail chains in the background so custom display names are registered
    widget.apiClient.getRetailChains().then((_) {
      if (mounted) setState(() {});
    });
    // Resolve the data default year once, then load KPIs — avoids a cold
    // calendar-year fetch followed by a second fetch when years arrive.
    _bootstrap();
  }

  /// Loads [AvailableYears] (cached after first call) then kicks off the
  /// dashboard fetch with the correct default year. A slow years answer must
  /// not hold the whole dashboard on a bare progress bar: after
  /// [ExecutiveScreen.yearsWait]
  /// the KPIs load for the fallback year and are reloaded if the data default
  /// turns out to be a different year.
  Future<void> _bootstrap() async {
    final pending = AvailableYears.load(widget.apiClient);
    final years = await pending.timeout(ExecutiveScreen.yearsWait,
        onTimeout: () => AvailableYears.current);
    if (!mounted) return;
    if (!_yearTouched && years.defaultYear != selectedYear) {
      setState(() => selectedYear = years.defaultYear);
    } else {
      setState(() {});
    }
    await _loadData();
    final late = await pending;
    if (!mounted || _yearTouched || late.defaultYear == selectedYear) return;
    setState(() => selectedYear = late.defaultYear);
    await _loadData();
  }

  @override
  void didUpdateWidget(covariant ExecutiveScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.apiClient != widget.apiClient ||
        _lastTenantId != widget.apiClient.tenantId ||
        _lastRole != widget.apiClient.currentUser?.role ||
        _lastAssignedChain != widget.apiClient.currentUser?.assignedChain) {
      _lastTenantId = widget.apiClient.tenantId;
      _lastRole = widget.apiClient.currentUser?.role;
      _lastAssignedChain = widget.apiClient.currentUser?.assignedChain;
      _repo =
          widget.repository ?? ExecutiveDashboardRepository(widget.apiClient);
      _loadData();
    }
  }

  Future<void> _loadData() async {
    final requestId = ++_loadRequestId;
    String? startDate;
    String? endDate;
    if (_periodMode == 'quarterly') {
      // Explicit date range; 'MTD' only labels it (dates take precedence).
      selectedPeriod = 'MTD';
      final firstM = (_selectedQuarter - 1) * 3 + 1;
      final lastM = firstM + 2;
      final lastDay = DateTime(selectedYear, lastM + 1, 0).day;
      startDate = '$selectedYear-${firstM.toString().padLeft(2, '0')}-01';
      endDate =
          '$selectedYear-${lastM.toString().padLeft(2, '0')}-${lastDay.toString().padLeft(2, '0')}';
    } else if (selectedMonth == 0) {
      selectedPeriod = 'YTD';
      startDate = '$selectedYear-01-01';
      endDate = '$selectedYear-12-31';
    } else {
      selectedPeriod = 'MTD';
      final lastDay = DateTime(selectedYear, selectedMonth + 1, 0).day;
      final m = selectedMonth.toString().padLeft(2, '0');
      startDate = '$selectedYear-$m-01';
      endDate = '$selectedYear-$m-${lastDay.toString().padLeft(2, '0')}';
    }

    final effectiveChain = selectedChain == 'all' ? null : selectedChain;
    // Secondary fetches stay parallel with KPIs (warm cache / multi-request)
    // but never block first paint of the summary grid.
    _loadCpfr();
    _loadSellInMonthly();
    final cached = _repo.peekFresh(
          period: selectedPeriod,
          startDate: startDate,
          endDate: endDate,
          chain: effectiveChain,
        ) ??
        _repo.peekStale(
          period: selectedPeriod,
          startDate: startDate,
          endDate: endDate,
          chain: effectiveChain,
        );
    if (cached != null) {
      setState(() {
        kpis = cached;
        isLoading = false;
        _belowFoldReady = true;
      });
    } else if (kpis == null) {
      setState(() {
        isLoading = true;
        _belowFoldReady = false;
      });
    }

    final sw = Stopwatch()..start();
    final loaded = await _repo.loadKpis(
      period: selectedPeriod,
      startDate: startDate,
      endDate: endDate,
      chain: effectiveChain,
    );
    sw.stop();
    debugPrint(
        'Executive dashboard KPIs in ${sw.elapsedMilliseconds}ms '
        '(period=$selectedPeriod year=$selectedYear chain=${effectiveChain ?? 'all'})');
    if (!mounted || requestId != _loadRequestId) return;
    final error = loaded.errorOrNull;
    if (error != null) {
      setState(() {
        isLoading = false;
        loadError = error.toString();
      });
      debugPrint('Executive dashboard load failed: $error');
      if (ScaffoldMessenger.maybeOf(context) != null) {
        M3Feedback.showError(context, 'تعذّر تحميل المؤشرات. حاول مرة أخرى.');
      }
      return;
    }
    final result = loaded.valueOrNull!;
    setState(() {
      kpis = result;
      isLoading = false;
      loadError = null;
      // Defer heavy cards until after this frame so KPI cards paint first.
      _belowFoldReady = false;
      if (selectedChain != 'all') {
        final chains = _availableChains;
        if (chains.every(
            (c) => c.code.toLowerCase() != selectedChain.toLowerCase())) {
          selectedChain = 'all';
        }
      }
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || requestId != _loadRequestId) return;
      setState(() => _belowFoldReady = true);
    });
  }

  int _sellInMonthlyRequestId = 0;
  Map<String, Map<String, double>>? _sellInMonthly;

  /// Sell-In monthly totals per chain for the trend chart's second line. Failures only hide
  /// the Sell-In lines; the Sell-Out chart still renders.
  Future<void> _loadSellInMonthly() async {
    final id = ++_sellInMonthlyRequestId;
    try {
      final res = await widget.apiClient.getSellInMonthlyByChain(
        chain: selectedChain,
        year: selectedYear,
      );
      if (!mounted || id != _sellInMonthlyRequestId) return;
      setState(() => _sellInMonthly = res);
    } catch (_) {
      if (!mounted || id != _sellInMonthlyRequestId) return;
      setState(() => _sellInMonthly = null);
    }
  }

  Future<void> _loadCpfr() async {
    final id = ++_cpfrRequestId;
    setState(() {
      _cpfrLoading = true;
      _cpfrError = null;
    });
    try {
      final res = await widget.apiClient.fetchCPFRDashboard(
        chain: selectedChain,
        year: selectedYear,
      );
      if (!mounted || id != _cpfrRequestId) return;
      setState(() {
        _cpfr = res;
        _cpfrLoading = false;
      });
    } catch (e) {
      if (!mounted || id != _cpfrRequestId) return;
      setState(() {
        _cpfr = null;
        _cpfrLoading = false;
        _cpfrError = e.toString();
      });
    }
  }

  Set<int> get _periodMonths {
    if (_periodMode == 'quarterly') {
      final f = (_selectedQuarter - 1) * 3 + 1;
      return {f, f + 1, f + 2};
    }
    if (selectedMonth == 0) return {for (var m = 1; m <= 12; m++) m};
    return {selectedMonth};
  }

  Widget _buildPeriodControls(BuildContext context) {
    // M3: equal single-line segments ≥ 112dp (width from _segLabel), 40dp,
    // 48dp tap target, secondaryContainer selection + check.
    return Wrap(
      spacing: TashilSpacing.sm,
      runSpacing: TashilSpacing.sm,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        TashilConnectedButtonGroup<String>(
          key: const ValueKey('executive_period_segmented'),
          shape: TashilConnectedShape.pill,
          minSegmentWidth: 64.0,
          segments: const [
            TashilSegment(value: 'monthly', label: 'شهري'),
            TashilSegment(value: 'quarterly', label: 'ربع سنوي'),
            TashilSegment(value: 'yearly', label: 'سنوي'),
          ],
          selected: _periodMode,
          onChanged: (mode) {
            setState(() {
              _periodMode = mode;
              if (mode == 'yearly') selectedMonth = 0;
              if (mode == 'monthly' && selectedMonth == 0) selectedMonth = 1;
              if (mode == 'quarterly') selectedMonth = 0;
            });
            _loadData();
          },
        ),
        if (_periodMode == 'quarterly') ...[
          TashilConnectedButtonGroup<int>(
            key: const ValueKey('executive_quarter_segmented'),
            shape: TashilConnectedShape.pill,
            minSegmentWidth: 32.0,
            showCheckmark: false,
            segments: [
              for (var q = 1; q <= 4; q++)
                TashilSegment(value: q, label: 'Q$q'),
            ],
            selected: _selectedQuarter,
            onChanged: (q) {
              setState(() => _selectedQuarter = q);
              _loadData();
            },
          ),
        ],
      ],
    );
  }

  /// Arabic chain label for a chip («أسواق فتح الله (Fathalla Market)» →
  /// «أسواق فتح الله»).
  static String _chainChipLabel(({String code, String shortName, String fullName}) c) =>
      c.code == 'all'
          ? 'كل السلاسل'
          : ChainSharePie.splitBilingualLabel(c.fullName).ar;

  Widget _filterRow(ThemeData theme, String label, Widget control) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: theme.textTheme.labelLarge),
          TashilGap.sm,
          control,
        ],
      );

  Widget _buildChainFilter() {
    final chains = _availableChains;
    return TashilFilterChipGroup<String>(
      key: const ValueKey('executive_chain_dropdown'),
      singleSelect: true,
      options: [
        for (final c in chains)
          TashilChipOption(
            c.code,
            _chainChipLabel(c),
            semanticsIdentifier: 'executive-chain-${c.code}',
          ),
      ],
      selected: {
        chains.any((c) => c.code.toLowerCase() == selectedChain.toLowerCase())
            ? selectedChain.toLowerCase()
            : 'all',
      },
      onChanged: (s) {
        final chainCode = s.first;
        if (chainCode == selectedChain) return;
        setState(() => selectedChain = chainCode);
        _loadData();
      },
    );
  }

  /// Arabic tenant name for the header subtitle ("ادكو (Adeco)" → "ادكو").
  String _tenantNameAr() => ChainSharePie.splitBilingualLabel(
          ApiClient.getDisplayNameForTenant(widget.apiClient.tenantId))
      .ar;

  Widget _buildYearFilter() => TashilConnectedButtonGroup<int>(
        key: const ValueKey('executive_year_dropdown'),
        shape: TashilConnectedShape.pill,
        segments: [
          for (final y in _years) TashilSegment(value: y, label: '$y'),
        ],
        selected: selectedYear,
        onChanged: (y) {
          if (y == selectedYear) return;
          setState(() {
            selectedYear = y;
            _yearTouched = true;
          });
          _loadData();
        },
      );

  Widget _buildMonthFilter() => TashilFilterChipGroup<int>(
        key: const ValueKey('executive_month_dropdown'),
        singleSelect: true,
        options: [
          for (final m in _months)
            TashilChipOption(m.number, m.number == 0 ? 'كل الشهور' : m.nameAr),
        ],
        selected: {_periodMode == 'quarterly' ? -1 : selectedMonth},
        onChanged: (s) {
          final month = s.first;
          if (month == selectedMonth && _periodMode != 'quarterly') return;
          setState(() {
            selectedMonth = month;
            _periodMode = month == 0 ? 'yearly' : 'monthly';
          });
          _loadData();
        },
      );

  Widget _header(ThemeData theme) => Column(
        key: const ValueKey('executive_page_header'),
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('أداء المبيعات في سلاسل التجزئة',
              style: theme.textTheme.headlineSmall),
          TashilGap.xs,
          Text(
            'لوحة الأداء التنفيذية · ${_tenantNameAr()}',
            style: theme.textTheme.bodyMedium
                ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
          ),
        ],
      );

  /// Filters card: period, year, month and chain, one labelled row each.
  Widget _buildFilters(ThemeData theme) => TashilCard(
        key: const ValueKey('executive_header_controls'),
        padding: TashilInsets.allLg,
        child: Column(
          key: const ValueKey('executive_filter_group'),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _filterRow(theme, 'الفترة', _buildPeriodControls(context)),
            TashilGap.lg,
            _filterRow(theme, 'السنة', _buildYearFilter()),
            TashilGap.lg,
            _filterRow(theme, 'الشهر', _buildMonthFilter()),
            TashilGap.lg,
            _filterRow(theme, 'السلسلة', _buildChainFilter()),
          ],
        ),
      );

  void _retry() {
    setState(() => isLoading = true);
    _loadData();
  }

  @override
  Widget build(BuildContext context) {
    final isCompact = MediaQuery.sizeOf(context).width < 600;
    return SingleChildScrollView(
      padding: isCompact ? TashilInsets.allLg : TashilInsets.allXl,
      child: M3ContentBoundary(
        maxWidth: double.infinity,
        alignment: Alignment.topCenter,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.start,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _header(Theme.of(context)),
            TashilGap.xl,
            _buildFilters(Theme.of(context)),
            TashilGap.xl,

            M3FadeThroughSwitcher(
              duration: M3Motion.medium2,
              child: isLoading
                  ? const Padding(
                      key: ValueKey('exec_loading_state'),
                      padding: EdgeInsets.symmetric(vertical: TashilSpacing.xxl),
                      child: TashilLoadingState(message: 'جارٍ تحميل المؤشرات'),
                    )
                  : kpis != null
                      ? Column(
                          key: ValueKey(
                            'exec_kpis_${selectedPeriod}_${selectedYear}_${selectedMonth}_${selectedChain}_${kpis!.totalRevenue}',
                          ),
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            // Original top summary: the four KPI cards.
                            BentoKpiGrid(kpis: kpis!),
                            if (kpis!.monthlySummary != null &&
                                kpis!.monthlySummary!.narrativeAr
                                    .trim()
                                    .isNotEmpty) ...[
                              TashilGap.xl,
                              MonthlySummaryCard(
                                  summary: kpis!.monthlySummary!),
                            ],

                            TashilGap.xl,

                            if (_cpfr?.chainsWithoutDiscountProfile.isNotEmpty ?? false) ...[
                              ChainDefaultTermsNote(
                                chains: _cpfr!.chainsWithoutDiscountProfile,
                                singleChainView: selectedChain != 'all',
                              ),
                              TashilGap.xl,
                            ],

                            // Share per SKU / Category, then Sell In vs Sell Out.
                            MarketShareSection(
                              kpis: kpis!,
                              cpfr: _cpfr,
                              cpfrLoading: _cpfrLoading,
                              cpfrError: _cpfrError,
                              periodMonths: _periodMonths,
                              year: selectedYear,
                            ),

                            if (_belowFoldReady) ...[
                              // Full-width Monthly Sell-Out Trend Chart (100% width for all 12 months)
                              SelloutTrendChart(
                                trends: kpis!.dailyTrends,
                                sellInByChain: _sellInMonthly,
                              ),

                              TashilGap.xl,

                              // Chain Market Share section directly below the trend chart
                              ChainSharePie(chainShares: kpis!.chainShares),

                              TashilGap.xl,

                              // Category Contribution, Market Share vs Competitors & Pareto 80/20 Power SKUs
                              ParetoCategorySection(
                                categories: kpis!.categoryContributions,
                                paretoSkus: kpis!.paretoSkus,
                                supplierShares: kpis!.supplierShares,
                                totalMarketRevenue: kpis!.totalMarketRevenue,
                                tenantMarketSharePct:
                                    kpis!.tenantMarketSharePct,
                                competitorsCount: kpis!.competitorsCount,
                              ),
                            ] else
                              const Padding(
                                key: ValueKey('exec_below_fold_placeholder'),
                                padding: EdgeInsets.symmetric(
                                    vertical: TashilSpacing.xxl),
                                child: TashilLoadingState(linear: true),
                              ),
                          ],
                        )
                      : TashilCard(
                          key: const ValueKey('exec_error_state'),
                          child: loadError == null
                              ? TashilEmptyState(
                                  icon: AppIcons.insights,
                                  title: 'مفيش بيانات للفترة دي',
                                  message: 'جرّب سنة أو شهر أو سلسلة تانية.',
                                  action: FilledButton.tonalIcon(
                                    key: const ValueKey('exec_retry_button'),
                                    onPressed: _retry,
                                    icon: const Icon(AppIcons.refresh),
                                    label: const Text('تحديث'),
                                  ),
                                )
                              : TashilErrorState(
                                  key: const ValueKey('exec_retry_button'),
                                  title: 'تعذر تحميل المؤشرات',
                                  message: 'اتأكد من الاتصال وجرّب تاني.',
                                  onRetry: _retry,
                                ),
                        ),
            ),
          ],
        ),
      ),
    );
  }
}
