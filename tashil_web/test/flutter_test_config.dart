import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
// ignore: implementation_imports
import 'package:google_fonts/src/google_fonts_base.dart' as google_fonts_base;
import 'package:tashil_web/core/data/available_years.dart';
import 'package:tashil_web/core/network/api_client.dart';
import 'package:tashil_web/core/network/backend_http.dart';

import 'helpers/api_mock_fallbacks.dart';

/// Every test starts with an empty HTTP stale-while-revalidate cache, so cached
/// responses from one test's mock server never leak into another.
/// The year filters are data driven; tests get a fixed list (as if the server reported data for
/// 2024-2026) so they do not depend on the machine's clock.
/// The offline demo data behind `allowMockFallback` lives in
/// `helpers/api_mock_fallbacks.dart` and is only installed here, never in the app.
///
/// Cairo is bundled in `assets/fonts/cairo/` for the web build. Widget tests
/// keep resolving the theme font exactly as before (no glyph data, so text is
/// measured with the test font and the fit/snapshot expectations stay valid);
/// tests that need real Cairo metrics load it explicitly via
/// `test/support/real_fonts.dart`. `bundled_cairo_test.dart` re-enables the
/// real manifest to prove the bundle itself works.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  google_fonts_base.assetManifest = _NoBundledFonts();
  ApiClient.mockFallbacks = const TestApiMockFallbacks();
  setUp(BackendHttp.cache.clear);
  setUp(() => AvailableYears.setForTest(
      const YearOptions(years: [2026, 2025, 2024], defaultYear: 2026)));
  await testMain();
}

class _NoBundledFonts implements AssetManifest {
  @override
  List<String> listAssets() => const <String>[];

  @override
  List<AssetMetadata>? getAssetVariants(String key) => null;
}
