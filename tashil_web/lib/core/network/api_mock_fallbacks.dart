import 'api_client.dart';

/// Demo data an [ApiClient] may serve when the backend fails and
/// [ApiClient.allowMockFallback] is on. The app never installs one, so a failed
/// request always surfaces as [ServerConnectionException]; tests install theirs
/// through [ApiClient.mockFallbacks].
abstract class ApiMockFallbacks {
  ExecutiveKPIsModel executiveKpis(
    ApiClient api,
    String period, {
    String? startDate,
    String? endDate,
    String? chain,
  });

  List<SellOutRecordModel> records(
    ApiClient api, {
    String? chain,
    String? storeId,
    String? category,
    String? query,
    String? startDate,
    String? endDate,
  });

  List<OOSAlertModel> oosAlerts(ApiClient api);

  OOSMonitorResponseModel oosReport(ApiClient api, List<OOSAlertModel> alerts);

  List<StoreBenchmarkItem> storeMatrix(ApiClient api, {String? region, String? tier, String? chain, int? year});

  List<PricingComplianceItem> pricingCompliance(ApiClient api, {String? chain, String? category, bool? violationOnly});

  ProductMasterSummaryModel productMasterSeed(ApiClient api);
}
