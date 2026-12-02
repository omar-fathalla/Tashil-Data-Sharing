import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_web/core/data/app_cache.dart';
import 'package:tashil_web/core/network/api_client.dart';
import 'package:tashil_web/features/oos_monitor/presentation/screens/oos_dashboard_screen.dart';

import 'oos_chat/oos_chat_fixtures.dart';
import 'oos_m3_support.dart';

/// Writes PNG shots of the "اسأل بياناتك" page when OOS_SHOT_DIR is set.
/// Skipped otherwise so the regular suite never writes files.
void main() {
  final dir = Platform.environment['OOS_SHOT_DIR'];
  if (dir == null || dir.isEmpty) {
    test('shot capture skipped (no OOS_SHOT_DIR)', () {});
    return;
  }

  ignoreGoogleFontLoadErrors();
  setUpAll(() async {
    await loadOosFonts();
    final root = Platform.environment['FLUTTER_ROOT'] ??
        '${Platform.environment['HOME']}/sdk/flutter';
    final icons = File(
        '$root/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
    if (icons.existsSync()) {
      final bytes = icons.readAsBytesSync();
      await (FontLoader('MaterialIcons')
            ..addFont(Future.value(ByteData.view(bytes.buffer))))
          .load();
    }
  });
  setUp(AppCache.clear);

  for (final width in [1280.0, 1024.0, 390.0]) {
    testWidgets('oos page shots at ${width.toInt()}', (tester) async {
      final repo = FakeOosChatRepository(examples: [
        'ما هي أحدث بيانات متوفرة في النظام؟',
        'ما أكثر العلامات نقصًا هذا الشهر؟',
        'كم صنف منعدم في كل فرع؟',
      ]);
      await pumpOos(
        tester,
        OOSDashboardScreen(
          apiClient: ApiClient(tenantId: 'tenant-adeco'),
          chatRepository: repo,
        ),
        width: width,
        height: 900,
      );
      await saveOosShot(tester, '$dir/oos-${width.toInt()}-page.png');

      await tester.enterText(find.byKey(const ValueKey('oos_chat_input')),
          'ما أكثر العلامات نقصًا هذا الشهر؟');
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('oos_chat_send')));
      await tester.pumpAndSettle();
      await saveOosShot(tester, '$dir/oos-${width.toInt()}-page-report.png');
    });
  }
}
