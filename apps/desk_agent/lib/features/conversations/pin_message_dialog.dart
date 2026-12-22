import 'package:flutter/material.dart';

/// Asks the name of a pin made from an agent's message, seeded with PA's
/// proposal (A14 D3). The pin's text is the message itself, copied by PA; only
/// the name is the owner's. Pops with the name, or null.
class PinMessageDialog extends StatefulWidget {
  const PinMessageDialog({super.key, required this.proposal});

  /// PA's proposed name; empty when PA had none.
  final String proposal;

  @override
  State<PinMessageDialog> createState() => _PinMessageDialogState();
}

class _PinMessageDialogState extends State<PinMessageDialog> {
  late final TextEditingController _name = TextEditingController(
    text: widget.proposal,
  );

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _submit() {
    final name = _name.text.trim();
    if (name.isEmpty) return;
    Navigator.of(context).pop(name);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      key: const Key('pin-message-dialog'),
      title: const Text('Przypnij wiadomość'),
      content: SizedBox(
        width: 420,
        child: TextField(
          key: const Key('pin-message-name'),
          controller: _name,
          autofocus: true,
          decoration: InputDecoration(
            labelText: 'Tytuł pinezki',
            helperText: widget.proposal.isEmpty
                ? 'PA nie zaproponował tytułu'
                : null,
          ),
          onChanged: (_) => setState(() {}),
          onSubmitted: (_) => _submit(),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Anuluj'),
        ),
        FilledButton(
          key: const Key('pin-message-confirm'),
          onPressed: _name.text.trim().isEmpty ? null : _submit,
          child: const Text('Przypnij'),
        ),
      ],
    );
  }
}
