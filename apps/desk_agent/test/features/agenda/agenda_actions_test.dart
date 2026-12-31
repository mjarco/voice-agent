import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pa_core/testing/fake_routines_repository.dart';
import 'package:pa_core/core/models/agenda.dart';
import 'package:pa_core/core/models/routine.dart';
import 'package:pa_core/features/agenda/domain/agenda_repository.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:desk_agent/features/common/routines/routines_providers.dart';
import 'package:desk_agent/config/desk_config_provider.dart';
import 'package:desk_agent/config/desk_config_service.dart';
import 'package:desk_agent/config/token_store.dart';
import 'package:desk_agent/core/triage/triage_providers.dart';
import 'package:desk_agent/features/agenda/agenda_providers.dart';
import 'package:desk_agent/features/agenda/agenda_screen.dart';
import 'package:flutter/services.dart';
import 'package:desk_agent/app/desk_keys.dart';
import '../../app/keys.dart';
import 'package:desk_agent/features/agenda/routines/routine_detail_screen.dart';
import 'package:desk_agent/features/agenda/routines/routine_form_screen.dart';

class _Tokens implements TokenStore {
  @override
  Future<String?> read() async => null;
  @override
  Future<void> write(String v) async {}
  @override
  Future<void> delete() async {}
}

class _Agenda implements AgendaRepository {
  _Agenda({this.refuse});
  final AgendaException? refuse;
  final calls = <String>[];
  var reads = 0;

  /// When set, a tick waits for it.
  Completer<void>? gate;

  @override
  Future<AgendaResponse> fetchAgenda(String date) async {
    reads++;
    return _sample;
  }
  @override
  Future<CachedAgenda?> getCachedAgenda(String date) async => null;
  @override
  Future<void> cacheAgenda(String date, AgendaResponse response) async {}
  @override
  Future<void> refreshCalendars() async => calls.add('calendars');
  @override
  Future<void> resolveOccurrence(String routineId, OccurrenceStatus status,
      {String? scheduledFor}) async {
    calls.add('resolve $routineId ${status.name} $scheduledFor');
    await gate?.future;
    if (refuse != null) throw refuse!;
  }

  @override
  Future<void> unresolveOccurrence(String routineId,
      {String? scheduledFor}) async {
    calls.add('undo $routineId $scheduledFor');
    if (refuse != null) throw refuse!;
  }
}

final _sample = AgendaResponse.fromMap({
  'date': '2026-12-22',
  'granularity': 'day',
  'from': '2026-12-22',
  'to': '2026-12-22',
  'routine_items': [
    {
      'routine_id': 'r1',
      'routine_name': 'Poranne leki',
      'kind': 'recurring',
      'scheduled_for': '2026-12-22',
      'overdue': false,
    },
    {
      'routine_id': 'r2',
      'routine_name': 'Zapłacić rachunek',
      'kind': 'one_off',
      'scheduled_for': '2026-12-20',
      'due_window': 'day',
      'overdue': true,
    },
  ],
  'calendar_items': [],
  'ticked_items': [
    {
      'routine_id': 'r3',
      'routine_name': 'Śniadanie',
      'kind': 'recurring',
      'scheduled_for': '2026-12-22',
      'status': 'done',
      'ticked_at': '2026-12-22T07:15:00',
    },
  ],
});

Future<Widget> _host(_Agenda repo, {FakeRoutinesRepository? routines}) async {
  SharedPreferences.setMockInitialValues({'pa_api_base_url': 'http://pa'});
  final service = DeskConfigService(
      prefs: await SharedPreferences.getInstance(), tokenStore: _Tokens());
  return ProviderScope(
    overrides: [
      deskConfigServiceProvider.overrideWithValue(service),
      agendaRepositoryProvider.overrideWithValue(repo),
      if (routines != null)
        routinesRepositoryProvider.overrideWithValue(routines),
      openTriagesProvider.overrideWith((_) async => const {}),
    ],
    child: const MaterialApp(
      home: DeskKeys(child: Scaffold(body: AgendaScreen())),
    ),
  );
}

void main() {
  testWidgets('⌘R reads the agenda again, ⌘N opens a new routine (A24 D3)',
      (t) async {
    final repo = _Agenda();
    await t.pumpWidget(await _host(repo));
    await t.pumpAndSettle();
    final before = repo.reads;
    await press(t, LogicalKeyboardKey.keyR, meta: true);
    expect(repo.reads, before + 1);
    await press(t, LogicalKeyboardKey.keyN, meta: true);
    expect(find.byType(RoutineFormScreen), findsOneWidget);
  });

  testWidgets('↓ Space ticks a routine, Cofnij takes it back (A24 D4)',
      (t) async {
    final repo = _Agenda();
    await t.pumpWidget(await _host(repo));
    await t.pumpAndSettle();
    await press(t, LogicalKeyboardKey.arrowDown);
    await press(t, LogicalKeyboardKey.space);
    expect(repo.calls, ['resolve r1 done 2026-12-22']);
    expect(find.text('Zrobione: Poranne leki'), findsOneWidget);
    await t.tap(find.text('Cofnij').last);
    await t.pumpAndSettle();
    expect(repo.calls, ['resolve r1 done 2026-12-22', 'undo r1 2026-12-22']);
  });

  testWidgets('with a button focused (Tab), Space presses the button, not '
      'the row under the cursor (D11)', (t) async {
    final repo = _Agenda();
    await t.pumpWidget(await _host(repo));
    await t.pumpAndSettle();
    await press(t, LogicalKeyboardKey.arrowDown);
    Focus.of(t.element(find.descendant(
      of: find.byKey(const Key('agenda-done-r2')),
      matching: find.byType(Icon),
    ))).requestFocus();
    await t.pump();
    await press(t, LogicalKeyboardKey.space);
    expect(repo.calls, ['resolve r2 done null']);
  });

  testWidgets('a second Space while a tick is on its way is refused (D6)',
      (t) async {
    final repo = _Agenda()..gate = Completer<void>();
    await t.pumpWidget(await _host(repo));
    await t.pumpAndSettle();
    await press(t, LogicalKeyboardKey.arrowDown);
    await t.sendKeyEvent(LogicalKeyboardKey.space);
    await t.pump();
    await t.sendKeyEvent(LogicalKeyboardKey.space);
    await t.pump();
    expect(repo.calls, ['resolve r1 done 2026-12-22']);
    repo.gate!.complete();
    await t.pumpAndSettle();
    expect(repo.calls, ['resolve r1 done 2026-12-22']);
  });

  testWidgets('a recurring routine is ticked on its day', (t) async {
    final repo = _Agenda();
    await t.pumpWidget(await _host(repo));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('agenda-done-r1')));
    await t.pumpAndSettle();
    expect(repo.calls, ['resolve r1 done 2026-12-22']);
  });

  testWidgets('a one-off not done asks for its new day', (t) async {
    final repo = _Agenda();
    final routines = FakeRoutinesRepository();
    await t.pumpWidget(await _host(repo, routines: routines));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('agenda-skip-r2')));
    await t.pumpAndSettle();
    expect(routines.calls, isEmpty);
    await t.ensureVisible(find.byKey(const Key('not-done-skip')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('not-done-skip')));
    await t.pumpAndSettle();
    expect(routines.calls, ['resolve r2 null skipped']);
    expect(find.text('Cofnij'), findsWidgets);
  });

  testWidgets('Cofnij on a tick sends its day', (t) async {
    final repo = _Agenda();
    await t.pumpWidget(await _host(repo));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('agenda-undo-r3')));
    await t.pumpAndSettle();
    expect(repo.calls, ['undo r3 2026-12-22']);
  });

  testWidgets('a 409 says it is ticked already', (t) async {
    final repo =
        _Agenda(refuse: AgendaException('conflict', statusCode: 409));
    await t.pumpWidget(await _host(repo));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('agenda-done-r1')));
    await t.pumpAndSettle();
    expect(find.text('Już odhaczone'), findsOneWidget);
  });

  testWidgets('Kalendarze asks PA to read the calendars', (t) async {
    final repo = _Agenda();
    await t.pumpWidget(await _host(repo));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('agenda-calendars')));
    await t.pumpAndSettle();
    expect(repo.calls, ['calendars']);
  });

  test('refusal messages follow PA', () {
    expect(
        refusalMessage(
            AgendaException('x', statusCode: 409, code: 'routine_not_active'),
            OccurrenceStatus.done),
        'Rutyna jest wstrzymana');
    expect(refusalMessage(AgendaException('x', statusCode: 422),
        OccurrenceStatus.done), 'Nic nie przypada na ten dzień');
    expect(refusalMessage(Exception(), OccurrenceStatus.skipped),
        'Nie pominięto');
  });

  testWidgets('a click on a row opens its routine, ticked or not (Z3 D2)', (
    t,
  ) async {
    for (final name in ['Poranne leki', 'Śniadanie']) {
      await t.pumpWidget(await _host(_Agenda()));
      await t.pumpAndSettle();
      await t.tap(find.text(name));
      await t.pump();
      await t.pump(const Duration(milliseconds: 500));
      expect(find.byType(RoutineDetailScreen), findsOneWidget, reason: name);
      await t.pumpWidget(const SizedBox());
      await t.pumpAndSettle();
    }
  });
}
