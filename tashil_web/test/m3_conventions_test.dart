import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Source-level guard rails for the M3 migration. Widget tests that look up
/// icons or widget types stay valid only while these conventions hold, so a
/// regression fails here with a clear file:line instead of in a random test.
void main() {
  final files = Directory('lib')
      .listSync(recursive: true)
      .whereType<File>()
      .where((f) => f.path.endsWith('.dart'))
      .toList();

  List<String> offenders(RegExp re) => [
        for (final f in files)
          for (final (i, line) in f.readAsLinesSync().indexed)
            if (re.hasMatch(line)) '${f.path}:${i + 1}: ${line.trim()}',
      ];

  test('only Rounded Material icons are used', () {
    final bad = offenders(RegExp(r'(?<![A-Za-z])Icons\.(?![a-z0-9_]+_rounded\b)[a-z0-9_]+'));
    expect(bad, isEmpty, reason: bad.join('\n'));
  });

  test('no legacy DropdownButton (use M3Dropdown)', () {
    final bad = offenders(RegExp(r'\bDropdownButton<'));
    expect(bad, isEmpty, reason: bad.join('\n'));
  });

  test('no legacy DropdownButtonFormField (use M3Dropdown)', () {
    final bad = offenders(RegExp(r'\bDropdownButtonFormField\b'));
    expect(bad, isEmpty, reason: bad.join('\n'));
  });

  test('no raw BorderRadius.circular outside the shape tokens', () {
    final bad = offenders(RegExp(r'BorderRadius\.circular\('))
        .where((l) => !l.startsWith('lib/core/theme/'))
        // The logo's corner scales with its size, so it can't be a fixed token.
        .where((l) => !l.contains('size * 0.24'))
        .toList();
    expect(bad, isEmpty, reason: bad.join('\n'));
  });

  test('no raw numeric fontSize outside the theme (use M3FontSize / textTheme)', () {
    final bad = offenders(RegExp(r'fontSize:\s*[\d.]+'))
        .where((l) => !l.startsWith('lib/core/theme/'))
        .toList();
    expect(bad, isEmpty, reason: bad.join('\n'));
  });

  test('raw Color(0x..) only in theme files or allowlisted identity palettes', () {
    const allow = [
      'lib/core/theme/',
      'lib/core/design/',
      'lib/core/widgets/data_sharing_logo.dart',
      'lib/features/sell_out_analytics/presentation/widgets/virtualized_sku_table.dart',
      'lib/features/sell_out_analytics/presentation/widgets/barcode_scanner_dialog.dart',
      'lib/features/trade_marketing/domain/trade_marketing_models.dart',
    ];
    final bad = offenders(RegExp(r'Color\(0x'))
        .where((l) => !allow.any(l.startsWith))
        .toList();
    expect(bad, isEmpty, reason: bad.join('\n'));
  });

  test('no inline TextStyle(fontSize:) outside lib/core/theme (legacy allowlist)', () {
    // Files not yet migrated to M3TextVariants / textTheme. Shrink this list;
    // never add to it. Sell-In / Sell-Out / Targets are already clean.
    const legacy = <String>[
      'lib/core/widgets/m3_responsive_tab_bar.dart',
      'lib/features/pricing_compliance/presentation/screens/pricing_compliance_screen.dart',
    ];
    final bad = <String>[];
    for (final f in Directory('lib').listSync(recursive: true).whereType<File>()) {
      final p = f.path.replaceAll('\\', '/');
      if (!p.endsWith('.dart') || p.startsWith('lib/core/theme/') || legacy.contains(p)) continue;
      final s = f.readAsStringSync();
      for (final m in RegExp(r'TextStyle\(').allMatches(s)) {
        // Styles merged onto a textTheme role are bound to the theme.
        if (RegExp(r'merge\(\s*(const\s+)?$').hasMatch(s.substring(m.start < 20 ? 0 : m.start - 20, m.start))) continue;
        var i = m.end, d = 1;
        while (d > 0 && i < s.length) {
          final ch = s[i];
          if (ch == '(') d++;
          if (ch == ')') d--;
          i++;
        }
        if (RegExp(r'\bfontSize:').hasMatch(s.substring(m.end, i - 1))) {
          bad.add('$p:${s.substring(0, m.start).split('\n').length}');
        }
      }
    }
    expect(bad, isEmpty, reason: bad.join('\n'));
  });

  test('Sell-In / Sell-Out / Targets use theme colour roles, not Material swatches', () {
    const files = [
      'lib/features/sell_out_analytics/presentation/screens/sell_in_explorer_screen.dart',
      'lib/features/sell_out_analytics/presentation/screens/sell_out_explorer_screen.dart',
      'lib/features/sell_out_analytics/presentation/widgets/target_management_panel.dart',
    ];
    // Any Colors.<swatch> (teal, red, orange, …) incl. .shadeNNN; only
    // transparent/white/black are allowed. Use M3StatusColors.of(context).
    final swatch = RegExp(r'(?<![A-Za-z0-9_])Colors\.(?!transparent\b|white\b|black\b)[a-z][A-Za-z]*');
    final bad = <String>[];
    for (final f in files) {
      final lines = File(f).readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        if (swatch.hasMatch(lines[i])) bad.add('$f:${i + 1}: ${lines[i].trim()}');
      }
    }
    expect(bad, isEmpty, reason: bad.join('\n'));
  });

  test('Executive Dashboard uses theme roles, font tokens and AppIcons only', () {
    final files = Directory('lib/features/executive_dashboard/presentation')
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'));
    final rules = <String, RegExp>{
      'Color literal': RegExp(r'Color\(0x'),
      'Material swatch': RegExp(r'(?<![A-Za-z])Colors\.(?!transparent\b|white\b|black\b)[a-z]'),
      'M3Palette direct': RegExp(r'M3Palette\.'),
      'numeric fontSize': RegExp(r'fontSize:\s*[0-9]'),
      'direct Icons.*': RegExp(r'(?<![A-Za-z])Icons\.'),
      'legacy menu/dropdown': RegExp(r'PopupMenuButton|PopupMenuItem|DropdownButton'),
    };
    final violations = <String>[];
    for (final f in files) {
      final lines = f.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        rules.forEach((name, re) {
          if (re.hasMatch(lines[i])) violations.add('${f.path}:${i + 1} $name');
        });
      }
    }
    expect(violations, isEmpty, reason: violations.join('\n'));
  });

  test('Store Matrix uses only design-system playground components and tokens', () {
    final files = Directory('lib/features/store_benchmark/presentation')
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'));
    final rules = <String, RegExp>{
      'Color literal': RegExp(r'Color\(0x'),
      'Material swatch': RegExp(r'(?<![A-Za-z])Colors\.(?!transparent\b|white\b|black\b)[a-z]'),
      'M3Palette direct': RegExp(r'M3Palette\.'),
      'numeric fontSize': RegExp(r'fontSize:\s*[0-9]'),
      'heavy weight': RegExp(r'FontWeight\.w[89]00'),
      'withOpacity': RegExp(r'\.withOpacity\('),
      'legacy M3 widget': RegExp(
          r'\b(M3PageHeader|M3SectionTitle|M3ChipSurface|M3Button|M3ContentBoundary|M3FadeThroughSwitcher|'
          r'M3SummaryKpiCard|M3Dropdown|M3SegmentedButtonGroup|M3SearchField|M3Feedback|M3ToolbarButton)\b'),
      'raw Card / DataTable / spinner': RegExp(r'(?<![A-Za-z])(Card|DataTable|CircularProgressIndicator)\('),
      'legacy menu/dropdown': RegExp(r'PopupMenuButton|PopupMenuItem|DropdownButton|DropdownMenu'),
      'snackbar': RegExp(r'SnackBar|showSnackBar'),
    };
    final violations = <String>[];
    for (final f in files) {
      final lines = f.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        rules.forEach((name, re) {
          if (re.hasMatch(lines[i])) violations.add('${f.path}:${i + 1} $name');
        });
      }
    }
    expect(violations, isEmpty, reason: violations.join('\n'));
  });

  test('Returns uses only design-system playground components and tokens', () {
    final files = Directory('lib/features/sell_in_returns/presentation')
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'))
        .toList();
    expect(files, isNotEmpty);
    final rules = <String, RegExp>{
      'Color literal': RegExp(r'Color\(0x'),
      'Material swatch': RegExp(r'(?<![A-Za-z])Colors\.(?!transparent\b|white\b|black\b)[a-z]'),
      'M3Palette direct': RegExp(r'M3Palette\.'),
      'numeric fontSize': RegExp(r'fontSize:\s*[0-9]'),
      'literal font weight': RegExp(r'FontWeight\.'),
      'withOpacity': RegExp(r'\.withOpacity\('),
      'legacy M3 widget': RegExp(
          r'\b(M3PageHeader|M3SectionTitle|M3ChipSurface|M3Button|M3ContentBoundary|M3FadeThroughSwitcher|'
          r'M3SummaryKpiCard|M3Dropdown|M3SegmentedButtonGroup|M3SearchField|M3Feedback|M3ToolbarButton|'
          r'M3ToolbarButtonTheme|M3EqualHeightGrid|M3ErrorState|M3StatusColors)\b'),
      'raw Material widget': RegExp(
          r'(?<![A-Za-z])(Card|DataTable|Table|CircularProgressIndicator|FilledButton|ElevatedButton|'
          r'OutlinedButton|TextButton|RefreshIndicator|Directionality)(\(|\.)'),
      'legacy menu/dropdown': RegExp(r'PopupMenuButton|PopupMenuItem|DropdownButton|DropdownMenu'),
      'snackbar': RegExp(r'SnackBar|showSnackBar'),
      'literal skeleton size': RegExp(r'TashilSkeleton\((width|height):\s*[0-9]'),
    };
    final violations = <String>[];
    for (final f in files) {
      final lines = f.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        rules.forEach((name, re) {
          if (re.hasMatch(lines[i])) violations.add('${f.path}:${i + 1} $name');
        });
      }
    }
    expect(violations, isEmpty, reason: violations.join('\n'));
  });

  test('CPFR uses only design-system playground components and tokens', () {
    final files = Directory('lib/features/cpfr_replenishment/presentation')
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'))
        .toList();
    expect(files, isNotEmpty);
    final rules = <String, RegExp>{
      'Color literal': RegExp(r'Color\(0x'),
      'Material swatch': RegExp(r'(?<![A-Za-z])Colors\.(?!transparent\b|white\b|black\b)[a-z]'),
      'M3Palette direct': RegExp(r'M3Palette\.'),
      'numeric fontSize': RegExp(r'fontSize:\s*[0-9]'),
      'literal font weight': RegExp(r'FontWeight\.'),
      'withOpacity': RegExp(r'\.withOpacity\('),
      'legacy M3 widget': RegExp(
          r'\b(M3PageHeader|M3SectionTitle|M3ChipSurface|M3Button|M3ContentBoundary|M3FadeThroughSwitcher|'
          r'M3SummaryKpiCard|M3Dropdown|M3SegmentedButtonGroup|M3SearchField|M3Feedback|M3ToolbarButton|'
          r'M3ToolbarButtonTheme|M3EqualHeightGrid|M3ErrorState|M3StatusColors)\b'),
      'raw Material widget': RegExp(
          r'(?<![A-Za-z])(Card|DataTable|Table|CircularProgressIndicator|FilledButton|ElevatedButton|'
          r'OutlinedButton|TextButton|RefreshIndicator|Directionality)(\(|\.)'),
      'legacy menu/dropdown': RegExp(r'PopupMenuButton|PopupMenuItem|DropdownButton|DropdownMenu'),
      'snackbar': RegExp(r'SnackBar|showSnackBar'),
      'literal skeleton size': RegExp(r'TashilSkeleton\((width|height):\s*[0-9]'),
    };
    final violations = <String>[];
    for (final f in files) {
      final lines = f.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        rules.forEach((name, re) {
          if (re.hasMatch(lines[i])) violations.add('${f.path}:${i + 1} $name');
        });
      }
    }
    expect(violations, isEmpty, reason: violations.join('\n'));
  });

  test('Compare uses only design-system playground components and tokens', () {
    final files = Directory('lib/features/competitor_comparison/presentation')
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'))
        .toList();
    expect(files, isNotEmpty);
    final rules = <String, RegExp>{
      'Color literal': RegExp(r'Color\(0x'),
      'Material swatch': RegExp(r'(?<![A-Za-z])Colors\.(?!transparent\b|white\b|black\b)[a-z]'),
      'M3Palette direct': RegExp(r'M3Palette\.'),
      'numeric fontSize': RegExp(r'fontSize:\s*[0-9]'),
      'literal font weight': RegExp(r'FontWeight\.'),
      'withOpacity': RegExp(r'\.withOpacity\('),
      'legacy M3 widget': RegExp(
          r'\b(M3PageHeader|M3SectionTitle|M3ChipSurface|M3Button|M3ContentBoundary|M3FadeThroughSwitcher|'
          r'M3SummaryKpiCard|M3Dropdown|M3SegmentedButtonGroup|M3SearchField|M3Feedback|M3ToolbarButton|'
          r'M3ToolbarButtonTheme|M3EqualHeightGrid|M3ErrorState|M3StatusColors)\b'),
      'raw Material widget': RegExp(
          r'(?<![A-Za-z])(Card|DataTable|Table|CircularProgressIndicator|FilledButton|ElevatedButton|'
          r'OutlinedButton|TextButton|RefreshIndicator|Directionality)(\(|\.)'),
      'legacy menu/dropdown': RegExp(r'PopupMenuButton|PopupMenuItem|DropdownButton|DropdownMenu'),
      'snackbar': RegExp(r'SnackBar|showSnackBar'),
      'literal skeleton size': RegExp(r'TashilSkeleton\((width|height):\s*[0-9]'),
    };
    final violations = <String>[];
    for (final f in files) {
      final lines = f.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        rules.forEach((name, re) {
          if (re.hasMatch(lines[i])) violations.add('${f.path}:${i + 1} $name');
        });
      }
    }
    expect(violations, isEmpty, reason: violations.join('\n'));
  });

  test('Super Admin uses only design-system playground components and tokens', () {
    final files = Directory('lib/features/super_admin/presentation')
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'))
        .toList();
    expect(files, isNotEmpty);
    final rules = <String, RegExp>{
      'Color literal': RegExp(r'Color\(0x'),
      'Material swatch': RegExp(r'(?<![A-Za-z])Colors\.(?!transparent\b|white\b|black\b)[a-z]'),
      'numeric fontSize': RegExp(r'fontSize:\s*[0-9]'),
      'heavy weight': RegExp(r'FontWeight\.(w[89]00|bold)\b'),
      'withOpacity': RegExp(r'\.withOpacity\('),
      // Families outside the bundled theme fonts render blank on the web until
      // a CDN fallback loads; use TashilType.tabular for codes and passwords.
      'hard-coded fontFamily': RegExp(r'fontFamily:'),
      // Any legacy M3* widget, helper or token (M3Card, M3Feedback, M3Shape,
      // M3FontSize, M3ActionButtonGroup, …).
      'legacy M3 symbol': RegExp(r'\bM3[A-Z]\w*'),
      'raw Card / DataTable / spinner': RegExp(r'(?<![A-Za-z])(Card|DataTable|CircularProgressIndicator)\('),
      'legacy menu/dropdown': RegExp(r'PopupMenuButton|PopupMenuItem|DropdownButton|DropdownMenu'),
      'non-rounded icon': RegExp(r'(?<![A-Za-z])Icons\.(?![a-z0-9_]+_rounded\b)[a-z0-9_]+'),
    };
    final violations = <String>[];
    for (final f in files) {
      final lines = f.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        rules.forEach((name, re) {
          if (re.hasMatch(lines[i])) violations.add('${f.path}:${i + 1} $name');
        });
      }
    }
    expect(violations, isEmpty, reason: violations.join('\n'));
  });

  test('no raw TextField in lib/features outside OOS and playground (TDS-2)', () {
    final featureFiles = Directory('lib/features')
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'))
        .where((f) {
      final p = f.path.replaceAll('\\', '/');
      return !p.startsWith('lib/features/oos_chat/') &&
          !p.startsWith('lib/features/playground/');
    }).toList();
    final bad = <String>[];
    final re = RegExp(r'(?<![A-Za-z0-9_])TextField\(');
    for (final f in featureFiles) {
      final lines = f.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        if (re.hasMatch(lines[i])) bad.add('${f.path}:${i + 1}: ${lines[i].trim()}');
      }
    }
    expect(bad, isEmpty, reason: bad.join('\n'));
  });
}
