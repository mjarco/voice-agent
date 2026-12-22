import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pa_core/core/models/today.dart';

import 'package:desk_agent/config/desk_config_provider.dart';
import 'package:desk_agent/features/common/section_view.dart';
import 'package:desk_agent/features/today/today_providers.dart';

/// Dziś — the owner's day as personal-agent composes it. Read-only in this
/// slice (A3 D2); the day's actions come later.
class TodayScreen extends ConsumerWidget {
  const TodayScreen({super.key, this.onOpenSettings});

  final VoidCallback? onOpenSettings;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final configured = ref.watch(deskConfigProvider).isConfigured;
    if (!configured) {
      return NotConnected(onOpenSettings: onOpenSettings);
    }

    final today = ref.watch(todayProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader(
          title: 'Dziś',
          onRefresh: () => ref.invalidate(todayProvider),
          busy: today.isLoading,
        ),
        const Divider(height: 1),
        Expanded(
          child: today.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (e, _) => SectionError(
              message: '$e',
              onRetry: () => ref.invalidate(todayProvider),
            ),
            data: (view) => _TodayBody(view: view),
          ),
        ),
      ],
    );
  }
}

class _TodayBody extends StatelessWidget {
  const _TodayBody({required this.view});

  final TodayView view;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ListView(
      padding: const EdgeInsets.fromLTRB(24, 16, 24, 24),
      children: [
        if (view.title.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 16),
            child: Text(view.title, style: theme.textTheme.titleLarge),
          ),
        SectionCard(
          icon: Icons.event_note_outlined,
          title: 'Agenda',
          line: view.agenda.line,
          children: [
            for (final item in view.agenda.items) _AgendaTile(item: item),
          ],
        ),
        SectionCard(
          icon: Icons.restaurant_outlined,
          title: 'Jedzenie',
          line: view.food.line,
        ),
        SectionCard(
          icon: Icons.topic_outlined,
          title: 'Sprawy',
          children: [
            for (final m in view.matters.items)
              ListTile(
                dense: true,
                title: Text(m.title),
                subtitle: m.line.isEmpty ? null : Text(m.line),
              ),
          ],
        ),
        SectionCard(
          icon: Icons.shopping_cart_outlined,
          title: 'Zakupy',
          line: view.shopping.line,
        ),
      ],
    );
  }
}

class _AgendaTile extends StatelessWidget {
  const _AgendaTile({required this.item});

  final TodayItem item;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ListTile(
      dense: true,
      leading: Icon(
        item.isTask ? Icons.check_circle_outline : Icons.schedule,
        color: item.overdue ? theme.colorScheme.error : null,
      ),
      title: Text(item.title),
      subtitle: item.note.isEmpty ? null : Text(item.note),
      trailing: item.time.isEmpty ? null : Text(item.time),
    );
  }
}
