import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../layout.dart';
import '../motion.dart';
import '../tokens.dart';

/// Widest a bottom sheet gets: on a wide screen it stays a readable column
/// in the middle instead of stretching across the page.
const double kTashilSheetMaxWidth = 640.0;

/// Modal bottom sheet with a drag handle, capped width and safe-area padding.
/// The content scrolls when it is taller than the screen.
Future<T?> showTashilBottomSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  String? title,
  bool isDismissible = true,
}) {
  final direction = Directionality.maybeOf(context) ?? TextDirection.rtl;
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    isDismissible: isDismissible,
    constraints: const BoxConstraints(maxWidth: kTashilSheetMaxWidth),
    builder: (ctx) => Directionality(
      textDirection: direction,
      child: _SheetBody(title: title, child: Builder(builder: builder)),
    ),
  );
}

class _SheetBody extends StatelessWidget {
  const _SheetBody({required this.child, this.title});

  final String? title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SingleChildScrollView(
      padding: EdgeInsetsDirectional.fromSTEB(
        TashilSpacing.xl,
        0,
        TashilSpacing.xl,
        TashilSpacing.xl + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (title != null) ...[
            Text(title!, style: theme.textTheme.titleLarge),
            const SizedBox(height: TashilSpacing.lg),
          ],
          child,
        ],
      ),
    );
  }
}

/// Side sheet: a panel that slides in from the end edge (the left in Arabic)
/// from `medium` width up, for detail or filter panels that keep the page
/// visible. On compact widths it falls back to a bottom sheet.
///
/// The panel closes only from its close button, the scrim or Escape. A browser
/// history step (back button or a trackpad swipe) would otherwise pop it while
/// the reader is still working, so it is ignored unless [dismissOnBrowserBack].
Future<T?> showTashilSideSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  required String title,
  double width = TashilSizes.paneFixedExpanded,
  bool dismissOnBrowserBack = false,
}) {
  if (TashilLayout.breakpointOf(context) == TashilBreakpoint.compact) {
    return showTashilBottomSheet<T>(
      context: context,
      title: title,
      builder: builder,
    );
  }
  final scheme = Theme.of(context).colorScheme;
  // The root navigator sits above the shell's RTL Directionality.
  final direction = Directionality.maybeOf(context) ?? TextDirection.rtl;
  return showGeneralDialog<T>(
    context: context,
    barrierDismissible: false,
    barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
    barrierColor: scheme.scrim.withValues(alpha: 0.32),
    transitionDuration: TashilEasing.emphasizedDecelerate.duration,
    transitionBuilder: (ctx, animation, _, child) {
      final curved = CurvedAnimation(
        parent: animation,
        curve: TashilEasing.emphasizedDecelerate.curve,
        reverseCurve: TashilEasing.emphasizedAccelerate.curve,
      );
      final reduced = TashilMotion.reduced(ctx);
      final from = direction == TextDirection.rtl ? -1.0 : 1.0;
      return Directionality(
        textDirection: direction,
        child: reduced
            ? FadeTransition(opacity: animation, child: child)
            : SlideTransition(
                position:
                    Tween<Offset>(begin: Offset(from, 0), end: Offset.zero)
                        .animate(curved),
                child: child,
              ),
      );
    },
    pageBuilder: (ctx, _, __) {
      final theme = Theme.of(ctx);
      final panel = Align(
        alignment: AlignmentDirectional.centerEnd,
        child: Semantics(
          explicitChildNodes: true,
          scopesRoute: true,
          namesRoute: true,
          label: title,
          child: SizedBox(
            width: width,
            height: double.infinity,
            child: Material(
              color: theme.colorScheme.surfaceContainerLow,
              shape: const RoundedRectangleBorder(
                borderRadius: BorderRadiusDirectional.horizontal(
                  start: Radius.circular(TashilRadius.extraLarge),
                ),
              ),
              clipBehavior: Clip.antiAlias,
              child: SafeArea(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: const EdgeInsetsDirectional.only(
                        start: TashilSpacing.xl,
                        end: TashilSpacing.sm,
                        top: TashilSpacing.sm,
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child:
                                Text(title, style: theme.textTheme.titleLarge),
                          ),
                          IconButton(
                            tooltip: 'إغلاق',
                            onPressed: () => Navigator.of(ctx).pop(),
                            icon: const Icon(Icons.close_rounded),
                          ),
                        ],
                      ),
                    ),
                    Expanded(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.all(TashilSpacing.xl),
                        child: Builder(builder: builder),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      return PopScope(
        canPop: dismissOnBrowserBack,
        child: CallbackShortcuts(
          bindings: {
            const SingleActivator(LogicalKeyboardKey.escape): () =>
                Navigator.of(ctx).pop(),
          },
          child: Focus(
            autofocus: true,
            child: Stack(
              children: [
                Positioned.fill(
                  child: GestureDetector(
                    key: const ValueKey('tashil_side_sheet_scrim'),
                    behavior: HitTestBehavior.opaque,
                    onTap: () => Navigator.of(ctx).pop(),
                  ),
                ),
                panel,
              ],
            ),
          ),
        ),
      );
    },
  );
}
