import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart' hide TextDirection;

import '../../../../core/network/api_client.dart';
import '../../data/product_master_repository.dart';
import '../../data/chain_discount_repository.dart';
import '../widgets/chain_discount_profiles_card.dart';
import '../widgets/pm_catalog_table.dart';
import '../../../../core/storage/session_storage.dart';
import '../../../../core/utils/excel_export_service.dart';
import '../../../../core/utils/web_file_helper.dart';
import '../../../../core/data/data_refresh_mixin.dart';
import '../../../../core/utils/arabic_plural.dart';
import '../../../../core/utils/bidi_text.dart';
import '../../../../core/utils/app_date_format.dart';
import '../../../../core/utils/currency_formatter.dart';
import '../../../../core/widgets/m3_feedback.dart';
import 'package:tashil_web/core/design/components/tashil_button_group.dart';
import 'package:tashil_web/core/design/components/tashil_card.dart';
import 'package:tashil_web/core/design/components/tashil_dialogs.dart';
import 'package:tashil_web/core/design/components/tashil_filter_chip_group.dart';
import 'package:tashil_web/core/design/components/tashil_kpi_card.dart';
import 'package:tashil_web/core/design/components/tashil_search_field.dart';
import 'package:tashil_web/core/design/components/tashil_states.dart';
import 'package:tashil_web/core/design/components/tashil_text_field.dart';
import 'package:tashil_web/core/design/layout.dart';
import 'package:tashil_web/core/design/semantic_colors.dart';
import 'package:tashil_web/core/design/tokens.dart';

/// Adeco Canonical Product Master & Official Price List Screen (`كارتة الأصناف والأسعار`).
/// Provides:
/// 1. Full 389-SKU Catalog searchable by Item Code (`كود الصنف` e.g. FGCL-0550-0001 / FGSL),
///    Barcode (`الباركود`), Arabic SKU Name, Brand, Prefix, Packaging, and Item Type (`عادي` / `عرض`).
/// 2. Interactive Product ID Card Modal (`بطاقة تعريف الصنف`) with inline editing & persistence.
/// 3. Per-chain terms table (VAT, invoice discount, extra discount) that drives Sell-In.
/// 4. Product Master Excel Workbook Upload & Archive History (`الشيتات المرفوعة وتحديث الكارتة`).
class ProductMasterScreen extends StatefulWidget {
  final ApiClient apiClient;
  final String? initialSearchQuery;

  const ProductMasterScreen({
    super.key,
    required this.apiClient,
    this.initialSearchQuery,
    this.repository,
    this.chainRepository,
    this.persistTabInUrl = true,
  });

  /// Keep the selected tab in the `?tab=` URL query (off when embedded in a dialog).
  final bool persistTabInUrl;

  /// Optional injected chain-terms repository (tests).
  final ChainDiscountRepository? chainRepository;

  /// Optional injected repository (tests); defaults to one wrapping [apiClient].
  final ProductMasterRepository? repository;

  /// Opens the Canonical Product ID Card Modal (`بطاقة تعريف الصنف`) from any screen.
  static Future<ProductMasterItemModel?> showProductIdCardModal(
    BuildContext context, {
    required ApiClient apiClient,
    required ProductMasterItemModel item,
    ValueChanged<ProductMasterSummaryModel>? onUpdated,
    String? fileItemName,
  }) {
    ProductMasterItemModel? saved;
    return showTashilDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => _ProductIdCardDialog(
        apiClient: apiClient,
        item: item,
        onUpdated: onUpdated,
        fileItemName: fileItemName,
        onSaved: (updated) => saved = updated,
      ),
    ).then((_) => saved);
  }

  @override
  State<ProductMasterScreen> createState() => _ProductMasterScreenState();
}

class _ProductMasterScreenState extends State<ProductMasterScreen>
    with SingleTickerProviderStateMixin, DataRefreshMixin<ProductMasterScreen> {
  @override
  void onBackendDataChanged() {
    _loadData();
  }

  late final TabController _tabController;
  final TextEditingController _searchController = TextEditingController();
  final NumberFormat _currFmt = NumberFormat('#,##0.00', 'en_US');
  final NumberFormat _intFmt = NumberFormat('#,###', 'en_US');

  bool _isLoading = true;
  late final ProductMasterRepository _repo =
      widget.repository ?? ProductMasterRepository(widget.apiClient);
  bool _isUploading = false;
  bool _loadFailed = false;

  ProductMasterSummaryModel? _summary;
  List<ArchivedExcelFileModel> _archivedMasterFiles = const [];

  String _selectedPrefix = 'all';
  String _selectedBrand = 'all';
  String _selectedItemType = 'all';
  String _selectedPackaging = 'all';
  String _selectedPullStatus = 'all';
  String _selectedPriceChange = 'all';
  int _currentPage = 0;
  static const int _pageSize = 50;

  // Per-chain terms (VAT, invoice discount, extra discount) stored by the backend; they drive Sell-In.
  late final ChainDiscountRepository _chainDiscRepo =
      widget.chainRepository ?? ChainDiscountRepository(widget.apiClient);
  List<ChainDiscountProfileModel> _chainProfiles = const [];
  bool _chainProfilesLoading = false;
  bool _chainProfilesSaving = false;
  String? _chainProfilesError;
  bool _chainProfilesErrorOnLoad = true;
  bool _chainProfilesForbidden = false;

  /// Set when a save could not be confirmed; the banner's retry re-sends exactly this list.
  List<ChainDiscountProfileModel>? _chainProfilesUnverified;

  /// User choices from the columns menu (true = show); others follow the width.
  final Map<PmCatalogColumn, bool> _columnOverrides = {};

  /// `?tab=` values, in tab order.
  static const List<String> tabSlugs = ['catalog', 'sheets', 'calculator'];
  static const String tabQueryParam = 'tab';

  @override
  void initState() {
    super.initState();
    final urlTab = widget.persistTabInUrl
        ? tabSlugs.indexOf(SessionStorage.browserQueryParam(tabQueryParam) ?? '')
        : -1;
    _tabController = TabController(
        length: 3, vsync: this, initialIndex: urlTab < 0 ? 0 : urlTab);
    _tabController.addListener(() {
      if (!mounted || _tabController.indexIsChanging) return;
      setState(() {});
      _writeTabToUrl();
    });
    if (urlTab > 0) {
      // AppShell re-asserts the page path after the first frame (dropping the query).
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _writeTabToUrl();
      });
    }
    if (widget.initialSearchQuery != null &&
        widget.initialSearchQuery!.trim().isNotEmpty) {
      _searchController.text = widget.initialSearchQuery!.trim();
    }
    _loadData();
    _loadChainProfiles();
  }

  void _writeTabToUrl() {
    if (!widget.persistTabInUrl) return;
    final i = _tabController.index;
    SessionStorage.replaceBrowserQueryParam(
        tabQueryParam, i == 0 ? null : tabSlugs[i]);
  }

  Future<void> _loadChainProfiles() async {
    setState(() {
      _chainProfilesLoading = true;
      _chainProfilesError = null;
    });
    try {
      final list = await _chainDiscRepo.load();
      if (!mounted) return;
      setState(() {
        _chainProfiles = list;
        _chainProfilesForbidden = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _chainProfilesError = friendlyChainDiscountError(e);
        _chainProfilesErrorOnLoad = true;
        _chainProfilesForbidden = e is ChainDiscountForbiddenException;
      });
    } finally {
      if (mounted) setState(() => _chainProfilesLoading = false);
    }
  }

  Future<void> _saveChainProfiles(List<ChainDiscountProfileModel> next) async {
    if (_chainProfilesSaving) return;
    setState(() {
      _chainProfilesSaving = true;
      _chainProfilesError = null;
      _chainProfilesUnverified = null;
    });
    try {
      final saved = await _chainDiscRepo.save(next);
      if (!mounted) return;
      setState(() => _chainProfiles = saved);
      // PUT returns after Firestore; Sell-In re-enrichment continues in the
      // background. Never show a red timeout when the list is actually stored.
      M3Feedback.showSuccess(context, kChainDiscountSavedUpdatingMessage);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _chainProfilesError = friendlyChainDiscountError(e);
        _chainProfilesErrorOnLoad = false;
        _chainProfilesUnverified =
            e is ChainDiscountSaveUnverifiedException ? next : null;
      });
    } finally {
      if (mounted) setState(() => _chainProfilesSaving = false);
    }
  }

  @override
  void dispose() {
    _tabController.dispose();
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadData() async {
    setState(() {
      _isLoading = true;
      _loadFailed = false;
    });

    try {
      final loaded = await _repo.loadSummary();
      final loadError = loaded.errorOrNull;
      if (loadError != null) throw loadError.cause ?? loadError;
      final summary = loaded.valueOrNull!;
      final archiveFiles = (await _repo.loadArchive()).valueOrNull ??
          const <ArchivedExcelFileModel>[];
      final pmArchives = archiveFiles
          .where((f) =>
              f.fileType == 'product_master' ||
              f.retailChain == 'product-master' ||
              f.fileName.toLowerCase().contains('product_master') ||
              f.fileName.contains('اسعار') ||
              f.fileName.contains('أصناف'))
          .toList();

      if (!mounted) return;
      setState(() {
        _summary = summary;
        _archivedMasterFiles = pmArchives;
        _isLoading = false;
      });
    } catch (e) {
      debugPrint('ProductMaster load failed: $e');
      if (!mounted) return;
      setState(() {
        _loadFailed = true;
        _isLoading = false;
      });
    }
  }

  List<ProductMasterItemModel> get _filteredItems {
    final all = _summary?.items ?? const [];
    final q = _searchController.text.trim();
    return all.where((item) {
      if (_selectedPrefix != 'all') {
        if (_selectedPrefix.toUpperCase() == 'PR') {
          if (!item.itemCodePrefix.toUpperCase().startsWith('PR')) {
            return false;
          }
        } else if (item.itemCodePrefix.toUpperCase() !=
            _selectedPrefix.toUpperCase()) {
          return false;
        }
      }
      if (_selectedBrand != 'all' && item.brand != _selectedBrand) {
        return false;
      }
      if (_selectedItemType != 'all' && item.itemType != _selectedItemType) {
        return false;
      }
      if (_selectedPackaging != 'all' &&
          item.packagingType != _selectedPackaging) {
        return false;
      }
      if (_selectedPullStatus == 'active' && !item.isActiveInChains) {
        return false;
      }
      if (_selectedPullStatus == 'unpulled' && item.isActiveInChains) {
        return false;
      }
      if (_selectedPriceChange != 'all') {
        final dir = item.priceChangeDirection.toLowerCase();
        switch (_selectedPriceChange) {
          case 'changed':
            if (dir != 'up' && dir != 'down' && dir != 'new') return false;
            break;
          case 'up':
            if (dir != 'up') return false;
            break;
          case 'down':
            if (dir != 'down') return false;
            break;
          case 'new':
            if (dir != 'new') return false;
            break;
          case 'same':
            if (dir == 'up' || dir == 'down' || dir == 'new') return false;
            break;
        }
      }
      if (q.isNotEmpty) {
        return ApiClient.matchesProductSearch(
          q,
          itemCode: item.itemCode,
          barcode: item.barcode,
          skuName: item.officialName,
          brand: item.brand,
          category: item.category,
          packagingType: item.packagingType,
        );
      }
      return true;
    }).toList();
  }

  Future<void> _handleUploadMasterWorkbook() async {
    final picked = await WebFileHelper.pickFile(accept: '.xlsx,.xls,.csv');
    if (picked == null || !mounted) return;

    setState(() => _isUploading = true);
    try {
      final res = await widget.apiClient.uploadProductMasterFile(
        filename: picked.name,
        fileBytes: picked.bytes,
      );
      if (!mounted) return;
      setState(() {
        _summary = res.summary;
        _isUploading = false;
        _currentPage = 0;
      });
      _repo.invalidateAll();
      await _loadData();
      if (!mounted) return;
      final latestSummary = _summary ?? res.summary;
      await _showUploadDiffSummaryDialog(
        latestSummary,
        uploadedFilename: picked.name,
      );
    } catch (e) {
      debugPrint('ProductMaster upload failed: $e');
      if (!mounted) return;
      setState(() => _isUploading = false);
      M3Feedback.showError(
          context, 'تعذر رفع شيت كارتة الأصناف. جرّب تاني بعد شوية.');
    }
  }

  Future<void> _handleDeleteProductMasterSheet(
      ArchivedExcelFileModel file) async {
    final confirmed = await showTashilConfirmDialog(
      context,
      title: 'حذف شيت الأسعار وإلغاء تأثيراته',
      message:
          'متأكد إنك عايز تحذف الملف ${quotedLtr(file.fileName)}؟\nهيتشال كل تحديثات الأسعار والأصناف اللي جت من الشيت ده، وهترجع النسخة اللي قبله تلقائيًا.',
      confirmLabel: 'احذف وأرجّع الأسعار',
      danger: true,
    );
    if (confirmed != true || !mounted) return;

    final hasOtherSameName = _archivedMasterFiles.any(
      (f) =>
          f.id != file.id &&
          f.fileName.toLowerCase() == file.fileName.toLowerCase(),
    );
    try {
      await widget.apiClient.deleteArchivedFile(
        file.id,
        fileName: hasOtherSameName ? null : file.fileName,
        isProductMaster: true,
      );
    } catch (e) {
      if (!mounted) return;
      final msg =
          e is ArchiveDeleteException ? e.message : 'تعذّر حذف الملف.';
      M3Feedback.showError(context, msg);
      await _loadData();
      return;
    }
    if (!mounted) return;
    setState(() {
      _archivedMasterFiles =
          _archivedMasterFiles.where((f) => f.id != file.id).toList();
    });
    _repo.invalidateAll();
    await _loadData();
    if (!mounted) return;
    M3Feedback.showSuccess(
      context,
      'اتحذف الشيت "${file.fileName}" وانلغت تأثيراته ورجعت الأسعار اللي قبله.',
    );
  }

  Future<void> _showUploadDiffSummaryDialog(
    ProductMasterSummaryModel summary, {
    String? uploadedFilename,
  }) async {
    final diff = summary.diffSummary;
    final upCount = diff?.priceIncreasedCount ?? summary.priceIncreasedCount;
    final downCount = diff?.priceDecreasedCount ?? summary.priceDecreasedCount;
    final newCount = diff?.newSkusCount ?? summary.newSkusCount;
    final sameCount = diff?.priceUnchangedCount ?? summary.priceUnchangedCount;
    final fileName =
        uploadedFilename ?? diff?.newFileName ?? summary.sourceFilename;

    await showTashilDialog<void>(
      context: context,
      builder: (ctx) {
        final theme = Theme.of(ctx);
        final cs = theme.colorScheme;
        final tones = TashilSemanticColors.of(ctx);
        Color tone(TashilTone t) => tones.rolesFor(t, cs).color;
        return TashilDialog(
          key: const ValueKey('product_master_diff_summary_dialog'),
          title: 'ملخص مقارنة الشيت الجديد',
          content: SizedBox(
            width: double.maxFinite,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'قارنّا أسعار "$fileName" بالنسخة اللي قبلها تلقائيًا',
                  style: theme.textTheme.bodyMedium
                      ?.copyWith(color: cs.onSurfaceVariant),
                ),
                const SizedBox(height: TashilSpacing.lg),
                Wrap(
                  spacing: TashilSpacing.md,
                  runSpacing: TashilSpacing.md,
                  children: [
                    _buildDiffStatCard(
                      icon: Icons.trending_up_rounded,
                      label: 'أصناف زاد سعرها',
                      count: upCount,
                      color: tone(TashilTone.error),
                    ),
                    _buildDiffStatCard(
                      icon: Icons.trending_down_rounded,
                      label: 'أصناف انخفض سعرها',
                      count: downCount,
                      color: tone(TashilTone.success),
                    ),
                    _buildDiffStatCard(
                      icon: Icons.fiber_new_rounded,
                      label: 'أصناف جديدة مضافة',
                      count: newCount,
                      color: tone(TashilTone.info),
                    ),
                    _buildDiffStatCard(
                      icon: Icons.horizontal_rule_rounded,
                      label: 'أصناف سعرها ما اتغيرش',
                      count: sameCount,
                      color: cs.onSurfaceVariant,
                    ),
                  ],
                ),
                if (diff != null && diff.topChangedItems.isNotEmpty) ...[
                  const SizedBox(height: TashilSpacing.lg),
                  Text(
                    'أبرز التغيرات في الأسعار:',
                    style: theme.textTheme.labelLarge,
                  ),
                  const SizedBox(height: TashilSpacing.sm),
                  for (final item in diff.topChangedItems.take(8))
                    _buildDiffItemRow(ctx, item, tone),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('إغلاق'),
            ),
            if (upCount + downCount + newCount > 0)
              FilledButton.icon(
                key: const ValueKey('diff_dialog_filter_changed_btn'),
                onPressed: () {
                  Navigator.of(ctx).pop();
                  setState(() {
                    _selectedPriceChange = 'changed';
                    _currentPage = 0;
                    _tabController.animateTo(0);
                  });
                },
                icon: const Icon(Icons.filter_alt_rounded),
                label: const Text('اعرض الأصناف اللي اتغيرت بس'),
              ),
          ],
        );
      },
    );
  }

  Widget _buildDiffItemRow(
    BuildContext ctx,
    ProductMasterDiffItemModel item,
    Color Function(TashilTone) tone,
  ) {
    final theme = Theme.of(ctx);
    final cs = theme.colorScheme;
    final isUp = item.direction == 'up';
    final isDown = item.direction == 'down';
    final badgeColor = tone(isUp
        ? TashilTone.error
        : isDown
            ? TashilTone.success
            : TashilTone.info);
    final detail = item.direction == 'new'
        ? 'صنف جديد (${_currFmt.format(item.newUnitPriceIncl)} ج.م)'
        : '${_currFmt.format(item.oldUnitPriceIncl)} ← ${_currFmt.format(item.newUnitPriceIncl)} ج.م (${CurrencyFormatter.formatSignedPct(item.diffPct)})';
    return Padding(
      padding: const EdgeInsets.only(bottom: TashilSpacing.sm),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: cs.surfaceContainerLow,
          borderRadius: TashilRadius.smallBorder,
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: TashilSpacing.md,
            vertical: TashilSpacing.sm,
          ),
          child: Row(
            children: [
              Icon(
                isUp
                    ? Icons.arrow_upward_rounded
                    : isDown
                        ? Icons.arrow_downward_rounded
                        : Icons.fiber_new_rounded,
                size: 16,
                color: badgeColor,
              ),
              const SizedBox(width: TashilSpacing.sm),
              Expanded(
                child: Text(
                  '[${item.itemCode}] ${item.officialName}',
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall,
                ),
              ),
              const SizedBox(width: TashilSpacing.sm),
              Text(
                detail,
                style:
                    theme.textTheme.labelMedium?.copyWith(color: badgeColor),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildDiffStatCard({
    required IconData icon,
    required String label,
    required int count,
    required Color color,
  }) {
    return SizedBox(
      width: 232,
      child: TashilKpiCard(
        title: label,
        value: _intFmt.format(count),
        icon: icon,
        iconColor: color,
      ),
    );
  }

  void _exportFilteredCatalogToCsv() {
    final items = _filteredItems;
    final csv = ExcelExportService.generateCsv(
      headers: const [
        'م',
        'كود الصنف',
        'الاسم الرسمي للصنف',
        'الباركود',
        'العلامة التجارية',
        'الفئة',
        'التعبئة',
        'الشدة بالكرتونة',
        'سعر الوحدة قبل الضريبة',
        'ضريبة القيمة المضافة %',
        'سعر الوحدة بعد الضريبة',
        'سعر الكرتونة بعد الضريبة',
        'خصم الفاتورة %',
        'صافي تكلفة الوحدة',
        'صافي تكلفة الكرتونة',
        'نوع الصنف',
      ],
      rows: items
          .map((e) => [
                e.serialNo.toString(),
                e.itemCode,
                e.officialName,
                e.barcode,
                e.brand,
                e.category,
                e.packagingType,
                e.unitsPerCarton.toString(),
                e.unitPriceExclVat.toStringAsFixed(2),
                '${(e.vatRate * 100).toStringAsFixed(0)}%',
                e.unitPriceInclVat.toStringAsFixed(2),
                e.cartonPriceInclVat.toStringAsFixed(2),
                '${e.invoiceDiscountPct.toStringAsFixed(1)}%',
                e.netUnitInvoiceCost.toStringAsFixed(2),
                e.netCartonInvoiceCost.toStringAsFixed(2),
                e.itemType,
              ])
          .toList(),
    );
    ExcelExportService.downloadCsv(
      'Adeco_Product_Master_${DateTime.now().millisecondsSinceEpoch}.csv',
      csv,
    );
  }


  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    if (_isLoading) {
      return const TashilLoadingState();
    }

    if (_loadFailed && _summary == null) {
      return Scaffold(
        backgroundColor: cs.surface,
        body: Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(24.0, 20.0, 24.0, 12.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _header(theme),
              const SizedBox(height: TashilSpacing.lg),
              Expanded(
                child: TashilErrorState(
                  key: const ValueKey('product_master_error_state'),
                  title: 'تعذّر تحميل كارتة الأصناف والأسعار',
                  message:
                      'اتأكد إن النت شغال وجرّب تاني بعد شوية، أو ارفع شيت أسعار محدّث.',
                  onRetry: _loadData,
                ),
              ),
            ],
          ),
        ),
      );
    }

    final summary = _summary!;
    final filtered = _filteredItems;

    return Scaffold(
      backgroundColor: cs.surface,
      body: NestedScrollView(
        headerSliverBuilder: (context, innerBoxIsScrolled) => [
          SliverToBoxAdapter(
            child: Padding(
              padding:
                  const EdgeInsetsDirectional.fromSTEB(24.0, 20.0, 24.0, 0.0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _header(theme),
                  const SizedBox(height: TashilSpacing.lg),
                  _buildTabBar(theme, cs, filtered.length),
                ],
              ),
            ),
          ),
        ],
        body: TabBarView(
          controller: _tabController,
          children: [
            _buildCatalogTab(theme, cs, summary, filtered),
            _buildUploadAndArchiveTab(theme, cs, summary),
            _buildCalculatorTab(theme, cs, summary),
          ],
        ),
      ),
    );
  }

  /// M3 primary tabs, fixed (not scrollable), 48dp, directly under the title.
  /// Order (RTL, first = rightmost): SKU card, uploaded sheets, order calculator.
  Widget _buildTabBar(ThemeData theme, ColorScheme cs, int catalogCount) {
    return TabBar(
      key: const ValueKey('product_master_tabs'),
      controller: _tabController,
      isScrollable: false,
      labelColor: cs.primary,
      unselectedLabelColor: cs.onSurfaceVariant,
      labelStyle: theme.textTheme.titleSmall,
      unselectedLabelStyle: theme.textTheme.titleSmall,
      indicatorColor: cs.primary,
      dividerColor: cs.outlineVariant,
      dividerHeight: 1.0,
      tabs: [
        Tab(
          key: const ValueKey('pm_tab_catalog'),
          height: 48.0,
          text: 'كارتة الأصناف ($catalogCount)',
        ),
        Tab(
          key: const ValueKey('pm_tab_sheets'),
          height: 48.0,
          text: 'الشيتات المرفوعة (${_archivedMasterFiles.length})',
        ),
        const Tab(
          key: ValueKey('pm_tab_calculator'),
          height: 48.0,
          text: 'حاسبة الطلبيات',
        ),
      ],
    );
  }

  /// Title only: page actions live in each tab's toolbar.
  Widget _header(ThemeData theme) {
    return Column(
      key: const ValueKey('product_master_page_header'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('كارتة الأصناف والأسعار', style: theme.textTheme.headlineSmall),
        TashilGap.xs,
        Text(
          'الأسعار الرسمية للأصناف وشروط كل سلسلة اللي بيتحسب منها الـ Sell-In',
          style: theme.textTheme.bodyMedium
              ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
        ),
      ],
    );
  }

  Future<void> _openNewSkuCard(ProductMasterSummaryModel summary) async {
    final newItem = ProductMasterItemModel(
      serialNo: summary.totalSkus + 1,
      itemCode: 'FGCL-0550-0999',
      itemCodePrefix: 'FGCL',
      officialName: '',
      barcode: '6221133000000',
      category: 'الكلور والمطهرات (Chlorine & Disinfectants)',
      brand: 'كلوريل (Clorel)',
      packagingType: 'عبوة',
      unitsPerCarton: 12,
      unitPriceExclVat: 20.0,
      vatRate: 0.14,
      unitPriceInclVat: 22.80,
      cartonPriceExclVat: 240.0,
      cartonPriceInclVat: 273.60,
      invoiceDiscountPct: 10.0,
      extraDiscountPct: 0.0,
      netUnitInvoiceCost: 20.52,
      netCartonInvoiceCost: 246.24,
      itemType: 'عادي',
    );
    await ProductMasterScreen.showProductIdCardModal(
      context,
      apiClient: widget.apiClient,
      item: newItem,
      onUpdated: (updatedSummary) {
        _repo.prime(updatedSummary);
        if (mounted) {
          setState(() => _summary = updatedSummary);
        }
      },
    );
  }

  List<String> _buildEffectivePrefixChips(ProductMasterSummaryModel summary) {
    final raw = summary.availablePrefixes;
    final hasSubPr = raw.any(
        (p) => p.toUpperCase().startsWith('PR') && p.toUpperCase() != 'PR');
    final hasExactPr = raw.any((p) => p.toUpperCase() == 'PR');
    if (hasSubPr && !hasExactPr) {
      return [...raw, 'PR'];
    }
    return raw;
  }

  bool get _hasActiveFilters =>
      _selectedPrefix != 'all' ||
      _selectedBrand != 'all' ||
      _selectedItemType != 'all' ||
      _selectedPackaging != 'all' ||
      _selectedPullStatus != 'all' ||
      _selectedPriceChange != 'all' ||
      _searchController.text.isNotEmpty;

  void _resetFilters() {
    _searchController.clear();
    setState(() {
      _selectedPrefix = 'all';
      _selectedBrand = 'all';
      _selectedItemType = 'all';
      _selectedPackaging = 'all';
      _selectedPullStatus = 'all';
      _selectedPriceChange = 'all';
      _currentPage = 0;
    });
  }

  Future<void> _openItemCard(ProductMasterItemModel item) async {
    await ProductMasterScreen.showProductIdCardModal(
      context,
      apiClient: widget.apiClient,
      item: item,
      onUpdated: (updatedSummary) {
        _repo.prime(updatedSummary);
        if (mounted) setState(() => _summary = updatedSummary);
      },
    );
  }

  Widget _buildCatalogTab(
    ThemeData theme,
    ColorScheme cs,
    ProductMasterSummaryModel summary,
    List<ProductMasterItemModel> filtered,
  ) {
    final pageCount = (filtered.length / _pageSize).ceil();
    final safePage =
        pageCount == 0 ? 0 : _currentPage.clamp(0, pageCount - 1);
    final startIdx = safePage * _pageSize;
    final endIdx = math.min(startIdx + _pageSize, filtered.length);
    final pageItems = filtered.isEmpty
        ? const <ProductMasterItemModel>[]
        : filtered.sublist(startIdx, endIdx);

    return LayoutBuilder(builder: (context, constraints) {
      final tableWidth = constraints.maxWidth - 48.0;
      final visible =
          PmCatalogTableStyle.visibleColumns(tableWidth, _columnOverrides);
      const radius = TashilRadius.largeBorder;
      return CustomScrollView(
        key: const PageStorageKey('pm_catalog_scroll'),
        slivers: [
          SliverPadding(
            padding:
                const EdgeInsetsDirectional.fromSTEB(24.0, 16.0, 24.0, 32.0),
            sliver: SliverMainAxisGroup(
              slivers: [
                SliverToBoxAdapter(
                  child: _buildCatalogToolbar(
                      theme, cs, summary, filtered, tableWidth, visible),
                ),
                const SliverToBoxAdapter(child: SizedBox(height: TashilSpacing.lg)),
                DecoratedSliver(
                  key: const ValueKey('pm_catalog_tonal_surface'),
                  decoration: BoxDecoration(
                    color: cs.surfaceContainerLow,
                    borderRadius: radius,
                  ),
                  sliver: DecoratedSliver(
                    position: DecorationPosition.foreground,
                    decoration: BoxDecoration(
                      borderRadius: radius,
                      border: Border.all(color: cs.outlineVariant),
                    ),
                    sliver: SliverMainAxisGroup(
                      key: const ValueKey('pm_catalog_table'),
                      slivers: PmCatalogTable.slivers(
                        context: context,
                        tableWidth: tableWidth,
                        visible: visible,
                        pageItems: pageItems,
                        totalCount: filtered.length,
                        startIndex: startIdx,
                        page: safePage,
                        pageCount: pageCount,
                        defaultDiscountPct: summary.defaultDiscountPct,
                        onPageChanged: (p) => setState(() => _currentPage = p),
                        onOpenItem: _openItemCard,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      );
    });
  }

  static const String _searchHint = 'بحث بالكود أو الباركود أو الاسم';

  /// Search (start) and the page actions (end); filters sit under them.
  Widget _buildCatalogToolbar(
    ThemeData theme,
    ColorScheme cs,
    ProductMasterSummaryModel summary,
    List<ProductMasterItemModel> filtered,
    double tableWidth,
    List<PmCatalogColumn> visible,
  ) {
    final search = TashilSearchField(
      key: const ValueKey('product_master_search_input'),
      controller: _searchController,
      hintText: _searchHint,
      onDebouncedChanged: (_) => setState(() => _currentPage = 0),
    );
    final actions = TashilButtonGroup(
      items: [
        TashilButtonItem(
          key: const ValueKey('pm_columns_menu_btn'),
          label: 'الأعمدة',
          icon: Icons.view_column_rounded,
          kind: TashilButtonKind.outlined,
          onPressed: () => _openColumnsDialog(tableWidth),
        ),
        TashilButtonItem(
          key: const ValueKey('product_master_export_csv_btn'),
          label: 'تصدير',
          tooltip: 'تصدير بصيغة CSV',
          icon: Icons.download_rounded,
          kind: TashilButtonKind.outlined,
          onPressed: filtered.isEmpty ? null : _exportFilteredCatalogToCsv,
        ),
        if (summary.diffSummary != null)
          TashilButtonItem(
            key: const ValueKey('product_master_open_diff_summary_btn'),
            label: 'تقرير مقارنة الشيت',
            icon: Icons.summarize_rounded,
            kind: TashilButtonKind.outlined,
            onPressed: () => _showUploadDiffSummaryDialog(
              summary,
              uploadedFilename: summary.sourceFilename,
            ),
          ),
        TashilButtonItem(
          key: const ValueKey('product_master_reset_filters_btn'),
          label: 'مسح الفلاتر',
          icon: Icons.filter_alt_off_rounded,
          kind: TashilButtonKind.text,
          onPressed: _hasActiveFilters ? _resetFilters : null,
        ),
        TashilButtonItem(
          key: const ValueKey('product_master_add_sku_btn'),
          label: 'إضافة صنف',
          icon: Icons.add_rounded,
          kind: TashilButtonKind.filled,
          onPressed: () => _openNewSkuCard(summary),
        ),
      ],
    );
    return Column(
      key: const ValueKey('pm_catalog_toolbar'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LayoutBuilder(
          builder: (context, c) => c.maxWidth < TashilBreakpoint.expanded.minWidth
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [search, TashilGap.md, actions],
                )
              : Row(
                  children: [
                    SizedBox(width: 320.0, child: search),
                    TashilGap.hLg,
                    Expanded(
                      child: Align(
                        alignment: AlignmentDirectional.centerEnd,
                        child: actions,
                      ),
                    ),
                  ],
                ),
        ),
        TashilGap.lg,
        _buildFilters(theme, summary),
      ],
    );
  }

  Widget _filterRow(ThemeData theme, String label, Widget control) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(label, style: theme.textTheme.labelLarge),
          TashilGap.sm,
          control,
        ],
      );

  void _setFilter(VoidCallback change) => setState(() {
        change();
        _currentPage = 0;
      });

  Widget _buildFilters(ThemeData theme, ProductMasterSummaryModel summary) {
    final allItems = summary.items;
    final upCount = summary.priceIncreasedCount > 0
        ? summary.priceIncreasedCount
        : allItems.where((e) => e.priceChangeDirection == 'up').length;
    final downCount = summary.priceDecreasedCount > 0
        ? summary.priceDecreasedCount
        : allItems.where((e) => e.priceChangeDirection == 'down').length;
    final newCount = summary.newSkusCount > 0
        ? summary.newSkusCount
        : allItems.where((e) => e.priceChangeDirection == 'new').length;
    final changedCount = upCount + downCount + newCount;

    final priceSegments = <TashilSegment<String>>[
      TashilSegment(value: 'all', label: 'الكل (${summary.totalSkus})'),
      TashilSegment(value: 'changed', label: 'تغير السعر ($changedCount)'),
      TashilSegment(value: 'up', label: 'زاد ↑ ($upCount)'),
      TashilSegment(value: 'down', label: 'انخفض ↓ ($downCount)'),
      TashilSegment(value: 'new', label: 'جديد ($newCount)'),
    ];
    final typeSegments = <TashilSegment<String>>[
      const TashilSegment(value: 'all', label: 'الكل'),
      TashilSegment(
          value: 'عادي', label: 'عادي (${summary.regularSkusCount})'),
      TashilSegment(
          value: 'عرض', label: 'عرض ترويجي (${summary.promoSkusCount})'),
    ];
    final pullSegments = <TashilSegment<String>>[
      TashilSegment(value: 'all', label: 'الكل (${summary.totalSkus})'),
      TashilSegment(
          value: 'active',
          label: 'مسحوب ونشط بالسلاسل (${summary.activeInChainsCount})'),
      TashilSegment(
          value: 'unpulled',
          label: 'غير مسحوب - فرصة توزيع (${summary.unpulledSkusCount})'),
    ];
    final brandOptions = <TashilChipOption<String>>[
      TashilChipOption('all', 'كل العلامات (${summary.availableBrands.length})'),
      for (final b in summary.availableBrands) TashilChipOption(b, b),
    ];
    final prefixOptions = <TashilChipOption<String>>[
      const TashilChipOption('all', 'الكل'),
      for (final pfx in _buildEffectivePrefixChips(summary))
        TashilChipOption(pfx, '$pfx (${_prefixDescriptionAr(pfx)})'),
    ];
    final packagingOptions = <TashilChipOption<String>>[
      const TashilChipOption('all', 'كل أنواع التعبئة'),
      for (final p in summary.availablePackaging) TashilChipOption(p, p),
    ];

    return TashilCard(
      key: const ValueKey('pm_catalog_filter_chips'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: TashilSpacing.xl,
            runSpacing: TashilSpacing.lg,
            children: [
              _filterRow(
                theme,
                'تغير السعر',
                KeyedSubtree(
                  key: const ValueKey('pm_filter_price_change'),
                  child: TashilConnectedButtonGroup<String>(
                    shape: TashilConnectedShape.pill,
                    segments: priceSegments,
                    selected: _selectedPriceChange,
                    onChanged: (v) =>
                        _setFilter(() => _selectedPriceChange = v),
                  ),
                ),
              ),
              _filterRow(
                theme,
                'النوع',
                KeyedSubtree(
                  key: const ValueKey('pm_filter_item_type'),
                  child: TashilConnectedButtonGroup<String>(
                    shape: TashilConnectedShape.pill,
                    segments: typeSegments,
                    selected: _selectedItemType,
                    onChanged: (v) => _setFilter(() => _selectedItemType = v),
                  ),
                ),
              ),
              _filterRow(
                theme,
                'السحب',
                KeyedSubtree(
                  key: const ValueKey('pm_filter_pull_status'),
                  child: TashilConnectedButtonGroup<String>(
                    shape: TashilConnectedShape.pill,
                    segments: pullSegments,
                    selected: _selectedPullStatus,
                    onChanged: (v) =>
                        _setFilter(() => _selectedPullStatus = v),
                  ),
                ),
              ),
            ],
          ),
          TashilGap.lg,
          _filterRow(
            theme,
            'العلامة',
            KeyedSubtree(
              key: const ValueKey('pm_filter_brand'),
              child: TashilFilterChipGroup<String>(
                singleSelect: true,
                options: brandOptions,
                selected: {_selectedBrand},
                onChanged: (s) => _setFilter(() => _selectedBrand = s.first),
              ),
            ),
          ),
          TashilGap.lg,
          _filterRow(
            theme,
            'البادئة',
            KeyedSubtree(
              key: const ValueKey('pm_filter_prefix'),
              child: TashilFilterChipGroup<String>(
                singleSelect: true,
                options: prefixOptions,
                selected: {_selectedPrefix},
                onChanged: (s) => _setFilter(() => _selectedPrefix = s.first),
              ),
            ),
          ),
          TashilGap.lg,
          _filterRow(
            theme,
            'التعبئة',
            KeyedSubtree(
              key: const ValueKey('pm_filter_packaging'),
              child: TashilFilterChipGroup<String>(
                singleSelect: true,
                options: packagingOptions,
                selected: {_selectedPackaging},
                onChanged: (s) =>
                    _setFilter(() => _selectedPackaging = s.first),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Column visibility: columns that don't fit are hidden instead of cut off.
  Future<void> _openColumnsDialog(double tableWidth) {
    return showTashilDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          final visible =
              PmCatalogTableStyle.visibleColumns(tableWidth, _columnOverrides);
          return TashilDialog(
            title: 'الأعمدة',
            content: SizedBox(
              width: double.maxFinite,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'اختار الأعمدة اللي عايز تشوفها في الجدول.',
                    style: Theme.of(ctx).textTheme.bodyMedium?.copyWith(
                        color: Theme.of(ctx).colorScheme.onSurfaceVariant),
                  ),
                  TashilGap.lg,
                  TashilButtonGroup(
                    items: [
                      for (final c in PmCatalogTableStyle.columns
                          .where((c) => c.hideable))
                        TashilButtonItem(
                          key: ValueKey('pm_column_toggle_${c.id.name}'),
                          label: c.label,
                          icon: visible.contains(c.id)
                              ? Icons.check_rounded
                              : null,
                          selected: visible.contains(c.id),
                          onPressed: () {
                            final on = visible.contains(c.id);
                            setState(() => _columnOverrides[c.id] = !on);
                            setDialogState(() {});
                          },
                        ),
                    ],
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                key: const ValueKey('pm_column_reset'),
                onPressed: _columnOverrides.isEmpty
                    ? null
                    : () {
                        setState(_columnOverrides.clear);
                        setDialogState(() {});
                      },
                child: const Text('الأعمدة الافتراضية'),
              ),
              FilledButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('تم'),
              ),
            ],
          );
        },
      ),
    );
  }

  String _prefixDescriptionAr(String prefix) {
    final p = prefix.toUpperCase();
    switch (p) {
      case 'FGCL':
        return 'كلور ومبيضات';
      case 'FGDG':
        return 'سائل أطباق فيبا';
      case 'FGDW':
        return 'غسالات أطباق أوتوماتيك';
      case 'FGLC':
        return 'العناية بالملابس والمنسوجات';
      case 'FGGC':
        return 'منظف وملمع زجاج';
      case 'FGHC':
        return 'عناية منزلية ومطهرات';
      case 'FGPC':
        return 'عناية شخصية وصابون';
      default:
        if (p.startsWith('PR')) {
          return 'عروض ترويجية';
        }
        return 'أصناف ادكو';
    }
  }

  /// «حاسبة الطلبيات»: per-chain VAT / invoice / extra discount settings.
  /// They are the single source of truth for that chain's Sell-In everywhere.
  Widget _buildCalculatorTab(
    ThemeData theme,
    ColorScheme cs,
    ProductMasterSummaryModel summary,
  ) {
    return ListView(
      padding: const EdgeInsetsDirectional.fromSTEB(24.0, 16.0, 24.0, 32.0),
      children: [
        ChainDiscountProfilesCard(
          profiles: _chainProfiles,
          loading: _chainProfilesLoading,
          saving: _chainProfilesSaving,
          error: _chainProfilesError,
          errorTitle: _chainProfilesForbidden
              ? 'إعدادات السلاسل غير متاحة لهذا الدور'
              : _chainProfilesErrorOnLoad
              ? 'تعذّر تحميل إعدادات السلاسل'
              : (_chainProfilesUnverified != null
                  ? kChainDiscountSaveUnverifiedTitle
                  : 'تعذّر حفظ إعدادات السلاسل'),
          onRetry: _chainProfilesForbidden
              ? null
              : _chainProfilesErrorOnLoad
              ? _loadChainProfiles
              : (_chainProfilesUnverified == null
                  ? null
                  : () => _saveChainProfiles(_chainProfilesUnverified!)),
          canEdit: !_chainProfilesForbidden &&
              (widget.apiClient.currentUser?.canEditChainTerms ?? true),
          onSave: _saveChainProfiles,
          loadKnownChains: _chainDiscRepo.loadKnownChains,
        ),
      ],
    );
  }

  Widget _buildUploadAndArchiveTab(
    ThemeData theme,
    ColorScheme cs,
    ProductMasterSummaryModel summary,
  ) {
    return ListView(
      padding: const EdgeInsetsDirectional.fromSTEB(24.0, 16.0, 24.0, 32.0),
      children: [
        Row(
          key: const ValueKey('pm_sheets_toolbar'),
          children: [
            Expanded(
              child: Text(
                'أرشيف شيتات كارتة الأصناف والأسعار (${_archivedMasterFiles.length})',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleMedium,
              ),
            ),
            const SizedBox(width: TashilSpacing.sm),
            TashilButtonGroup(
              items: [
                TashilButtonItem(
                  key: const ValueKey('product_master_upload_btn'),
                  label:
                      _isUploading ? 'بنحدّث الكارتة...' : 'رفع شيت أسعار',
                  icon: Icons.upload_file_rounded,
                  kind: TashilButtonKind.filled,
                  isLoading: _isUploading,
                  onPressed: _handleUploadMasterWorkbook,
                ),
              ],
            ),
          ],
        ),
        const SizedBox(height: TashilSpacing.sm),
        Text(
          'ارفع شيت Excel (.xlsx / .csv): السيستم بيقرأ أكواد الأصناف والباركودات وعدد الكرتونة والأسعار ويحدّث كل الشاشات فورًا. حذف شيت بيلغي تحديثاته ويرجّع الأسعار اللي قبله.',
          style: theme.textTheme.bodySmall?.copyWith(
            color: cs.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: TashilSpacing.lg),
        if (_archivedMasterFiles.isEmpty)
          const TashilCard(
            key: ValueKey('pm_sheets_empty'),
            child: TashilEmptyState(
              icon: Icons.table_view_rounded,
              title: 'مفيش ملفات أصناف مرفوعة لسه',
              message: 'ارفع شيت أسعار عشان يظهر هنا ويتحدّث بيه الكارتة.',
            ),
          )
        else
          ..._archivedMasterFiles.map(
            (file) => TashilCard(
              padding: EdgeInsets.zero,
              child: ListTile(
                leading: CircleAvatar(
                  backgroundColor: cs.primaryContainer,
                  child: Icon(Icons.table_view_rounded, color: cs.primary),
                ),
                title: Text(
                  file.fileName,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleSmall,
                ),
                subtitle: Text(
                  '${countSku(file.rowsIngested)} • تاريخ الرفع: ${AppDateFormat.tryFormat(file.uploadedAt)}',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      '${(file.fileSizeBytes / 1024).toStringAsFixed(1)} ك.ب',
                      style: theme.textTheme.labelMedium,
                    ),
                    const SizedBox(width: TashilSpacing.sm),
                    IconButton(
                      key: ValueKey('archive_tab_delete_sheet_${file.id}'),
                      icon: Icon(
                        Icons.delete_outline_rounded,
                        color: cs.error,
                      ),
                      tooltip: 'حذف الشيت والتراجع عن تحديثاته',
                      onPressed: () => _handleDeleteProductMasterSheet(file),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _ProductIdCardDialog extends StatefulWidget {
  final ApiClient apiClient;
  final ProductMasterItemModel item;
  final ValueChanged<ProductMasterSummaryModel>? onUpdated;

  /// Called with the saved item right before the dialog closes.
  final ValueChanged<ProductMasterItemModel> onSaved;

  /// The name the Sell-In file used for this item, when it differs from the official name.
  final String? fileItemName;

  const _ProductIdCardDialog({
    required this.apiClient,
    required this.item,
    required this.onSaved,
    this.onUpdated,
    this.fileItemName,
  });

  @override
  State<_ProductIdCardDialog> createState() => _ProductIdCardDialogState();
}

class _ProductIdCardDialogState extends State<_ProductIdCardDialog> {
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  late final TextEditingController _itemCodeCtrl;
  late final TextEditingController _nameCtrl;
  late final TextEditingController _barcodeCtrl;
  late final TextEditingController _brandCtrl;
  late final TextEditingController _categoryCtrl;
  late final TextEditingController _packagingCtrl;
  late final TextEditingController _unitsPerCartonCtrl;
  late final TextEditingController _unitPriceInclVatCtrl;
  late final TextEditingController _discountPctCtrl;
  late String _itemType;

  @override
  void initState() {
    super.initState();
    final i = widget.item;
    _itemCodeCtrl = TextEditingController(text: i.itemCode);
    _nameCtrl = TextEditingController(text: i.officialName);
    _barcodeCtrl = TextEditingController(text: i.barcode);
    _brandCtrl = TextEditingController(text: i.brand);
    _categoryCtrl = TextEditingController(text: i.category);
    _packagingCtrl = TextEditingController(text: i.packagingType);
    _unitsPerCartonCtrl =
        TextEditingController(text: i.unitsPerCarton.toString());
    _unitPriceInclVatCtrl =
        TextEditingController(text: i.unitPriceInclVat.toStringAsFixed(2));
    _discountPctCtrl =
        TextEditingController(text: i.invoiceDiscountPct.toStringAsFixed(1));
    _itemType = i.itemType == 'عرض' ? 'عرض' : 'عادي';
  }

  @override
  void dispose() {
    _itemCodeCtrl.dispose();
    _nameCtrl.dispose();
    _barcodeCtrl.dispose();
    _brandCtrl.dispose();
    _categoryCtrl.dispose();
    _packagingCtrl.dispose();
    _unitsPerCartonCtrl.dispose();
    _unitPriceInclVatCtrl.dispose();
    _discountPctCtrl.dispose();
    super.dispose();
  }

  String? _required(String? v) =>
      (v == null || v.trim().isEmpty) ? 'مطلوب' : null;

  Future<bool> _saveChanges() async {
    final code = _itemCodeCtrl.text.trim().toUpperCase();
    final name = _nameCtrl.text.trim();
    final barcode = _barcodeCtrl.text.trim();
    if (code.isEmpty || name.isEmpty) return false;

    final units = int.tryParse(_unitsPerCartonCtrl.text.trim()) ?? 12;
    final unitIncl = double.tryParse(_unitPriceInclVatCtrl.text.trim()) ?? 0.0;
    final discPct = double.tryParse(_discountPctCtrl.text.trim()) ?? 10.0;
    final vatRate = widget.item.vatRate > 0 ? widget.item.vatRate : 0.14;
    final unitExcl = unitIncl / (1.0 + vatRate);
    final cartonIncl = unitIncl * units;
    final cartonExcl = unitExcl * units;
    final netUnit = unitIncl * (1.0 - (discPct / 100.0));
    final netCarton = cartonIncl * (1.0 - (discPct / 100.0));

    final updatedItem = widget.item.copyWith(
      itemCode: code,
      itemCodePrefix: code.contains('-') ? code.split('-').first : code,
      officialName: name,
      barcode: barcode,
      brand: _brandCtrl.text.trim(),
      category: _categoryCtrl.text.trim(),
      packagingType: _packagingCtrl.text.trim(),
      unitsPerCarton: units,
      unitPriceExclVat: double.parse(unitExcl.toStringAsFixed(2)),
      unitPriceInclVat: double.parse(unitIncl.toStringAsFixed(2)),
      cartonPriceExclVat: double.parse(cartonExcl.toStringAsFixed(2)),
      cartonPriceInclVat: double.parse(cartonIncl.toStringAsFixed(2)),
      invoiceDiscountPct: discPct,
      netUnitInvoiceCost: double.parse(netUnit.toStringAsFixed(2)),
      netCartonInvoiceCost: double.parse(netCarton.toStringAsFixed(2)),
      itemType: _itemType,
    );

    try {
      final summary =
          await widget.apiClient.updateProductMasterItem(updatedItem);
      widget.onUpdated?.call(summary);
      widget.onSaved(updatedItem);
      return true;
    } catch (e) {
      debugPrint('ProductMaster item save failed: $e');
      if (mounted) {
        M3Feedback.showError(
            context, 'تعذر حفظ تعديلات الصنف. جرّب تاني بعد شوية.');
      }
      return false;
    }
  }

  Widget _statusSummary(ThemeData theme, ProductMasterItemModel i) {
    final cs = theme.colorScheme;
    final tones = TashilSemanticColors.of(context);
    Color tone(TashilTone t) => tones.rolesFor(t, cs).color;
    return TashilCard.filled(
      padding: TashilInsets.allMd,
      child: Wrap(
        spacing: TashilSpacing.md,
        runSpacing: TashilSpacing.sm,
        children: [
          Text(
            'القسم: ${i.departmentAr.isNotEmpty ? i.departmentAr : i.itemCodePrefix}',
            style: theme.textTheme.labelMedium?.copyWith(color: cs.primary),
          ),
          Text(
            '• صافي تكلفة الوحدة: ${i.netUnitInvoiceCost.toStringAsFixed(2)} ج.م',
            style: theme.textTheme.labelMedium
                ?.copyWith(color: tone(TashilTone.success)),
          ),
          Text(
            '• صافي تكلفة الكرتونة: ${i.netCartonInvoiceCost.toStringAsFixed(2)} ج.م',
            style: theme.textTheme.labelMedium,
          ),
          Text(
            i.isActiveInChains
                ? '• حالة السحب: نشط بالسلاسل (${i.totalPosUnitsSold} وحدة / ${i.totalPosCartonsSold.toStringAsFixed(1)} كرتونة)'
                : '• حالة السحب: غير مسحوب بالسلاسل (فرصة توزيع)',
            style: theme.textTheme.labelMedium?.copyWith(
              color: i.isActiveInChains
                  ? tone(TashilTone.info)
                  : tone(TashilTone.warning),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final i = widget.item;
    final fileName = widget.fileItemName?.trim() ?? '';

    return TashilFormDialog(
      title: 'بطاقة تعريف الصنف الرسمية',
      submitLabel: 'حفظ وتحديث الكارتة',
      cancelLabel: 'إغلاق',
      formKey: _formKey,
      onSubmit: _saveChanges,
      form: SizedBox(
        width: double.maxFinite,
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'كود الصنف: ${ltrIsolate(i.itemCode)} • الباركود: ${ltrIsolate(i.barcode)}',
                style: theme.textTheme.bodySmall
                    ?.copyWith(color: cs.onSurfaceVariant),
              ),
              TashilGap.md,
              _statusSummary(theme, i),
              TashilGap.lg,
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: TashilTextField(
                      controller: _itemCodeCtrl,
                      label: 'كود الصنف',
                      validator: _required,
                    ),
                  ),
                  TashilGap.hMd,
                  Expanded(
                    child: TashilTextField(
                      controller: _barcodeCtrl,
                      label: 'الباركود',
                    ),
                  ),
                ],
              ),
              TashilGap.lg,
              TashilTextField(
                controller: _nameCtrl,
                label: 'الاسم الرسمي للصنف',
                validator: _required,
              ),
              if (fileName.isNotEmpty) ...[
                TashilGap.sm,
                Text(
                  'الاسم في ملف الـ Sell-In: $fileName',
                  key: const ValueKey('product_id_card_file_name'),
                  style: theme.textTheme.labelSmall
                      ?.copyWith(color: cs.onSurfaceVariant),
                ),
              ],
              TashilGap.lg,
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: TashilTextField(
                      controller: _brandCtrl,
                      label: 'العلامة التجارية',
                    ),
                  ),
                  TashilGap.hMd,
                  Expanded(
                    child: TashilTextField(
                      controller: _packagingCtrl,
                      label: 'نوع التعبئة',
                    ),
                  ),
                ],
              ),
              TashilGap.lg,
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: TashilTextField(
                      controller: _unitsPerCartonCtrl,
                      label: 'الوحدات / كرتونة',
                      keyboardType: TextInputType.number,
                      normalizeDigits: true,
                    ),
                  ),
                  TashilGap.hMd,
                  Expanded(
                    child: TashilTextField(
                      controller: _unitPriceInclVatCtrl,
                      label: 'سعر الوحدة شامل الضريبة',
                      keyboardType: TextInputType.number,
                      normalizeDigits: true,
                    ),
                  ),
                  TashilGap.hMd,
                  Expanded(
                    child: TashilTextField(
                      controller: _discountPctCtrl,
                      label: 'خصم الفاتورة %',
                      keyboardType: TextInputType.number,
                      normalizeDigits: true,
                    ),
                  ),
                ],
              ),
              TashilGap.lg,
              Text('نوع الصنف', style: theme.textTheme.labelLarge),
              TashilGap.sm,
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TashilConnectedButtonGroup<String>(
                  shape: TashilConnectedShape.pill,
                  segments: const [
                    TashilSegment(value: 'عادي', label: 'عادي'),
                    TashilSegment(value: 'عرض', label: 'عرض ترويجي'),
                  ],
                  selected: _itemType,
                  onChanged: (v) => setState(() => _itemType = v),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
