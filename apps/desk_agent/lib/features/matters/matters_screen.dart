import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pa_core/core/models/matter.dart';

import 'package:desk_agent/config/desk_config_provider.dart';
import 'package:desk_agent/features/common/section_view.dart';
import 'package:desk_agent/features/matters/matters_providers.dart';

/// Sprawy — the owner's matters (things that run over days with a state), read
/// from personal-agent. Read-only in this slice (A3 D7); opening and editing a
/// matter come later.
class MattersScreen extends ConsumerWidget {
  const MattersScreen({super.key, this.onOpenSettings});

  final VoidCallback? onOpenSettings;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final configured = ref.watch(deskConfigProvider).isConfigured;
    if (!configured) {
      return NotConnected(onOpenSettings: onOpenSettings);
    }

    final matters = ref.watch(mattersProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader(
          title: 'Sprawy',
          onRefresh: () => ref.invalidate(mattersProvider),
          busy: matters.isLoading,
        ),
        const Divider(height: 1),
        Expanded(
          child: matters.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (e, _) => SectionError(
              message: '$e',
              onRetry: () => ref.invalidate(mattersProvider),
            ),
            data: (items) => _MattersBody(items: items),
          ),
        ),
      ],
    );
  }
}

class _MattersBody extends StatelessWidget {
  const _MattersBody({required this.items});

  final List<MatterSummary> items;

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) {
      final theme = Theme.of(context);
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.topic_outlined,
                size: 40, color: theme.colorScheme.outline),
            const SizedBox(height: 12),
            Text('Brak spraw.', style: theme.textTheme.bodyLarge),
          ],
        ),
      );
    }
    return ListView(
      padding: const EdgeInsets.fromLTRB(24, 16, 24, 24),
      children: [for (final m in items) _MatterCard(matter: m)],
    );
  }
}

class _MatterCard extends StatelessWidget {
  const _MatterCard({required this.matter});

  final MatterSummary matter;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Text(matter.title,
                      style: theme.textTheme.titleMedium),
                ),
                const SizedBox(width: 12),
                _StatusBadge(status: matter.status),
              ],
            ),
            ..._detail(theme),
          ],
        ),
      ),
    );
  }

  List<Widget> _detail(ThemeData theme) {
    final rows = <Widget>[];
    if (matter.nextStep.isNotEmpty) {
      rows.add(_line(theme, Icons.arrow_forward, matter.nextStep));
    } else if (matter.status == MatterStatus.waiting &&
        matter.waitingFor.isNotEmpty) {
      rows.add(_line(theme, Icons.hourglass_empty, 'Czeka na: ${matter.waitingFor}'));
    } else if (matter.lastEntry.isNotEmpty) {
      rows.add(_line(theme, Icons.notes, matter.lastEntry, muted: true));
    }
    if (matter.standingStill) {
      rows.add(_line(theme, Icons.pause_circle_outline, 'Stoi w miejscu',
          muted: true));
    }
    return rows;
  }

  Widget _line(ThemeData theme, IconData icon, String text,
      {bool muted = false}) {
    final color = muted ? theme.colorScheme.outline : null;
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 16, color: color ?? theme.colorScheme.primary),
          const SizedBox(width: 8),
          Expanded(
            child: Text(text,
                style: theme.textTheme.bodyMedium?.copyWith(color: color)),
          ),
        ],
      ),
    );
  }
}

class _StatusBadge extends StatelessWidget {
  const _StatusBadge({required this.status});

  final MatterStatus status;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final color = switch (status) {
      MatterStatus.proposed => scheme.secondary,
      MatterStatus.active => scheme.primary,
      MatterStatus.waiting => scheme.tertiary,
      MatterStatus.paused => scheme.outline,
      MatterStatus.closed => scheme.outline,
      MatterStatus.unknown => scheme.outline,
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        status.label,
        style: Theme.of(context)
            .textTheme
            .labelSmall
            ?.copyWith(color: color, fontWeight: FontWeight.w600),
      ),
    );
  }
}
