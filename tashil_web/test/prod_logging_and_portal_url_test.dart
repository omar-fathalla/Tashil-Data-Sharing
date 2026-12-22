// TDS-37: production builds silence debugPrint / [ApiClient] console logs and
// never fall back to http://localhost:3000 when generating portal links.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_web/core/network/api_client.dart';

void main() {
  group('ApiClient.buildPortalUrl / resolvePortalOrigin', () {
    test('uses canonical production origin when baseUri is not HTTP(S)', () {
      expect(
        ApiClient.buildPortalUrl('adeco', baseUri: Uri.parse('file:///app/index.html')),
        'https://www.data.sw-point.com/#/portal/adeco',
      );
      expect(
        ApiClient.buildPortalUrl('pepsi', baseUri: Uri()),
        'https://www.data.sw-point.com/#/portal/pepsi',
      );
      // In VM tests Uri.base is a file:// URI -> must never produce localhost:3000.
      expect(ApiClient.buildPortalUrl('juhayna'), isNot(contains('localhost:3000')));
      expect(
        ApiClient.buildPortalUrl('juhayna'),
        'https://www.data.sw-point.com/#/portal/juhayna',
      );
    });

    test('preserves a valid HTTP(S) browser origin', () {
      expect(
        ApiClient.buildPortalUrl(
          'adeco',
          baseUri: Uri.parse('https://www.data.sw-point.com/admin'),
        ),
        'https://www.data.sw-point.com/#/portal/adeco',
      );
      expect(
        ApiClient.buildPortalUrl(
          'adeco',
          baseUri: Uri.parse('http://localhost:54321/admin'),
        ),
        'http://localhost:54321/#/portal/adeco',
      );
    });

    test('no localhost:3000 fallback remains in tashil_web/lib', () {
      final libDir = Directory('lib');
      for (final entity in libDir.listSync(recursive: true)) {
        if (entity is File && entity.path.endsWith('.dart')) {
          expect(
            entity.readAsStringSync(),
            isNot(contains('localhost:3000')),
            reason: 'found localhost:3000 in ${entity.path}',
          );
        }
      }
    });
  });

  group('Production debugPrint gating', () {
    test('main.dart silences debugPrint in kReleaseMode', () {
      final src = File('lib/main.dart').readAsStringSync();
      expect(src, contains('if (kReleaseMode)'));
      expect(src, contains('debugPrint = (String? message, {int? wrapWidth}) {};'));
    });

    test('api_client.dart routes all debugPrint calls through kDebugMode-guarded _debugLog', () {
      final src = File('lib/core/network/api_client.dart').readAsStringSync();
      final rawCalls = RegExp(r'\bdebugPrint\(').allMatches(src).length;
      expect(rawCalls, 1, reason: 'only _debugLog itself should call debugPrint');
    });
  });
}
