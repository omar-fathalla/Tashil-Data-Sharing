// Live finding: the upload archive showed only Sell-Out files because the
// page never sent a file type and the server defaults to sell_out. The page
// must ask for every kind and label each row in Arabic.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_web/core/data/app_cache.dart';
import 'package:tashil_web/core/network/api_client.dart';
import 'package:tashil_web/core/theme/app_theme.dart';
import 'package:tashil_web/features/data_ingestion/presentation/screens/upload_portal_screen.dart';

class _AllKindsApi extends ApiClient {
  _AllKindsApi() : super(tenantId: 'tenant-adeco');

  final requestedTypes = <String?>[];

  @override
  Future<UploadedFilesArchiveResponse> getUploadedFilesArchive({
    String? chain,
    String? year,
    String? searchQuery,
    String? targetTenant,
    String? fileType,
    bool forceRefresh = false,
  }) async {
    requestedTypes.add(fileType);
    ArchivedExcelFileModel file(String id, String type, String name) =>
        ArchivedExcelFileModel(
          id: id,
          tenantId: 'tenant-adeco',
          fileName: name,
          contentType: 'application/vnd.ms-excel',
          fileSizeBytes: 1024,
          retailChain: 'fathalla',
          chainNameAr: 'فتح الله',
          chainNameEn: 'Fathalla',
          targetYear: '2026',
          targetMonth: '10',
          branchesCount: 1,
          totalRevenue: 0,
          rowsIngested: 10,
          uploadedAt: '2026-11-15T10:00:00Z',
          fileType: type,
        );
    final files = [
      file('so1', 'sell_out', 'out.xlsx'),
      file('si1', 'sell_in', 'in.xlsx'),
      file('pm1', 'product_master', 'master.xlsx'),
    ];
    return UploadedFilesArchiveResponse(
      tenantId: 'tenant-adeco',
      totalCount: files.length,
      chainCounts: const {'fathalla': 3},
      files: files,
    );
  }
}

void main() {
  setUp(AppCache.clear);

  test('archiveKindLabel is Arabic for every kind', () {
    ArchivedExcelFileModel f(String t) => ArchivedExcelFileModel(
          id: t,
          tenantId: 't',
          fileName: '$t.xlsx',
          contentType: '',
          fileSizeBytes: 0,
          retailChain: 'x',
          chainNameAr: 'x',
          chainNameEn: 'x',
          targetYear: '2026',
          targetMonth: '01',
          branchesCount: 0,
          totalRevenue: 0,
          rowsIngested: 0,
          uploadedAt: '',
          fileType: t,
        );
    expect(UploadPortalScreen.archiveKindLabel(f('sell_out')),
        'مبيعات (Sell-Out)');
    expect(
        UploadPortalScreen.archiveKindLabel(f('sell_in')), 'توريد (Sell-In)');
    expect(UploadPortalScreen.archiveKindLabel(f('product_master')),
        'ماستر المنتجات');
  });

  testWidgets('archive requests all kinds and lists Sell-In and Product Master',
      (tester) async {
    tester.view.physicalSize = const Size(1440, 3000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final api = _AllKindsApi();
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.light(),
      home: Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(body: UploadPortalScreen(apiClient: api)),
      ),
    ));
    await tester.pumpAndSettle();

    expect(api.requestedTypes, isNotEmpty);
    expect(api.requestedTypes.every((t) => t == 'all'), isTrue);
    for (final name in ['out.xlsx', 'in.xlsx', 'master.xlsx']) {
      expect(find.text(name), findsOneWidget, reason: name);
    }
    expect(find.byKey(const ValueKey('archive_kind_so1')), findsOneWidget);
    expect(find.byKey(const ValueKey('archive_kind_si1')), findsOneWidget);
    expect(find.byKey(const ValueKey('archive_kind_pm1')), findsOneWidget);
    expect(find.text('مبيعات (Sell-Out)'), findsOneWidget);
    expect(find.text('توريد (Sell-In)'), findsOneWidget);
    expect(find.text('ماستر المنتجات'), findsOneWidget);
  });
}
