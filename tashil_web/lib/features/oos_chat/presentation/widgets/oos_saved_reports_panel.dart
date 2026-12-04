import 'package:flutter/material.dart';

import '../../../../core/design/semantic_colors.dart';
import '../../../../core/design/tokens.dart';
import '../../data/oos_chat_models.dart';
import '../oos_chat_controller.dart';
import '../oos_chat_strings.dart';
import '../oos_saved_actions.dart';
import 'oos_chat_common.dart';

/// Saved reports of the current user: pinned first, then newest. Listens to
/// the [controller] so every mutation shows up immediately.
class OosSavedReportsPanel extends StatelessWidget {
  const OosSavedReportsPanel({
    super.key,
    required this.controller,
    required this.actions,
    required this.onOpen,
    this.showTitle = true,
  });

  final OosChatController controller;
  final OosSavedActions actions;

  /// Called after a report is opened in the thread (a sheet closes itself).
  final VoidCallback onOpen;
  final bool showTitle;

  @override
  Widget build(BuildContext context) {
    final t = OosChatStrings.of(context);
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final items = controller.saved;
        return Column(
          key: const ValueKey('oos_saved_panel'),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(
                TashilSpacing.lg,
                TashilSpacing.md,
                TashilSpacing.sm,
                TashilSpacing.sm,
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (showTitle)
                          Semantics(
                            header: true,
                            child: Text(
                              t.savedTitleCount(items.length),
                              style: theme.textTheme.titleMedium,
                            ),
                          ),
                        Row(
                          children: [
                            Icon(Icons.lock_outline_rounded,
                                size: TashilSizes.iconDense,
                                color: cs.onSurfaceVariant),
                            const SizedBox(width: TashilSpacing.xs),
                            Text(
                              t.savedPrivate,
                              style: theme.textTheme.bodySmall
                                  ?.copyWith(color: cs.onSurfaceVariant),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    key: const ValueKey('oos_saved_refresh'),
                    tooltip: t.refresh,
                    constraints: const BoxConstraints(
                      minWidth: TashilSizes.minTouch,
                      minHeight: TashilSizes.minTouch,
                    ),
                    onPressed: controller.savedLoading
                        ? null
                        : controller.refreshSaved,
                    icon: const Icon(Icons.refresh_rounded),
                  ),
                ],
              ),
            ),
            if (controller.savedLoading)
              const LinearProgressIndicator(minHeight: 2),
            Divider(height: 1, color: cs.outlineVariant),
            Expanded(child: _body(context, t, items)),
          ],
        );
      },
    );
  }

  Widget _body(
      BuildContext context, OosChatStrings t, List<OosSavedReport> items) {
    if (controller.savedError != null && items.isEmpty) {
      return Padding(
        padding: TashilSpacing.allLg,
        child: Align(
          alignment: Alignment.topCenter,
          child: OosBanner(
            bannerKey: const ValueKey('oos_saved_error'),
            tone: TashilTone.error,
            icon: Icons.error_outline_rounded,
            title: t.savedLoadError,
            actions: [
              FilledButton.tonal(
                onPressed: controller.refreshSaved,
                child: Text(t.retry),
              ),
            ],
          ),
        ),
      );
    }
    if (items.isEmpty) {
      if (controller.savedLoading) return const SizedBox.shrink();
      return Center(
        key: const ValueKey('oos_saved_empty'),
        child: Padding(
          padding: TashilSpacing.allXl,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.bookmarks_rounded,
                  size: 40, color: Theme.of(context).colorScheme.outline),
              const SizedBox(height: TashilSpacing.md),
              Text(t.savedEmptyTitle,
                  style: Theme.of(context).textTheme.titleSmall),
              const SizedBox(height: TashilSpacing.xs),
              Text(
                t.savedEmptyBody,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant),
              ),
            ],
          ),
        ),
      );
    }
    return ListView.separated(
      key: const ValueKey('oos_saved_list'),
      padding: TashilSpacing.allMd,
      itemCount: items.length,
      separatorBuilder: (_, __) => const SizedBox(height: TashilSpacing.sm),
      itemBuilder: (context, i) {
        final item = items[i];
        return _SavedTile(
          key: ValueKey('oos_saved_${item.id}'),
          item: item,
          busy: controller.busySavedIds.contains(item.id),
          rerunBlocked: controller.sending || controller.quotaExhausted,
          t: t,
          onOpen: () {
            controller.openSaved(item);
            onOpen();
          },
          onTogglePin: () => actions.togglePin(item),
          onRename: () => actions.rename(item),
          onRerun: () {
            onOpen();
            actions.rerun(item.id);
          },
          onToggleMode: () => actions.toggleMode(item),
          onDelete: () => actions.delete(item),
        );
      },
    );
  }
}

class _SavedTile extends StatelessWidget {
  const _SavedTile({
    super.key,
    required this.item,
    required this.busy,
    required this.rerunBlocked,
    required this.t,
    required this.onOpen,
    required this.onTogglePin,
    required this.onRename,
    required this.onRerun,
    required this.onToggleMode,
    required this.onDelete,
  });

  final OosSavedReport item;
  final bool busy;
  final bool rerunBlocked;
  final OosChatStrings t;
  final VoidCallback onOpen;
  final VoidCallback onTogglePin;
  final VoidCallback onRename;
  final VoidCallback onRerun;
  final VoidCallback onToggleMode;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final when = item.lastRunAt ?? item.updatedAt;
    final isRerun = item.mode == OosSaveMode.rerun;
    return Material(
      color: item.pinned ? cs.secondaryContainer : cs.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: TashilRadius.mediumBorder,
        side: BorderSide(
          color: item.pinned ? cs.secondary : cs.outlineVariant,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: InkWell(
                      key: ValueKey('oos_saved_open_${item.id}'),
                      onTap: busy ? null : onOpen,
                      child: Semantics(
                        button: true,
                        label: '${t.open}: ${item.title}',
                        child: Padding(
                          padding: const EdgeInsetsDirectional.fromSTEB(
                            TashilSpacing.lg,
                            TashilSpacing.md,
                            TashilSpacing.sm,
                            TashilSpacing.md,
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                item.title,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.titleSmall,
                              ),
                              if (item.question.isNotEmpty) ...[
                                const SizedBox(height: TashilSpacing.xs),
                                Text(
                                  item.question,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.bodySmall
                                      ?.copyWith(color: cs.onSurfaceVariant),
                                ),
                              ],
                              const SizedBox(height: TashilSpacing.sm),
                              Wrap(
                                spacing: TashilSpacing.sm,
                                runSpacing: TashilSpacing.xs,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  OosTag(
                                    label:
                                        isRerun ? t.modeRerun : t.modeSnapshot,
                                    icon: isRerun
                                        ? Icons.sync_rounded
                                        : Icons.photo_camera_rounded,
                                  ),
                                  if (when != null)
                                    Text(
                                      '${t.lastRun}: ${oosFormatStamp(when)}',
                                      style: theme.textTheme.labelSmall
                                          ?.copyWith(
                                              color: cs.onSurfaceVariant),
                                    ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  Column(
                    children: [
                      IconButton(
                        key: ValueKey('oos_saved_pin_${item.id}'),
                        tooltip: item.pinned ? t.unpin : t.pin,
                        color: item.pinned ? cs.primary : cs.outline,
                        constraints: const BoxConstraints(
                          minWidth: TashilSizes.minTouch,
                          minHeight: TashilSizes.minTouch,
                        ),
                        onPressed: busy ? null : onTogglePin,
                        icon: const Icon(Icons.push_pin_rounded),
                      ),
                    ],
                  ),
                ],
              ),
              Padding(
                padding: const EdgeInsetsDirectional.fromSTEB(
                  TashilSpacing.sm,
                  0,
                  TashilSpacing.sm,
                  TashilSpacing.xs,
                ),
                child: Wrap(
                  alignment: WrapAlignment.end,
                  children: [
                    _ActionButton(
                      key: ValueKey('oos_saved_rerun_${item.id}'),
                      tooltip: t.rerun,
                      icon: Icons.refresh_rounded,
                      onPressed: busy || rerunBlocked ? null : onRerun,
                    ),
                    _ActionButton(
                      key: ValueKey('oos_saved_rename_${item.id}'),
                      tooltip: t.rename,
                      icon: Icons.edit_rounded,
                      onPressed: busy ? null : onRename,
                    ),
                    _ActionButton(
                      key: ValueKey('oos_saved_mode_${item.id}'),
                      tooltip: isRerun ? t.switchToSnapshot : t.switchToRerun,
                      icon: isRerun
                          ? Icons.photo_camera_rounded
                          : Icons.sync_rounded,
                      onPressed: busy ? null : onToggleMode,
                    ),
                    _ActionButton(
                      key: ValueKey('oos_saved_delete_${item.id}'),
                      tooltip: t.delete,
                      icon: Icons.delete_rounded,
                      color: cs.error,
                      onPressed: busy ? null : onDelete,
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (busy)
            const Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: LinearProgressIndicator(minHeight: 3),
            ),
        ],
      ),
    );
  }
}

class _ActionButton extends StatelessWidget {
  const _ActionButton({
    super.key,
    required this.tooltip,
    required this.icon,
    required this.onPressed,
    this.color,
  });

  final String tooltip;
  final IconData icon;
  final VoidCallback? onPressed;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: tooltip,
      color: color,
      constraints: const BoxConstraints(
        minWidth: TashilSizes.minTouch,
        minHeight: TashilSizes.minTouch,
      ),
      onPressed: onPressed,
      icon: Icon(icon),
    );
  }
}
