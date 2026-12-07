import 'package:tashil_web/core/widgets/atomic_numeric_text.dart';
import 'package:tashil_web/core/widgets/hyphenated_code_text.dart';
import 'package:tashil_web/core/utils/sheet_name_utils.dart';
import 'package:tashil_web/core/utils/shared_display_prefix.dart';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../../../core/utils/export_columns.dart';
import '../../../../core/data/cache_store.dart';
import '../../../../core/data/result.dart';
import '../../data/target_repository.dart';
import '../../../../core/layout/m3_content_boundary.dart';
import '../../../../core/network/api_client.dart';
import '../../../../core/testing/test_semantics.dart';
import '../../data/sell_out_explorer_repository.dart';
import '../../domain/branch_brand_filter.dart';
import '../../domain/branch_growth.dart';
import '../../domain/sell_out_upload_flow.dart';
import '../../domain/archive_delete_copy.dart';
import '../../../../core/network/backend_http.dart';
import '../../../../core/utils/currency_formatter.dart';
import '../../../../core/utils/cost_coverage.dart';
import '../../../../core/utils/bidi_text.dart';
import '../../../../core/utils/app_date_format.dart';
import '../../../../core/utils/excel_export_service.dart';
import '../../../../core/utils/web_file_helper.dart';
import '../../../../core/widgets/app_icons.dart';
import '../../../../core/widgets/archive_actions_group.dart';
import '../../../../core/widgets/m3_feedback.dart';
import '../../../../core/widgets/m3_responsive_tab_bar.dart';
import '../../../product_master/presentation/screens/product_master_screen.dart';
import '../widgets/cascading_filter_toolbar.dart';
import '../widgets/sell_table_shared.dart';
import '../widgets/target_management_panel.dart';
import '../widgets/virtualized_sku_table.dart';
import '../../../../core/data/data_refresh_mixin.dart';
import '../../../../core/widgets/m3_toolbar_button.dart';
import '../../../../core/widgets/m3_equal_height_grid.dart';
import '../../../../core/widgets/table_scroll_container.dart';
import 'package:tashil_web/core/design/components/tashil_banner.dart';
import 'package:tashil_web/core/design/components/tashil_button_group.dart';
import 'package:tashil_web/core/design/components/tashil_card.dart';
import 'package:tashil_web/core/design/components/tashil_kpi_card.dart';
import 'package:tashil_web/core/design/components/tashil_data_table.dart';
import 'package:tashil_web/core/design/components/tashil_dialogs.dart';
import 'package:tashil_web/core/design/components/tashil_filter_chip_group.dart';
import 'package:tashil_web/core/design/components/tashil_search_field.dart';
import 'package:tashil_web/core/design/components/tashil_states.dart';
import 'package:tashil_web/core/design/components/tashil_status_tag.dart';
import 'package:tashil_web/core/design/tokens.dart';
import 'package:tashil_web/core/design/typography.dart';
import 'package:tashil_web/features/sell_out_analytics/presentation/widgets/chain_default_terms_note.dart';

/// SellOutExplorerScreen provides comprehensive retailer Sell-Out analytics:
/// - Tab 0: Sell-Out Data & Operations (Transactions Table, 4 KPI cards, Upload & Export Actions)
/// - Tab 1: Performance & Branch Analytics (Pareto 80/20 Analysis, Brand & Branch Velocity Breakdown)
/// - Tab 2: Target Management (Sell-Out) (Monthly Targets, Actual vs Target Gap & Tracking)
/// - Tab 3: Uploaded Sheets (Sell-Out Cumulative Excel Sheets Archive: Replace, Download, Delete)
class SellOutExplorerScreen extends StatefulWidget {
  final ApiClient apiClient;

  /// Optional injected repository (tests); defaults to one wrapping [apiClient].
  final SellOutExplorerRepository? repository;

  /// Tab shown first (2 = Sell-Out targets, used when jumping from the
  /// derived Sell-In targets). Defaults to the data tab.
  final int initialTab;

  const SellOutExplorerScreen({
    super.key,
    required this.apiClient,
    this.repository,
    this.initialTab = 0,
  });

  @override
  State<SellOutExplorerScreen> createState() => _SellOutExplorerScreenState();
}

class _SellOutExplorerScreenState extends State<SellOutExplorerScreen>
    with DataRefreshMixin<SellOutExplorerScreen> {
  /// Width cap of the official-name cell: name (<= 2 lines) + nested item
  /// code (1 line).
  static const double _priceColName = 196;

  static Widget _priceCell(
    String text, {
    TextStyle? style,
    Key? key,
    required double maxWidth,
    TextAlign textAlign = TextAlign.center,
  }) {
    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: maxWidth),
      child: AtomicNumericText(
        text,
        key: key,
        maxWidth: maxWidth,
        textAlign: textAlign,
        style: style,
      ),
    );
  }

  /// One-line short headings capped so the 11-column price table fits the
  /// live 1280+sidebar shell; the full wording lives in [tooltip].
  static DataColumn _priceHeading(
    String label, {
    bool numeric = true,
    bool center = true,
    double maxWidth = 88,
    String? tooltip,
  }) {
    return DataColumn(
      numeric: numeric,
      tooltip: tooltip,
      headingRowAlignment: center ? MainAxisAlignment.center : null,
      label: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: Text(
          label,
          maxLines: 1,
          softWrap: false,
          overflow: TextOverflow.ellipsis,
          textAlign: center ? TextAlign.center : TextAlign.start,
        ),
      ),
    );
  }

  static const double _branchRankWidth = 28.0;

  static const double _priceColUnitsPer = 72;
  static const double _priceColUnits = 54;
  static const double _priceColCartons = 58;
  static const double _priceColList = 64;
  static const double _priceColSell = 56;
  static const double _priceColDelta = 56;
  static const double _priceColFactory = 88;
  static const double _priceColNetCarton = 96;
  static const double _priceColNetSales = 76;
  static const double _priceColMargin = 80;

  static const List<double> _priceMatrixFlex = [
    _priceColName,
    _priceColUnitsPer,
    _priceColUnits,
    _priceColCartons,
    _priceColList,
    _priceColSell,
    _priceColDelta,
    _priceColFactory,
    _priceColNetCarton,
    _priceColNetSales,
    _priceColMargin,
  ];

  static List<DataColumn> get _priceMatrixColumns => [
        _priceHeading('الصنف الرسمي',
            numeric: false, center: false, maxWidth: _priceColName),
        _priceHeading('وحدات/كرتونة', maxWidth: _priceColUnitsPer),
        _priceHeading('الوحدات', maxWidth: _priceColUnits),
        _priceHeading('الكراتين', maxWidth: _priceColCartons),
        _priceHeading('سعر القائمة',
            maxWidth: _priceColList, tooltip: 'سعر القائمة (شامل الضريبة)'),
        _priceHeading('سعر البيع',
            maxWidth: _priceColSell, tooltip: 'سعر البيع الفعلي'),
        _priceHeading('فرق السعر',
            maxWidth: _priceColDelta, tooltip: 'فرق السعر %'),
        _priceHeading('تكلفة المصنع/ق',
            maxWidth: _priceColFactory, tooltip:
                'تكلفة السلسلة للقطعة بدون ضريبة × (1 − خصم الفاتورة) × (1 − الخصم الإضافي) — الخصم الإضافي بيتسلّم برا الفاتورة'),
        _priceHeading('صافي سعر الكرتونة',
            maxWidth: _priceColNetCarton,
            tooltip: 'صافي سعر الكرتونة (فاتورة)'),
        _priceHeading('صافي المبيعات', maxWidth: _priceColNetSales),
        _priceHeading('الهامش',
            maxWidth: _priceColMargin,
            tooltip: 'هامش السلسلة — محسوب على التكلفة بعد الخصم الإضافي'),
      ];

  @override
  void onBackendDataChanged() {
    _loadAllData();
  }

  // Active Tab Index
  // 0: Sell-Out Data & Operations
  // 1: Performance & Branch Analytics
  // 2: Target Management (Sell-Out)
  // 3: Uploaded Sheets (Archive)
  int _activeTab = 0;

  /// When true, the Sell-Out tab bar is replaced by the target detail page.
  bool _targetsDetailOpen = false;

  // Tab 0 Filter & Transaction State
  String? selectedChain;
  String? selectedStoreId;
  String? selectedCategory;
  DateTimeRange? selectedDateRange;
  static int get _currentYear => DateTime.now().year;
  static List<int> get _recentYears =>
      [_currentYear, _currentYear - 1, _currentYear - 2];
  int _selectedYear = DateTime.now().year;
  // Bumped on every _loadRecords call; a response whose seq is stale (the user changed year/filters
  // while it was in flight) is dropped so it cannot overwrite the newer selection.
  int _recordsLoadSeq = 0;
  int _selectedMonth = 0; // 0 = All Months (كل الشهور), 1..12 = Jan..Dec
  String searchQuery = '';
  bool isLoading = true;
  String? _loadError;
  bool _isUploading = false;
  String? _replacingFileId;
  List<SellOutRecordModel> records = [];
  SellOutRecordsSummaryModel _recordsSummary =
      const SellOutRecordsSummaryModel();
  List<String> _availableCategories = [];
  Map<String, List<Map<String, String>>> _chainStores = {};

  // Full-Width Chain Branches Sales Ranking Chart State
  String _chartChain = 'fathalla'; // Default to Fathalla (فتح الله)
  bool _chartSortAscending = false; // false = High to Low (الأعلى للأقل)
  bool _branchChartExpanded = false; // Branch ranking chart starts collapsed
  List<StoreBenchmarkItem> _branchChartItems = const [];
  Map<String, StoreBenchmarkItem> _prevYearBranchMap = const {};
  double _prevYearTotalChainRevenue = 0.0;

  /// Selected-year totals restricted to months present last year — YoY only.
  Map<String, StoreBenchmarkItem> _yoyCurrentBranchMap = const {};
  double _yoyCurrentTotalChainRevenue = 0.0;

  /// Calendar months compared like-for-like (present in both years); empty when unknown.
  List<int> _matchedYoyMonths = const [];

  /// Calendar months with data in the selected year (from the matrix period); empty when unknown.
  List<int> _selectedYearMonths = const [];

  // Tab 1: Performance & Branch Analytics State
  String _perfChain = 'all';
  String _perfBrand = 'all';

  /// True while store-matrix is refetching for a brand change. SKU KPIs update
  /// client-side immediately; branch KPIs/table show a loading state instead of
  /// stale all-brand (or previous-brand) matrix numbers.
  bool _isPerfBrandMatrixLoading = false;
  String _perfSearch = '';
  String _perfGrowthStatusFilter =
      'all'; // 'all', 'growing', 'declining', 'new_branch'
  String _priceMatrixFilter =
      'all'; // 'all', 'healthy', 'low_margin', 'negative_margin', 'promo'
  late final TextEditingController _perfSearchController;

  // Tab 3: Uploaded Sell-Out Excel Sheets Archive State
  bool _isLoadingArchive = false;
  List<ArchivedExcelFileModel> _archivedSellOutFiles = const [];

  /// The last list load failed (after transient retries): show an error with
  /// retry, never a misleading "no files" empty state.
  bool _archiveLoadFailed = false;
  String _archiveUploadChain = 'fathalla';
  int _archiveUploadYear = 0; // 0 = Auto-detect from sheet
  int _archiveUploadMonth = 0; // 0 = Auto-detect from sheet
  String? _deletingFileId;

  late String _lastTenantId;
  late SellOutExplorerRepository _repo;

  // Scroll Controllers for Responsive Data Tables & Branch Chart
  late final ScrollController _branchChartScrollController;
  late final ScrollController _archiveSheetsScrollController;

  @override
  void initState() {
    super.initState();
    _activeTab = widget.initialTab.clamp(0, 3);
    _perfSearchController = TextEditingController();
    _branchChartScrollController = ScrollController();
    _archiveSheetsScrollController = ScrollController();
    _repo = widget.repository ?? SellOutExplorerRepository(widget.apiClient);
    _lastTenantId = widget.apiClient.tenantId;
    _loadAllData();
  }

  @override
  void dispose() {
    _perfSearchController.dispose();
    _branchChartScrollController.dispose();
    _archiveSheetsScrollController.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant SellOutExplorerScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.apiClient != widget.apiClient ||
        _lastTenantId != widget.apiClient.tenantId) {
      _lastTenantId = widget.apiClient.tenantId;
      _repo = widget.repository ?? SellOutExplorerRepository(widget.apiClient);
      selectedChain = null;
      selectedStoreId = null;
      selectedCategory = null;
      selectedDateRange = null;
      _selectedYear = _currentYear;
      _selectedMonth = 0;
      _chartChain = 'fathalla';
      searchQuery = '';
      _availableCategories = [];
      _chainStores = {};
      _loadAllData();
    }
  }

  Future<void> _loadAllData({bool forceRefresh = false}) async {
    await Future.wait([
      _loadRecords(),
      _loadSellOutArchive(forceRefresh: forceRefresh),
    ]);
  }

  String _formatDate(DateTime dt) {
    final y = dt.year.toString().padLeft(4, '0');
    final m = dt.month.toString().padLeft(2, '0');
    final d = dt.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  static String _formatFileSize(int bytes) {
    if (bytes <= 0) return 'ملف إكسل';
    if (bytes < 1024) return '$bytes B';
    final kb = bytes / 1024.0;
    if (kb < 1024.0) return '${kb.toStringAsFixed(1)} KB';
    final mb = kb / 1024.0;
    return '${mb.toStringAsFixed(2)} MB';
  }

  Future<void> _loadRecords() async {
    final seq = ++_recordsLoadSeq;
    if (mounted) {
      // Drop previous filter numbers immediately so a slow/failed reload (e.g. 429)
      // cannot leave "الأسعار وهامش السلسلة" showing the prior category's totals.
      setState(() {
        isLoading = true;
        _loadError = null;
        _isPerfBrandMatrixLoading = false;
        records = [];
        _recordsSummary = const SellOutRecordsSummaryModel();
        // Drop stale year matrices so KPI subtitles/counts cannot mix years
        // while a reload (e.g. 2025 → 2026) is in flight.
        _branchChartItems = const [];
        _prevYearBranchMap = const {};
        _prevYearTotalChainRevenue = 0.0;
        _yoyCurrentBranchMap = const {};
        _yoyCurrentTotalChainRevenue = 0.0;
        _matchedYoyMonths = const [];
        _selectedYearMonths = const [];
      });
      // clearSnackBars after the first frame — initState's first load cannot depend on
      // ScaffoldMessenger yet.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        ScaffoldMessenger.maybeOf(context)?.clearSnackBars();
      });
    }
    final effectiveYear =
        (selectedDateRange == null && _selectedYear > 0) ? _selectedYear : null;
    final effectiveMonth = (selectedDateRange == null && _selectedMonth > 0)
        ? _selectedMonth
        : null;
    final activeChartChain =
        (selectedChain != null && selectedChain!.isNotEmpty)
            ? selectedChain!
            : _chartChain;
    final compYear = (_selectedYear > 0 ? _selectedYear : _currentYear) - 1;

    final loaded = await _repo.load(SellOutExplorerQuery(
      chain: selectedChain,
      storeId: selectedStoreId,
      category: selectedCategory,
      query: searchQuery,
      startDate: selectedDateRange != null
          ? _formatDate(selectedDateRange!.start)
          : null,
      endDate: selectedDateRange != null
          ? _formatDate(selectedDateRange!.end)
          : null,
      year: effectiveYear,
      month: effectiveMonth,
      limit: ApiClient.sellOutRecordsPageSize,
      matrixChain: activeChartChain == 'all' ? null : activeChartChain,
      matrixYear: _selectedYear > 0 ? _selectedYear : null,
      compYear: compYear,
      matrixBrand: _perfBrand == 'all' ? null : _perfBrand,
    ));
    if (seq != _recordsLoadSeq) return;
    if (loaded case Failure(:final error)) {
      if (mounted) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          ScaffoldMessenger.maybeOf(context)?.clearSnackBars();
        });
        setState(() {
          isLoading = false;
          _loadError = error.toString();
          records = [];
          _recordsSummary = const SellOutRecordsSummaryModel();
        });
        debugPrint('Sell-Out load failed: $error');
      }
      return;
    }
    final data = loaded.valueOrNull!;
    final res = data.records;
    final summary = data.summary ??
        SellOutRecordsSummaryModel(
          totalCount: res.length,
          totalNetRevenue:
              res.fold<double>(0.0, (acc, r) => acc + r.netRevenue),
          totalUnitsSold: res.fold<int>(0, (acc, r) => acc + r.quantitySold),
          activeStoresCount: _distinctRealBranchCount(res),
          activeSkusCount: res
              .map((r) => r.barcode.isNotEmpty ? r.barcode : r.skuName)
              .toSet()
              .length,
        );

    final dynamicStores = data.stores;
    final currentBranchMatrix = data.currentBranchMatrix;
    final prevBranchMatrix = data.prevBranchMatrix;
    final yoyCurrentBranchMatrix = data.yoyCurrentBranchMatrix;

    final prevMap = <String, StoreBenchmarkItem>{};
    double prevTotalRev = 0.0;
    for (final b in prevBranchMatrix) {
      prevMap[b.storeId.isNotEmpty ? b.storeId : b.storeName] = b;
      prevTotalRev += b.totalRevenue;
    }
    final yoyCurMap = <String, StoreBenchmarkItem>{};
    double yoyCurRev = 0.0;
    for (final b in yoyCurrentBranchMatrix) {
      yoyCurMap[b.storeId.isNotEmpty ? b.storeId : b.storeName] = b;
      yoyCurRev += b.totalRevenue;
    }

    if (mounted) {
      setState(() {
        records = res;
        _recordsSummary = summary;
        _branchChartItems = currentBranchMatrix;
        _prevYearBranchMap = prevMap;
        _prevYearTotalChainRevenue = prevTotalRev;
        _yoyCurrentBranchMap = yoyCurMap;
        _yoyCurrentTotalChainRevenue = yoyCurRev;
        _matchedYoyMonths = data.matchedMonths;
        _selectedYearMonths = data.selectedYearMonths;
        if (_availableCategories.isEmpty || _chainStores.isEmpty) {
          final cats = <String>{};
          final storesByChain = <String, List<Map<String, String>>>{};
          final slug =
              ApiClient.normalizeDataTenantSlug(widget.apiClient.tenantId);
          if (slug == 'adeco' && !widget.apiClient.isCurrentTenantCleared) {
            cats.addAll(ApiClient.defaultAdco27Categories);
            final fList = storesByChain.putIfAbsent('fathalla', () => []);
            for (final b in ApiClient.defaultFathalla34Branches) {
              final id = (b['id'] ?? '').toString();
              final name = (b['branch_name'] ?? id).toString();
              if (id.isNotEmpty && !fList.any((item) => item['id'] == id)) {
                fList.add({'id': id, 'name': name});
              }
            }
          }
          for (final s in dynamicStores) {
            final chain = (s['retailer_chain'] ?? s['chain'] ?? '').toString();
            final id = (s['id'] ?? '').toString();
            final name = (s['branch_name'] ?? id).toString();
            if (chain.isNotEmpty && id.isNotEmpty) {
              final chainList = storesByChain.putIfAbsent(chain, () => []);
              if (!chainList.any((item) => item['id'] == id)) {
                chainList.add({'id': id, 'name': name});
              }
            }
          }
          for (final r in res) {
            if (r.category.isNotEmpty) {
              cats.add(r.category);
            }
            if (r.retailerChain.isNotEmpty && r.storeId.isNotEmpty) {
              final chainList =
                  storesByChain.putIfAbsent(r.retailerChain, () => []);
              if (!chainList.any((s) => s['id'] == r.storeId)) {
                chainList.add({'id': r.storeId, 'name': r.storeName});
              }
            }
          }
          _availableCategories = cats.toList();
          _chainStores = storesByChain;
        }
        isLoading = false;
        _loadError = null;
      });
    }
  }

  Future<void> _loadSellOutArchive({bool forceRefresh = false}) async {
    if (forceRefresh) {
      _repo.invalidateAll();
    }
    if (mounted) setState(() => _isLoadingArchive = true);
    try {
      final res = await widget.apiClient.getUploadedFilesArchive(
        fileType: 'sell_out',
        forceRefresh: forceRefresh,
      );
      if (mounted) {
        setState(() {
          _archivedSellOutFiles = res.files;
          _archiveLoadFailed = false;
          _isLoadingArchive = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _archiveLoadFailed = true;
          _isLoadingArchive = false;
        });
      }
    }
  }

  Future<void> _pickAndUploadSellOutFile({
    String? replaceArchiveId,
    String? forceChain,
    int? forceYear,
    int? forceMonth,
  }) async {
    if (widget.apiClient.currentUser?.canUploadFiles == false) {
      M3Feedback.showError(
        context,
        'مفيش عندك صلاحية رفع ملفات.',
      );
      return;
    }

    final picked = await WebFileHelper.pickFile(accept: '.xlsx,.xls,.csv');
    if (picked == null || picked.bytes.isEmpty) return;

    setState(() {
      _isUploading = true;
      if (replaceArchiveId != null) {
        _replacingFileId = replaceArchiveId;
      }
    });

    try {
      final targetChain = forceChain ??
          (selectedChain != null && selectedChain != 'all'
              ? selectedChain!
              : _archiveUploadChain);

      String? periodDate;
      if (forceYear != null && forceYear > 0) {
        final m = (forceMonth != null && forceMonth > 0)
            ? forceMonth.toString().padLeft(2, '0')
            : '01';
        periodDate = '$forceYear-$m-01';
      } else if (_archiveUploadYear > 0) {
        final m = _archiveUploadMonth > 0
            ? _archiveUploadMonth.toString().padLeft(2, '0')
            : '01';
        periodDate = '$_archiveUploadYear-$m-01';
      }

      // Never delete [replaceArchiveId] before preview/confirm — cancel, parse
      // errors, and commit failures must leave the old archive + BQ rows intact.
      final flow = await runSellOutUploadFlow(
        filename: picked.name,
        bytes: picked.bytes,
        targetChain: targetChain,
        periodDate: periodDate,
        replaceArchiveId: replaceArchiveId,
        deps: SellOutUploadFlowDeps(
          upload: ({
            required filename,
            required bytes,
            targetChain,
            periodDate,
            required dryRun,
          }) =>
              widget.apiClient.uploadFile(
            filename,
            bytes,
            targetChain: targetChain,
            periodDate: periodDate,
            dryRun: dryRun,
          ),
          commit: ({
            required batchId,
            targetChain,
            periodDate,
          }) =>
              widget.apiClient.commitStagedUpload(
            batchId: batchId,
            targetChain: targetChain,
            periodDate: periodDate,
          ),
          discard: ({required batchId}) =>
              widget.apiClient.discardStagedUpload(batchId: batchId),
          deleteArchive: (archiveId) => widget.apiClient.deleteArchivedFile(
            archiveId,
            isSellIn: false,
          ),
          confirm: (preview) async {
            if (!mounted) return false;
            final sourceLabel = preview.mappingSource.isNotEmpty
                ? preview.mappingSource
                : 'غير معروف';
            final modelLabel =
                preview.aiModelUsed.isNotEmpty ? preview.aiModelUsed : '—';
            final previewSummary =
                '${picked.name}: ${preview.validRows} صف • ${CurrencyFormatter.formatCompactEGP(preview.totalRevenue)}'
                ' • مصدر الربط: $sourceLabel • الموديل: $modelLabel';
            return showTashilDialog<bool>(
              context: context,
              builder: (ctx) => TashilDialog(
                title: 'مراجعة رفع Sell-Out',
                content: Text(
                  'معاينة بس — لسه ماتحفظش حاجة'
                  '${replaceArchiveId != null ? ' (الملف الحالي هيفضل لحد ما تأكد الاستبدال)' : ''}.\n'
                  '$previewSummary',
                ),
                actions: [
                  TestSemantics.button(
                    identifier: TestIds.uploadCommitCancel,
                    label: 'إلغاء الرفع',
                    onPressed: () => Navigator.of(ctx).pop(false),
                    child: TextButton(
                      onPressed: () => Navigator.of(ctx).pop(false),
                      child: const Text('إلغاء'),
                    ),
                  ),
                  TestSemantics.button(
                    identifier: TestIds.uploadCommitConfirm,
                    label: 'تأكيد الرفع',
                    onPressed: () => Navigator.of(ctx).pop(true),
                    child: FilledButton(
                      onPressed: () => Navigator.of(ctx).pop(true),
                      child: Text(
                        replaceArchiveId != null
                            ? 'تأكيد الاستبدال'
                            : 'حفظ واعتماد',
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      );

      if (!mounted) return;

      final preview = flow.preview;
      final previewSummary = preview == null
          ? picked.name
          : '${picked.name}: ${preview.validRows} صف • ${CurrencyFormatter.formatCompactEGP(preview.totalRevenue)}'
              ' • مصدر الربط: ${preview.mappingSource.isNotEmpty ? preview.mappingSource : 'غير معروف'}'
              ' • الموديل: ${preview.aiModelUsed.isNotEmpty ? preview.aiModelUsed : '—'}';

      switch (flow.status) {
        case SellOutUploadFlowStatus.cancelled:
          M3Feedback.showInfo(
            context,
            'اتلغى الاعتماد — معاينة بس ($previewSummary)',
          );
          return;
        case SellOutUploadFlowStatus.previewFailed:
        case SellOutUploadFlowStatus.commitFailed:
          debugPrint('Sell-Out upload failed: ${flow.error}');
          M3Feedback.showError(context, 'تعذر رفع الملف. جرّب تاني.');
          return;
        case SellOutUploadFlowStatus.committed:
          final actionLabel = replaceArchiveId != null
              ? (flow.replacedArchiveDeleted
                  ? 'تم استبدال الملف.'
                  : 'تم رفع الملف الجديد (لكن تعذر حذف الملف القديم).')
              : 'تم رفع الملف وإضافته للبيانات.';
          M3Feedback.showSuccess(
            context,
            '$actionLabel ($previewSummary)',
          );
          _repo.invalidateAll();
          _repo.cache.invalidatePrefix(
            CacheStore.prefix(
                widget.apiClient.tenantId, TargetRepository.feature),
          );
          BackendHttp.cache.invalidateAll();
          await _loadAllData(forceRefresh: true);
      }
    } catch (e) {
      if (!mounted) return;
      debugPrint('Sell-Out upload failed: $e');
      M3Feedback.showError(context, 'تعذر رفع الملف. جرّب تاني.');
    } finally {
      if (mounted) {
        setState(() {
          _isUploading = false;
          _replacingFileId = null;
        });
      }
    }
  }

  Future<void> _handleDownloadSellOutSheet(ArchivedExcelFileModel file) async {
    try {
      await widget.apiClient.downloadArchivedFile(file);
      if (!mounted) return;
      M3Feedback.showSuccess(
        context,
        'جاري تنزيل ${file.fileName}',
      );
    } catch (e) {
      if (!mounted) return;
      debugPrint('Archive download failed: $e');
      M3Feedback.showError(context, 'تعذر تنزيل الملف. جرّب تاني.');
    }
  }

  Future<void> _confirmAndDeleteSellOutSheet(
      ArchivedExcelFileModel file) async {
    final confirmed = await showTashilDialog<bool>(
      context: context,
      builder: (ctx) {
        final theme = Theme.of(ctx);
        final cs = theme.colorScheme;
        return TashilDialog(
          title: 'حذف الملف؟',
          icon: Icons.delete_forever_rounded,
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(rtlEnd(
                  'هيتم حذف الملف ده وبياناته من ${ltrIsolate('Sell-Out')}.')),
              TashilGap.md,
              Container(
                padding: TashilInsets.allMd,
                decoration: BoxDecoration(
                  color: cs.errorContainer.withValues(alpha: 0.35),
                  borderRadius: TashilRadius.mediumBorder,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      file.fileName,
                      textDirection: TextDirection.ltr,
                      style: theme.textTheme.bodyMedium
                          ?.copyWith(fontWeight: FontWeight.w700),
                    ),
                    TashilGap.xs,
                    Text(
                      'السلسلة ${sellChainLabelAr(file.retailChain)} • الصفوف ${file.rowsIngested} • صافي المبيعات ${CurrencyFormatter.formatCompactEGP(file.totalRevenue)}${file.periodRangeText == null ? '' : ' • الفترة ${file.periodRangeText}'}',
                      style: theme.textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
              TashilGap.md,
              Text(
                sellOutDeleteConsequenceText(
                  coversAllMonths: archiveFileCoversAllMonths(
                    file.targetMonth,
                    isLastFile: _archivedSellOutFiles.length <= 1,
                  ),
                ),
                style: theme.textTheme.bodySmall
                    ?.copyWith(color: cs.onSurfaceVariant),
              ),
            ],
          ),
          actions: [
            TestSemantics.button(
              identifier: TestIds.deleteCancel,
              label: 'إلغاء الحذف',
              onPressed: () => Navigator.of(ctx).pop(false),
              child: TextButton(
                onPressed: () => Navigator.of(ctx).pop(false),
                child: const Text('إلغاء'),
              ),
            ),
            TestSemantics.button(
              identifier: TestIds.deleteConfirm,
              label: 'تأكيد الحذف',
              onPressed: () => Navigator.of(ctx).pop(true),
              child: FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: cs.error,
                  foregroundColor: cs.onError,
                ),
                onPressed: () => Navigator.of(ctx).pop(true),
                icon: const Icon(Icons.delete_outline_rounded),
                label: const Text('حذف'),
              ),
            ),
          ],
        );
      },
    );

    if (confirmed != true) return;

    setState(() => _deletingFileId = file.id);
    try {
      await widget.apiClient.deleteArchivedFile(
        file.id,
        fileName: file.fileName,
        isSellIn: false,
      );
      if (!mounted) return;
      M3Feedback.showSuccess(
        context,
        'اتحذف ${file.fileName}.',
      );
      _repo.invalidateAll();
      _repo.cache.invalidatePrefix(CacheStore.prefix(
          widget.apiClient.tenantId, TargetRepository.feature));
      BackendHttp.cache.invalidateAll();
      await _loadAllData(forceRefresh: true);
    } catch (e) {
      if (!mounted) return;
      debugPrint('Archive delete failed: $e');
      final msg = e is ArchiveDeleteException &&
              RegExp(r'[\u0600-\u06FF]').hasMatch(e.message)
          ? e.message
          : 'تعذر حذف الملف. جرّب تاني.';
      M3Feedback.showError(context, msg);
      // Failed deletes must keep the file listed — refresh from server truth.
      await _loadAllData(forceRefresh: true);
    } finally {
      if (mounted) {
        setState(() => _deletingFileId = null);
      }
    }
  }

  /// Exports every row matching the current filters (server-side CSV), not
  /// just the loaded page. Offline/demo clients fall back to the loaded rows.
  Future<void> _handleExportExcel() async {
    if (widget.apiClient.currentUser?.canExportFinancials == false) {
      M3Feedback.showError(
        context,
        'مفيش عندك صلاحية تصدير التقارير.',
      );
      return;
    }
    try {
      final export = await widget.apiClient.exportSellOutRecordsCsv(
        chain: selectedChain,
        storeId: selectedStoreId,
        category: selectedCategory,
        query: searchQuery,
        startDate: selectedDateRange != null
            ? _formatDate(selectedDateRange!.start)
            : null,
        endDate: selectedDateRange != null
            ? _formatDate(selectedDateRange!.end)
            : null,
        year: (selectedDateRange == null && _selectedYear > 0)
            ? _selectedYear
            : null,
        month: (selectedDateRange == null && _selectedMonth > 0)
            ? _selectedMonth
            : null,
      );
      ExcelExportService.downloadCsv(export.filename, export.csv);
      widget.apiClient.recordAuditLog(
        action: 'EXPORT_EXCEL',
        resource: export.filename,
        details: 'تصدير ${export.rowCount} صف (CSV)',
      );
      if (mounted) {
        M3Feedback.showSuccess(
            context, 'تم تصدير ${export.rowCount} صف (CSV).');
      }
      return;
    } catch (e) {
      if (!widget.apiClient.allowMockFallback) {
        if (mounted) {
          M3Feedback.showError(context, 'تعذر تصدير البيانات. جرّب تاني.');
        }
        return;
      }
      debugPrint('Sell-Out server export failed, exporting loaded rows: $e');
    }
    if (!mounted) return;

    const headers = ExportColumns.sellOutRecords;

    final rows = records
        .map((r) => [
              r.barcode,
              r.skuName,
              r.retailerChain,
              r.storeName,
              r.category,
              r.quantitySold,
              r.unitPrice,
              r.netRevenue,
              r.transactionDate,
            ])
        .toList();

    final csvData =
        ExcelExportService.generateCsv(headers: headers, rows: rows);
    final filename =
        'tashil_sellout_export_${DateTime.now().millisecondsSinceEpoch}.csv';
    ExcelExportService.downloadCsv(filename, csvData);

    widget.apiClient.recordAuditLog(
      action: 'EXPORT_EXCEL',
      resource: filename,
      details: 'تصدير ${records.length} صف (CSV)',
    );

    M3Feedback.showSuccess(
      context,
      'تم تصدير ${records.length} صف (CSV).',
    );
  }

  void _handleExportPdf() {
    if (widget.apiClient.currentUser?.canExportFinancials == false) {
      M3Feedback.showError(
        context,
        'مفيش عندك صلاحية تصدير التقارير.',
      );
      return;
    }

    final headers = [
      'الباركود',
      'اسم الصنف',
      'السلسلة',
      'الفرع',
      'الفئة',
      'الكمية المباعة',
      'سعر الوحدة',
      'صافي المبيعات',
      'تاريخ البيع',
    ];

    final rows = records
        .map((r) => [
              r.barcode,
              r.skuName,
              r.retailerChain,
              r.storeName,
              r.category,
              r.quantitySold,
              CurrencyFormatter.formatEGP(r.unitPrice),
              CurrencyFormatter.formatEGP(r.netRevenue),
              r.transactionDate,
            ])
        .toList();

    final companyName =
        widget.apiClient.currentTenantProfile?.displayName.isNotEmpty == true
            ? widget.apiClient.currentTenantProfile!.displayName
            : ApiClient.getDisplayNameForTenant(widget.apiClient.tenantId);

    final totalNet = records.fold<double>(0.0, (acc, r) => acc + r.netRevenue);
    final totalUnits = records.fold<int>(0, (acc, r) => acc + r.quantitySold);

    final htmlData = ExcelExportService.generatePrintableReport(
      title: 'تقرير Sell-Out',
      headers: headers,
      rows: rows,
      metadata: {
        'الشركة': companyName,
        'صافي المبيعات': CurrencyFormatter.formatEGP(totalNet),
        'إجمالي الكمية المباعة':
            '${CurrencyFormatter.formatNumber(totalUnits)} وحدة',
        'إجمالي الصفوف': '${records.length}',
        'تاريخ التصدير': DateTime.now().toString().split(' ')[0],
      },
    );

    final filename =
        'tashil_sellout_report_${DateTime.now().millisecondsSinceEpoch}.html';
    ExcelExportService.downloadHtml(filename, htmlData);

    widget.apiClient.recordAuditLog(
      action: 'EXPORT_PDF',
      resource: filename,
      details: 'تقرير طباعة (${records.length} صف)',
    );

    M3Feedback.showSuccess(
      context,
      'تقرير الطباعة جاهز (${records.length} صف).',
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isCompact = MediaQuery.sizeOf(context).width < 600.0;

    return M3ToolbarButtonTheme(
      child: SingleChildScrollView(
        padding: isCompact ? TashilInsets.allLg : TashilInsets.allXl,
        child: M3ContentBoundary(
          maxWidth: double.infinity,
          alignment: AlignmentDirectional.topStart,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _header(theme),

              TashilGap.lg,

              // Top Tab Switcher — hidden while a Sell-Out target detail page is open.
              if (!_targetsDetailOpen)
                M3ResponsiveTabBar<int>(
                  textDirection: TextDirection.ltr,
                  selectedValue: _activeTab,
                  items: [
                    const M3ResponsiveTabItem<int>(
                      value: 0,
                      icon: Icons.point_of_sale_rounded,
                      selectedIcon: Icons.point_of_sale_rounded,
                      label: 'بيانات المبيعات',
                    ),
                    const M3ResponsiveTabItem<int>(
                      value: 1,
                      icon: Icons.insights_rounded,
                      selectedIcon: Icons.insights_rounded,
                      label: 'أداء الفروع',
                    ),
                    const M3ResponsiveTabItem<int>(
                      value: 2,
                      icon: Icons.track_changes_rounded,
                      selectedIcon: Icons.track_changes_rounded,
                      label: 'المستهدفات',
                      semanticsIdentifier: TestIds.selloutTargetsTab,
                    ),
                    M3ResponsiveTabItem<int>(
                      value: 3,
                      icon: Icons.folder_copy_rounded,
                      selectedIcon: Icons.folder_copy_rounded,
                      label:
                          'الملفات المرفوعة (${_archivedSellOutFiles.length})',
                      semanticsIdentifier: TestIds.selloutUploadedFiles,
                    ),
                  ],
                  onChanged: (next) {
                    setState(() => _activeTab = next);
                    if (next == 3) {
                      _loadSellOutArchive(forceRefresh: true);
                    }
                  },
                ),

              if (!_targetsDetailOpen) TashilGap.xl,

              if (_activeTab == 2)
                TargetManagementPanel(
                  key:
                      ValueKey('sell_out_targets_${widget.apiClient.tenantId}'),
                  apiClient: widget.apiClient,
                  targetType: 'sell_out',
                  onDetailOpenChanged: (open) {
                    setState(() => _targetsDetailOpen = open);
                  },
                )
              else if ((_activeTab == 0 || _activeTab == 1) &&
                  !isLoading &&
                  _loadError != null &&
                  records.isEmpty)
                TashilErrorState(
                  key: const ValueKey('sell_out_error_state'),
                  title: 'تعذر تحميل بيانات Sell-Out',
                  message: 'تعذر الاتصال بالسيرفر. جرّب تاني.',
                  onRetry: _loadRecords,
                )
              else if (_activeTab == 1)
                _buildPerformanceAndBranchAnalyticsTab(
                    context, theme, colorScheme)
              else if (_activeTab == 3)
                _buildUploadedSellOutSheetsTab(context, theme, colorScheme)
              else
                _buildSellOutExplorerTab(context, theme, colorScheme),
            ],
          ),
        ),
      ),
    );
  }

  Widget _filterRow(ThemeData theme, String label, Widget control,
      {String? tooltip}) {
    final text = Text(label, style: theme.textTheme.labelLarge);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        tooltip == null ? text : Tooltip(message: tooltip, child: text),
        TashilGap.sm,
        control,
      ],
    );
  }

  Widget _header(ThemeData theme) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('مبيعات السلاسل', style: theme.textTheme.headlineSmall),
        TashilGap.xs,
        Text(
          'مبيعات السلاسل للمستهلك وأداء الفروع والمستهدفات',
          style: theme.textTheme.bodyMedium
              ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
        ),
      ],
    );
  }

  // ===========================================================================
  // TAB 0: SELL-OUT DATA & TRANSACTIONS EXPLORER
  // ===========================================================================
  Widget _buildSellOutExplorerTab(
    BuildContext context,
    ThemeData theme,
    ColorScheme colorScheme,
  ) {
    final canExport = widget.apiClient.currentUser?.canExportFinancials ?? true;

    // Use full-dataset summary metrics from backend (not just the 250 paginated rows)
    final bool hasSubFilters =
        (selectedStoreId != null && selectedStoreId!.isNotEmpty) ||
            (selectedCategory != null && selectedCategory!.isNotEmpty) ||
            searchQuery.trim().isNotEmpty;
    final double branchMatrixTotalRev =
        _branchChartItems.fold<double>(0.0, (acc, b) => acc + b.totalRevenue);
    final int branchMatrixTotalUnits =
        _branchChartItems.fold<int>(0, (acc, b) => acc + b.totalUnits);

    final double fallbackRev = (!hasSubFilters && branchMatrixTotalRev > 0)
        ? branchMatrixTotalRev
        : records.fold<double>(0.0, (acc, r) => acc + r.netRevenue);
    final int fallbackUnits = (!hasSubFilters && branchMatrixTotalUnits > 0)
        ? branchMatrixTotalUnits
        : records.fold<int>(0, (acc, r) => acc + r.quantitySold);
    final int fallbackStores = _distinctRealBranchCount(records);
    final int fallbackSkus = records
        .map((r) => r.barcode.isNotEmpty ? r.barcode : r.skuName)
        .toSet()
        .length;

    final double totalNetRevenue = _recordsSummary.totalNetRevenue > 0
        ? _recordsSummary.totalNetRevenue
        : fallbackRev;
    final int totalUnitsSold = _recordsSummary.totalUnitsSold > 0
        ? _recordsSummary.totalUnitsSold
        : fallbackUnits;
    final double totalCartonsSold = _recordsSummary.totalCartonsSold > 0
        ? _recordsSummary.totalCartonsSold
        : records.fold<double>(0.0, (acc, r) => acc + r.cartonsSold);
    final int activeStoresCount = _recordsSummary.activeStoresCount > 0
        ? _recordsSummary.activeStoresCount
        : (_branchChartItems.isNotEmpty
            ? realBranchCount(_branchChartItems)
            : fallbackStores);
    final int activeSkusCount = _recordsSummary.activeSkusCount > 0
        ? _recordsSummary.activeSkusCount
        : fallbackSkus;
    final double avgBranchRevenue =
        activeStoresCount > 0 ? (totalNetRevenue / activeStoresCount) : 0.0;

    // Displayed revenue stays full-period; YoY uses like-for-like months only
    // (intersection of months present in both years — same rule as GetExecutiveKPIs).
    String yoySubtitleSuffix = '';
    String? partialPriorYearLabel;
    if (_selectedYear == _currentYear) {
      final yoyPct = likeForLikeYoyPct(
        _yoyCurrentTotalChainRevenue,
        _prevYearTotalChainRevenue,
      );
      if (yoyPct != null) {
        yoySubtitleSuffix = yoyKpiSubtitleSuffixAr(
          pctText: CurrencyFormatter.formatSignedPct(yoyPct),
          year: _selectedYear,
          matchedMonths: _matchedYoyMonths,
        );
        partialPriorYearLabel = partialPriorYearLabelAr(
          matchedMonths: _matchedYoyMonths,
          selectedYearMonthCount: _selectedYearMonths.length,
        );
      } else if (totalNetRevenue > 0 || _branchChartItems.isNotEmpty) {
        yoySubtitleSuffix = ' • — · لا توجد بيانات للعام السابق';
      }
    }

    // Period label must mirror the selected data year (never the comparison year).
    final String shortYearAr = selectedDateRange != null
        ? '${_formatDate(selectedDateRange!.start)} – ${_formatDate(selectedDateRange!.end)}'
        : (_selectedYear > 0 ? 'سنة $_selectedYear' : 'كل السنوات');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 1. Four Symmetrical Executive KPI Cards (Full Width Alignment)
        LayoutBuilder(
          builder: (context, constraints) {
            final card1 = _buildSummaryCard(
              context,
              titleAr: 'صافي المبيعات',
              titleEn: 'Net Sales (EGP)',
              value: CurrencyFormatter.formatCompactEGP(totalNetRevenue),
              subtitle: '$shortYearAr$yoySubtitleSuffix',
              icon: AppIcons.money,
              color: colorScheme.primary,
              isLoading: isLoading,
              loadingKey: const ValueKey('sellout_kpi_skeleton_net_sales'),
              footer: partialPriorYearLabel == null
                  ? null
                  : TashilStatusTag(
                      key: const ValueKey('yoy_partial_prior_year_tag'),
                      label: partialPriorYearLabel,
                      tone: TashilStatusTone.warning,
                      icon: Icons.warning_rounded,
                    ),
            );
            final card2 = _buildSummaryCard(
              context,
              titleAr: 'إجمالي الكمية المباعة',
              titleEn: 'Total Units Sold',
              value: CurrencyFormatter.formatNumber(totalUnitsSold),
              subtitle: totalCartonsSold > 0
                  ? '${CurrencyFormatter.formatNumber(totalCartonsSold.round())} كرتونة'
                  : shortYearAr,
              icon: AppIcons.units,
              color: Color.lerp(
                      colorScheme.primary, colorScheme.secondary, 0.30) ??
                  colorScheme.primary,
              isLoading: isLoading,
              loadingKey: const ValueKey('sellout_kpi_skeleton_units'),
            );
            final card3 = _buildSummaryCard(
              context,
              titleAr: 'الأصناف النشطة',
              titleEn: 'Active SKUs',
              value: '$activeSkusCount صنف نشط',
              subtitle:
                  'متوسط الفرع: ${CurrencyFormatter.formatCompactEGP(avgBranchRevenue)}',
              icon: AppIcons.productMaster,
              color:
                  Color.lerp(colorScheme.primary, colorScheme.tertiary, 0.40) ??
                      colorScheme.primary,
              isLoading: isLoading,
              loadingKey: const ValueKey('sellout_kpi_skeleton_skus'),
            );
            final card4 = _buildSummaryCard(
              context,
              titleAr: 'الفروع النشطة',
              titleEn: 'Active Stores',
              value: '$activeStoresCount فرع',
              // Explicit selected-year label (regression: must not show comp year).
              subtitle: shortYearAr,
              subtitleKey: const ValueKey('kpi_subtitle_Active Stores'),
              icon: AppIcons.storeMatrix,
              color: colorScheme.secondary,
              isLoading: isLoading,
              loadingKey: const ValueKey('sellout_kpi_skeleton_stores'),
            );

            return _buildFourCardResponsiveLayout(
              constraints.maxWidth,
              card1,
              card2,
              card3,
              card4,
            );
          },
        ),

        TashilGap.xl,

        // RBAC Restriction Banner
        if (!canExport) ...[
          const TashilBanner(
            key: ValueKey('rbac_export_restricted_banner'),
            tone: TashilStatusTone.error,
            icon: Icons.lock_person_rounded,
            message: 'التصدير مش متاح لحسابك.',
          ),
          TashilGap.xl,
        ],

        if (_recordsSummary.chainsWithoutDiscountProfile.isNotEmpty) ...[
          ChainDefaultTermsNote(
            chains: _recordsSummary.chainsWithoutDiscountProfile,
            singleChainView: selectedChain != null && selectedChain != 'all',
          ),
          TashilGap.xl,
        ],

        // 2. Full-Width Chain Branches Sales Ranking Chart (High to Low with Year 2026 Default & 2025 Switcher)
        _buildFullWidthBranchSalesChart(context, theme, colorScheme),

        TashilGap.xl,

        // 3. Cascading Filter Toolbar with integrated Year (2026), Date Range, Upload, Export & Search
        CascadingFilterToolbar(
          key: ValueKey('toolbar_${widget.apiClient.tenantId}'),
          selectedChain: selectedChain,
          selectedStoreId: selectedStoreId,
          selectedCategory: selectedCategory,
          selectedDateRange: selectedDateRange,
          selectedYear: _selectedYear,
          searchQuery: searchQuery,
          availableCategories: _availableCategories,
          chainStoresOverride: _chainStores,
          onChainChanged: (val) {
            setState(() {
              selectedChain = val;
              if (val != null && val.isNotEmpty) {
                _chartChain = val;
              }
            });
            _loadRecords();
          },
          onStoreChanged: (val) {
            setState(() => selectedStoreId = val);
            _loadRecords();
          },
          onCategoryChanged: (val) {
            setState(() => selectedCategory = val);
            _loadRecords();
          },
          onDateRangeChanged: (range) {
            setState(() => selectedDateRange = range);
            _loadRecords();
          },
          // One year selector per page: the data year lives in the ranking
          // card header ('سنة البيانات') and drives the whole tab; the
          // toolbar keeps only the date-range override.
          onSearchChanged: (val) {
            searchQuery = val;
            _loadRecords();
          },
          onUpload: () => _pickAndUploadSellOutFile(),
          isUploading: _isUploading,
          onExportExcel: _handleExportExcel,
          onExportPdf: _handleExportPdf,
        ),

        if (_recordsSummary.skuSummaries.isNotEmpty) ...[
          TashilGap.xl,
          _buildAdecoPriceAndMarginMatrixSection(context, theme, colorScheme),
        ],

        TashilGap.xl,

        // 4. Virtualized SKU Table
        VirtualizedSkuTable(
          records: records,
          isLoading: isLoading,
          onRecordTap: _openProductIdCardForRecord,
        ),
      ],
    );
  }

  Future<void> _openProductIdCardForRecord(SellOutRecordModel r) async {
    try {
      final q = r.itemCode.trim().isNotEmpty
          ? r.itemCode.trim()
          : (r.barcode.trim().isNotEmpty ? r.barcode.trim() : r.skuName.trim());
      if (q.isEmpty) return;
      final res = await widget.apiClient.getProductMaster(search: q);
      if (!mounted || res.items.isEmpty) return;
      ProductMasterItemModel matched = res.items.first;
      for (final it in res.items) {
        if (r.itemCode.isNotEmpty && it.itemCode == r.itemCode) {
          matched = it;
          break;
        }
        if (r.barcode.isNotEmpty && it.barcode == r.barcode) {
          matched = it;
          break;
        }
      }
      await ProductMasterScreen.showProductIdCardModal(
        context,
        apiClient: widget.apiClient,
        item: matched,
        onUpdated: (_) {
          _repo.invalidateAll();
          _loadRecords();
        },
      );
    } catch (_) {}
  }

  Future<void> _openProductIdCardForSummary(SellOutSkuSummaryModel s) async {
    try {
      final q = s.itemCode.trim().isNotEmpty
          ? s.itemCode.trim()
          : (s.barcode.trim().isNotEmpty ? s.barcode.trim() : s.skuName.trim());
      if (q.isEmpty) return;
      final res = await widget.apiClient.getProductMaster(search: q);
      if (!mounted || res.items.isEmpty) return;
      ProductMasterItemModel matched = res.items.first;
      for (final it in res.items) {
        if (s.itemCode.isNotEmpty && it.itemCode == s.itemCode) {
          matched = it;
          break;
        }
        if (s.barcode.isNotEmpty && it.barcode == s.barcode) {
          matched = it;
          break;
        }
      }
      await ProductMasterScreen.showProductIdCardModal(
        context,
        apiClient: widget.apiClient,
        item: matched,
        onUpdated: (_) {
          _repo.invalidateAll();
          _loadRecords();
        },
      );
    } catch (_) {}
  }

  static bool _matchesPriceMatrixFilter(
      SellOutSkuSummaryModel s, String filter) {
    switch (filter) {
      case 'healthy':
        return s.retailerMarginPct >= 10.0;
      case 'low_margin':
        return s.retailerMarginPct >= 0.0 &&
            s.retailerMarginPct < 10.0 &&
            s.factoryUnitCost > 0;
      case 'negative_margin':
        return s.retailerMarginPct < 0.0 || s.priceStatus == 'below_cost';
      case 'promo':
        return s.priceStatus == 'promo_discount' || s.priceDeltaPct <= -5.0;
      case 'all':
      default:
        return true;
    }
  }

  /// Cost and margin are «—» when no price list covers the period (no fake
  /// 0 / 100% margin); the price-list date says from when cost exists.
  static String _priceSummaryStripText(SellOutRecordsSummaryModel s) {
    final cartons =
        'الكراتين المباعة ${CurrencyFormatter.formatNumber(s.totalCartonsSold.round())} كرتونة';
    if (!s.hasCost) {
      final from = s.costAvailableFrom.length >= 7
          ? ' (التكلفة متاحة من ${s.costAvailableFrom.substring(0, 7)})'
          : '';
      return '$cartons • تكلفة المصنع — • هامش السلسلة —$from';
    }
    final coverage = costCoverageLabel(s.costCoverageFrom, s.costCoverageTo);
    final covers = coverage.isEmpty ? '' : ' ($coverage)';
    return '$cartons • تكلفة المصنع ${CurrencyFormatter.formatCompactEGP(s.totalFactoryCost)} • هامش السلسلة ${CurrencyFormatter.formatMarginSummary(s.totalRetailerGrossProfit, s.avgRetailerMarginPct)}$covers';
  }

  Widget _buildAdecoPriceAndMarginMatrixSection(
    BuildContext context,
    ThemeData theme,
    ColorScheme colorScheme,
  ) {
    final allItems = _recordsSummary.skuSummaries;
    final filteredItems = allItems
        .where((s) => _matchesPriceMatrixFilter(s, _priceMatrixFilter))
        .take(25)
        .toList();

    final healthyCount =
        allItems.where((s) => _matchesPriceMatrixFilter(s, 'healthy')).length;
    final lowMarginCount = allItems
        .where((s) => _matchesPriceMatrixFilter(s, 'low_margin'))
        .length;
    final negMarginCount = allItems
        .where((s) => _matchesPriceMatrixFilter(s, 'negative_margin'))
        .length;
    final promoCount =
        allItems.where((s) => _matchesPriceMatrixFilter(s, 'promo')).length;

    final cellStyle =
        theme.textTheme.bodyMedium?.copyWith(color: colorScheme.onSurface);
    final cellStrong = cellStyle?.copyWith(fontWeight: FontWeight.w500);
    final cellMuted = cellStyle?.copyWith(color: colorScheme.onSurfaceVariant);

    return TashilCard(
      key: const ValueKey('price_matrix_section'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: TashilSpacing.md,
            runSpacing: TashilSpacing.sm,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.price_check_rounded,
                      color: colorScheme.onSurfaceVariant, size: 20.0),
                  TashilGap.hSm,
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('الأسعار وهامش السلسلة',
                          style: theme.textTheme.titleMedium),
                      Text(
                        'سعر البيع الفعلي مقابل قائمة الأسعار • ${_recordsSummary.matchedSkusCount} صنف مطابق',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              DecoratedBox(
                key: const ValueKey('price_summary_strip'),
                decoration: ShapeDecoration(
                  color: colorScheme.surfaceContainerHigh,
                  shape: TashilRadius.smallShape,
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: TashilSpacing.md,
                    vertical: TashilSpacing.xs,
                  ),
                  child: Text(
                    _priceSummaryStripText(_recordsSummary),
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ),
            ],
          ),
          TashilGap.lg,
          SellTableFilterChips(
            options: SellTableFilterChips.marginOptions(
              all: allItems.length,
              healthy: healthyCount,
              lowMargin: lowMarginCount,
              negativeMargin: negMarginCount,
              promo: promoCount,
            ),
            selected: _priceMatrixFilter,
            onSelected: (v) => setState(() => _priceMatrixFilter = v),
          ),
          TashilGap.lg,
          if (filteredItems.isEmpty)
            const TashilEmptyState(
              title: 'مفيش أصناف',
              message: 'مفيش أصناف مطابقة للفلتر ده.',
            )
          else
            // Left on TableScrollContainer + DataTable: the 11-column matrix
            // needs per-column shares and 4dp gutters to fit 1030dp without a
            // horizontal scrollbar, which TashilDataTable cannot express.
            TableScrollContainer(
              key: const ValueKey('price_matrix_table'),
              showSwipeHint: false,
              columnFlex: _priceMatrixFlex,
              child: DataTable(
                headingRowHeight: 48.0,
                // Name <=2 lines + nested item code = <=3 lines total.
                dataRowMinHeight: 52.0,
                dataRowMaxHeight: 80.0,
                columnSpacing: TashilSpacing.xs,
                horizontalMargin: TashilSpacing.xs,
                headingTextStyle: theme.textTheme.labelMedium?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                  fontWeight: FontWeight.w500,
                ),
                dataTextStyle: cellStyle,
                columns: _priceMatrixColumns,
                rows: centerCellsUnderCenteredHeadings(
                    _priceMatrixColumns,
                    filteredItems.map((s) {
                      final isNegMargin = s.retailerMarginPct < 0;
                      final marginColor = isNegMargin
                          ? colorScheme.error
                          : colorScheme.secondary;
                      final code =
                          s.itemCode.isNotEmpty ? s.itemCode : s.barcode;
                      return DataRow(
                        cells: [
                          DataCell(
                            InkWell(
                              onTap: () => _openProductIdCardForSummary(s),
                              child: ConstrainedBox(
                                constraints: const BoxConstraints(
                                    maxWidth: _priceColName),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Tooltip(
                                      message: s.skuName,
                                      child: Text(
                                        s.skuName,
                                        key: const ValueKey(
                                            'price_matrix_sku_name'),
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        softWrap: true,
                                        style: cellStrong,
                                      ),
                                    ),
                                    if (code.isNotEmpty)
                                      HyphenatedCodeText(
                                        code,
                                        key: const ValueKey(
                                            'price_matrix_item_code'),
                                        maxLines: 1,
                                        maxWidth: _priceColName,
                                        textAlign: TextAlign.start,
                                        style:
                                            theme.textTheme.bodySmall?.copyWith(
                                          color: colorScheme.primary,
                                          decoration: TextDecoration.underline,
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                          DataCell(_priceCell('${s.unitsPerCarton}',
                              style: cellMuted, maxWidth: _priceColUnitsPer)),
                          DataCell(_priceCell(
                              CurrencyFormatter.formatNumber(s.totalUnitsSold),
                              style: cellStrong,
                              maxWidth: _priceColUnits)),
                          DataCell(_priceCell(
                              s.totalCartonsSold.toStringAsFixed(1),
                              style: cellStrong,
                              maxWidth: _priceColCartons)),
                          DataCell(_priceCell(
                              s.officialConsumerRsp > 0
                                  ? '${s.officialConsumerRsp.toStringAsFixed(2)} ج.م'
                                  : '—',
                              style: cellMuted,
                              maxWidth: _priceColList)),
                          DataCell(_priceCell(
                              '${s.avgSellingPrice.toStringAsFixed(2)} ج.م',
                              style: cellStrong,
                              maxWidth: _priceColSell)),
                          DataCell(
                            _priceCell(
                              s.officialConsumerRsp > 0
                                  ? CurrencyFormatter.formatSignedPct(
                                      s.priceDeltaPct)
                                  : '—',
                              key: const ValueKey('price_matrix_delta_pct'),
                              maxWidth: _priceColDelta,
                              style: cellStrong?.copyWith(
                                  color: s.priceDeltaPct < -5.0
                                      ? colorScheme.tertiary
                                      : (s.priceDeltaPct > 5.0
                                          ? colorScheme.error
                                          : colorScheme.onSurfaceVariant)),
                            ),
                          ),
                          DataCell(_priceCell(
                              s.factoryUnitCost > 0
                                  ? '${s.factoryUnitCost.toStringAsFixed(2)} ج.م'
                                  : '—',
                              style: cellMuted,
                              maxWidth: _priceColFactory)),
                          DataCell(_priceCell(
                              s.netCartonInvoiceCost > 0
                                  ? '${s.netCartonInvoiceCost.toStringAsFixed(2)} ج.م'
                                  : '—',
                              style: cellMuted,
                              maxWidth: _priceColNetCarton)),
                          DataCell(_priceCell(
                              CurrencyFormatter.formatCompactEGP(
                                  s.totalNetRevenue),
                              style: cellStrong?.copyWith(
                                  color: colorScheme.primary),
                              maxWidth: _priceColNetSales)),
                          DataCell(
                            ConstrainedBox(
                              constraints: const BoxConstraints(
                                  maxWidth: _priceColMargin),
                              child: Text(
                                s.retailerMarginPct != 0
                                    ? CurrencyFormatter.formatMarginSummary(
                                        s.retailerGrossProfit,
                                        s.retailerMarginPct)
                                    : '—',
                                maxLines: 3,
                                overflow: TextOverflow.ellipsis,
                                textAlign: TextAlign.center,
                                style: cellStrong?.copyWith(color: marginColor),
                              ),
                            ),
                          ),
                        ],
                      );
                    }).toList()),
              ),
            ),
        ],
      ),
    );
  }

  // ===========================================================================
  // FULL-WIDTH CHAIN BRANCHES SALES RANKING CHART (HIGHEST TO LOWEST)
  // ===========================================================================
  static String _formatChainDisplayAr(String chainCode) =>
      sellChainLabelAr(chainCode);

  /// Display-only map of store names with a shared leading prefix removed.
  /// Values, exports, and API queries keep the original name.
  Map<String, String> get _storeDisplay {
    final names = <String>{
      ...records.map((r) => r.storeName),
      ..._branchChartItems.map((b) => b.storeName),
    }..removeWhere((n) => n.trim().isEmpty);
    return displayNamesWithoutSharedPrefix(names);
  }

  String _displayStore(String raw) {
    if (raw.isEmpty || raw == '—') return raw;
    return _storeDisplay[raw] ?? raw;
  }

  /// Distinct physical branches in [rows] (the pseudo-branch is never counted).
  static int _distinctRealBranchCount(Iterable<SellOutRecordModel> rows) {
    final keys = <String>{};
    for (final r in rows) {
      if (!isRealBranch(r.storeId, r.storeName)) continue;
      keys.add(r.storeId.isNotEmpty ? r.storeId : r.storeName);
    }
    return keys.length;
  }

  Widget _buildFullWidthBranchSalesChart(
    BuildContext context,
    ThemeData theme,
    ColorScheme colorScheme,
  ) {
    final activeChainCode = (selectedChain != null && selectedChain!.isNotEmpty)
        ? selectedChain!
        : _chartChain;

    // Ranked list = physical branches only. The «غير موزع على فرع» pseudo-branch
    // stays in إجمالي السلسلة (below) but is never counted, ranked or averaged.
    final List<StoreBenchmarkItem> rawBranches = [
      for (final b in _branchChartItems)
        if (isRealBranch(b.storeId, b.storeName)) b,
    ];
    final double unallocatedRev = unallocatedBranchRevenue(_branchChartItems);
    // Backend ranks include the pseudo-branch row; close the gaps it leaves.
    final List<int> unallocatedRanks = [
      for (final b in _branchChartItems)
        if (!isRealBranch(b.storeId, b.storeName)) b.rank,
    ];
    int displayRank(StoreBenchmarkItem b) =>
        b.rank - unallocatedRanks.where((r) => r < b.rank).length;

    // Sort descending (High to Low) or ascending (Low to High)
    rawBranches.sort((a, b) => _chartSortAscending
        ? a.totalRevenue.compareTo(b.totalRevenue)
        : b.totalRevenue.compareTo(a.totalRevenue));

    final double totalChainRev =
        _branchChartItems.fold<double>(0.0, (acc, b) => acc + b.totalRevenue);
    final double maxBranchRev = rawBranches.isNotEmpty
        ? rawBranches.map((b) => b.totalRevenue).reduce(math.max)
        : 1.0;
    final double avgBranchRev =
        rawBranches.isNotEmpty ? (totalChainRev / rawBranches.length) : 0.0;

    // Identify Highest (#1) and Lowest branch regardless of current sort direction
    StoreBenchmarkItem? highestBranch;
    StoreBenchmarkItem? secondBranch;
    StoreBenchmarkItem? lowestBranch;
    if (rawBranches.isNotEmpty) {
      final descList = List<StoreBenchmarkItem>.from(rawBranches)
        ..sort((a, b) => b.totalRevenue.compareTo(a.totalRevenue));
      highestBranch = descList.first;
      if (descList.length > 1) secondBranch = descList[1];
      lowestBranch = descList.last;
    }

    final int compYear = (_selectedYear > 0 ? _selectedYear : _currentYear) - 1;
    // Ranking header keeps full-period إجمالي السلسلة; (+x% عن YYYY) is like-for-like.
    final double? chainYoYPct = _selectedYear > 0
        ? likeForLikeYoyPct(
            _yoyCurrentTotalChainRevenue, _prevYearTotalChainRevenue)
        : null;

    return TashilCard(
      key: const ValueKey('full_width_branch_sales_chart'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // 1. Chart Header + Interactive Chain & Year (2026 Default / 2025) Controls
          Wrap(
            spacing: TashilSpacing.md,
            runSpacing: TashilSpacing.md,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              // Own semantics container: without it the InkWell's tap action
              // merges with the sibling chain/year chips into one node that
              // spans the whole card header row.
              Semantics(
                container: true,
                button: true,
                expanded: _branchChartExpanded,
                label: 'ترتيب الفروع حسب المبيعات',
                child: InkWell(
                  key: const ValueKey('branch_chart_header'),
                  borderRadius: TashilRadius.mediumBorder,
                  onTap: () => setState(
                      () => _branchChartExpanded = !_branchChartExpanded),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        _branchChartExpanded
                            ? AppIcons.expandLess
                            : AppIcons.expandMore,
                        key: const ValueKey('branch_chart_expand_chevron'),
                        size: 24.0,
                      ),
                      const SizedBox(width: 6.0),
                      Flexible(
                          child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.bar_chart_rounded,
                            color: colorScheme.onSurfaceVariant,
                            size: 20.0,
                          ),
                          const SizedBox(width: TashilSpacing.sm),
                          Flexible(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text('ترتيب الفروع حسب المبيعات',
                                    style: theme.textTheme.titleMedium),
                                const SizedBox(height: TashilSpacing.xs),
                                Text(
                                  isLoading
                                      ? '${_formatChainDisplayAr(activeChainCode)} • ${_selectedYear > 0 ? "سنة $_selectedYear" : "كل السنوات"} • جارٍ التحميل'
                                      : '${_formatChainDisplayAr(activeChainCode)} • ${_selectedYear > 0 ? "سنة $_selectedYear" : "كل السنوات"} • ${rawBranches.length} فرع • إجمالي السلسلة: ${CurrencyFormatter.formatCompactEGP(totalChainRev)}${chainYoYPct != null ? yoyRankingHeaderSuffixAr(pctText: CurrencyFormatter.formatSignedPct(chainYoYPct), compYear: compYear, matchedMonths: _matchedYoyMonths) : (_selectedYear > 0 ? " (— عن $compYear)" : "")}',
                                  key: const ValueKey('branch_chart_header_subtitle'),
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: colorScheme.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      )),
                    ],
                  ),
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _filterRow(
                    theme,
                    'السلسلة',
                    TashilFilterChipGroup<String>(
                      key: const ValueKey('branch_chart_chain_dropdown'),
                      singleSelect: true,
                      options: const [
                        TashilChipOption('fathalla', 'فتح الله'),
                        TashilChipOption('gomla', 'جملة ماركت'),
                        TashilChipOption('beet-elgomla', 'بيت الجملة'),
                        TashilChipOption('carrefour', 'كارفور'),
                        TashilChipOption('spinneys', 'سبينيس'),
                        TashilChipOption('all', 'كل السلاسل'),
                      ],
                      selected: {
                        const [
                          'fathalla',
                          'gomla',
                          'beet-elgomla',
                          'carrefour',
                          'spinneys',
                          'all'
                        ].contains(activeChainCode)
                            ? activeChainCode
                            : 'fathalla'
                      },
                      onChanged: (picked) {
                        final val = picked.first;
                        setState(() {
                          _chartChain = val;
                          selectedChain = val == 'all' ? null : val;
                          selectedStoreId = null;
                        });
                        _loadRecords();
                      },
                    ),
                  ),
                  TashilGap.md,
                  _filterRow(
                    theme,
                    'سنة البيانات',
                    tooltip:
                        'سنة البيانات بتتطبق على المؤشرات والترتيب والجداول',
                    TashilConnectedButtonGroup<int>(
                      key: const ValueKey('branch_chart_year_dropdown'),
                      shape: TashilConnectedShape.pill,
                      segments: [
                        for (final y in [_currentYear, _currentYear - 1, 0])
                          TashilSegment(
                              value: y, label: y == 0 ? 'كل السنوات' : '$y'),
                      ],
                      selected: [_currentYear, _currentYear - 1, 0]
                              .contains(_selectedYear)
                          ? _selectedYear
                          : _currentYear,
                      onChanged: (y) {
                        setState(() {
                          _selectedYear = y;
                          selectedDateRange = null;
                        });
                        _loadRecords();
                      },
                    ),
                  ),
                  TashilGap.md,
                  TashilButtonGroup(
                    items: [
                      TashilButtonItem(
                        key: const ValueKey('branch_chart_sort_toggle'),
                        label: _chartSortAscending
                            ? 'الأقل للأعلى'
                            : 'الأعلى للأقل',
                        icon: _chartSortAscending
                            ? Icons.trending_up_rounded
                            : Icons.trending_down_rounded,
                        kind: TashilButtonKind.outlined,
                        onPressed: () => setState(
                            () => _chartSortAscending = !_chartSortAscending),
                      ),
                    ],
                  ),
                ],
              ),
            ],
          ),

          TashilGap.lg,

          if (!isLoading && unallocatedRev > 0) ...[
            TashilBanner(
              key: const ValueKey('sell_out_unallocated_note'),
              tone: TashilStatusTone.info,
              message:
                  'منها ${CurrencyFormatter.formatCompactEGP(unallocatedRev)} غير موزع على فرع. '
                  'المبلغ ده محسوب في إجمالي السلسلة بس خارج الترتيب وعدد الفروع.',
            ),
            TashilGap.lg,
          ],

          // 2. Quick Executive Branch Highlights Strip (4 Single-Line Cards on One Row + Theme-Derived Palette)
          if (_branchChartExpanded && !isLoading && rawBranches.isNotEmpty) ...[
            LayoutBuilder(
              builder: (context, badgeConstraints) {
                // First 3 cards derive their color directly from the unified Theme primary color
                final Color themePrimary1 = colorScheme.primary;
                final Color themePrimary2 = Color.lerp(
                        colorScheme.primary, colorScheme.secondary, 0.25) ??
                    colorScheme.primary;
                final Color themePrimary3 = Color.lerp(
                        colorScheme.primary, colorScheme.tertiary, 0.35) ??
                    colorScheme.primary;
                final Color themeAccent4 = colorScheme.secondary;

                final cards = <Widget>[
                  if (highestBranch != null)
                    _buildBranchInsightBadge(
                      context,
                      label: 'الأعلى مبيعًا',
                      branchName: _displayStore(highestBranch.storeName),
                      valueText:
                          '${CurrencyFormatter.formatCompactEGP(highestBranch.totalRevenue)} (${totalChainRev > 0 ? ((highestBranch.totalRevenue / totalChainRev) * 100).toStringAsFixed(1) : "0.0"}%)',
                      color: themePrimary1,
                      icon: Icons.emoji_events_rounded,
                      isHighlighted: true,
                    ),
                  if (secondBranch != null)
                    _buildBranchInsightBadge(
                      context,
                      label: 'المركز الثاني',
                      branchName: _displayStore(secondBranch.storeName),
                      valueText:
                          '${CurrencyFormatter.formatCompactEGP(secondBranch.totalRevenue)} (${totalChainRev > 0 ? ((secondBranch.totalRevenue / totalChainRev) * 100).toStringAsFixed(1) : "0.0"}%)',
                      color: themePrimary2,
                      icon: Icons.workspace_premium_rounded,
                    ),
                  _buildBranchInsightBadge(
                    context,
                    label: 'متوسط الفرع',
                    branchName: '${rawBranches.length} فرع نشط',
                    valueText: CurrencyFormatter.formatCompactEGP(avgBranchRev),
                    color: themePrimary3,
                    icon: Icons.analytics_rounded,
                  ),
                  if (lowestBranch != null && rawBranches.length > 1)
                    _buildBranchInsightBadge(
                      context,
                      label: 'الأقل مبيعًا',
                      branchName: _displayStore(lowestBranch.storeName),
                      valueText:
                          '${CurrencyFormatter.formatCompactEGP(lowestBranch.totalRevenue)} (${totalChainRev > 0 ? ((lowestBranch.totalRevenue / totalChainRev) * 100).toStringAsFixed(1) : "0.0"}%)',
                      color: themeAccent4,
                      icon: Icons.trending_down_rounded,
                    ),
                ];

                if (badgeConstraints.maxWidth >= 860 && cards.length == 4) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      IntrinsicHeight(
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Expanded(child: cards[0]),
                            TashilGap.hLg,
                            Expanded(child: cards[1]),
                            TashilGap.hLg,
                            Expanded(child: cards[2]),
                            TashilGap.hLg,
                            Expanded(child: cards[3]),
                          ],
                        ),
                      ),
                      if (selectedStoreId != null) ...[
                        const SizedBox(height: TashilSpacing.sm),
                        Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: TashilButtonGroup(
                            size: TashilButtonSize.xs,
                            items: [
                              TashilButtonItem(
                                label: 'عرض كل الفروع',
                                icon: Icons.filter_alt_off_rounded,
                                kind: TashilButtonKind.text,
                                onPressed: () {
                                  setState(() => selectedStoreId = null);
                                  _loadRecords();
                                },
                              ),
                            ],
                          ),
                        ),
                      ],
                    ],
                  );
                }

                return Wrap(
                  spacing: TashilSpacing.lg,
                  runSpacing: TashilSpacing.sm,
                  children: [
                    ...cards,
                    if (selectedStoreId != null)
                      TashilButtonGroup(
                        size: TashilButtonSize.xs,
                        items: [
                          TashilButtonItem(
                            label: 'عرض كل الفروع',
                            icon: Icons.filter_alt_off_rounded,
                            kind: TashilButtonKind.text,
                            onPressed: () {
                              setState(() => selectedStoreId = null);
                              _loadRecords();
                            },
                          ),
                        ],
                      ),
                  ],
                );
              },
            ),
            TashilGap.lg,
          ],

          // 3. All Branches Visual Chart Area (Split Across Two Rows for Maximum Clarity & Breathing Room)
          if (!_branchChartExpanded)
            const SizedBox.shrink()
          else if (isLoading)
            const Column(
              key: ValueKey('branch_chart_loading_skeleton'),
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TashilSkeleton(height: 28.0),
                TashilGap.sm,
                TashilSkeleton(height: 28.0),
                TashilGap.sm,
                TashilSkeleton(height: 28.0),
              ],
            )
          else if (rawBranches.isEmpty)
            const TashilEmptyState(
              icon: Icons.storefront_rounded,
              title: 'مفيش بيانات فروع للسنة دي',
            )
          else
            // Horizontal Ranked Bars View (All Branches)
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 420.0),
              child: ListView.separated(
                shrinkWrap: true,
                itemCount: rawBranches.length,
                separatorBuilder: (_, __) =>
                    const SizedBox(height: TashilSpacing.sm),
                itemBuilder: (context, idx) {
                  final b = rawBranches[idx];
                  final ratio = maxBranchRev > 0
                      ? (b.totalRevenue / maxBranchRev).clamp(0.02, 1.0)
                      : 0.0;
                  final sharePct = totalChainRev > 0
                      ? (b.totalRevenue / totalChainRev) * 100.0
                      : 0.0;
                  final branchKey =
                      b.storeId.isNotEmpty ? b.storeId : b.storeName;
                  final prevItem = _prevYearBranchMap[branchKey];
                  final yoyCurItem = _yoyCurrentBranchMap[branchKey];
                  final double? branchYoY = _selectedYear > 0
                      ? likeForLikeYoyPct(
                          yoyCurItem?.totalRevenue ?? 0.0,
                          prevItem?.totalRevenue ?? 0.0,
                        )
                      : null;
                  final isSelected = selectedStoreId != null &&
                      (selectedStoreId == b.storeId ||
                          selectedStoreId == b.storeName);

                  final Color barColor = displayRank(b) <= 3
                      ? colorScheme.primary
                      : (b.totalRevenue >= avgBranchRev
                          ? Color.lerp(
                              colorScheme.primary, colorScheme.secondary, 0.35)!
                          : Color.lerp(
                              colorScheme.primary, colorScheme.outline, 0.35)!);

                  return InkWell(
                    borderRadius: TashilRadius.smallBorder,
                    onTap: () {
                      setState(() {
                        selectedStoreId = isSelected
                            ? null
                            : (b.storeId.isNotEmpty ? b.storeId : b.storeName);
                      });
                      _loadRecords();
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: TashilSpacing.md, vertical: 8.0),
                      decoration: BoxDecoration(
                        color: isSelected
                            ? colorScheme.primaryContainer
                                .withValues(alpha: 0.45)
                            : colorScheme.surfaceContainerLowest,
                        borderRadius: TashilRadius.smallBorder,
                        border: Border.all(
                          color: isSelected
                              ? colorScheme.primary
                              : colorScheme.outlineVariant
                                  .withValues(alpha: 0.35),
                        ),
                      ),
                      child: Row(
                        children: [
                          SizedBox(
                            width: 34.0,
                            child: Text(
                              '#${displayRank(b)}',
                              style: Theme.of(context)
                                  .textTheme
                                  .labelMedium
                                  ?.copyWith(
                                      fontWeight: FontWeight.w500,
                                      color: displayRank(b) <= 3
                                          ? colorScheme.primary
                                          : colorScheme.onSurfaceVariant),
                            ),
                          ),
                          SizedBox(
                            width: 190.0,
                            child: Text(
                              _displayStore(b.storeName),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context)
                                  .textTheme
                                  .bodySmall
                                  ?.copyWith(fontWeight: FontWeight.w700),
                            ),
                          ),
                          const SizedBox(width: 10.0),
                          Expanded(
                            child: ClipRRect(
                              borderRadius: TashilRadius.smallBorder,
                              child: LinearProgressIndicator(
                                value: ratio,
                                minHeight: 14.0,
                                backgroundColor: colorScheme
                                    .surfaceContainerHighest
                                    .withValues(alpha: 0.55),
                                color: barColor,
                              ),
                            ),
                          ),
                          const SizedBox(width: TashilSpacing.md),
                          SizedBox(
                            width: 95.0,
                            child: Text(
                              CurrencyFormatter.formatCompactEGP(
                                  b.totalRevenue),
                              textAlign: TextAlign.end,
                              style: Theme.of(context)
                                  .textTheme
                                  .labelMedium
                                  ?.copyWith(
                                      fontWeight: FontWeight.w500,
                                      color: barColor),
                            ),
                          ),
                          const SizedBox(width: TashilSpacing.sm),
                          SizedBox(
                            width: 52.0,
                            child: Text(
                              '${sharePct.toStringAsFixed(1)}%',
                              textAlign: TextAlign.end,
                              style: Theme.of(context)
                                  .textTheme
                                  .labelMedium
                                  ?.copyWith(
                                      fontWeight: FontWeight.w500,
                                      color: colorScheme.onSurfaceVariant),
                            ),
                          ),
                          const SizedBox(width: TashilSpacing.sm),
                          SizedBox(
                            key: ValueKey('branch_growth_slot_${b.rank}'),
                            width: 64.0,
                            child: branchYoY == null
                                ? const SizedBox.shrink()
                                : Text(
                                    CurrencyFormatter.formatSignedPct(branchYoY,
                                        decimals: 0),
                                    textAlign: TextAlign.end,
                                    style: Theme.of(context)
                                        .textTheme
                                        .labelSmall
                                        ?.copyWith(
                                          fontWeight: FontWeight.w700,
                                          color: branchYoY >= 0
                                              ? colorScheme.primary
                                              : colorScheme.error,
                                        ),
                                  ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            )
        ],
      ),
    );
  }

  Widget _buildBranchInsightBadge(
    BuildContext context, {
    required String label,
    required String branchName,
    required String valueText,
    required Color color,
    required IconData icon,
    bool isHighlighted = false,
  }) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final card = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Container(
              padding: TashilInsets.allSm,
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.12),
                borderRadius: TashilRadius.smallBorder,
              ),
              child: Icon(icon, size: 18.0, color: color),
            ),
            TashilGap.hSm,
            Expanded(
              child: Text(
                label,
                style: theme.textTheme.labelMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          ],
        ),
        TashilGap.sm,
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(
              child: Text(
                branchName,
                style: theme.textTheme.labelMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: colorScheme.onSurface,
                ),
              ),
            ),
            TashilGap.hSm,
            TashilStatusTag(label: valueText),
          ],
        ),
      ],
    );
    return KeyedSubtree(
      key: ValueKey('insight_badge_$label'),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 72.0),
        child: isHighlighted
            ? TashilCard.filled(
                padding: const EdgeInsets.symmetric(
                    horizontal: TashilSpacing.md, vertical: TashilSpacing.md),
                child: card)
            : TashilCard.outlined(
                padding: const EdgeInsets.symmetric(
                    horizontal: TashilSpacing.md, vertical: TashilSpacing.md),
                child: card),
      ),
    );
  }

  // ===========================================================================
  // TAB 1: PERFORMANCE & BRANCH ANALYTICS (PARETO 80/20 & STORE VELOCITY)
  // ===========================================================================
  /// Reloads branch matrices for the current [_perfBrand] without blanking the
  /// records table first (SKU KPIs update instantly via client-side filter).
  /// Branch KPIs/table show [_isPerfBrandMatrixLoading] until the scoped matrix
  /// returns — never leave the previous all-brand matrix visible.
  Future<void> _reloadMatricesForPerfBrand() async {
    final seq = ++_recordsLoadSeq;
    if (mounted) {
      setState(() {
        _isPerfBrandMatrixLoading = true;
        // Drop stale matrix so branch KPIs/table cannot keep prior-brand totals
        // for the ~3s store-matrix round-trip.
        _branchChartItems = const [];
        _prevYearBranchMap = const {};
        _prevYearTotalChainRevenue = 0.0;
        _yoyCurrentBranchMap = const {};
        _yoyCurrentTotalChainRevenue = 0.0;
        _matchedYoyMonths = const [];
        _selectedYearMonths = const [];
      });
    }
    final effectiveYear =
        (selectedDateRange == null && _selectedYear > 0) ? _selectedYear : null;
    final effectiveMonth = (selectedDateRange == null && _selectedMonth > 0)
        ? _selectedMonth
        : null;
    final activeChartChain =
        (selectedChain != null && selectedChain!.isNotEmpty)
            ? selectedChain!
            : _chartChain;
    final compYear = (_selectedYear > 0 ? _selectedYear : _currentYear) - 1;
    final loaded = await _repo.load(
      SellOutExplorerQuery(
        chain: selectedChain,
        storeId: selectedStoreId,
        category: selectedCategory,
        query: searchQuery,
        startDate: selectedDateRange != null
            ? _formatDate(selectedDateRange!.start)
            : null,
        endDate: selectedDateRange != null
            ? _formatDate(selectedDateRange!.end)
            : null,
        year: effectiveYear,
        month: effectiveMonth,
        limit: ApiClient.sellOutRecordsPageSize,
        matrixChain: activeChartChain == 'all' ? null : activeChartChain,
        matrixYear: _selectedYear > 0 ? _selectedYear : null,
        compYear: compYear,
        matrixBrand: _perfBrand == 'all' ? null : _perfBrand,
      ),
    );
    if (seq != _recordsLoadSeq || !mounted) return;
    if (loaded case Failure()) {
      setState(() => _isPerfBrandMatrixLoading = false);
      return;
    }
    final data = loaded.valueOrNull!;
    final prevMap = <String, StoreBenchmarkItem>{};
    double prevTotalRev = 0.0;
    for (final b in data.prevBranchMatrix) {
      prevMap[b.storeId.isNotEmpty ? b.storeId : b.storeName] = b;
      prevTotalRev += b.totalRevenue;
    }
    final yoyCurMap = <String, StoreBenchmarkItem>{};
    double yoyCurRev = 0.0;
    for (final b in data.yoyCurrentBranchMatrix) {
      yoyCurMap[b.storeId.isNotEmpty ? b.storeId : b.storeName] = b;
      yoyCurRev += b.totalRevenue;
    }
    setState(() {
      records = data.records;
      if (data.summary != null) _recordsSummary = data.summary!;
      _branchChartItems = data.currentBranchMatrix;
      _prevYearBranchMap = prevMap;
      _prevYearTotalChainRevenue = prevTotalRev;
      _yoyCurrentBranchMap = yoyCurMap;
      _yoyCurrentTotalChainRevenue = yoyCurRev;
      _matchedYoyMonths = data.matchedMonths;
      _selectedYearMonths = data.selectedYearMonths;
      _isPerfBrandMatrixLoading = false;
    });
  }

  Widget _buildPerformanceAndBranchAnalyticsTab(
    BuildContext context,
    ThemeData theme,
    ColorScheme colorScheme,
  ) {
    if (isLoading) {
      return const TashilLoadingState(message: 'بنحمّل البيانات…');
    }

    final cellStyle = theme.textTheme.bodyMedium;
    final cellStrong = cellStyle?.copyWith(fontWeight: FontWeight.w700);

    final chainRecords = _perfChain == 'all'
        ? records
        : records
            .where((r) =>
                r.retailerChain.toLowerCase() == _perfChain.toLowerCase())
            .toList();
    // Brand filter applies to KPI cards, SKU export, and (via matrixBrand reload)
    // the branch table / shares. Client-side filter keeps SKU KPIs in sync
    // immediately while the brand-scoped store-matrix request is in flight.
    final effectiveRecords = filterRecordsByBrand(chainRecords, _perfBrand);

    // 1. Group by Branch — prefer backend matrix (already brand-scoped when
    // matrixBrand was requested). Fall back to aggregating brand-filtered records.
    // While a brand-scoped matrix refetch is in flight, never reuse a stale matrix.
    final branchMap = <String,
        ({
      String storeId,
      String storeName,
      String chain,
      String region,
      int units,
      double revenue,
    })>{};
    final useMatrix = !_isPerfBrandMatrixLoading &&
        _branchChartItems.isNotEmpty &&
        (_perfChain == 'all' ||
            _perfChain.toLowerCase() == _chartChain.toLowerCase());
    if (useMatrix) {
      for (final item in _branchChartItems) {
        final chainName =
            item.retailerChain.isNotEmpty ? item.retailerChain : _chartChain;
        final sId = item.storeId.isNotEmpty ? item.storeId : item.storeName;
        final key = '${chainName}_$sId';
        branchMap[key] = (
          storeId: sId,
          storeName: item.storeName.isNotEmpty ? item.storeName : item.storeId,
          chain: chainName,
          region: item.region.isNotEmpty ? item.region : '—',
          units: item.totalUnits,
          revenue: item.totalRevenue,
        );
      }
    } else {
      for (final r in effectiveRecords) {
        final sId = r.storeId.isNotEmpty ? r.storeId : r.storeName;
        final key = '${r.retailerChain}_$sId';
        final existing = branchMap[key];
        if (existing == null) {
          branchMap[key] = (
            storeId: sId,
            storeName: r.storeName.isNotEmpty ? r.storeName : r.storeId,
            chain: r.retailerChain,
            region: '—',
            units: r.quantitySold,
            revenue: r.netRevenue,
          );
        } else {
          branchMap[key] = (
            storeId: existing.storeId,
            storeName: existing.storeName,
            chain: existing.chain,
            region: existing.region,
            units: existing.units + r.quantitySold,
            revenue: existing.revenue + r.netRevenue,
          );
        }
      }
    }
    final branchList = branchMap.values.toList()
      ..sort((a, b) => b.revenue.compareTo(a.revenue));
    // Physical branches only: the «غير موزع على فرع» pseudo-branch keeps its
    // revenue in the totals (branchList) but is never counted, ranked or averaged.
    final realBranchList = [
      for (final b in branchList)
        if (isRealBranch(b.storeId, b.storeName)) b,
    ];
    final int realBranchesTotal = realBranchList.length;
    final double unallocatedPerfRevenue = branchList
        .where((b) => !isRealBranch(b.storeId, b.storeName))
        .fold<double>(0.0, (sum, b) => sum + b.revenue);

    final int compYear = (_selectedYear > 0 ? _selectedYear : _currentYear) - 1;
    final int currYearLabel = _selectedYear > 0 ? _selectedYear : _currentYear;

    // Branch growth table: the 2026 / 2025 sales columns, the difference and the
    // YoY % all use the SAME matched-month window (see buildBranchGrowthRows).
    final branchGrowthMatrix = buildBranchGrowthRows(
      branches: [
        for (final b in realBranchList)
          BranchGrowthBase(
            storeId: b.storeId,
            storeName: b.storeName,
            chain: b.chain,
            region: b.region,
            units: b.units,
            revenue: b.revenue,
          ),
      ],
      prevByStore: _prevYearBranchMap,
      currentLikeForLikeByStore: _yoyCurrentBranchMap,
    );
    final bool compareMatchedMonths = _selectedMonth == 0 &&
        selectedDateRange == null &&
        _matchedYoyMonths.isNotEmpty;

    final filteredGrowthBranches = branchGrowthMatrix.where((item) {
      if (_perfGrowthStatusFilter != 'all' &&
          item.status != _perfGrowthStatusFilter) {
        return false;
      }
      if (_perfSearch.isNotEmpty) {
        final q = _perfSearch.toLowerCase();
        if (!item.storeName.toLowerCase().contains(q) &&
            !item.region.toLowerCase().contains(q) &&
            !item.chain.toLowerCase().contains(q)) {
          return false;
        }
      }
      return true;
    }).toList();

    final growingBranchesCount =
        branchGrowthMatrix.where((b) => b.status == 'growing').length;
    final decliningBranchesCount =
        branchGrowthMatrix.where((b) => b.status == 'declining').length;
    final newBranchesCount =
        branchGrowthMatrix.where((b) => b.status == 'new_branch').length;
    final totalCurrMatrixRev = _yoyCurrentTotalChainRevenue;
    final totalPrevMatrixRev = _prevYearTotalChainRevenue;
    final totalMatrixVarianceEgp =
        _yoyCurrentTotalChainRevenue - totalPrevMatrixRev;
    final double? totalMatrixYoYPct =
        likeForLikeYoyPct(_yoyCurrentTotalChainRevenue, totalPrevMatrixRev);

    final growingSorted = branchGrowthMatrix
        .where((b) => b.yoyGrowthPct != null)
        .toList()
      ..sort(
          (a, b) => (b.yoyGrowthPct ?? -999).compareTo(a.yoyGrowthPct ?? -999));
    final fastestGrowingBranch =
        growingSorted.isNotEmpty ? growingSorted.first : null;

    // 2. SKU aggregation + brand list from the *chain* scope (so the dropdown
    // still lists every brand). KPI cards / export use brand-filtered records.
    final allSkusForBrandList = aggregatePerfSkus(chainRecords);
    final availableBrands =
        allSkusForBrandList.map((s) => s.brand).toSet().toList()..sort();
    final sortedByRev = aggregatePerfSkus(effectiveRecords);
    final totalRevenueAll =
        effectiveRecords.fold<double>(0.0, (acc, r) => acc + r.netRevenue);
    final pareto = paretoTop20Share(sortedByRev);
    final top20PctCount = pareto.topCount;
    final paretoSharePct = pareto.sharePct;

    final topSku = sortedByRev.isNotEmpty ? sortedByRev.first : null;
    final topBranch = realBranchList.isNotEmpty ? realBranchList.first : null;
    final branchTotalRevenueAll =
        branchList.fold<double>(0.0, (sum, b) => sum + b.revenue);
    final effectiveChainTotalRev =
        branchTotalRevenueAll > 0 ? branchTotalRevenueAll : totalRevenueAll;
    final avgBranchRevenue = realBranchesTotal > 0
        ? (effectiveChainTotalRev / realBranchesTotal)
        : 0.0;
    final unbrandedRem = _perfBrand == 'all'
        ? unbrandedRevenueRemainder(chainRecords, availableBrands)
        : 0.0;

    const monthLabelsAr = <int, String>{
      0: 'كل الشهور',
      1: 'يناير',
      2: 'فبراير',
      3: 'مارس',
      4: 'أبريل',
      5: 'مايو',
      6: 'يونيو',
      7: 'يوليو',
      8: 'أغسطس',
      9: 'سبتمبر',
      10: 'أكتوبر',
      11: 'نوفمبر',
      12: 'ديسمبر',
    };
    final String perfPeriodBadgeAr =
        '${_selectedYear > 0 ? "سنة $_selectedYear" : "كل السنوات"} • ${monthLabelsAr[_selectedMonth] ?? "كل الشهور"}';

    final filteredSkus = sortedByRev.where((sku) {
      if (_perfSearch.isNotEmpty) {
        if (!ApiClient.matchesProductSearch(
          _perfSearch,
          itemCode: sku.itemCode,
          barcode: sku.barcode,
          skuName: sku.skuName,
          category: sku.category,
          brand: sku.brand,
        )) {
          return false;
        }
      }
      return true;
    }).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 1. Executive Performance KPI Summary Cards (4 Cards)
        LayoutBuilder(
          builder: (context, constraints) {
            final card1 = _buildSummaryCard(
              context,
              titleAr: 'الصنف الأعلى مبيعًا',
              titleEn: 'Top SKU',
              value: topSku != null ? topSku.skuName : '—',
              textValue: true,
              // Long item names stay one line (ellipsis + hover tooltip) so
              // this card matches the height of the other three KPIs.
              singleLineValue: true,
              subtitle: topSku != null
                  ? '${CurrencyFormatter.formatCompactEGP(topSku.revenue)} (${CurrencyFormatter.formatNumber(topSku.units)} وحدة) • $perfPeriodBadgeAr'
                  : 'مفيش مبيعات • $perfPeriodBadgeAr',
              icon: Icons.star_rounded,
              color: colorScheme.primary,
            );
            final card2 = _buildSummaryCard(
              context,
              titleAr: 'حصة أعلى 20% من الأصناف',
              titleEn: "Top 20% SKUs' Share",
              value: '${paretoSharePct.toStringAsFixed(1)}%',
              subtitle:
                  '$top20PctCount صنف تحقق معظم المبيعات • $perfPeriodBadgeAr',
              icon: Icons.pie_chart_rounded,
              color: Color.lerp(
                      colorScheme.primary, colorScheme.secondary, 0.30) ??
                  colorScheme.primary,
            );
            final card3 = _buildSummaryCard(
              context,
              titleAr: 'الفرع الأعلى مبيعًا',
              titleEn: 'Top Store',
              value:
                  topBranch != null ? _displayStore(topBranch.storeName) : '—',
              textValue: true,
              subtitle: topBranch != null
                  ? '${sellChainLabelAr(topBranch.chain)} • ${CurrencyFormatter.formatCompactEGP(topBranch.revenue)} • $perfPeriodBadgeAr'
                  : 'مفيش فروع',
              icon: Icons.leaderboard_rounded,
              color:
                  Color.lerp(colorScheme.primary, colorScheme.tertiary, 0.40) ??
                      colorScheme.primary,
              isLoading: _isPerfBrandMatrixLoading,
              loadingKey: const ValueKey('perf_branch_kpi_skeleton_top_store'),
            );
            final card4 = _buildSummaryCard(
              context,
              titleAr: 'متوسط مبيعات الفرع',
              titleEn: 'Avg. Sales per Store',
              value: CurrencyFormatter.formatCompactEGP(avgBranchRevenue),
              subtitle: '$realBranchesTotal فرع نشط • $perfPeriodBadgeAr',
              icon: Icons.speed_rounded,
              color: colorScheme.secondary,
              isLoading: _isPerfBrandMatrixLoading,
              loadingKey: const ValueKey('perf_branch_kpi_skeleton_avg_store'),
            );

            return _buildFourCardResponsiveLayout(
              constraints.maxWidth,
              card1,
              card2,
              card3,
              card4,
            );
          },
        ),

        TashilGap.xl,

        // 2. Filter Bar for Performance Analytics
        TashilCard(
          key: const ValueKey('perf_filter_bar'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                spacing: TashilSpacing.xl,
                runSpacing: TashilSpacing.lg,
                children: [
                  _filterRow(
                    theme,
                    'سنة البيانات',
                    TashilConnectedButtonGroup<int>(
                      key: const ValueKey('perf_year_dropdown'),
                      shape: TashilConnectedShape.pill,
                      segments: [
                        for (final y in _recentYears)
                          TashilSegment(value: y, label: '$y'),
                        const TashilSegment(value: 0, label: 'كل السنوات'),
                      ],
                      selected: [..._recentYears, 0].contains(_selectedYear)
                          ? _selectedYear
                          : _currentYear,
                      onChanged: (v) {
                        setState(() {
                          _selectedYear = v;
                          selectedDateRange = null;
                        });
                        _loadRecords();
                      },
                    ),
                  ),
                  _filterRow(
                    theme,
                    'السلسلة',
                    TashilFilterChipGroup<String>(
                      key: const ValueKey('perf_chain_dropdown'),
                      singleSelect: true,
                      options: const [
                        TashilChipOption('all', 'كل السلاسل'),
                        TashilChipOption('fathalla', 'فتح الله'),
                        TashilChipOption('gomla', 'جملة ماركت'),
                        TashilChipOption('beet-elgomla', 'بيت الجملة'),
                        TashilChipOption('chain-1080314', 'الوكالة'),
                      ],
                      selected: {_perfChain},
                      onChanged: (picked) {
                        final v = picked.first;
                        setState(() {
                          _perfChain = v;
                          selectedChain = v == 'all' ? null : v;
                          if (v != 'all') _chartChain = v;
                        });
                        _loadRecords();
                      },
                    ),
                  ),
                ],
              ),
              TashilGap.lg,
              _filterRow(
                theme,
                'الشهر',
                TashilFilterChipGroup<int>(
                  key: const ValueKey('perf_month_dropdown'),
                  singleSelect: true,
                  options: [
                    for (final e in monthLabelsAr.entries)
                      TashilChipOption(e.key, e.value),
                  ],
                  selected: {_selectedMonth},
                  onChanged: (picked) {
                    setState(() {
                      _selectedMonth = picked.first;
                      selectedDateRange = null;
                    });
                    _loadRecords();
                  },
                ),
              ),
              TashilGap.lg,
              Wrap(
                spacing: TashilSpacing.md,
                runSpacing: TashilSpacing.md,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  TashilButtonGroup(
                    items: [
                      TashilButtonItem(
                        key: const ValueKey('perf_brand_dropdown'),
                        label: resolvePerfBrandDropdownValue(
                                    _perfBrand, availableBrands) ==
                                'all'
                            ? 'العلامة التجارية: الكل'
                            : 'العلامة التجارية: ${resolvePerfBrandDropdownValue(_perfBrand, availableBrands)}',
                        icon: Icons.branding_watermark_rounded,
                        kind: _perfBrand == 'all'
                            ? TashilButtonKind.outlined
                            : TashilButtonKind.tonal,
                        onPressed: () async {
                          final picked = await showTashilChoiceDialog<String>(
                            context,
                            title: 'العلامة التجارية',
                            selected: resolvePerfBrandDropdownValue(
                                _perfBrand, availableBrands),
                            choices: [
                              const TashilChoice(
                                  value: 'all', label: 'كل العلامات التجارية'),
                              for (final b in availableBrands)
                                TashilChoice(value: b, label: b),
                            ],
                          );
                          if (picked == null || !mounted) return;
                          setState(() => _perfBrand = picked);
                          _reloadMatricesForPerfBrand();
                        },
                      ),
                    ],
                  ),
                  SizedBox(
                    width: 320.0,
                    child: TashilSearchField(
                      key: const ValueKey('perf_search_field'),
                      controller: _perfSearchController,
                      hintText: 'ابحث بالفرع أو المنطقة أو الصنف',
                      onDebouncedChanged: (val) =>
                          setState(() => _perfSearch = val),
                      onCleared: () => setState(() => _perfSearch = ''),
                    ),
                  ),
                  TashilButtonGroup(
                    items: [
                      TashilButtonItem(
                        label: 'تصدير',
                        tooltip: 'تصدير بصيغة CSV',
                        icon: Icons.download_rounded,
                        kind: TashilButtonKind.outlined,
                        onPressed: () {
                          final headers = [
                            'الترتيب',
                            'اسم الصنف',
                            'العلامة التجارية',
                            'الفئة',
                            'الوحدات المباعة',
                            'صافي المبيعات (ج.م)',
                            'نسبة المساهمة'
                          ];
                          final rows =
                              filteredSkus.asMap().entries.map((entry) {
                            final idx = entry.key + 1;
                            final s = entry.value;
                            final share = totalRevenueAll > 0
                                ? (s.revenue / totalRevenueAll) * 100
                                : 0.0;
                            return [
                              idx,
                              s.skuName,
                              s.brand,
                              s.category,
                              s.units,
                              s.revenue,
                              '${share.toStringAsFixed(1)}%'
                            ];
                          }).toList();
                          final csv = ExcelExportService.generateCsv(
                              headers: headers, rows: rows);
                          final fn =
                              'tashil_pareto_performance_${DateTime.now().millisecondsSinceEpoch}.csv';
                          ExcelExportService.downloadCsv(fn, csv);
                          M3Feedback.showSuccess(context, 'تم تصدير التقرير.');
                        },
                      ),
                      TashilButtonItem(
                        label: 'طباعة',
                        icon: Icons.print_rounded,
                        kind: TashilButtonKind.tonal,
                        onPressed: () {
                          final headers = [
                            'الفرع',
                            'السلسلة',
                            'الوحدات المباعة',
                            'صافي المبيعات (ج.م)',
                            'الحصة %'
                          ];
                          final rows = branchList.map((b) {
                            final share = totalRevenueAll > 0
                                ? (b.revenue / totalRevenueAll) * 100
                                : 0.0;
                            return [
                              b.storeName,
                              sellChainLabelAr(b.chain),
                              b.units,
                              CurrencyFormatter.formatEGP(b.revenue),
                              '${share.toStringAsFixed(1)}%'
                            ];
                          }).toList();
                          final html =
                              ExcelExportService.generatePrintableReport(
                            title: 'تقرير أداء الفروع',
                            headers: headers,
                            rows: rows,
                            metadata: {
                              'إجمالي المبيعات':
                                  CurrencyFormatter.formatEGP(totalRevenueAll),
                              'عدد الفروع': '$realBranchesTotal',
                            },
                          );
                          final fn =
                              'tashil_branch_velocity_${DateTime.now().millisecondsSinceEpoch}.html';
                          ExcelExportService.downloadHtml(fn, html);
                          M3Feedback.showSuccess(
                              context, 'التقرير جاهز للطباعة.');
                        },
                      ),
                    ],
                  ),
                ],
              ),
            ],
          ),
        ),

        TashilGap.xl,

        // 3. Section A: Top Branches Sales Velocity Table
        if (_isPerfBrandMatrixLoading)
          TashilCard(
            key: const ValueKey('branch_velocity_section'),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('أداء الفروع', style: theme.textTheme.titleMedium),
                TashilGap.lg,
                const TashilLoadingState(
                  key: ValueKey('perf_branch_table_loading'),
                ),
              ],
            ),
          )
        else
          TashilDataTable(
            key: const ValueKey('branch_velocity_section'),
            title: 'أداء الفروع',
            subtitle: [
              _perfBrand == 'all'
                  ? '$realBranchesTotal فرع نشط'
                  : '$realBranchesTotal فرع • $_perfBrand',
              if (unallocatedPerfRevenue > 0)
                'منها ${CurrencyFormatter.formatCompactEGP(unallocatedPerfRevenue)} غير موزع على فرع',
              if (_perfBrand == 'all' && unbrandedRem > 0.5)
                'متبقي بدون علامة تجارية معروفة: ${CurrencyFormatter.formatCompactEGP(unbrandedRem)}',
            ].join(' • '),
            semanticsLabel: 'جدول أداء الفروع',
            emptyState: const TashilEmptyState(
              icon: Icons.storefront_rounded,
              title: 'مفيش فروع',
              message: 'مفيش بيانات فروع للفلاتر دي.',
            ),
            columns: [
              TashilTableCells.column('الترتيب'),
              TashilTableCells.column('الفرع'),
              TashilTableCells.column('السلسلة'),
              TashilTableCells.column('الكمية المباعة', numeric: true),
              TashilTableCells.column('صافي المبيعات (ج.م)', numeric: true),
              TashilTableCells.column('حصة المبيعات %', numeric: true),
            ],
            rows: realBranchList.asMap().entries.map((entry) {
              final idx = entry.key + 1;
              final b = entry.value;
              final sharePct = branchTotalRevenueAll > 0
                  ? (b.revenue / branchTotalRevenueAll) * 100
                  : 0.0;
              return DataRow(
                cells: [
                  DataCell(
                    TashilStatusTag(
                      key: const ValueKey('branch_rank_badge'),
                      label: '$idx',
                      tone: idx <= 3
                          ? TashilStatusTone.info
                          : TashilStatusTone.neutral,
                    ),
                  ),
                  TashilTableCells.text(_displayStore(b.storeName),
                      style: cellStrong),
                  DataCell(TashilStatusTag(label: sellChainLabelAr(b.chain))),
                  TashilTableCells.number(
                      CurrencyFormatter.formatNumber(b.units)),
                  TashilTableCells.number(
                    CurrencyFormatter.formatEGP(b.revenue),
                    style: cellStrong?.copyWith(color: colorScheme.primary),
                  ),
                  DataCell(
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SizedBox(
                          width: 50.0,
                          child: ClipRRect(
                            borderRadius: TashilRadius.extraSmallBorder,
                            child: LinearProgressIndicator(
                              value: (sharePct / 100).clamp(0.0, 1.0),
                              backgroundColor:
                                  colorScheme.surfaceContainerHighest,
                              color: colorScheme.primary,
                              minHeight: 6.0,
                            ),
                          ),
                        ),
                        TashilGap.hSm,
                        Text('${sharePct.toStringAsFixed(1)}%',
                            style: cellStyle),
                      ],
                    ),
                  ),
                ],
              );
            }).toList(),
          ),

        TashilGap.xl,

        // 4. Section B: Branch YoY & MoM Growth Matrix
        Column(
          key: const ValueKey('branch_growth_matrix_section'),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: TashilSpacing.md,
              runSpacing: TashilSpacing.sm,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      padding: TashilInsets.allSm,
                      decoration: BoxDecoration(
                        color: colorScheme.primaryContainer
                            .withValues(alpha: 0.55),
                        borderRadius: TashilRadius.smallBorder,
                      ),
                      child: Icon(
                        Icons.trending_up_rounded,
                        color: colorScheme.primary,
                        size: 20.0,
                      ),
                    ),
                    TashilGap.hMd,
                    Flexible(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            'نمو الفروع: $currYearLabel مقابل $compYear',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.titleMedium,
                          ),
                          TashilGap.xs,
                          Text(
                            compareMatchedMonths
                                ? 'مقارنة نفس الشهور: ${matchedMonthsLabelAr(_matchedYoyMonths)} • سنة $currYearLabel مقابل $compYear'
                                : 'نمو الفروع (سنوي وشهري) • $perfPeriodBadgeAr',
                            key: const ValueKey('branch_growth_subtitle'),
                            maxLines: 2,
                            style: theme.textTheme.bodySmall
                                ?.copyWith(color: colorScheme.onSurfaceVariant),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                TashilConnectedButtonGroup<String>(
                  shape: TashilConnectedShape.pill,
                  showCheckmark: false,
                  minSegmentWidth: 0,
                  segments: [
                    TashilSegment(
                        value: 'all',
                        label: 'الكل (${branchGrowthMatrix.length})'),
                    TashilSegment(
                        value: 'growing',
                        icon: AppIcons.trendingUp,
                        label: 'فروع نامية ($growingBranchesCount)'),
                    TashilSegment(
                        value: 'declining',
                        icon: AppIcons.trendingDown,
                        label: 'فروع متراجعة ($decliningBranchesCount)'),
                    if (newBranchesCount > 0)
                      TashilSegment(
                          value: 'new_branch',
                          icon: AppIcons.newItem,
                          label: 'فروع جديدة ($newBranchesCount)'),
                  ],
                  selected: _perfGrowthStatusFilter,
                  onChanged: (v) => setState(() => _perfGrowthStatusFilter = v),
                ),
              ],
            ),
            TashilGap.md,

            // 4 summary strips inside the growth matrix
            LayoutBuilder(
              builder: (context, box) {
                final tone1 = colorScheme.primary;
                final tone2 = Color.lerp(
                        colorScheme.primary, colorScheme.secondary, 0.30) ??
                    colorScheme.primary;
                final tone3 = Color.lerp(
                        colorScheme.primary, colorScheme.tertiary, 0.45) ??
                    colorScheme.primary;
                final tone4 = Color.lerp(
                        colorScheme.primary, colorScheme.outline, 0.35) ??
                    colorScheme.primary;

                final isPosTotal = totalMatrixVarianceEgp >= 0;
                final totalYoYBadge = totalMatrixYoYPct != null
                    ? '${CurrencyFormatter.formatSignedPct(totalMatrixYoYPct)} (${CurrencyFormatter.formatCompactEGP(totalMatrixVarianceEgp)})'
                    : CurrencyFormatter.formatCompactEGP(totalCurrMatrixRev);

                final stripCards = [
                  _buildBranchInsightBadge(
                    context,
                    label: 'نمو السلسلة ($currYearLabel مقابل $compYear)',
                    branchName: totalYoYBadge,
                    valueText:
                        CurrencyFormatter.formatCompactEGP(totalCurrMatrixRev),
                    color: tone1,
                    icon: isPosTotal
                        ? Icons.trending_up_rounded
                        : Icons.trending_down_rounded,
                    isHighlighted: true,
                  ),
                  _buildBranchInsightBadge(
                    context,
                    label: 'أسرع فرع نمواً',
                    branchName: fastestGrowingBranch != null
                        ? _displayStore(fastestGrowingBranch.storeName)
                        : '—',
                    valueText: fastestGrowingBranch != null
                        ? CurrencyFormatter.formatSignedPct(
                            fastestGrowingBranch.yoyGrowthPct ?? 0)
                        : '—',
                    color: tone2,
                    icon: Icons.rocket_launch_rounded,
                  ),
                  _buildBranchInsightBadge(
                    context,
                    label: 'الفروع الصاعدة',
                    branchName: '$growingBranchesCount فرع صاعد',
                    valueText: 'من ${branchGrowthMatrix.length}',
                    color: tone3,
                    icon: Icons.auto_graph_rounded,
                  ),
                  _buildBranchInsightBadge(
                    context,
                    label: 'تحتاج تنشيط',
                    branchName: '$decliningBranchesCount فرع',
                    valueText: 'مقارنة بـ $compYear',
                    color: tone4,
                    icon: Icons.campaign_rounded,
                  ),
                ];

                if (box.maxWidth >= 900) {
                  return IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(child: stripCards[0]),
                        TashilGap.hSm,
                        Expanded(child: stripCards[1]),
                        TashilGap.hSm,
                        Expanded(child: stripCards[2]),
                        TashilGap.hSm,
                        Expanded(child: stripCards[3]),
                      ],
                    ),
                  );
                }
                return Wrap(
                  spacing: TashilSpacing.sm,
                  runSpacing: TashilSpacing.sm,
                  children: stripCards
                      .map((c) =>
                          SizedBox(width: (box.maxWidth - 8.0) / 2, child: c))
                      .toList(),
                );
              },
            ),
            TashilGap.md,

            TashilDataTable(
              key: const ValueKey('branch_growth_table'),
              semanticsLabel: 'جدول نمو الفروع',
              emptyState: const TashilEmptyState(
                icon: Icons.trending_up_rounded,
                title: 'مفيش فروع',
                message: 'مفيش فروع مطابقة للفلتر ده.',
              ),
              columns: [
                const DataColumn(
                  headingRowAlignment: MainAxisAlignment.start,
                  label: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SizedBox(
                        width: _branchRankWidth,
                        child: Text('#', textAlign: TextAlign.center),
                      ),
                      TashilGap.hSm,
                      Text('الفرع والمنطقة'),
                    ],
                  ),
                ),
                TashilTableCells.column('مبيعات $currYearLabel (ج.م)',
                    numeric: true),
                TashilTableCells.column('مبيعات $compYear (ج.م)',
                    numeric: true),
                TashilTableCells.column('الفرق', numeric: true),
                TashilTableCells.column('النمو السنوي %', numeric: true),
                TashilTableCells.column(
                    _selectedMonth > 0
                        ? 'مبيعات الشهر الحالي'
                        : 'المتوسط الشهري',
                    numeric: true),
                TashilTableCells.column('الحالة'),
              ],
              rows: filteredGrowthBranches.asMap().entries.map((entry) {
                final rank = entry.key + 1;
                final item = entry.value;
                final isPositive = item.varianceEgp >= 0;
                final yoyPct = item.yoyGrowthPct;
                final monthlyRunRate = _selectedMonth > 0
                    ? item.fullPeriodRevenue
                    : item.fullPeriodRevenue / 12.0;

                TashilStatusTone statusTone;
                String statusLabel;
                IconData statusIcon;

                if (item.status == 'new_branch') {
                  statusTone = TashilStatusTone.neutral;
                  statusLabel = 'فرع جديد';
                  statusIcon = AppIcons.newItem;
                } else if (item.status == 'growing') {
                  statusTone = TashilStatusTone.success;
                  statusLabel = (yoyPct ?? 0) >= 15.0 ? 'نمو قوي' : 'نمو';
                  statusIcon = AppIcons.trendingUp;
                } else {
                  statusTone = TashilStatusTone.error;
                  statusLabel = 'متراجع';
                  statusIcon = AppIcons.trendingDown;
                }

                return DataRow(
                  cells: [
                    DataCell(
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          SizedBox(
                            key: ValueKey('branch_growth_rank_${item.storeId}'),
                            width: _branchRankWidth,
                            child: Text(
                              '$rank',
                              textAlign: TextAlign.center,
                              style: cellStrong?.copyWith(
                                  color: colorScheme.onSurfaceVariant),
                            ),
                          ),
                          TashilGap.hSm,
                          Flexible(
                            child: Column(
                              key: ValueKey(
                                  'branch_growth_name_${item.storeId}'),
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Text(_displayStore(item.storeName),
                                    style: cellStrong),
                                Text(
                                  '${sellChainLabelAr(item.chain)} • ${item.region}',
                                  style: theme.textTheme.labelSmall?.copyWith(
                                      color: colorScheme.onSurfaceVariant),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    DataCell(
                      Text(
                        item.currentRevenue > 0
                            ? CurrencyFormatter.formatEGP(item.currentRevenue)
                            : '—',
                        key: ValueKey('branch_growth_cur_${item.storeId}'),
                        style: cellStrong?.copyWith(color: colorScheme.primary),
                      ),
                    ),
                    DataCell(
                      Text(
                        item.hasPrevYear
                            ? CurrencyFormatter.formatEGP(item.prevRevenue)
                            : '—',
                        key: ValueKey('branch_growth_prev_${item.storeId}'),
                        style: cellStyle?.copyWith(
                          fontWeight: FontWeight.w500,
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                    DataCell(
                      Text(
                        '${isPositive ? "+" : ""}${CurrencyFormatter.formatCompactEGP(item.varianceEgp)}',
                        key: ValueKey('branch_growth_diff_${item.storeId}'),
                        style: cellStrong?.copyWith(
                          color: isPositive
                              ? colorScheme.primary
                              : colorScheme.error,
                        ),
                      ),
                    ),
                    DataCell(
                      yoyPct != null
                          ? Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  yoyPct >= 0
                                      ? Icons.arrow_upward_rounded
                                      : Icons.arrow_downward_rounded,
                                  size: 18.0,
                                  color: yoyPct >= 0
                                      ? colorScheme.primary
                                      : colorScheme.error,
                                ),
                                TashilGap.hXs,
                                Text(
                                  CurrencyFormatter.formatSignedPct(yoyPct),
                                  style: cellStrong?.copyWith(
                                    color: yoyPct >= 0
                                        ? colorScheme.primary
                                        : colorScheme.error,
                                  ),
                                ),
                              ],
                            )
                          : Text(
                              'جديد ($currYearLabel)',
                              style: theme.textTheme.labelMedium?.copyWith(
                                  fontWeight: FontWeight.w500,
                                  color: colorScheme.onSurfaceVariant),
                            ),
                    ),
                    DataCell(
                      Text(
                        CurrencyFormatter.formatCompactEGP(monthlyRunRate),
                        style: cellStrong,
                      ),
                    ),
                    DataCell(
                      TashilStatusTag(
                        label: statusLabel,
                        tone: statusTone,
                        icon: statusIcon,
                      ),
                    ),
                  ],
                );
              }).toList(),
            ),
          ],
        ),
      ],
    );
  }

  // ===========================================================================
  // TAB 3: UPLOADED SELL-OUT EXCEL SHEETS ARCHIVE (CUMULATIVE UPLOAD / REPLACE / DELETE)
  // ===========================================================================
  Widget _buildUploadedSellOutSheetsTab(
    BuildContext context,
    ThemeData theme,
    ColorScheme colorScheme,
  ) {
    const monthChoices = <int, String>{
      0: 'من الملف تلقائيًا',
      1: 'يناير',
      2: 'فبراير',
      3: 'مارس',
      4: 'أبريل',
      5: 'مايو',
      6: 'يونيو',
      7: 'يوليو',
      8: 'أغسطس',
      9: 'سبتمبر',
      10: 'أكتوبر',
      11: 'نوفمبر',
      12: 'ديسمبر',
    };
    final cellStyle = theme.textTheme.bodyMedium;
    final cellStrong = cellStyle?.copyWith(fontWeight: FontWeight.w700);

    void startUpload() => _pickAndUploadSellOutFile(
          forceChain: _archiveUploadChain,
          forceYear: _archiveUploadYear > 0 ? _archiveUploadYear : null,
          forceMonth: _archiveUploadMonth > 0 ? _archiveUploadMonth : null,
        );

    final Widget table;
    if (_isLoadingArchive) {
      table = const TashilCard(
        child: TashilLoadingState(message: 'بنحمّل الملفات…'),
      );
    } else if (_archiveLoadFailed && _archivedSellOutFiles.isEmpty) {
      table = TashilCard(
        child: TashilErrorState(
          key: const ValueKey('sell_out_archive_load_error'),
          title: 'تعذر تحميل الملفات المرفوعة',
          message: 'السيرفر مشغول أو الاتصال اتقطع. جرّب تاني كمان شوية.',
          onRetry: () => _loadSellOutArchive(forceRefresh: true),
        ),
      );
    } else if (_archivedSellOutFiles.isEmpty) {
      table = const TashilCard(
        child: TashilEmptyState(
          icon: Icons.folder_off_rounded,
          title: 'مفيش ملفات مرفوعة لسه',
          message: 'ارفع أول ملف عشان تبدأ.',
        ),
      );
    } else {
      // Left on TableScrollContainer + DataTable: the actions column is
      // pinned at the row end (pinnedEnd) and the file column takes the
      // widest share, neither of which TashilDataTable can express.
      table = Container(
        decoration: BoxDecoration(
          color: colorScheme.surface,
          borderRadius: TashilRadius.mediumBorder,
          border: Border.all(color: colorScheme.outlineVariant),
        ),
        clipBehavior: Clip.antiAlias,
        child: TableScrollContainer(
          controller: _archiveSheetsScrollController,
          showSwipeHint: true,
          columnFlex: const [1.3, 0.95, 0.85, 0.85, 0.95, 0.95, 1.2],
          pinnedEnd: _buildArchiveActionsColumn(context),
          child: DataTable(
            key: const ValueKey('uploaded_files_table'),
            columnSpacing: TashilSpacing.lg,
            horizontalMargin: TashilSpacing.lg,
            headingRowHeight: _archiveHeadingHeight,
            dataRowMinHeight: _archiveRowHeight,
            dataRowMaxHeight: _archiveRowHeight,
            headingRowColor: WidgetStatePropertyAll(
              colorScheme.surfaceContainerHigh.withValues(alpha: 0.5),
            ),
            columns: [
              const DataColumn(
                  headingRowAlignment: MainAxisAlignment.center,
                  label: Text('الملف')),
              const DataColumn(
                  headingRowAlignment: MainAxisAlignment.center,
                  label: Text('السلسلة')),
              const DataColumn(
                  headingRowAlignment: MainAxisAlignment.center,
                  label: Text('الفترة')),
              const DataColumn(
                  headingRowAlignment: MainAxisAlignment.center,
                  label: Text('المعاملات'),
                  numeric: true),
              DataColumn(
                  headingRowAlignment: MainAxisAlignment.center,
                  label: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 64.0),
                      child: const Text('الوحدات المباعة',
                          maxLines: 2,
                          softWrap: true,
                          textAlign: TextAlign.center)),
                  numeric: true),
              DataColumn(
                  headingRowAlignment: MainAxisAlignment.center,
                  label: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 64.0),
                      child: const Text('صافي Sell-Out (ج.م)',
                          maxLines: 2,
                          softWrap: true,
                          textAlign: TextAlign.center)),
                  numeric: true),
              const DataColumn(
                  headingRowAlignment: MainAxisAlignment.center,
                  label: Text('تاريخ الرفع')),
            ],
            rows: _archivedSellOutFiles.map((file) {
              final periodText =
                  file.targetMonth.isNotEmpty && file.targetMonth != 'auto'
                      ? '${file.targetMonth} / ${file.targetYear}'
                      : 'سنة ${file.targetYear}';

              return DataRow(
                cells: [
                  DataCell(
                    TestSemantics(
                      identifier: TestIds.fileRow(
                        archiveId: file.id,
                        fileName: file.fileName,
                      ),
                      label: file.fileName,
                      container: true,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.description_rounded,
                            color: colorScheme.primary,
                            size: 20.0,
                          ),
                          TashilGap.hSm,
                          Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Tooltip(
                                message: file.fileName,
                                child: Text(
                                  sheetShortName(file.fileName),
                                  style: cellStrong,
                                ),
                              ),
                              Text(
                                _formatFileSize(file.fileSizeBytes),
                                style: theme.textTheme.labelSmall?.copyWith(
                                    color: colorScheme.onSurfaceVariant),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                  DataCell(TashilStatusTag(
                      label: sellChainLabelAr(file.retailChain))),
                  DataCell(Text(periodText,
                      style: cellStyle?.copyWith(fontWeight: FontWeight.w500))),
                  DataCell(
                    Text(
                      CurrencyFormatter.formatNumber(file.rowsIngested),
                      key: ValueKey('file_rows_${file.id}'),
                      style: cellStrong,
                    ),
                  ),
                  DataCell(
                    // Units sold (total_units), not the row count.
                    Text(
                      file.totalUnits == null
                          ? '—'
                          : CurrencyFormatter.formatNumber(
                              file.totalUnits!.round()),
                      key: ValueKey('file_units_${file.id}'),
                      style: cellStrong,
                    ),
                  ),
                  DataCell(
                    Text(
                      CurrencyFormatter.formatEGP(file.totalRevenue),
                      style: cellStrong?.copyWith(color: colorScheme.primary),
                    ),
                  ),
                  DataCell(
                    Tooltip(
                      message: () {
                        final uploaded =
                            AppDateFormat.tryFormat(file.uploadedAt);
                        if (file.lastIngestedAt.isEmpty ||
                            file.lastIngestedAt == file.uploadedAt) {
                          return uploaded;
                        }
                        return '$uploaded • آخر استيراد: ${AppDateFormat.tryFormat(file.lastIngestedAt)}';
                      }(),
                      child: Text(
                        AppDateFormat.tryFormat(file.uploadedAt,
                            withTime: false),
                        textAlign: TextAlign.center,
                        maxLines: 1,
                        softWrap: false,
                        style: cellStyle?.copyWith(
                            color: colorScheme.onSurfaceVariant),
                      ),
                    ),
                  ),
                ],
              );
            }).toList(),
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 1. Upload controls
        TashilCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    Icons.cloud_upload_rounded,
                    color: colorScheme.onSurfaceVariant,
                    size: 20.0,
                  ),
                  TashilGap.hSm,
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('ملفات Sell-Out المرفوعة',
                            style: theme.textTheme.titleMedium),
                        TashilGap.xs,
                        Text(
                          'ارفع ملف كل شهر، وتقدر تستبدله أو تنزّله أو تحذفه.',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              TashilGap.lg,
              Wrap(
                spacing: TashilSpacing.xl,
                runSpacing: TashilSpacing.lg,
                children: [
                  _filterRow(
                    theme,
                    'السلسلة',
                    TashilFilterChipGroup<String>(
                      key: const ValueKey('archive_upload_chain'),
                      singleSelect: true,
                      options: const [
                        TashilChipOption('fathalla', 'فتح الله'),
                        TashilChipOption('gomla', 'جملة ماركت'),
                        TashilChipOption('beet-elgomla', 'بيت الجملة'),
                        TashilChipOption('chain-1080314', 'الوكالة'),
                      ],
                      selected: {_archiveUploadChain},
                      onChanged: (picked) =>
                          setState(() => _archiveUploadChain = picked.first),
                    ),
                  ),
                  _filterRow(
                    theme,
                    'السنة (اختياري)',
                    TashilConnectedButtonGroup<int>(
                      key: const ValueKey('archive_upload_year'),
                      shape: TashilConnectedShape.pill,
                      segments: [
                        const TashilSegment(
                            value: 0, label: 'من الملف تلقائيًا'),
                        for (final y in _recentYears)
                          TashilSegment(value: y, label: '$y'),
                      ],
                      selected: _archiveUploadYear,
                      onChanged: (v) => setState(() => _archiveUploadYear = v),
                    ),
                  ),
                ],
              ),
              TashilGap.lg,
              _filterRow(
                theme,
                'الشهر (اختياري)',
                TashilFilterChipGroup<int>(
                  key: const ValueKey('archive_upload_month'),
                  singleSelect: true,
                  options: [
                    for (final e in monthChoices.entries)
                      TashilChipOption(e.key, e.value),
                  ],
                  selected: {_archiveUploadMonth},
                  onChanged: (picked) =>
                      setState(() => _archiveUploadMonth = picked.first),
                ),
              ),
              TashilGap.lg,
              TashilButtonGroup(
                items: [
                  TashilButtonItem(
                    key: const ValueKey('archive_upload_button'),
                    label: 'رفع ملف Sell-Out',
                    icon: Icons.upload_file_rounded,
                    kind: TashilButtonKind.filled,
                    isLoading: _isUploading && _replacingFileId == null,
                    semanticsIdentifier: TestIds.selloutUploadButton,
                    onPressed: _isUploading ? null : startUpload,
                  ),
                  TashilButtonItem(
                    key: const ValueKey('archive_refresh_button'),
                    label: 'تحديث',
                    icon: Icons.refresh_rounded,
                    kind: TashilButtonKind.outlined,
                    onPressed: _isLoadingArchive
                        ? null
                        : () => _loadSellOutArchive(forceRefresh: true),
                  ),
                ],
              ),
            ],
          ),
        ),

        TashilGap.xl,

        // 2. Uploaded Sell-Out Sheets Table
        TestSemantics(
          identifier: TestIds.uploadedFilesList,
          label: 'الملفات المرفوعة (${_archivedSellOutFiles.length})',
          container: true,
          child: KeyedSubtree(
            key: const ValueKey('uploaded_files_section'),
            child: table,
          ),
        ),
      ],
    );
  }

  static const double _archiveHeadingHeight = 48.0;
  static const double _archiveRowHeight = 72.0;

  Widget _buildArchiveActionsColumn(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final divider = Divider.createBorderSide(context, width: 1.0);
    return IntrinsicWidth(
      key: const ValueKey('uploaded_files_actions_column'),
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: BorderDirectional(
              start: BorderSide(color: colorScheme.outlineVariant)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              height: _archiveHeadingHeight,
              alignment: Alignment.center,
              padding: const EdgeInsets.symmetric(horizontal: TashilSpacing.lg),
              color: colorScheme.surfaceContainerHigh.withValues(alpha: 0.5),
              child: Text('الإجراءات',
                  style: theme.dataTableTheme.headingTextStyle ??
                      theme.textTheme.titleSmall),
            ),
            for (final file in _archivedSellOutFiles)
              Container(
                height: _archiveRowHeight,
                alignment: Alignment.center,
                padding:
                    const EdgeInsets.symmetric(horizontal: TashilSpacing.lg),
                decoration: BoxDecoration(border: Border(top: divider)),
                child: Builder(builder: (context) {
                  final isDeleting = _deletingFileId == file.id;
                  final isReplacing = _replacingFileId == file.id;
                  return ArchiveActionsGroup(
                    archiveId: file.id,
                    fileName: file.fileName,
                    isEditing: isReplacing,
                    isDeleting: isDeleting,
                    onEdit: (isDeleting || isReplacing || _isUploading)
                        ? null
                        : () => _pickAndUploadSellOutFile(
                              replaceArchiveId: file.id,
                              forceChain: file.retailChain,
                            ),
                    onDownload: () => _handleDownloadSellOutSheet(file),
                    onDelete: (isDeleting || isReplacing || _isUploading)
                        ? null
                        : () => _confirmAndDeleteSellOutSheet(file),
                  );
                }),
              ),
          ],
        ),
      ),
    );
  }

  // ===========================================================================
  // RESPONSIVE LAYOUT HELPERS (SYMMETRICAL WITH SELL-IN)
  // ===========================================================================
  Widget _buildFourCardResponsiveLayout(
    double maxWidth,
    Widget card1,
    Widget card2,
    Widget card3,
    Widget card4,
  ) {
    // Same equal-height grid and 16dp gutters as the dashboard KPI row.
    final columns = M3KpiGridColumns.forWidth(maxWidth);
    return M3EqualHeightGrid(
      key: const ValueKey('kpi_cards_row'),
      columns: columns,
      spacing: TashilSpacing.lg,
      runSpacing: TashilSpacing.lg,
      children: [card1, card2, card3, card4],
    );
  }

  Widget _buildSummaryCard(
    BuildContext context, {
    required String titleAr,
    required String titleEn,
    required String value,
    required String subtitle,
    required IconData icon,
    required Color color,
    bool textValue = false,
    bool singleLineValue = false,
    bool isLoading = false,
    Key? subtitleKey,
    Key? loadingKey,
    Widget? footer,
  }) {
    // Arabic-only title; [titleEn] is kept as the stable key id.
    return _SellOutKpiCard(
      key: ValueKey('kpi_card_$titleEn'),
      valueKey: ValueKey('kpi_value_$titleEn'),
      subtitleKey: subtitleKey,
      loadingKey: loadingKey,
      title: titleAr,
      value: value,
      subtitle: subtitle,
      icon: icon,
      color: color,
      textValue: textValue,
      singleLineValue: singleLineValue,
      isLoading: isLoading,
      footer: footer,
    );
  }
}

/// KPI card of the Sell-Out tabs: tinted icon + title, value, detail line.
class _SellOutKpiCard extends StatelessWidget {
  const _SellOutKpiCard({
    super.key,
    required this.title,
    required this.value,
    required this.subtitle,
    required this.icon,
    required this.color,
    this.textValue = false,
    this.singleLineValue = false,
    this.isLoading = false,
    this.valueKey,
    this.subtitleKey,
    this.loadingKey,
    this.footer,
  });

  final String title;
  final String value;
  final String subtitle;
  final IconData icon;
  final Color color;
  final bool textValue;
  final bool singleLineValue;
  final bool isLoading;
  final Key? valueKey;
  final Key? subtitleKey;
  final Key? loadingKey;

  /// Optional row under the detail line (e.g. a status tag).
  final Widget? footer;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final valueStyle = TashilType.emphasized(
      theme.textTheme,
      textValue ? TashilTextRole.titleLarge : TashilTextRole.headlineSmall,
    );
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: TashilKpiCard.minHeight),
      child: TashilCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, color: color, size: 20.0),
                TashilGap.hSm,
                Expanded(
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleSmall,
                  ),
                ),
              ],
            ),
            TashilGap.sm,
            if (isLoading) ...[
              TashilSkeleton(key: loadingKey, width: 120.0, height: 28.0),
              TashilGap.xs,
              const TashilSkeleton(width: 180.0, height: 12.0),
            ] else ...[
              Tooltip(
                message: value,
                child: Text(
                  value,
                  key: valueKey,
                  maxLines: singleLineValue ? 1 : 2,
                  softWrap: singleLineValue ? false : null,
                  overflow: TextOverflow.ellipsis,
                  style: valueStyle,
                ),
              ),
              TashilGap.xs,
              Text(
                subtitle,
                key: subtitleKey,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall
                    ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
              ),
              if (footer != null) ...[
                TashilGap.sm,
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: AlignmentDirectional.centerStart,
                    child: footer!,
                  ),
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }
}
