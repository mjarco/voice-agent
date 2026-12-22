import 'dart:io' show Platform;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:timezone/data/latest_all.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;
import 'package:pa_core/core/notifications/domain/notification_service.dart';

import 'package:desk_agent/core/notifications/desk_notification_service.dart';
import 'package:desk_agent/core/notifications/notification_providers.dart';

void main() {
  tz_data.initializeTimeZones();
  final warsaw = tz.getLocation('Europe/Warsaw');

  group('DeskNotificationService off macOS (the test host is Linux/CI)', () {
    test('is a safe no-op so the reconciler short-circuits', () async {
      // The whole suite runs off macOS; the guard is what keeps a dev build
      // and the test host from calling an unimplemented plugin.
      if (Platform.isMacOS) return;
      final service = DeskNotificationService();
      await service.init();
      expect(await service.isPermitted(), isFalse);
      expect(await service.requestPermission(), isFalse);
      await service.schedule(ScheduledNotification(
        id: 123456,
        title: 'Dentist',
        body: 'o 15:40',
        fireAt: tz.TZDateTime(warsaw, 2026, 5, 17, 15, 37),
        payload: '/agenda',
      ));
      // Nothing reaches the OS, and the in-memory snapshot stays empty.
      expect(await service.currentlyScheduled(), isEmpty);
    });
  });

  group('deskReminderSchedulerProvider', () {
    test('builds inert under FLUTTER_TEST without touching the plugin', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      // Reading it must not throw (no plugin init, no agenda subscription).
      final scheduler = container.read(deskReminderSchedulerProvider);
      expect(scheduler, isA<DeskReminderScheduler>());
    });
  });
}
