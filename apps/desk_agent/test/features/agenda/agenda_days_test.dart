import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pa_core/core/models/agenda.dart';
import 'package:pa_core/core/models/not_done.dart';
import 'package:pa_core/core/models/routine.dart';
import 'package:pa_core/core/models/triage.dart';
import 'package:pa_core/core/network/triage_port.dart';
import 'package:pa_core/features/agenda/domain/agenda_days_repository.dart';
import 'package:pa_core/features/agenda/domain/agenda_repository.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:desk_agent/app/desk_keys.dart';
import 'package:desk_agent/config/desk_config_provider.dart';
import 'package:desk_agent/config/desk_config_service.dart';
import 'package:desk_agent/config/token_store.dart';
import 'package:desk_agent/core/triage/triage_providers.dart';
import 'package:desk_agent/features/agenda/agenda_providers.dart';
import 'package:desk_agent/features/agenda/agenda_screen.dart';
import 'package:desk_agent/core/day_words.dart';

import '../../app/keys.dart';

class _Tokens implements TokenStore {
  @override
  Future<String?> read() async => null;
  @override
  Future<void> write(String v) async {}
  @override
  Future<void> delete() async {}
}

Map<String, dynamic> _day(String date,
        {List<Map<String, dynamic>> routines = const [],
        List<Map<String, dynamic>> meetings = const []}) =>
    {
      'date': date,
      'granularity': 'day',
      'from': date,
      'to': date,
      'routine_items': routines,
      'ticked_items': <dynamic>[],
      'calendar_items': meetings,
    };

Map<String, dynamic> _routine(String id, String name, String date,
        {bool oneOff = false, bool everyDay = false}) =>
    {
      'routine_id': id,
      'routine_name': name,
      'kind': oneOff ? 'one_off' : 'recurring',
      'scheduled_for': date,
      if (oneOff) 'due_window': 'day',
      if (everyDay) 'every_day': true,
      'overdue': false,
    };

/// Every day: Leki (each day), Trening (recurring), Hydraulik (a one-off) and
/// a meeting.
Map<String, dynamic> _full(String date) => _day(date, routines: [
      _routine('leki', 'Leki', date, everyDay: true),
      _routine('trening', 'Trening', date),
      _routine('hydraulik', 'Hydraulik', date, oneOff: true),
    ], meetings: [
      {
        'calendar': 'PRIV',
        'uid': 'u',
        'title': 'Dentysta',
        'start': '${date}T09:30:00+01:00',
        'end': '${date}T10:00:00+01:00',
        'all_day': false,
      },
    ]);

class _Agenda implements AgendaRepository {
  final calls = <String>[];
  final read = <String>[];

  /// When set, a tick waits for it.
  Completer<void>? gate;

  @override
  Future<AgendaResponse> fetchAgenda(String date) async {
    read.add(date);
    return
      AgendaResponse.fromMap(
          _day(date, routines: [_routine('dzis', 'Dzisiejsze', date)]));
  }
  @override
  Future<CachedAgenda?> getCachedAgenda(String date) async => null;
  @override
  Future<void> cacheAgenda(String date, AgendaResponse response) async {}
  @override
  Future<void> refreshCalendars() async {}
  @override
  Future<void> resolveOccurrence(String routineId, OccurrenceStatus status,
      {String? scheduledFor}) async {
    calls.add('resolve $routineId $scheduledFor');
    await gate?.future;
  }

  @override
  Future<void> unresolveOccurrence(String routineId,
      {String? scheduledFor}) async {}
}

class _Days implements AgendaDaysRepository {
  final asked = <String>[];

  @override
  Future<AgendaDays> fetchDays(String from, int days) async {
    asked.add('$from×$days');
    final first = DateTime.parse(from);
    return AgendaDays.fromMap({
      'today': todayDate(),
      'days': [
        for (var i = 0; i < days; i++) _full(todayDate(dayAfter(first, i))),
      ],
    });
  }
}

Future<Widget> _host(_Agenda repo, _Days days,
    {DateTime Function()? clock, TriagePort? triages, Triage? triage}) async {
  SharedPreferences.setMockInitialValues({'pa_api_base_url': 'http://pa'});
  final service = DeskConfigService(
      prefs: await SharedPreferences.getInstance(), tokenStore: _Tokens());
  return ProviderScope(
    overrides: [
      deskConfigServiceProvider.overrideWithValue(service),
      agendaRepositoryProvider.overrideWithValue(repo),
      agendaDaysRepositoryProvider.overrideWithValue(days),
      if (clock != null) agendaClockProvider.overrideWithValue(clock),
      openTriagesProvider.overrideWith(
          (_) async => {?triage?.routineId: ?triage}),
      if (triages != null) deskTriagePortProvider.overrideWithValue(triages),
    ],
    child: const MaterialApp(
      home: DeskKeys(child: Scaffold(body: AgendaScreen())),
    ),
  );
}

void main() {
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  String iso(int delta) => todayDate(dayAfter(today, delta));

  test('the words of days and weeks', () {
    final monday = DateTime(2026, 12, 28);
    expect(dayTitle(monday, monday), 'dziś, poniedziałek 28 grudnia');
    expect(dayTitle(dayAfter(monday), monday), 'jutro, wtorek 29 grudnia');
    expect(dayTitle(DateTime(2027, 1, 3), monday), 'niedziela 3 stycznia 2027');
    expect(mondayOf(DateTime(2027, 1, 3)), monday);
    expect(weekTitle(monday), '28 grudnia – 3 stycznia');
    expect(weekTitle(DateTime(2026, 12, 14)), '14 – 20 grudnia');
  });

  testWidgets('opens on today; → and ← go a day on and back, Dziś returns',
      (t) async {
    final repo = _Agenda(), days = _Days();
    await t.pumpWidget(await _host(repo, days));
    await t.pumpAndSettle();
    expect(find.text('Dzisiejsze'), findsOneWidget);
    expect(find.byKey(const Key('agenda-today')), findsNothing);
    expect(days.asked, isEmpty);

    // The switch of a day and a week stays at the right edge.
    final span = find.byKey(const Key('agenda-span'));
    final right = t.getTopRight(span);
    expect(right.dx, t.getSize(find.byType(Scaffold)).width - 16);

    await press(t, LogicalKeyboardKey.arrowRight);
    expect(t.getTopRight(span), right);
    expect(days.asked, ['${iso(1)}×1']);
    expect(find.textContaining('Jutro, '), findsOneWidget);
    expect(find.text('Dentysta'), findsOneWidget);
    expect(find.text('Dzisiejsze'), findsNothing);

    await press(t, LogicalKeyboardKey.arrowLeft);
    expect(find.text('Dzisiejsze'), findsOneWidget);
    await press(t, LogicalKeyboardKey.arrowLeft);
    expect(days.asked.last, '${iso(-1)}×1');

    await t.tap(find.byKey(const Key('agenda-today')));
    await t.pumpAndSettle();
    expect(find.text('Dzisiejsze'), findsOneWidget);
  });

  testWidgets('a day ahead: a one-off can be done early, a recurring one not',
      (t) async {
    final repo = _Agenda(), days = _Days();
    await t.pumpWidget(await _host(repo, days));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('agenda-later')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('agenda-done-trening')), findsNothing);
    expect(find.byKey(const Key('agenda-skip-trening')), findsNothing);
    expect(find.byKey(const Key('agenda-done-hydraulik')), findsOneWidget);

    // Space on Leki and on Trening does nothing, on Hydraulik it is done,
    // and the day shown is read again.
    for (var i = 0; i < 3; i++) {
      await press(t, LogicalKeyboardKey.arrowDown);
      await press(t, LogicalKeyboardKey.space);
    }
    expect(repo.calls, ['resolve hydraulik null']);
    expect(days.asked, ['${iso(1)}×1', '${iso(1)}×1']);
  });

  testWidgets('a week: Monday first, daily routines in one line, a day opens',
      (t) async {
    t.view.physicalSize = const Size(1200, 4000);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final repo = _Agenda(), days = _Days();
    await t.pumpWidget(await _host(repo, days));
    await t.pumpAndSettle();
    await t.tap(find.text('Tydzień'));
    await t.pumpAndSettle();
    final monday = mondayOf(today);
    expect(days.asked, ['${todayDate(monday)}×7']);
    expect(find.text('Trening'), findsNWidgets(7));
    expect(find.text('Dentysta'), findsNWidgets(7));
    expect(find.text('Leki'), findsNothing);
    expect(find.text('Codziennie: Leki'), findsOneWidget);
    // The days stand beside each other, Monday first.
    double left(int i) => t
        .getTopLeft(
          find.byKey(Key('agenda-day-${todayDate(dayAfter(monday, i))}')),
        )
        .dx;
    expect(left(0), lessThan(left(1)));
    expect(left(5), lessThan(left(6)));

    await press(t, LogicalKeyboardKey.arrowRight);
    final next = todayDate(dayAfter(monday, 7));
    expect(days.asked.last, '$next×7');

    // The first ↓ is on Monday's name; Enter opens that day.
    await press(t, LogicalKeyboardKey.arrowDown);
    await press(t, LogicalKeyboardKey.enter);
    expect(days.asked.last, '$next×1');
    expect(find.text('Trening'), findsOneWidget);
  });

  testWidgets('left open over midnight, tomorrow becomes a today to tick',
      (t) async {
    var clock = DateTime(2026, 12, 28, 23);
    final repo = _Agenda(), days = _Days();
    await t.pumpWidget(await _host(repo, days, clock: () => clock));
    await t.pumpAndSettle();
    await press(t, LogicalKeyboardKey.arrowRight);
    expect(find.text('Jutro, wtorek 29 grudnia'), findsOneWidget);
    clock = DateTime(2026, 12, 29, 7);
    await press(t, LogicalKeyboardKey.keyR, meta: true);
    expect(find.text('Dziś, wtorek 29 grudnia'), findsOneWidget);
    expect(repo.read.last, '2026-12-29');
    expect(find.byKey(const Key('agenda-done-dzis')), findsOneWidget);
  });

  testWidgets('a tick still on its way when the day changes is read after',
      (t) async {
    final repo = _Agenda()..gate = Completer<void>();
    final days = _Days();
    await t.pumpWidget(await _host(repo, days));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('agenda-done-dzis')));
    await press(t, LogicalKeyboardKey.arrowRight);
    final before = days.asked.length;
    repo.gate!.complete();
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
    expect(days.asked.length, before + 1);
  });

  testWidgets('a day beyond the calendar mirror says so', (t) async {
    final repo = _Agenda(), days = _Days();
    await t.pumpWidget(await _host(repo, days));
    await t.pumpAndSettle();
    final note = find.byKey(const Key('agenda-meetings-unknown'));
    for (var i = 0; i < 7; i++) {
      await press(t, LogicalKeyboardKey.arrowLeft);
    }
    expect(note, findsNothing);
    await press(t, LogicalKeyboardKey.arrowLeft);
    expect(note, findsOneWidget);
  });

  testWidgets('the current by the hour with the present one between them, the '
      'late under them; only today has it (Z13)', (t) async {
    final repo = _Hours(), days = _Days();
    t.view.physicalSize = const Size(1200, 900);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      await _host(repo, days, clock: () => DateTime(2026, 12, 21, 12)),
    );
    await t.pumpAndSettle();
    double y(String text) => t.getTopLeft(find.text(text)).dy;
    final rows = ['Rano', 'teraz 12:00', 'Wieczór', 'Bez godziny', 'Dawne'];
    for (var i = 1; i < rows.length; i++) {
      expect(y(rows[i]), greaterThan(y(rows[i - 1])), reason: rows[i]);
    }
    expect(find.text('od 19.12'), findsOneWidget);
    // In one column too.
    t.view.physicalSize = const Size(700, 900);
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
    expect(y('Rano'), lessThan(y('Dawne')));
    await press(t, LogicalKeyboardKey.arrowRight);
    expect(find.byKey(const Key('agenda-now')), findsNothing);
    await t.tap(find.text('Tydzień'));
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
  });

  testWidgets('narrowed under 900 px: the triage\'s "Przełóż" is still sent, '
      'and the words in "Nie dziś" stay (Z13)', (t) async {
    final port = _Triages();
    t.view.physicalSize = const Size(1200, 900);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(await _host(
      _Hours(),
      _Days(),
      clock: () => DateTime(2026, 12, 21, 12),
      triages: port,
      triage: const Triage(
        id: 't1',
        subjectKind: 'task',
        subjectId: 'bez',
        title: 'Bez godziny',
        matterId: '',
        routineId: 'bez',
        day: '2026-12-21',
        slot: '18:00',
        picked: 'loose_task',
        stuckSince: '2026-12-10',
        open: true,
      ),
    ));
    await t.pumpAndSettle();
    Future<void> width(double w) async {
      t.view.physicalSize = Size(w, 900);
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
    }

    await t.tap(find.byKey(const Key('triage-postpone-t1')));
    await t.pumpAndSettle();
    await t.tap(
        find.byKey(Key('triage-reason-${TriageReason.values.first.wire}')));
    await t.tap(find.byKey(const Key('triage-until-1')));
    await t.enterText(
        find.byKey(const Key('triage-postpone-text')), 'po świętach');
    await width(700);
    await t.tap(find.byKey(const Key('triage-postpone-send')));
    await t.pumpAndSettle();
    expect(port.sent, ['t1 ${TriageReason.values.first.wire} po świętach']);
    expect(t.takeException(), isNull);

    await width(1200);
    // "Dawne" is a one-off, so its button asks for the day.
    await t.tap(find.descendant(
      of: find.byKey(const ValueKey('row-dawne@2026-12-19')),
      matching: find.byIcon(Icons.edit_calendar_outlined),
    ));
    await t.pumpAndSettle();
    await t.tap(find.byKey(
        Key('not-done-reason-${NotDoneReason.other.wire}')));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const Key('not-done-text')), 'brak części');
    for (final w in [700.0, 1200.0]) {
      await width(w);
      expect(find.text('brak części'), findsOneWidget);
    }
  });

  testWidgets('the header fits 700 px with large letters', (t) async {
    t.view.physicalSize = const Size(700, 900);
    t.view.devicePixelRatio = 1;
    t.platformDispatcher.textScaleFactorTestValue = 1.5;
    addTearDown(t.view.reset);
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    await t.pumpWidget(await _host(_Agenda(), _Days()));
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
    expect(find.byTooltip('Rutyny'), findsOneWidget);
    expect(find.byTooltip('Kalendarze'), findsOneWidget);
  });
}

class _Triages implements TriagePort {
  final sent = <String>[];

  @override
  Future<void> postpone(String id,
          {required TriageReason reason,
          required String text,
          required DateTime until}) async =>
      sent.add('$id ${reason.wire} $text');

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Hours extends _Agenda {
  @override
  Future<AgendaResponse> fetchAgenda(String date) async =>
      AgendaResponse.fromMap(_day(date, routines: [
        _routine('dawne', 'Dawne', '2026-12-19', oneOff: true)
          ..['overdue'] = true,
        _routine('bez', 'Bez godziny', date),
        _routine('wieczor', 'Wieczór', date)..['start_time'] = '19:00',
        _routine('rano', 'Rano', date)..['start_time'] = '08:00',
      ]));
}
