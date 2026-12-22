import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:timezone/data/latest_all.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;
import 'package:pa_core/core/notifications/domain/notification_service.dart';

/// desk-agent's [NotificationService], backed by `flutter_local_notifications`.
///
/// A6 reminders are a **macOS** feature: `flutter_local_notifications` on Linux
/// has no `zonedSchedule`, and the owner runs desk-agent on the Mac. Off macOS
/// the service is a no-op — [isPermitted] returns `false`, so the shared
/// [AgendaNotificationScheduler] short-circuits and writes nothing. The diff
/// reconciliation and single-writer invariants of ADR-NOTIF-001 (voice-agent)
/// hold here too: this is the sole writer, with its own in-memory snapshot.
class DeskNotificationService implements NotificationService {
  DeskNotificationService({FlutterLocalNotificationsPlugin? plugin})
      : _plugin = plugin ?? FlutterLocalNotificationsPlugin();

  final FlutterLocalNotificationsPlugin _plugin;
  final Map<int, ScheduledNotification> _scheduled = {};
  final StreamController<String> _tapController =
      StreamController<String>.broadcast();

  bool _initialized = false;

  /// Payloads of taps while the app runs (wired to navigation by the provider).
  Stream<String> get tapStream => _tapController.stream;

  @override
  Future<void> init() async {
    if (_initialized || !Platform.isMacOS) {
      _initialized = true;
      return;
    }

    tz_data.initializeTimeZones();
    final localName = await FlutterTimezone.getLocalTimezone();
    tz.setLocalLocation(tz.getLocation(localName));

    const initSettings = InitializationSettings(
      macOS: DarwinInitializationSettings(
        // The prompt is requested separately via requestPermission().
        requestAlertPermission: false,
        requestBadgePermission: false,
        requestSoundPermission: false,
      ),
    );

    await _plugin.initialize(
      initSettings,
      onDidReceiveNotificationResponse: (response) {
        final payload = response.payload;
        if (payload != null) _tapController.add(payload);
      },
    );

    _initialized = true;
  }

  @override
  Future<bool> requestPermission() async {
    if (!Platform.isMacOS) return false;
    return await _plugin
            .resolvePlatformSpecificImplementation<
                MacOSFlutterLocalNotificationsPlugin>()
            ?.requestPermissions(alert: true, badge: true, sound: true) ??
        false;
  }

  @override
  Future<bool> isPermitted() async {
    if (!Platform.isMacOS) return false;
    final check = await _plugin
        .resolvePlatformSpecificImplementation<
            MacOSFlutterLocalNotificationsPlugin>()
        ?.checkPermissions();
    return check?.isAlertEnabled ?? false;
  }

  @override
  Future<void> schedule(ScheduledNotification n) async {
    if (!Platform.isMacOS) return;
    await _plugin.zonedSchedule(
      n.id,
      n.title,
      n.body,
      n.fireAt,
      const NotificationDetails(
        macOS: DarwinNotificationDetails(
          presentAlert: true,
          presentBadge: true,
          presentSound: true,
        ),
      ),
      payload: n.payload,
      androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
      uiLocalNotificationDateInterpretation:
          UILocalNotificationDateInterpretation.absoluteTime,
    );
    _scheduled[n.id] = n;
  }

  @override
  Future<void> cancel(int id) async {
    if (Platform.isMacOS) await _plugin.cancel(id);
    _scheduled.remove(id);
  }

  @override
  Future<Map<int, ScheduledNotification>> currentlyScheduled() async =>
      Map<int, ScheduledNotification>.unmodifiable(_scheduled);

  @override
  Future<void> cancelAll() async {
    if (Platform.isMacOS) await _plugin.cancelAll();
    _scheduled.clear();
  }
}
