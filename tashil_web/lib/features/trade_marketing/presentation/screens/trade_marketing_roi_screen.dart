import 'dart:convert';

import 'package:flutter/material.dart';

import '../../../../core/data/available_years.dart';
import '../../../../core/data/data_refresh_mixin.dart';
import '../../../../core/design/components/tashil_banner.dart';
import '../../../../core/design/components/tashil_button_group.dart';
import '../../../../core/design/components/tashil_card.dart';
import '../../../../core/design/components/tashil_data_table.dart';
import '../../../../core/design/components/tashil_dialogs.dart';
import '../../../../core/design/components/tashil_filter_chip_group.dart';
import '../../../../core/design/components/tashil_kpi_card.dart';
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
import '../../../../core/utils/web_file_helper.dart';
import '../../../../core/widgets/m3_equal_height_grid.dart';
import '../../../../core/widgets/m3_feedback.dart';
import '../../../executive_dashboard/presentation/widgets/chain_share_pie.dart';
import '../../data/cached_trade_marketing_repository.dart';
import '../../data/trade_marketing_repository.dart';
import '../../domain/roi_lift.dart';
import '../../domain/trade_marketing_models.dart';

/// One chain the page can filter by or book an expense against.
class TmChainOption {
  const TmChainOption({required this.key, required this.name, required this.label});

  /// [normalizeTradeMarketingChain] of the chain, used to match expenses.
  final String key;

  /// Value saved as `chain_name` on a new expense.
  final String name;

  /// Arabic label shown to the user.
  final String label;
}

/// Arabic label for a stored chain name («Fathalla» → «أسواق فتح الله»).
String tmChainLabel(String chainName, [List<RetailChainModel> registered = const []]) {
  final key = normalizeTradeMarketingChain(chainName);
  for (final c in registered) {
    if (normalizeTradeMarketingChain(c.code) == key ||
        normalizeTradeMarketingChain(c.displayName) == key) {
      final label = ChainSharePie.splitBilingualLabel(c.displayName).ar;
      if (label.isNotEmpty) return label;
    }
  }
  final known = ChainSharePie.splitBilingualLabel(ChainSharePie.labelForChain(chainName)).ar;
  return known.isEmpty ? chainName : known;
}

/// Chains for the filters: the tenant's registered chains plus any chain that
/// already has expenses, without duplicates. Nothing is hard-coded.
List<TmChainOption> tmChainOptions(
  List<RetailChainModel> registered,
  Iterable<MarketingExpenseItem> expenses,
) {
  final out = <TmChainOption>[];
  final seen = <String>{};
  void add(String name) {
    final key = normalizeTradeMarketingChain(name);
    if (key.isEmpty || !seen.add(key)) return;
    out.add(TmChainOption(key: key, name: name.trim(), label: tmChainLabel(name, registered)));
  }

  for (final c in registered) {
    if (c.registered) add(c.code.isNotEmpty ? c.code : c.displayName);
  }
  for (final e in expenses) {
    add(e.chainName);
  }
  return out;
}

const _arabicMonths = <String>[
  'يناير', 'فبراير', 'مارس', 'أبريل', 'مايو', 'يونيو',
  'يوليو', 'أغسطس', 'سبتمبر', 'أكتوبر', 'نوفمبر', 'ديسمبر',
];

String _monthAr(int m) => m >= 1 && m <= 12 ? _arabicMonths[m - 1] : 'شهر $m';

/// Trade Marketing & ROI: promo spend per chain and month (floor rental,
/// ads, gifts, events) next to the Sell-Out it was meant to move, with a
/// seasonal (same month last year) baseline for the return.
class TradeMarketingRoiScreen extends StatefulWidget {
  final ApiClient apiClient;

  /// Optional data source (tests inject a fake). Defaults to the Cloud Run API.
  final TradeMarketingRepository? repository;

  const TradeMarketingRoiScreen({
    super.key,
    required this.apiClient,
    this.repository,
  });

  /// Section labels, in order.
  static const sectionLabels = <String>[
    'العائد ونمو المبيعات',
    'سجل المصروفات',
    'تحليل الأنشطة',
  ];

  @override
  State<TradeMarketingRoiScreen> createState() => _TradeMarketingRoiScreenState();
}

class _TradeMarketingRoiScreenState extends State<TradeMarketingRoiScreen>
    with DataRefreshMixin<TradeMarketingRoiScreen> {
  @override
  void onBackendDataChanged() => _reload();

  int _activeTab = 0;
  String _selectedChain = 'all';
  int _selectedYear = AvailableYears.current.defaultYear;
  bool _yearTouched = false;
  int _selectedMonth = 0;
  String _selectedCategoryId = 'all';
  String _searchQuery = '';
  final _searchController = TextEditingController();

  String _matrixSortColumn = 'month';
  bool _matrixSortAsc = true;
  String _ledgerSortColumn = 'amount';
  bool _ledgerSortAsc = false;

  List<MarketingExpenseItem> _expenses = [];
  List<RetailChainModel> _registeredChains = const [];

  /// Server sales baselines keyed by [tradeMarketingBaselineKey].
  final Map<String, TradeMarketingSalesBaseline> _baselines = {};
  bool _loading = false;
  bool _loadFailed = false;
  bool _uploading = false;
  late final TradeMarketingRepository _repo = widget.repository ??
      CachedTradeMarketingRepository(ApiTradeMarketingRepository(widget.apiClient), widget.apiClient);

  /// Roles the backend allows to write trade marketing expenses.
  static const Set<String> _writeRoles = {
    'super_admin',
    'vendor_admin',
    'admin',
    'national_sales_manager',
    'chain_kam',
    'executive',
  };

  bool get _canWrite {
    final role = widget.apiClient.currentUser?.role ?? '';
    return role.isEmpty || _writeRoles.contains(role);
  }

  String? get _kamChain {
    final user = widget.apiClient.currentUser;
    if (user?.role != 'chain_kam') return null;
    final c = user?.assignedChain?.trim() ?? '';
    return c.isEmpty ? null : c;
  }

  List<TmChainOption> get _chains {
    final all = tmChainOptions(_registeredChains, _expenses);
    final kam = _kamChain;
    if (kam == null) return all;
    final key = normalizeTradeMarketingChain(kam);
    final mine = all.where((c) => c.key == key).toList();
    return mine.isEmpty ? [TmChainOption(key: key, name: kam, label: tmChainLabel(kam, _registeredChains))] : mine;
  }

  List<int> get _years => AvailableYears.current.including(_selectedYear);

  @override
  void initState() {
    super.initState();
    final kam = _kamChain;
    if (kam != null) _selectedChain = normalizeTradeMarketingChain(kam);
    _reload();
    _loadChains();
    _loadYears();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadYears() async {
    final years = await AvailableYears.load(widget.apiClient);
    if (!mounted) return;
    setState(() {
      if (!_yearTouched) _selectedYear = years.defaultYear;
    });
  }

  Future<void> _loadChains() async {
    try {
      final chains = await widget.apiClient.getRetailChains();
      if (!mounted) return;
      setState(() => _registeredChains = chains);
    } catch (e) {
      debugPrint('Trade marketing chains failed: $e');
    }
  }

  static const String _templateCsvHeader =
      'year,month,chain_name,category,amount_egp,brand_name,campaign_title,vendor_or_agency,notes\n';

  void _downloadTemplate() {
    WebFileHelper.downloadFile(
      filename: 'trade_marketing_expenses_template.csv',
      bytes: [0xEF, 0xBB, 0xBF, ...utf8.encode(_templateCsvHeader)],
      mimeType: 'text/csv;charset=utf-8',
    );
  }

  Future<void> _pickAndUploadExpenses() async {
    if (_uploading || !_canWrite) return;
    final picked = await WebFileHelper.pickFile(accept: '.xlsx,.csv');
    if (picked == null || !mounted) return;
    final lower = picked.name.toLowerCase();
    if (!(lower.endsWith('.xlsx') || lower.endsWith('.csv'))) {
      M3Feedback.showError(context, 'نوع الملف مش مدعوم. اختار ملف ‎.xlsx أو ‎.csv');
      return;
    }
    setState(() => _uploading = true);
    try {
      final result = await _repo.uploadExpenses(picked.bytes, picked.name);
      if (!mounted) return;
      setState(() => _uploading = false);
      await _showUploadResultDialog(picked.name, result);
      if (mounted) await _reload();
    } catch (e) {
      debugPrint('Trade marketing upload failed: $e');
      if (!mounted) return;
      setState(() => _uploading = false);
      M3Feedback.showError(context, 'تعذر رفع الملف. اتأكد من الملف وجرّب تاني.');
    }
  }

  Future<void> _showUploadResultDialog(String filename, ExpenseUploadResult r) {
    return showTashilDialog<void>(
      context: context,
      builder: (ctx) {
        final theme = Theme.of(ctx);
        return KeyedSubtree(
          key: const ValueKey('dlg_expense_upload_result'),
          child: TashilDialog(
            title: 'نتيجة رفع المصروفات',
            icon: r.rejectedCount == 0 ? Icons.check_circle_rounded : Icons.warning_amber_rounded,
            iconColor: r.rejectedCount == 0 ? theme.colorScheme.primary : theme.colorScheme.error,
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(filename, style: theme.textTheme.bodySmall),
                TashilGap.md,
                Wrap(
                  spacing: TashilSpacing.sm,
                  runSpacing: TashilSpacing.sm,
                  children: [
                    TashilStatusTag(
                      key: const ValueKey('chip_upload_saved'),
                      label: 'تم الحفظ: ${r.savedCount}',
                      tone: TashilStatusTone.success,
                      icon: Icons.check_rounded,
                    ),
                    TashilStatusTag(
                      key: const ValueKey('chip_upload_rejected'),
                      label: 'مرفوض: ${r.rejectedCount}',
                      tone: r.rejectedCount == 0 ? TashilStatusTone.neutral : TashilStatusTone.error,
                      icon: Icons.block_rounded,
                    ),
                  ],
                ),
                if (r.rejectedReasons.isNotEmpty) ...[
                  TashilGap.md,
                  Text('الصفوف المرفوضة وأسبابها:', style: theme.textTheme.titleSmall),
                  TashilGap.sm,
                  for (final reason in r.rejectedReasons)
                    Padding(
                      padding: const EdgeInsets.only(bottom: TashilSpacing.xs),
                      child: Text(reason, style: theme.textTheme.bodyMedium),
                    ),
                ],
              ],
            ),
            actions: [
              FilledButton(
                key: const ValueKey('btn_close_upload_result'),
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('تم'),
              ),
            ],
          ),
        );
      },
    );
  }

  /// Loads expenses and ROI sales baselines from the server.
  Future<void> _reload() async {
    setState(() {
      _loading = true;
      _loadFailed = false;
    });
    try {
      final results = await Future.wait([_repo.listExpenses(), _repo.getRoi()]);
      if (!mounted) return;
      setState(() {
        _expenses = List<MarketingExpenseItem>.from(results[0] as List<MarketingExpenseItem>);
        _baselines.clear();
        for (final b in results[1] as List<TradeMarketingSalesBaseline>) {
          _baselines[tradeMarketingBaselineKey(b.year, b.month, b.chainName)] = b;
        }
        _loading = false;
      });
    } catch (e) {
      debugPrint('Trade marketing load failed: $e');
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadFailed = true;
      });
    }
  }

  Future<void> _reloadRoiOnly() async {
    try {
      final list = await _repo.getRoi();
      if (!mounted) return;
      setState(() {
        _baselines.clear();
        for (final b in list) {
          _baselines[tradeMarketingBaselineKey(b.year, b.month, b.chainName)] = b;
        }
      });
    } catch (e) {
      debugPrint('Trade marketing ROI reload failed: $e');
    }
  }

  /// Ensures a server baseline exists for a chain/month (used by the what-if simulator).
  Future<TradeMarketingSalesBaseline?> _ensureBaseline(String chain, int year, int month) async {
    final key = tradeMarketingBaselineKey(year, month, chain);
    if (_baselines.containsKey(key)) return _baselines[key];
    try {
      final list = await _repo.getRoi(year: year, month: month, chain: chain);
      for (final b in list) {
        _baselines[tradeMarketingBaselineKey(b.year, b.month, b.chainName)] = b;
      }
    } catch (e) {
      debugPrint('Trade marketing baseline failed: $e');
    }
    return _baselines[key];
  }

  /// Average historical ROMI from recorded campaigns, or null when none exist.
  /// Null must not fall back to a hardcoded multiple (owner rule).
  double? get _historicalRomi => averageHistoricalRomi(_monthlyRoiSummariesFor(_expenses));

  bool get _hasFilters =>
      (_kamChain == null && _selectedChain != 'all') ||
      _selectedMonth != 0 ||
      _selectedCategoryId != 'all' ||
      _searchQuery.trim().isNotEmpty ||
      (_yearTouched && _selectedYear != AvailableYears.current.defaultYear);

  void _clearFilters() {
    _searchController.clear();
    setState(() {
      if (_kamChain == null) _selectedChain = 'all';
      _selectedMonth = 0;
      _selectedCategoryId = 'all';
      _searchQuery = '';
      _selectedYear = AvailableYears.current.defaultYear;
      _yearTouched = false;
    });
  }

  List<MarketingExpenseItem> get _filteredExpenses {
    final q = _searchQuery.trim().toLowerCase();
    final list = _expenses.where((item) {
      if (_selectedChain != 'all' && normalizeTradeMarketingChain(item.chainName) != _selectedChain) {
        return false;
      }
      if (_selectedYear != 0 && item.year != _selectedYear) return false;
      if (_selectedMonth != 0 && item.month != _selectedMonth) return false;
      if (_selectedCategoryId != 'all' && item.category.id != _selectedCategoryId) return false;
      if (q.isNotEmpty) {
        final match = item.campaignTitle.toLowerCase().contains(q) ||
            item.brandName.toLowerCase().contains(q) ||
            item.vendorOrAgency.toLowerCase().contains(q) ||
            item.chainName.toLowerCase().contains(q) ||
            tmChainLabel(item.chainName, _registeredChains).contains(q) ||
            item.category.labelAr.contains(q);
        if (!match) return false;
      }
      return true;
    }).toList();

    list.sort((a, b) {
      final cmp = switch (_ledgerSortColumn) {
        'month' => (a.year * 100 + a.month).compareTo(b.year * 100 + b.month),
        'chain' => a.chainName.compareTo(b.chainName),
        'category' => a.category.labelAr.compareTo(b.category.labelAr),
        _ => a.amountEgp.compareTo(b.amountEgp),
      };
      return _ledgerSortAsc ? cmp : -cmp;
    });
    return list;
  }

  List<MonthlyChainRoiSummary> get _monthlyRoiSummaries => _monthlyRoiSummariesFor(_filteredExpenses);

  List<MonthlyChainRoiSummary> _monthlyRoiSummariesFor(List<MarketingExpenseItem> source) {
    final grouped = <String, List<MarketingExpenseItem>>{};
    for (final item in source) {
      final key = '${item.year}_${item.month}_${normalizeTradeMarketingChain(item.chainName)}';
      grouped.putIfAbsent(key, () => []).add(item);
    }

    final summaries = <MonthlyChainRoiSummary>[];
    for (final items in grouped.values) {
      final first = items.first;
      final totalSpend = items.fold<double>(0.0, (sum, e) => sum + e.amountEgp);
      final baseline = _baselines[tradeMarketingBaselineKey(first.year, first.month, first.chainName)];
      summaries.add(
        MonthlyChainRoiSummary(
          year: first.year,
          month: first.month,
          chainName: first.chainName,
          marketingSpendEgp: totalSpend,
          activitiesCount: items.length,
          expenses: items,
          currentMonthSalesEgp: baseline?.currentMonthSalesEgp ?? 0.0,
          previousMonthSalesEgp: baseline?.previousMonthSalesEgp ?? 0.0,
          lastYearSameMonthSalesEgp: baseline?.lastYearSameMonthSalesEgp ?? 0.0,
          currentMonthSellInEgp: baseline?.currentMonthSellInEgp ?? 0.0,
          lift: baseline?.lift,
        ),
      );
    }

    summaries.sort((a, b) {
      var cmp = switch (_matrixSortColumn) {
        'spend' => a.marketingSpendEgp.compareTo(b.marketingSpendEgp),
        'sales' => a.currentMonthSalesEgp.compareTo(b.currentMonthSalesEgp),
        'mom' => a.momGrowthPct.compareTo(b.momGrowthPct),
        'yoy' => a.yoyGrowthPct.compareTo(b.yoyGrowthPct),
        'roi' => (a.romiMultiple ?? double.negativeInfinity)
            .compareTo(b.romiMultiple ?? double.negativeInfinity),
        _ => (a.year * 100 + a.month).compareTo(b.year * 100 + b.month),
      };
      if (cmp == 0) cmp = a.chainName.compareTo(b.chainName);
      return _matrixSortAsc ? cmp : -cmp;
    });
    return summaries;
  }

  String _chainName(String raw) => tmChainLabel(raw, _registeredChains);

  static String _money(double v) => CurrencyFormatter.formatCompactEGP(v);

  static String _itemsCount(int n) => arabicCount(n,
      one: 'بند ترويجي واحد', two: 'بندان ترويجيان', few: 'بنود ترويجية', many: 'بندًا ترويجيًا', hundred: 'بند ترويجي');

  /// Short verdict label for the status tag + its description (display
  /// only; the verdict itself comes from the model unchanged).
  static (String, String) verdictParts(String verdictAr) {
    switch (verdictAr) {
      case 'عائد ممتاز ونمو قياسي':
        return ('ممتاز', 'عائد ممتاز ونمو قياسي');
      case 'حملة ناجحة ونمو إيجابي':
        return ('ناجحة', 'نمو إيجابي');
      case 'نمو متوسط - يحتاج تحسين':
        return ('متوسط', 'يحتاج تحسين');
      case 'عائد ضعيف / مراجعة التكلفة':
        return ('ضعيف', 'راجع التكلفة');
      case 'بدون إنفاق ترويجي':
        return ('بدون إنفاق', 'مفيش إنفاق ترويجي');
      case 'لا يمكن حساب العائد':
      case 'لا توجد بيانات للعام السابق':
        return ('غير محسوب', kRoiNoLastYearAr);
    }
    return (verdictAr, '');
  }

  static TashilStatusTone verdictTone(String verdictAr) => switch (verdictParts(verdictAr).$1) {
        'ممتاز' || 'ناجحة' => TashilStatusTone.success,
        'متوسط' => TashilStatusTone.warning,
        'ضعيف' => TashilStatusTone.error,
        _ => TashilStatusTone.neutral,
      };

  // ---------------------------------------------------------------------------
  // Add / edit expense
  // ---------------------------------------------------------------------------

  Future<void> _openAddOrEditExpenseDialog({MarketingExpenseItem? existing}) async {
    final chains = _chains;
    String? chain = existing != null
        ? normalizeTradeMarketingChain(existing.chainName)
        : (_selectedChain != 'all' ? _selectedChain : (chains.length == 1 ? chains.first.key : null));
    var year = existing?.year ?? (_selectedYear != 0 ? _selectedYear : AvailableYears.current.defaultYear);
    int? month = existing?.month ?? (_selectedMonth != 0 ? _selectedMonth : null);
    var category = existing?.category ??
        (_selectedCategoryId != 'all'
            ? MarketingExpenseCategory.fromId(_selectedCategoryId)
            : MarketingExpenseCategory.floorRental);
    final years = AvailableYears.current.including(year);

    final titleCtrl = TextEditingController(text: existing?.campaignTitle ?? '');
    final brandCtrl = TextEditingController(text: existing?.brandName ?? '');
    final vendorCtrl = TextEditingController(text: existing?.vendorOrAgency ?? '');
    final amountCtrl = TextEditingController(text: existing != null ? existing.amountEgp.toStringAsFixed(0) : '');
    final notesCtrl = TextEditingController(text: existing?.notes ?? '');
    final formKey = GlobalKey<FormState>();

    Future<bool> submit() async {
      final parsedAmount = double.tryParse(amountCtrl.text.replaceAll(',', '').trim()) ?? 0.0;
      final option = chains.firstWhere(
        (c) => c.key == chain,
        orElse: () => TmChainOption(key: chain ?? '', name: existing?.chainName ?? '', label: ''),
      );
      final chainName = existing != null && normalizeTradeMarketingChain(existing.chainName) == chain
          ? existing.chainName
          : option.name;
      final title = titleCtrl.text.trim().isEmpty
          ? '${category.labelAr} - ${_chainName(chainName)} (${_monthAr(month!)})'
          : titleCtrl.text.trim();
      final newItem = MarketingExpenseItem(
        id: existing?.id ?? 'EXP-${DateTime.now().millisecondsSinceEpoch}',
        year: year,
        month: month!,
        chainName: chainName,
        category: category,
        brandName: brandCtrl.text.trim(),
        campaignTitle: title,
        vendorOrAgency: vendorCtrl.text.trim(),
        amountEgp: parsedAmount,
        notes: notesCtrl.text.trim(),
        createdAt: existing?.createdAt ?? DateTime.now(),
      );
      final MarketingExpenseItem saved;
      try {
        saved = await _repo.saveExpense(newItem, isNew: existing == null);
      } catch (e) {
        debugPrint('Trade marketing save failed: $e');
        if (mounted) M3Feedback.showWarning(context, 'تعذر حفظ المصروف. جرّب تاني.');
        return false;
      }
      if (!mounted) return true;
      setState(() {
        if (existing != null) {
          final idx = _expenses.indexWhere((e) => e.id == existing.id);
          if (idx != -1) _expenses[idx] = saved;
        } else {
          _expenses.insert(0, saved);
        }
      });
      _reloadRoiOnly();
      M3Feedback.showSuccess(
        context,
        existing == null
            ? 'اتضاف المصروف (${CurrencyFormatter.formatEGP(parsedAmount)}) على ${_chainName(chainName)} لشهر ${_monthAr(month!)}'
            : 'اتعدّل المصروف واتحسب العائد من جديد',
      );
      return true;
    }

    await TashilFormDialog.show(
      context,
      title: existing == null ? 'إضافة مصروف تسويقي' : 'تعديل المصروف التسويقي',
      submitLabel: existing == null ? 'حفظ المصروف' : 'تحديث المصروف',
      formKey: formKey,
      onSubmit: submit,
      form: StatefulBuilder(
        builder: (ctx, setDialogState) {
          final theme = Theme.of(ctx);
          Widget label(String text) => Padding(
                padding: const EdgeInsets.only(bottom: TashilSpacing.sm),
                child: Text(text, style: theme.textTheme.labelLarge),
              );
          Widget errorText(String? error) => error == null
              ? const SizedBox.shrink()
              : Padding(
                  padding: const EdgeInsets.only(top: TashilSpacing.xs),
                  child: Text(error,
                      style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.error)),
                );
          return Form(
            key: formKey,
            child: Column(
              key: const ValueKey('tm_expense_form'),
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                FormField<String>(
                  initialValue: chain,
                  validator: (_) => chain == null ? 'اختار السلسلة' : null,
                  builder: (field) => Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      label('السلسلة *'),
                      if (chains.isEmpty)
                        Text('مفيش سلاسل مسجلة. سجّل السلسلة الأول من صفحة الرفع.',
                            style: theme.textTheme.bodyMedium)
                      else
                        TashilFilterChipGroup<String>(
                          key: const ValueKey('tm_expense_chain'),
                          singleSelect: true,
                          options: [for (final c in chains) TashilChipOption(c.key, c.label)],
                          selected: {if (chain != null) chain!},
                          onChanged: (s) {
                            setDialogState(() => chain = s.first);
                            field.didChange(s.first);
                          },
                        ),
                      errorText(field.errorText),
                    ],
                  ),
                ),
                TashilGap.lg,
                label('السنة'),
                TashilConnectedButtonGroup<int>(
                  key: const ValueKey('tm_expense_year'),
                  shape: TashilConnectedShape.pill,
                  segments: [for (final y in years) TashilSegment(value: y, label: '$y')],
                  selected: year,
                  onChanged: (y) => setDialogState(() => year = y),
                ),
                TashilGap.lg,
                FormField<int>(
                  initialValue: month,
                  validator: (_) => month == null ? 'اختار الشهر' : null,
                  builder: (field) => Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      label('الشهر *'),
                      TashilFilterChipGroup<int>(
                        key: const ValueKey('tm_expense_month'),
                        singleSelect: true,
                        options: [for (var m = 1; m <= 12; m++) TashilChipOption(m, _monthAr(m))],
                        selected: {if (month != null) month!},
                        onChanged: (s) {
                          setDialogState(() => month = s.first);
                          field.didChange(s.first);
                        },
                      ),
                      errorText(field.errorText),
                    ],
                  ),
                ),
                TashilGap.lg,
                label('نوع المصروف'),
                TashilFilterChipGroup<MarketingExpenseCategory>(
                  key: const ValueKey('tm_expense_category'),
                  singleSelect: true,
                  options: [
                    for (final c in MarketingExpenseCategory.values) TashilChipOption(c, c.labelAr, icon: c.icon),
                  ],
                  selected: {category},
                  onChanged: (s) => setDialogState(() => category = s.first),
                ),
                TashilGap.lg,
                TashilTextField(
                  label: 'قيمة المصروف (ج.م)',
                  required: true,
                  controller: amountCtrl,
                  hint: 'مثال: 100000',
                  normalizeDigits: true,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  validator: (v) {
                    final parsed = double.tryParse((v ?? '').replaceAll(',', '').trim()) ?? 0;
                    return parsed <= 0 ? 'اكتب مبلغ أكبر من صفر' : null;
                  },
                  semanticsIdentifier: 'tm-expense-amount',
                ),
                TashilGap.lg,
                TashilTextField(label: 'البراند', controller: brandCtrl, hint: 'اختياري'),
                TashilGap.lg,
                TashilTextField(
                  label: 'وصف الحملة أو النشاط',
                  controller: titleCtrl,
                  hint: 'مثال: تأجير فلورات عرض رئيسية + هدايا',
                ),
                TashilGap.lg,
                TashilTextField(label: 'جهة التعاقد أو شركة الدعاية', controller: vendorCtrl, hint: 'اختياري'),
                TashilGap.lg,
                TashilTextField(label: 'ملاحظات', controller: notesCtrl, maxLines: 2, hint: 'مثال: الفروع المستهدفة'),
              ],
            ),
          );
        },
      ),
    );
  }

  Future<void> _deleteExpense(MarketingExpenseItem item) async {
    final ok = await showTashilConfirmDialog(
      context,
      title: 'حذف المصروف',
      message: 'هيتحذف «${item.campaignTitle}» (${CurrencyFormatter.formatEGP(item.amountEgp)}) ويتحسب العائد من غيره.',
      confirmLabel: 'حذف المصروف',
      danger: true,
      confirmKey: const ValueKey('tm_confirm_delete'),
    );
    if (ok != true || !mounted) return;
    try {
      await _repo.deleteExpense(item.id);
    } catch (e) {
      debugPrint('Trade marketing delete failed: $e');
      if (mounted) M3Feedback.showWarning(context, 'تعذر حذف المصروف. جرّب تاني.');
      return;
    }
    if (!mounted) return;
    setState(() => _expenses.removeWhere((e) => e.id == item.id));
    _reloadRoiOnly();
    M3Feedback.showInfo(context, 'اتحذف المصروف واتحسب العائد من جديد');
  }

  // ---------------------------------------------------------------------------
  // ROI simulator
  // ---------------------------------------------------------------------------

  void _openRoiSimulatorDialog() {
    final chains = _chains;
    String? simChain = _selectedChain != 'all' ? _selectedChain : (chains.length == 1 ? chains.first.key : null);
    var simMonth = _selectedMonth != 0 ? _selectedMonth : DateTime.now().month;
    final simYear = _selectedYear != 0 ? _selectedYear : AvailableYears.current.defaultYear;
    final requested = <String>{};
    final historicalRomi = _historicalRomi;
    double proposedBudget = 0;
    final budgetCtrl = TextEditingController();

    showTashilDialog<void>(
      context: context,
      builder: (dialogCtx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          final theme = Theme.of(ctx);
          final option = chains.where((c) => c.key == simChain).firstOrNull;
          final chainName = option?.name ?? simChain ?? '';
          TradeMarketingSalesBaseline? baseline;
          if (simChain != null) {
            final simKey = tradeMarketingBaselineKey(simYear, simMonth, chainName);
            baseline = _baselines[simKey];
            if (baseline == null && requested.add(simKey)) {
              _ensureBaseline(chainName, simYear, simMonth).then((_) {
                if (dialogCtx.mounted) setDialogState(() {});
              });
            }
          }
          final prevSales = baseline?.previousMonthSalesEgp ?? 0.0;
          final lastYearSales = baseline?.lastYearSameMonthSalesEgp ?? 0.0;
          final simLift = baseline?.lift ??
              computeRoiLift(
                currentSalesEgp: baseline?.currentMonthSalesEgp ?? 0.0,
                lastYearSameMonthSalesEgp: lastYearSales,
                marketingSpendEgp: 0,
                target: RoiMonthKey(simYear, simMonth),
              );
          final projection = RoiSimulatorProjection(
            historicalRomi: historicalRomi,
            baselineSalesEgp: simLift.baselineSalesEgp,
            previousMonthSalesEgp: prevSales,
            lastYearSalesEgp: lastYearSales,
            budgetEgp: proposedBudget,
          );
          String moneyOrDash(double? v) => v == null ? '—' : CurrencyFormatter.formatEGP(v, isolate: true);
          String liftAndPct(double? lift, double? pct) {
            if (lift == null) return '—';
            final amt = CurrencyFormatter.formatEGP(lift, isolate: true);
            return pct == null ? amt : '$amt (${CurrencyFormatter.formatSignedPct(pct)})';
          }

          final rows = <(String, String)>[
            ('مبيعات الأساس من غير حملة', simLift.available ? moneyOrDash(simLift.baselineSalesEgp) : '—'),
            ('مبيعات الشهر السابق', prevSales > 0 ? moneyOrDash(prevSales) : '—'),
            ('مبيعات نفس الشهر السنة اللي فاتت', lastYearSales > 0 ? moneyOrDash(lastYearSales) : kRoiNoLastYearAr),
            ('المبيعات المتوقعة بعد الحملة', moneyOrDash(projection.projectedSalesEgp)),
            ('الزيادة المتوقعة عن الأساس', liftAndPct(projection.projectedLiftEgp, projection.liftVsBaselinePct)),
            ('الزيادة المتوقعة عن الشهر السابق', liftAndPct(projection.momLiftEgp, projection.momGrowthPct)),
            (
              'الزيادة المتوقعة عن السنة اللي فاتت',
              !projection.hasHistoricalRomi
                  ? '—'
                  : (lastYearSales > 0 ? liftAndPct(projection.yoyLiftEgp, projection.yoyGrowthPct) : kRoiNoLastYearAr),
            ),
            (
              'العائد لكل 1 جنيه تسويق',
              projection.romiMultiple == null
                  ? '—'
                  : 'كل 1 ج.م بيحقق ${projection.romiMultiple!.toStringAsFixed(2)} ج.م مبيعات زيادة',
            ),
          ];

          return KeyedSubtree(
            key: const ValueKey('dlg_roi_simulator'),
            child: TashilDialog(
              title: 'محاكي العائد التسويقي',
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'جرّب ميزانية الشهر الجاي وشوف أثرها المتوقع على المبيعات، بناءً على عائد الحملات اللي فاتت.',
                    style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                  ),
                  TashilGap.lg,
                  Text('السلسلة', style: theme.textTheme.labelLarge),
                  TashilGap.sm,
                  if (chains.isEmpty)
                    Text('مفيش سلاسل مسجلة.', style: theme.textTheme.bodyMedium)
                  else
                    TashilFilterChipGroup<String>(
                      key: const ValueKey('tm_sim_chain'),
                      singleSelect: true,
                      options: [for (final c in chains) TashilChipOption(c.key, c.label)],
                      selected: {if (simChain != null) simChain!},
                      onChanged: (s) => setDialogState(() => simChain = s.first),
                    ),
                  TashilGap.lg,
                  Text('الشهر', style: theme.textTheme.labelLarge),
                  TashilGap.sm,
                  TashilFilterChipGroup<int>(
                    key: const ValueKey('tm_sim_month'),
                    singleSelect: true,
                    options: [for (var m = 1; m <= 12; m++) TashilChipOption(m, _monthAr(m))],
                    selected: {simMonth},
                    onChanged: (s) => setDialogState(() => simMonth = s.first),
                  ),
                  TashilGap.lg,
                  TashilTextField(
                    label: 'الميزانية المقترحة للشهر (ج.م)',
                    controller: budgetCtrl,
                    hint: 'مثال: 100000',
                    normalizeDigits: true,
                    keyboardType: TextInputType.number,
                    semanticsIdentifier: 'tm-sim-budget',
                    onChanged: (val) {
                      final parsed = double.tryParse(val.replaceAll(',', '').trim());
                      setDialogState(() => proposedBudget = parsed != null && parsed >= 0 ? parsed : 0);
                    },
                  ),
                  TashilGap.lg,
                  if (!projection.hasHistoricalRomi)
                    const TashilBanner(
                      key: ValueKey('roi_sim_no_campaigns'),
                      tone: TashilStatusTone.info,
                      message: 'مفيش حملات سابقة نحسب منها العائد، فالتوقع مش متاح لسه.',
                    )
                  else if (simChain == null)
                    const TashilBanner(tone: TashilStatusTone.info, message: 'اختار السلسلة عشان نحسب التوقع.')
                  else if (proposedBudget <= 0)
                    const TashilBanner(tone: TashilStatusTone.info, message: 'اكتب الميزانية عشان تشوف التوقع.'),
                  if (simChain != null) ...[
                    TashilGap.md,
                    Text(simLift.methodAr,
                        style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
                    TashilGap.md,
                    _DetailsList(lines: [for (final (l, v) in rows) (l, Text(v, textAlign: TextAlign.end))]),
                  ],
                ],
              ),
              actions: [
                TextButton(onPressed: () => Navigator.of(dialogCtx).pop(), child: const Text('إغلاق')),
              ],
            ),
          );
        },
      ),
    ).whenComplete(budgetCtrl.dispose);
  }

  // ---------------------------------------------------------------------------
  // Campaign detail (side sheet)
  // ---------------------------------------------------------------------------

  void _openCampaignDetails(MonthlyChainRoiSummary s) {
    final chain = _chainName(s.chainName);
    showTashilSideSheet<void>(
      context: context,
      title: '$chain · ${_monthAr(s.month)} ${s.year}',
      builder: (ctx) {
        final theme = Theme.of(ctx);
        final value = theme.textTheme.bodyLarge;
        Text t(String v) => Text(v, style: value, textAlign: TextAlign.end);
        final (verdictShort, _) = verdictParts(s.verdictAr);
        return Column(
          key: ValueKey('tm_campaign_${s.year}_${s.month}_${normalizeTradeMarketingChain(s.chainName)}'),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _DetailsList(lines: [
              ('التقييم', TashilStatusTag(label: verdictShort, tone: verdictTone(s.verdictAr))),
              ('المصروف في الشهر', t(CurrencyFormatter.formatEGP(s.marketingSpendEgp))),
              ('عدد البنود', t(_itemsCount(s.activitiesCount))),
              ('مبيعات الشهر', t(CurrencyFormatter.formatEGP(s.currentMonthSalesEgp))),
              ('نسبة الصرف من المبيعات', t('${s.spendToSalesRatioPct.toStringAsFixed(1)}%')),
              ('مبيعات الأساس من غير حملة',
                  t(s.hasBaseline ? CurrencyFormatter.formatEGP(s.baselineSalesEgp!) : '—')),
              (
                'الزيادة عن الأساس',
                t(s.hasBaseline
                    ? '${(s.incrementalLiftEgp ?? 0) >= 0 ? '+' : ''}${CurrencyFormatter.formatEGP(s.incrementalLiftEgp!)}'
                    : '—'),
              ),
              (
                'العائد',
                t(s.romiMultiple != null ? '${s.romiMultiple!.toStringAsFixed(2)}x' : '—'),
              ),
              (
                'النمو عن الشهر السابق',
                t(s.hasMoM
                    ? '${CurrencyFormatter.formatSignedPct(s.momGrowthPct)} (${CurrencyFormatter.formatEGP(s.momLiftEgp)})'
                    : '—'),
              ),
              (
                'النمو عن السنة اللي فاتت',
                t(s.hasYoY
                    ? '${CurrencyFormatter.formatSignedPct(s.yoyGrowthPct)} (${CurrencyFormatter.formatEGP(s.yoyLiftEgp)})'
                    : kRoiNoLastYearAr),
              ),
            ]),
            Text(
              s.hasBaseline ? s.baselineMethodAr : (s.lift.unavailableMessageAr ?? kRoiBaselineUnavailableAr),
              style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
            TashilGap.xl,
            Text('بنود المصروفات في الشهر (${s.expenses.length})', style: theme.textTheme.titleSmall),
            TashilGap.md,
            for (final exp in s.expenses) ...[
              TashilCard(
                padding: TashilInsets.allMd,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(exp.category.icon, size: 20, color: theme.colorScheme.onSurfaceVariant),
                    TashilGap.hMd,
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(exp.campaignTitle, style: theme.textTheme.titleSmall),
                          TashilGap.xs,
                          Text(
                            [
                              exp.category.labelAr,
                              if (exp.brandName.isNotEmpty) 'البراند: ${exp.brandName}',
                              if (exp.vendorOrAgency.isNotEmpty) 'الجهة: ${exp.vendorOrAgency}',
                            ].join(' • '),
                            style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                          ),
                        ],
                      ),
                    ),
                    TashilGap.hMd,
                    Text(CurrencyFormatter.formatEGP(exp.amountEgp), style: theme.textTheme.titleSmall),
                  ],
                ),
              ),
              TashilGap.sm,
            ],
          ],
        );
      },
    );
  }

  // ---------------------------------------------------------------------------
  // Export / print
  // ---------------------------------------------------------------------------

  void _exportCsvReport() {
    final summaries = _monthlyRoiSummaries;
    final headers = [
      'السنة',
      'الشهر',
      'السلسلة',
      'عدد البنود',
      'المصروف التسويقي (ج.م)',
      'مبيعات الشهر السابق (ج.م)',
      'مبيعات شهر الحملة (ج.م)',
      'مبيعات الأساس (ج.م)',
      'الزيادة عن الأساس (ج.م)',
      'الزيادة عن الأساس (%)',
      'طريقة حساب الأساس',
      'الزيادة عن الشهر السابق (ج.م)',
      'النمو عن الشهر السابق (%)',
      'مبيعات نفس الشهر السنة اللي فاتت (ج.م)',
      'الزيادة عن السنة اللي فاتت (ج.م)',
      'النمو عن السنة اللي فاتت (%)',
      'نسبة الصرف من المبيعات (%)',
      'العائد (x)',
      'صافي العائد (%)',
      'التقييم',
    ];
    final rows = summaries.map((s) {
      return [
        s.year,
        _monthAr(s.month),
        _chainName(s.chainName),
        s.activitiesCount,
        s.marketingSpendEgp.toStringAsFixed(0),
        s.previousMonthSalesEgp.toStringAsFixed(0),
        s.currentMonthSalesEgp.toStringAsFixed(0),
        s.hasBaseline ? s.baselineSalesEgp!.toStringAsFixed(0) : '—',
        s.hasBaseline ? s.incrementalLiftEgp!.toStringAsFixed(0) : '—',
        s.hasBaseline && s.liftVsBaselinePct != null ? '${s.liftVsBaselinePct!.toStringAsFixed(1)}%' : '—',
        s.baselineMethodAr,
        s.momLiftEgp.toStringAsFixed(0),
        '${s.momGrowthPct.toStringAsFixed(1)}%',
        s.lastYearSameMonthSalesEgp.toStringAsFixed(0),
        s.hasYoY ? s.yoyLiftEgp.toStringAsFixed(0) : '—',
        s.hasYoY ? '${s.yoyGrowthPct.toStringAsFixed(1)}%' : '—',
        '${s.spendToSalesRatioPct.toStringAsFixed(1)}%',
        s.romiMultiple != null ? s.romiMultiple!.toStringAsFixed(2) : '—',
        s.netRoiPct != null ? '${s.netRoiPct!.toStringAsFixed(0)}%' : '—',
        s.verdictAr,
      ];
    }).toList();
    final csv = ExcelExportService.generateCsv(headers: headers, rows: rows);
    ExcelExportService.downloadCsv('trade_marketing_roi.csv', csv);
    M3Feedback.showSuccess(context, 'اتصدّر تقرير العائد (${rows.length} صف، CSV)');
  }

  void _printReport() {
    final summaries = _monthlyRoiSummaries;
    final totalSpend = summaries.fold<double>(0.0, (s, e) => s + e.marketingSpendEgp);
    final totalMomLift = summaries.fold<double>(0.0, (s, e) => s + e.momLiftEgp);
    final headers = [
      'الشهر والسنة',
      'السلسلة',
      'المصروف التسويقي',
      'مبيعات الشهر السابق',
      'مبيعات شهر الحملة',
      'مبيعات الأساس',
      'الزيادة عن الأساس',
      'النمو عن الشهر السابق',
      'النمو عن السنة اللي فاتت',
      'العائد',
      'التقييم',
    ];
    final rows = summaries.map((s) {
      return [
        '${_monthAr(s.month)} ${s.year}',
        _chainName(s.chainName),
        CurrencyFormatter.formatEGP(s.marketingSpendEgp),
        CurrencyFormatter.formatEGP(s.previousMonthSalesEgp),
        CurrencyFormatter.formatEGP(s.currentMonthSalesEgp),
        s.hasBaseline ? CurrencyFormatter.formatEGP(s.baselineSalesEgp!) : '—',
        s.hasBaseline ? CurrencyFormatter.formatEGP(s.incrementalLiftEgp!) : '—',
        '${s.momGrowthPct >= 0 ? '+' : ''}${s.momGrowthPct.toStringAsFixed(1)}%',
        s.hasYoY ? '${s.yoyGrowthPct >= 0 ? '+' : ''}${s.yoyGrowthPct.toStringAsFixed(1)}%' : '—',
        s.romiMultiple != null ? '${s.romiMultiple!.toStringAsFixed(2)}x' : '—',
        s.verdictAr,
      ];
    }).toList();
    final htmlContent = ExcelExportService.generatePrintableReport(
      title: 'تقرير العائد على المصروفات التسويقية',
      headers: headers,
      rows: rows,
      metadata: {
        'إجمالي الإنفاق التسويقي': CurrencyFormatter.formatEGP(totalSpend),
        'إجمالي النمو عن الشهر السابق': CurrencyFormatter.formatEGP(totalMomLift),
      },
    );
    ExcelExportService.downloadHtml('trade_marketing_roi_report.html', htmlContent);
    M3Feedback.showInfo(context, 'اتجهز التقرير للطباعة');
  }

  // ---------------------------------------------------------------------------
  // Build
  // ---------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final summaries = _monthlyRoiSummaries;
    final expenses = _filteredExpenses;
    final margin = TashilLayout.of(context).margin;

    return Scaffold(
      backgroundColor: theme.colorScheme.surface,
      body: SingleChildScrollView(
        padding: EdgeInsets.all(margin),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _header(theme),
            if (_loading || _uploading) ...[
              TashilGap.md,
              const TashilLoadingState(linear: true),
            ],
            if (_loadFailed) ...[
              TashilGap.lg,
              TashilBanner(
                key: const ValueKey('tm_load_error'),
                tone: TashilStatusTone.error,
                title: 'تعذر تحميل بيانات التسويق',
                message: 'اتأكد من الاتصال وجرّب تاني.',
                actionLabel: 'إعادة المحاولة',
                onAction: _reload,
              ),
            ],
            TashilGap.xl,
            _kpiRow(summaries, expenses),
            TashilGap.xl,
            _filters(theme),
            TashilGap.xl,
            TashilConnectedButtonGroup<int>(
              key: const ValueKey('tm_tabs'),
              shape: TashilConnectedShape.pill,
              segments: [
                for (var i = 0; i < TradeMarketingRoiScreen.sectionLabels.length; i++)
                  TashilSegment(value: i, label: TradeMarketingRoiScreen.sectionLabels[i]),
              ],
              selected: _activeTab,
              onChanged: (i) => setState(() => _activeTab = i),
            ),
            TashilGap.lg,
            switch (_activeTab) {
              0 => _matrixTable(theme, summaries),
              1 => _ledgerTable(theme, expenses),
              _ => _categoryAnalytics(theme, expenses),
            },
          ],
        ),
      ),
    );
  }

  Widget _header(ThemeData theme) {
    final title = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('التسويق التجاري والعائد', style: theme.textTheme.headlineSmall),
        TashilGap.xs,
        Text(
          'متابعة إيجار الفلورات والدعاية والإعلانات والهدايا والإيفنتات كل شهر، وأثرها على المبيعات',
          style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
        ),
      ],
    );
    final hasRows = _expenses.isNotEmpty;
    final actions = TashilButtonGroup(
      items: [
        if (_canWrite)
          TashilButtonItem(
            key: const ValueKey('btn_add_marketing_expense'),
            label: 'إضافة مصروف',
            icon: Icons.add_rounded,
            kind: TashilButtonKind.filled,
            onPressed: () => _openAddOrEditExpenseDialog(),
          ),
        if (_canWrite)
          TashilButtonItem(
            key: const ValueKey('btn_upload_marketing_expenses'),
            label: _uploading ? 'جارٍ الرفع' : 'رفع ملف المصروفات',
            icon: Icons.upload_file_rounded,
            kind: TashilButtonKind.tonal,
            isLoading: _uploading,
            onPressed: _uploading ? null : _pickAndUploadExpenses,
          ),
        if (_canWrite)
          TashilButtonItem(
            key: const ValueKey('btn_download_expense_template'),
            label: 'نموذج الملف (CSV)',
            icon: Icons.download_rounded,
            kind: TashilButtonKind.text,
            onPressed: _downloadTemplate,
          ),
        TashilButtonItem(
          key: const ValueKey('btn_roi_simulator'),
          label: 'محاكي العائد',
          icon: Icons.auto_graph_rounded,
          kind: TashilButtonKind.tonal,
          onPressed: _openRoiSimulatorDialog,
        ),
        TashilButtonItem(
          key: const ValueKey('btn_export_roi_excel'),
          label: 'تصدير',
          tooltip: 'تصدير بصيغة CSV',
          icon: Icons.table_view_rounded,
          kind: TashilButtonKind.outlined,
          onPressed: hasRows ? _exportCsvReport : null,
        ),
        TashilButtonItem(
          key: const ValueKey('btn_print_roi_pdf'),
          label: 'طباعة',
          icon: Icons.print_rounded,
          kind: TashilButtonKind.outlined,
          onPressed: hasRows ? _printReport : null,
        ),
      ],
    );
    // Six actions never fit beside the title, so they always sit under it.
    return Column(
      key: const ValueKey('tm_page_header'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [title, TashilGap.lg, actions],
    );
  }

  Widget _kpiRow(List<MonthlyChainRoiSummary> summaries, List<MarketingExpenseItem> expenses) {
    final totalSpend = expenses.fold<double>(0.0, (s, e) => s + e.amountEgp);
    final totalCurrentSales = summaries.fold<double>(0.0, (s, e) => s + e.currentMonthSalesEgp);
    final totalPrevSales = summaries.fold<double>(0.0, (s, e) => s + e.previousMonthSalesEgp);
    final totalLastYearSales = summaries.fold<double>(0.0, (s, e) => s + e.lastYearSameMonthSalesEgp);

    final totalMomLift = totalCurrentSales - totalPrevSales;
    // MoM needs a previous-month Sell-Out baseline (and so at least one
    // campaign row). No expenses → never a fake +0.0%.
    final totalMomAvailable = totalPrevSales > 0;
    final totalMomPct = totalMomAvailable ? (totalMomLift / totalPrevSales) * 100.0 : 0.0;
    final momUnavailableNote = summaries.isEmpty ? 'لا توجد حملات للمقارنة' : 'لا توجد بيانات للمقارنة';

    // YoY compares the same months only.
    final totalYoyCurrentSales =
        summaries.where((e) => e.hasYoY).fold<double>(0.0, (s, e) => s + e.currentMonthSalesEgp);
    final totalYoyAvailable = totalLastYearSales > 0;
    final totalYoyLift = totalYoyCurrentSales - totalLastYearSales;
    final totalYoyPct = totalYoyAvailable ? (totalYoyLift / totalLastYearSales) * 100.0 : 0.0;

    final baselineRows = summaries.where((e) => e.hasBaseline).toList();
    final totalIncrementalLift = baselineRows.fold<double>(0.0, (s, e) => s + (e.incrementalLiftEgp ?? 0));
    final spendWithBaseline = baselineRows.fold<double>(0.0, (s, e) => s + e.marketingSpendEgp);
    final double? overallRomi = spendWithBaseline > 0 ? totalIncrementalLift / spendWithBaseline : null;
    final spendRatioPct = totalCurrentSales > 0 ? (totalSpend / totalCurrentSales) * 100.0 : 0.0;

    String pct(double v) => CurrencyFormatter.formatSignedPct(v, plusForZero: true);
    final scheme = Theme.of(context).colorScheme;
    final momUp = totalMomLift >= 0;
    final yoyUp = totalYoyLift >= 0;
    final noExpenses = expenses.isEmpty;

    final cards = [
      TashilKpiCard(
        key: const ValueKey('tm_kpi_spend'),
        valueKey: const ValueKey('tm_kpi_spend_value'),
        detailKey: const ValueKey('tm_kpi_spend_detail'),
        title: 'المصروفات الترويجية',
        value: noExpenses ? '—' : CurrencyFormatter.formatCompactEGP(totalSpend),
        detail: noExpenses
            ? 'مفيش مصروفات مسجلة'
            : '${tmActivitiesCount(expenses.length)} • ${spendRatioPct.toStringAsFixed(1)}% من المبيعات',
        icon: Icons.campaign_rounded,
        iconColor: scheme.primary,
        isLoading: _loading && _expenses.isEmpty,
      ),
      TashilKpiCard(
        key: const ValueKey('tm_kpi_mom'),
        valueKey: const ValueKey('tm_kpi_mom_value'),
        detailKey: const ValueKey('tm_kpi_mom_detail'),
        title: 'النمو عن الشهر السابق',
        value: totalMomAvailable ? '${momUp ? '+' : ''}${CurrencyFormatter.formatCompactEGP(totalMomLift)}' : '—',
        detail: totalMomAvailable ? '${pct(totalMomPct)} عن الشهر السابق' : momUnavailableNote,
        icon: !totalMomAvailable
            ? Icons.trending_flat_rounded
            : (momUp ? Icons.trending_up_rounded : Icons.trending_down_rounded),
        isLoading: _loading && _expenses.isEmpty,
      ),
      TashilKpiCard(
        key: const ValueKey('tm_kpi_yoy'),
        valueKey: const ValueKey('tm_kpi_yoy_value'),
        detailKey: const ValueKey('tm_kpi_yoy_detail'),
        title: 'النمو عن العام السابق',
        value: totalYoyAvailable ? '${yoyUp ? '+' : ''}${CurrencyFormatter.formatCompactEGP(totalYoyLift)}' : '—',
        detail: totalYoyAvailable ? '${pct(totalYoyPct)} عن نفس الشهر' : kRoiNoLastYearAr,
        icon: Icons.calendar_month_rounded,
        isLoading: _loading && _expenses.isEmpty,
      ),
      TashilKpiCard(
        key: const ValueKey('tm_kpi_romi'),
        valueKey: const ValueKey('tm_kpi_romi_value'),
        detailKey: const ValueKey('tm_kpi_romi_detail'),
        title: 'العائد على الإنفاق',
        tooltip: kRoiLiftMethodExplainerAr,
        value: overallRomi == null ? '—' : '${overallRomi.toStringAsFixed(2)}x',
        detail: overallRomi == null
            ? kRoiBaselineUnavailableAr
            : 'كل 1 ج.م حقق ${overallRomi.toStringAsFixed(2)} ج.م نمو',
        icon: Icons.workspace_premium_rounded,
        isLoading: _loading && _expenses.isEmpty,
      ),
    ];
    return LayoutBuilder(builder: (context, constraints) {
      final w = constraints.maxWidth;
      return M3EqualHeightGrid(
        key: const ValueKey('tm_kpi_cards_row'),
        columns: w >= TashilBreakpoint.large.minWidth ? 4 : (w >= TashilBreakpoint.medium.minWidth ? 2 : 1),
        spacing: TashilSpacing.lg,
        runSpacing: TashilSpacing.lg,
        children: cards,
      );
    });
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
    final chains = _chains;
    return TashilCard(
      key: const ValueKey('tm_filters'),
      padding: TashilInsets.allLg,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _filterRow(
            theme,
            'السنة',
            TashilConnectedButtonGroup<int>(
              key: const ValueKey('tm_filter_year'),
              shape: TashilConnectedShape.pill,
              segments: [
                const TashilSegment(value: 0, label: 'كل السنوات'),
                for (final y in _years) TashilSegment(value: y, label: '$y'),
              ],
              selected: _selectedYear,
              onChanged: (y) => setState(() {
                _selectedYear = y;
                _yearTouched = true;
              }),
            ),
          ),
          TashilGap.lg,
          _filterRow(
            theme,
            'الشهر',
            TashilFilterChipGroup<int>(
              key: const ValueKey('tm_filter_month'),
              singleSelect: true,
              options: [
                const TashilChipOption(0, 'كل الشهور'),
                for (var m = 1; m <= 12; m++) TashilChipOption(m, _monthAr(m)),
              ],
              selected: {_selectedMonth},
              onChanged: (s) => setState(() => _selectedMonth = s.first),
            ),
          ),
          if (_kamChain == null && chains.isNotEmpty) ...[
            TashilGap.lg,
            _filterRow(
              theme,
              'السلسلة',
              TashilFilterChipGroup<String>(
                key: const ValueKey('tm_filter_chain'),
                singleSelect: true,
                options: [
                  const TashilChipOption('all', 'كل السلاسل'),
                  for (final c in chains) TashilChipOption(c.key, c.label),
                ],
                selected: {chains.any((c) => c.key == _selectedChain) ? _selectedChain : 'all'},
                onChanged: (s) => setState(() => _selectedChain = s.first),
              ),
            ),
          ],
          TashilGap.lg,
          _filterRow(
            theme,
            'نوع النشاط',
            TashilFilterChipGroup<String>(
              key: const ValueKey('tm_filter_category'),
              singleSelect: true,
              options: [
                const TashilChipOption('all', 'كل الأنشطة'),
                for (final c in MarketingExpenseCategory.values) TashilChipOption(c.id, c.labelAr),
              ],
              selected: {_selectedCategoryId},
              onChanged: (s) => setState(() => _selectedCategoryId = s.first),
            ),
          ),
          TashilGap.lg,
          Row(
            children: [
              Expanded(
                child: TashilSearchField(
                  key: const ValueKey('tm_search'),
                  controller: _searchController,
                  hintText: 'ابحث بالحملة أو البراند أو الجهة',
                  onDebouncedChanged: (v) => setState(() => _searchQuery = v),
                  onCleared: () => setState(() => _searchQuery = ''),
                ),
              ),
              TashilGap.hMd,
              TextButton.icon(
                key: const ValueKey('tm_clear_filters'),
                onPressed: _hasFilters ? _clearFilters : null,
                icon: const Icon(Icons.filter_alt_off_rounded),
                label: const Text('مسح الفلاتر'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _emptyState({required String noDataTitle}) {
    if (_expenses.isEmpty) {
      return TashilEmptyState(
        key: const ValueKey('tm_empty'),
        icon: Icons.campaign_rounded,
        title: noDataTitle,
        message: 'سجّل أول مصروف أو ارفع ملف المصروفات، وهنحسب أثره على المبيعات.',
        action: _canWrite
            ? FilledButton.tonalIcon(
                key: const ValueKey('tm_empty_add'),
                onPressed: () => _openAddOrEditExpenseDialog(),
                icon: const Icon(Icons.add_rounded),
                label: const Text('إضافة مصروف'),
              )
            : null,
      );
    }
    return TashilEmptyState(
      key: const ValueKey('tm_empty_filtered'),
      icon: Icons.filter_alt_off_rounded,
      title: 'مفيش مصروفات مطابقة',
      message: 'مفيش مصروفات مطابقة للفلاتر أو البحث الحالي.',
      action: FilledButton.tonal(onPressed: _clearFilters, child: const Text('مسح الفلاتر')),
    );
  }

  Widget _twoLines(ThemeData theme, String main, String? sub, {TextStyle? mainStyle}) => Column(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(main,
              textAlign: TextAlign.center,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: mainStyle ?? theme.textTheme.bodyMedium),
          if (sub != null && sub.isNotEmpty)
            Text(sub,
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
        ],
      );

  static const _matrixSortKeys = ['month', 'chain', 'spend', '', 'sales', 'mom', 'yoy', 'roi', ''];
  static const _ledgerSortKeys = ['month', 'chain', 'category', '', '', '', 'amount', ''];

  Widget _matrixTable(ThemeData theme, List<MonthlyChainRoiSummary> summaries) {
    void onSort(int i, bool _) {
      final col = _matrixSortKeys[i];
      setState(() {
        if (_matrixSortColumn == col) {
          _matrixSortAsc = !_matrixSortAsc;
        } else {
          _matrixSortColumn = col;
          _matrixSortAsc = false;
        }
      });
    }

    const headings = <(String, bool)>[
      ('الشهر', false),
      ('السلسلة', false),
      ('المصروف', true),
      ('مبيعات الشهر السابق', true),
      ('مبيعات شهر الحملة', true),
      ('النمو عن الشهر السابق', true),
      ('النمو عن العام السابق', true),
      ('العائد', true),
      ('التقييم', false),
    ];
    final sortIndex = _matrixSortKeys.indexOf(_matrixSortColumn);
    final bold = theme.textTheme.titleSmall;
    return TashilDataTable(
      key: const ValueKey('tm_matrix_table'),
      title: 'المصروفات ونمو المبيعات',
      subtitle: '${countMonthlyCampaigns(summaries.length)} · العائد بيتحسب من الزيادة عن نفس الشهر السنة اللي فاتت. اضغط على الصف للتفاصيل',
      semanticsLabel: 'جدول المصروفات ونمو المبيعات',
      isLoading: _loading && _expenses.isEmpty,
      density: TashilTableDensity.compact,
      sortColumnIndex: sortIndex < 0 ? null : sortIndex,
      sortAscending: _matrixSortAsc,
      emptyState: _emptyState(noDataTitle: 'مفيش مصروفات تسويقية مسجلة'),
      columns: [
        for (var i = 0; i < headings.length; i++)
          TashilTableCells.column(headings[i].$1,
              numeric: headings[i].$2, onSort: _matrixSortKeys[i].isEmpty ? null : onSort),
      ],
      rows: [
        for (final s in summaries)
          () {
            void open() => _openCampaignDetails(s);
            final (verdictShort, verdictDesc) = verdictParts(s.verdictAr);
            return DataRow(
              key: ValueKey('tm_row_${s.year}_${s.month}_${normalizeTradeMarketingChain(s.chainName)}'),
              cells: [
                DataCell(Text('${_monthAr(s.month)} ${s.year}', style: bold), onTap: open),
                DataCell(_twoLines(theme, _chainName(s.chainName), _itemsCount(s.activitiesCount)), onTap: open),
                DataCell(
                    _twoLines(theme, _money(s.marketingSpendEgp),
                        '${s.spendToSalesRatioPct.toStringAsFixed(1)}% من المبيعات'),
                    onTap: open),
                DataCell(_twoLines(theme, s.hasMoM ? _money(s.previousMonthSalesEgp) : '—', null), onTap: open),
                DataCell(
                    _twoLines(theme, _money(s.currentMonthSalesEgp), 'Sell-In: ${_money(s.currentMonthSellInEgp)}'),
                    onTap: open),
                DataCell(
                  s.hasMoM
                      ? _twoLines(theme, CurrencyFormatter.formatSignedPct(s.momGrowthPct),
                          '${s.momLiftEgp >= 0 ? '+' : ''}${_money(s.momLiftEgp)}')
                      : _twoLines(theme, '—', 'لا توجد بيانات للمقارنة'),
                  onTap: open,
                ),
                DataCell(
                  s.hasYoY
                      ? _twoLines(theme, CurrencyFormatter.formatSignedPct(s.yoyGrowthPct),
                          '${s.yoyLiftEgp >= 0 ? '+' : ''}${_money(s.yoyLiftEgp)}')
                      : _twoLines(theme, '—', kRoiNoLastYearAr),
                  onTap: open,
                ),
                DataCell(
                  Tooltip(
                    message: s.hasBaseline ? s.baselineMethodAr : kRoiBaselineUnavailableAr,
                    child: _twoLines(
                      theme,
                      s.romiMultiple != null ? '${s.romiMultiple!.toStringAsFixed(2)}x' : '—',
                      s.netRoiPct != null
                          ? 'صافي ${CurrencyFormatter.formatSignedPct(s.netRoiPct!, decimals: 0)}'
                          : null,
                      mainStyle: bold,
                    ),
                  ),
                  onTap: open,
                ),
                DataCell(
                  Column(
                    mainAxisSize: MainAxisSize.min,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      TashilStatusTag(label: verdictShort, tone: verdictTone(s.verdictAr)),
                      if (verdictDesc.isNotEmpty && verdictDesc != verdictShort)
                        Text(verdictDesc,
                            textAlign: TextAlign.center,
                            style: theme.textTheme.bodySmall
                                ?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
                    ],
                  ),
                  onTap: open,
                ),
              ],
            );
          }(),
      ],
    );
  }

  Widget _ledgerTable(ThemeData theme, List<MarketingExpenseItem> expenses) {
    void onSort(int i, bool _) {
      final col = _ledgerSortKeys[i];
      setState(() {
        if (_ledgerSortColumn == col) {
          _ledgerSortAsc = !_ledgerSortAsc;
        } else {
          _ledgerSortColumn = col;
          _ledgerSortAsc = false;
        }
      });
    }

    final headings = <(String, bool)>[
      ('الشهر', false),
      ('السلسلة', false),
      ('نوع النشاط', false),
      ('البراند', false),
      ('وصف الحملة', false),
      ('الجهة', false),
      ('المبلغ', true),
      if (_canWrite) ('إجراءات', false),
    ];
    final sortIndex = _ledgerSortKeys.indexOf(_ledgerSortColumn);
    return TashilDataTable(
      key: const ValueKey('tm_ledger_table'),
      title: 'سجل المصروفات الترويجية والحملات التفصيلي',
      subtitle: 'كل بنود الصرف: تأجير فلورات، إعلانات، هدايا، دعاية وإيفنتات',
      semanticsLabel: 'جدول سجل المصروفات',
      isLoading: _loading && _expenses.isEmpty,
      density: TashilTableDensity.compact,
      sortColumnIndex: sortIndex < 0 ? null : sortIndex,
      sortAscending: _ledgerSortAsc,
      emptyState: _emptyState(noDataTitle: 'مفيش مصروفات تسويقية مسجلة'),
      columns: [
        for (var i = 0; i < headings.length; i++)
          TashilTableCells.column(headings[i].$1,
              numeric: headings[i].$2, onSort: _ledgerSortKeys[i].isEmpty ? null : onSort),
      ],
      rows: [
        for (final item in expenses)
          DataRow(
            key: ValueKey('tm_ledger_row_${item.id}'),
            cells: [
              TashilTableCells.text('${_monthAr(item.month)} ${item.year}'),
              TashilTableCells.text(_chainName(item.chainName)),
              TashilTableCells.status(item.category.labelAr, icon: item.category.icon),
              TashilTableCells.text(item.brandName.isEmpty ? '—' : item.brandName),
              DataCell(_twoLines(theme, item.campaignTitle, item.notes)),
              TashilTableCells.text(item.vendorOrAgency.isEmpty ? '—' : item.vendorOrAgency),
              TashilTableCells.money(item.amountEgp),
              if (_canWrite)
                DataCell(Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      key: ValueKey('tm_edit_${item.id}'),
                      tooltip: 'تعديل',
                      icon: const Icon(Icons.edit_rounded),
                      onPressed: () => _openAddOrEditExpenseDialog(existing: item),
                    ),
                    IconButton(
                      key: ValueKey('tm_delete_${item.id}'),
                      tooltip: 'حذف',
                      icon: Icon(Icons.delete_outline_rounded, color: theme.colorScheme.error),
                      onPressed: () => _deleteExpense(item),
                    ),
                  ],
                )),
            ],
          ),
      ],
    );
  }

  Widget _categoryAnalytics(ThemeData theme, List<MarketingExpenseItem> expenses) {
    if (expenses.isEmpty) {
      return TashilCard(
        key: const ValueKey('tm_category_empty'),
        child: _emptyState(noDataTitle: 'مفيش مصروفات نحللها'),
      );
    }
    final totalSpend = expenses.fold<double>(0.0, (s, e) => s + e.amountEgp);
    final cards = [
      for (final cat in MarketingExpenseCategory.values)
        () {
          final catItems = expenses.where((e) => e.category == cat).toList();
          final catSpend = catItems.fold<double>(0.0, (s, e) => s + e.amountEgp);
          final sharePct = totalSpend > 0 ? (catSpend / totalSpend) * 100.0 : 0.0;
          return TashilCard(
            key: ValueKey('tm_cat_${cat.id}'),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(cat.icon, size: 20, color: theme.colorScheme.onSurfaceVariant),
                    TashilGap.hSm,
                    Expanded(child: Text(cat.labelAr, maxLines: 2, style: theme.textTheme.titleSmall)),
                  ],
                ),
                TashilGap.md,
                Text(
                  _money(catSpend),
                  key: ValueKey('tm_cat_value_${cat.id}'),
                  style: theme.textTheme.headlineSmall,
                ),
                TashilGap.xs,
                Text(
                  '${sharePct.toStringAsFixed(1)}% من الإنفاق • ${tmActivitiesCount(catItems.length)}',
                  style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                ),
                TashilGap.md,
                LinearProgressIndicator(
                  value: (sharePct / 100.0).clamp(0.0, 1.0),
                  semanticsLabel: 'نصيب ${cat.labelAr} من الإنفاق',
                ),
              ],
            ),
          );
        }(),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('توزيع الميزانية التسويقية حسب نوع النشاط الترويجي', style: theme.textTheme.titleMedium),
        TashilGap.xs,
        Text(
          'الإنفاق على تأجير الفلورات وشركات الدعاية والإيفنتات والهدايا والإعلانات',
          style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
        ),
        TashilGap.lg,
        LayoutBuilder(builder: (context, c) {
          final w = c.maxWidth;
          return M3EqualHeightGrid(
            key: const ValueKey('tm_category_grid'),
            columns: w >= 900 ? 3 : (w >= 560 ? 2 : 1),
            spacing: TashilSpacing.lg,
            runSpacing: TashilSpacing.lg,
            children: cards,
          );
        }),
      ],
    );
  }
}

/// Label / value rows for the simulator and the campaign side sheet.
class _DetailsList extends StatelessWidget {
  const _DetailsList({required this.lines});

  final List<(String, Widget)> lines;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (label, child) in lines)
          Padding(
            padding: const EdgeInsets.only(bottom: TashilSpacing.md),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: Text(label, style: muted)),
                TashilGap.hMd,
                Flexible(child: Align(alignment: AlignmentDirectional.centerEnd, child: child)),
              ],
            ),
          ),
      ],
    );
  }
}

/// «حملة شهرية واحدة / حملتان شهريتان / 3 حملات شهرية / 11 حملة شهرية».
String countMonthlyCampaigns(int n) => arabicCount(n,
    one: 'حملة شهرية واحدة', two: 'حملتان شهريتان', few: 'حملات شهرية', many: 'حملة شهرية', hundred: 'حملة شهرية');

/// «نشاط واحد / نشاطان / 3 أنشطة / 11 نشاطًا / 100 نشاط».
String tmActivitiesCount(int n) => arabicCount(n,
    one: 'نشاط واحد', two: 'نشاطان', few: 'أنشطة', many: 'نشاطًا', hundred: 'نشاط');
