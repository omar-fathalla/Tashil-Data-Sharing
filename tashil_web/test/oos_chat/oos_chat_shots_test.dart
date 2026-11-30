import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_web/features/oos_chat/data/oos_chat_models.dart';
import 'package:tashil_web/features/oos_chat/data/oos_chat_repository.dart';
import 'package:tashil_web/features/oos_chat/presentation/oos_chat_workspace.dart';

import '../oos_m3_support.dart';
import 'oos_chat_fixtures.dart';

/// Writes PNG shots when OOS_SHOT_DIR is set; skipped otherwise.
void main() {
  final dir = Platform.environment['OOS_SHOT_DIR'];
  if (dir == null || dir.isEmpty) {
    test('chat shot capture skipped (no OOS_SHOT_DIR)', () {});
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

  Future<void> open(WidgetTester t, FakeOosChatRepository repo, double w,
      {double h = 860}) async {
    await pumpOos(
      t,
      Padding(
        padding: EdgeInsets.all(w < 600 ? 8 : 24),
        child: OosChatWorkspace(repository: repo),
      ),
      width: w,
      height: h,
    );
  }

  Future<void> ask(WidgetTester t, String q) async {
    await t.enterText(find.byKey(const ValueKey('oos_chat_input')), q);
    await t.pump();
    await t.tap(find.byKey(const ValueKey('oos_chat_send')));
    await t.pumpAndSettle();
  }

  Future<void> scrollTo(WidgetTester t, Finder f) async {
    Scrollable.ensureVisible(t.element(f), alignment: 0.02);
    await t.pumpAndSettle();
  }

  for (final w in [1280.0, 390.0]) {
    final tag = w > 600 ? 'expanded' : 'compact';
    testWidgets('ar $tag', (t) async {
      final repo = FakeOosChatRepository(examples: [
        'ما أكثر العلامات نقصًا هذا الشهر؟',
        'كم صنف منعدم في كل فرع؟',
        'قارن التوافر بالشهر الماضي',
      ]);
      await open(t, repo, w);
      await saveOosShot(t, '$dir/chat-ar-$tag-empty.png');
      await ask(t, 'ما أكثر العلامات نقصًا هذا الشهر؟');
      await scrollTo(t, find.text('نسبة التوافر'));
      await saveOosShot(t, '$dir/chat-ar-$tag-report-top.png');
      await scrollTo(t, find.text('الفاقد حسب العلامة'));
      await saveOosShot(t, '$dir/chat-ar-$tag-report-charts.png');
      await scrollTo(t, find.text('حصة العلامات'));
      await saveOosShot(t, '$dir/chat-ar-$tag-report-charts2.png');
      await scrollTo(t, find.text('أعد التوريد لفيبا'));
      await saveOosShot(t, '$dir/chat-ar-$tag-report-findings.png');
    });

    testWidgets('en $tag', (t) async {
      final repo = FakeOosChatRepository();
      await open(t, repo, w);
      await t.tap(find.byKey(const ValueKey('oos_language_toggle')));
      await t.pumpAndSettle();
      await saveOosShot(t, '$dir/chat-en-$tag-empty.png');
      await ask(t, 'Which brands are out of stock?');
      await scrollTo(t, find.text('نسبة التوافر'));
      await saveOosShot(t, '$dir/chat-en-$tag-report-top.png');
      await scrollTo(t, find.text('Findings'));
      await saveOosShot(t, '$dir/chat-en-$tag-report-findings.png');
    });

    testWidgets('insufficient $tag', (t) async {
      final repo = FakeOosChatRepository()
        ..askResult = (q) => OosReport.fromJson(reportJson(
              question: q,
              status: 'insufficient_data',
              title: 'لا توجد بيانات',
              summary: 'لا توجد بيانات كافية عن هذه الفترة في المخزن.',
              full: false,
            ));
      await open(t, repo, w);
      await ask(t, 'ما نواقص 2019؟');
      await saveOosShot(t, '$dir/chat-ar-$tag-insufficient.png');
    });

    testWidgets('quota $tag', (t) async {
      final repo = FakeOosChatRepository(
          quota: const OosQuota(limit: 50, used: 50, remaining: 0));
      await open(t, repo, w);
      await saveOosShot(t, '$dir/chat-ar-$tag-quota.png');
    });

    testWidgets('disabled $tag', (t) async {
      final repo = FakeOosChatRepository()
        ..quotaError = const OosChatException(OosChatFailureKind.disabled);
      await open(t, repo, w);
      await saveOosShot(t, '$dir/chat-ar-$tag-disabled.png');
    });
  }
}
