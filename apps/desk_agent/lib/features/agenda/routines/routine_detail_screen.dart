import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:desk_agent/core/shortcuts/shortcut_scope.dart';
import 'package:pa_core/core/models/opened.dart';
import 'package:pa_core/core/openings/opening_watch.dart';

import 'package:desk_agent/core/page_request.dart';
import 'package:desk_agent/features/common/routines/routines_providers.dart';
import 'package:desk_agent/features/common/commitment_actions.dart';
import 'package:desk_agent/features/common/routines/routine_editor.dart';

/// A routine's page (A10): its term, steps and ticks, and its actions —
/// Wstrzymaj / Wznów, Zakończ (a recurring one, after a chosen last
/// day), Do archiwum; a one-off or some-day one is ticked here; a tick in the
/// history is undone with Cofnij.
///
/// It is also where it is edited (Z8 D2): the name, the description, the term
/// and the steps are fields; "Zapisz" (⌘S, ⌘↩) shows once something changed,
/// and leaving with unsaved changes asks first. One that ended or is in the
/// archive is only shown.
class RoutineDetailScreen extends ConsumerWidget {
  const RoutineDetailScreen({
    super.key,
    required this.routineId,
    this.fromMatterId,
    this.edit = false,
  });

  /// Opens with the cursor in the name, when it may be edited (E on its row,
  /// Z7 D1).
  final bool edit;

  final String routineId;

  /// The matter whose page opened this one (A34 D3): its link goes back.
  final String? fromMatterId;

  // ⌘R reads the routine again (A29); ⌘S and ⌘↩ save (Z8 D3).
  @override
  Widget build(BuildContext context, WidgetRef ref) => OpeningWatch(
    kind: OpenedKind.commitment,
    id: routineId,
    child: RoutineEditor(
      routineId: routineId,
      fromMatterId: fromMatterId,
      edit: edit,
      builder: (context, editor) => ShortcutScope(
        onRefresh: () => ref.invalidate(routineDetailProvider(routineId)),
        onEdit: editor.editable ? editor.edit : null,
        onSave: editor.save,
        onFocusField: editor.focusField,
        child: _page(context, ref, editor),
      ),
    ),
  );

  Widget _page(BuildContext context, WidgetRef ref, RoutineEditorState editor) {
    final d = ref.watch(routineDetailProvider(routineId)).valueOrNull;
    // Taken now: the talk may close after this page is gone.
    final container = ProviderScope.containerOf(context, listen: false);
    return Scaffold(
      appBar: AppBar(
        // The name is the first field of the page.
        title: Text(
          editor.editable
              ? (d!.routine.isRecurring ? 'Rutyna' : 'Zadanie')
              : d?.routine.name ?? 'Rutyna',
        ),
        actions: [
          // A talk with the agent about this commitment (A28 D6; the
          // owner's "w zadaniu nie mogę rozpocząć rozmowy z agentem"): a new
          // thread beside the rail, in its matter when it has one, with the
          // line naming it in the field, as "Porozmawiaj" on a row (A23).
          if (d != null)
            TextButton.icon(
              key: const Key('routine-talk'),
              onPressed: () => requestPage(
                ref,
                TalkPageRequest(
                  text: talkLine(d.routine.name),
                  matterId: d.routine.matterId,
                  matterTitle: d.routine.matterTitle,
                  onClosed: () =>
                      container.invalidate(routineDetailProvider(routineId)),
                ),
              ),
              icon: const Icon(Icons.forum_outlined),
              label: const Text('Porozmawiaj'),
            ),
          ...editor.saveButtons(),
          const SizedBox(width: 12),
        ],
      ),
      body: Column(
        children: [
          // Above the scrolled part, so a refusal is always seen.
          editor.problemLine(context, const EdgeInsets.fromLTRB(24, 8, 24, 0)),
          Expanded(
            // Not a lazy list: the fields are there for ⌘L and E wherever
            // the page is scrolled.
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 720),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (editor.editable) ...[
                        editor.nameField(
                          context,
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                        const SizedBox(height: 12),
                      ],
                      editor.body(context),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
