import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb, visibleForTesting;

class ApiEndpoints {
  ApiEndpoints._();

  /// Unified Cloud Run production backend URL, used by native/mobile builds and
  /// local `flutter run` dev servers when no `BACKEND_URL` override is given.
  static const String cloudBackendUrl =
      'https://tashil-backend-564362209163.europe-west1.run.app';

  /// Resolves the API origin for the current runtime (TDS-33).
  ///
  /// On hosted web builds (Firebase Hosting / custom domains), returns the
  /// page's own origin (e.g. `https://www.data.sw-point.com`) so all `/api/**`
  /// calls stay same-origin via the `firebase.json` Cloud Run rewrite.
  /// `BACKEND_URL` always wins as an explicit override, tests default to
  /// `http://localhost:8080`, and native or local dev hosts fall back to
  /// [cloudBackendUrl].
  @visibleForTesting
  static String resolveBaseUrl({
    required String envUrl,
    required bool inTestZone,
    required bool isWeb,
    Uri? webBaseUri,
  }) {
    final trimmedEnv = envUrl.trim();
    if (trimmedEnv.isNotEmpty) {
      return trimmedEnv.endsWith('/')
          ? trimmedEnv.substring(0, trimmedEnv.length - 1)
          : trimmedEnv;
    }
    if (inTestZone) {
      return 'http://localhost:8080';
    }
    if (isWeb &&
        webBaseUri != null &&
        (webBaseUri.scheme == 'https' || webBaseUri.scheme == 'http')) {
      final host = webBaseUri.host.toLowerCase();
      final isLocalDevHost = host.isEmpty ||
          host == 'localhost' ||
          host == '127.0.0.1' ||
          host == '::1';
      if (!isLocalDevHost) {
        return webBaseUri.origin;
      }
    }
    return cloudBackendUrl;
  }

  static String get baseUrl => resolveBaseUrl(
        envUrl: const String.fromEnvironment('BACKEND_URL'),
        inTestZone: Zone.current[#test.invoker] != null,
        isWeb: kIsWeb,
        webBaseUri: kIsWeb ? Uri.base : null,
      );

  // Use /api/v1/health so same-origin /api/** Hosting rewrites reach Cloud Run
  // (/livez is not under /api/**; /healthz is reserved by Cloud Run).
  static String get health => '$baseUrl/api/v1/health';
  static String get upload => '$baseUrl/api/v1/ingest/upload';
  static String get ingestPrecheck => '$baseUrl/api/v1/ingest/precheck';
  static String get ingestCommit => '$baseUrl/api/v1/ingest/commit';
  static String get ingestDiscard => '$baseUrl/api/v1/ingest/discard';
  static String get ingestArchive => '$baseUrl/api/v1/ingest/archive';
  static String ingestArchiveItem(String archiveId) =>
      '$baseUrl/api/v1/ingest/archive/${Uri.encodeComponent(archiveId)}';
  static String ingestArchiveDownload(String archiveId) =>
      '$baseUrl/api/v1/ingest/archive/${Uri.encodeComponent(archiveId)}/download';
  static String get clearData => '$baseUrl/api/v1/ingest/clear';
  static String get loadDefaultExcel => '$baseUrl/api/v1/ingest/load-default-excel';
  static String get loadSellInPlan => '$baseUrl/api/v1/ingest/load-sell-in-plan';
  static String get executiveSummary => '$baseUrl/api/v1/analytics/executive-summary';
  static String get records => '$baseUrl/api/v1/analytics/records';
  static String get recordsExport => '$baseUrl/api/v1/analytics/records/export';
  static String get sellInRecords => '$baseUrl/api/v1/analytics/sell-in-records';
  static String get sellInMonthly => '$baseUrl/api/v1/analytics/sell-in-monthly';
  /// Compare: Adeco price per kg / L against equivalent-size competitors (unit-price index).
  static String get competitiveUnitIndex => '$baseUrl/api/v1/analytics/competitive-unit-index';
  static String competitiveUnitIndexSku(String barcode) =>
      '$baseUrl/api/v1/analytics/competitive-unit-index/sku/${Uri.encodeComponent(barcode)}';
  static String get sellInReturns => '$baseUrl/api/v1/analytics/sell-in-returns';
  static String get targets => '$baseUrl/api/v1/analytics/targets';
  static String get targetsUpload => '$baseUrl/api/v1/analytics/targets/upload';
  static String targetBreakdown(String id) =>
      '$baseUrl/api/v1/sellout/targets/${Uri.encodeComponent(id)}/breakdown';
  static String get shareTargetBaseline =>
      '$baseUrl/api/v1/sellout/share-target/baseline';
  static String get shareTargetPreview =>
      '$baseUrl/api/v1/sellout/share-target/preview';
  static String get shareTargetSave =>
      '$baseUrl/api/v1/sellout/share-target';
  static String get storeMatrix => '$baseUrl/api/v1/analytics/store-matrix';
  static String get storeMatrixMatchedMonths =>
      '$baseUrl/api/v1/analytics/store-matrix/matched-months';
  static String get pricingCompliance => '$baseUrl/api/v1/analytics/pricing-compliance';
  static String get cpfrDashboard => '$baseUrl/api/v1/analytics/cpfr';
  static String get oosMonitor => '$baseUrl/api/v1/analytics/oos-monitor';
  static String get oosChatAsk => '$baseUrl/api/v1/analytics/oos-chat/ask';
  static String get oosChatTools => '$baseUrl/api/v1/analytics/oos-chat/tools';
  static String get oosChatQuota => '$baseUrl/api/v1/analytics/oos-chat/quota';
  static String get oosChatReports =>
      '$baseUrl/api/v1/analytics/oos-chat/reports';
  static String oosChatReport(String id) =>
      '$baseUrl/api/v1/analytics/oos-chat/reports/${Uri.encodeComponent(id)}';
  static String oosChatReportRerun(String id) =>
      '$baseUrl/api/v1/analytics/oos-chat/reports/${Uri.encodeComponent(id)}/rerun';
  static String get analyticsAsk => '$baseUrl/api/v1/analytics/ask';
  static String get analyticsAskCapabilities => '$baseUrl/api/v1/analytics/ask/capabilities';
  static String get productMaster => '$baseUrl/api/v1/product-master';
  static String get productMasterItem => '$baseUrl/api/v1/product-master/item';
  static String get productMasterUpload => '$baseUrl/api/v1/product-master/upload';
  static String get productMasterChainDiscounts => '$baseUrl/api/v1/product-master/chain-discounts';
  static String get productMasterChains => '$baseUrl/api/v1/product-master/chains';
  static String get dataQualityIssues => '$baseUrl/api/v1/data-quality/issues';
  static String get dataQualitySummary => '$baseUrl/api/v1/data-quality/summary';
  static String get dataYears => '$baseUrl/api/v1/sell-in/years';
  static String get dataMonths => '$baseUrl/api/v1/sell-out/months';
  static String get customerRegistry => '$baseUrl/api/v1/customers/registry';
  static String get sellInAssistSuggestions => '$baseUrl/api/v1/sell-in/assist/suggestions';
  static String get sellInAssistSuggestLayout => '$baseUrl/api/v1/sell-in/assist/suggest-layout';
  static String get sellInAssistSuggestChains => '$baseUrl/api/v1/sell-in/assist/suggest-chains';
  static String get sellInAssistApprove => '$baseUrl/api/v1/sell-in/assist/approve';
  static String get sellInAssistReject => '$baseUrl/api/v1/sell-in/assist/reject';
  static String get sellInAssistMetrics => '$baseUrl/api/v1/sell-in/assist/metrics';
  static String get productMatch => '$baseUrl/api/v1/product-match';
  static String get productMatchEnqueue => '$baseUrl/api/v1/product-match/enqueue';
  static String get productMatchReview => '$baseUrl/api/v1/product-match/review';
  static String get productMatchDecide => '$baseUrl/api/v1/product-match/review/decide';
  static String get productMatchBulkDecide => '$baseUrl/api/v1/product-match/review/bulk-decide';
  static String get productMatchMetrics => '$baseUrl/api/v1/product-match/metrics';
  static String get stores => '$baseUrl/api/v1/stores';
  static String get tenants => '$baseUrl/api/v1/tenants';
  static String get batches => '$baseUrl/api/v1/batches';

  // Auth & Multi-tenant Routing Endpoints
  static String get authLogin => '$baseUrl/api/v1/auth/login';
  static String get authForgotPassword => '$baseUrl/api/v1/auth/forgot-password';
  static String get authResetPassword => '$baseUrl/api/v1/auth/reset-password';
  static String get authChangePassword => '$baseUrl/api/v1/auth/change-password';
  static String get sessionMe => '$baseUrl/api/v1/me';
  static String portalMeta(String slug) => '$baseUrl/api/v1/portal/$slug/meta';

  // Super Admin Provisioning & Security Audit Endpoints
  static String get adminTenants => '$baseUrl/api/v1/admin/tenants';
  static String adminResetPassword(String tenantId) => '$baseUrl/api/v1/admin/tenants/$tenantId/reset-password';
  static String get adminChains => '$baseUrl/api/v1/admin/chains';
  static String adminAiUsage({String? month, int recent = 50}) =>
      '$baseUrl/api/v1/admin/ai-usage?recent=$recent'
      '${month == null || month.isEmpty ? '' : '&month=${Uri.encodeQueryComponent(month)}'}';
  static String get auditLogs => '$baseUrl/api/v1/audit/logs';

  // Trade Marketing ROI (expenses persisted in Firestore, ROI from ingested sell-out/sell-in)
  static String get tradeMarketingExpenses => '$baseUrl/api/v1/trade-marketing/expenses';
  static String tradeMarketingExpense(String id) =>
      '$baseUrl/api/v1/trade-marketing/expenses/${Uri.encodeComponent(id)}';
  static String get tradeMarketingExpensesUpload => '$baseUrl/api/v1/trade-marketing/expenses/upload';
  static String get tradeMarketingRoi => '$baseUrl/api/v1/trade-marketing/roi';

  // Owner pins («ثبّت») and exclusions («استبعد») of competitor SKUs per Adeco SKU and chain
  static String get competitorMappings => '$baseUrl/api/v1/competitors/mappings';
  static String competitorMapping(String id) =>
      '$baseUrl/api/v1/competitors/mappings/${Uri.encodeComponent(id)}';

  // Pack sizes set by hand for barcodes whose name has no readable size
  static String get skuPackOverrides => '$baseUrl/api/v1/competitors/pack-overrides';
  static String skuPackOverride(String id) =>
      '$baseUrl/api/v1/competitors/pack-overrides/${Uri.encodeComponent(id)}';

  // AI competitor suggestions quarantine (pending never feeds Compare KPIs)
  static String get competitorSuggestions => '$baseUrl/api/v1/competitors/suggestions';
  static String get competitorSuggestionsRun =>
      '$baseUrl/api/v1/competitors/suggestions/run';
  static String get competitorSuggestionsApprove =>
      '$baseUrl/api/v1/competitors/suggestions/approve';
  static String get competitorSuggestionsReject =>
      '$baseUrl/api/v1/competitors/suggestions/reject';
}
