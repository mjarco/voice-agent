import 'dart:io' show Platform;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:timezone/timezone.dart' as tz;
import 'package:pa_core/core/models/agenda.dart';
import 'package:pa_core/core/notifications/agenda_notification_scheduler.dart';

import 'package:desk_agent/config/desk_config.dart';
import 'package:desk_agent/config/desk_config_provider.dart';
import 'package:desk_agent/core/menu_bar/menu_bar_presence.dart';
import 'package:desk_agent/core/navigation.dart';
import 'package:desk_agent/core/tabs/desk_tabs.dart';
import 'package:desk_agent/core/notifications/desk_notification_service.dart';
import 'package:desk_agent/features/agenda/agenda_providers.dart';

/// The single notification writer for desk-agent (ADR-NOTIF-001 of
/// voice-agent). One instance per process; off macOS it is a no-op.
final notificationServiceProvider = Provider<DeskNotificationService>((ref) {
  return DeskNotificationService();
});

/// Drives the shared reminder reconciler off the day's agenda and routes a
/// reminder tap to the Agenda section.
class DeskReminderScheduler {
  DeskReminderScheduler(this._ref, this._service);

  final Ref _ref;
  final DeskNotificationService _service;

  AgendaNotificationScheduler? _scheduler;
  Future<void>? _initFuture;
  bool _permissionAsked = false;

  /// Initialises the plugin (sets `tz.local`) once, then builds the reconciler
  /// against the resolved local zone.
  Future<void> _ensureInit() {
    return _initFuture ??= () async {
      await _service.init();
      _scheduler = AgendaNotificationScheduler(
        service: _service,
        location: tz.local,
        clock: DateTime.now,
      );
    }();
  }

  /// Reconciles the OS notification queue against the latest agenda. The first
  /// agenda triggers the one macOS permission prompt.
  Future<void> onAgenda(AsyncValue<AgendaResponse> value) async {
    final agenda = value.valueOrNull;
    if (agenda != null) await _reconcile(agenda);
  }

  /// A Settings change (toggle or lead) re-reconciles against the agenda
  /// already in hand, so it takes effect without waiting for a refresh.
  Future<void> onSettingsChanged() async {
    final agenda = _ref.read(agendaProvider).valueOrNull;
    if (agenda != null) await _reconcile(agenda);
  }

  Future<void> _reconcile(AgendaResponse agenda) async {
    await _ensureInit();
    if (!_permissionAsked) {
      _permissionAsked = true;
      await _service.requestPermission();
    }
    final cfg = _ref.read(deskConfigProvider);
    await _scheduler!.reconcile(
      agenda,
      sessionActive: false,
      remindersEnabled: cfg.remindersEnabled,
      lead: Duration(minutes: cfg.reminderLeadMinutes),
    );
  }

  /// A reminder tap (`/reminder/:id` or `/agenda`) opens the full window on
  /// the Agenda section.
  void onTap(String payload) {
    // In the tab shown (Z2 D3): a reminder is not a reason for a new tab.
    activeTabContainer(_ref.container)
        .read(selectedSectionProvider.notifier)
        .state = DeskSection.agenda;
    _ref.read(menuBarPresenceProvider).openFull();
  }
}

bool get _enabled =>
    !Platform.environment.containsKey('FLUTTER_TEST') && Platform.isMacOS;

/// Watched once at the root. On macOS it reconciles reminders on every agenda
/// refresh and wires taps; off macOS and under tests it does nothing.
final deskReminderSchedulerProvider = Provider<DeskReminderScheduler>((ref) {
  final service = ref.watch(notificationServiceProvider);
  final scheduler = DeskReminderScheduler(ref, service);
  if (_enabled) {
    final sub = service.tapStream.listen(scheduler.onTap);
    ref.onDispose(sub.cancel);
    ref.listen<AsyncValue<AgendaResponse>>(
      agendaProvider,
      (_, next) => scheduler.onAgenda(next),
      fireImmediately: true,
    );
    ref.listen<DeskConfig>(deskConfigProvider, (prev, next) {
      if (prev?.remindersEnabled != next.remindersEnabled ||
          prev?.reminderLeadMinutes != next.reminderLeadMinutes) {
        scheduler.onSettingsChanged();
      }
    });
  }
  return scheduler;
});
