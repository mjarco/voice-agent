import 'package:desk_agent/app/desk_keys.dart';
import 'package:desk_agent/features/common/routines/routine_editor.dart';
import 'package:desk_agent/features/common/routines/routines_providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pa_core/core/models/not_done.dart';
import 'package:pa_core/core/models/routine.dart';
import 'package:pa_core/testing/fake_routines_repository.dart';

void main() {
  testWidgets('Historia tells the moves to another day and why a day was '
      'dropped', (t) async {
    final repo = FakeRoutinesRepository();
    repo.detailsById['r1'] = Routine.fromMap(const {
      'id': 'r1',
      'name': 'Telefon',
      'kind': 'one_off',
      'due_on': '2027-01-02',
      'status': 'active',
      'created_at': '2026-12-01T10:00:00Z',
      'updated_at': '2026-12-01T10:00:00Z',
    });
    repo.postponements = const [
      Postponement(
        id: 'p1',
        from: '2026-12-31',
        to: '2027-01-02',
        why: NotDoneWhy(NotDoneReason.noTime),
      ),
    ];
    repo.occurrences = [
      RoutineOccurrence.fromMap(const {
        'id': 'o1',
        'routine_id': 'r1',
        'scheduled_for': '2026-12-01',
        'status': 'skipped',
        'reason': 'other',
        'reason_text': 'pada',
        'created_at': '2026-12-01T10:00:00Z',
      }),
    ];
    await t.binding.setSurfaceSize(const Size(900, 1600));
    addTearDown(() => t.binding.setSurfaceSize(null));
    await t.pumpWidget(
      ProviderScope(
        overrides: [routinesRepositoryProvider.overrideWithValue(repo)],
        child: MaterialApp(
          home: DeskKeys(
            child: Scaffold(
              body: SingleChildScrollView(
                child: RoutineEditor(
                  routineId: 'r1',
                  builder: (context, editor) => editor.body(context),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(find.text('2026-12-31 → 2027-01-02'), findsOneWidget);
    expect(find.text('przełożone · brak czasu'), findsOneWidget);
    expect(find.text('odpuszczone · pada'), findsOneWidget);
  });
}
