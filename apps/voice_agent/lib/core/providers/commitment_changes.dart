import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:voice_agent/core/providers/agenda_changes_provider.dart';
import 'package:voice_agent/core/providers/progress_changes_provider.dart';
import 'package:voice_agent/core/providers/routine_changes_provider.dart';

/// Tells every screen kept alive that a commitment changed (ADR-ARCH-008):
/// the agenda, the routines' section, and through the progress counter Dziś, a
/// commitment's page and the matters. Takes the container, as the row that
/// changed it may be gone by the answer.
void commitmentChanged(ProviderContainer container) {
  container.read(agendaChangesProvider.notifier).state++;
  container.read(agendaTickedProvider.notifier).state++;
  container.read(progressChangesProvider.notifier).state++;
}
