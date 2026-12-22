import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pa_core/core/models/triage.dart';
import 'package:pa_core/core/network/triage_port.dart';
import 'package:voice_agent/core/providers/agenda_changes_provider.dart';

/// The open triages by their commitment's id; empty when they cannot be read,
/// so a screen shows its rows as plain tasks. Read again whenever the agenda
/// changes (a tick, a swipe, a triage answered).
final openTriagesProvider = FutureProvider<TriagesByRoutine>((ref) async {
  ref.watch(agendaChangesProvider);
  try {
    final open = await ref.watch(triagePortProvider).open();
    return {for (final t in open) t.routineId: t};
  } on TriageException {
    return const {};
  }
});

/// The open triage held in [matterId], null without one.
Triage? triageOfMatter(TriagesByRoutine open, String matterId) {
  for (final t in open.values) {
    if (t.matterId == matterId ||
        (t.subjectKind == 'matter' && t.subjectId == matterId)) {
      return t;
    }
  }
  return null;
}
