import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_web/features/super_admin/presentation/widgets/system_version_card.dart';

void main() {
  testWidgets('shows release and backend info', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SystemVersionCard(
          fetch: () async => {
            'release': 'ميكول',
            'backend_version': '1.1.0',
            'git_commit': 'abc123',
            'revision': 'rev-1',
          },
        ),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.text('إصدار النظام'), findsOneWidget);
    expect(find.text('ميكول'), findsOneWidget);
    expect(find.text('rev-1'), findsOneWidget);
    expect(find.text('abc123'), findsOneWidget);
  });

  testWidgets('labels are Arabic and technical values read left to right',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(
          body: SystemVersionCard(
            fetch: () async => {
              'release': 'ميكول',
              'backend_version': '0.0.0-sample',
              'git_commit': 'abc123',
              'revision': 'rev-1',
            },
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Release'), findsNothing);
    expect(find.text('اسم الإصدار'), findsOneWidget);
    SelectableText value(String v) =>
        tester.widget<SelectableText>(find.widgetWithText(SelectableText, v));
    expect(value('0.0.0-sample').textDirection, TextDirection.ltr);
    expect(value('abc123').textDirection, TextDirection.ltr);
    expect(value('ميكول').textDirection, isNull);
  });
}
