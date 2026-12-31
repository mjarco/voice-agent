import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pa_core/core/models/pin.dart';

import 'package:desk_agent/core/shortcuts/shortcut_scope.dart';
import 'package:desk_agent/config/desk_config_provider.dart';
import 'package:desk_agent/features/common/section_view.dart';
import 'package:desk_agent/features/common/signals.dart';
import 'package:desk_agent/features/pins/pin_form.dart';
import 'package:desk_agent/features/pins/pin_view.dart';
import 'package:desk_agent/features/pins/pins_providers.dart';

/// Pinezki — the owner's pins (named texts the agent keeps). The list stands
/// on the left; the picked pin, or the form for a new one or an edit, on the
/// right (A14 D1).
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
    final pane = ref.watch(pinPaneProvider);
    void refresh() {
      ref.invalidate(pinsProvider);
      if (pane case PinPaneView(recordId: final id)) {
        ref.invalidate(pinDetailProvider(id));
      }
    }

    // ⌘N the form of a new pin, ⌘R read again (A24 D3).
    return ShortcutScope(
      newLabel: 'Nowa pinezka',
      onNew: () =>
          ref.read(pinPaneProvider.notifier).state = const PinPaneForm(),
      onRefresh: refresh,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionHeader(
            title: 'Pinezki',
            onRefresh: refresh,
            busy: pins.isLoading,
            actions: [
              FilledButton.icon(
                key: const Key('pins-new'),
                onPressed: () => ref.read(pinPaneProvider.notifier).state =
                    const PinPaneForm(),
                icon: const Icon(Icons.add, size: 18),
                label: const Text('Nowa'),
              ),
              const SizedBox(width: 8),
            ],
          ),
          const Divider(height: 1),
          Expanded(
            child: pins.when(
              // Keeps what it shows while it reads again (a change notice, ⌘R).
              skipLoadingOnReload: true,
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (e, _) => SectionError(
                message: '$e',
                onRetry: () => ref.invalidate(pinsProvider),
              ),
              data: (items) => LayoutBuilder(
                builder: (context, box) => Padding(
                  padding: const EdgeInsets.fromLTRB(24, 16, 24, 16),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SizedBox(
                        width: box.maxWidth < 900 ? 280 : 380,
                        child: _PinsList(items: items, pane: pane),
                      ),
                      const SizedBox(width: 16),
                      Expanded(child: _Pane(pane: pane)),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _PinsList extends ConsumerWidget {
  const _PinsList({required this.items, required this.pane});

  final List<PinSummary> items;
  final PinPane pane;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    if (items.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.push_pin_outlined,
              size: 40,
              color: theme.colorScheme.outline,
            ),
            const SizedBox(height: 12),
            Text('Brak pinezek.', style: theme.textTheme.bodyLarge),
          ],
        ),
      );
    }
    final picked = switch (pane) {
      PinPaneView(recordId: final id) => id,
      PinPaneForm(pin: final pin?) => pin.recordId,
      _ => null,
    };
    return ListView(
      children: [
        // The list keys (A24 D4): Enter shows the pin, ⌘⌫ unpins it (after
        // asking: no re-pin, so no Cofnij).
        for (final (i, p) in items.indexed)
          KeyRow(
            index: i,
            id: p.recordId,
            onOpen: () => ref.read(pinPaneProvider.notifier).state =
                PinPaneView(p.recordId),
            onEdit: () => _edit(context, ref, p.recordId),
            onDelete: () => unpinPin(context, ref, p.recordId, p.pinName),
            child: Semantics(
              selected: p.recordId == picked,
              child: Padding(
                padding: const EdgeInsets.all(2),
                child: SignalRow(
                  key: Key('pin-row-${p.recordId}'),
                  // The open one in colour, the rest quiet.
                  color: p.recordId == picked
                      ? kindColor(context, 'errand')
                      : null,
                  icon: Icons.push_pin_outlined,
                  title: p.pinName,
                  subtitle: Text(pinDate(p.createdAt)),
                  onTap: () => ref.read(pinPaneProvider.notifier).state =
                      PinPaneView(p.recordId),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// E on a pin's row (Z7 D1): its form in the pane, once the pin is read; one
/// that cannot be read is shown, with what went wrong.
Future<void> _edit(BuildContext context, WidgetRef ref, String id) async {
  final container = ProviderScope.containerOf(context, listen: false);
  final pane = container.read(pinPaneProvider.notifier);
  // Shown while it is read. Anything else opened meanwhile stays.
  final waiting = PinPaneView(id);
  pane.state = waiting;
  try {
    final pin = await container.read(pinDetailProvider(id).future);
    if (context.mounted && identical(pane.state, waiting)) {
      pane.state = PinPaneForm(pin);
    }
  } on Object catch (_) {
    // The pane says why it could not be read.
  }
}

class _Pane extends StatelessWidget {
  const _Pane({required this.pane});

  final PinPane pane;

  @override
  Widget build(BuildContext context) {
    return switch (pane) {
      PinPaneEmpty() => Center(
        child: Text(
          'Wybierz pinezkę z listy albo dodaj nową.',
          style: Theme.of(context).textTheme.bodyLarge?.copyWith(
            color: Theme.of(context).colorScheme.outline,
          ),
        ),
      ),
      PinPaneView(recordId: final id) => PinView(
        key: ValueKey(id),
        recordId: id,
      ),
      PinPaneForm(pin: final pin) => SignalCard(
        key: ValueKey('form-${pin?.recordId ?? ''}'),
        color: Theme.of(context).colorScheme.primary,
        margin: EdgeInsets.zero,
        padding: EdgeInsets.zero,
        child: PinForm(pin: pin),
      ),
    };
  }
}
