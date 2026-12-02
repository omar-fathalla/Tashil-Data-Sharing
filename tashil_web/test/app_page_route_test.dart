import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_web/features/navigation/app_page_route.dart';

void main() {
  group('AppPageRoute', () {
    test('reads the page from a portal path', () {
      expect(AppPageRoute.pageSlugFromPath('/adeco/sell-in'), 'sell-in');
      expect(
          AppPageRoute.pageSlugFromPath('/portal/adeco/sell-out'), 'sell-out');
      expect(AppPageRoute.pageSlugFromPath('/ADECO/Sell-In/'), 'sell-in');
    });

    test('no page or unknown page falls back to Dashboard', () {
      expect(AppPageRoute.pageSlugFromPath('/adeco'), '');
      expect(AppPageRoute.pageSlugFromPath('/'), '');
      expect(AppPageRoute.pageSlugFromPath('/adeco/nope'), '');
      expect(AppPageRoute.indexForSlug(''), 0);
      expect(AppPageRoute.indexForSlug('nope'), 0);
    });

    test('index and slug round-trip for every page', () {
      for (var i = 1; i < AppPageRoute.pageSlugs.length; i++) {
        final path =
            AppPageRoute.pathFor('adeco', AppPageRoute.slugForIndex(i));
        expect(
            AppPageRoute.indexForSlug(AppPageRoute.pageSlugFromPath(path)), i);
      }
      expect(AppPageRoute.indexForSlug('sell-in'), 2);
      expect(AppPageRoute.pathFor('adeco', AppPageRoute.slugForIndex(0)),
          '/adeco');
      expect(AppPageRoute.pathFor('adeco', 'sell-in'), '/adeco/sell-in');
    });

    test('isBareRoot is only the site root entry', () {
      expect(AppPageRoute.isBareRoot('/'), isTrue);
      expect(AppPageRoute.isBareRoot('/adeco'), isFalse);
    });

    test('unknownPageSlugFromPath is null for Dashboard and known pages', () {
      expect(AppPageRoute.unknownPageSlugFromPath('/adeco'), isNull);
      expect(AppPageRoute.unknownPageSlugFromPath('/adeco/'), isNull);
      expect(AppPageRoute.unknownPageSlugFromPath('/'), isNull);
      expect(AppPageRoute.unknownPageSlugFromPath('/adeco/sell-in'), isNull);
      expect(AppPageRoute.unknownPageSlugFromPath('/portal/adeco/sell-out'),
          isNull);
      expect(AppPageRoute.unknownPageSlugFromPath('/admin'), isNull);
    });

    test('unknownPageSlugFromPath returns the bad segment', () {
      expect(AppPageRoute.unknownPageSlugFromPath('/adeco/nope'), 'nope');
      expect(
        AppPageRoute.unknownPageSlugFromPath(
            '/portal/adeco/this-page-does-not-exist'),
        'this-page-does-not-exist',
      );
      expect(AppPageRoute.unknownPageSlugFromPath('/ADECO/NoPe/'), 'nope');
    });

    test('slugToPreserveFromPath keeps unknown slugs and known pages', () {
      expect(AppPageRoute.slugToPreserveFromPath('/adeco'), '');
      expect(AppPageRoute.slugToPreserveFromPath('/adeco/sell-in'), 'sell-in');
      expect(AppPageRoute.slugToPreserveFromPath('/adeco/nope'), 'nope');
      expect(
        AppPageRoute.slugToPreserveFromPath(
            '/portal/adeco/this-page-does-not-exist'),
        'this-page-does-not-exist',
      );
    });

    group('tenantless page URLs (bare /ask-data, /oos)', () {
      test('tenantlessPageSlugFromPath recognises a page as the first segment',
          () {
        expect(
            AppPageRoute.tenantlessPageSlugFromPath('/ask-data'), 'ask-data');
        expect(
            AppPageRoute.tenantlessPageSlugFromPath('/ask-data/'), 'ask-data');
        expect(
            AppPageRoute.tenantlessPageSlugFromPath('/ASK-DATA'), 'ask-data');
        expect(AppPageRoute.tenantlessPageSlugFromPath('/portal/ask-data'),
            'ask-data');
        expect(AppPageRoute.tenantlessPageSlugFromPath('/oos'), 'ask-data');
        expect(AppPageRoute.tenantlessPageSlugFromPath('/sell-in'), 'sell-in');
      });

      test('a tenant segment or the site root is never tenantless', () {
        expect(AppPageRoute.tenantlessPageSlugFromPath('/adeco'), '');
        expect(AppPageRoute.tenantlessPageSlugFromPath('/adeco/ask-data'), '');
        expect(AppPageRoute.tenantlessPageSlugFromPath('/adeco/oos'), '');
        expect(AppPageRoute.tenantlessPageSlugFromPath('/'), '');
        expect(AppPageRoute.tenantlessPageSlugFromPath(''), '');
        expect(AppPageRoute.tenantlessPageSlugFromPath('/admin'), '');
        expect(AppPageRoute.tenantlessPageSlugFromPath('/index.html'), '');
      });

      test('bare /ask-data and /oos name no tenant but open the chat page', () {
        for (final path in ['/ask-data', '/oos', '/OOS/', '/portal/oos']) {
          final entry = AppPageRoute.entryFromLocation(path, '');
          expect(entry.tenantSlug, isEmpty, reason: path);
          expect(entry.pageSlug, 'ask-data', reason: path);
        }
      });

      test(
          'tenant-prefixed URLs keep their tenant, so the RLS guard still sees it',
          () {
        var entry = AppPageRoute.entryFromLocation('/adeco/ask-data', '');
        expect(entry.tenantSlug, 'adeco');
        expect(entry.pageSlug, 'ask-data');

        // Legacy page slug under a tenant resolves to the new slug.
        entry = AppPageRoute.entryFromLocation('/adeco/oos', '');
        expect(entry.tenantSlug, 'adeco');
        expect(entry.pageSlug, 'ask-data');
        expect(AppPageRoute.pathFor(entry.tenantSlug, entry.pageSlug),
            '/adeco/ask-data');

        // Another company's slug is NOT rewritten to the user's own tenant.
        entry = AppPageRoute.entryFromLocation('/unilever/oos', '');
        expect(entry.tenantSlug, 'unilever');
        expect(entry.pageSlug, 'ask-data');

        entry = AppPageRoute.entryFromLocation('/unilever', '');
        expect(entry.tenantSlug, 'unilever');
        expect(entry.pageSlug, '');
      });

      test('unknown pages and the site root keep their previous behaviour', () {
        var entry = AppPageRoute.entryFromLocation('/adeco/nope', '');
        expect((entry.tenantSlug, entry.pageSlug), ('adeco', 'nope'));

        entry = AppPageRoute.entryFromLocation('/', '');
        expect((entry.tenantSlug, entry.pageSlug), ('', ''));

        entry = AppPageRoute.entryFromLocation('/', '/adeco');
        expect(entry.tenantSlug, 'adeco');

        entry = AppPageRoute.entryFromLocation('/index.html', '/portal/pepsi');
        expect(entry.tenantSlug, 'pepsi');
      });
    });
  });
}
