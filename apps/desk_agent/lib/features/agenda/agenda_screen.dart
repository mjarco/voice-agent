import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pa_core/core/models/agenda.dart';
import 'package:pa_core/core/models/routine.dart';

import 'package:desk_agent/config/desk_config_provider.dart';
import 'package:desk_agent/features/agenda/agenda_providers.dart';
import 'package:desk_agent/features/agenda/routines/routines_screen.dart';
import 'package:desk_agent/features/common/section_view.dart';

/// Agenda — the routines due today, the meetings, and what has been ticked off,
/// read from personal-agent. Read-only in this slice (A3 D6); ticking comes
/// later.
class AgendaScreen extends ConsumerWidget {
  const AgendaScreen({super.key, this.onOpenSettings});

  final VoidCallback? onOpenSettings;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final configured = ref.watch(deskConfigProvider).isConfigured;
    if (!configured) {
      return NotConnected(onOpenSettings: onOpenSettings);
    }

    final agenda = ref.watch(agendaProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader(
          title: 'Agenda',
          onRefresh: () => ref.invalidate(agendaProvider),
          busy: agenda.isLoading,
          actions: [
            TextButton.icon(
              key: const Key('agenda-new-routine'),
              onPressed: () async {
                if (await openRoutineForm(context, ref) != null) {
                  ref.invalidate(agendaProvider);
                }
              },
              icon: const Icon(Icons.add, size: 18),
              label: const Text('Nowa'),
            ),
            TextButton.icon(
              key: const Key('agenda-routines'),
              onPressed: () async {
                await Navigator.of(context).push(MaterialPageRoute<void>(
                    builder: (_) => const RoutinesScreen()));
                ref.invalidate(agendaProvider);
              },
              icon: const Icon(Icons.list_alt, size: 18),
              label: const Text('Rutyny'),
            ),
          ],
        ),
        const Divider(height: 1),
        Expanded(
          child: agenda.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (e, _) => SectionError(
              message: '$e',
              onRetry: () => ref.invalidate(agendaProvider),
            ),
            data: (res) => _AgendaBody(res: res),
          ),
        ),
      ],
    );
  }
}

class _AgendaBody extends StatelessWidget {
  const _AgendaBody({required this.res});

  final AgendaResponse res;

  @override
  Widget build(BuildContext context) {
    final empty = res.routineItems.isEmpty &&
        res.calendarItems.isEmpty &&
        res.tickedItems.isEmpty;
    if (empty) {
      final theme = Theme.of(context);
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.event_available_outlined,
                size: 40, color: theme.colorScheme.outline),
            const SizedBox(height: 12),
            Text('Nic na dziś.', style: theme.textTheme.bodyLarge),
          ],
        ),
      );
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(24, 16, 24, 24),
      children: [
        if (res.calendarItems.isNotEmpty)
          SectionCard(
            icon: Icons.event_outlined,
            title: 'Spotkania',
            children: [
              for (final m in res.calendarItems)
                ListTile(
                  dense: true,
                  leading: const Icon(Icons.schedule),
                  title: Text(m.title),
                  subtitle: Text('${m.when(res.date)} · ${m.calendar}'),
                ),
            ],
          ),
        if (res.routineItems.isNotEmpty)
          SectionCard(
            icon: Icons.checklist_outlined,
            title: 'Do zrobienia',
            children: [
              for (final r in res.routineItems) _RoutineTile(item: r),
            ],
          ),
        if (res.tickedItems.isNotEmpty)
          SectionCard(
            icon: Icons.done_all_outlined,
            title: 'Odhaczone',
            children: [
              for (final t in res.tickedItems) _TickedTile(item: t),
            ],
          ),
      ],
    );
  }
}

class _RoutineTile extends StatelessWidget {
  const _RoutineTile({required this.item});

  final AgendaRoutineItem item;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ListTile(
      dense: true,
      leading: Icon(
        Icons.radio_button_unchecked,
        color: item.overdue ? theme.colorScheme.error : null,
      ),
      title: Text(item.routineName),
      subtitle: item.overdue
          ? Text('zaległe',
              style: TextStyle(color: theme.colorScheme.error))
          : null,
      trailing:
          (item.startTime?.isEmpty ?? true) ? null : Text(item.startTime!),
    );
  }
}

class _TickedTile extends StatelessWidget {
  const _TickedTile({required this.item});

  final AgendaTickedItem item;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.outline;
    final skipped = item.status == OccurrenceStatus.skipped;
    return ListTile(
      dense: true,
      leading: Icon(skipped ? Icons.remove_circle_outline : Icons.check_circle,
          color: muted),
      title: Text(item.routineName, style: TextStyle(color: muted)),
      subtitle: skipped
          ? Text('pominięte', style: TextStyle(color: muted))
          : null,
      trailing: item.time == null
          ? null
          : Text(item.time!, style: TextStyle(color: muted)),
    );
  }
}
