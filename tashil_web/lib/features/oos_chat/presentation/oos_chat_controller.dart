import 'package:flutter/foundation.dart';

import '../data/oos_chat_models.dart';
import '../data/oos_chat_repository.dart';

enum OosChatServiceState { loading, available, disabled, error }

enum OosTurnStatus { pending, done, failed }

/// One question in the thread and its outcome.
class OosChatTurn {
  OosChatTurn({
    required this.id,
    required this.question,
    this.savedId,
    this.fromSaved = false,
  });

  final int id;
  final String question;
  OosTurnStatus status = OosTurnStatus.pending;
  OosReport? report;
  OosChatException? error;

  /// Id of the saved report this turn is stored as (null when unsaved).
  String? savedId;

  /// True when the turn was opened from the saved list rather than asked.
  final bool fromSaved;
  bool saving = false;
}

class OosChatController extends ChangeNotifier {
  OosChatController(this.repository);

  final OosChatRepository repository;

  OosChatServiceState serviceState = OosChatServiceState.loading;
  OosChatException? serviceError;
  OosQuota? quota;
  List<String> examples = const [];
  final List<OosChatTurn> turns = [];

  List<OosSavedReport> saved = const [];
  bool savedLoading = false;
  OosChatException? savedError;
  final Set<String> busySavedIds = {};

  bool _disposed = false;
  int _nextTurnId = 1;

  bool get sending => turns.any((t) => t.status == OosTurnStatus.pending);
  bool get quotaExhausted => quota?.exhausted ?? false;
  bool get canAsk =>
      serviceState == OosChatServiceState.available &&
      !sending &&
      !quotaExhausted;

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  @override
  void notifyListeners() {
    if (!_disposed) super.notifyListeners();
  }

  /// Probes the service with the cheap quota read. 404 / 501 / 503 means the
  /// backend chat is switched off, which is a normal state, not an error.
  Future<void> init() async {
    serviceState = OosChatServiceState.loading;
    serviceError = null;
    notifyListeners();
    try {
      quota = await repository.quota();
      serviceState = OosChatServiceState.available;
      notifyListeners();
      await Future.wait([_loadExamples(), refreshSaved()]);
    } on OosChatException catch (e) {
      serviceError = e;
      serviceState = e.kind == OosChatFailureKind.disabled
          ? OosChatServiceState.disabled
          : OosChatServiceState.error;
      notifyListeners();
    }
  }

  Future<void> _loadExamples() async {
    final ex = await repository.exampleQuestions();
    examples = ex.take(4).toList();
    notifyListeners();
  }

  void _noteFailure(OosChatException e) {
    if (e.kind == OosChatFailureKind.disabled) {
      serviceState = OosChatServiceState.disabled;
      serviceError = e;
    }
  }

  void _applyQuota(OosQuota? q) {
    if (q != null) quota = q;
  }

  // Asking

  Future<void> ask(String raw) async {
    final question = raw.trim();
    if (question.isEmpty || !canAsk) return;
    final turn = OosChatTurn(id: _nextTurnId++, question: question);
    turns.add(turn);
    notifyListeners();
    await _run(turn);
  }

  Future<void> retry(OosChatTurn turn) async {
    if (sending || turn.status != OosTurnStatus.failed) return;
    turn
      ..status = OosTurnStatus.pending
      ..error = null;
    notifyListeners();
    await _run(turn);
  }

  Future<void> _run(OosChatTurn turn) async {
    try {
      final report = await repository.ask(turn.question);
      turn
        ..report = report
        ..status = OosTurnStatus.done;
      _applyQuota(report.quota);
    } on OosChatException catch (e) {
      turn
        ..error = e
        ..status = OosTurnStatus.failed;
      if (e.kind == OosChatFailureKind.quotaExceeded) {
        final q = e.quota ?? quota;
        if (q != null) {
          quota = OosQuota(
            limit: q.limit,
            used: q.limit,
            remaining: 0,
            dayUtc: q.dayUtc,
            resetAt: q.resetAt,
          );
        }
      }
      _noteFailure(e);
    }
    notifyListeners();
  }

  void removeTurn(OosChatTurn turn) {
    turns.remove(turn);
    notifyListeners();
  }

  // Saved reports

  Future<void> refreshSaved() async {
    savedLoading = true;
    savedError = null;
    notifyListeners();
    try {
      saved = await repository.listReports();
    } on OosChatException catch (e) {
      savedError = e;
      _noteFailure(e);
    }
    savedLoading = false;
    notifyListeners();
  }

  Future<OosChatException?> saveTurn(
    OosChatTurn turn, {
    required String title,
    required OosSaveMode mode,
  }) async {
    final report = turn.report;
    if (report == null || turn.saving || turn.savedId != null) return null;
    turn.saving = true;
    notifyListeners();
    try {
      final created = await repository.saveReport(
        title: title,
        report: report,
        mode: mode,
      );
      turn.savedId = created.id;
      saved = [created, ...saved.where((s) => s.id != created.id)]
        ..sort(OosSavedReport.compare);
      return null;
    } on OosChatException catch (e) {
      _noteFailure(e);
      return e;
    } finally {
      turn.saving = false;
      notifyListeners();
    }
  }

  /// Shows a saved report in the thread without a new question.
  OosChatTurn? openSaved(OosSavedReport item) {
    final existing = turns.where((t) =>
        t.fromSaved &&
        t.savedId == item.id &&
        t.report != null &&
        identical(t.report, item.snapshot));
    if (existing.isNotEmpty) {
      final t = existing.first;
      turns
        ..remove(t)
        ..add(t);
      notifyListeners();
      return t;
    }
    final snap = item.snapshot;
    final turn = OosChatTurn(
      id: _nextTurnId++,
      question: item.question,
      savedId: item.id,
      fromSaved: true,
    );
    if (snap == null) {
      turn
        ..status = OosTurnStatus.failed
        ..error = const OosChatException(OosChatFailureKind.notFound);
    } else {
      turn
        ..report = snap
        ..status = OosTurnStatus.done;
    }
    turns.add(turn);
    notifyListeners();
    return turn;
  }

  Future<OosChatException?> rerunSaved(String id) async {
    if (busySavedIds.contains(id) || sending || quotaExhausted) return null;
    final item = saved.firstWhere((s) => s.id == id);
    final turn = OosChatTurn(
      id: _nextTurnId++,
      question: item.question,
      savedId: id,
      fromSaved: true,
    );
    turns.add(turn);
    busySavedIds.add(id);
    notifyListeners();
    try {
      final updated = await repository.rerunReport(id);
      final snap = updated.snapshot;
      turn
        ..report = snap
        ..status = snap == null ? OosTurnStatus.failed : OosTurnStatus.done;
      _applyQuota(snap?.quota);
      _replaceSaved(updated);
      return null;
    } on OosChatException catch (e) {
      turn
        ..error = e
        ..status = OosTurnStatus.failed;
      if (e.kind == OosChatFailureKind.quotaExceeded) {
        final q = e.quota ?? quota;
        if (q != null) {
          quota = OosQuota(
            limit: q.limit,
            used: q.limit,
            remaining: 0,
            dayUtc: q.dayUtc,
            resetAt: q.resetAt,
          );
        }
      }
      _noteFailure(e);
      return e;
    } finally {
      busySavedIds.remove(id);
      notifyListeners();
    }
  }

  Future<OosChatException?> rename(String id, String title) =>
      _patch(id, title: title);

  Future<OosChatException?> setPinned(String id, bool pinned) =>
      _patch(id, pinned: pinned);

  Future<OosChatException?> setMode(String id, OosSaveMode mode) =>
      _patch(id, mode: mode);

  Future<OosChatException?> _patch(
    String id, {
    String? title,
    bool? pinned,
    OosSaveMode? mode,
  }) async {
    if (busySavedIds.contains(id)) return null;
    busySavedIds.add(id);
    notifyListeners();
    try {
      final updated = await repository.updateReport(
        id,
        title: title,
        pinned: pinned,
        mode: mode,
      );
      _replaceSaved(updated, keepSnapshot: true);
      return null;
    } on OosChatException catch (e) {
      _noteFailure(e);
      if (e.kind == OosChatFailureKind.notFound) {
        saved = saved.where((s) => s.id != id).toList();
      }
      return e;
    } finally {
      busySavedIds.remove(id);
      notifyListeners();
    }
  }

  Future<OosChatException?> delete(String id) async {
    if (busySavedIds.contains(id)) return null;
    busySavedIds.add(id);
    notifyListeners();
    try {
      await repository.deleteReport(id);
      _forget(id);
      return null;
    } on OosChatException catch (e) {
      _noteFailure(e);
      if (e.kind == OosChatFailureKind.notFound) _forget(id);
      return e;
    } finally {
      busySavedIds.remove(id);
      notifyListeners();
    }
  }

  void _forget(String id) {
    saved = saved.where((s) => s.id != id).toList();
    turns.removeWhere((t) => t.fromSaved && t.savedId == id);
    for (final t in turns) {
      if (t.savedId == id) t.savedId = null;
    }
  }

  void _replaceSaved(OosSavedReport updated, {bool keepSnapshot = false}) {
    final previous = saved.where((s) => s.id == updated.id);
    final prevSnap = previous.isEmpty ? null : previous.first.snapshot;
    final merged =
        prevSnap != null && (keepSnapshot || updated.snapshot == null)
            ? updated.copyWith(snapshot: prevSnap)
            : updated;
    saved = [
      for (final s in saved)
        if (s.id == merged.id) merged else s,
    ]..sort(OosSavedReport.compare);
  }
}
