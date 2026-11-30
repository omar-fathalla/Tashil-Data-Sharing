import 'package:flutter/material.dart';

import 'features/playground/playground_app.dart';

/// Dev-only entry point for the Tashil Design System Playground.
///
/// Run with:
///   flutter run -d chrome -t lib/main_playground.dart
///
/// The production entry point (`lib/main.dart`) never imports this, so the
/// Playground is not part of the deployed bundle. If a release build of this
/// target is made anyway it stays locked unless
/// `--dart-define=TASHIL_PLAYGROUND=true` is passed.
void main() {
  runApp(
    PlaygroundApp.isEnabled ? const PlaygroundApp() : const _PlaygroundLocked(),
  );
}

class _PlaygroundLocked extends StatelessWidget {
  const _PlaygroundLocked();

  @override
  Widget build(BuildContext context) {
    return const Directionality(
      textDirection: TextDirection.ltr,
      child:
          Center(child: Text('Playground is available in debug builds only.')),
    );
  }
}
