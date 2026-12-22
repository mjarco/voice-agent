import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:voice_agent/app/background/widget_refresh.dart';
import 'package:voice_agent/app/background/wire_agenda_for_background.dart';
import 'package:voice_agent/core/background/workmanager_core_boot.dart';
import 'package:workmanager/workmanager.dart';

/// Unique task name for the periodic agenda-refresh task.
const String agendaRefreshTaskName = 'agendaRefresh';

/// Minimum interval between bg runs to avoid redundant work when the
/// foreground has recently refreshed. See ADR-NET-002 P040 amendment.
const Duration _bgSkipIfRecentThan = Duration(minutes: 50);

/// Workmanager isolate entrypoint. Must be a top-level function annotated
/// with `@pragma('vm:entry-point')` so tree-shaking does not remove it
/// (the isolate spawns into the entrypoint without going through main()).
///
/// Construction follows ADR-PLATFORM-007: `coreBoot()` for core deps,
/// `wireAgendaForBackground()` for feature deps. No `ProviderContainer`.
@pragma('vm:entry-point')
void agendaRefreshDispatcher() {
  Workmanager().executeTask((task, inputData) async {
    // One dispatcher for every task (workmanager takes one), one core boot
    // for each (ADR-PLATFORM-007); the widget's read is ADR-PLATFORM-015's.
    if (task != agendaRefreshTaskName && task != widgetRefreshTaskName) {
      return Future.value(true);
    }

    try {
      WidgetsFlutterBinding.ensureInitialized();

      final core = await coreBoot();
      if (task == widgetRefreshTaskName) {
        await refreshWidgetInBackground(core);
        return true;
      }
      final agenda = wireAgendaForBackground(core);

      // Skip if foreground recently refreshed — saves a network round trip
      // and avoids redundant OS notification queue churn.
      final last = await core.configService.getLastAgendaFetchAt();
      final now = DateTime.now();
      if (last != null && now.difference(last) < _bgSkipIfRecentThan) {
        return true;
      }

      final today = _today();
      final response = await agenda.repository.fetchAgenda(today);
      // A6: honour the owner's reminders Settings in the bg isolate too.
      final config = await core.configService.load();
      await agenda.scheduler.reconcile(
        response,
        sessionActive: false,
        remindersEnabled: config.remindersEnabled,
        lead: Duration(minutes: config.reminderLeadMinutes),
      );
      await core.configService.setLastAgendaFetchAt(now);
      return true;
    } catch (e, st) {
      if (kDebugMode) {
        debugPrint('[agendaRefreshDispatcher] $task failed: $e\n$st');
      }
      // Returning false signals workmanager to retry with backoff.
      return false;
    }
  });
}

String _today() {
  final now = DateTime.now();
  final y = now.year.toString().padLeft(4, '0');
  final m = now.month.toString().padLeft(2, '0');
  final d = now.day.toString().padLeft(2, '0');
  return '$y-$m-$d';
}
