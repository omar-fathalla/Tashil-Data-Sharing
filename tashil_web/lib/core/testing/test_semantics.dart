import 'package:flutter/material.dart';

/// Stable automation identifiers for Flutter web Semantics
/// (`flt-semantics-identifier` / accessible name via [label]).
///
/// Naming scheme (kebab-case):
/// - Auth: `login-*`, `logout`
/// - Nav: `nav-<area>`
/// - Sell-Out / Sell-In upload: `sellout-*` / `sellin-*`
/// - File list: `uploaded-files-*`, `file-row-<archiveId>-<name>`,
///   `file-delete-<archiveId>-<name>`
/// - Dialogs: `delete-confirm`, `delete-cancel`
/// - Feedback: `snackbar-error`, `snackbar-success`, `snackbar-message`
///
/// See `docs/SEMANTICS_TEST_IDS.md` in the repo root.
class TestIds {
  TestIds._();

  static const loginEmail = 'login-email';
  static const loginPassword = 'login-password';
  static const loginSubmit = 'login-submit';
  static const logout = 'logout';

  static const navSellOut = 'nav-sell-out';
  static const navSellIn = 'nav-sell-in';
  static const navReturns = 'nav-returns';
  static const navCompare = 'nav-compare';
  static const navPricing = 'nav-pricing';

  static const selloutUploadButton = 'sellout-upload-button';
  static const sellinUploadButton = 'sellin-upload-button';
  static const uploadChooseFile = 'upload-choose-file';

  /// Sell-Out explorer «المستهدفات» tab.
  static const selloutTargetsTab = 'sellout-targets-tab';

  /// Sell-Out Targets toolbar (Add + Export only after redesign; upload/template hidden).
  static const selloutTargetsAdd = 'sellout-targets-add';
  static const selloutTargetsExport = 'sellout-targets-export';

  /// Sell-Out target detail page back control.
  static const selloutTargetDetailBack = 'sellout-target-detail-back';

  /// DOM id / data-testid of the persistent hidden `<input type="file">`
  /// (`#tashil-file-input`). Prefer Playwright `setInputFiles` on this node.
  static const fileInput = 'tashil-file-input';

  /// Confirm / cancel for Sell-Out staged preview commit dialog.
  static const uploadCommitConfirm = 'upload-commit-confirm';
  static const uploadCommitCancel = 'upload-commit-cancel';

  static const selloutUploadedFiles = 'sellout-uploaded-files';
  static const sellinUploadedFiles = 'sellin-uploaded-files';
  static const uploadedFilesList = 'uploaded-files-list';

  static const deleteConfirm = 'delete-confirm';
  static const deleteCancel = 'delete-cancel';

  /// OOS data chat (`/{tenant}/ask-data`).
  static const oosChatInput = 'oos-chat-input';
  static const oosChatSend = 'oos-chat-send';
  static const oosChatSavedToggle = 'oos-chat-saved-toggle';
  static const oosChatSave = 'oos-chat-save';

  /// Compare (`/{tenant}/compare`): Adeco unit-price index against competitors.
  static const compareRefresh = 'compare-refresh';
  static const compareExport = 'compare-export';
  static const compareClearFilters = 'compare-clear-filters';
  static const compareFilterChain = 'compare-filter-chain';
  static const compareFilterBranch = 'compare-filter-branch';
  static const compareBranchOnly = 'compare-branch-only';
  static const compareFilterYear = 'compare-filter-year';
  static const compareFilterMonth = 'compare-filter-month';
  static const compareFilterCategory = 'compare-filter-category';
  static const compareSearch = 'compare-search';
  static const compareScopeBanner = 'compare-scope-banner';
  static const compareKpiIndex = 'compare-kpi-index';
  static const compareKpiCoverage = 'compare-kpi-coverage';
  static const compareKpiPosition = 'compare-kpi-position';
  static const compareKpiLeader = 'compare-kpi-leader';
  static const compareKpiShare = 'compare-kpi-share';
  static const compareTabIndex = 'compare-tab-index';
  static const compareTabLadder = 'compare-tab-ladder';
  static const compareTabOffers = 'compare-tab-offers';
  static const compareTabQuality = 'compare-tab-quality';
  static const compareTabAi = 'compare-tab-ai';
  static const compareAiRunBatch = 'compare-ai-run-batch';
  static const compareAiGenerateAll = 'compare-ai-generate-all';
  static const compareAiStop = 'compare-ai-stop';
  static const compareAiPagePrev = 'compare-ai-page-prev';
  static const compareAiPageNext = 'compare-ai-page-next';
  static const compareOverrideSave = 'compare-override-save';

  static const comparePanelExport = 'compare-panel-export';
  static const comparePanelClose = 'compare-panel-close';
  static const comparePanelHeadToHead = 'compare-panel-head-to-head';
  static const comparePanelCoverage = 'compare-panel-coverage';

  /// The inline SKU panel under a table row: `compare-panel-<barcode>`.
  static String comparePanel(String barcode) => 'compare-panel-${fileToken(barcode)}';

  /// Brand header row in the panel's competitor table: `compare-brand-<brand>`.
  static String compareBrand(String brand) => 'compare-brand-${fileToken(brand)}';

  /// Expands / collapses the SKU panel: `compare-sku-<barcode>`.
  static String compareSku(String barcode) => 'compare-sku-${fileToken(barcode)}';

  /// The ⋮ menu of a competitor row in the SKU panel (`menu` opens it); its items pin / exclude / clear the
  /// competitor (`chart` adds it to the price chart): `compare-peer-<action>-<barcode>`.
  static String comparePeerAction(String action, String barcode) => 'compare-peer-$action-${fileToken(barcode)}';

  /// AI suggestion actions: `compare-ai-<approve|reject|approve-all>-<id or own barcode>`.
  static String compareAiAction(String action, String id) => 'compare-ai-$action-${fileToken(id)}';

  /// Opens the pack-size form for a barcode: `compare-override-<barcode>`.
  static String compareOverride(String barcode) => 'compare-override-${fileToken(barcode)}';

  static const snackbarError = 'snackbar-error';
  static const snackbarSuccess = 'snackbar-success';
  static const snackbarMessage = 'snackbar-message';

  /// Stable catalog of page-level ids (excludes dynamic `file-row-*` /
  /// `file-delete-*`). Useful for smoke coverage lists.
  static const List<String> loginPageIds = [
    loginEmail,
    loginPassword,
    loginSubmit,
  ];

  static const List<String> keyCatalogIds = [
    loginEmail,
    loginPassword,
    loginSubmit,
    logout,
    navSellOut,
    navSellIn,
    navReturns,
    selloutUploadButton,
    sellinUploadButton,
    uploadChooseFile,
    selloutTargetsTab,
    selloutTargetsAdd,
    selloutTargetsExport,
    selloutTargetDetailBack,
    uploadCommitConfirm,
    uploadCommitCancel,
    selloutUploadedFiles,
    sellinUploadedFiles,
    uploadedFilesList,
    deleteConfirm,
    deleteCancel,
    snackbarError,
    snackbarSuccess,
    snackbarMessage,
  ];

  /// Nav destination id for shell index, or null when uninstrumented.
  static String? navIdForIndex(int index) {
    switch (index) {
      case 1:
        return navSellOut;
      case 2:
        return navSellIn;
      case 3:
        return navReturns;
      case 6:
        return navPricing;
      case 7:
        return navCompare;
      default:
        return null;
    }
  }

  /// Sanitizes a file name or archive id token for use in dynamic ids.
  static String fileToken(String value) {
    final token = value
        .trim()
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9._-]+'), '-')
        .replaceAll(RegExp(r'-{2,}'), '-')
        .replaceAll(RegExp(r'^-+|-+$'), '');
    return token.isEmpty ? 'unnamed' : token;
  }

  /// Unique row id: includes archive id so identical file names do not collide.
  static String fileRow({
    required String archiveId,
    required String fileName,
  }) =>
      'file-row-${fileToken(archiveId)}-${fileToken(fileName)}';

  /// Unique delete-action id for an archive row.
  /// Pattern: `file-delete-<archiveId>-<slugified-filename>`.
  static String fileDelete({
    required String archiveId,
    required String fileName,
  }) =>
      'file-delete-${fileToken(archiveId)}-${fileToken(fileName)}';
}

/// Thin wrapper that attaches a stable [identifier] (and optional [label])
/// for web automation without changing visual layout.
///
/// For tappable controls prefer [TestSemantics.button]: it sets `button: true`,
/// wires [onTap] (so Flutter web emits `role="button"` with a real click
/// handler), uses a semantics [container] boundary, and excludes child
/// semantics so DataTable cells cannot absorb the node into `role="cell"`.
class TestSemantics extends StatelessWidget {
  final String identifier;
  final String? label;
  final bool button;
  final bool textField;
  final bool container;
  final bool excludeSemantics;
  final bool enabled;
  final VoidCallback? onTap;
  final Widget child;

  const TestSemantics({
    super.key,
    required this.identifier,
    required this.child,
    this.label,
    this.button = false,
    this.textField = false,
    this.container = false,
    this.excludeSemantics = false,
    this.enabled = true,
    this.onTap,
  });

  /// Interactive control for Playwright / screen readers.
  ///
  /// Always pass [onPressed] so the semantics node owns the tap action
  /// (required for web `flt-semantics` to be clickable without falling
  /// through to `flutter-view`).
  const TestSemantics.button({
    super.key,
    required this.identifier,
    required this.label,
    required VoidCallback? onPressed,
    required this.child,
    bool excludeChildSemantics = true,
  })  : button = true,
        textField = false,
        container = true,
        excludeSemantics = excludeChildSemantics,
        enabled = onPressed != null,
        onTap = onPressed;

  /// Text field that owns focus via [onFocus] so Playwright
  /// `locator.click()` hits a real semantics action (not flutter-view).
  const TestSemantics.textField({
    super.key,
    required this.identifier,
    required this.label,
    required VoidCallback onFocus,
    required this.child,
    bool excludeChildSemantics = true,
  })  : button = false,
        textField = true,
        container = true,
        excludeSemantics = excludeChildSemantics,
        enabled = true,
        onTap = onFocus;

  /// Single interactive nav face — callers must attach this to exactly one
  /// child per destination (e.g. only `label` or only `icon`, never both
  /// `icon` + `selectedIcon` + `label`).
  const TestSemantics.navTarget({
    super.key,
    required this.identifier,
    required this.label,
    required this.child,
  })  : button = true,
        textField = false,
        container = true,
        excludeSemantics = false,
        enabled = true,
        onTap = null;

  @override
  Widget build(BuildContext context) {
    // Interactive nodes without an owned action get absorbed (e.g. DataTable
    // role=cell) or fall through to flutter-view on web.
    final ownsAction = onTap != null && (button || textField);
    final effectiveContainer = container || ownsAction;
    final effectiveExclude = excludeSemantics || ownsAction;

    return Semantics(
      identifier: identifier,
      label: label,
      button: button,
      textField: textField,
      container: effectiveContainer,
      excludeSemantics: effectiveExclude,
      enabled: enabled,
      onTap: onTap,
      child: child,
    );
  }
}
