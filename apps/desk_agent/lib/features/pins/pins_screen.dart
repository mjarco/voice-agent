import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pa_core/core/models/pin.dart';

import 'package:desk_agent/config/desk_config_provider.dart';
import 'package:desk_agent/features/common/section_view.dart';
import 'package:desk_agent/features/pins/pins_providers.dart';

/// Pinezki — the owner's pins (named facts the agent keeps), read from
/// personal-agent. Read-only in this slice (A3 D11); opening a pin's text and
/// unpinning come later.
class PinsScreen extends ConsumerWidget {
  const PinsScreen({super.key, this.onOpenSettings});

  final VoidCallback? onOpenSettings;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final configured = ref.watch(deskConfigProvider).isConfigured;
    if (!configured) {
      return NotConnected(onOpenSettings: onOpenSettings);
    }

    final pins = ref.watch(pinsProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader(
          title: 'Pinezki',
          onRefresh: () => ref.invalidate(pinsProvider),
          busy: pins.isLoading,
        ),
        const Divider(height: 1),
        Expanded(
          child: pins.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (e, _) => SectionError(
              message: '$e',
              onRetry: () => ref.invalidate(pinsProvider),
            ),
            data: (items) => _PinsBody(items: items),
          ),
        ),
      ],
    );
  }
}

class _PinsBody extends StatelessWidget {
  const _PinsBody({required this.items});

  final List<PinSummary> items;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (items.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.push_pin_outlined,
                size: 40, color: theme.colorScheme.outline),
            const SizedBox(height: 12),
            Text('Brak pinezek.', style: theme.textTheme.bodyLarge),
          ],
        ),
      );
    }
    return ListView(
      padding: const EdgeInsets.fromLTRB(24, 16, 24, 24),
      children: [
        for (final p in items)
          Card(
            margin: const EdgeInsets.only(bottom: 8),
            child: ListTile(
              leading: Icon(Icons.push_pin_outlined,
                  color: theme.colorScheme.primary),
              title: Text(p.pinName),
              subtitle: Text(_date(p.createdAt),
                  style: TextStyle(color: theme.colorScheme.outline)),
            ),
          ),
      ],
    );
  }

  String _date(DateTime t) {
    final l = t.toLocal();
    String two(int n) => n.toString().padLeft(2, '0');
    return '${l.year}-${two(l.month)}-${two(l.day)}';
  }
}
