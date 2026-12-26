import 'package:pa_core/core/models/moved.dart';
import 'package:pa_core/core/network/progress_port.dart';

/// An in-memory [ProgressPort] for the tests of both apps: it records each
/// write as a line in [calls] and throws [error] from every call when set.
class FakeProgress implements ProgressPort {
  FakeProgress({this.rows = const [], List<ProgressEntry>? entries})
    : entries = entries ?? [];

  List<MovedRow> rows;
  List<ProgressEntry> entries;
  final calls = <String>[];
  ProgressException? error;

  /// The commitments that are a triage's own: a sentence answers the triage.
  Set<String> triageRoutines = {};

  void _check([String? call]) {
    if (error != null) throw error!;
    if (call != null) calls.add(call);
  }

  @override
  Future<ProgressEntry?> sayOnCommitment(String routineId, String text) async {
    _check('commitment $routineId: $text');
    if (triageRoutines.contains(routineId)) return null;
    final e = ProgressEntry(id: 'p${calls.length}', text: text);
    entries = [e, ...entries];
    return e;
  }

  @override
  Future<String> sayOnMatter(String matterId, String text) async {
    _check('matter $matterId: $text');
    return 'e${calls.length}';
  }

  @override
  Future<void> undoOnCommitment(String routineId, String entryId) async {
    _check('undo commitment $routineId $entryId');
    entries = [for (final e in entries) if (e.id != entryId) e];
  }

  @override
  Future<void> undoOnMatter(String matterId, String entryId) async =>
      _check('undo matter $matterId $entryId');

  @override
  Future<List<ProgressEntry>> history(String routineId) async {
    _check();
    return entries;
  }

  @override
  Future<List<MovedRow>> moved({int days = 7}) async {
    _check();
    return rows;
  }
}
