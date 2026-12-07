import 'package:flutter/material.dart';
import '../../../../core/widgets/app_icons.dart';
import '../../../../core/network/api_client.dart';
import '../../../../core/utils/shared_display_prefix.dart';
import '../../../../core/widgets/m3_feedback.dart';
import '../../domain/branch_growth.dart';
import 'barcode_scanner_dialog.dart';
import 'sell_table_shared.dart';
import 'package:tashil_web/core/design/components/tashil_button_group.dart';
import 'package:tashil_web/core/design/components/tashil_card.dart';
import 'package:tashil_web/core/design/components/tashil_date_field.dart';
import 'package:tashil_web/core/design/components/tashil_dialogs.dart';
import 'package:tashil_web/core/design/components/tashil_filter_chip_group.dart';
import 'package:tashil_web/core/design/components/tashil_search_field.dart';
import 'package:tashil_web/core/design/tokens.dart';

/// Filters of the Sell-Out data tab: search (debounced), chain chips, branch
/// and category pickers (cascading: the chain narrows the branches), date
/// range, and the upload / print / CSV export actions.
class CascadingFilterToolbar extends StatefulWidget {
  final String? selectedChain;
  final String? selectedStoreId;
  final String? selectedCategory;
  final DateTimeRange? selectedDateRange;
  final int? selectedYear;
  final String searchQuery;
  final List<String>? availableCategories;
  final Map<String, List<Map<String, String>>>? chainStoresOverride;
  final ValueChanged<String?> onChainChanged;
  final ValueChanged<String?> onStoreChanged;
  final ValueChanged<String?> onCategoryChanged;
  final ValueChanged<DateTimeRange?>? onDateRangeChanged;
  final ValueChanged<int?>? onYearChanged;
  final ValueChanged<String> onSearchChanged;
  final VoidCallback onExportExcel;
  final VoidCallback? onExportPdf;
  final VoidCallback? onUpload;
  final bool isUploading;

  const CascadingFilterToolbar({
    super.key,
    required this.selectedChain,
    required this.selectedStoreId,
    required this.selectedCategory,
    this.selectedDateRange,
    this.selectedYear,
    required this.searchQuery,
    this.availableCategories,
    this.chainStoresOverride,
    required this.onChainChanged,
    required this.onStoreChanged,
    required this.onCategoryChanged,
    this.onDateRangeChanged,
    this.onYearChanged,
    required this.onSearchChanged,
    required this.onExportExcel,
    this.onExportPdf,
    this.onUpload,
    this.isUploading = false,
  });

  @override
  State<CascadingFilterToolbar> createState() => _CascadingFilterToolbarState();
}

class _CascadingFilterToolbarState extends State<CascadingFilterToolbar> {
  static const String _allValue = 'all';
  late final TextEditingController _searchController;

  @override
  void initState() {
    super.initState();
    _searchController = TextEditingController(text: widget.searchQuery);
  }

  @override
  void didUpdateWidget(covariant CascadingFilterToolbar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.searchQuery != oldWidget.searchQuery &&
        widget.searchQuery != _searchController.text) {
      _searchController.text = widget.searchQuery;
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _openBarcodeScanner() async {
    final scanned = await BarcodeScannerDialog.show(context);
    if (!mounted) return;
    if (scanned != null && scanned.trim().isNotEmpty) {
      final code = scanned.trim();
      setState(() {
        _searchController.text = code;
      });
      widget.onSearchChanged(code);
      M3Feedback.showSuccess(context, 'تم مسح الباركود: $code');
    }
  }

  String _formatDate(DateTime dt) {
    final y = dt.year.toString().padLeft(4, '0');
    final m = dt.month.toString().padLeft(2, '0');
    final d = dt.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  Future<void> _showDateRangeDialog(BuildContext context) async {
    DateTime? tempStart = widget.selectedDateRange?.start ?? DateTime(2026, 1, 1);
    DateTime? tempEnd = widget.selectedDateRange?.end ?? DateTime(2026, 1, 31);
    final firstDate = DateTime(2020, 1, 1);
    final lastDate = DateTime(2030, 12, 31);

    await showTashilDialog<void>(
      context: context,
      builder: (dialogCtx) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            final theme = Theme.of(context);
            return TashilDialog(
              title: 'الفترة',
              content: SizedBox(
                width: double.maxFinite,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text('اختيارات سريعة', style: theme.textTheme.labelLarge),
                    TashilGap.sm,
                    TashilButtonGroup(
                      size: TashilButtonSize.xs,
                      items: [
                        TashilButtonItem(
                          label: 'يناير 2026',
                          icon: Icons.verified_rounded,
                          onPressed: () => setDialogState(() {
                            tempStart = DateTime(2026, 1, 1);
                            tempEnd = DateTime(2026, 1, 31);
                          }),
                        ),
                        TashilButtonItem(
                          label: 'آخر 7 أيام',
                          onPressed: () => setDialogState(() {
                            final now = DateTime.now();
                            tempStart = now.subtract(const Duration(days: 7));
                            tempEnd = now;
                          }),
                        ),
                        TashilButtonItem(
                          label: 'آخر 30 يومًا',
                          onPressed: () => setDialogState(() {
                            final now = DateTime.now();
                            tempStart = now.subtract(const Duration(days: 30));
                            tempEnd = now;
                          }),
                        ),
                        TashilButtonItem(
                          label: 'سنة ${DateTime.now().year}',
                          onPressed: () => setDialogState(() {
                            tempStart = DateTime(DateTime.now().year, 1, 1);
                            tempEnd = DateTime(DateTime.now().year, 12, 31);
                          }),
                        ),
                      ],
                    ),
                    TashilGap.lg,
                    TashilDateField(
                      key: const ValueKey('sellout_date_range_from'),
                      label: 'من',
                      value: tempStart,
                      firstDate: firstDate,
                      lastDate: lastDate,
                      onChanged: (d) => setDialogState(() => tempStart = d),
                    ),
                    TashilGap.lg,
                    TashilDateField(
                      key: const ValueKey('sellout_date_range_to'),
                      label: 'إلى',
                      value: tempEnd,
                      firstDate: firstDate,
                      lastDate: lastDate,
                      onChanged: (d) => setDialogState(() => tempEnd = d),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () {
                    widget.onDateRangeChanged?.call(null);
                    Navigator.of(dialogCtx).pop();
                  },
                  child: const Text('إعادة الضبط'),
                ),
                TextButton(
                  onPressed: () => Navigator.of(dialogCtx).pop(),
                  child: const Text('إلغاء'),
                ),
                FilledButton(
                  key: const ValueKey('apply_date_range_button'),
                  onPressed: () {
                    if (tempStart != null && tempEnd != null) {
                      final start =
                          tempStart!.isBefore(tempEnd!) ? tempStart! : tempEnd!;
                      final end =
                          tempEnd!.isAfter(tempStart!) ? tempEnd! : tempStart!;
                      widget.onDateRangeChanged
                          ?.call(DateTimeRange(start: start, end: end));
                    }
                    Navigator.of(dialogCtx).pop();
                  },
                  child: const Text('تطبيق'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  Widget _labelled(ThemeData theme, String label, Widget control) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: theme.textTheme.labelLarge),
          TashilGap.sm,
          control,
        ],
      );

  Future<void> _pickFromDialog({
    required String title,
    required List<TashilChoice<String>> choices,
    required String selected,
    required ValueChanged<String?> onPicked,
  }) async {
    final picked = await showTashilChoiceDialog<String>(
      context,
      title: title,
      choices: choices,
      selected: selected,
    );
    if (picked == null) return;
    onPicked(picked == _allValue ? null : picked);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    final selectedChain = widget.selectedChain;
    final selectedStoreId = widget.selectedStoreId;
    final selectedCategory = widget.selectedCategory;
    final availableCategories = widget.availableCategories;
    final chainStoresOverride = widget.chainStoresOverride;
    final onChainChanged = widget.onChainChanged;
    final onStoreChanged = widget.onStoreChanged;
    final onCategoryChanged = widget.onCategoryChanged;
    final onDateRangeChanged = widget.onDateRangeChanged;
    final onSearchChanged = widget.onSearchChanged;
    final onExportExcel = widget.onExportExcel;
    final onExportPdf = widget.onExportPdf;
    final selectedDateRange = widget.selectedDateRange;

    final defaultFathallaStores = ApiClient.defaultFathalla34Branches.map((b) {
      return {
        'id': b['id'].toString(),
        'name': b['branch_name'].toString(),
      };
    }).toList();

    final defaultChainStores = <String, List<Map<String, String>>>{
      'fathalla': defaultFathallaStores,
    };

    final chainStores = (chainStoresOverride != null && chainStoresOverride.isNotEmpty)
        ? Map<String, List<Map<String, String>>>.from(chainStoresOverride)
        : defaultChainStores;

    if (!chainStores.containsKey('fathalla') || chainStores['fathalla']!.length < 10) {
      chainStores['fathalla'] = defaultFathallaStores;
    }

    List<Map<String, String>> availableStores;
    if (selectedChain != null) {
      availableStores = chainStores[selectedChain] ?? const <Map<String, String>>[];
    } else {
      final all = <Map<String, String>>[];
      final seenIds = <String>{};
      for (final storesList in chainStores.values) {
        for (final st in storesList) {
          if (seenIds.add(st['id']!)) {
            all.add(st);
          }
        }
      }
      availableStores = all.isNotEmpty ? all : defaultFathallaStores;
    }

    // «غير موزع على فرع» stays pickable (to inspect unallocated revenue) but
    // sorts last and is never counted as a branch (matches the KPI card).
    availableStores = [
      ...availableStores.where((s) => isRealBranch(s['id'] ?? '', s['name'] ?? '')),
      ...availableStores.where((s) => !isRealBranch(s['id'] ?? '', s['name'] ?? '')),
    ];
    final realStoreCount = realStoreMapCount(availableStores);

    final validStoreId = (selectedStoreId != null &&
            availableStores.any((s) => s['id'] == selectedStoreId))
        ? selectedStoreId
        : null;

    final categories = (availableCategories != null && availableCategories.isNotEmpty)
        ? List<String>.from(availableCategories)
        : List<String>.from(ApiClient.defaultAdco27Categories);

    for (final cat in ApiClient.defaultAdco27Categories) {
      if (!categories.contains(cat)) {
        categories.add(cat);
      }
    }
    if (selectedCategory != null &&
        selectedCategory.isNotEmpty &&
        !categories.contains(selectedCategory)) {
      categories.add(selectedCategory);
    }

    final hasDateRange = selectedDateRange != null;
    final dateRangeLabel = hasDateRange
        ? '${_formatDate(selectedDateRange.start)} – ${_formatDate(selectedDateRange.end)}'
        : 'الفترة';

    final storeLabels = displayNamesWithoutSharedPrefix(
      availableStores.map((s) => s['name'] ?? ''),
    );
    String storeLabel(Map<String, String> s) =>
        storeLabels[s['name']!] ?? s['name']!;

    Widget buildSearchRow() {
      return Row(
        children: [
          Flexible(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420.0),
              child: TashilSearchField(
                key: const ValueKey('sellout_search_field'),
                controller: _searchController,
                hintText: 'ابحث بالصنف أو الباركود',
                onDebouncedChanged: onSearchChanged,
              ),
            ),
          ),
          TashilGap.hSm,
          IconButton(
            key: const ValueKey('barcode_camera_scanner_button'),
            icon: const Icon(Icons.qr_code_scanner_rounded),
            color: theme.colorScheme.primary,
            tooltip: 'امسح الباركود',
            onPressed: _openBarcodeScanner,
          ),
        ],
      );
    }

    Widget buildChainChips() {
      return _labelled(
        theme,
        'السلسلة',
        TashilFilterChipGroup<String>(
          key: const ValueKey('sellout_chain_dropdown'),
          singleSelect: true,
          options: const [
            TashilChipOption(_allValue, 'كل السلاسل'),
            TashilChipOption('fathalla', 'فتح الله'),
            TashilChipOption('beet-elgomla', 'بيت الجملة'),
            TashilChipOption('institutions', 'المؤسسات'),
            TashilChipOption('carrefour', 'كارفور'),
            TashilChipOption('gomla', 'جملة ماركت'),
            TashilChipOption('spinneys', 'سبينيس'),
          ],
          selected: {selectedChain ?? _allValue},
          onChanged: (s) {
            final v = s.first;
            onChainChanged(v == _allValue ? null : v);
            onStoreChanged(null);
          },
        ),
      );
    }

    String? storeNameOf(String? id) {
      if (id == null) return null;
      for (final s in availableStores) {
        if (s['id'] == id) return storeLabel(s);
      }
      return null;
    }

    Widget buildPickers() {
      return TashilButtonGroup(
        items: [
          TashilButtonItem(
            key: const ValueKey('sellout_store_dropdown'),
            label: validStoreId == null
                ? 'كل الفروع ($realStoreCount)'
                : (storeNameOf(validStoreId) ?? validStoreId),
            icon: AppIcons.storeMatrix,
            kind: validStoreId == null
                ? TashilButtonKind.outlined
                : TashilButtonKind.tonal,
            onPressed: () => _pickFromDialog(
              title: 'اختار الفرع',
              selected: validStoreId ?? _allValue,
              choices: [
                TashilChoice(
                    value: _allValue,
                    label: 'كل الفروع ($realStoreCount)'),
                for (final s in availableStores)
                  TashilChoice(value: s['id']!, label: storeLabel(s)),
              ],
              onPicked: onStoreChanged,
            ),
          ),
          TashilButtonItem(
            key: const ValueKey('sellout_category_dropdown'),
            label: (selectedCategory == null || selectedCategory.isEmpty)
                ? 'كل الفئات'
                : selectedCategory,
            icon: Icons.category_rounded,
            kind: (selectedCategory == null || selectedCategory.isEmpty)
                ? TashilButtonKind.outlined
                : TashilButtonKind.tonal,
            onPressed: () => _pickFromDialog(
              title: 'اختار الفئة',
              selected: (selectedCategory == null || selectedCategory.isEmpty)
                  ? _allValue
                  : selectedCategory,
              choices: [
                const TashilChoice(value: _allValue, label: 'كل الفئات'),
                for (final cat in categories)
                  TashilChoice(value: cat, label: cat),
              ],
              onPicked: onCategoryChanged,
            ),
          ),
        ],
      );
    }

    Widget buildYearSelector() {
      if (widget.onYearChanged == null) return const SizedBox.shrink();
      final activeYr = widget.selectedYear ?? DateTime.now().year;
      final nowYr = DateTime.now().year;
      final years = [nowYr, nowYr - 1, nowYr - 2];
      return KeyedSubtree(
        key: const ValueKey('sellout_year_selector_pill'),
        child: TashilConnectedButtonGroup<int>(
          shape: TashilConnectedShape.pill,
          showCheckmark: false,
          segments: [
            for (final y in years) TashilSegment(value: y, label: '$y'),
            const TashilSegment(value: 0, label: 'كل السنوات'),
          ],
          selected: [...years, 0].contains(activeYr) ? activeYr : nowYr,
          onChanged: (val) => widget.onYearChanged!(val),
        ),
      );
    }

    Widget buildScopeButtons() {
      return TashilButtonGroup(
        items: [
          TashilButtonItem(
            key: const ValueKey('sellout_date_range_chip'),
            label: dateRangeLabel,
            icon: Icons.date_range_rounded,
            kind: hasDateRange
                ? TashilButtonKind.tonal
                : TashilButtonKind.outlined,
            onPressed: () => _showDateRangeDialog(context),
          ),
          if (hasDateRange)
            TashilButtonItem(
              key: const ValueKey('sellout_date_range_clear'),
              label: 'مسح الفترة',
              icon: Icons.close_rounded,
              kind: TashilButtonKind.text,
              onPressed: () => onDateRangeChanged?.call(null),
            ),
        ],
      );
    }

    Widget buildActionButtons() {
      return TashilButtonGroup(
        items: [
          if (widget.onUpload != null)
            TashilButtonItem(
              key: const ValueKey('upload_sellout_button'),
              label: 'رفع ملف Sell-Out',
              icon: AppIcons.uploadFile,
              kind: TashilButtonKind.tonal,
              isLoading: widget.isUploading,
              onPressed: widget.onUpload,
            ),
          if (onExportPdf != null)
            TashilButtonItem(
              key: const ValueKey('export_pdf_button'),
              label: 'طباعة',
              icon: AppIcons.print,
              kind: TashilButtonKind.tonal,
              onPressed: onExportPdf,
            ),
          TashilButtonItem(
            key: const ValueKey('export_excel_button'),
            label: kSellExportLabel,
            icon: AppIcons.fileDownload,
            kind: TashilButtonKind.outlined,
            tooltip: 'تصدير كل الصفوف المفلترة (CSV)',
            onPressed: onExportExcel,
          ),
        ],
      );
    }

    return TashilCard(
      padding: TashilInsets.allLg,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final isNarrow = constraints.maxWidth < 750.0;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              buildSearchRow(),
              TashilGap.lg,
              buildChainChips(),
              TashilGap.lg,
              buildPickers(),
              TashilGap.lg,
              if (widget.onYearChanged != null) ...[
                buildYearSelector(),
                TashilGap.lg,
              ],
              if (isNarrow) ...[
                buildScopeButtons(),
                TashilGap.sm,
                buildActionButtons(),
              ] else
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Flexible(child: buildScopeButtons()),
                    const Spacer(),
                    buildActionButtons(),
                  ],
                ),
            ],
          );
        },
      ),
    );
  }
}
