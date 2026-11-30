import 'package:flutter/material.dart';

import '../../../core/design/layout.dart';
import '../../../core/design/motion.dart';
import '../../../core/design/semantic_colors.dart';
import '../../../core/design/tokens.dart';
import '../data/oos_chat_repository.dart';
import 'oos_chat_controller.dart';
import 'oos_chat_strings.dart';
import 'oos_saved_actions.dart';
import 'widgets/oos_chat_common.dart';
import 'widgets/oos_chat_composer.dart';
import 'widgets/oos_report_view.dart';
import 'widgets/oos_saved_reports_panel.dart';
import '../../../core/testing/test_semantics.dart';
import '../data/oos_chat_models.dart';

/// The OOS data chat: question thread, structured report answers, daily quota
/// and the status / error / disabled states. Owns its [OosChatController].
class OosChatWorkspace extends StatefulWidget {
  const OosChatWorkspace({super.key, required this.repository});

  final OosChatRepository repository;

  @override
  State<OosChatWorkspace> createState() => _OosChatWorkspaceState();
}

class _OosChatWorkspaceState extends State<OosChatWorkspace> {
  late final OosChatController _controller;
  final ScrollController _scroll = ScrollController();
  final Map<int, GlobalKey> _turnKeys = {};
  int _seenTurns = 0;
  int _seenLastTurnId = 0;
  bool _english = false;

  @override
  void initState() {
    super.initState();
    _controller = OosChatController(widget.repository)..addListener(_onChanged);
    _controller.init();
  }

  @override
  void dispose() {
    _controller
      ..removeListener(_onChanged)
      ..dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _onChanged() {
    if (!mounted) return;
    setState(() {});
    final lastId = _controller.turns.isEmpty ? 0 : _controller.turns.last.id;
    if (_controller.turns.length != _seenTurns || lastId != _seenLastTurnId) {
      _seenTurns = _controller.turns.length;
      _seenLastTurnId = lastId;
      WidgetsBinding.instance.addPostFrameCallback((_) => _revealLastTurn());
    }
  }

  /// The thread is a lazy list, so the newest turn may not be built yet. Jump
  /// near the end first, then align the turn to the top once it exists.
  void _revealLastTurn({bool jumped = false}) {
    if (!mounted || _controller.turns.isEmpty) return;
    final ctx = _turnKeys[_controller.turns.last.id]?.currentContext;
    if (ctx != null) {
      Scrollable.ensureVisible(
        ctx,
        alignment: 0,
        duration: TashilMotion.scaled(
          context,
          TashilEasing.standard.duration,
        ),
        curve: TashilEasing.standard.curve,
      );
      return;
    }
    if (!jumped && _scroll.hasClients) {
      _scroll.jumpTo(_scroll.position.maxScrollExtent);
      WidgetsBinding.instance
          .addPostFrameCallback((_) => _revealLastTurn(jumped: true));
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = _english ? OosChatStrings.en : OosChatStrings.ar;
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final textDirection = t.isEnglish ? TextDirection.ltr : TextDirection.rtl;

    return OosChatLanguage(
        english: _english,
        child: Directionality(
          textDirection: textDirection,
          child: LayoutBuilder(builder: (context, c) {
            final bp = TashilLayout.fromConstraints(c).size;
            final wide = bp >= TashilBreakpoint.expanded;
            // Larger system text needs proportionally more room; the page
            // scrolls, so a taller card is better than clipped controls.
            final textScale = MediaQuery.textScalerOf(context).scale(14) / 14;
            final height =
                (wide ? 720.0 : 600.0) * (textScale > 1 ? textScale * 0.9 : 1);
            final actions =
                OosSavedActions(controller: _controller, context: context);
            return DecoratedBox(
              key: const ValueKey('oos_chat_workspace'),
              decoration: BoxDecoration(
                color: cs.surfaceContainerLowest,
                borderRadius: TashilRadius.extraLargeBorder,
                border: Border.all(color: cs.outlineVariant),
              ),
              child: SizedBox(
                height: height,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _Header(
                      controller: _controller,
                      t: t,
                      onToggleLanguage: () =>
                          setState(() => _english = !_english),
                      onShowSaved:
                          wide ? null : () => _showSavedSheet(context, actions),
                    ),
                    Divider(height: 1, color: cs.outlineVariant),
                    Expanded(child: _body(context, t, wide, actions)),
                  ],
                ),
              ),
            );
          }),
        ));
  }

  Future<void> _showSavedSheet(
    BuildContext context,
    OosSavedActions actions,
  ) {
    final english = _english;
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      useSafeArea: true,
      builder: (sheetContext) => oosChatScope(
        english: english,
        child: FractionallySizedBox(
          heightFactor: 0.8,
          child: OosSavedReportsPanel(
            controller: _controller,
            actions: actions,
            onOpen: () => Navigator.of(sheetContext).maybePop(),
          ),
        ),
      ),
    );
  }

  Widget _body(
    BuildContext context,
    OosChatStrings t,
    bool wide,
    OosSavedActions actions,
  ) {
    switch (_controller.serviceState) {
      case OosChatServiceState.loading:
        return Padding(
          padding: TashilSpacing.allXl,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const LinearProgressIndicator(),
              const SizedBox(height: TashilSpacing.lg),
              Text(t.loadingService,
                  style: Theme.of(context).textTheme.bodyMedium),
            ],
          ),
        );
      case OosChatServiceState.disabled:
        return _DisabledState(onRetry: _controller.init, t: t);
      case OosChatServiceState.error:
        return Padding(
          padding: TashilSpacing.allXl,
          child: Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: OosBanner(
                bannerKey: const ValueKey('oos_service_error'),
                tone: TashilTone.error,
                icon: Icons.cloud_off_rounded,
                title: t.errorTitle,
                body: _errorText(_controller.serviceError, t),
                actions: [
                  FilledButton.tonal(
                    onPressed: _controller.init,
                    child: Text(t.retry),
                  ),
                ],
              ),
            ),
          ),
        );
      case OosChatServiceState.available:
        final main = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(child: _thread(context, t, actions)),
            if (_controller.quotaExhausted)
              Padding(
                padding: const EdgeInsetsDirectional.fromSTEB(
                  TashilSpacing.lg,
                  0,
                  TashilSpacing.lg,
                  TashilSpacing.md,
                ),
                child: OosBanner(
                  bannerKey: const ValueKey('oos_quota_banner'),
                  tone: TashilTone.warning,
                  icon: Icons.hourglass_bottom_rounded,
                  title: t.quotaTitle,
                  body: _controller.quota!.limit > 0
                      ? t.quotaBody(_controller.quota!.limit)
                      : t.quotaBodyNoLimit,
                ),
              ),
            Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(
                TashilSpacing.lg,
                TashilSpacing.sm,
                TashilSpacing.lg,
                TashilSpacing.md,
              ),
              child: OosChatComposer(
                onSend: _controller.ask,
                enabled: _controller.canAsk,
                sending: _controller.sending,
              ),
            ),
          ],
        );
        if (!wide) return main;
        return Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(child: main),
            VerticalDivider(
              width: 1,
              color: Theme.of(context).colorScheme.outlineVariant,
            ),
            SizedBox(
              width: 360,
              child: OosSavedReportsPanel(
                controller: _controller,
                actions: actions,
                onOpen: () {},
              ),
            ),
          ],
        );
    }
  }

  Widget _thread(
    BuildContext context,
    OosChatStrings t,
    OosSavedActions actions,
  ) {
    if (_controller.turns.isEmpty) {
      return _EmptyThread(
        suggestions: _controller.examples.isNotEmpty
            ? _controller.examples
            : t.defaultSuggestions,
        enabled: _controller.canAsk,
        onPick: _controller.ask,
        t: t,
      );
    }
    return ListView.builder(
      key: const ValueKey('oos_thread'),
      controller: _scroll,
      padding: TashilSpacing.allLg,
      itemCount: _controller.turns.length,
      itemBuilder: (context, i) {
        final turn = _controller.turns[i];
        final key = _turnKeys.putIfAbsent(turn.id, GlobalKey.new);
        return Padding(
          key: key,
          padding: const EdgeInsetsDirectional.only(bottom: TashilSpacing.xl),
          child: _TurnView(
            turn: turn,
            t: t,
            onRetry: () => _controller.retry(turn),
            actions: actions,
            controller: _controller,
          ),
        );
      },
    );
  }
}

String _errorText(OosChatException? e, OosChatStrings t) {
  if (e == null) return t.errorGeneric;
  switch (e.kind) {
    case OosChatFailureKind.network:
      return t.errorNetwork;
    case OosChatFailureKind.unauthorized:
      return t.errorUnauthorized;
    case OosChatFailureKind.badRequest:
    case OosChatFailureKind.server:
      return e.message.isNotEmpty ? e.message : t.errorGeneric;
    default:
      return t.errorGeneric;
  }
}

class _Header extends StatelessWidget {
  const _Header({
    required this.controller,
    required this.t,
    required this.onToggleLanguage,
    this.onShowSaved,
  });

  final OosChatController controller;
  final OosChatStrings t;
  final VoidCallback onToggleLanguage;
  final VoidCallback? onShowSaved;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final q = controller.quota;
    final showQuota =
        controller.serviceState == OosChatServiceState.available && q != null;
    final OosToneColors? tone = !showQuota
        ? null
        : q.exhausted
            ? OosToneColors.forTone(context, TashilTone.error)
            : (q.limit > 0 && q.remaining <= 5)
                ? OosToneColors.forTone(context, TashilTone.warning)
                : null;
    final stackToggle = MediaQuery.textScalerOf(context).scale(14) / 14 > 1.3;
    final toggle = Tooltip(
      message: t.languageToggleTooltip,
      child: TextButton.icon(
        key: const ValueKey('oos_language_toggle'),
        style: TextButton.styleFrom(
          minimumSize: const Size(0, TashilSizes.minPointer),
        ),
        onPressed: onToggleLanguage,
        icon: const Icon(Icons.translate_rounded, size: TashilSizes.iconDense),
        label: Text(t.languageToggle),
      ),
    );
    return Padding(
      padding: TashilSpacing.allLg,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              DecoratedBox(
                decoration: BoxDecoration(
                  color: cs.primaryContainer,
                  borderRadius: TashilRadius.mediumBorder,
                ),
                child: Padding(
                  padding: TashilSpacing.allMd,
                  child: Icon(Icons.auto_awesome_rounded,
                      color: cs.onPrimaryContainer, size: TashilSizes.icon),
                ),
              ),
              const SizedBox(width: TashilSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Semantics(
                      header: true,
                      child: Text(t.title, style: theme.textTheme.titleLarge),
                    ),
                    const SizedBox(height: TashilSpacing.xs),
                    Text(
                      t.subtitle,
                      style: theme.textTheme.bodySmall
                          ?.copyWith(color: cs.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
              if (!stackToggle) ...[
                const SizedBox(width: TashilSpacing.sm),
                toggle,
              ],
            ],
          ),
          if (showQuota || stackToggle) ...[
            const SizedBox(height: TashilSpacing.md),
            Wrap(
              spacing: TashilSpacing.md,
              runSpacing: TashilSpacing.sm,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (stackToggle) toggle,
                if (showQuota)
                  Semantics(
                    label: t.quotaLabel,
                    child: OosTag(
                      key: const ValueKey('oos_quota_chip'),
                      label: t.quotaChip(q.remaining, q.limit),
                      icon: Icons.bolt_rounded,
                      colors: tone,
                    ),
                  ),
                if (onShowSaved != null)
                  TestSemantics.button(
                    identifier: TestIds.oosChatSavedToggle,
                    label: t.savedTitleCount(controller.saved.length),
                    onPressed: onShowSaved,
                    child: TextButton.icon(
                      key: const ValueKey('oos_saved_toggle'),
                      style: TextButton.styleFrom(
                        minimumSize: const Size(0, TashilSizes.minPointer),
                      ),
                      onPressed: onShowSaved,
                      icon: const Icon(Icons.bookmarks_rounded,
                          size: TashilSizes.iconDense),
                      label: Text(t.savedTitleCount(controller.saved.length)),
                    ),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _DisabledState extends StatelessWidget {
  const _DisabledState({required this.onRetry, required this.t});

  final VoidCallback onRetry;
  final OosChatStrings t;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return Center(
      key: const ValueKey('oos_disabled'),
      child: SingleChildScrollView(
        padding: TashilSpacing.allXl,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DecoratedBox(
                decoration: BoxDecoration(
                  color: cs.surfaceContainerHigh,
                  shape: BoxShape.circle,
                ),
                child: Padding(
                  padding: TashilSpacing.allLg,
                  child: Icon(Icons.power_settings_new_rounded,
                      size: 40, color: cs.onSurfaceVariant),
                ),
              ),
              const SizedBox(height: TashilSpacing.lg),
              Text(
                t.disabledTitle,
                textAlign: TextAlign.center,
                style: theme.textTheme.titleLarge,
              ),
              const SizedBox(height: TashilSpacing.sm),
              Text(
                t.disabledBody,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium
                    ?.copyWith(color: cs.onSurfaceVariant),
              ),
              const SizedBox(height: TashilSpacing.xl),
              OutlinedButton.icon(
                onPressed: onRetry,
                icon: const Icon(Icons.refresh_rounded,
                    size: TashilSizes.iconDense),
                label: Text(t.checkAgain),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _EmptyThread extends StatelessWidget {
  const _EmptyThread({
    required this.suggestions,
    required this.enabled,
    required this.onPick,
    required this.t,
  });

  final List<String> suggestions;
  final bool enabled;
  final ValueChanged<String> onPick;
  final OosChatStrings t;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return Center(
      child: SingleChildScrollView(
        padding: TashilSpacing.allLg,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Icon(Icons.forum_rounded, size: 48, color: cs.primary),
              const SizedBox(height: TashilSpacing.md),
              Text(t.emptyTitle,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.titleMedium),
              const SizedBox(height: TashilSpacing.xs),
              Text(
                t.emptyMessage,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium
                    ?.copyWith(color: cs.onSurfaceVariant),
              ),
              const SizedBox(height: TashilSpacing.xl),
              for (final s in suggestions)
                Padding(
                  padding: const EdgeInsetsDirectional.only(
                      bottom: TashilSpacing.sm),
                  child: _SuggestionTile(
                    text: s,
                    onTap: enabled ? () => onPick(s) : null,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SuggestionTile extends StatelessWidget {
  const _SuggestionTile({required this.text, required this.onTap});

  final String text;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return Material(
      color: cs.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: TashilRadius.mediumBorder,
        side: BorderSide(color: cs.outlineVariant),
      ),
      child: InkWell(
        key: ValueKey('oos_suggestion_$text'),
        customBorder: const RoundedRectangleBorder(
            borderRadius: TashilRadius.mediumBorder),
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: TashilSizes.minTouch),
          child: Padding(
            padding: const EdgeInsetsDirectional.symmetric(
              horizontal: TashilSpacing.lg,
              vertical: TashilSpacing.md,
            ),
            child: Row(
              children: [
                Icon(Icons.north_east_rounded,
                    size: TashilSizes.iconDense, color: cs.primary),
                const SizedBox(width: TashilSpacing.md),
                Expanded(child: Text(text, style: theme.textTheme.bodyMedium)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _TurnView extends StatelessWidget {
  const _TurnView({
    required this.turn,
    required this.t,
    required this.onRetry,
    required this.actions,
    required this.controller,
  });

  final OosChatTurn turn;
  final OosChatStrings t;
  final VoidCallback onRetry;
  final OosSavedActions actions;
  final OosChatController controller;

  Widget? _badge() {
    if (!turn.fromSaved) return null;
    return OosTag(
      key: const ValueKey('oos_saved_badge'),
      label: t.savedSnapshotBanner,
      icon: Icons.bookmark_rounded,
    );
  }

  List<Widget> _reportActions(BuildContext context) {
    final report = turn.report!;
    final savedId = turn.savedId;
    final saved = savedId == null
        ? null
        : controller.saved.where((s) => s.id == savedId).firstOrNull;
    final out = <Widget>[];
    if (savedId == null) {
      if (report.status == OosReportStatus.ok) {
        out.add(TestSemantics.button(
          identifier: TestIds.oosChatSave,
          label: t.save,
          onPressed: turn.saving ? null : () => actions.save(turn),
          child: FilledButton.tonalIcon(
            key: ValueKey('oos_save_${turn.id}'),
            style: FilledButton.styleFrom(
              minimumSize: const Size(0, TashilSizes.minPointer),
            ),
            onPressed: turn.saving ? null : () => actions.save(turn),
            icon: turn.saving
                ? const SizedBox.square(
                    dimension: TashilSizes.iconDense,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.bookmark_add_rounded,
                    size: TashilSizes.iconDense),
            label: Text(t.save),
          ),
        ));
      }
    } else {
      out.add(OosTag(
        key: ValueKey('oos_saved_tag_${turn.id}'),
        label: saved != null ? '${t.saved}: ${saved.title}' : t.saved,
        icon: Icons.bookmark_added_rounded,
      ));
      if (saved != null) {
        final busy = controller.busySavedIds.contains(saved.id);
        final blocked = busy || controller.sending || controller.quotaExhausted;
        out.add(OutlinedButton.icon(
          key: ValueKey('oos_rerun_${turn.id}'),
          style: OutlinedButton.styleFrom(
            minimumSize: const Size(0, TashilSizes.minPointer),
          ),
          onPressed: blocked ? null : () => actions.rerun(saved.id),
          icon: const Icon(Icons.refresh_rounded, size: TashilSizes.iconDense),
          label: Text(t.rerun),
        ));
      }
    }
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: Semantics(
              label: '${t.you}: ${turn.question}',
              child: DecoratedBox(
                key: ValueKey('oos_question_${turn.id}'),
                decoration: BoxDecoration(
                  color: cs.primaryContainer,
                  borderRadius: TashilRadius.largeBorder,
                ),
                child: Padding(
                  padding: TashilSpacing.allLg,
                  child: Text(
                    turn.question,
                    style: theme.textTheme.bodyLarge
                        ?.copyWith(color: cs.onPrimaryContainer),
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: TashilSpacing.md),
        switch (turn.status) {
          OosTurnStatus.pending => _Pending(t: t),
          OosTurnStatus.done => OosReportView(
              report: turn.report!,
              badge: _badge(),
              actions: _reportActions(context),
            ),
          OosTurnStatus.failed => _Failure(turn: turn, t: t, onRetry: onRetry),
        },
      ],
    );
  }
}

class _Pending extends StatelessWidget {
  const _Pending({required this.t});

  final OosChatStrings t;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Semantics(
      liveRegion: true,
      label: t.thinking,
      child: Padding(
        key: const ValueKey('oos_pending'),
        padding: TashilSpacing.allLg,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const LinearProgressIndicator(),
            const SizedBox(height: TashilSpacing.md),
            Text(t.thinking, style: theme.textTheme.bodyMedium),
          ],
        ),
      ),
    );
  }
}

class _Failure extends StatelessWidget {
  const _Failure({
    required this.turn,
    required this.t,
    required this.onRetry,
  });

  final OosChatTurn turn;
  final OosChatStrings t;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final e = turn.error;
    final kind = e?.kind;
    if (kind == OosChatFailureKind.quotaExceeded) {
      final limit = e?.quota?.limit ?? 0;
      return OosBanner(
        bannerKey: const ValueKey('oos_error_quota'),
        tone: TashilTone.warning,
        icon: Icons.hourglass_bottom_rounded,
        title: t.quotaTitle,
        body: limit > 0 ? t.quotaBody(limit) : t.quotaBodyNoLimit,
      );
    }
    final canRetry = kind == OosChatFailureKind.network ||
        kind == OosChatFailureKind.server ||
        kind == OosChatFailureKind.badRequest;
    return OosBanner(
      bannerKey: const ValueKey('oos_error_generic'),
      tone: TashilTone.error,
      icon: Icons.error_outline_rounded,
      title: t.errorTitle,
      body: _errorText(e, t),
      actions: [
        if (canRetry)
          FilledButton.tonal(onPressed: onRetry, child: Text(t.retry)),
      ],
    );
  }
}
