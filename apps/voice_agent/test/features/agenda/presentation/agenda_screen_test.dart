import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pa_core/core/network/commitment_port.dart';
import 'package:pa_core/features/routines/data/routines_commitment_port.dart';
import 'package:pa_core/testing/fake_routines_repository.dart';
import 'package:voice_agent/core/widgets/glass.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest_all.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;
import 'package:voice_agent/core/config/app_config_provider.dart';
import 'package:voice_agent/core/config/app_config_service.dart';
import 'package:pa_core/core/models/agenda.dart';
import 'package:pa_core/core/models/routine.dart';
import 'package:voice_agent/core/providers/routine_changes_provider.dart';
import 'package:pa_core/core/notifications/agenda_notification_scheduler.dart';
import 'package:pa_core/core/notifications/domain/notification_service.dart';
import 'package:voice_agent/core/notifications/notification_providers.dart';
import 'package:pa_core/features/agenda/domain/agenda_repository.dart';
import 'package:voice_agent/features/agenda/presentation/agenda_providers.dart';
import 'package:voice_agent/features/agenda/presentation/agenda_screen.dart';

/// Minimal in-memory NotificationService for widget tests.
class _StubNotificationService implements NotificationService {
  final Map<int, ScheduledNotification> _snapshot = {};
  @override
  Future<void> init() async {}
  @override
  Future<bool> requestPermission() async => true;
  @override
  Future<bool> isPermitted() async => true;
  @override
  Future<void> schedule(ScheduledNotification n) async => _snapshot[n.id] = n;
  @override
  Future<void> cancel(int id) async => _snapshot.remove(id);
  @override
  Future<Map<int, ScheduledNotification>> currentlyScheduled() async =>
      Map.unmodifiable(_snapshot);
  @override
  Future<void> cancelAll() async => _snapshot.clear();
}

class _StubRepository implements AgendaRepository {
  AgendaResponse? response;
  bool updateStatusSuccess = true;

  _StubRepository({this.response});

  int fetches = 0;
  AgendaException? fetchError;

  @override
  Future<AgendaResponse> fetchAgenda(String date) async {
    fetches++;
    if (fetchError != null) throw fetchError!;
    return _answer(date);
  }

  AgendaResponse _answer(String date) =>
      response ??
      AgendaResponse(
        date: date,
        granularity: 'day',
        from: date,
        to: date,
        routineItems: [],
      );

  int calendarRefreshes = 0;

  @override
  Future<void> refreshCalendars() async => calendarRefreshes++;

  @override
  Future<CachedAgenda?> getCachedAgenda(String date) async => null;

  @override
  Future<void> cacheAgenda(String date, AgendaResponse response) async {}

  final resolved = <String>[];
  AgendaException? resolveError;

  @override
  Future<void> resolveOccurrence(
    String routineId,
    OccurrenceStatus status, {
    String? scheduledFor,
  }) async {
    if (!updateStatusSuccess) throw Exception('Failed');
    if (resolveError != null) throw resolveError!;
    resolved.add('$routineId $scheduledFor ${status.toJson()}');
  }

  final undone = <String>[];

  @override
  Future<void> unresolveOccurrence(
    String routineId, {
    String? scheduledFor,
  }) async {
    undone.add('$routineId $scheduledFor');
  }
}

Future<void> _pumpScreen(
  WidgetTester tester, {
  _StubRepository? repository,
  Widget? footer,
  FakeRoutinesRepository? routines,
}) async {
  final repo = repository ?? _StubRepository();
  final router = GoRouter(
    initialLocation: '/',
    routes: [
      GoRoute(
        path: '/',
        builder: (context, state) => AgendaScreen(footer: footer),
      ),
      GoRoute(
        path: '/settings',
        builder: (context, state) => const Scaffold(body: Text('Settings')),
      ),
      // The routine's form stands in: Save pops a routine, Cancel nothing.
      GoRoute(
        path: '/agenda/routines/:id/edit',
        builder: (context, state) => Scaffold(
          body: Column(
            children: [
              Text('Form ${state.pathParameters['id']}'),
              TextButton(
                onPressed: () => context.pop(Routine(
                  id: state.pathParameters['id']!,
                  name: 'Call the plumber today',
                  kind: RoutineKind.oneOff,
                  rrule: '',
                  status: RoutineStatus.active,
                  missed: RoutineMissed.waits,
                  steps: const [],
                  createdAt: DateTime(2026, 10, 24),
                  updatedAt: DateTime(2026, 10, 24),
                )),
                child: const Text('Save'),
              ),
              TextButton(
                onPressed: () => context.pop(),
                child: const Text('Cancel'),
              ),
            ],
          ),
        ),
      ),
    ],
  );

  // Wire the deps the new P040 agendaNotifierProvider chain needs.
  final notifications = _StubNotificationService();
  final scheduler = AgendaNotificationScheduler(
    service: notifications,
    location: tz.local,
    clock: DateTime.now,
  );

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        agendaRepositoryProvider.overrideWithValue(repo),
        notificationServiceProvider.overrideWithValue(notifications),
        agendaNotificationSchedulerProvider.overrideWithValue(scheduler),
        appConfigServiceProvider.overrideWithValue(AppConfigService()),
        commitmentPortProvider.overrideWithValue(
          RoutinesCommitmentPort(routines ?? FakeRoutinesRepository()),
        ),
      ],
      child: MaterialApp.router(routerConfig: router),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    tz_data.initializeTimeZones();
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('AgendaScreen', () {
    testWidgets('pull-to-refresh refreshes the calendars (#375)', (
      tester,
    ) async {
      final repo = _StubRepository();
      await _pumpScreen(tester, repository: repo);
      expect(repo.calendarRefreshes, 0);

      await tester.fling(
        find.byType(ListView).first,
        const Offset(0, 400),
        1000,
      );
      await tester.pumpAndSettle();

      expect(repo.calendarRefreshes, 1);
    });

    testWidgets('renders AppBar with title', (tester) async {
      await _pumpScreen(tester);

      expect(
        find.descendant(of: find.byType(AppBar), matching: find.text('Agenda')),
        findsOneWidget,
      );
    });

    testWidgets('the Settings icon opens settings', (tester) async {
      await _pumpScreen(tester);

      await tester.tap(find.byKey(const Key('app-settings')));
      await tester.pumpAndSettle();

      expect(find.text('Settings'), findsOneWidget);
    });

    testWidgets('renders date navigation bar', (tester) async {
      await _pumpScreen(tester);

      expect(find.byKey(const Key('agenda-date-label')), findsOneWidget);
      expect(find.byKey(const Key('agenda-prev-day')), findsOneWidget);
      expect(find.byKey(const Key('agenda-next-day')), findsOneWidget);
    });

    testWidgets('shows empty state when no items', (tester) async {
      await _pumpScreen(tester);

      expect(find.text('No items for this date'), findsOneWidget);
    });

    testWidgets('renders meetings first, without a checkbox', (tester) async {
      final repo = _StubRepository(
        response: const AgendaResponse(
          date: '2026-04-19',
          granularity: 'day',
          from: '2026-04-19',
          to: '2026-04-19',
          routineItems: [],
          calendarItems: [
            AgendaCalendarItem(
              calendar: 'CORP',
              uid: 'su',
              title: 'Stand-up',
              start: '2026-04-19T09:00:00+02:00',
              end: '2026-04-19T09:30:00+02:00',
              allDay: false,
            ),
            AgendaCalendarItem(
              calendar: 'FAMI',
              uid: 'trip',
              title: 'Trip',
              start: '2026-04-18',
              end: '2026-04-20',
              allDay: true,
            ),
          ],
        ),
      );

      await _pumpScreen(tester, repository: repo);

      expect(find.text('Meetings'), findsOneWidget);
      expect(find.text('Stand-up'), findsOneWidget);
      expect(find.text('09:00–09:30'), findsOneWidget);
      expect(find.text('2026-04-18 – 2026-04-20'), findsOneWidget);
      expect(find.text('CORP'), findsOneWidget);
      expect(find.text('No items for this date'), findsNothing);
      expect(find.byType(Checkbox), findsNothing);
    });

    testWidgets('renders routine items with templates', (tester) async {
      final repo = _StubRepository(
        response: AgendaResponse(
          date: '2026-04-19',
          granularity: 'day',
          from: '2026-04-19',
          to: '2026-04-19',
          routineItems: [
            const AgendaRoutineItem(
              routineId: 'rtn-1',
              routineName: 'Morning routine',
              kind: RoutineKind.recurring,
              scheduledFor: '2026-04-19',
              startTime: '08:00',
              overdue: false,
              steps: [RoutineStep(text: 'Meditate', sortOrder: 0)],
            ),
          ],
        ),
      );

      await _pumpScreen(tester, repository: repo);

      expect(find.text('To do'), findsOneWidget);
      expect(find.text('Morning routine'), findsOneWidget);
      expect(find.text('routine'), findsOneWidget);
      expect(find.text('08:00'), findsOneWidget);

      // Expand to see templates
      await tester.tap(find.text('Morning routine'));
      await tester.pumpAndSettle();

      expect(find.text('Meditate'), findsOneWidget);
    });

    testWidgets('previous day is disabled on today', (tester) async {
      await _pumpScreen(tester);

      final prev = tester.widget<GlassIconButton>(
        find.byKey(const Key('agenda-prev-day')),
      );
      expect(prev.onPressed, isNull);
    });

    testWidgets('previous day goes back from a later day, down to today', (
      tester,
    ) async {
      await _pumpScreen(tester);

      String label() => tester
          .widget<Text>(find.byKey(const Key('agenda-date-label')))
          .data!;
      final todayText = label();

      await tester.tap(find.byKey(const Key('agenda-next-day')));
      await tester.pumpAndSettle();
      expect(label(), isNot(equals(todayText)));

      await tester.tap(find.byKey(const Key('agenda-prev-day')));
      await tester.pumpAndSettle();
      expect(label(), todayText);
      expect(
        tester
            .widget<GlassIconButton>(find.byKey(const Key('agenda-prev-day')))
            .onPressed,
        isNull,
      );
    });

    testWidgets('Today button is hidden when showing today', (tester) async {
      await _pumpScreen(tester);

      expect(find.byKey(const Key('agenda-today-btn')), findsNothing);
    });

    testWidgets('Today button appears after navigating to another day', (
      tester,
    ) async {
      await _pumpScreen(tester);

      await tester.tap(find.byKey(const Key('agenda-next-day')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('agenda-today-btn')), findsOneWidget);
    });

    AgendaResponse routineAgenda(List<AgendaRoutineItem> items) =>
        AgendaResponse(
          date: '2026-10-26',
          granularity: 'day',
          from: '2026-10-26',
          to: '2026-10-26',
          routineItems: items,
        );

    const waiting = AgendaRoutineItem(
      routineId: 'rtn-inv',
      routineName: 'Invoice',
      kind: RoutineKind.recurring,
      scheduledFor: '2026-09-10',
      overdue: true,
    );

    const task = AgendaRoutineItem(
      routineId: 'rtn-task',
      routineName: 'Call the plumber',
      kind: RoutineKind.oneOff,
      scheduledFor: '2026-10-24',
      dueWindow: TimeWindow.week,
      overdue: false,
    );

    testWidgets(
      'an overdue recurring row is ticked off on its day',
      (tester) async {
        final repo = _StubRepository(response: routineAgenda([waiting]));
        await _pumpScreen(tester, repository: repo);

        expect(find.byKey(const Key('routine-since-rtn-inv')), findsOneWidget);
        expect(find.text('since 2026-09-10'), findsOneWidget);

        await tester.tap(find.text('Invoice'));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('routine-complete-rtn-inv')));
        await tester.pumpAndSettle();

        expect(repo.resolved, ['rtn-inv 2026-09-10 done']);
      },
    );

    testWidgets('an expanded row opens the routine\'s form; a saved edit '
        'reads the day again and tells the routines\' section',
        (tester) async {
      final repo = _StubRepository(response: routineAgenda([task]));
      await _pumpScreen(tester, repository: repo);
      final before = repo.fetches;

      await tester.tap(find.text('Call the plumber'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('routine-edit-rtn-task')));
      await tester.pumpAndSettle();
      expect(find.text('Form rtn-task'), findsOneWidget);

      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();

      expect(find.text('Form rtn-task'), findsNothing);
      expect(repo.fetches, greaterThan(before));
      final container =
          ProviderScope.containerOf(tester.element(find.byType(AgendaScreen)));
      expect(container.read(agendaTickedProvider), 1);
    });

    testWidgets('a form closed without saving changes nothing',
        (tester) async {
      final repo = _StubRepository(response: routineAgenda([task]));
      await _pumpScreen(tester, repository: repo);
      final before = repo.fetches;

      await tester.tap(find.text('Call the plumber'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('routine-edit-rtn-task')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();

      expect(repo.fetches, before);
      final container =
          ProviderScope.containerOf(tester.element(find.byType(AgendaScreen)));
      expect(container.read(agendaTickedProvider), 0);
    });

    testWidgets('a refused tick-off shows its reason', (tester) async {
      final repo = _StubRepository(response: routineAgenda([waiting]))
        ..resolveError = AgendaException('Server error 409', statusCode: 409);
      await _pumpScreen(tester, repository: repo);

      await tester.tap(find.text('Invoice'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('routine-complete-rtn-inv')));
      await tester.pumpAndSettle();

      expect(find.text('Already ticked off'), findsOneWidget);
    });

    testWidgets('a one-off row shows its window and moves to another day '
        'instead of ending', (tester) async {
      final repo = _StubRepository(response: routineAgenda([task]));
      final routines = FakeRoutinesRepository();
      await _pumpScreen(tester, repository: repo, routines: routines);

      expect(find.text('task'), findsOneWidget);
      expect(find.byKey(const Key('routine-window-rtn-task')), findsOneWidget);
      expect(find.text('within a week from 2026-10-24'), findsOneWidget);
      expect(find.textContaining('since'), findsNothing);

      await tester.tap(find.text('Call the plumber'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('routine-skip-rtn-task')));
      await tester.pumpAndSettle();

      expect(repo.resolved, isEmpty);
      expect(routines.calls, isEmpty, reason: 'it asks first');

      await tester.tap(find.byKey(const Key('not-done-in-7')));
      await tester.pumpAndSettle();
      expect(routines.calls.single, startsWith('postpone rtn-task '));
    });

    testWidgets('a failed day with nothing cached still shows the footer',
        (tester) async {
      final repo = _StubRepository()
        ..fetchError = AgendaException('agenda down');
      await _pumpScreen(tester, repository: repo, footer: const Text('Footer'));

      expect(find.text('Footer'), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);
    });

    testWidgets('a change of routines elsewhere reads the day again',
        (tester) async {
      final repo = _StubRepository(response: routineAgenda([waiting]));
      await _pumpScreen(tester, repository: repo);
      final before = repo.fetches;

      final container = ProviderScope.containerOf(
          tester.element(find.byType(AgendaScreen)));
      container.read(routinesEditedProvider.notifier).state++;
      await tester.pumpAndSettle();

      expect(repo.fetches, before + 1);
    });

    testWidgets('a tick tells the routines\' section', (tester) async {
      final repo = _StubRepository(response: routineAgenda([waiting]));
      await _pumpScreen(tester, repository: repo);
      final container = ProviderScope.containerOf(
          tester.element(find.byType(AgendaScreen)));

      await tester.tap(find.text('Invoice'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('routine-complete-rtn-inv')));
      await tester.pumpAndSettle();

      expect(container.read(agendaTickedProvider), 1);
    });

    testWidgets('every button has a label a screen reader can read',
        (tester) async {
      final handle = tester.ensureSemantics();
      final repo = _StubRepository(response: routineAgenda([waiting]));
      await _pumpScreen(tester, repository: repo);

      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      handle.dispose();
    });

    testWidgets('a tick offers Undo, which deletes it', (tester) async {
      final repo = _StubRepository(response: routineAgenda([waiting]));
      await _pumpScreen(tester, repository: repo);

      await tester.tap(find.text('Invoice'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('routine-complete-rtn-inv')));
      await tester.pumpAndSettle();

      expect(find.text('Done: Invoice'), findsOneWidget);
      await tester.tap(find.byKey(const Key('agenda-undo-rtn-inv')));
      await tester.pumpAndSettle();

      expect(repo.undone, ['rtn-inv 2026-09-10']);
    });

    testWidgets('the Undo runs out by itself', (tester) async {
      final repo = _StubRepository(response: routineAgenda([waiting]));
      await _pumpScreen(tester, repository: repo);

      await tester.tap(find.text('Invoice'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('routine-complete-rtn-inv')));
      await tester.pumpAndSettle();
      expect(find.text('Done: Invoice'), findsOneWidget);

      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();

      expect(find.text('Done: Invoice'), findsNothing);
      expect(repo.undone, isEmpty);
    });

    testWidgets('a second tick replaces the first one\'s Undo at once',
        (tester) async {
      final repo = _StubRepository(response: routineAgenda([waiting, task]));
      await _pumpScreen(tester, repository: repo);

      await tester.tap(find.text('Invoice'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('routine-complete-rtn-inv')));
      await tester.pumpAndSettle();
      expect(find.text('Done: Invoice'), findsOneWidget);

      await tester.tap(find.text('Call the plumber'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('routine-skip-rtn-task')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('not-done-skip')));
      await tester.pumpAndSettle();

      expect(find.text('Odpuszczone: Call the plumber'), findsOneWidget);
      expect(find.text('Done: Invoice'), findsNothing);
    });

    testWidgets('the day\'s ticks are listed folded, each with Undo',
        (tester) async {
      final repo = _StubRepository(
        response: AgendaResponse(
          date: '2026-10-26',
          granularity: 'day',
          from: '2026-10-26',
          to: '2026-10-26',
          routineItems: const [waiting],
          tickedItems: const [
            AgendaTickedItem(
              routineId: 'rtn-pills',
              routineName: 'Pills',
              kind: RoutineKind.recurring,
              scheduledFor: '2026-10-25',
              status: OccurrenceStatus.skipped,
              tickedAt: '2026-10-26T08:15:00+01:00',
            ),
            AgendaTickedItem(
              routineId: 'rtn-bill',
              routineName: 'Pay the bill',
              kind: RoutineKind.oneOff,
              scheduledFor: '2026-10-26',
              status: OccurrenceStatus.done,
              tickedAt: '2026-10-26T07:40:00+01:00',
            ),
          ],
        ),
      );
      await _pumpScreen(tester, repository: repo);

      expect(find.text('Done today (2)'), findsOneWidget);
      expect(find.text('Pay the bill'), findsNothing);

      await tester.tap(find.text('Done today (2)'));
      await tester.pumpAndSettle();
      expect(find.text('skipped · 08:15 · for 2026-10-25'), findsOneWidget);
      expect(find.text('done · 07:40'), findsOneWidget);

      await tester.tap(
          find.byKey(const Key('ticked-undo-rtn-pills-2026-10-25')));
      await tester.pumpAndSettle();
      expect(repo.undone, ['rtn-pills 2026-10-25']);
    });

    testWidgets('an agenda of ticks only is not empty', (tester) async {
      final repo = _StubRepository(
        response: AgendaResponse(
          date: '2026-10-26',
          granularity: 'day',
          from: '2026-10-26',
          to: '2026-10-26',
          routineItems: const [],
          tickedItems: const [
            AgendaTickedItem(
              routineId: 'rtn-bill',
              routineName: 'Pay the bill',
              kind: RoutineKind.oneOff,
              scheduledFor: '2026-10-26',
              status: OccurrenceStatus.done,
              tickedAt: '2026-10-26T07:40:00+01:00',
            ),
          ],
        ),
      );
      await _pumpScreen(tester, repository: repo);

      expect(find.text('No items for this date'), findsNothing);
      expect(find.text('Done today (1)'), findsOneWidget);
    });

    testWidgets('every row can be ticked off; no action-item checkbox',
        (tester) async {
      final repo = _StubRepository(response: routineAgenda([waiting, task]));
      await _pumpScreen(tester, repository: repo);

      expect(find.byType(Checkbox), findsNothing);
      expect(find.text('Action Items'), findsNothing);
      for (final name in ['Invoice', 'Call the plumber']) {
        await tester.tap(find.text(name));
        await tester.pumpAndSettle();
      }
      expect(find.byKey(const Key('routine-complete-rtn-inv')), findsOneWidget);
      expect(
          find.byKey(const Key('routine-complete-rtn-task')), findsOneWidget);
    });
  });
}
