// TDS-33: hosted web builds route API calls via same-origin /api/**; dev/test/native
// overrides still work cleanly.
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_web/core/network/api_endpoints.dart';

void main() {
  group('ApiEndpoints.resolveBaseUrl', () {
    test('hosted web uses the page origin (same-origin /api/** rewrite)', () {
      expect(
        ApiEndpoints.resolveBaseUrl(
          envUrl: '',
          inTestZone: false,
          isWeb: true,
          webBaseUri: Uri.parse('https://www.data.sw-point.com/adeco?tab=1'),
        ),
        'https://www.data.sw-point.com',
      );
      expect(
        ApiEndpoints.resolveBaseUrl(
          envUrl: '',
          inTestZone: false,
          isWeb: true,
          webBaseUri: Uri.parse('https://tashil-data-sharing.web.app/admin'),
        ),
        'https://tashil-data-sharing.web.app',
      );
    });

    test('explicit BACKEND_URL override wins everywhere and trims trailing slash', () {
      expect(
        ApiEndpoints.resolveBaseUrl(
          envUrl: 'http://localhost:8080/',
          inTestZone: false,
          isWeb: true,
          webBaseUri: Uri.parse('https://www.data.sw-point.com/'),
        ),
        'http://localhost:8080',
      );
    });

    test('test zone defaults to http://localhost:8080', () {
      expect(
        ApiEndpoints.resolveBaseUrl(
          envUrl: '',
          inTestZone: true,
          isWeb: true,
          webBaseUri: Uri.parse('https://www.data.sw-point.com/'),
        ),
        'http://localhost:8080',
      );
      expect(ApiEndpoints.baseUrl, 'http://localhost:8080');
    });

    test('local web dev hosts and native builds fall back to cloudBackendUrl', () {
      for (final local in [
        'http://localhost:3000/adeco',
        'http://127.0.0.1:4173/',
        'http://[::1]:3000/',
      ]) {
        expect(
          ApiEndpoints.resolveBaseUrl(
            envUrl: '',
            inTestZone: false,
            isWeb: true,
            webBaseUri: Uri.parse(local),
          ),
          ApiEndpoints.cloudBackendUrl,
          reason: local,
        );
      }

      expect(
        ApiEndpoints.resolveBaseUrl(
          envUrl: '',
          inTestZone: false,
          isWeb: false,
          webBaseUri: null,
        ),
        ApiEndpoints.cloudBackendUrl,
      );
    });

    test('health endpoint lives under /api/v1/health so Hosting rewrite matches it', () {
      expect(ApiEndpoints.health, endsWith('/api/v1/health'));
    });
  });
}
