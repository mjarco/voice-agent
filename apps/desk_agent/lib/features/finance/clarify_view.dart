import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pa_core/features/money/domain/money.dart';

import 'package:desk_agent/core/navigation.dart';
import 'package:desk_agent/core/shortcuts/shortcut_scope.dart';
import 'package:desk_agent/features/common/section_view.dart';
import 'package:desk_agent/features/common/signals.dart';
import 'package:desk_agent/features/finance/finance_cards.dart';
import 'package:desk_agent/features/finance/finance_providers.dart';
import 'package:desk_agent/features/finance/finance_words.dart';
import 'package:desk_agent/features/finance/money_words.dart';
import 'package:desk_agent/features/finance/money_write.dart';
import 'package:desk_agent/features/finance/movement_form.dart';
import 'package:desk_agent/features/finance/movement_panel.dart';
import 'package:desk_agent/features/finance/movement_row.dart';
import 'package:desk_agent/features/finance/own_transfer.dart';

/// "Do doprecyzowania": the movements read from the bank's notifications
/// that leave something open, newest first. One question at a time beside the
/// list, with what the notification said and the controls that settle it; on
/// a narrow page a card for each. Zapisz confirms it, so it leaves the list
/// and the next one comes.
class ClarifyView extends ConsumerStatefulWidget {
  const ClarifyView({super.key});

  @override
  ConsumerState<ClarifyView> createState() => _ClarifyViewState();
}

class _ClarifyViewState extends ConsumerState<ClarifyView> with MovementBeside {
  @override
  List<MoneyMovement> listed = const [];

  @override
  String rowId(MoneyMovement m) => 'clarify-${m.id}';

  /// The place in the list of the one shown: the next one comes from there.
  int _at = 0;

  /// Settled here and still listed until the list is read again.
  final _settled = <int>{};

  /// The narrow page's other cards with something typed. The cards stay
  /// while there are any: two columns have room for one form.
  final _cards = <int>{};
  final _cardsMark = Object();

  void _cardDirty(int id, bool now) {
    if (!mounted || !(now ? _cards.add(id) : _cards.remove(id))) return;
    setState(() {});
    Future.microtask(
      () => markUnsaved(unsaved, _cardsMark, _cards.isEmpty ? null : 'ruch'),
    );
  }

  @override
  void dispose() {
    if (_cards.isNotEmpty) {
      Future.microtask(() => markUnsaved(unsaved, _cardsMark, null));
    }
    super.dispose();
  }

  void _done(MoneyMovement m) {
    _settled.addAll([m.id, ?m.pair]);
    replace(null);
  }

  /// The question shown: the one chosen, else the next in its place.
  void _pick(List<MoneyMovement> ms, {required bool reading}) {
    _settled.removeWhere((id) => !ms.any((m) => m.id == id));
    refreshShown();
    final at = ms.indexWhere((m) => m.id == shown?.id);
    if (at >= 0) _at = at;
    if (shown != null || ms.isEmpty) return;
    bool waits(MoneyMovement m) => !_settled.contains(m.id);
    shown =
        ms.skip(_at).where(waits).firstOrNull ??
        ms.where(waits).lastOrNull ??
        // Saved with something still open.
        (reading ? null : ms[_at.clamp(0, ms.length - 1)]);
    final next = shown;
    if (next == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && wide && shown?.id == next.id) point(next);
    });
  }

  @override
  Widget build(BuildContext context) {
    final movements = ref.watch(clarifyMovementsProvider);
    final accounts = ref.watch(moneyAccountsProvider);
    final categories = ref.watch(moneyCategoriesProvider);
    final error = movements.error ?? accounts.error ?? categories.error;
    // A failed reading does not take away what is typed.
    if (error != null && !dirty && _cards.isEmpty) {
      return SectionError(
        message: '$error',
        onRetry: () => moneyChangedBy(ref.invalidate),
      );
    }
    final (ms, accs, cs) = (
      movements.valueOrNull,
      accounts.valueOrNull,
      categories.valueOrNull,
    );
    if (ms == null || accs == null || cs == null) {
      return const Center(child: CircularProgressIndicator());
    }
    listed = ms;
    // A card settled elsewhere went with what was typed in it.
    final gone = _cards.where((id) => !ms.any((m) => m.id == id)).toList();
    if (gone.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        for (final id in gone) {
          _cardDirty(id, false);
        }
      });
    }
    if (ms.isEmpty && !dirty) {
      shown = null;
      return Center(
        child: Text(
          'Nic do doprecyzowania: każdy ruch ma rodzaj, konto i kategorię.',
          style: Theme.of(context).textTheme.bodyLarge,
        ),
      );
    }
    final names = MoneyNames(accounts: accs, categories: cs);
    return LayoutBuilder(
      builder: (context, box) {
        wide = box.maxWidth >= SignalColumns.twoFrom && _cards.isEmpty;
        if (wide) {
          _pick(ms, reading: movements.isLoading);
          return _two(ms, names);
        }
        refreshShown();
        return _one(ms, names);
      },
    );
  }

  String _about(int n) =>
      '${movementsCount(n)} do doprecyzowania. Zapisz potwierdza '
      'ruch; Duplikat odkłada go poza budżet.';

  Widget _two(List<MoneyMovement> ms, MoneyNames names) {
    final theme = Theme.of(context);
    final m = shown;
    final at = m == null ? -1 : ms.indexWhere((o) => o.id == m.id);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          flex: 10,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(24, 8, 16, 24),
            children: [
              for (final (i, o) in ms.indexed)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: KeyRow(
                    index: i,
                    id: rowId(o),
                    onOpen: () => edit(o),
                    onEdit: () => edit(o),
                    child: _QuestionRow(
                      key: Key('clarify-row-${o.id}'),
                      movement: o,
                      other: ms.where((x) => x.id == o.pair).firstOrNull,
                      names: names,
                      onTap: () => choose(o),
                    ),
                  ),
                ),
              const SizedBox(height: 6),
              Text(_about(ms.length), style: theme.textTheme.bodySmall),
            ],
          ),
        ),
        Expanded(
          flex: 13,
          child: m == null
              ? const SizedBox.shrink()
              : beside(
                  SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(0, 8, 24, 24),
                    child: SignalCard(
                      key: const Key('clarify-question'),
                      color: _questionColor(context, m),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            at < 0
                                ? 'już nie na liście'
                                : '${at + 1} z ${ms.length}',
                            style: theme.textTheme.bodySmall,
                          ),
                          Text(
                            clarifyQuestion(m),
                            style: theme.textTheme.titleLarge,
                          ),
                          const SizedBox(height: 8),
                          _Details(
                            movement: m,
                            other: ms.where((o) => o.id == m.pair).firstOrNull,
                            names: names,
                            host: context,
                            formKey: form,
                            onDirty: setDirty,
                            onDone: () => _done(m),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
        ),
      ],
    );
  }

  /// A card for each, built whole: a lazy list would drop what is typed in a
  /// card scrolled away.
  Widget _one(List<MoneyMovement> ms, MoneyNames names) {
    final kept = shown;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            _about(ms.length),
            style: Theme.of(context).textTheme.bodyMedium,
          ),
          const SizedBox(height: 12),
          for (final m in [
            if (kept != null && !ms.any((m) => m.id == kept.id)) kept,
            ...ms,
          ])
            Card(
              key: ValueKey('clarify-${m.id}'),
              margin: const EdgeInsets.only(bottom: 12),
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: _Details(
                  movement: m,
                  other: ms.where((o) => o.id == m.pair).firstOrNull,
                  names: names,
                  host: context,
                  formKey: m.id == kept?.id
                      ? form
                      : ValueKey('clarify-form-${m.id}'),
                  onDirty: m.id == kept?.id
                      ? setDirty
                      : (now) => _cardDirty(m.id, now),
                  onDone: () {
                    if (m.id == kept?.id) {
                      _done(m);
                    } else {
                      _cardDirty(m.id, false);
                    }
                  },
                ),
              ),
            ),
        ],
      ),
    );
  }
}

Color _questionColor(BuildContext context, MoneyMovement m) =>
    kindColor(context, m.pair != null ? 'errand' : 'idea');

/// A movement to settle in the list: how much, where, and what it asks.
class _QuestionRow extends StatelessWidget {
  const _QuestionRow({
    super.key,
    required this.movement,
    required this.other,
    required this.names,
    required this.onTap,
  });

  final MoneyMovement movement;
  final MoneyMovement? other;
  final MoneyNames names;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final m = movement;
    final o = other;
    final (from, to) = m.kind == 'income' ? (o, m) : (m, o);
    final where = m.counterparty.isNotEmpty
        ? m.counterparty
        : m.accountId == null
        ? m.method
        : names.account(m.accountId);
    return SignalRow(
      title: [movementAmount(m), if (where.isNotEmpty) where].join(' · '),
      color: _questionColor(context, m),
      icon: m.pair != null
          ? Icons.swap_horiz
          : m.clarify.any((c) => c.startsWith('unknown_card:'))
          ? Icons.credit_card
          : Icons.help_outline,
      subtitle: Text(
        o == null
            ? clarifyQuestion(m)
            : '${clarifyQuestion(m)} ${names.account(from!.accountId)} → '
                  '${names.account(to!.accountId)}',
      ),
      when: shortDay(m.at.toLocal()),
      onTap: onTap,
    );
  }
}

/// What a movement's notification said, what is open, the pair offer and the
/// form that settles it.
class _Details extends ConsumerWidget {
  const _Details({
    required this.movement,
    required this.other,
    required this.names,
    required this.host,
    required this.formKey,
    required this.onDirty,
    required this.onDone,
  });

  final MoneyMovement movement;

  /// The other half of an own transfer, when it is in the list too.
  final MoneyMovement? other;
  final MoneyNames names;

  /// The view's context: it outlives the question, and says what a write did.
  final BuildContext host;
  final Key formKey;
  final ValueChanged<bool> onDirty;

  /// After a write that went through.
  final VoidCallback onDone;

  Future<bool> _done(Future<bool> write) async {
    final ok = await write;
    if (ok) onDone();
    return ok;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final m = movement;
    final repo = ref.read(moneyRepositoryProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Text(
              movementAmount(m),
              style: theme.textTheme.titleLarge?.copyWith(
                color: directionInk(context, movementSign(m)),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                [
                  dayTime(m.at),
                  kindLabel(m.kind),
                  if (m.method.isNotEmpty) m.method,
                ].join(' · '),
                style: theme.textTheme.bodyMedium,
              ),
            ),
          ],
        ),
        if (m.raw.isNotEmpty)
          Container(
            margin: const EdgeInsets.only(top: 8),
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: theme.colorScheme.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(6),
            ),
            child: SelectableText(m.raw, style: theme.textTheme.bodySmall),
          ),
        if (m.pair != null)
          OwnTransferOffer(
            movement: m,
            other: other,
            accounts: names.accounts,
            onDone: onDone,
          ),
        const SizedBox(height: 8),
        Text.rich(
          TextSpan(
            style: theme.textTheme.bodyMedium,
            children: [
              const TextSpan(text: 'Do ustalenia: '),
              TextSpan(
                text: m.clarify.map(clarifyLabel).join(', '),
                style: TextStyle(
                  color: toneColors(context, SignalTone.waiting)!.ink,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        MovementForm(
          key: formKey,
          movement: m,
          accounts: names.accounts,
          categories: names.categories,
          onDirty: onDirty,
          onSave: (edit) => _done(
            runMoneyWrite(host, () async {
              await repo.correct(m, edit);
              return 'Zapisane: ${movementAmount(m)}, ${dayTime(m.at)}';
            }),
          ),
          onDuplicate: () => _done(
            runMoneyWrite(host, () async {
              await repo.correct(m, const MovementEdit(duplicate: true));
              return 'Odłożone jako duplikat: ${movementAmount(m)}';
            }),
          ),
          onDelete: () async {
            if (!await confirmRemove(context, 'ruch ${movementAmount(m)}')) {
              return false;
            }
            if (!host.mounted) return false;
            return _done(
              runMoneyWrite(host, () async {
                await repo.remove(m.id);
                return 'Usunięty: ${movementAmount(m)}';
              }),
            );
          },
        ),
      ],
    );
  }
}
