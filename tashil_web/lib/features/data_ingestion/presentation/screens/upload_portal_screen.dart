import 'dart:async';

import 'package:flutter/material.dart';
import '../../../../core/layout/m3_content_boundary.dart';
import '../../../../core/network/api_client.dart';
import '../../../../core/theme/m3_motion.dart';
import '../../../../core/utils/currency_formatter.dart';
import '../../../../core/utils/bidi_text.dart';
import '../../../../core/utils/arabic_plural.dart';
import '../../../../core/widgets/m3_equal_height_grid.dart';
import '../../../../core/widgets/m3_feedback.dart';
import '../widgets/ai_analysis_progress_card.dart';
import '../widgets/anomaly_resolution_table.dart';
import '../widgets/dropzone_file_picker.dart';
import '../widgets/preupload_fix_list.dart';
import '../widgets/register_chain_dialog.dart';
import '../widgets/sell_in_upload_target.dart';
import '../widgets/upload_checks.dart';
import '../../../../core/data/available_years.dart';
import '../../../../core/data/data_refresh_mixin.dart';
import 'package:tashil_web/core/design/tokens.dart';
import 'package:tashil_web/core/design/components/tashil_dialogs.dart';
import 'package:tashil_web/core/design/components/tashil_banner.dart';
import 'package:tashil_web/core/design/components/tashil_filter_chip_group.dart';
import 'package:tashil_web/core/design/components/tashil_button_group.dart';
import 'package:tashil_web/core/design/components/tashil_card.dart';
import 'package:tashil_web/core/design/components/tashil_data_table.dart';
import 'package:tashil_web/core/design/components/tashil_kpi_card.dart';
import 'package:tashil_web/core/design/components/tashil_search_field.dart';
import 'package:tashil_web/core/design/components/tashil_states.dart';
import 'package:tashil_web/core/testing/test_semantics.dart';
import 'package:tashil_web/core/design/components/tashil_status_tag.dart';
import 'package:tashil_web/core/design/components/tashil_text_field.dart';
import 'package:tashil_web/core/design/layout.dart';

/// UploadPortalScreen serves as the entry point for uploading retail files
/// and managing the retail-chain-organized Excel/CSV archive.
class UploadPortalScreen extends StatefulWidget {
  final ApiClient apiClient;

  const UploadPortalScreen({
    super.key,
    required this.apiClient,
  });

  /// True when the archive entry has no measured sell-out metrics yet.
  static bool archiveMetricsMissing(ArchivedExcelFileModel file) =>
      file.rowsIngested <= 0 &&
      file.branchesCount <= 0 &&
      file.totalRevenue <= 0;

  /// Branches cell: «—» when metrics were never recorded (not a measured 0).
  static String? archiveBranchesLabel(ArchivedExcelFileModel file) {
    if (file.fileType == 'product_master' || archiveMetricsMissing(file)) {
      return null;
    }
    return CurrencyFormatter.formatNumber(file.branchesCount);
  }

  /// Rows cell: «—» when the file has no ingested metrics.
  static String? archiveRowsLabel(ArchivedExcelFileModel file) {
    if (archiveMetricsMissing(file)) return null;
    return CurrencyFormatter.formatNumber(file.rowsIngested);
  }

  /// Revenue cell: «—» for product-master or when metrics are absent.
  static String? archiveRevenueLabel(ArchivedExcelFileModel file) {
    if (file.fileType == 'product_master' || archiveMetricsMissing(file)) {
      return null;
    }
    return CurrencyFormatter.formatCompactEGP(file.totalRevenue);
  }

  /// Arabic kind of an archived file (the server mixes all kinds in one list).
  static String archiveKindLabel(ArchivedExcelFileModel file) {
    switch (file.fileType.toLowerCase()) {
      case 'sell_in':
        return 'توريد (Sell-In)';
      case 'product_master':
        return 'ماستر المنتجات';
      default:
        return 'مبيعات (Sell-Out)';
    }
  }

  static const String archiveMissingMetricNote = 'لا تتوفر مؤشرات لهذا الملف';

  /// Formats an archive ISO timestamp. Empty → «—» (never invent a date).
  static String formatArchiveDateTime(String iso) {
    if (iso.isEmpty) return '—';
    if (iso.length >= 16) return iso.substring(0, 16).replaceAll('T', ' ');
    if (iso.length >= 10) return iso.substring(0, 10);
    return iso;
  }

  @override
  State<UploadPortalScreen> createState() => _UploadPortalScreenState();
}

class _UploadPortalScreenState extends State<UploadPortalScreen>
    with DataRefreshMixin<UploadPortalScreen> {
  @override
  void onBackendDataChanged() {
    _loadArchive();
  }

  bool isProcessing = false;
  bool isCommitting = false;
  IngestionResultModel? result;
  PreuploadCheckReport? _preuploadReport;
  final Set<String> _processedFiles = {};
  String? _stagedFileKey;
  late String _lastTenantId;

  List<RetailChainModel> _availableChains = [];
  String _selectedTenant = 'adeco';
  String? _selectedChain; // Must start null (no pre-selected chain)
  bool _showChainRequiredError = false;
  String _selectedYear = 'auto';
  String _selectedMonth = 'auto';
  bool _isLoadingContext = true;

  // Per-Company Retail Chain Creation & Management State
  final TextEditingController _newChainNameController = TextEditingController();
  bool _isAddingChain = false;

  // Excel Archive State
  List<ArchivedExcelFileModel> _archivedFiles = [];
  Map<String, int> _archiveChainCounts = {};
  String _archiveChainFilter = 'all';
  String _archiveYearFilter = 'all';
  String _archiveSearchQuery = '';
  bool _isLoadingArchive = true;
  bool _archiveLoadFailed = false;
  String? _downloadingArchiveId;
  String? _deletingArchiveId;
  final TextEditingController _archiveSearchController =
      TextEditingController();

  static const Map<String, String> _monthNamesAr = {
    '1': 'يناير',
    '2': 'فبراير',
    '3': 'مارس',
    '4': 'أبريل',
    '5': 'مايو',
    '6': 'يونيو',
    '7': 'يوليو',
    '8': 'أغسطس',
    '9': 'سبتمبر',
    '10': 'أكتوبر',
    '11': 'نوفمبر',
    '12': 'ديسمبر',
  };

  String? _buildEffectivePeriodDate() {
    if (_selectedYear == 'auto' && _selectedMonth == 'auto') {
      return null;
    }
    // Only a full year+month is sent; half a period is never completed with a guessed value
    // (_periodSelectionError blocks the upload instead).
    if (_selectedYear == 'auto' || _selectedMonth == 'auto') return null;
    return '$_selectedYear-${_selectedMonth.padLeft(2, '0')}-15';
  }

  /// Arabic message when only one of year/month is chosen; null when the selection is usable.
  String? _periodSelectionError() {
    final yearAuto = _selectedYear == 'auto';
    final monthAuto = _selectedMonth == 'auto';
    if (yearAuto == monthAuto) return null;
    return yearAuto
        ? 'اخترت الشهر من غير السنة. اختار السنة كمان، أو رجّع الاتنين "تلقائي" عشان نقرا الفترة من الملف.'
        : 'اخترت السنة من غير الشهر. اختار الشهر كمان، أو رجّع الاتنين "تلقائي" عشان نقرا الفترة من الملف.';
  }

  String _describeTargetPeriod() {
    if (_periodChoice == 'sheet') return describeSheetPeriod(_sheetMonths);
    if (_selectedYear == 'auto' && _selectedMonth == 'auto') {
      return 'تلقائي من الملف';
    }
    if (_selectedYear == 'auto' || _selectedMonth == 'auto') {
      return 'الفترة ناقصة: ${_periodSelectionError() ?? ''}';
    }
    final mLabel = _monthNamesAr[_selectedMonth] ?? _selectedMonth;
    return '$mLabel • سنة $_selectedYear (${_buildEffectivePeriodDate()})';
  }

  @override
  void initState() {
    super.initState();
    _lastTenantId = widget.apiClient.tenantId;
    _selectedTenant =
        ApiClient.normalizeDataTenantSlug(widget.apiClient.tenantId);
    _loadContext();
    _loadArchive();
    AvailableYears.load(widget.apiClient).then((_) {
      if (mounted) setState(() {});
    });
  }

  // Answers the user gave to upload questions for the staged file; resent on commit.
  bool _replaceConfirmed = false;
  String? _periodChoice;
  List<String> _sheetMonths = const [];

  /// Runs an upload/commit call, asking the user each server question (409) and resending with the answer.
  /// Returns null when the user cancels a question (nothing saved).
  Future<IngestionResultModel?> _withUploadQuestions(
    Future<IngestionResultModel> Function(
            bool replaceConfirmed, String? periodChoice)
        call,
  ) async {
    for (var attempt = 0; attempt < 4; attempt++) {
      try {
        return await call(_replaceConfirmed, _periodChoice);
      } on UploadConfirmationRequiredException catch (q) {
        if (!mounted) return null;
        if (q.kind == 'chain_required') {
          setState(() => _showChainRequiredError = true);
        }
        final answer = await askUploadConfirmation(context, q);
        if (answer == null || q.kind == 'chain_required') return null;
        if (answer.replaceConfirmed) _replaceConfirmed = true;
        if (answer.periodChoice != null) _periodChoice = answer.periodChoice;
        if (q.kind == 'period_conflict' && q.breakdown.isNotEmpty) {
          _sheetMonths = [for (final b in q.breakdown) b.month];
        }
      }
    }
    return null;
  }

  @override
  void dispose() {
    _newChainNameController.dispose();
    _archiveSearchController.dispose();
    super.dispose();
  }

  Future<void> _loadContext() async {
    setState(() => _isLoadingContext = true);
    final chains =
        await widget.apiClient.getRetailChains(targetTenant: _selectedTenant);
    if (mounted) {
      setState(() {
        _availableChains = chains;
        if (_selectedChain != null &&
            !_availableChains.any((c) => c.code == _selectedChain)) {
          _selectedChain = null;
        }
        _isLoadingContext = false;
      });
    }
  }

  Future<void> _handleAddCompanyChain() async {
    final rawName = _newChainNameController.text.trim();
    if (rawName.isEmpty) {
      M3Feedback.showWarning(
        context,
        'يرجى كتابة اسم السلسلة أولاً',
      );
      return;
    }

    final formattedBilingual = ApiClient.formatBilingualChainName(rawName);
    final generatedCode = ApiClient.generateChainCode(formattedBilingual);
    final existingIdx = _availableChains.indexWhere(
      (c) =>
          c.code.toLowerCase() == generatedCode.toLowerCase() ||
          c.displayName.trim().toLowerCase() == rawName.toLowerCase() ||
          c.displayName.trim().toLowerCase() ==
              formattedBilingual.toLowerCase(),
    );
    if (existingIdx >= 0) {
      final existing = _availableChains[existingIdx];
      setState(() {
        _selectedChain = existing.code;
        _showChainRequiredError = false;
        _newChainNameController.clear();
      });
      M3Feedback.showInfo(
        context,
        'السلسلة "${existing.displayName}" مسجلة بالفعل وتم اختيارها كسلسلة مستهدفة.',
      );
      return;
    }

    setState(() => _isAddingChain = true);
    try {
      final created = await widget.apiClient.createRetailChain(
        displayName: formattedBilingual,
        code: generatedCode,
        targetTenant: _selectedTenant,
      );
      final refreshed =
          await widget.apiClient.getRetailChains(targetTenant: _selectedTenant);
      if (mounted) {
        setState(() {
          _availableChains =
              refreshed.isNotEmpty ? refreshed : [..._availableChains, created];
          _selectedChain = created.code;
          _showChainRequiredError = false;
          _isAddingChain = false;
          _newChainNameController.clear();
        });
        M3Feedback.showSuccess(
          context,
          'تمت إضافة سلسلة "${created.displayName}" بنجاح',
        );
      }
    } catch (e) {
      debugPrint('[UploadPortal] add chain failed: $e');
      if (mounted) {
        setState(() => _isAddingChain = false);
        M3Feedback.showError(
            context, 'تعذر إضافة السلسلة. جرّب تاني بعد شوية.');
      }
    }
  }

  Future<void> _showEditCompanyChainDialog(RetailChainModel chain) async {
    final decomposed = ApiClient.decomposeBilingualChainName(chain.displayName);
    final arCtrl = TextEditingController(text: decomposed.nameAr);
    final enCtrl = TextEditingController(text: decomposed.nameEn);

    final saved = await showTashilDialog<bool>(
      context: context,
      builder: (ctx) {
        return TashilDialog(
          title: 'تعديل سلسلة التجزئة',
          icon: Icons.edit_note_rounded,
          iconColor: Theme.of(ctx).colorScheme.primary,
          content: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440.0),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TashilTextField(
                  key: const ValueKey('edit_chain_arabic_input'),
                  controller: arCtrl,
                  label: 'اسم السلسلة بالعربي',
                  hint: 'مثال: الوكالة، أسواق فتح الله...',
                  leadingIcon: Icons.language_rounded,
                ),
                const SizedBox(height: TashilSpacing.lg),
                TashilTextField(
                  key: const ValueKey('edit_chain_english_input'),
                  controller: enCtrl,
                  label: 'اسم السلسلة بالإنجليزي',
                  hint: 'e.g. El Wakala, Fathalla Market...',
                  leadingIcon: Icons.translate_rounded,
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('إلغاء'),
            ),
            FilledButton.icon(
              onPressed: () => Navigator.of(ctx).pop(true),
              icon: const Icon(Icons.check_rounded),
              label: const Text('حفظ التعديل'),
            ),
          ],
        );
      },
    );

    if (saved == true) {
      final cleanAr = arCtrl.text.trim();
      final cleanEn = enCtrl.text.trim();
      String combinedDisplay = '';
      if (cleanAr.isNotEmpty && cleanEn.isNotEmpty) {
        combinedDisplay = '$cleanAr ($cleanEn)';
      } else if (cleanAr.isNotEmpty) {
        combinedDisplay = ApiClient.formatBilingualChainName(cleanAr);
      } else if (cleanEn.isNotEmpty) {
        combinedDisplay = ApiClient.formatBilingualChainName(cleanEn);
      }
      if (combinedDisplay.isNotEmpty) {
        try {
          await widget.apiClient.updateRetailChain(
            code: chain.code,
            displayName: combinedDisplay,
            chainType: chain.chainType,
            storeCount: chain.storeCount,
            targetTenant: _selectedTenant,
          );
          await _loadContext();
          if (mounted) {
            M3Feedback.showSuccess(context, 'تم تحديث اسم السلسلة بنجاح');
          }
        } catch (e) {
          debugPrint('[UploadPortal] edit chain failed: $e');
          if (mounted) {
            M3Feedback.showError(
                context, 'تعذر تعديل السلسلة. جرّب تاني بعد شوية.');
          }
        }
      }
    }
  }

  Future<void> _handleDeleteCompanyChain(RetailChainModel chain) async {
    final confirmed = await showTashilConfirmDialog(
      context,
      title: 'حذف السلسلة من قائمة الشركة',
      message:
          'هل تريد حذف سلسلة "${chain.displayName}" من قائمة سلاسل الشركة؟',
      confirmLabel: 'حذف السلسلة',
      danger: true,
    );

    if (confirmed != true) return;
    try {
      await widget.apiClient.deleteRetailChain(
        chain.code,
        targetTenant: _selectedTenant,
      );
      if (_selectedChain == chain.code) {
        _selectedChain = null;
      }
      if (_archiveChainFilter == chain.code) {
        _archiveChainFilter = 'all';
      }
      await _loadContext();
      await _loadArchive();
      if (mounted) {
        M3Feedback.showSuccess(
          context,
          'تم حذف سلسلة "${chain.displayName}" من قائمة الشركة',
        );
      }
    } catch (e) {
      debugPrint('[UploadPortal] delete chain failed: $e');
      if (mounted) {
        M3Feedback.showError(context, 'تعذر حذف السلسلة. جرّب تاني بعد شوية.');
      }
    }
  }

  String _getShortChainTabLabel(String code) {
    final match = _availableChains.where(
      (c) => c.code.toLowerCase() == code.toLowerCase(),
    );
    if (match.isNotEmpty) {
      final disp = match.first.displayName.trim();
      final parenIdx = disp.indexOf('(');
      if (parenIdx > 0) {
        return disp.substring(0, parenIdx).trim();
      }
      if (disp.isNotEmpty) return disp;
    }
    return ApiClient.getRetailChainShortAr(code);
  }

  Future<void> _loadArchive() async {
    setState(() {
      _isLoadingArchive = true;
      _archiveLoadFailed = false;
    });
    try {
      final resp = await widget.apiClient.getUploadedFilesArchive(
        chain: _archiveChainFilter == 'all' ? null : _archiveChainFilter,
        year: _archiveYearFilter == 'all' ? null : _archiveYearFilter,
        searchQuery: _archiveSearchQuery.trim().isEmpty
            ? null
            : _archiveSearchQuery.trim(),
        targetTenant: _selectedTenant,
        // Without a type the server returns Sell-Out only.
        fileType: 'all',
      );
      if (mounted) {
        setState(() {
          _archivedFiles = resp.files;
          _archiveChainCounts = resp.chainCounts;
          _isLoadingArchive = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _archivedFiles = [];
          _archiveChainCounts = {};
          _archiveLoadFailed = true;
          _isLoadingArchive = false;
        });
      }
    }
  }

  @override
  void didUpdateWidget(covariant UploadPortalScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.apiClient != widget.apiClient ||
        _lastTenantId != widget.apiClient.tenantId) {
      setState(() {
        _lastTenantId = widget.apiClient.tenantId;
        _selectedTenant =
            ApiClient.normalizeDataTenantSlug(widget.apiClient.tenantId);
        _selectedChain = null;
        _showChainRequiredError = false;
        isProcessing = false;
        isCommitting = false;
        result = null;
        _preuploadReport = null;
        _stagedFileKey = null;
        _processedFiles.clear();
      });
      _loadContext();
      _loadArchive();
    }
  }

  String _getChainDisplayName(String? code) {
    if (code == null || code.isEmpty) {
      return '-- اختر سلسلة التجزئة المستهدفة --';
    }
    final match = _availableChains.where((c) => c.code == code);
    if (match.isNotEmpty) return match.first.displayName;
    return ApiClient.getRetailChainDisplayName(code);
  }

  bool _validateChainSelectedBeforeUpload() {
    if (_selectedChain == null || _selectedChain!.trim().isEmpty) {
      setState(() => _showChainRequiredError = true);
      M3Feedback.showError(
        context,
        'تنبيه هام: يجب اختيار سلسلة التجزئة المستهدفة أولاً قبل رفع ملف الإكسيل حتى لا يتم إدراج البيانات في سلسلة خاطئة!',
      );
      return false;
    }
    return true;
  }

  Future<void> _handleFileSelected(String filename, List<int> bytes) async {
    if (widget.apiClient.currentUser?.canUploadFiles == false) {
      M3Feedback.showError(
        context,
        'مش مسموحلك ترفع ملفات. صلاحيتك الحالية مبتسمحش بكده.',
      );
      return;
    }

    if (!_validateChainSelectedBeforeUpload()) {
      return;
    }

    final periodError = _periodSelectionError();
    if (periodError != null) {
      M3Feedback.showError(context, periodError);
      return;
    }

    final activeChain = _selectedChain!;
    final effectivePeriodDate = _buildEffectivePeriodDate();
    final fileKey =
        '$filename-${bytes.length}-$_selectedTenant-$activeChain-${effectivePeriodDate ?? 'auto'}';
    if (_processedFiles.contains(fileKey)) {
      await M3Feedback.showDuplicateWarning(
        context,
        title: 'الملف ده اتعالج قبل كده',
        message:
            'الملف ده اتحفظ قبل كده، فمش هنعالجه تاني عشان الأرقام متتكررش.',
        duplicateIdentifier: 'اسم الملف: $filename (السلسلة: $activeChain)',
      );
      return;
    }

    setState(() {
      _showChainRequiredError = false;
      isProcessing = true;
      result = null;
      _preuploadReport = null;
      _stagedFileKey = fileKey;
    });
    _replaceConfirmed = false;
    _periodChoice = null;
    _sheetMonths = const [];

    try {
      // Single upload: server folds preupload.Check into dry-run (no second file POST).
      final res = await _withUploadQuestions(
          (replaceConfirmed, periodChoice) => widget.apiClient.uploadFile(
                filename,
                bytes,
                targetChain: activeChain,
                targetTenant: _selectedTenant,
                periodDate: effectivePeriodDate,
                dryRun: true,
                replaceConfirmed: replaceConfirmed,
                periodChoice: periodChoice,
              ));
      if (res == null) {
        if (mounted) {
          setState(() => isProcessing = false);
          M3Feedback.showInfo(context, 'اتلغى الرفع ومفيش حاجة اتحفظت');
        }
        return;
      }
      widget.apiClient.recordAuditLog(
        action: 'INGEST_ANALYZE',
        resource: filename,
        details:
            'تحليل أولي لملف $filename لسلسلة $activeChain وشركة $_selectedTenant (${res.validRows} صف صالح • ${res.autoCreatedStoresCount} فرع) - قيد المراجعة',
      );
      await _loadArchive();
      if (mounted) {
        setState(() {
          result = res;
          isProcessing = false;
        });

        if (res.chainMismatchDetected) {
          final discoveredName =
              res.suggestedChainName ?? res.discoveredRetailer;
          M3Feedback.showWarning(
            context,
            'محتوى الملف شكله لسلسلة "$discoveredName" لكن انت مختار "${_getChainDisplayName(activeChain)}". راجع البيانات تحت.',
          );
        } else {
          M3Feedback.showInfo(
            context,
            'اتفحص ملف $filename. راجع البيانات واضغط "حفظ واعتماد البيانات".',
          );
        }
      }
    } on PreuploadBlockedException catch (e) {
      if (mounted) {
        setState(() {
          isProcessing = false;
          _preuploadReport = e.report;
        });
        M3Feedback.showError(
          context,
          'الملف محتاج تصليح قبل الرفع (${e.report.blockingCount} مشكلة). مفيش حاجة اتحفظت.',
        );
      }
    } catch (e) {
      debugPrint('[UploadPortal] file processing failed: $e');
      if (mounted) {
        setState(() => isProcessing = false);
        M3Feedback.showError(
          context,
          'معرفناش نعالج الملف. اتأكد إنه ملف Excel أو CSV سليم وجرّب تاني.',
        );
      }
    }
  }

  void _handleFixChainMismatch() {
    if (result?.suggestedChain == null) return;
    final oldChain = _selectedChain ?? result!.targetRetailer;
    final newChain = result!.suggestedChain!;
    final newName =
        result!.suggestedChainName ?? _getChainDisplayName(newChain);
    final batchId = result!.batchId;
    widget.apiClient.updateStagedArchiveChain(
      batchId,
      newChain,
      targetTenant: _selectedTenant,
      periodDate: _buildEffectivePeriodDate(),
    );
    setState(() {
      _selectedChain = newChain;
      _showChainRequiredError = false;
      if (_stagedFileKey != null && oldChain.isNotEmpty) {
        _stagedFileKey = _stagedFileKey!.replaceFirst(
          '-$_selectedTenant-$oldChain-',
          '-$_selectedTenant-$newChain-',
        );
      }
      result = result!.copyWith(
        chainMismatchDetected: false,
        retailerDetected: newChain,
        targetRetailer: newChain,
      );
    });
    _loadArchive();
    M3Feedback.showSuccess(
      context,
      'اتصحّحت السلسلة المستهدفة لـ "$newName"',
    );
  }

  Future<void> _handleCommitData() async {
    if (result == null || isCommitting) return;

    final activeChain = _selectedChain ?? result!.targetRetailer;
    final chainDisplayName = _getChainDisplayName(activeChain);
    final confirmed = await showTashilDialog<bool>(
      context: context,
      builder: (ctx) {
        final theme = Theme.of(ctx);
        final colorScheme = theme.colorScheme;
        final hasMismatch = result!.chainMismatchDetected;

        return TashilDialog(
          icon: hasMismatch
              ? Icons.warning_amber_rounded
              : Icons.check_circle_rounded,
          iconColor: hasMismatch ? colorScheme.tertiary : colorScheme.primary,
          title: 'تأكيد حفظ واعتماد البيانات',
          content: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480.0),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (hasMismatch) ...[
                  Container(
                    padding: const EdgeInsets.all(TashilSpacing.md),
                    margin: const EdgeInsets.only(bottom: TashilSpacing.lg),
                    decoration: BoxDecoration(
                      color: colorScheme.tertiaryContainer,
                      borderRadius: TashilRadius.smallBorder,
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(Icons.warning_amber_rounded,
                            color: colorScheme.onTertiaryContainer),
                        const SizedBox(width: TashilSpacing.sm),
                        Expanded(
                          child: Text(
                            'محتوى الملف لسلسلة "${result!.suggestedChainName ?? result!.discoveredRetailer}" لكن السلسلة المختارة "$chainDisplayName". تحفظ تحت "$chainDisplayName"؟',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: colorScheme.onTertiaryContainer,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                Text(
                  'هتتحفظ معاملات المبيعات بشكل نهائي وهتتزامن الفروع اللي اتلقت.',
                  style: theme.textTheme.bodyMedium,
                ),
                const SizedBox(height: TashilSpacing.lg),
                Container(
                  padding: const EdgeInsets.all(TashilSpacing.md),
                  decoration: BoxDecoration(
                    color: colorScheme.surfaceContainerHighest,
                    borderRadius: TashilRadius.smallBorder,
                  ),
                  child: Column(
                    children: [
                      _buildDialogRow('اسم الملف:', result!.filename, theme),
                      const Divider(height: 12.0),
                      _buildDialogRow(
                          'سلسلة التجزئة:', chainDisplayName, theme),
                      const Divider(height: 12.0),
                      _buildDialogRow(
                          'الفترة:', _describeTargetPeriod(), theme),
                      const Divider(height: 12.0),
                      _buildDialogRow(
                          'السجلات الصالحة:', '${result!.validRows} صف', theme),
                      const Divider(height: 12.0),
                      _buildDialogRow('الفروع المكتشفة:',
                          '${result!.autoCreatedStoresCount} فرع', theme),
                      const Divider(height: 12.0),
                      _buildDialogRow(
                          'إجمالي المبيعات:',
                          CurrencyFormatter.formatCompactEGP(
                              result!.totalRevenue),
                          theme),
                    ],
                  ),
                ),
              ],
            ),
          ),
          actions: [
            OutlinedButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('رجوع'),
            ),
            FilledButton.icon(
              onPressed: () => Navigator.of(ctx).pop(true),
              icon: const Icon(Icons.check_circle_rounded),
              label: const Text('تأكيد الحفظ'),
            ),
          ],
        );
      },
    );

    if (confirmed != true || !mounted) return;

    setState(() => isCommitting = true);

    try {
      final batchId = result!.batchId;
      final committedResult = await _withUploadQuestions(
          (replaceConfirmed, periodChoice) =>
              widget.apiClient.commitStagedUpload(
                batchId: batchId,
                targetChain: activeChain,
                targetTenant: _selectedTenant,
                periodDate: _buildEffectivePeriodDate(),
                replaceConfirmed: replaceConfirmed,
                periodChoice: periodChoice,
              ));
      if (committedResult == null) {
        if (mounted) {
          setState(() => isCommitting = false);
          M3Feedback.showInfo(context, 'اتلغى الحفظ ومفيش حاجة اتحفظت');
        }
        return;
      }

      widget.apiClient.recordAuditLog(
        action: 'INGEST_COMMIT',
        resource: result!.filename,
        details:
            'حفظ واعتماد بيانات ملف ${result!.filename} لسلسلة $activeChain (${committedResult.validRows} صف)',
      );

      if (_stagedFileKey != null) {
        _processedFiles.add(_stagedFileKey!);
      }

      await _loadArchive();

      if (mounted) {
        setState(() {
          result = committedResult;
          isCommitting = false;
        });

        M3Feedback.showSuccess(
          context,
          'اتحفظ واعتمد ${committedResult.validRows} صف لسلسلة $chainDisplayName',
        );
        unawaited(AvailableYears.load(widget.apiClient, force: true));
      }
    } catch (e) {
      if (mounted) {
        setState(() => isCommitting = false);
        // Any 4xx/5xx from the commit (410 expired preview, 409 changed file...) in an M3 dialog.
        await showUploadFailureDialog(context, result?.filename ?? '', e,
            title: 'الحفظ ماتمش ومفيش حاجة اتحفظت');
      }
    }
  }

  Future<void> _handleDiscardData() async {
    if (result == null || isCommitting) return;

    final batchId = result!.batchId;
    setState(() {
      result = null;
      _stagedFileKey = null;
    });

    await widget.apiClient.discardStagedUpload(
      batchId: batchId,
      targetTenant: _selectedTenant,
    );

    await _loadArchive();

    if (mounted) {
      M3Feedback.showInfo(
        context,
        'اتلغت المعاينة ومفيش حاجة اتحفظت',
      );
    }
  }

  Future<void> _handleDownloadArchivedFile(ArchivedExcelFileModel file) async {
    if (_downloadingArchiveId != null) return;
    setState(() => _downloadingArchiveId = file.id);
    try {
      await widget.apiClient.downloadArchivedFile(
        file,
        targetTenant: _selectedTenant,
      );
      widget.apiClient.recordAuditLog(
        action: 'ARCHIVE_DOWNLOAD',
        resource: file.fileName,
        details:
            'تحميل شيت الإكسيل المؤرشف ${file.fileName} لسلسلة ${file.chainNameAr}',
      );
      if (mounted) {
        M3Feedback.showSuccess(
          context,
          'بدأ تحميل الملف الأصلي: ${file.fileName} (${file.chainNameAr})',
        );
      }
    } catch (e) {
      debugPrint('[UploadPortal] archive download failed: $e');
      if (mounted) {
        M3Feedback.showError(
            context, 'تعذر تحميل الملف المؤرشف. جرّب تاني بعد شوية.');
      }
    } finally {
      if (mounted) {
        setState(() => _downloadingArchiveId = null);
      }
    }
  }

  Future<void> _handleDeleteArchivedFile(ArchivedExcelFileModel file) async {
    if (_deletingArchiveId != null) return;

    final confirmed = await showTashilDialog<bool>(
      context: context,
      builder: (dialogCtx) {
        final dialogTheme = Theme.of(dialogCtx);
        final dialogScheme = dialogTheme.colorScheme;
        return TashilDialog(
          icon: Icons.delete_forever_rounded,
          iconColor: dialogScheme.error,
          title: 'حذف الملف والبيانات المستوردة منه',
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'متأكد إنك عايز تحذف ملف ${quotedLtr(file.fileName)}؟',
                style: dialogTheme.textTheme.titleSmall,
              ),
              const SizedBox(height: TashilSpacing.sm),
              Text(
                rtlEnd(
                    'الملف هيتحذف من التخزين وكل السجلات اللي اتستوردت منه هتتمسح نهائياً.'),
                style: dialogTheme.textTheme.bodySmall
                    ?.copyWith(color: dialogScheme.onSurfaceVariant),
              ),
              const SizedBox(height: TashilSpacing.md),
              Container(
                padding: const EdgeInsets.all(TashilSpacing.md),
                decoration: BoxDecoration(
                  color: dialogScheme.errorContainer,
                  borderRadius: TashilRadius.smallBorder,
                ),
                child: Row(
                  children: [
                    Icon(Icons.warning_amber_rounded,
                        color: dialogScheme.onErrorContainer),
                    const SizedBox(width: TashilSpacing.sm),
                    Expanded(
                      child: Text(
                        'لو حذفت كل الملفات المرفوعة، كل أرقام المبيعات والتحليلات هتتصفّر.',
                        style: dialogTheme.textTheme.bodySmall?.copyWith(
                          color: dialogScheme.onErrorContainer,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogCtx).pop(false),
              child: const Text('إلغاء'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: dialogScheme.error,
                foregroundColor: dialogScheme.onError,
              ),
              onPressed: () => Navigator.of(dialogCtx).pop(true),
              child: const Text('حذف'),
            ),
          ],
        );
      },
    );

    if (confirmed != true || !mounted) return;

    setState(() => _deletingArchiveId = file.id);
    try {
      final ok = await widget.apiClient.deleteArchivedFile(
        file.id,
        targetTenant: _selectedTenant,
        fileName: file.fileName,
      );
      widget.apiClient.recordAuditLog(
        action: 'ARCHIVE_DELETE',
        resource: file.fileName,
        details:
            'حذف شيت الإكسيل المؤرشف ${file.fileName} لسلسلة ${file.chainNameAr} ومسح سجلاته',
      );
      if (mounted) {
        if (ok) {
          setState(() {
            _archivedFiles = _archivedFiles
                .where((f) => f.id != file.id && f.fileName != file.fileName)
                .toList();
          });
          M3Feedback.showSuccess(
            context,
            'اتحذف الملف "${file.fileName}" واتمسحت سجلاته.',
          );
          await _loadArchive();
        } else {
          M3Feedback.showError(
            context,
            'تعذر حذف الملف "${file.fileName}". جرّب تاني.',
          );
        }
      }
    } catch (e) {
      debugPrint('[UploadPortal] archive delete failed: $e');
      if (mounted) {
        M3Feedback.showError(
            context, 'تعذر حذف الملف المؤرشف. جرّب تاني بعد شوية.');
      }
    } finally {
      if (mounted) {
        setState(() => _deletingArchiveId = null);
      }
    }
  }

  static Widget _buildDialogRow(String label, String value, ThemeData theme) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(label,
            style: theme.textTheme.bodySmall
                ?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
        const SizedBox(width: TashilSpacing.sm),
        Flexible(
          child: Text(
            value,
            textAlign: TextAlign.end,
            style: theme.textTheme.bodySmall
                ?.copyWith(fontWeight: FontWeight.bold),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final canUpload = widget.apiClient.currentUser?.canUploadFiles ?? true;

    return SingleChildScrollView(
      padding: TashilInsets.allXl,
      child: M3ContentBoundary(
        maxWidth: 1440.0,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _header(theme),

            TashilGap.xl,

            if (!canUpload) ...[
              const TashilBanner(
                key: ValueKey('rbac_upload_restricted_banner'),
                tone: TashilStatusTone.error,
                icon: Icons.lock_person_rounded,
                message:
                    'رفع ملفات المبيعات متاح بس لمدير الشركة أو مسؤول حساب السلسلة.',
              ),
              TashilGap.lg,
            ],

            // Organization & Retail Chain Context Selection Bar
            _buildContextSelectorBar(colorScheme, theme),

            // Red Warning Banner when attempting upload without selecting a retail chain
            if (_showChainRequiredError) ...[
              _buildMissingChainRedAlertBanner(theme),
              TashilGap.xl,
            ],

            // File Picker Dropzone
            DropzoneFilePicker(
              isProcessing: isProcessing || isCommitting,
              hasError: _showChainRequiredError,
              onBeforePickFile: _validateChainSelectedBeforeUpload,
              onFileSelected: _handleFileSelected,
            ),

            if (_preuploadReport != null) ...[
              TashilGap.xl,
              PreuploadFixListPanel(
                report: _preuploadReport!,
                onDismiss: () => setState(() => _preuploadReport = null),
              ),
            ],

            TashilGap.xl,

            // Staging & Commit Status Transitions (M3 Fade Through)
            M3FadeThroughSwitcher(
              child: result == null
                  ? const SizedBox.shrink(key: ValueKey('upload_idle'))
                  : Column(
                      key: ValueKey(
                          'upload_status_${result!.isStaged}_${result!.isCommitted}'),
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (result!.isStaged) ...[
                          _buildStagingReviewBanner(colorScheme, theme),
                          TashilGap.xl,
                        ],
                        if (result!.chainMismatchDetected) ...[
                          _buildChainMismatchCard(colorScheme, theme),
                          TashilGap.xl,
                        ],
                        if (result!.isStaged) ...[
                          _buildCommitActionBar(colorScheme, theme),
                          TashilGap.xl,
                        ],
                        if (result!.isCommitted) ...[
                          _buildCommittedSuccessBanner(colorScheme, theme),
                          TashilGap.xl,
                        ],
                      ],
                    ),
            ),

            // AI Progress / Ingestion Result Card
            AiAnalysisProgressCard(
              isAnalyzing: isProcessing,
              result: result,
            ),

            if (result != null) ...[
              TashilGap.xl,
              // Anomaly Resolution Table
              UploadChecksPanel(
                warnings: result!.uploadWarnings,
                quarantined: result!.quarantinedCustomers,
                unknownBarcodes: result!.unknownBarcodes,
              ),
              AnomalyResolutionTable(
                anomalies: result!.anomalies,
                totalCount: result!.anomalyRows,
              ),
            ],

            TashilGap.xxl,

            // Persistent Retail Chain Excel Archive & Download System
            _buildExcelArchiveSection(colorScheme, theme),
          ],
        ),
      ),
    );
  }

  Widget _header(ThemeData theme) {
    final title = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('رفع البيانات الذكي', style: theme.textTheme.headlineSmall),
        TashilGap.xs,
        Text(
          'مبيعات الفروع وأرشفة شيتات الإكسيل حسب السلاسل',
          style: theme.textTheme.bodyMedium
              ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
        ),
      ],
    );
    final actions = TashilButtonGroup(
      items: [
        TashilButtonItem(
          key: const ValueKey('upload_refresh_archive'),
          label: 'تحديث الأرشيف',
          icon: Icons.refresh_rounded,
          kind: TashilButtonKind.tonal,
          isLoading: _isLoadingArchive,
          onPressed: _loadArchive,
        ),
      ],
    );
    return LayoutBuilder(
      builder: (context, c) => c.maxWidth < TashilBreakpoint.expanded.minWidth
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [title, TashilGap.lg, actions],
            )
          : Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [Expanded(child: title), TashilGap.hLg, actions],
            ),
    );
  }

  Widget _buildMissingChainRedAlertBanner(ThemeData theme) {
    return const TashilBanner(
      key: ValueKey('missing_chain_error_banner'),
      tone: TashilStatusTone.error,
      title: 'اختار سلسلة التجزئة الأول قبل ما ترفع الملف',
      message:
          'اختار السلسلة (زي فتح الله، جملة ماركت، كارفور...) من "سلسلة التجزئة المستهدفة" فوق وبعدين جرّب تاني، عشان البيانات متتسجلش في سلسلة غلط.',
    );
  }

  Widget _contextFilterRow(
    ThemeData theme, {
    required String label,
    required Widget control,
    String? errorText,
  }) {
    final scheme = theme.colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(label, style: theme.textTheme.labelLarge),
            if (errorText != null) ...[
              TashilGap.hSm,
              Text(
                errorText,
                style:
                    theme.textTheme.labelMedium?.copyWith(color: scheme.error),
              ),
            ],
          ],
        ),
        TashilGap.sm,
        control,
      ],
    );
  }

  Widget _buildContextSelectorBar(ColorScheme colorScheme, ThemeData theme) {
    final hasSelectedChain = _selectedChain != null &&
        _availableChains.any((c) => c.code == _selectedChain);
    final chainName =
        hasSelectedChain ? _getChainDisplayName(_selectedChain) : null;
    final periodLabel = _describeTargetPeriod();

    return Padding(
      padding: const EdgeInsets.only(bottom: TashilSpacing.lg),
      child: TashilCard(
        padding: TashilInsets.allXl,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(Icons.tune_rounded, color: colorScheme.onSurfaceVariant),
                TashilGap.hLg,
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('إعدادات رفع الملف',
                          style: theme.textTheme.titleMedium),
                      Text(
                        'اختار السلسلة والسنة والشهر عشان الفروع والبيانات تتسجل في مكانها الصح',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            if (_isLoadingContext) ...[
              TashilGap.lg,
              const LinearProgressIndicator(minHeight: 2.0),
            ],
            TashilGap.xl,
            _buildCompanyChainsEntryBox(colorScheme, theme),
            if (widget.apiClient.currentUser?.canManageChains == true) ...[
              TashilGap.lg,
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: RegisterChainButton(
                  apiClient: widget.apiClient,
                  targetTenant: _selectedTenant,
                  onRegistered: (_) => _loadContext(),
                ),
              ),
            ],
            TashilGap.xl,
            _contextFilterRow(
              theme,
              label: 'السلسلة *',
              errorText: _showChainRequiredError ? 'مطلوب' : null,
              control: _availableChains.isEmpty
                  ? Text(
                      'مفيش سلاسل متسجلة لسه. ضيف سلسلة من فوق.',
                      style: theme.textTheme.bodySmall
                          ?.copyWith(color: colorScheme.onSurfaceVariant),
                    )
                  : KeyedSubtree(
                      key: const ValueKey('ingestion_retail_chain_dropdown'),
                      child: TashilFilterChipGroup<String>(
                        singleSelect: true,
                        selected: hasSelectedChain ? {_selectedChain!} : {},
                        options: [
                          for (final c in _availableChains)
                            TashilChipOption<String>(
                              c.code,
                              _getShortChainTabLabel(c.code),
                            ),
                        ],
                        onChanged: (val) {
                          if (val.isEmpty) return;
                          setState(() {
                            _selectedChain = val.first;
                            _showChainRequiredError = false;
                          });
                        },
                      ),
                    ),
            ),
            TashilGap.lg,
            _contextFilterRow(
              theme,
              label: 'السنة',
              control: KeyedSubtree(
                key: const ValueKey('ingestion_year_dropdown'),
                child: TashilFilterChipGroup<String>(
                  singleSelect: true,
                  selected: {_selectedYear},
                  options: [
                    const TashilChipOption<String>('auto', 'تلقائي من الملف'),
                    for (final y in AvailableYears.current
                        .including(int.tryParse(_selectedYear) ?? 0))
                      TashilChipOption<String>('$y', '$y'),
                  ],
                  onChanged: (val) => setState(() => _selectedYear = val.first),
                ),
              ),
            ),
            TashilGap.lg,
            _contextFilterRow(
              theme,
              label: 'الشهر',
              control: KeyedSubtree(
                key: const ValueKey('ingestion_month_dropdown'),
                child: TashilFilterChipGroup<String>(
                  singleSelect: true,
                  selected: {_selectedMonth},
                  options: [
                    const TashilChipOption<String>('auto', 'تلقائي من الملف'),
                    for (final e in _monthNamesAr.entries)
                      TashilChipOption<String>(e.key, e.value),
                  ],
                  onChanged: (val) =>
                      setState(() => _selectedMonth = val.first),
                ),
              ),
            ),
            TashilGap.lg,
            TashilBanner(
              key: const ValueKey('ai_ingestion_context_status_bar'),
              tone: hasSelectedChain
                  ? TashilStatusTone.info
                  : (_showChainRequiredError
                      ? TashilStatusTone.error
                      : TashilStatusTone.warning),
              icon: hasSelectedChain
                  ? Icons.auto_awesome_rounded
                  : Icons.info_outline_rounded,
              message: hasSelectedChain
                  ? 'هنقرا الملف ونطابق الفروع والأسعار تحت سلسلة "$chainName" • الفترة: $periodLabel'
                  : 'لسه ما اخترتش سلسلة. اختار السلسلة المستهدفة فوق قبل ما ترفع الملف • الفترة: $periodLabel',
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStagingReviewBanner(ColorScheme colorScheme, ThemeData theme) {
    return TashilCard(
      key: const ValueKey('staging_review_banner'),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.rule_folder_rounded, color: colorScheme.primary),
          TashilGap.hLg,
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: TashilSpacing.sm,
                  runSpacing: TashilSpacing.xs,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text('مرحلة المراجعة قبل الحفظ',
                        style: theme.textTheme.titleMedium),
                    const TashilStatusTag(
                      label: 'لسه ما اتحفظش',
                      tone: TashilStatusTone.warning,
                    ),
                  ],
                ),
                const SizedBox(height: TashilSpacing.xs),
                Text(
                  'الذكاء الاصطناعي قرا كل الشيتات والفروع والأصناف. البيانات تحت للمراجعة بس، ومش هتأثر على أي تقرير غير لما تضغط "اعتماد البيانات".',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildChainMismatchCard(ColorScheme colorScheme, ThemeData theme) {
    final suggestedName = result!.suggestedChainName ??
        result!.suggestedChain ??
        result!.discoveredRetailer;
    final currentChainName = _getChainDisplayName(_selectedChain);

    return TashilCard(
      key: const ValueKey('chain_mismatch_alert_card'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.warning_amber_rounded, color: colorScheme.tertiary),
              TashilGap.hLg,
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('السلسلة مش مطابقة للملف',
                        style: theme.textTheme.titleMedium),
                    const SizedBox(height: TashilSpacing.xs),
                    Text(
                      'محتوى الملف وأسماء الفروع بيدلّوا على سلسلة "$suggestedName"، لكن السلسلة المختارة دلوقتي هي "$currentChainName".',
                      style: theme.textTheme.bodyMedium,
                    ),
                    const SizedBox(height: TashilSpacing.xs),
                    Text(
                      'عشان البيانات متتلخبطش بين السلاسل، صحّح السلسلة بضغطة واحدة:',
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
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TashilButtonGroup(
              items: [
                TashilButtonItem(
                  label: 'تصحيح السلسلة',
                  icon: Icons.auto_fix_high_rounded,
                  kind: TashilButtonKind.filled,
                  onPressed: _handleFixChainMismatch,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCommitActionBar(ColorScheme colorScheme, ThemeData theme) {
    return TashilCard(
      key: const ValueKey('commit_action_toolbar'),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: TashilSpacing.xl,
        runSpacing: TashilSpacing.lg,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.verified_rounded, color: colorScheme.primary),
              const SizedBox(width: TashilSpacing.sm),
              Flexible(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text('جاهز للاعتماد والحفظ',
                        style: theme.textTheme.titleSmall),
                    const SizedBox(height: 2.0),
                    Text(
                      'اضغط "اعتماد البيانات" عشان تتحفظ ${result!.validRows} صف صالح.',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          // Cancel = text (not destructive); only final commit stays filled.
          TashilButtonGroup(
            items: [
              TashilButtonItem(
                label: 'إلغاء',
                icon: Icons.close_rounded,
                kind: TashilButtonKind.text,
                onPressed: isCommitting ? null : _handleDiscardData,
              ),
              TashilButtonItem(
                label: 'اعتماد البيانات',
                icon: Icons.check_circle_rounded,
                kind: TashilButtonKind.filled,
                isLoading: isCommitting,
                onPressed: isCommitting ? null : _handleCommitData,
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildCommittedSuccessBanner(
      ColorScheme colorScheme, ThemeData theme) {
    final chainDisplayName =
        _getChainDisplayName(_selectedChain ?? result!.retailerDetected);
    return TashilBanner(
      key: const ValueKey('committed_success_banner'),
      tone: TashilStatusTone.success,
      title: 'اتحفظت البيانات واتعتمدت',
      message:
          'اتحفظ ${result!.validRows} صف صالح واتزامن ${result!.autoCreatedStoresCount} فرع لسلسلة "$chainDisplayName". التحليلات والتقارير ومصفوفة الفروع اتحدّثت.',
    );
  }

  Widget _buildCompanyChainsEntryBox(ColorScheme colorScheme, ThemeData theme) {
    final isCompact = MediaQuery.sizeOf(context).width < 600.0;
    final inputField = TashilTextField(
      key: const ValueKey('company_new_chain_input'),
      controller: _newChainNameController,
      label: 'اسم السلسلة',
      leadingIcon: Icons.add_business_rounded,
      textInputAction: TextInputAction.done,
      onSubmitted: (_) => _handleAddCompanyChain(),
    );

    final addBtn = TashilButtonGroup(
      items: [
        TashilButtonItem(
          key: const ValueKey('company_add_chain_button'),
          label: 'أضف سلسلة تجزئة',
          icon: Icons.add_rounded,
          kind: TashilButtonKind.filled,
          isLoading: _isAddingChain,
          onPressed: _isAddingChain ? null : _handleAddCompanyChain,
        ),
      ],
    );

    return TashilCard.outlined(
      key: const ValueKey('company_chains_management_box'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(Icons.storefront_rounded,
                  color: colorScheme.onSurfaceVariant),
              const SizedBox(width: TashilSpacing.sm),
              Expanded(
                child: Text(
                  'سلاسل التجزئة بتاعة الشركة (${countRegisteredChains(_availableChains.length)})',
                  style: theme.textTheme.titleSmall,
                ),
              ),
            ],
          ),
          const SizedBox(height: TashilSpacing.xs),
          Text(
            'ضيف سلاسل التجزئة اللي بتتعامل معاها شركتك هنا. أي سلسلة بتضيفها بتظهر فورًا في القايمة وفي الأرشيف تحت.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: TashilSpacing.md),
          if (isCompact) ...[
            inputField,
            const SizedBox(height: TashilSpacing.sm),
            addBtn,
          ] else
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: inputField),
                const SizedBox(width: TashilSpacing.md),
                Padding(
                  padding: const EdgeInsets.only(top: TashilSpacing.xs),
                  child: addBtn,
                ),
              ],
            ),
          if (_availableChains.isNotEmpty) ...[
            const SizedBox(height: TashilSpacing.lg),
            _buildChainsButtonGroup(colorScheme, theme),
          ],
        ],
      ),
    );
  }

  Widget _buildChainsButtonGroup(ColorScheme colorScheme, ThemeData theme) {
    return Wrap(
      spacing: TashilSpacing.md,
      runSpacing: TashilSpacing.sm,
      children: [
        for (final c in _availableChains)
          _buildChainButtonSegment(c, colorScheme, theme),
      ],
    );
  }

  Widget _buildChainButtonSegment(
      RetailChainModel c, ColorScheme colorScheme, ThemeData theme) {
    final isSelected = _selectedChain == c.code;
    final shortLabel = _getShortChainTabLabel(c.code);
    final sheetCount = _archiveChainCounts[c.code.toLowerCase()] ?? 0;
    final labelWithCount =
        sheetCount > 0 ? '$shortLabel ($sheetCount)' : shortLabel;

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(
          child: TashilButtonGroup(
            items: [
              TashilButtonItem(
                key: ValueKey('company_chain_btn_${c.code}'),
                label: labelWithCount,
                icon: isSelected
                    ? Icons.check_circle_rounded
                    : Icons.store_mall_directory_rounded,
                kind: TashilButtonKind.tonal,
                selected: isSelected,
                tooltip: c.displayName,
                onPressed: () {
                  setState(() {
                    _selectedChain = c.code;
                    _showChainRequiredError = false;
                  });
                },
              ),
            ],
          ),
        ),
        IconButton(
          key: ValueKey('edit_company_chain_${c.code}'),
          tooltip: 'تعديل اسم السلسلة',
          onPressed: () => _showEditCompanyChainDialog(c),
          icon: const Icon(Icons.edit_rounded),
        ),
        IconButton(
          key: ValueKey('delete_company_chain_${c.code}'),
          tooltip: 'حذف السلسلة',
          color: colorScheme.error,
          onPressed: () => _handleDeleteCompanyChain(c),
          icon: const Icon(Icons.close_rounded),
        ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // Persistent Retail Chain Excel Archive Section
  // ---------------------------------------------------------------------------
  Widget _buildExcelArchiveSection(ColorScheme colorScheme, ThemeData theme) {
    final totalAllChains =
        _archiveChainCounts.values.fold<int>(0, (sum, c) => sum + c);
    final chainKeys = <String>{
      ..._availableChains.map((c) => c.code.toLowerCase()),
      ..._archiveChainCounts.keys.map((k) => k.toLowerCase()),
    }.toList();
    final isCompact = MediaQuery.sizeOf(context).width < 600.0;

    final totalRows = _archivedFiles.fold<int>(0, (s, f) => s + f.rowsIngested);
    final totalRevenue =
        _archivedFiles.fold<double>(0, (s, f) => s + f.totalRevenue);
    final chainCount = chainKeys.length;
    // Empty filter → missing aggregates (not a measured 0). Mirror TM/Compare.
    final hasArchiveRows = _archivedFiles.isNotEmpty;
    final recordsValue =
        hasArchiveRows ? CurrencyFormatter.formatNumber(totalRows) : '—';
    final recordsSubtitle =
        hasArchiveRows ? countRecords(totalRows) : 'مفيش ملفات مطابقة للفلتر';
    final revenueValue =
        hasArchiveRows ? CurrencyFormatter.formatCompactEGP(totalRevenue) : '—';
    final revenueSubtitle =
        hasArchiveRows ? 'مجموع الملفات الظاهرة' : 'مفيش مبيعات للعرض';

    final selectedChain =
        chainKeys.contains(_archiveChainFilter) ? _archiveChainFilter : 'all';
    final years =
        AvailableYears.current.including(int.tryParse(_archiveYearFilter) ?? 0);

    return TashilCard(
      key: const ValueKey('excel_upload_archive_section'),
      padding: isCompact ? TashilInsets.allLg : TashilInsets.allXl,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: TashilSpacing.sm,
            runSpacing: TashilSpacing.sm,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.inventory_2_rounded,
                      color: colorScheme.onSurfaceVariant),
                  const SizedBox(width: TashilSpacing.sm),
                  Flexible(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('أرشيف الملفات المرفوعة',
                            style: theme.textTheme.titleMedium),
                        const SizedBox(height: TashilSpacing.xs),
                        Text(
                          'كل ملفات الإكسيل وCSV اللي اترفعت متأرشفة هنا (مبيعات، توريد، وماستر المنتجات) وتقدر تحمّلها في أي وقت',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              Wrap(
                spacing: TashilSpacing.sm,
                runSpacing: TashilSpacing.sm,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  TashilStatusTag(
                    label: countSheets(totalAllChains),
                    dense: false,
                  ),
                  TashilButtonGroup(
                    items: [
                      TashilButtonItem(
                        label: 'تحديث',
                        icon: Icons.refresh_rounded,
                        kind: TashilButtonKind.tonal,
                        onPressed: _isLoadingArchive ? null : _loadArchive,
                      ),
                    ],
                  ),
                ],
              ),
            ],
          ),
          TashilGap.lg,
          LayoutBuilder(
            builder: (context, constraints) {
              final columns = constraints.maxWidth >= 960
                  ? 4
                  : (constraints.maxWidth >= 580 ? 2 : 1);
              return M3EqualHeightGrid(
                key: const ValueKey('kpi_cards_row'),
                columns: columns,
                spacing: TashilSpacing.lg,
                runSpacing: TashilSpacing.lg,
                children: [
                  TashilKpiCard(
                    key: const ValueKey('kpi_card_Files'),
                    valueKey: const ValueKey('kpi_value_Files'),
                    title: 'إجمالي الملفات',
                    value: CurrencyFormatter.formatNumber(totalAllChains),
                    detail: countFiles(totalAllChains),
                    icon: Icons.inventory_2_rounded,
                  ),
                  TashilKpiCard(
                    key: const ValueKey('kpi_card_Chains'),
                    valueKey: const ValueKey('kpi_value_Chains'),
                    title: 'السلاسل',
                    value: CurrencyFormatter.formatNumber(chainCount),
                    detail: countRegisteredChains(chainCount),
                    icon: Icons.storefront_rounded,
                  ),
                  TashilKpiCard(
                    key: const ValueKey('kpi_card_Records'),
                    valueKey: const ValueKey('kpi_value_Records'),
                    title: 'إجمالي السجلات',
                    value: recordsValue,
                    detail: recordsSubtitle,
                    icon: Icons.fact_check_rounded,
                  ),
                  TashilKpiCard(
                    key: const ValueKey('kpi_card_Revenue'),
                    valueKey: const ValueKey('kpi_value_Revenue'),
                    title: 'إجمالي المبيعات',
                    value: revenueValue,
                    detail: revenueSubtitle,
                    icon: Icons.payments_rounded,
                  ),
                ],
              );
            },
          ),
          TashilGap.lg,
          _contextFilterRow(
            theme,
            label: 'السلسلة',
            control: KeyedSubtree(
              key: const ValueKey('archive_chain_tabs'),
              child: TashilFilterChipGroup<String>(
                singleSelect: true,
                selected: {selectedChain},
                options: [
                  TashilChipOption<String>('all', 'الكل ($totalAllChains)'),
                  for (final code in chainKeys)
                    TashilChipOption<String>(
                      code,
                      '${_getShortChainTabLabel(code)} (${_archiveChainCounts[code.toLowerCase()] ?? 0})',
                    ),
                ],
                onChanged: (val) {
                  setState(() => _archiveChainFilter = val.first);
                  _loadArchive();
                },
              ),
            ),
          ),
          TashilGap.md,
          _contextFilterRow(
            theme,
            label: 'السنة',
            control: KeyedSubtree(
              key: const ValueKey('archive_year_filter_dropdown'),
              child: TashilFilterChipGroup<String>(
                singleSelect: true,
                selected: {_archiveYearFilter},
                options: [
                  const TashilChipOption<String>('all', 'كل السنوات'),
                  for (final y in years) TashilChipOption<String>('$y', '$y'),
                ],
                onChanged: (val) {
                  setState(() => _archiveYearFilter = val.first);
                  _loadArchive();
                },
              ),
            ),
          ),
          TashilGap.md,
          TashilSearchField(
            key: const ValueKey('archive_search_field'),
            controller: _archiveSearchController,
            hintText: 'ابحث باسم الملف أو السلسلة (مثال: 40-Adco أو Book1)',
            onDebouncedChanged: (v) {
              if (v == _archiveSearchQuery) return;
              setState(() => _archiveSearchQuery = v);
              _loadArchive();
            },
          ),
          TashilGap.lg,
          if (_archiveLoadFailed)
            Padding(
              key: const Key('archive_load_failed'),
              padding: const EdgeInsets.all(TashilSpacing.xl),
              child: TashilErrorState(
                title: 'تعذر تحميل الأرشيف',
                message: 'الاتصال ضعيف أو السيرفر مشغول. جرّب تاني بعد شوية.',
                onRetry: _loadArchive,
              ),
            )
          else if (isCompact && !_isLoadingArchive && hasArchiveRows)
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final file in _archivedFiles)
                  _buildCompactArchiveCard(file, colorScheme, theme),
              ],
            )
          else
            TashilDataTable(
              key: const ValueKey('upload_archive_files_table'),
              isLoading: _isLoadingArchive,
              emptyState: const TashilEmptyState(
                icon: Icons.folder_off_rounded,
                title: 'مفيش ملفات مؤرشفة مطابقة للفلتر',
              ),
              columns: [
                TashilTableCells.column('الملف'),
                TashilTableCells.column('النوع'),
                TashilTableCells.column('السلسلة'),
                TashilTableCells.column('الفترة'),
                TashilTableCells.column('الفروع', numeric: true),
                TashilTableCells.column('السجلات', numeric: true),
                TashilTableCells.column('المبيعات'),
                TashilTableCells.column('تاريخ الرفع'),
                TashilTableCells.column('الإجراءات'),
              ],
              rows: [
                for (final file in _archivedFiles)
                  _buildArchiveDataRow(file, colorScheme, theme),
              ],
            ),
        ],
      ),
    );
  }

  static String _periodText(ArchivedExcelFileModel file) {
    final range = file.periodRangeText;
    if (range != null) return range;
    return file.targetMonth.isNotEmpty && file.targetMonth != 'auto'
        ? '${file.targetMonth} / ${file.targetYear}'
        : 'سنة ${file.targetYear}';
  }

  static TashilStatusTone _archiveKindTone(ArchivedExcelFileModel file) {
    switch (file.fileType.toLowerCase()) {
      case 'sell_in':
        return TashilStatusTone.success;
      case 'product_master':
        return TashilStatusTone.neutral;
      default:
        return TashilStatusTone.info;
    }
  }

  Widget _archiveKindTag(ArchivedExcelFileModel file) => TashilStatusTag(
        key: ValueKey('archive_kind_${file.id}'),
        label: UploadPortalScreen.archiveKindLabel(file),
        tone: _archiveKindTone(file),
      );

  Widget _archiveChainLabel(
      ArchivedExcelFileModel file, ThemeData theme, TextAlign align) {
    return Text(
      file.chainNameAr.isNotEmpty
          ? file.chainNameAr
          : file.retailChain.toUpperCase(),
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      textAlign: align,
      style: theme.textTheme.bodyMedium,
    );
  }

  Widget _buildCompactArchiveCard(
    ArchivedExcelFileModel file,
    ColorScheme colorScheme,
    ThemeData theme,
  ) {
    return Padding(
      padding: const EdgeInsets.only(bottom: TashilSpacing.sm),
      child: TashilCard.outlined(
        key: ValueKey('archive_file_card_${file.id}'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.description_rounded,
                    color: colorScheme.onSurfaceVariant),
                const SizedBox(width: TashilSpacing.sm),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Tooltip(
                        message: file.fileName,
                        child: Text(
                          file.fileName,
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.start,
                          style: theme.textTheme.titleSmall,
                        ),
                      ),
                      Text(
                        _formatFileSize(file.fileSizeBytes),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: TashilSpacing.sm),
            Wrap(
              spacing: TashilSpacing.sm,
              runSpacing: TashilSpacing.xs,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                _archiveKindTag(file),
                _archiveChainLabel(file, theme, TextAlign.start),
                Text(_periodText(file), style: theme.textTheme.bodySmall),
              ],
            ),
            const SizedBox(height: TashilSpacing.sm),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: _archiveActions(file),
            ),
          ],
        ),
      ),
    );
  }

  DataRow _buildArchiveDataRow(
    ArchivedExcelFileModel file,
    ColorScheme colorScheme,
    ThemeData theme,
  ) {
    final dateLines = _archiveDateLines(file);
    return DataRow(
      cells: [
        DataCell(
          KeyedSubtree(
            key: ValueKey('archive_file_card_${file.id}'),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 240.0),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.description_rounded,
                      color: colorScheme.onSurfaceVariant),
                  const SizedBox(width: TashilSpacing.sm),
                  Flexible(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Tooltip(
                          message: file.fileName,
                          child: Text(
                            file.fileName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.start,
                            style: theme.textTheme.bodyMedium
                                ?.copyWith(fontWeight: FontWeight.w600),
                          ),
                        ),
                        Text(
                          _formatFileSize(file.fileSizeBytes),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.start,
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        DataCell(_archiveKindTag(file)),
        DataCell(_archiveChainLabel(file, theme, TextAlign.center)),
        DataCell(_archiveCenteredText(_periodText(file), theme)),
        DataCell(_archiveMetricCell(
          theme,
          key: ValueKey('file_branches_${file.id}'),
          value: UploadPortalScreen.archiveBranchesLabel(file),
        )),
        DataCell(_archiveMetricCell(
          theme,
          key: ValueKey('file_rows_${file.id}'),
          value: UploadPortalScreen.archiveRowsLabel(file),
        )),
        DataCell(_archiveMetricCell(
          theme,
          key: ValueKey('file_revenue_${file.id}'),
          value: UploadPortalScreen.archiveRevenueLabel(file),
          color: colorScheme.primary,
        )),
        DataCell(
          KeyedSubtree(
            key: ValueKey('archive_date_${file.id}'),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                for (final line in dateLines)
                  Text(
                    line,
                    maxLines: 1,
                    overflow: TextOverflow.visible,
                    softWrap: false,
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
          ),
        ),
        DataCell(_archiveActions(file)),
      ],
    );
  }

  static Widget _archiveMetricCell(
    ThemeData theme, {
    Key? key,
    required String? value,
    Color? color,
  }) {
    if (value == null) {
      return Tooltip(
        message: UploadPortalScreen.archiveMissingMetricNote,
        child: Text(
          '—',
          key: key,
          maxLines: 1,
          textAlign: TextAlign.center,
          style: theme.textTheme.bodyMedium,
        ),
      );
    }
    return _archiveCenteredText(value, theme, key: key, color: color);
  }

  static Widget _archiveCenteredText(
    String text,
    ThemeData theme, {
    Key? key,
    Color? color,
  }) {
    return Text(
      text,
      key: key,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      textAlign: TextAlign.center,
      style: theme.textTheme.bodyMedium?.copyWith(color: color),
    );
  }

  Widget _archiveActions(ArchivedExcelFileModel file) {
    final busy =
        _downloadingArchiveId == file.id || _deletingArchiveId == file.id;
    return KeyedSubtree(
      key: ValueKey('archive_action_group_${file.id}'),
      child: TashilButtonGroup(
        size: TashilButtonSize.xs,
        items: [
          TashilButtonItem(
            label: 'تحميل',
            icon: Icons.download_rounded,
            kind: TashilButtonKind.outlined,
            isLoading: _downloadingArchiveId == file.id,
            onPressed: busy ? null : () => _handleDownloadArchivedFile(file),
          ),
          TashilButtonItem(
            label: 'حذف',
            icon: Icons.delete_rounded,
            kind: TashilButtonKind.danger,
            isLoading: _deletingArchiveId == file.id,
            semanticsIdentifier: file.id.isNotEmpty && file.fileName.isNotEmpty
                ? TestIds.fileDelete(
                    archiveId: file.id, fileName: file.fileName)
                : null,
            onPressed: busy ? null : () => _handleDeleteArchivedFile(file),
          ),
        ],
      ),
    );
  }

  /// Uploaded timestamp, plus last-import date on its own lines so neither
  /// is ellipsised. At most 3 lines.
  static List<String> _archiveDateLines(ArchivedExcelFileModel file) {
    final uploaded = _formatArchiveDateTime(file.uploadedAt);
    if (file.lastIngestedAt.isNotEmpty &&
        file.lastIngestedAt != file.uploadedAt) {
      return [
        uploaded,
        'آخر استيراد',
        _formatArchiveDateTime(file.lastIngestedAt),
      ];
    }
    return [uploaded];
  }

  static String _formatFileSize(int bytes) {
    if (bytes <= 0) return '0 KB';
    if (bytes < 1024) return '$bytes B';
    final kb = bytes / 1024.0;
    if (kb < 1024.0) return '${kb.toStringAsFixed(1)} KB';
    final mb = kb / 1024.0;
    return '${mb.toStringAsFixed(2)} MB';
  }

  static String _formatArchiveDateTime(String iso) =>
      UploadPortalScreen.formatArchiveDateTime(iso);
}
