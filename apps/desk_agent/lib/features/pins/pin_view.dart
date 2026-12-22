import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pa_core/core/models/pin.dart';
import 'package:pa_core/features/pins/domain/pins_repository.dart';

import 'package:desk_agent/features/common/section_view.dart';
import 'package:desk_agent/features/pins/pins_providers.dart';

/// One pin, read: its title, its day, its text as markdown, and Edytuj /
/// Kopiuj / Odepnij (A14 D1).
class PinView extends ConsumerWidget {
  const PinView({super.key, required this.recordId});

  final String recordId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pin = ref.watch(pinDetailProvider(recordId));
    return pin.when(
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
    return Column(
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
                onPressed: () =>
                    ref.read(pinPaneProvider.notifier).state = PinPaneForm(pin),
              ),
              IconButton(
                key: const Key('pin-unpin'),
                tooltip: 'Odepnij',
                icon: const Icon(Icons.delete_outline),
                onPressed: () => _unpin(context, ref),
              ),
            ],
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(24, 16, 24, 24),
            child: MarkdownBody(
              key: const Key('pin-text'),
              data: pin.text,
              selectable: true,
              softLineBreak: true,
            ),
          ),
        ),
      ],
    );
  }

  Future<void> _unpin(BuildContext context, WidgetRef ref) async {
    final messenger = ScaffoldMessenger.of(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Odpiąć pinezkę?'),
        content: Text('„${pin.pinName}” zniknie z pinezek.'),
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
      await ref.read(pinsRepositoryProvider).unpin(pin.recordId);
    } on PinNotFoundException {
      // Already gone: the list is read again below, as after a success.
    } catch (e) {
      final reason = e is PinsException ? e.message : '$e';
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text('Nie odpięto: $reason')));
      return;
    }
    ref.read(pinPaneProvider.notifier).state = const PinPaneEmpty();
    ref.invalidate(pinsProvider);
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text('Odpięto „${pin.pinName}”')));
  }
}
