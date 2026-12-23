import 'dart:async';

import 'package:flutter/material.dart';
import 'package:tashil_web/core/design/components/tashil_banner.dart';
import 'package:tashil_web/core/design/components/tashil_button_group.dart';
import 'package:tashil_web/core/design/components/tashil_dialogs.dart';
import 'package:tashil_web/core/design/components/tashil_filter_chip_group.dart';
import 'package:tashil_web/core/design/components/tashil_states.dart';
import 'package:tashil_web/core/design/components/tashil_status_tag.dart';
import 'package:tashil_web/core/design/components/tashil_text_field.dart';
import 'package:tashil_web/core/design/tokens.dart';
import 'package:tashil_web/core/theme/m3_status_colors.dart';

import '../../../../core/data/result.dart';
import '../../../../core/network/api_client.dart';
import '../../../../core/network/password_reset.dart';
import '../../../../core/testing/test_semantics.dart';
import '../../../../core/utils/currency_formatter.dart';
import '../../../../core/utils/excel_export_service.dart';
import '../../../../core/utils/shared_display_prefix.dart';
import '../../../../core/widgets/m3_equal_height_grid.dart';
import '../../../../core/widgets/m3_feedback.dart';
import '../../../../core/widgets/m3_table_text.dart';
import '../../../../core/widgets/table_scroll_container.dart';
import '../../data/target_repository.dart';
import '../../domain/target_achievement_status.dart';
import '../../domain/target_kpi.dart';
import '../../domain/target_table_format.dart';
import 'sell_in_derived_targets_view.dart';
import 'share_target_wizard.dart';
import 'target_breakdown_dialog.dart';
import 'target_detail_page.dart';
import 'target_kpi_card.dart';
import 'target_status_pill.dart';

/// TargetManagementPanel provides Target entry and the real-time
/// Actual vs. Target comparison for Sell-Out (مبيعات الكاشير).
///
/// Sell-In targets are not entered here: they are derived from the Sell-Out
/// targets and shown read-only by [SellInDerivedTargetsView], which this panel
/// renders when `targetType` is `sell_in`.
class TargetManagementPanel extends StatefulWidget {
  final ApiClient apiClient;
  final String targetType; // 'sell_out' or 'sell_in'

  /// Optional injected repository (tests); defaults to one wrapping [apiClient].
  final TargetRepository? repository;

  /// Fired when Sell-Out full-page detail opens/closes so the explorer can
  /// hide its tab bar (sidebar stays).
  final ValueChanged<bool>? onDetailOpenChanged;

  /// Sell-In only: opens the Sell-Out targets tab (the source of the derived
  /// Sell-In targets).
  final VoidCallback? onOpenSellOutTargets;

  const TargetManagementPanel({
    super.key,
    required this.apiClient,
    required this.targetType,
    this.repository,
    this.onDetailOpenChanged,
    this.onOpenSellOutTargets,
  });

  @override
  State<TargetManagementPanel> createState() => _TargetManagementPanelState();
}

class _TargetManagementPanelState extends State<TargetManagementPanel> {
  bool _isLoading = true;
  bool _loadFailed = false;
  String _selectedChain = 'all';
  int _selectedYear = 0; // 0 = all years
  TargetsSummaryModel? _summary;
  TargetComparisonModel? _detailTarget;

  Map<String, String> get _branchDisplay {
    final names = <String>{};
    final items = _summary?.items;
    if (items != null) {
      for (final item in items) {
        if (item.branchName.trim().isNotEmpty &&
            item.branchName != 'كل الفروع') {
          names.add(item.branchName);
        }
        for (final b in item.branches) {
          if (b.branchName.trim().isNotEmpty && b.branchName != 'كل الفروع') {
            names.add(b.branchName);
          }
        }
      }
    }
    return displayNamesWithoutSharedPrefix(names);
  }

  String _displayBranch(String raw) {
    if (raw.isEmpty || raw == 'كل الفروع' || raw == '—') return raw;
    return _branchDisplay[raw] ?? raw;
  }

  /// Caps so the 9-column Sell-Out table fits the live 1280 shell
  /// (250dp sidebar + 24dp page padding each side ≈ 982dp) without
  /// horizontal scrolling. Sum of caps stays under that width minus
  /// the 4dp margins and column gaps. Chain + achievement get enough
  /// room for «أسواق فتح الله» and compact «63.6% · أقل».
  static const _sellOutColMax = <double>[
    124, // السلسلة — «أسواق فتح الله»
    78, // الفترة
    96, // النطاق — «فرع المعادي»
    74, // المستهدف
    90, // المحقق
    74, // الفرق
    136, // الكمية
    116, // نسبة التحقيق — «63.6% · أقل»
    70, // إجراءات
  ];

  Widget _sellOutCap(int column, Widget child) {
    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: _sellOutColMax[column]),
      child: child,
    );
  }

  /// One-line cell. [tooltip] is the full exact value (money / quantity)
  /// or the unclipped label (chain / scope / period).
  Widget _sellOutLine(
    String text, {
    required int column,
    String? tooltip,
    Key? key,
    TextStyle? style,
  }) {
    final line = Text(
      text,
      key: key,
      maxLines: 1,
      softWrap: false,
      overflow: TextOverflow.ellipsis,
      textAlign: TextAlign.center,
      style: style,
    );
    return _sellOutCap(
      column,
      tooltip == null ? line : Tooltip(message: tooltip, child: line),
    );
  }

  Widget _targetIconButton({
    required String tooltip,
    required IconData icon,
    required FutureOr<void> Function() onPressed,
    Key? key,
    Color? color,
  }) {
    return IconButton(
      key: key,
      tooltip: tooltip,
      onPressed: () {
        onPressed();
      },
      visualDensity: VisualDensity.compact,
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints.tightFor(width: 28, height: 32),
      style: IconButton.styleFrom(
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        padding: EdgeInsets.zero,
        minimumSize: const Size(28, 32),
        visualDensity: VisualDensity.compact,
      ),
      icon: Icon(icon, size: 16, color: color),
    );
  }

  List<RetailChainModel> _companyChains = const [];

  String? _selectedTargetId;

  static const List<({int month, String labelAr})> _months = [
    (month: 0, labelAr: 'السنة كاملة'),
    (month: 1, labelAr: 'يناير'),
    (month: 2, labelAr: 'فبراير'),
    (month: 3, labelAr: 'مارس'),
    (month: 4, labelAr: 'أبريل'),
    (month: 5, labelAr: 'مايو'),
    (month: 6, labelAr: 'يونيو'),
    (month: 7, labelAr: 'يوليو'),
    (month: 8, labelAr: 'أغسطس'),
    (month: 9, labelAr: 'سبتمبر'),
    (month: 10, labelAr: 'أكتوبر'),
    (month: 11, labelAr: 'نوفمبر'),
    (month: 12, labelAr: 'ديسمبر'),
  ];

  bool get _isSellIn => widget.targetType == 'sell_in';

  static const String _unitLabelAr = 'وحدة';

  /// Dynamic base year (locked at minimum 2026, advances automatically in future years e.g. 2027, 2028)
  int get _baseCurrentYear {
    final nowYear = DateTime.now().year;
    return nowYear >= 2026 ? nowYear : 2026;
  }

  /// Dynamic Target Planning Years Formula:
  /// Locks floor at current year (e.g. 2026) and always provides 2 future years ahead:
  /// - In 2026 -> [2026, 2027, 2028]
  /// - In 2027 -> [2027, 2028, 2029]
  List<int> get _targetPlanningYears {
    final base = _baseCurrentYear;
    return [base, base + 1, base + 2];
  }

  @override
  void initState() {
    super.initState();
    _repo = widget.repository ?? TargetRepository(widget.apiClient);
    if (!_isSellIn) _initAndLoad();
  }

  late TargetRepository _repo;

  Future<void> _initAndLoad() async {
    final chains = await _repo.loadChains();
    if (chains case Success(:final value)) {
      if (mounted) {
        setState(() => _companyChains = value);
      }
    }
    await _loadTargets();
  }

  Future<void> _loadTargets() async {
    setState(() {
      _isLoading = true;
      _loadFailed = false;
    });
    final loaded = await _repo.loadSummary(
      targetType: widget.targetType,
      chain: _selectedChain == 'all' ? null : _selectedChain,
      year: _selectedYear > 0 ? _selectedYear : null,
    );
    if (loaded case Failure(:final error)) {
      if (mounted) {
        setState(() {
          _isLoading = false;
          _loadFailed = true;
        });
        debugPrint('Targets load failed: $error');
      }
      return;
    }
    final res = loaded.valueOrNull!;
    if (mounted) {
      setState(() {
        _summary = res;
        _isLoading = false;
        if (res.items.isNotEmpty) {
          final stillExists = res.items.any((i) => i.id == _selectedTargetId);
          if (!stillExists) {
            _selectedTargetId = res.items.first.id;
          }
        } else {
          _selectedTargetId = null;
        }
      });
    }
  }

  TargetComparisonModel? get _activeTargetItem {
    final items = _summary?.items ?? const [];
    if (items.isEmpty) return null;
    if (_selectedTargetId != null) {
      for (final item in items) {
        if (item.id == _selectedTargetId) return item;
      }
    }
    return items.first;
  }

  List<({String code, String label})> get _chainOptions {
    final opts = <({String code, String label})>[
      (code: 'all', label: 'كل السلاسل'),
      (code: 'fathalla', label: 'فتح الله'),
      (code: 'gomla', label: 'جملة ماركت'),
      (code: 'beet-elgomla', label: 'بيت الجملة'),
      (code: 'chain-1080314', label: 'الوكالة'),
      (code: 'carrefour', label: 'كارفور'),
      (code: 'spinneys', label: 'سبينيس'),
    ];
    final seen = opts.map((e) => e.code.toLowerCase()).toSet();
    for (final c in _companyChains) {
      final code = c.code.trim().toLowerCase();
      if (code.isNotEmpty && !seen.contains(code)) {
        seen.add(code);
        opts.add((code: code, label: c.displayName));
      }
    }
    return opts;
  }

  Future<void> _openAddTargetEntry() async {
    final choice = await showTashilDialog<String>(
      context: context,
      builder: (ctx) {
        final cs = Theme.of(ctx).colorScheme;
        return TashilDialog(
          title: 'نوع المستهدف',
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                key: const ValueKey('target_type_value'),
                contentPadding: EdgeInsets.zero,
                leading: Icon(Icons.payments_rounded, color: cs.primary),
                title: const Text('مستهدف بالقيمة'),
                subtitle: const Text('إدخال القيمة أو الكمية مباشرة'),
                onTap: () => Navigator.pop(ctx, 'value'),
              ),
              ListTile(
                key: const ValueKey('target_type_share'),
                contentPadding: EdgeInsets.zero,
                leading:
                    Icon(Icons.pie_chart_outline_rounded, color: cs.primary),
                title: const Text('مستهدف بالحصة السوقية'),
                subtitle: const Text(
                  'حدّد الحصة المستهدفة لكل فئة وبعدين التوزيع',
                ),
                onTap: () => Navigator.pop(ctx, 'share'),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('إلغاء'),
            ),
          ],
        );
      },
    );
    if (!mounted || choice == null) return;
    if (choice == 'share') {
      final saved = await showShareTargetWizard(
        context: context,
        apiClient: widget.apiClient,
        chainOptions: _chainOptions,
        initialChain: _selectedChain != 'all' ? _selectedChain : 'fathalla',
        initialYear: _selectedYear >= _baseCurrentYear
            ? _selectedYear
            : _baseCurrentYear,
      );
      if (saved && mounted) {
        _repo.invalidateAll();
        await _loadTargets();
      }
      return;
    }
    await _openTargetFormDialog();
  }

  Widget _fieldLabel(ThemeData theme, String label) => Padding(
        padding: const EdgeInsets.only(bottom: TashilSpacing.sm),
        child: Text(label, style: theme.textTheme.labelLarge),
      );

  TargetComparisonModel? _findYearConflict(
    String chain,
    int year, {
    String? editingId,
  }) {
    final normChain = chain.trim().toLowerCase();
    for (final t in _summary?.items ?? const <TargetComparisonModel>[]) {
      if (t.id == editingId) continue;
      if (t.retailerChain.trim().toLowerCase() == normChain && t.year == year) {
        return t;
      }
    }
    return null;
  }

  Future<void> _openTargetFormDialog({
    TargetComparisonModel? existing,
  }) async {
    final chainChoices =
        _chainOptions.where((c) => c.code != 'all').toList(growable: false);
    String chain = existing?.retailerChain ??
        (_selectedChain != 'all' ? _selectedChain : 'fathalla');
    if (!chainChoices.any((c) => c.code == chain)) chain = 'fathalla';
    final planningYears = List<int>.from(_targetPlanningYears);
    int year = existing?.year ??
        (_selectedYear >= _baseCurrentYear ? _selectedYear : _baseCurrentYear);
    if (!planningYears.contains(year)) {
      planningYears.add(year);
      planningYears.sort();
    }
    int month = existing?.month ?? 0;
    final branchCtrl = TextEditingController(
      text: existing != null && existing.branchName != 'كل الفروع'
          ? existing.branchName
          : '',
    );
    final categoryCtrl = TextEditingController(
      text: existing != null && existing.category != 'كل الفئات'
          ? existing.category
          : '',
    );
    final revCtrl = TextEditingController(
      text: existing != null && existing.targetRevenueEgp > 0
          ? existing.targetRevenueEgp.toStringAsFixed(0)
          : '',
    );
    final unitsCtrl = TextEditingController(
      text: existing != null && existing.targetUnits > 0
          ? existing.targetUnits.toStringAsFixed(0)
          : '',
    );
    final notesCtrl = TextEditingController(text: existing?.notes ?? '');
    final formKey = GlobalKey<FormState>();

    double parse(TextEditingController c) =>
        double.tryParse(c.text.replaceAll(',', '').trim()) ?? 0.0;

    final saved = await TashilFormDialog.show(
      context,
      title: existing == null ? 'إضافة مستهدف' : 'تعديل المستهدف',
      formKey: formKey,
      form: Form(
        key: formKey,
        child: StatefulBuilder(
          builder: (ctx, setDialogState) {
            final theme = Theme.of(ctx);
            final conflict =
                _findYearConflict(chain, year, editingId: existing?.id);
            return TashilFormColumn(
              children: [
                if (conflict != null)
                  const TashilBanner(
                    key: ValueKey('target_dialog_year_conflict'),
                    tone: TashilStatusTone.error,
                    title: 'يوجد مستهدف بالفعل لهذه السنة',
                    message: TargetYearConflictException.defaultMessage,
                  ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _fieldLabel(theme, 'السلسلة *'),
                    TashilFilterChipGroup<String>(
                      key: const ValueKey('target_dialog_chain_chips'),
                      singleSelect: true,
                      options: [
                        for (final c in chainChoices)
                          TashilChipOption<String>(c.code, c.label),
                      ],
                      selected: {chain},
                      onChanged: (v) => setDialogState(() => chain = v.first),
                    ),
                  ],
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _fieldLabel(theme, 'السنة *'),
                    TashilConnectedButtonGroup<int>(
                      key: const ValueKey('target_dialog_year_dropdown'),
                      segments: [
                        for (final yr in planningYears)
                          TashilSegment<int>(value: yr, label: '$yr'),
                      ],
                      selected: year,
                      onChanged: (v) => setDialogState(() => year = v),
                    ),
                  ],
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _fieldLabel(theme, 'الشهر'),
                    TashilFilterChipGroup<int>(
                      key: const ValueKey('target_dialog_month_chips'),
                      singleSelect: true,
                      options: [
                        for (final m in _months)
                          TashilChipOption<int>(m.month, m.labelAr),
                      ],
                      selected: {month},
                      onChanged: (v) => setDialogState(() => month = v.first),
                    ),
                  ],
                ),
                TashilTextField(
                  controller: revCtrl,
                  label: 'المستهدف (ج.م)',
                  required: true,
                  hint: 'مثال: 150,000,000',
                  normalizeDigits: true,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  validator: (_) => parse(revCtrl) <= 0 && parse(unitsCtrl) <= 0
                      ? 'أدخل المستهدف بالجنيه أو بالكمية'
                      : null,
                ),
                TashilTextField(
                  controller: unitsCtrl,
                  label: 'الكمية المستهدفة ($_unitLabelAr)',
                  helper: 'اختياري',
                  hint: 'مثال: 250,000',
                  normalizeDigits: true,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                ),
                TashilTextField(
                  controller: branchCtrl,
                  label: 'الفرع',
                  helper: 'اختياري — سيبه فاضي للتوزيع على كل الفروع',
                ),
                TashilTextField(
                  controller: categoryCtrl,
                  label: 'الفئة',
                  helper: 'اختياري — سيبه فاضي للتوزيع على كل الأصناف',
                ),
                TashilTextField(
                  controller: notesCtrl,
                  label: 'ملاحظات الخطة',
                  helper: 'اختياري',
                  hint: 'مثال: مستهدف ${DateTime.now().year}',
                ),
              ],
            );
          },
        ),
      ),
      onSubmit: () async {
        final conflict =
            _findYearConflict(chain, year, editingId: existing?.id);
        if (conflict != null) {
          if (mounted) {
            M3Feedback.showError(
              context,
              TargetYearConflictException.defaultMessage,
            );
          }
          return false;
        }
        final rev = parse(revCtrl);
        final units = parse(unitsCtrl);
        if (rev <= 0 && units <= 0) return false;
        try {
          await widget.apiClient.upsertTarget(
            id: existing?.id,
            targetType: widget.targetType,
            retailerChain: chain,
            year: year,
            month: month,
            branchName: branchCtrl.text.trim().isEmpty
                ? 'كل الفروع'
                : branchCtrl.text.trim(),
            category: categoryCtrl.text.trim().isEmpty
                ? 'كل الفئات'
                : categoryCtrl.text.trim(),
            targetRevenueEgp: rev,
            targetUnits: units,
            notes: notesCtrl.text.trim(),
          );
          return true;
        } catch (e) {
          debugPrint('Target save failed: $e');
          if (mounted) {
            M3Feedback.showError(
              context,
              e is TargetYearConflictException
                  ? e.message
                  : 'تعذّر حفظ المستهدف. جرّب تاني.',
            );
          }
          return false;
        }
      },
    );
    if (saved == true && mounted) {
      M3Feedback.showSuccess(context, 'تم حفظ المستهدف.');
      _repo.invalidateAll();
      await _loadTargets();
    }
  }

  void _exportTargetsComparisonCsv() {
    final items = _summary?.items ?? const [];
    if (items.isEmpty) {
      M3Feedback.showError(context, 'مفيش مستهدفات للتصدير.');
      return;
    }
    final headers = [
      'السلسلة',
      'الفترة / الشهر',
      'الفرع',
      'الفئة',
      'المستهدف (ج.م)',
      'المحقق (ج.م)',
      'الفرق (ج.م)',
      'نسبة تحقيق القيمة %',
      'الكمية المستهدفة ($_unitLabelAr)',
      'الكمية الفعلية ($_unitLabelAr)',
      'نسبة تحقيق الكمية %',
      'الحالة',
      'ملاحظات',
    ];
    final rows = items
        .map(
          (i) => [
            i.chainDisplayName,
            i.monthLabel,
            i.branchName,
            i.category,
            i.targetRevenueEgp,
            i.actualRevenueEgp,
            i.varianceRevenueEgp,
            '${i.achievementRevPct.toStringAsFixed(1)}%',
            i.targetUnits,
            i.actualUnits,
            '${i.achievementUnitsPct.toStringAsFixed(1)}%',
            i.statusAr,
            i.notes,
          ],
        )
        .toList();
    final csvData =
        ExcelExportService.generateCsv(headers: headers, rows: rows);
    final filename =
        'tashil_${widget.targetType}_target_vs_actual_${DateTime.now().millisecondsSinceEpoch}.csv';
    ExcelExportService.downloadCsv(filename, csvData);
    M3Feedback.showSuccess(
      context,
      'تم تصدير تقرير مقارنة المستهدف بالفعلي (${items.length} صف)',
    );
  }

  void _setDetailTarget(TargetComparisonModel? target) {
    setState(() => _detailTarget = target);
    widget.onDetailOpenChanged?.call(target != null);
  }

  @override
  Widget build(BuildContext context) {
    if (_isSellIn) {
      return SellInDerivedTargetsView(
        apiClient: widget.apiClient,
        repository: _repo,
        onOpenSellOutTargets: widget.onOpenSellOutTargets,
      );
    }
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final summary = _summary ?? TargetsSummaryModel.empty(widget.targetType);

    if (_detailTarget != null) {
      return TargetDetailPage(
        key: ValueKey('target_detail_${_detailTarget!.id}'),
        repository: _repo,
        target: _detailTarget!,
        siblings: summary.items,
        onBack: () => _setDetailTarget(null),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildKpiRow(context, summary),
        if (summary.overlapWarnings.isNotEmpty) ...[
          TashilGap.lg,
          TashilBanner(
            key: const ValueKey('targets_overlap_warning'),
            tone: TashilStatusTone.warning,
            title: 'مستهدفات سنوية متداخلة',
            message: summary.overlapWarnings.join('\n'),
          ),
        ],
        TashilGap.xl,
        _buildFilterBar(context, theme, colorScheme),
        TashilGap.xl,
        _buildTableSection(context, theme, colorScheme, summary),
      ],
    );
  }

  Widget _buildKpiRow(BuildContext context, TargetsSummaryModel summary) {
    final colorScheme = Theme.of(context).colorScheme;
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        // No targets yet: neutral cards with one empty-state line instead
        // of contradictory 'فوق المستهدف' / 'أقل من المستهدف'.
        final hasTargets = summary.items.isNotEmpty;
        const noTargets = 'لا توجد مستهدفات بعد';
        const noSalesYet = 'لا توجد مبيعات بعد';
        final neutral = colorScheme.onSurfaceVariant;
        final accents = M3StatusColors.of(context).accents;
        // Sell-Out KPIs share one year-scoped total: the year filter
        // already limits summary.items; when "كل السنوات" still mixes
        // future years without sales, Target/Ach/Gap all use the
        // comparable (has-sales) basis so 390M never sits next to a
        // 200M achievement denominator.
        final kpis = TargetKpis.fromSummary(summary);
        final onlyNoData = kpis.onlyNoData;
        final includesNoData = kpis.includesNoData;
        final double? achPct =
            hasTargets ? kpis.achievementPct : summary.overallAchievementPct;
        final double? variance =
            hasTargets ? kpis.gapRevenue : summary.totalVarianceEgp;
        final sellOutTargetRevenue = includesNoData
            ? kpis.comparableTargetRevenue
            : summary.totalTargetRevenueEgp;
        final sellOutTargetUnits = includesNoData
            ? kpis.comparableTargetUnits
            : summary.totalTargetUnits;
        final targetUnitsText =
            '${CurrencyFormatter.formatNumber(sellOutTargetUnits.round())} $_unitLabelAr مستهدفة';
        final achBasisTooltip = includesNoData
            ? 'محسوبة على الفترات التي بها مبيعات فقط؛ لا تشمل مستهدفات '
                'سنوات قادمة بدون مبيعات (${CurrencyFormatter.formatCompactEGP(kpis.noDataTargetRevenue)})'
            : null;

        final card1 = _buildKpiCard(
          titleAr: 'مستهدف المبيعات',
          titleTooltip: 'مستهدف Sell-Out',
          value: CurrencyFormatter.formatCompactEGP(sellOutTargetRevenue),
          subtitleAr: includesNoData
              ? 'لفترات بها مبيعات • مستهدفات قادمة مستبعدة'
              : targetUnitsText,
          subtitleTooltip: includesNoData
              ? 'نفس أساس نسبة التحقيق والفرق (فترات بها مبيعات). '
                  'مستهدفات بدون مبيعات مستبعدة '
                  '(${CurrencyFormatter.formatCompactEGP(kpis.noDataTargetRevenue)})'
              : null,
          icon: Icons.flag_circle_rounded,
          color: colorScheme.primary,
        );
        final card2 = _buildKpiCard(
          titleAr: 'المحقق',
          titleTooltip: 'المحقق (Sell-Out)',
          value: onlyNoData
              ? '—'
              : CurrencyFormatter.formatCompactEGP(
                  summary.totalActualRevenueEgp,
                ),
          subtitleAr: onlyNoData
              ? noSalesYet
              : '${CurrencyFormatter.formatNumber(summary.totalActualUnits.round())} $_unitLabelAr محققة',
          icon: Icons.insights_rounded,
          color: accents.teal,
        );
        final card3 = _buildKpiCard(
          titleAr: 'نسبة التحقيق',
          titleTooltip: 'نسبة التحقيق الإجمالية',
          value: achPct == null ? '—' : '${achPct.toStringAsFixed(1)}%',
          subtitleAr: !hasTargets
              ? noTargets
              : achPct == null
                  ? noSalesYet
                  : achPct >= 100
                      ? 'محقق'
                      : (achPct >= TargetAchievementStatus.nearFloor
                          ? 'قريب من المستهدف'
                          : 'أقل من المستهدف'),
          subtitleTooltip: achBasisTooltip,
          icon: Icons.pie_chart_rounded,
          color: !hasTargets || achPct == null
              ? neutral
              : achPct >= 100
                  ? accents.positive
                  : (achPct >= TargetAchievementStatus.nearFloor
                      ? accents.caution
                      : colorScheme.error),
        );
        final card4 = _buildKpiCard(
          titleAr: 'الفرق',
          value: !hasTargets || variance == null
              ? '—'
              : _signedCompactEgp(variance),
          subtitleAr: !hasTargets
              ? noTargets
              : variance == null
                  ? noSalesYet
                  : (variance >= 0 ? 'فوق المستهدف' : 'المتبقي للمستهدف'),
          subtitleTooltip: achBasisTooltip,
          icon: (variance ?? 0) >= 0
              ? Icons.trending_up_rounded
              : Icons.account_tree_rounded,
          color: !hasTargets || variance == null
              ? neutral
              : variance >= 0
                  ? accents.positive
                  : accents.indigo,
        );

        // Equal-height grid (as on the other tabs) so every card in the row
        // has the same height.
        return M3EqualHeightGrid(
          key: const ValueKey('targets_kpi_grid'),
          columns: M3KpiGridColumns.forWidth(width),
          spacing: TashilSpacing.lg,
          runSpacing: TashilSpacing.lg,
          children: [card1, card2, card3, card4],
        );
      },
    );
  }

  Widget _filterRow(ThemeData theme, String label, Widget control) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: theme.textTheme.labelLarge),
          TashilGap.sm,
          control,
        ],
      );

  Widget _buildFilterBar(
    BuildContext context,
    ThemeData theme,
    ColorScheme colorScheme,
  ) {
    final chainOptions = _chainOptions;
    final selectedChain = chainOptions.any((c) => c.code == _selectedChain)
        ? _selectedChain
        : 'all';
    final selectedYear = [0, ..._targetPlanningYears].contains(_selectedYear)
        ? _selectedYear
        : 0;
    return Container(
      key: const ValueKey('targets_filter_bar'),
      padding: TashilInsets.allLg,
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerLow,
        borderRadius: TashilRadius.largeBorder,
        border: Border.all(
          color: colorScheme.outlineVariant.withValues(alpha: 0.5),
        ),
      ),
      child: Wrap(
        spacing: TashilSpacing.lg,
        runSpacing: TashilSpacing.md,
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.end,
        children: [
          Wrap(
            spacing: TashilSpacing.xl,
            runSpacing: TashilSpacing.md,
            crossAxisAlignment: WrapCrossAlignment.start,
            children: [
              _filterRow(
                theme,
                'سنة البيانات',
                TashilConnectedButtonGroup<int>(
                  key: const ValueKey('targets_year_filter'),
                  segments: [
                    const TashilSegment<int>(value: 0, label: 'كل السنوات'),
                    for (final yr in _targetPlanningYears)
                      TashilSegment<int>(value: yr, label: '$yr'),
                  ],
                  selected: selectedYear,
                  onChanged: (v) {
                    setState(() => _selectedYear = v);
                    _loadTargets();
                  },
                ),
              ),
              _filterRow(
                theme,
                'السلسلة',
                TashilFilterChipGroup<String>(
                  key: const ValueKey('targets_chain_filter'),
                  singleSelect: true,
                  options: [
                    for (final c in chainOptions)
                      TashilChipOption<String>(c.code, c.label),
                  ],
                  selected: {selectedChain},
                  onChanged: (v) {
                    setState(() => _selectedChain = v.first);
                    _loadTargets();
                  },
                ),
              ),
            ],
          ),
          TashilButtonGroup(
            items: [
              TashilButtonItem(
                label: 'إضافة مستهدف',
                icon: Icons.add_task_rounded,
                kind: TashilButtonKind.filled,
                semanticsIdentifier: TestIds.selloutTargetsAdd,
                onPressed: _openAddTargetEntry,
              ),
              TashilButtonItem(
                label: 'تصدير',
                tooltip: 'تصدير بصيغة CSV',
                icon: Icons.download_rounded,
                kind: TashilButtonKind.outlined,
                semanticsIdentifier: TestIds.selloutTargetsExport,
                onPressed: _exportTargetsComparisonCsv,
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildTableSection(
    BuildContext context,
    ThemeData theme,
    ColorScheme colorScheme,
    TargetsSummaryModel summary,
  ) {
    final accents = M3StatusColors.of(context).accents;
    final activeTarget = _activeTargetItem;
    final items = summary.items;
    Widget centered(Widget child) =>
        Align(alignment: Alignment.center, child: child);
    TextStyle bold(Color? color) =>
        (theme.textTheme.bodyMedium ?? const TextStyle()).copyWith(
          fontWeight: FontWeight.w700,
          color: color,
        );

    DataRow rowFor(TargetComparisonModel item) {
      final isSelected = item.id == activeTarget?.id;
      // Future periods have no sales yet: «—», never 0.
      final noSales = !item.hasActuals;
      final isPositive = item.varianceRevenueEgp >= 0;
      final status = TargetAchievementStatus.fromPct(
        noSales ? null : item.achievementRevPct,
        hasActuals: !noSales,
      );
      final periodLabel = TargetTableFormat.period(
        year: item.year,
        month: item.month,
        monthLabel: item.monthLabel,
      );
      final scopeLabel = TargetTableFormat.scope(
        branch: _displayBranch(item.branchName),
        category: item.category,
      );
      final periodTip = item.monthLabel.trim();
      return DataRow(
        key: ValueKey('targets_row_${item.id}'),
        selected: isSelected,
        onSelectChanged: (_) {
          setState(() => _selectedTargetId = item.id);
          _openBreakdown(item);
        },
        cells: [
          DataCell(
            centered(
              _sellOutLine(
                item.chainDisplayName,
                column: 0,
                key: ValueKey('targets_chain_${item.id}'),
                tooltip: item.chainDisplayName,
                style: bold(null),
              ),
            ),
          ),
          DataCell(
            centered(
              _sellOutLine(
                periodLabel,
                column: 1,
                key: ValueKey('targets_period_${item.id}'),
                tooltip: periodTip.isNotEmpty && periodTip != periodLabel
                    ? periodTip
                    : null,
              ),
            ),
          ),
          DataCell(
            centered(
              _sellOutLine(
                scopeLabel,
                column: 2,
                key: ValueKey('targets_scope_${item.id}'),
                tooltip: scopeLabel,
              ),
            ),
          ),
          DataCell(
            centered(
              _sellOutLine(
                TargetTableFormat.money(item.targetRevenueEgp),
                column: 3,
                key: ValueKey('targets_target_money_${item.id}'),
                tooltip: TargetTableFormat.moneyExact(item.targetRevenueEgp),
                style: bold(null),
              ),
            ),
          ),
          DataCell(
            centered(
              noSales
                  ? _sellOutCap(
                      4,
                      Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            '—',
                            key: ValueKey('targets_actual_dash_${item.id}'),
                            style: bold(colorScheme.onSurfaceVariant),
                          ),
                          Text(
                            'لا توجد مبيعات بعد',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.center,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    )
                  : _sellOutLine(
                      TargetTableFormat.money(item.actualRevenueEgp),
                      column: 4,
                      key: ValueKey('targets_actual_money_${item.id}'),
                      tooltip:
                          TargetTableFormat.moneyExact(item.actualRevenueEgp),
                      style: bold(colorScheme.primary),
                    ),
            ),
          ),
          DataCell(
            centered(
              noSales
                  ? _sellOutCap(
                      5,
                      Text('—', style: bold(colorScheme.onSurfaceVariant)),
                    )
                  : _sellOutLine(
                      item.varianceRevenueEgp >= 0.5
                          ? '\u2066+${TargetTableFormat.money(item.varianceRevenueEgp)}\u2069'
                          : TargetTableFormat.money(item.varianceRevenueEgp),
                      column: 5,
                      key: ValueKey('targets_gap_money_${item.id}'),
                      tooltip: TargetTableFormat.moneyExact(
                        item.varianceRevenueEgp,
                      ),
                      style: bold(
                        isPositive ? accents.positive : colorScheme.error,
                      ),
                    ),
            ),
          ),
          DataCell(
            centered(
              _sellOutLine(
                TargetTableFormat.quantity(
                  actual: noSales ? null : item.actualUnits,
                  target: item.targetUnits,
                  unit: _unitLabelAr,
                ),
                column: 6,
                key: ValueKey('targets_qty_${item.id}'),
                tooltip: TargetTableFormat.quantityExact(
                  actual: noSales ? null : item.actualUnits,
                  target: item.targetUnits,
                  unit: _unitLabelAr,
                ),
                style: bold(null),
              ),
            ),
          ),
          DataCell(
            centered(
              _sellOutCap(
                7,
                KeyedSubtree(
                  key: ValueKey('targets_achievement_${item.id}'),
                  child: TargetStatusPill(status: status, compact: true),
                ),
              ),
            ),
          ),
          DataCell(
            centered(
              _sellOutCap(
                8,
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _targetIconButton(
                      key: ValueKey('targets_breakdown_${item.id}'),
                      tooltip: 'توزيع المستهدف على الفروع والأصناف',
                      icon: Icons.account_tree_rounded,
                      onPressed: () => _openBreakdown(item),
                    ),
                    _targetIconButton(
                      tooltip: 'تعديل المستهدف',
                      icon: Icons.edit_rounded,
                      onPressed: () => _openTargetFormDialog(existing: item),
                    ),
                    _targetIconButton(
                      tooltip: 'حذف المستهدف',
                      icon: Icons.delete_outline_rounded,
                      color: colorScheme.error,
                      onPressed: () => _deleteTarget(item),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      );
    }

    const headers = <String>[
      'السلسلة',
      'الفترة',
      'النطاق',
      'المستهدف',
      'المحقق (ج.م)',
      'الفرق (ج.م)',
      'الكمية',
      'التحقيق %',
      'إجراءات',
    ];

    final Widget body;
    if (_isLoading) {
      body = const Padding(
        padding: TashilInsets.allXxl,
        child: TashilLoadingState(),
      );
    } else if (_loadFailed) {
      body = TashilErrorState(
        key: const ValueKey('targets_load_error'),
        title: 'تعذّر تحميل المستهدفات',
        message: 'حصلت مشكلة أثناء التحميل. جرّب تاني.',
        onRetry: _loadTargets,
      );
    } else if (items.isEmpty) {
      body = TashilEmptyState(
        icon: Icons.account_tree_rounded,
        title: 'مفيش مستهدفات للفترة دي',
        message:
            'ضيف مستهدف عشان تقارنه بالمحقق على مستوى الشهور والفروع والأصناف.',
        action: FilledButton.icon(
          onPressed: _openAddTargetEntry,
          icon: const Icon(Icons.add_task_rounded),
          label: const Text('إضافة مستهدف'),
        ),
      );
    } else {
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.all(TashilSpacing.lg),
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: TashilSpacing.lg,
              runSpacing: TashilSpacing.xs,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.layers_rounded, color: colorScheme.primary),
                    TashilGap.hSm,
                    Text(
                      'المستهدف مقابل المحقق',
                      style: theme.textTheme.titleMedium,
                    ),
                  ],
                ),
                Text(
                  'دوس على المستهدف عشان تشوف توزيعه على الفروع والأصناف.',
                  style: theme.textTheme.bodySmall
                      ?.copyWith(color: colorScheme.primary),
                ),
              ],
            ),
          ),
          // Left as a raw DataTable: the 9 columns are capped to fit the live
          // 1280 shell without horizontal scroll, which TashilDataTable (no
          // column spacing / flex control) cannot do.
          TableScrollContainer(
            key: const ValueKey('targets_main_table'),
            showSwipeHint: true,
            columnFlex: _sellOutColMax,
            child: DataTable(
              showCheckboxColumn: false,
              headingRowColor: WidgetStatePropertyAll(
                colorScheme.surfaceContainerHigh.withValues(alpha: 0.5),
              ),
              columnSpacing: TashilSpacing.xs,
              horizontalMargin: TashilSpacing.xs,
              headingRowHeight: 40,
              dataRowMinHeight: 40,
              dataRowMaxHeight: 64,
              headingTextStyle: theme.textTheme.labelMedium
                  ?.copyWith(color: colorScheme.onSurfaceVariant),
              dataTextStyle: theme.textTheme.bodyMedium
                  ?.copyWith(color: colorScheme.onSurface),
              columns: [
                for (final (i, h) in headers.indexed)
                  DataColumn(
                    headingRowAlignment: M3TableText.headingAlignment,
                    label: _sellOutCap(i, M3TableText(h, maxLines: 1)),
                  ),
              ],
              rows: [for (final item in items) rowFor(item)],
            ),
          ),
        ],
      );
    }

    return Container(
      key: const ValueKey('targets_chain_table_section'),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerLow,
        borderRadius: TashilRadius.mediumBorder,
        border: Border.all(
          color: colorScheme.outlineVariant.withValues(alpha: 0.5),
        ),
      ),
      child: body,
    );
  }

  Future<void> _deleteTarget(TargetComparisonModel item) async {
    try {
      await widget.apiClient.deleteTarget(
        id: item.id,
        targetType: widget.targetType,
      );
      if (!mounted) return;
      M3Feedback.showSuccess(context, 'تم حذف المستهدف بنجاح');
      _repo.invalidateAll();
      await _loadTargets();
    } catch (e) {
      debugPrint('Target delete failed: $e');
      if (!mounted) return;
      M3Feedback.showError(context, 'تعذّر حذف المستهدف. جرّب تاني.');
    }
  }

  Future<void> _openBreakdown(TargetComparisonModel item) async {
    // Sell-Out option B: full-page detail inside the content area (not the
    // modal breakdown dialog). Sell-In keeps the existing workspace flow.
    if (!_isSellIn) {
      _setDetailTarget(item);
      return;
    }
    return showTargetBreakdownDialog(
      context,
      repository: _repo,
      target: item,
    );
  }

  Widget _buildKpiCard({
    required String titleAr,
    required String value,
    required String subtitleAr,
    required IconData icon,
    required Color color,
    String? titleTooltip,
    String? subtitleTooltip,
  }) {
    return TargetKpiCard(
      key: ValueKey('targets_kpi_card_$titleAr'),
      title: titleAr,
      value: value,
      subtitle: subtitleAr,
      icon: icon,
      color: color,
      titleTooltip: titleTooltip,
      subtitleTooltip: subtitleTooltip,
    );
  }

  static String _signedCompactEgp(double amount) {
    if (amount < 0) return CurrencyFormatter.formatCompactEGP(amount);
    if (amount == 0) return CurrencyFormatter.formatCompactEGP(0);
    return '\u2066+${CurrencyFormatter.formatCompactEGP(amount)}\u2069';
  }
}
