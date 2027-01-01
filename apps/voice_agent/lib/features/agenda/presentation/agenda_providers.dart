import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:voice_agent/core/config/app_config_provider.dart';
import 'package:voice_agent/core/notifications/notification_providers.dart';
import 'package:voice_agent/core/providers/api_client_provider.dart';
import 'package:pa_core/features/agenda/data/api_agenda_days_repository.dart';
import 'package:pa_core/features/agenda/domain/agenda_days_repository.dart';
import 'package:pa_core/features/agenda/data/api_agenda_repository.dart';
import 'package:pa_core/features/agenda/domain/agenda_repository.dart';
import 'package:pa_core/features/agenda/domain/agenda_state.dart';
import 'package:voice_agent/features/agenda/presentation/agenda_notifier.dart';

final agendaRepositoryProvider = Provider<AgendaRepository>((ref) {
  final apiClient = ref.watch(apiClientProvider);
  return ApiAgendaRepository(apiClient);
});

final agendaDaysRepositoryProvider = Provider<AgendaDaysRepository>(
  (ref) => ApiAgendaDaysRepository(ref.watch(apiClientProvider)),
);

final agendaNotifierProvider =
    StateNotifierProvider<AgendaNotifier, AgendaState>((ref) {
  return AgendaNotifier(
    ref.watch(agendaRepositoryProvider),
    days: ref.watch(agendaDaysRepositoryProvider),
    scheduler: ref.watch(agendaNotificationSchedulerProvider),
    configService: ref.watch(appConfigServiceProvider),
    ref: ref,
  );
});
