import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pa_core/core/models/pin.dart';
import 'package:pa_core/features/pins/domain/pin_lines.dart';
import 'package:pa_core/features/pins/domain/pins_repository.dart';

import 'package:desk_agent/core/shortcuts/shortcut_scope.dart';
import 'package:desk_agent/features/common/section_view.dart';
import 'package:desk_agent/features/common/signals.dart';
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
    void edit() => ref.read(pinPaneProvider.notifier).state = PinPaneForm(pin);
    final color = kindColor(context, 'errand');
    final boxes = [
      for (final l in pinLines(pin.text))
        if (l.tickable) l,
    ];
    return ShortcutScope(
      onEdit: edit,
      // As high as the pin; a long one scrolls under its name and buttons.
      child: Align(
        alignment: Alignment.topCenter,
        child: SignalCard(
          color: color,
          margin: EdgeInsets.zero,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SelectableText(pin.pinName, style: theme.textTheme.titleLarge),
              const SizedBox(height: 4),
              Wrap(
                spacing: 12,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    [
                      if (pin.aliases.isNotEmpty)
                        'Też: ${pin.aliases.join(', ')}',
                      'przypięte ${pinDate(pin.createdAt)}',
                    ].join(' · '),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  if (boxes.isNotEmpty)
                    StepsMark((
                      done: boxes.where((l) => l.done).length,
                      total: boxes.length,
                    ), color: color),
                ],
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  FilledButton.icon(
                    key: const Key('pin-edit'),
                    icon: const Icon(Icons.edit_outlined, size: 18),
                    label: const Text('Edytuj'),
                    onPressed: edit,
                  ),
                  OutlinedButton.icon(
                    key: const Key('pin-copy'),
                    icon: const Icon(Icons.copy, size: 18),
                    label: const Text('Kopiuj tekst'),
                    onPressed: () {
                      Clipboard.setData(ClipboardData(text: pin.text));
                      ScaffoldMessenger.of(context)
                        ..hideCurrentSnackBar()
                        ..showSnackBar(
                          const SnackBar(content: Text('Skopiowano tekst')),
                        );
                    },
                  ),
                  TextButton.icon(
                    key: const Key('pin-unpin'),
                    icon: const Icon(Icons.push_pin_outlined, size: 18),
                    label: const Text('Odepnij'),
                    onPressed: () =>
                        unpinPin(context, ref, pin.recordId, pin.pinName),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Flexible(
                child: SingleChildScrollView(child: PinText(pin: pin)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Asks, then unpins the pin [recordId] named [name] (the pane's bin, and
/// ⌘⌫ on its row, A24 D4). PA has no re-pin, so it asks first instead of
/// offering Cofnij.
Future<void> unpinPin(
  BuildContext context,
  WidgetRef ref,
  String recordId,
  String name,
) async {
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

/// A pin's day, as the list and the pin show it.
String pinDate(DateTime t) {
  final l = t.toLocal();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${l.year}-${two(l.month)}-${two(l.day)}';
}
