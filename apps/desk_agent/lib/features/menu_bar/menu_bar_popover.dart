import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pa_core/core/models/today.dart';

import 'package:desk_agent/core/menu_bar/menu_bar_presence.dart';
import 'package:desk_agent/features/today/today_providers.dart';

/// The small window under the menu-bar icon (A4): the day's status at the top,
/// and a way into the full window. The quick field and the mic land in a later
/// slice (A4 D4 / A5).
class MenuBarPopover extends ConsumerWidget {
  const MenuBarPopover({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final day = ref.watch(todayProvider);
    final attention =
        day.asData?.value.attention ?? const TodayAttention();
    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _Header(attention: attention),
              const SizedBox(height: 12),
              Expanded(
                child: _Status(
                  day: day,
                  attention: attention,
                ),
              ),
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  onPressed: () =>
                      ref.read(menuBarPresenceProvider).openFull(),
                  icon: const Icon(Icons.open_in_full, size: 18),
                  label: const Text('Otwórz pełny widok'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.attention});

  final TodayAttention attention;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      children: [
        Icon(
          attention.isOrange ? Icons.circle : Icons.circle_outlined,
          size: 14,
          color: attention.isOrange
              ? const Color(0xFFFF9500) // macOS systemOrange
              : theme.colorScheme.outline,
        ),
        const SizedBox(width: 8),
        Text('desk-agent', style: theme.textTheme.titleMedium),
      ],
    );
  }
}

class _Status extends StatelessWidget {
  const _Status({required this.day, required this.attention});

  final AsyncValue<TodayView> day;
  final TodayAttention attention;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return day.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (_, _) => Text(
        'Nie udało się odczytać dnia.',
        style: theme.textTheme.bodyMedium,
      ),
      data: (_) {
        final quiet = !attention.isOrange;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              quiet ? 'Dzień jest spokojny.' : attention.line,
              style: theme.textTheme.bodyLarge?.copyWith(
                color: quiet
                    ? theme.colorScheme.onSurfaceVariant
                    : theme.colorScheme.onSurface,
                fontWeight: quiet ? FontWeight.normal : FontWeight.w600,
              ),
            ),
          ],
        );
      },
    );
  }
}
