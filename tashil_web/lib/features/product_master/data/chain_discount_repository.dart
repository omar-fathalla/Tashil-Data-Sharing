import 'dart:async';
import 'dart:convert';

import 'package:tashil_web/core/network/backend_http.dart';

import '../../../core/network/api_client.dart';
import '../../../core/network/api_endpoints.dart';

/// Default discounts used for every chain that has no saved profile (backend uses the same values).
const double kDefaultInvoiceDiscountPct = 10.0;
const double kDefaultAdditionalDiscountPct = 0.0;
const double kDefaultVatRatePct = 14.0;

/// One chain's terms (VAT, invoice discount, extra discount). Percentages are whole numbers (10 = 10%).
class ChainDiscountProfileModel {
  final String chain;
  final double invoiceDiscountPct;
  final double additionalDiscountPct;

  /// null = not set on the server (the Product Master column, then 14%, applies).
  final double? vatRatePct;
  final DateTime? updatedAt;
  final String updatedBy;

  const ChainDiscountProfileModel({
    required this.chain,
    required this.invoiceDiscountPct,
    required this.additionalDiscountPct,
    this.vatRatePct,
    this.updatedAt,
    this.updatedBy = '',
  });

  /// The VAT shown / applied for this chain.
  double get effectiveVatRatePct => vatRatePct ?? kDefaultVatRatePct;

  factory ChainDiscountProfileModel.fromJson(Map<String, dynamic> j) => ChainDiscountProfileModel(
        chain: (j['chain'] ?? '').toString(),
        invoiceDiscountPct: _toDouble(j['invoice_discount_pct']),
        additionalDiscountPct: _toDouble(j['additional_discount_pct']),
        vatRatePct: j['vat_rate_pct'] is num ? (j['vat_rate_pct'] as num).toDouble() : null,
        updatedAt: DateTime.tryParse((j['updated_at'] ?? '').toString()),
        updatedBy: (j['updated_by'] ?? '').toString(),
      );

  Map<String, dynamic> toJson() => {
        'chain': chain,
        'invoice_discount_pct': invoiceDiscountPct,
        'additional_discount_pct': additionalDiscountPct,
        if (vatRatePct != null) 'vat_rate_pct': vatRatePct,
      };

  /// Chain net cost per piece = K × (1 − invoice%) × (1 − additional%). [unitPrice] must be excl.
  /// VAT (K, «سعر العبوه غير شامل الضريبة»); the additional discount is an off-invoice rebate.
  double netUnitCost(double unitPrice) =>
      unitPrice * (1 - invoiceDiscountPct / 100) * (1 - additionalDiscountPct / 100);

  static String key(String chain) => chain.trim().toLowerCase();
}

/// True when both lists hold the same chains (by normalized key) with the same terms. Order,
/// `updated_at` and `updated_by` are ignored.
bool sameChainProfileTerms(List<ChainDiscountProfileModel> a, List<ChainDiscountProfileModel> b) {
  if (a.length != b.length) return false;
  final byKey = {for (final p in b) ChainDiscountProfileModel.key(p.chain): p};
  if (byKey.length != b.length) return false;
  bool near(double x, double y) => (x - y).abs() < 1e-9;
  for (final p in a) {
    final o = byKey[ChainDiscountProfileModel.key(p.chain)];
    if (o == null) return false;
    if (!near(p.invoiceDiscountPct, o.invoiceDiscountPct) ||
        !near(p.additionalDiscountPct, o.additionalDiscountPct)) {
      return false;
    }
    if ((p.vatRatePct == null) != (o.vatRatePct == null)) return false;
    if (p.vatRatePct != null && !near(p.vatRatePct!, o.vatRatePct!)) return false;
  }
  return true;
}

double _toDouble(dynamic v) => v is num ? v.toDouble() : double.tryParse('$v') ?? 0.0;

class ChainDiscountException implements Exception {
  final String message;
  const ChainDiscountException(this.message);
  @override
  String toString() => message;
}

/// The server refused the read (HTTP 403): chain terms carry cost data, so only
/// cost roles may see them. Retrying cannot help.
class ChainDiscountForbiddenException extends ChainDiscountException {
  const ChainDiscountForbiddenException()
      : super('إعدادات خصومات السلاسل متاحة لأدوار الإدارة فقط.');
}

/// The save request produced no answer and a follow-up read could not confirm the list either.
/// The server may or may not have stored it; the user can retry the save.
class ChainDiscountSaveUnverifiedException extends ChainDiscountException {
  const ChainDiscountSaveUnverifiedException([super.message = kChainDiscountSaveUnverifiedMessage]);
}

const String kChainDiscountSaveUnverifiedTitle = 'تعذّر التأكد من الحفظ';
const String kChainDiscountSaveUnverifiedMessage =
    'لم يصل تأكيد الحفظ من الخادم، وقد تكون التغييرات حُفظت. أعد المحاولة للتأكد.';

/// Soft success after a PUT that returned (or was verified). Apply to Sell-In
/// costs continues in the background — never a red error.
const String kChainDiscountSavedUpdatingMessage =
    'تم الحفظ — جاري تحديث التكاليف…';

/// Legacy live (v218) timeout copy. Must never appear when the list was actually
/// stored — the save path verifies via re-GET instead of throwing this.
const String kChainDiscountSaveTimeoutMessage =
    'انتهت مهلة حفظ إعدادات السلاسل. أعد المحاولة.';

const String kChainDiscountTimeoutMessage =
    'انتهت مهلة تحميل إعدادات السلاسل. تحقّق من الاتصال ثم أعد المحاولة.';
const String kChainDiscountConnectionMessage =
    'تعذّر الاتصال بالخادم لتحميل إعدادات السلاسل. أعد المحاولة بعد قليل.';

const String kKnownChainsTimeoutMessage =
    'انتهت مهلة تحميل السلاسل المعروفة. تحقّق من الاتصال ثم أعد المحاولة.';
const String kKnownChainsConnectionMessage =
    'تعذّر الاتصال بالخادم لتحميل السلاسل. أعد المحاولة بعد قليل.';
const String kKnownChainsFailedMessage =
    'تعذّر تحميل السلاسل المعروفة. أعد المحاولة.';
const String kKnownChainsEmptyMessage =
    'لا توجد سلاسل ببيانات مرفوعة حتى الآن. ارفع شيت Sell-In أو Sell-Out ثم أعد المحاولة.';
const String kKnownChainsAllAddedMessage =
    'كل السلاسل المعروفة مضافة بالفعل. عدّل السلسلة بالضغط على صفها في الجدول.';
const String kKnownChainsPickMessage = 'اختر سلسلة من القائمة';
const String kKnownChainsAlreadyAdded = 'مضافة بالفعل';

/// A chain the backend has already recognized in counted Sell-In / Sell-Out data.
/// [key] is the exact normalized value enrichment matches on (for example `fathalla`).
class KnownChain {
  final String key;
  final String displayName;
  final int rowCount;
  final int sellInRows;
  final int sellOutRows;
  final String lastDataDate;

  const KnownChain({
    required this.key,
    required this.displayName,
    this.rowCount = 0,
    this.sellInRows = 0,
    this.sellOutRows = 0,
    this.lastDataDate = '',
  });

  factory KnownChain.fromJson(Map<String, dynamic> j) {
    final key = (j['key'] ?? j['name'] ?? '').toString().trim();
    final display = (j['display_name'] ?? '').toString().trim();
    return KnownChain(
      key: key,
      displayName: display.isEmpty ? key : display,
      rowCount: j['row_count'] is num ? (j['row_count'] as num).toInt() : 0,
      sellInRows: j['sell_in_rows'] is num ? (j['sell_in_rows'] as num).toInt() : 0,
      sellOutRows: j['sell_out_rows'] is num ? (j['sell_out_rows'] as num).toInt() : 0,
      lastDataDate: (j['last_data_date'] ?? '').toString(),
    );
  }
}

/// User-facing Arabic text for a known-chains load failure (never a raw exception).
String friendlyKnownChainsError(Object error) {
  if (error is ChainDiscountException) return error.message;
  if (error is TimeoutException) return kKnownChainsTimeoutMessage;
  return kKnownChainsConnectionMessage;
}

/// User-facing Arabic text for a chain-terms load/save failure (never a raw exception).
String friendlyChainDiscountError(Object error) {
  if (error is ChainDiscountException) return error.message;
  if (error is TimeoutException) return kChainDiscountTimeoutMessage;
  return kChainDiscountConnectionMessage;
}

/// GET / PUT `/api/v1/product-master/chain-discounts` (per tenant, stored in Firestore).
class ChainDiscountRepository {
  final ApiClient api;
  ChainDiscountRepository(this.api);

  // Offline-only fallback: holds what the user entered in this session, never invented values.
  static final Map<String, List<ChainDiscountProfileModel>> _offline = {};

  /// Client budget for GET; the backend bounds its own read well below this.
  static Duration loadTimeout = const Duration(seconds: 20);

  /// Client budget for PUT. The server answers once Firestore has the list; this leaves room for a
  /// cold instance or a slow store. On expiry the list is re-read to see whether it was saved.
  static Duration saveTimeout = const Duration(seconds: 45);

  Future<List<ChainDiscountProfileModel>> load() async {
    try {
      final res = await BackendHttp.get(
        Uri.parse(ApiEndpoints.productMasterChainDiscounts),
        headers: api.requestHeaders,
      ).timeout(loadTimeout);
      if (res.statusCode == 200) {
        return _parse(res.bodyBytes);
      }
      if (res.statusCode == 403) throw const ChainDiscountForbiddenException();
      if (!api.allowMockFallback) {
        throw ChainDiscountException(res.statusCode == 504
            ? kChainDiscountTimeoutMessage
            : 'تعذّر تحميل إعدادات السلاسل (HTTP ${res.statusCode}). أعد المحاولة.');
      }
    } on ChainDiscountException {
      rethrow;
    } catch (e) {
      if (!api.allowMockFallback) {
        throw ChainDiscountException(friendlyChainDiscountError(e));
      }
    }
    return List.of(_offline[api.tenantId] ?? const []);
  }

  /// Replaces the full list (add / edit / delete are all a new list).
  ///
  /// When the PUT gets no answer in time the server may still have stored the list, so it is read
  /// back: an identical list counts as saved; anything else throws
  /// [ChainDiscountSaveUnverifiedException].
  Future<List<ChainDiscountProfileModel>> save(List<ChainDiscountProfileModel> profiles) async {
    try {
      final res = await BackendHttp.put(
        Uri.parse(ApiEndpoints.productMasterChainDiscounts),
        headers: api.requestHeaders,
        body: jsonEncode({'profiles': profiles.map((p) => p.toJson()).toList()}),
      ).timeout(saveTimeout);
      if (res.statusCode == 200) {
        return _parse(res.bodyBytes);
      }
      String msg = 'تعذر حفظ خصومات السلاسل (HTTP ${res.statusCode})';
      try {
        final err = (jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>)['error'];
        if (err != null) msg = '$msg: $err';
      } catch (_) {}
      if (!api.allowMockFallback || res.statusCode == 400 || res.statusCode == 403) {
        throw ChainDiscountException(msg);
      }
    } on ChainDiscountException {
      rethrow;
    } on TimeoutException {
      // Live v218 threw [kChainDiscountSaveTimeoutMessage] here while Firestore
      // had already stored the list. Re-read instead: a matching list is success.
      final stored = await _readBack(profiles);
      if (stored != null) return stored;
      if (!api.allowMockFallback) throw const ChainDiscountSaveUnverifiedException();
    } catch (_) {
      if (!api.allowMockFallback) {
        throw const ChainDiscountException(
            'تعذّر الاتصال بالخادم لحفظ إعدادات السلاسل. أعد المحاولة.');
      }
    }
    _offline[api.tenantId] = List.of(profiles);
    return profiles;
  }

  /// Fresh GET (the read cache is dropped first so a stale copy cannot confirm or deny the save).
  /// Returns the stored list when it equals [sent], otherwise null (different, or unreadable).
  Future<List<ChainDiscountProfileModel>?> _readBack(List<ChainDiscountProfileModel> sent) async {
    try {
      BackendHttp.cache.invalidateAll();
      final res = await BackendHttp.get(
        Uri.parse(ApiEndpoints.productMasterChainDiscounts),
        headers: api.requestHeaders,
      ).timeout(loadTimeout);
      if (res.statusCode != 200) return null;
      final stored = _parse(res.bodyBytes);
      return sameChainProfileTerms(sent, stored) ? stored : null;
    } catch (_) {
      return null;
    }
  }

  /// Chains with counted Sell-In / Sell-Out data. Never invents a name when the call fails.
  Future<List<KnownChain>> loadKnownChains() async {
    try {
      final res = await BackendHttp.get(
        Uri.parse(ApiEndpoints.productMasterChains),
        headers: api.requestHeaders,
      ).timeout(loadTimeout);
      if (res.statusCode == 200) {
        return _parseChains(res.bodyBytes);
      }
      throw ChainDiscountException(res.statusCode == 504
          ? kKnownChainsTimeoutMessage
          : kKnownChainsFailedMessage);
    } on ChainDiscountException {
      rethrow;
    } catch (e) {
      throw ChainDiscountException(friendlyKnownChainsError(e));
    }
  }

  List<KnownChain> _parseChains(List<int> bytes) {
    final data = jsonDecode(utf8.decode(bytes));
    if (data is! Map) return const [];
    final list = (data['chains'] as List?) ?? const [];
    final out = <KnownChain>[];
    for (final item in list) {
      if (item is! Map) continue;
      final chain = KnownChain.fromJson(Map<String, dynamic>.from(item));
      if (chain.key.isNotEmpty) out.add(chain);
    }
    return out;
  }

  List<ChainDiscountProfileModel> _parse(List<int> bytes) {
    final data = jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
    final list = (data['profiles'] as List?) ?? const [];
    return list.whereType<Map<String, dynamic>>().map(ChainDiscountProfileModel.fromJson).toList();
  }
}
