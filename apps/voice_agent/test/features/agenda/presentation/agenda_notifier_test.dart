import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest_all.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;
import 'package:pa_core/features/agenda/domain/agenda_days_repository.dart';
import 'package:voice_agent/core/config/app_config_provider.dart';
import 'package:voice_agent/core/config/app_config_service.dart';
import 'package:pa_core/core/models/agenda.dart';
import 'package:pa_core/core/models/routine.dart';
import 'package:pa_core/core/notifications/agenda_notification_scheduler.dart';
import 'package:pa_core/core/notifications/domain/notification_service.dart';
import 'package:voice_agent/core/notifications/notification_providers.dart';
import 'package:voice_agent/core/providers/session_active_provider.dart';
import 'package:pa_core/features/agenda/domain/agenda_repository.dart';
import 'package:pa_core/features/agenda/domain/agenda_state.dart';
import 'package:voice_agent/features/agenda/presentation/agenda_notifier.dart';
import 'package:voice_agent/features/agenda/presentation/agenda_providers.dart';

/// `/agenda/days`; an older personal-agent (404) unless [day] is set.
class _Days implements AgendaDaysRepository {
  AgendaResponse? day;
  Object? error;
  final asked = <String>[];

  @override
  Future<AgendaDays> fetchDays(String from, int days) async {
    asked.add('$from $days');
    if (error != null) throw error!;
    final d = day;
    if (d == null) throw AgendaException('no route', statusCode: 404);
    return AgendaDays(today: '2026-11-01', days: [d]);
  }
}

class _MockRepository implements AgendaRepository {
  AgendaResponse? nextFetchResult;
  CachedAgenda? nextCachedResult;
  Exception? fetchError;
  Exception? actionError;

  int fetchCount = 0;
  Exception? calendarRefreshError;
  final calls = <String>[];
  String? lastUndoRoutineId;
  String? lastUndoScheduledFor;
  String? lastUpdateRoutineId;
  String? lastUpdateScheduledFor;
  OccurrenceStatus? lastUpdateStatus;

  AgendaResponse _defaultResponse(String date) => AgendaResponse(
        date: date,
        granularity: 'day',
        from: date,
        to: date,
        routineItems: [],
      );

  @override
  Future<AgendaResponse> fetchAgenda(String date) async {
    fetchCount++;
    calls.add('fetch');
    if (fetchError != null) throw fetchError!;
    return nextFetchResult ?? _defaultResponse(date);
  }

  @override
  Future<void> refreshCalendars() async {
    calls.add('refreshCalendars');
    if (calendarRefreshError != null) throw calendarRefreshError!;
  }

  @override
  Future<CachedAgenda?> getCachedAgenda(String date) async => nextCachedResult;

  @override
  Future<void> cacheAgenda(String date, AgendaResponse response) async {}

  @override
  Future<void> resolveOccurrence(
    String routineId,
    OccurrenceStatus status, {
    String? scheduledFor,
  }) async {
    lastUpdateRoutineId = routineId;
    lastUpdateScheduledFor = scheduledFor;
    lastUpdateStatus = status;
    if (actionError != null) throw actionError!;
  }

  @override
  Future<void> unresolveOccurrence(
    String routineId, {
    String? scheduledFor,
  }) async {
    calls.add('unresolve');
    lastUndoRoutineId = routineId;
    lastUndoScheduledFor = scheduledFor;
    if (actionError != null) throw actionError!;
  }
}

AgendaResponse _responseWithItems() => AgendaResponse(
      date: '2026-04-19',
      granularity: 'day',
      from: '2026-04-19',
      to: '2026-04-19',
      routineItems: [
        _recurringRow,
        _oneOffRow,
      ],
    );

const _recurringRow = AgendaRoutineItem(
  routineId: 'rtn-1',
  routineName: 'Morning routine',
  kind: RoutineKind.recurring,
  scheduledFor: '2026-09-10',
  startTime: '08:00',
  overdue: false,
  steps: [RoutineStep(text: 'Meditate', sortOrder: 0)],
);

const _oneOffRow = AgendaRoutineItem(
  routineId: 'rtn-2',
  routineName: 'Call the plumber',
  kind: RoutineKind.oneOff,
  scheduledFor: '2026-09-08',
  dueWindow: TimeWindow.week,
  overdue: false,
);

/// Minimal in-memory NotificationService for tests (mirrors the production
/// snapshot semantics so the scheduler diff behaves realistically).
class _FakeNotificationService implements NotificationService {
  final Map<int, ScheduledNotification> _snapshot = {};
  bool permitted = true;

  /// Every reconcile asks first, so this counts the reconciles.
  int permissionChecks = 0;

  Map<int, ScheduledNotification> get snapshot => Map.unmodifiable(_snapshot);

  @override
  Future<void> init() async {}
  @override
  Future<bool> requestPermission() async => permitted;
  @override
  Future<bool> isPermitted() async {
    permissionChecks++;
    return permitted;
  }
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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    tz_data.initializeTimeZones();
  });

  late _MockRepository repo;
  late _Days days;
  late _FakeNotificationService notifications;
  late AppConfigService configService;
  late ProviderContainer container;

  setUp(() {
    // Mock SharedPreferences (no platform plugin in the unit harness).
    SharedPreferences.setMockInitialValues({});

    repo = _MockRepository();
    days = _Days();
    notifications = _FakeNotificationService();
    configService = AppConfigService();
    final scheduler = AgendaNotificationScheduler(
      service: notifications,
      location: tz.local,
      clock: DateTime.now,
    );
    container = ProviderContainer(
      overrides: [
        agendaRepositoryProvider.overrideWithValue(repo),
        agendaDaysRepositoryProvider.overrideWithValue(days),
        notificationServiceProvider.overrideWithValue(notifications),
        agendaNotificationSchedulerProvider.overrideWithValue(scheduler),
        appConfigServiceProvider.overrideWithValue(configService),
      ],
    );
  });

  tearDown(() {
    container.dispose();
  });

  AgendaNotifier buildNotifier() =>
      container.read(agendaNotifierProvider.notifier);

  group('AgendaNotifier', () {
    test('constructor triggers loadAgenda and transitions to loaded',
        () async {
      repo.nextFetchResult = _responseWithItems();
      final notifier = buildNotifier();

      // Wait for async load
      await Future<void>.delayed(Duration.zero);

      expect(notifier.state, isA<AgendaLoaded>());
      final loaded = notifier.state as AgendaLoaded;
      expect(loaded.response.routineItems, hasLength(2));
    });

    test('transitions to error on fetch failure', () async {
      repo.fetchError = Exception('Network error');
      final notifier = buildNotifier();

      await Future<void>.delayed(Duration.zero);

      expect(notifier.state, isA<AgendaError>());
      expect((notifier.state as AgendaError).message, contains('Network error'));
    });

    test('error state carries cached data', () async {
      final cached = CachedAgenda(
        response: _responseWithItems(),
        fetchedAt: DateTime(2026, 4, 19, 10, 0),
      );
      repo.nextCachedResult = cached;
      repo.fetchError = Exception('Offline');
      final notifier = buildNotifier();

      await Future<void>.delayed(Duration.zero);

      expect(notifier.state, isA<AgendaError>());
      final errorState = notifier.state as AgendaError;
      expect(errorState.cached, isNotNull);
      expect(errorState.cached!.response.routineItems, hasLength(2));
    });

    test('another day is read from /agenda/days, today is not', () async {
      final notifier = buildNotifier();
      await Future<void>.delayed(Duration.zero);
      expect(days.asked, isEmpty);

      days.day = repo._defaultResponse('2030-04-20');
      repo.fetchCount = 0;
      notifier.selectDate(DateTime(2030, 4, 20));
      await Future<void>.delayed(Duration.zero);
      expect(days.asked, ['2030-04-20 1']);
      expect(repo.fetchCount, 0);
      expect(
        (notifier.state as AgendaLoaded).response.date,
        '2030-04-20',
      );
    });

    test('a failure other than a missing route is not hidden by the old one',
        () async {
      final notifier = buildNotifier();
      await Future<void>.delayed(Duration.zero);
      days.error = AgendaException('offline');
      repo.fetchCount = 0;
      notifier.selectDate(DateTime(2030, 4, 20));
      await Future<void>.delayed(Duration.zero);
      expect(repo.fetchCount, 0);
      expect(notifier.state, isA<AgendaError>());
    });

    test('selectDate changes date and triggers reload', () async {
      final notifier = buildNotifier();
      await Future<void>.delayed(Duration.zero);

      repo.fetchCount = 0;
      notifier.selectDate(DateTime(2030, 4, 20));
      await Future<void>.delayed(Duration.zero);

      expect(notifier.selectedDate, DateTime(2030, 4, 20));
      expect(repo.fetchCount, 1);
    });

    test('a day before today selects today', () async {
      final notifier = buildNotifier();
      await Future<void>.delayed(Duration.zero);

      notifier.selectDate(DateTime(2025, 1, 1));
      await Future<void>.delayed(Duration.zero);

      expect(notifier.isToday, isTrue);
    });

    test('previousDay does nothing on today', () async {
      final notifier = buildNotifier();
      await Future<void>.delayed(Duration.zero);

      expect(notifier.canGoBack, isFalse);
      repo.fetchCount = 0;
      notifier.previousDay();
      await Future<void>.delayed(Duration.zero);

      expect(notifier.isToday, isTrue);
      expect(repo.fetchCount, 0);
    });

    test('previousDay moves back one day from a later day', () async {
      final notifier = buildNotifier();
      await Future<void>.delayed(Duration.zero);

      final today = notifier.selectedDate;
      notifier.nextDay();
      notifier.nextDay();
      await Future<void>.delayed(Duration.zero);
      expect(notifier.canGoBack, isTrue);
      notifier.previousDay();
      await Future<void>.delayed(Duration.zero);

      expect(
        notifier.selectedDate,
        DateTime(today.year, today.month, today.day + 1),
      );
    });

    test('nextDay moves forward one day', () async {
      final notifier = buildNotifier();
      await Future<void>.delayed(Duration.zero);

      final before = notifier.selectedDate;
      notifier.nextDay();
      await Future<void>.delayed(Duration.zero);

      expect(
        notifier.selectedDate,
        DateTime(before.year, before.month, before.day + 1),
      );
    });

    test('goToToday resets to current date', () async {
      final notifier = buildNotifier();
      await Future<void>.delayed(Duration.zero);

      notifier.selectDate(DateTime(2030, 1, 1));
      await Future<void>.delayed(Duration.zero);

      notifier.goToToday();
      await Future<void>.delayed(Duration.zero);

      expect(notifier.isToday, isTrue);
    });

    test('resolveOccurrence skips a recurring row on its day', () async {
      final notifier = buildNotifier();
      await Future<void>.delayed(Duration.zero);

      final refusal = await notifier.resolveOccurrence(
          _recurringRow, OccurrenceStatus.skipped);

      expect(refusal, isNull);
      expect(repo.lastUpdateRoutineId, 'rtn-1');
      expect(repo.lastUpdateScheduledFor, '2026-09-10');
      expect(repo.lastUpdateStatus, OccurrenceStatus.skipped);
    });

    test('resolveOccurrence ticks a one-off off without a day', () async {
      final notifier = buildNotifier();
      await Future<void>.delayed(Duration.zero);

      final refusal =
          await notifier.resolveOccurrence(_oneOffRow, OccurrenceStatus.done);

      expect(refusal, isNull);
      expect(repo.lastUpdateRoutineId, 'rtn-2');
      expect(repo.lastUpdateScheduledFor, isNull);
      expect(repo.lastUpdateStatus, OccurrenceStatus.done);
    });

    test('resolveOccurrence gives the reason of a refusal', () async {
      final notifier = buildNotifier();
      await Future<void>.delayed(Duration.zero);

      final cases = {
        409: 'Already ticked off',
        422: 'Nothing due that day',
        404: 'Routine not found',
        400: 'Failed to tick off',
      };
      for (final MapEntry(key: code, value: text) in cases.entries) {
        repo.actionError =
            AgendaException('Server error $code', statusCode: code);
        expect(
          await notifier.resolveOccurrence(
              _recurringRow, OccurrenceStatus.done),
          text,
          reason: 'status $code',
        );
      }
      repo.actionError = AgendaException('Server error 409',
          statusCode: 409, code: 'routine_not_active');
      expect(
        await notifier.resolveOccurrence(_recurringRow, OccurrenceStatus.done),
        'The routine is paused',
      );
      repo.actionError = Exception('Offline');
      expect(
        await notifier.resolveOccurrence(
            _recurringRow, OccurrenceStatus.skipped),
        'Failed to skip',
      );
    });

    test('undoOccurrence deletes the tick and reloads', () async {
      final notifier = buildNotifier();
      await Future<void>.delayed(Duration.zero);

      repo.calls.clear();
      expect(await notifier.undoOccurrence(_recurringRow), isNull);
      expect(repo.lastUndoRoutineId, 'rtn-1');
      expect(repo.lastUndoScheduledFor, '2026-09-10');
      expect(repo.calls, ['unresolve', 'fetch']);

      expect(await notifier.undoOccurrence(_oneOffRow), isNull);
      expect(repo.lastUndoScheduledFor, isNull);

      repo.actionError = AgendaException('Server error 409',
          statusCode: 409, code: 'not_resolved');
      expect(await notifier.undoOccurrence(_oneOffRow), 'Nothing to undo');
    });

    test('undoTicked sends the tick\'s day, whatever the kind', () async {
      final notifier = buildNotifier();
      await Future<void>.delayed(Duration.zero);

      repo.calls.clear();
      const tick = AgendaTickedItem(
        routineId: 'rtn-2',
        routineName: 'Faktura',
        kind: RoutineKind.oneOff,
        scheduledFor: '2026-11-05',
        status: OccurrenceStatus.done,
        tickedAt: '2026-11-09T10:00:00+01:00',
      );
      expect(await notifier.undoTicked(tick), isNull);
      expect(repo.lastUndoRoutineId, 'rtn-2');
      expect(repo.lastUndoScheduledFor, '2026-11-05');
      expect(repo.calls, ['unresolve', 'fetch']);
    });

    test('refresh reloads data', () async {
      final notifier = buildNotifier();
      await Future<void>.delayed(Duration.zero);

      repo.fetchCount = 0;
      await notifier.refresh();

      expect(repo.fetchCount, 1);
      expect(notifier.state, isA<AgendaLoaded>());
    });

    test('refresh leaves the calendars alone', () async {
      final notifier = buildNotifier();
      await Future<void>.delayed(Duration.zero);

      repo.calls.clear();
      await notifier.refresh();

      expect(repo.calls, ['fetch']);
    });

    test('refreshWithCalendars refreshes the calendars, then the agenda',
        () async {
      final notifier = buildNotifier();
      await Future<void>.delayed(Duration.zero);

      repo.calls.clear();
      await notifier.refreshWithCalendars();

      expect(repo.calls, ['refreshCalendars', 'fetch']);
      expect(notifier.state, isA<AgendaLoaded>());
    });

    test('a failed calendar refresh still loads the agenda', () async {
      final notifier = buildNotifier();
      await Future<void>.delayed(Duration.zero);

      repo.calls.clear();
      repo.calendarRefreshError =
          AgendaException('Server error 404: not found');
      await notifier.refreshWithCalendars();

      expect(repo.calls, ['refreshCalendars', 'fetch']);
      expect(notifier.state, isA<AgendaLoaded>());
    });
  });

  // ── P040: reconcile firing conditions and session-edge wiring ──────────
  //
  // The proposal (§Reconciler Triggers, §Session Gating) defines explicit
  // rules for when the reconciler runs. These tests pin them down at the
  // notifier level so a regression (e.g., firing on non-today, firing from
  // error state) is caught at CI.

  group('P040 reconcile firing conditions', () {
    test('reconcile fires after loaded(today)', () async {
      // Default _MockRepository.fetchAgenda returns today's date string from
      // the notifier's _dateString getter, which uses DateTime.now → "today".
      repo.nextFetchResult = _responseWithItems();
      buildNotifier();
      await Future<void>.delayed(Duration.zero);

      expect(notifications.permissionChecks, 1,
          reason: 'the reconciler should have run once');
    });

    test('reconcile does NOT fire on error(cached)', () async {
      final cached = CachedAgenda(
        response: _responseWithItems(),
        fetchedAt: DateTime(2026, 4, 19, 10, 0),
      );
      repo.nextCachedResult = cached;
      repo.fetchError = Exception('Offline');

      buildNotifier();
      await Future<void>.delayed(Duration.zero);

      expect(notifications.permissionChecks, 0,
          reason: 'stale cache must not drive OS notification scheduling');
    });

    test('reconcile does NOT fire on loaded(non-today)', () async {
      repo.nextFetchResult = _responseWithItems();
      final notifier = buildNotifier();
      await Future<void>.delayed(Duration.zero);

      // Forget the initial today-load's reconcile.
      notifications.permissionChecks = 0;

      // Navigate to a non-today date.
      notifier.selectDate(DateTime(2030, 1, 1));
      await Future<void>.delayed(Duration.zero);

      expect(notifications.permissionChecks, 0,
          reason: 'non-today responses are for browsing, not scheduling');
    });

    test('lastAgendaFetchAt is persisted after loaded', () async {
      final before = DateTime.now();
      buildNotifier();
      // Allow the fire-and-forget setLastAgendaFetchAt write to complete.
      await Future<void>.delayed(const Duration(milliseconds: 10));

      final saved = await configService.getLastAgendaFetchAt();
      expect(saved, isNotNull,
          reason: 'P040 §Reconciler Triggers #2 + bg 50-min skip guard '
              'both depend on this timestamp');
      expect(saved!.isAfter(before.subtract(const Duration(seconds: 1))),
          isTrue);
    });
  });

  group('P040 session-edge wiring', () {
    test('session edge true→false triggers refresh (fetch + reconcile)',
        () async {
      buildNotifier();
      await Future<void>.delayed(Duration.zero);

      // Force the listener to observe a transition. ref.listen ignores the
      // initial value but fires on subsequent changes.
      container.read(sessionActiveProvider.notifier).state = true;
      await Future<void>.delayed(Duration.zero);
      repo.fetchCount = 0;

      // The edge of interest:
      container.read(sessionActiveProvider.notifier).state = false;
      await Future<void>.delayed(const Duration(milliseconds: 10));

      expect(repo.fetchCount, greaterThan(0),
          reason: 'true→false edge must call refresh() which re-fetches');
    });

    test('session edge false→true triggers reconcile-only (no fetch)',
        () async {
      repo.nextFetchResult = _responseWithItems();
      buildNotifier();
      await Future<void>.delayed(Duration.zero);
      repo.fetchCount = 0;

      container.read(sessionActiveProvider.notifier).state = true;
      await Future<void>.delayed(const Duration(milliseconds: 10));

      expect(repo.fetchCount, 0,
          reason: 'false→true edge must NOT re-fetch; it reconciles cached');
    });
  });
}
