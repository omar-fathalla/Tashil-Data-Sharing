// TDS-36: DeferredScreenLoader shows a loading state on slow connections,
// renders synchronously once cached, and supports retry after a chunk load error.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_web/core/design/components/tashil_states.dart';
import 'package:tashil_web/core/widgets/deferred_screen_loader.dart';

void main() {
  setUp(DeferredScreenLoader.resetCacheForTest);

  testWidgets('shows loading state while chunk is in flight, then renders screen',
      (tester) async {
    final gate = Completer<void>();
    var loadCalls = 0;

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: DeferredScreenLoader(
          libraryKey: 'slow_screen',
          loadLibrary: () {
            loadCalls++;
            return gate.future;
          },
          builder: (_) => const Text('Loaded Screen'),
        ),
      ),
    ));

    // Slow connection: design-system TashilLoadingState in RTL while pending.
    expect(find.byType(TashilLoadingState), findsOneWidget);
    expect(
      Directionality.of(tester.element(find.byType(TashilLoadingState))),
      TextDirection.rtl,
    );
    expect(find.text('جارٍ تحميل الصفحة…'), findsOneWidget);
    expect(find.text('Loaded Screen'), findsNothing);
    expect(loadCalls, 1);

    // Chunk arrives.
    gate.complete();
    await tester.pumpAndSettle();
    expect(find.text('Loaded Screen'), findsOneWidget);
    expect(find.byType(TashilLoadingState), findsNothing);

    // Subsequent mount uses cached completion synchronously (no second loadLibrary call).
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: DeferredScreenLoader(
          libraryKey: 'slow_screen',
          loadLibrary: () async {
            loadCalls++;
          },
          builder: (_) => const Text('Loaded Screen Again'),
        ),
      ),
    ));
    expect(find.text('Loaded Screen Again'), findsOneWidget);
    expect(loadCalls, 1);
  });

  testWidgets('shows error state and retries successfully after transient failure',
      (tester) async {
    var attempts = 0;

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: DeferredScreenLoader(
          libraryKey: 'flaky_screen',
          loadLibrary: () async {
            attempts++;
            if (attempts == 1) {
              throw Exception('network timeout');
            }
          },
          builder: (_) => const Text('Recovered Screen'),
        ),
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.byType(TashilErrorState), findsOneWidget);
    expect(
      Directionality.of(tester.element(find.byType(TashilErrorState))),
      TextDirection.rtl,
    );
    expect(find.text('إعادة المحاولة'), findsOneWidget);
    expect(find.text('Recovered Screen'), findsNothing);

    await tester.tap(find.text('إعادة المحاولة'));
    await tester.pumpAndSettle();

    expect(find.text('Recovered Screen'), findsOneWidget);
    expect(attempts, 2);
  });
}
