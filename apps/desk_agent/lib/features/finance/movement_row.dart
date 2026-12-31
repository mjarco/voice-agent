import 'package:flutter/material.dart';
import 'package:pa_core/features/money/domain/money.dart';

import 'package:desk_agent/features/common/signals.dart';
import 'package:desk_agent/features/finance/finance_cards.dart';
import 'package:desk_agent/features/finance/finance_words.dart';
import 'package:desk_agent/features/finance/money_words.dart';

/// The names of the ledger's accounts and categories, for a row.
class MoneyNames {
  const MoneyNames({required this.accounts, required this.categories});

  final List<MoneyAccount> accounts;
  final List<MoneyCategory> categories;

  String account(int? id) {
    for (final a in accounts) {
      if (a.id == id) return a.name;
    }
    return id == null ? '—' : '#$id';
  }

  /// Null for none.
  String? category(int? id) {
    for (final c in categories) {
      if (c.id == id) return c.name;
    }
    return id == null ? null : '#$id';
  }
}

/// +1 for money in, −1 for money out, 0 for an own transfer.
double movementSign(MoneyMovement m) => switch (m.kind) {
  'income' => 1,
  'expense' => -1,
  _ => 0,
};

IconData movementIcon(MoneyMovement m) => switch (m.kind) {
  'expense' => Icons.north_east,
  'income' => Icons.south_west,
  'transfer' => Icons.swap_horiz,
  _ => Icons.help_outline,
};

/// Who or what a movement was with, in a word.
String movementTitle(MoneyMovement m, MoneyNames names) {
  if (m.kind == 'transfer') {
    return '${names.account(m.accountId)} → ${names.account(m.toAccountId)}';
  }
  for (final s in [m.counterparty, m.note, m.method]) {
    if (s.isNotEmpty) return s;
  }
  return kindLabel(m.kind);
}

/// A movement in a list: its direction by the colour of the edge, what is
/// left to settle in yellow, the amount at the end.
class MovementRow extends StatelessWidget {
  const MovementRow({
    super.key,
    required this.movement,
    required this.names,
    this.withDay = false,
    this.actions = const [],
    this.onTap,
  });

  final MoneyMovement movement;
  final MoneyNames names;

  /// The day before the hour, where no heading says it.
  final bool withDay;
  final List<Widget> actions;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final m = movement;
    final open = m.clarify.isNotEmpty;
    final out = m.state == 'duplicate';
    final sign = out ? 0.0 : movementSign(m);
    final title = movementTitle(m, names);
    final category = names.category(m.categoryId);
    final chip = open
        ? 'do ustalenia'
        : m.kind == 'transfer' || m.joinedTo != null
        ? 'Przelew własny'
        : category;
    final local = m.at.toLocal();
    String two(int v) => v.toString().padLeft(2, '0');
    final chipped = chip == null
        ? null
        : SignalChip(chip, tone: open ? SignalTone.waiting : SignalTone.none);
    return SignalRow(
      title: title,
      color: open ? kindColor(context, 'idea') : directionColor(context, sign),
      icon: movementIcon(m),
      subtitle: Text(
        [
          if (withDay) shortDay(local),
          '${two(local.hour)}:${two(local.minute)}',
          if (m.kind != 'transfer') names.account(m.accountId),
          stateLabel(m.state).toLowerCase(),
          if (open && category != null) category,
          for (final s in [m.counterparty, m.note])
            if (s.isNotEmpty && s != title) s,
        ].join(' · '),
      ),
      trailing: open
          ? Tooltip(
              message:
                  'Do ustalenia: ${m.clarify.map(clarifyLabel).join(', ')}',
              child: chipped,
            )
          : chipped,
      when: movementAmount(m),
      whenColor: directionInk(context, sign),
      actions: actions,
      onTap: onTap,
    );
  }
}
