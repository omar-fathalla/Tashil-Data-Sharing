// TDS-35: seeded client/demo data is stripped from release web bundles via
// compile-time constant folding (`kReleaseMode && kIsWeb`), while dev and VM
// tests that rely on the seeded fixtures continue to work.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_web/core/network/api_client.dart';

void main() {
  test('VM/test builds still have seeded tenants available for widget tests', () {
    final adeco = ApiClient.getTenantProfileBySlug('adeco');
    expect(adeco.slug, 'adeco');
    expect(adeco.adminEmail, isNotEmpty);
  });

  test('release web compile-time guard gates all seeded fixtures in api_client.dart', () {
    final src = File('lib/core/network/api_client.dart').readAsStringSync();
    expect(
      src,
      contains('static const bool _stripProdWebSeedData = kReleaseMode && kIsWeb;'),
    );
    // All 5 seeded blocks check _stripProdWebSeedData.
    expect(
      RegExp(r'_stripProdWebSeedData').allMatches(src).length,
      greaterThanOrEqualTo(6),
    );
  });

  test('upload_portal_screen.dart search hint does not leak real client filenames', () {
    final src = File(
      'lib/features/data_ingestion/presentation/screens/upload_portal_screen.dart',
    ).readAsStringSync();
    expect(src, isNot(contains('40-Adco')));
  });
}
