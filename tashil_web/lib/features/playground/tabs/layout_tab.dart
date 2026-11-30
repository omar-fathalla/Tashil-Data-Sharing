import 'package:flutter/material.dart';

import '../../../core/design/layout.dart';
import '../../../core/design/tokens.dart';
import 'playground_widgets.dart';

class LayoutTab extends StatelessWidget {
  const LayoutTab({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final metrics = TashilLayout.of(context);
    final nav = metrics.navigationMode();
    return PlaygroundPage(
      children: [
        PlaygroundSection(
          title: 'نقطة التوقف الحالية',
          child: Directionality(
            textDirection: TextDirection.ltr,
            child: Text(
              'width ${metrics.width.toInt()}dp  →  ${metrics.size.name}\n'
              'columns ${metrics.columns}   margin ${metrics.margin.toInt()}dp   '
              'maxPanes ${metrics.maxPanes}\n'
              'navigation ${nav.name} (${metrics.navigationWidth().toInt()}dp)   '
              'dialogs full-screen: ${metrics.dialogsAreFullScreen}',
              style: theme.textTheme.bodyLarge,
            ),
          ),
        ),
        PlaygroundSection(
          title: 'نقاط التوقف',
          child: Directionality(
            textDirection: TextDirection.ltr,
            child: Table(
              defaultColumnWidth: const IntrinsicColumnWidth(),
              children: [
                _row(theme,
                    const ['breakpoint', 'from', 'columns', 'margin', 'panes'],
                    header: true),
                for (final b in TashilBreakpoint.values)
                  _row(
                      theme,
                      [
                        b.name,
                        '${b.minWidth.toInt()}',
                        '${b.columns}',
                        '${b.margin.toInt()}',
                        '${b.maxPanes}',
                      ],
                      selected: b == metrics.size),
              ],
            ),
          ),
        ),
        PlaygroundSection(
          title: 'TashilPaneLayout',
          caption:
              'من 840dp: Pane تابع ثابت (360، ومن 1200 يبقى 412) على الشمال في RTL. '
              'أقل من كده بينزل تحت الأول.',
          child: TashilPaneLayout(
            primary: _pane(
                context,
                'Pane أساسي',
                theme.colorScheme.primaryContainer,
                theme.colorScheme.onPrimaryContainer,
                240),
            secondary: _pane(
                context,
                'Pane تابع',
                theme.colorScheme.secondaryContainer,
                theme.colorScheme.onSecondaryContainer,
                240),
          ),
        ),
      ],
    );
  }

  TableRow _row(ThemeData theme, List<String> cells,
      {bool header = false, bool selected = false}) {
    final style = header
        ? theme.textTheme.labelLarge
        : theme.textTheme.bodyMedium?.copyWith(
            color: selected ? theme.colorScheme.primary : null,
            fontWeight: selected ? FontWeight.w700 : null,
          );
    return TableRow(
      children: [
        for (final c in cells)
          Padding(
            padding: const EdgeInsetsDirectional.only(
              end: TashilSpacing.xl,
              bottom: TashilSpacing.xs,
            ),
            child: Text(c, style: style),
          ),
      ],
    );
  }

  Widget _pane(
      BuildContext context, String title, Color bg, Color fg, double h) {
    return Container(
      height: h,
      alignment: Alignment.center,
      decoration:
          BoxDecoration(color: bg, borderRadius: TashilRadius.largeBorder),
      child: Text(title,
          style: Theme.of(context).textTheme.titleMedium?.copyWith(color: fg)),
    );
  }
}
