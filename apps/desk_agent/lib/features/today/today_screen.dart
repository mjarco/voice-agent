import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pa_core/core/models/today.dart';

import 'package:desk_agent/config/desk_config_provider.dart';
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
      return _NotConfigured(onOpenSettings: onOpenSettings);
    }

    final today = ref.watch(todayProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Header(
          onRefresh: () => ref.invalidate(todayProvider),
          busy: today.isLoading,
        ),
        const Divider(height: 1),
        Expanded(
          child: today.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (e, _) => _Error(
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

class _Header extends StatelessWidget {
  const _Header({required this.onRefresh, required this.busy});

  final VoidCallback onRefresh;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 16, 16, 16),
      child: Row(
        children: [
          Text('Dziś', style: Theme.of(context).textTheme.headlineSmall),
          const Spacer(),
          IconButton(
            tooltip: 'Odśwież',
            onPressed: busy ? null : onRefresh,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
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
        _Block(
          icon: Icons.event_note_outlined,
          title: 'Agenda',
          line: view.agenda.line,
          children: [
            for (final item in view.agenda.items) _AgendaTile(item: item),
          ],
        ),
        _Block(
          icon: Icons.restaurant_outlined,
          title: 'Jedzenie',
          line: view.food.line,
        ),
        _Block(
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
        _Block(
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

class _Block extends StatelessWidget {
  const _Block({
    required this.icon,
    required this.title,
    this.line = '',
    this.children = const [],
  });

  final IconData icon;
  final String title;
  final String line;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, size: 20, color: theme.colorScheme.primary),
                const SizedBox(width: 8),
                Text(title, style: theme.textTheme.titleMedium),
              ],
            ),
            if (line.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 6, left: 28),
                child: Text(line, style: theme.textTheme.bodyMedium),
              ),
            ...children,
          ],
        ),
      ),
    );
  }
}

class _Error extends StatelessWidget {
  const _Error({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.cloud_off, size: 40, color: theme.colorScheme.error),
          const SizedBox(height: 12),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 32),
            child: Text(message, textAlign: TextAlign.center),
          ),
          const SizedBox(height: 12),
          FilledButton.tonal(onPressed: onRetry, child: const Text('Spróbuj ponownie')),
        ],
      ),
    );
  }
}

class _NotConfigured extends StatelessWidget {
  const _NotConfigured({this.onOpenSettings});

  final VoidCallback? onOpenSettings;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.settings_ethernet,
              size: 48, color: theme.colorScheme.primary),
          const SizedBox(height: 12),
          Text('Najpierw połącz z personal-agent',
              style: theme.textTheme.titleMedium),
          const SizedBox(height: 4),
          Text('Podaj adres serwera w Ustawieniach.',
              style: theme.textTheme.bodyMedium
                  ?.copyWith(color: theme.colorScheme.outline)),
          if (onOpenSettings != null) ...[
            const SizedBox(height: 16),
            FilledButton(
                onPressed: onOpenSettings, child: const Text('Ustawienia')),
          ],
        ],
      ),
    );
  }
}
