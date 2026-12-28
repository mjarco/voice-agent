import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pa_core/core/models/agenda.dart';
import 'package:pa_core/features/agenda/data/api_agenda_days_repository.dart';
import 'package:pa_core/features/agenda/data/api_agenda_repository.dart';
import 'package:pa_core/features/agenda/domain/agenda_days_repository.dart';
import 'package:pa_core/features/agenda/domain/agenda_repository.dart';

import 'package:desk_agent/core/changes/pa_changes_provider.dart';
import 'package:desk_agent/core/progress/progress_providers.dart';
import 'package:desk_agent/core/api_client_provider.dart';

final agendaRepositoryProvider = Provider<AgendaRepository>((ref) {
  return ApiAgendaRepository(ref.watch(apiClientProvider));
});

/// Today's date as `YYYY-MM-DD` in the local zone, the day the Agenda section
/// opens on.
String todayDate([DateTime? now]) {
  final d = now ?? DateTime.now();
  final m = d.month.toString().padLeft(2, '0');
  final day = d.day.toString().padLeft(2, '0');
  return '${d.year}-$m-$day';
}

/// The time now, which a test sets.
final agendaClockProvider = Provider<DateTime Function()>((_) => DateTime.now);

/// The owner's agenda for today, read from personal-agent (`GET /agenda`).
/// Ticking off is A9 (agenda_screen.dart). Refetched on
/// refresh and whenever the client (address/token) changes.
final agendaProvider = FutureProvider.autoDispose<AgendaResponse>((ref) {
  ref.watch(progressChangesProvider);
  watchAreas(ref, [PaArea.commitments, PaArea.calendar]);
  return ref.watch(agendaRepositoryProvider).fetchAgenda(
        todayDate(ref.read(agendaClockProvider)()),
      );
});

final agendaDaysRepositoryProvider = Provider<AgendaDaysRepository>((ref) {
  return ApiAgendaDaysRepository(ref.watch(apiClientProvider));
});

/// Other days than today (Z4): `days` days from `from`, one by one.
final agendaDaysProvider = FutureProvider.autoDispose
    .family<AgendaDays, ({String from, int days})>((ref, span) {
  ref.watch(progressChangesProvider);
  watchAreas(ref, [PaArea.commitments, PaArea.calendar]);
  return ref
      .watch(agendaDaysRepositoryProvider)
      .fetchDays(span.from, span.days);
});

/// Reads the agenda again, whichever days are shown: [invalidate] is that of
/// a `ref` or of a container.
void rereadAgenda(void Function(ProviderOrFamily provider) invalidate) {
  invalidate(agendaProvider);
  invalidate(agendaDaysProvider);
}
