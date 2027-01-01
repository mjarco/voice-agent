import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:voice_agent/core/config/app_config.dart';
import 'package:voice_agent/core/config/app_config_provider.dart';
import 'package:voice_agent/core/config/app_config_service.dart';
import 'package:pa_core/core/models/agenda.dart';
import 'package:pa_core/core/models/routine.dart';
import 'package:pa_core/core/notifications/agenda_notification_scheduler.dart';
import 'package:voice_agent/core/providers/agenda_changes_provider.dart';
import 'package:voice_agent/core/providers/session_active_provider.dart';
import 'package:pa_core/features/agenda/domain/agenda_days_repository.dart';
import 'package:pa_core/features/agenda/domain/agenda_repository.dart';
import 'package:pa_core/features/agenda/domain/agenda_state.dart';

class AgendaNotifier extends StateNotifier<AgendaState> {
  AgendaNotifier(
    this._repository, {
    required AgendaDaysRepository days,
    required AgendaNotificationScheduler scheduler,
    required AppConfigService configService,
    required Ref ref,
  })  : _days = days,
        _scheduler = scheduler,
        _configService = configService,
        _ref = ref,
        super(const AgendaInitial()) {
    _selectedDate = _today();
    _setupSessionListener();
    loadAgenda();
  }

  final AgendaRepository _repository;
  final AgendaDaysRepository _days;
  final AgendaNotificationScheduler _scheduler;
  final AppConfigService _configService;
  final Ref _ref;
  late DateTime _selectedDate;

  DateTime get selectedDate => _selectedDate;

  String get _dateString =>
      '${_selectedDate.year}-${_selectedDate.month.toString().padLeft(2, '0')}-${_selectedDate.day.toString().padLeft(2, '0')}';

  static DateTime _today() {
    final now = DateTime.now();
    return DateTime(now.year, now.month, now.day);
  }

  bool get isToday {
    final now = DateTime.now();
    return _selectedDate.year == now.year &&
        _selectedDate.month == now.month &&
        _selectedDate.day == now.day;
  }

  /// Per P040 §Session Gating:
  ///   true → false: full refresh (occurrence may have been added during the
  ///   session via the web UI; only a fetch surfaces it).
  ///   false → true: reconcile-only against current cached response
  ///   (cancels per-occurrence reminders without a network round trip).
  void _setupSessionListener() {
    // A task swiped on Dziś (V1 of the redesign): read the day again.
    _ref.listen<int>(agendaChangesProvider, (_, _) => unawaited(refresh()));
    // A6: a reminders Settings change (toggle or lead) re-reconciles against
    // the day already loaded, so it takes effect without a refresh.
    _ref.listen<AppConfig>(appConfigProvider, (prev, next) {
      if (prev == null) return;
      if (prev.remindersEnabled == next.remindersEnabled &&
          prev.reminderLeadMinutes == next.reminderLeadMinutes) {
        return;
      }
      final s = state;
      if (s is AgendaLoaded && isToday) {
        unawaited(_safeReconcile(
          s.response,
          sessionActive: _ref.read(sessionActiveProvider),
        ));
      }
    });
    _ref.listen<bool>(sessionActiveProvider, (prev, next) {
      if (prev == null) return;
      if (prev == false && next == true) {
        final s = state;
        if (s is AgendaLoaded && isToday) {
          unawaited(_safeReconcile(s.response, sessionActive: true));
        }
      } else if (prev == true && next == false) {
        unawaited(refresh());
      }
    });
  }

  Future<void> loadAgenda() async {
    // Past days are not shown (off-roadmap 2026-11-11-va-polish, the owner:
    // "Zablokujmy taki widok"); what is overdue shows on today. A screen
    // left open overnight comes back to today here.
    if (_selectedDate.isBefore(_today())) _selectedDate = _today();
    final cached = await _repository.getCachedAgenda(_dateString);
    state = AgendaLoading(cached: cached);

    try {
      final response = await _fetchDay();
      state = AgendaLoaded(
        response: response,
        fetchedAt: DateTime.now(),
      );
      await _repository.cacheAgenda(_dateString, response);
      // Persist last-fetch-at for the foreground staleness trigger
      // (app-resume check) and the bg isolate's 50-min skip guard.
      unawaited(_configService.setLastAgendaFetchAt(DateTime.now()));
      // Fire-and-forget reconcile, only for today (non-today views are for
      // browsing — they must not drive OS notification scheduling).
      if (isToday) {
        unawaited(_safeReconcile(
          response,
          sessionActive: _ref.read(sessionActiveProvider),
        ));
      }
    } catch (e) {
      state = AgendaError(message: e.toString(), cached: cached);
      // Per P040 §Reconciler Triggers: do NOT reconcile from error(cached).
      // Stale-data reconciliation could fire reminders for items that no
      // longer exist on the server.
    }
  }

  /// Today from the agenda's own route, which the reminders are planned from.
  /// Another day from `/agenda/days` (ADR-API-162 of personal-agent): the old
  /// route shows on every later day what is overdue now, this one only what
  /// falls on that day. An older personal-agent has no such route.
  Future<AgendaResponse> _fetchDay() async {
    final date = _dateString;
    if (!isToday) {
      try {
        final days = await _days.fetchDays(date, 1);
        for (final d in days.days) {
          if (d.date == date) return d;
        }
      } on AgendaException catch (e) {
        if (e.statusCode != 404) rethrow;
      }
    }
    return _repository.fetchAgenda(date);
  }

  Future<void> _safeReconcile(
    AgendaResponse response, {
    required bool sessionActive,
  }) async {
    try {
      final config = _ref.read(appConfigProvider);
      await _scheduler.reconcile(
        response,
        sessionActive: sessionActive,
        remindersEnabled: config.remindersEnabled,
        lead: Duration(minutes: config.reminderLeadMinutes),
      );
    } catch (e, st) {
      if (kDebugMode) {
        debugPrint('[AgendaNotifier] reconcile failed: $e\n$st');
      }
    }
  }

  Future<void> refresh() => loadAgenda();

  /// Pull-to-refresh: personal-agent reads the calendars first, then the
  /// agenda reloads (#375). A failed calendar refresh (offline, an older
  /// personal-agent without the route) still reloads the agenda: a calendar
  /// behind shows its stale note from `calendar_sources`.
  Future<void> refreshWithCalendars() async {
    try {
      await _repository.refreshCalendars();
    } catch (e) {
      if (kDebugMode) {
        debugPrint('[AgendaNotifier] calendar refresh failed: $e');
      }
    }
    await loadAgenda();
  }

  /// A day before today selects today (see [loadAgenda]).
  void selectDate(DateTime date) {
    _selectedDate = DateTime(date.year, date.month, date.day);
    loadAgenda();
  }

  void goToToday() => selectDate(DateTime.now());

  /// False on today: the agenda of past days is not shown.
  bool get canGoBack => _selectedDate.isAfter(_today());

  /// Back one day, never before today.
  void previousDay() {
    if (!canGoBack) return;
    selectDate(_dayAfter(_selectedDate, -1));
  }

  void nextDay() => selectDate(_dayAfter(_selectedDate, 1));

  /// The calendar day [days] away; not a multiple of 24 h, which misses a day
  /// or repeats one across a clock change.
  static DateTime _dayAfter(DateTime day, int days) =>
      DateTime(day.year, day.month, day.day + days);

  /// Ticks off the [item] (done or skipped) through resolve: a recurring
  /// routine on its day, a one-off on its due day. Returns null when it was
  /// stored, otherwise the short reason the snackbar shows.
  Future<String?> resolveOccurrence(
    AgendaRoutineItem item,
    OccurrenceStatus status,
  ) async {
    try {
      await _repository.resolveOccurrence(item.routineId, status,
          scheduledFor: item.isOneOff ? null : item.scheduledFor);
      await loadAgenda();
      return null;
    } catch (e) {
      return refusalMessage(e, status);
    }
  }

  /// Undoes the tick of [item] just made (the snackbar's Undo). Returns null
  /// when it was undone, otherwise the reason.
  Future<String?> undoOccurrence(AgendaRoutineItem item) =>
      _undo(item.routineId, item.isOneOff ? null : item.scheduledFor);

  /// Undoes a tick listed under done ([AgendaResponse.tickedItems]). The day
  /// is always sent: a recurring routine needs it, and for a one-off or
  /// someday routine personal-agent removes its one tick whatever the day.
  Future<String?> undoTicked(AgendaTickedItem item) =>
      _undo(item.routineId, item.scheduledFor);

  Future<String?> _undo(String routineId, String? scheduledFor) async {
    try {
      await _repository.unresolveOccurrence(routineId,
          scheduledFor: scheduledFor);
      await loadAgenda();
      return null;
    } catch (e) {
      final code = e is AgendaException ? e.code : null;
      return code == 'not_resolved' ? 'Nothing to undo' : 'Failed to undo';
    }
  }
}

/// Why a tick-off was not stored, said by the server's refusal where it has
/// one (personal-agent: 409 already resolved or not active, 422 no
/// occurrence that day, 404 no such routine).
String refusalMessage(Object error, OccurrenceStatus status) {
  final e = error is AgendaException ? error : null;
  if (e?.code == 'routine_not_active') return 'The routine is paused';
  return switch (e?.statusCode) {
    409 => 'Already ticked off',
    422 => 'Nothing due that day',
    404 => 'Routine not found',
    _ => status == OccurrenceStatus.skipped
        ? 'Failed to skip'
        : 'Failed to tick off',
  };
}
