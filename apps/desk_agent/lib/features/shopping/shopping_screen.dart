import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pa_core/features/shopping/domain/shopping_models.dart';

import 'package:desk_agent/config/desk_config_provider.dart';
import 'package:desk_agent/features/common/section_view.dart';
import 'package:desk_agent/features/shopping/shopping_providers.dart';

/// Zakupy — what's on the owner's shopping list, read from personal-agent.
/// Read-only in this slice (A3 D8); adding and ticking off come later.
class ShoppingScreen extends ConsumerWidget {
  const ShoppingScreen({super.key, this.onOpenSettings});

  final VoidCallback? onOpenSettings;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final configured = ref.watch(deskConfigProvider).isConfigured;
    if (!configured) {
      return NotConnected(onOpenSettings: onOpenSettings);
    }

    final shopping = ref.watch(shoppingProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader(
          title: 'Zakupy',
          onRefresh: () => ref.invalidate(shoppingProvider),
          busy: shopping.isLoading,
        ),
        const Divider(height: 1),
        Expanded(
          child: shopping.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (e, _) => SectionError(
              message: '$e',
              onRetry: () => ref.invalidate(shoppingProvider),
            ),
            data: (data) => _ShoppingBody(data: data),
          ),
        ),
      ],
    );
  }
}

class _ShoppingBody extends StatelessWidget {
  const _ShoppingBody({required this.data});

  final ShoppingData data;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (data.items.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.shopping_cart_outlined,
                size: 40, color: theme.colorScheme.outline),
            const SizedBox(height: 12),
            Text('Lista zakupów jest pusta.',
                style: theme.textTheme.bodyLarge),
          ],
        ),
      );
    }
    return ListView(
      padding: const EdgeInsets.fromLTRB(24, 16, 24, 24),
      children: [
        SectionCard(
          icon: Icons.shopping_cart_outlined,
          title: 'Do kupienia',
          line: '${data.items.length} '
              '${data.items.length == 1 ? 'rzecz' : 'rzeczy'}',
          children: [
            for (final item in data.items)
              _ItemRow(item: item, catalogue: data.catalogue),
          ],
        ),
      ],
    );
  }
}

class _ItemRow extends StatelessWidget {
  const _ItemRow({required this.item, required this.catalogue});

  final ShoppingItem item;
  final ShoppingCatalogue catalogue;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 10, left: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Icon(Icons.radio_button_unchecked,
                size: 16, color: theme.colorScheme.outline),
          ),
          const SizedBox(width: 10),
          Expanded(child: Text(item.text, style: theme.textTheme.bodyLarge)),
          if (item.storeTypes.isNotEmpty) ...[
            const SizedBox(width: 10),
            Wrap(
              spacing: 6,
              runSpacing: 4,
              children: [
                for (final id in item.storeTypes)
                  _StoreChip(label: catalogue.label(id)),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _StoreChip extends StatelessWidget {
  const _StoreChip({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: scheme.secondaryContainer,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(label,
          style: Theme.of(context)
              .textTheme
              .labelSmall
              ?.copyWith(color: scheme.onSecondaryContainer)),
    );
  }
}
