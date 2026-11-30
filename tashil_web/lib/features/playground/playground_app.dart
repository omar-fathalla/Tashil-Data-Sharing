import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import '../../core/design/tokens.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/m3_color_roles.dart';
import 'tabs/color_tab.dart';
import 'tabs/components_tab.dart';
import 'tabs/inputs_tab.dart';
import 'tabs/layout_tab.dart';
import 'tabs/motion_tab.dart';
import 'tabs/overlays_tab.dart';
import 'tabs/playground_widgets.dart' show hexOf;
import 'tabs/spacing_shape_tab.dart';
import 'tabs/tables_tab.dart';
import 'tabs/typography_tab.dart';

/// Visual reference for the design-system foundations (tokens, theme,
/// typography, motion, layout) and the shared components. Dev-only: see `lib/main_playground.dart`.
class PlaygroundApp extends StatefulWidget {
  const PlaygroundApp({super.key});

  /// Debug builds, or an explicit `--dart-define=TASHIL_PLAYGROUND=true`.
  static bool get isEnabled =>
      kDebugMode || const bool.fromEnvironment('TASHIL_PLAYGROUND');

  @override
  State<PlaygroundApp> createState() => _PlaygroundAppState();
}

class _PlaygroundAppState extends State<PlaygroundApp> {
  Brightness _brightness = Brightness.light;
  TashilContrast _contrast = TashilContrast.standard;
  bool _arabicLineHeight = false;

  ThemeData get _theme => _brightness == Brightness.light
      ? AppTheme.light(
          contrast: _contrast,
          arabicLineHeight: _arabicLineHeight,
        )
      : AppTheme.dark(
          contrast: _contrast,
          arabicLineHeight: _arabicLineHeight,
        );

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Tashil Playground',
      debugShowCheckedModeBanner: false,
      theme: _theme,
      locale: const Locale('ar'),
      supportedLocales: const [Locale('ar'), Locale('en')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      home: _PlaygroundHome(
        brightness: _brightness,
        contrast: _contrast,
        arabicLineHeight: _arabicLineHeight,
        onBrightness: (v) => setState(() => _brightness = v),
        onContrast: (v) => setState(() => _contrast = v),
        onArabicLineHeight: (v) => setState(() => _arabicLineHeight = v),
      ),
    );
  }
}

class _PlaygroundHome extends StatelessWidget {
  const _PlaygroundHome({
    required this.brightness,
    required this.contrast,
    required this.arabicLineHeight,
    required this.onBrightness,
    required this.onContrast,
    required this.onArabicLineHeight,
  });

  final Brightness brightness;
  final TashilContrast contrast;
  final bool arabicLineHeight;
  final ValueChanged<Brightness> onBrightness;
  final ValueChanged<TashilContrast> onContrast;
  final ValueChanged<bool> onArabicLineHeight;

  static const _tabs = <(String, Widget)>[
    ('الألوان', ColorTab()),
    ('الخطوط', TypographyTab()),
    ('المسافات والأشكال', SpacingShapeTab()),
    ('الحركة', MotionTab()),
    ('التخطيط', LayoutTab()),
    ('المكونات', ComponentsTab()),
    ('الحوارات والحالات', OverlaysTab()),
    ('المدخلات والكروت', InputsTab()),
    ('الجداول', TablesTab()),
  ];

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return DefaultTabController(
      length: _tabs.length,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Tashil Design System Playground'),
          bottom: PreferredSize(
            preferredSize: const Size.fromHeight(104),
            child: Column(
              children: [
                SizedBox(
                  height: 56,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsetsDirectional.symmetric(
                      horizontal: TashilSpacing.lg,
                      vertical: TashilSpacing.sm,
                    ),
                    children: [
                      for (final chip in [
                        FilterChip(
                          label: const _ChipText('فاتح'),
                          selected: brightness == Brightness.light,
                          onSelected: (_) => onBrightness(Brightness.light),
                        ),
                        FilterChip(
                          label: const _ChipText('غامق'),
                          selected: brightness == Brightness.dark,
                          onSelected: (_) => onBrightness(Brightness.dark),
                        ),
                        for (final c in TashilContrast.values)
                          FilterChip(
                            label: _ChipText('تباين ${c.name}'),
                            selected: contrast == c,
                            onSelected: (_) => onContrast(c),
                          ),
                        FilterChip(
                          label: const _ChipText('ارتفاع سطر عربي +7%'),
                          selected: arabicLineHeight,
                          onSelected: onArabicLineHeight,
                        ),
                      ]) ...[
                        Center(child: chip),
                        const SizedBox(width: TashilSpacing.sm),
                      ],
                      Center(
                        child: Text(
                          'seed ${hexOf(TenantBrandSeeds.brandGreen)}',
                          style:
                              Theme.of(context).textTheme.labelMedium?.copyWith(
                                    color: scheme.onSurfaceVariant,
                                  ),
                        ),
                      ),
                    ],
                  ),
                ),
                TabBar(
                  isScrollable: true,
                  tabAlignment: TabAlignment.start,
                  tabs: [for (final t in _tabs) Tab(text: t.$1)],
                ),
              ],
            ),
          ),
        ),
        body: TabBarView(children: [for (final t in _tabs) t.$2]),
      ),
    );
  }
}

/// Chip label that never fades its edge: CanvasKit can measure a pure-Arabic
/// label a fraction of a pixel narrower than it paints, and the chip's default
/// `TextOverflow.fade` then draws a faded edge on text that actually fits.
class _ChipText extends StatelessWidget {
  const _ChipText(this.text);

  final String text;

  @override
  Widget build(BuildContext context) =>
      Text(text, softWrap: false, overflow: TextOverflow.visible);
}
