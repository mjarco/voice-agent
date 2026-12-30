import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pa_core/core/models/pin.dart';
import 'package:pa_core/features/pins/domain/pins_repository.dart';

import 'package:desk_agent/core/shortcuts/shortcut_scope.dart';
import 'package:desk_agent/features/common/section_view.dart';
import 'package:desk_agent/features/pins/pin_text.dart';
import 'package:desk_agent/features/pins/pins_providers.dart';

/// One pin, read: its title, its text as markdown with its task items to
/// tick (D2), and Edytuj / Kopiuj / Odepnij (A14 D1).
class PinView extends ConsumerWidget {
  const PinView({super.key, required this.recordId});

  final String recordId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pin = ref.watch(pinDetailProvider(recordId));
    return pin.when(
      // Keeps what it shows while it reads again (a change notice, ⌘R).
      skipLoadingOnReload: true,
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => e is PinNotFoundException
          ? Center(
              child: Text(
                'Tej pinezki już nie ma.',
                style: Theme.of(context).textTheme.bodyLarge,
              ),
            )
          : SectionError(
              message: '$e',
              onRetry: () => ref.invalidate(pinDetailProvider(recordId)),
            ),
      data: (p) => _Loaded(pin: p),
    );
  }
}

class _Loaded extends ConsumerWidget {
  const _Loaded({required this.pin});

  final PinDetail pin;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    void edit() =>
        ref.read(pinPaneProvider.notifier).state = PinPaneForm(pin);
    return ShortcutScope(
      onEdit: edit,
      child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 16, 16, 8),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SelectableText(
                      pin.pinName,
                      style: theme.textTheme.titleLarge,
                    ),
                    if (pin.aliases.isNotEmpty)
                      Text(
                        'Też: ${pin.aliases.join(', ')}',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.outline,
                        ),
                      ),
                  ],
                ),
              ),
              IconButton(
                key: const Key('pin-copy'),
                tooltip: 'Kopiuj tekst',
                icon: const Icon(Icons.copy),
                onPressed: () {
                  Clipboard.setData(ClipboardData(text: pin.text));
                  ScaffoldMessenger.of(context)
                    ..hideCurrentSnackBar()
                    ..showSnackBar(
                      const SnackBar(content: Text('Skopiowano tekst')),
                    );
                },
              ),
              IconButton(
                key: const Key('pin-edit'),
                tooltip: 'Edytuj',
                icon: const Icon(Icons.edit_outlined),
                onPressed: edit,
              ),
              IconButton(
                key: const Key('pin-unpin'),
                tooltip: 'Odepnij',
                icon: const Icon(Icons.delete_outline),
                onPressed: () => unpinPin(context, ref, pin.recordId, pin.pinName),
              ),
            ],
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(24, 16, 24, 24),
            child: PinText(pin: pin),
          ),
        ),
      ],
      ),
    );
  }
}

/// Asks, then unpins the pin [recordId] named [name] (the pane's bin, and
/// ⌘⌫ on its row, A24 D4). PA has no re-pin, so it asks first instead of
/// offering Cofnij.
Future<void> unpinPin(BuildContext context, WidgetRef ref, String recordId,
    String name) async {
  final messenger = ScaffoldMessenger.of(context);
  // The row that asked may be rebuilt while the question is open (A24 D7).
  final container = ProviderScope.containerOf(context, listen: false);
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Odpiąć pinezkę?'),
      content: Text('„$name” zniknie z pinezek.'),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: const Text('Anuluj'),
        ),
        FilledButton(
          key: const Key('pin-unpin-confirm'),
          onPressed: () => Navigator.pop(ctx, true),
          child: const Text('Odepnij'),
        ),
      ],
    ),
  );
  if (ok != true) return;
  try {
    await container.read(pinsRepositoryProvider).unpin(recordId);
  } on PinNotFoundException {
    // Already gone: the list is read again below, as after a success.
  } catch (e) {
    final reason = e is PinsException ? e.message : '$e';
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text('Nie odpięto: $reason')));
    return;
  }
  container.read(pinPaneProvider.notifier).state = const PinPaneEmpty();
  container.invalidate(pinsProvider);
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text('Odpięto „$name”')));
}
