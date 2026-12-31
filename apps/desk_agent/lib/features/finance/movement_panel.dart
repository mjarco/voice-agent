import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pa_core/features/money/domain/money.dart';

import 'package:desk_agent/core/navigation.dart';
import 'package:desk_agent/core/shortcuts/shortcut_scope.dart';
import 'package:desk_agent/features/common/signals.dart';
import 'package:desk_agent/features/finance/finance_providers.dart';
import 'package:desk_agent/features/finance/money_words.dart';
import 'package:desk_agent/features/finance/money_write.dart';
import 'package:desk_agent/features/finance/movement_form.dart';
import 'package:desk_agent/features/finance/own_transfer.dart';

/// A movement opened in Ruchy, or a new one: what its notification said, what
/// is open, the pair offer and the form. In a dialog, or beside the list.
class MovementPanel extends ConsumerWidget {
  const MovementPanel({
    super.key,
    this.movement,
    this.other,
    required this.accounts,
    required this.categories,
    required this.host,
    required this.onDone,
    this.compact = false,
    this.formKey,
    this.onDirty,
  });

  final MoneyMovement? movement;
  final MoneyMovement? other;
  final List<MoneyAccount> accounts;
  final List<MoneyCategory> categories;

  /// The page's context: it outlives a dialog, and says what a write did.
  final BuildContext host;

  /// After a write that went through.
  final VoidCallback onDone;

  /// One field under another, for a narrow panel.
  final bool compact;
  final Key? formKey;
  final ValueChanged<bool>? onDirty;

  Future<bool> _done(Future<bool> write) async {
    final ok = await write;
    if (ok) onDone();
    return ok;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final small = Theme.of(context).textTheme.bodySmall;
    final repo = ref.read(moneyRepositoryProvider);
    final m = movement;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (m != null) ...[
          Text(
            [
              dayTime(m.at),
              stateLabel(m.state),
              if (m.method.isNotEmpty) m.method,
              m.source == 'manual' ? 'wpisany ręcznie' : 'z powiadomienia',
            ].join(' · '),
            style: small,
          ),
          if (m.raw.isNotEmpty) ...[
            const SizedBox(height: 6),
            SelectableText(m.raw, style: small),
          ],
          if (m.clarify.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              'Do ustalenia: ${m.clarify.map(clarifyLabel).join(', ')}',
              style: small?.copyWith(
                color: toneColors(context, SignalTone.waiting)!.ink,
              ),
            ),
          ],
          const SizedBox(height: 12),
        ],
        if (m?.pair != null) ...[
          OwnTransferOffer(
            key: ValueKey('offer-${m!.id}'),
            movement: m,
            other: other,
            accounts: accounts,
            onDone: onDone,
          ),
          const SizedBox(height: 12),
        ],
        // A joined half is settled with its transfer.
        if (m?.joinedTo case final joined?)
          Row(
            children: [
              const Expanded(child: Text('Połowa przelewu własnego.')),
              OutlinedButton(
                key: Key('movement-split-${m!.id}'),
                onPressed: () => _done(
                  runMoneyWrite(host, () async {
                    await repo.split(joined);
                    return 'Rozłączone: ${movementAmount(m)}';
                  }),
                ),
                child: const Text('Rozłącz'),
              ),
            ],
          )
        else
          MovementForm(
            key: formKey,
            movement: m,
            accounts: accounts,
            categories: categories,
            withAmount: true,
            compact: compact,
            onDirty: onDirty,
            onSave: (edit) => _done(
              runMoneyWrite(host, () async {
                if (m == null) {
                  final made = await repo.add(edit);
                  return 'Dodany: ${movementAmount(made)}';
                }
                await repo.correct(m, edit);
                return 'Zapisane: ${movementAmount(m)}';
              }),
            ),
            onDuplicate: m == null || m.state == 'duplicate'
                ? null
                : () => _done(
                    runMoneyWrite(host, () async {
                      await repo.correct(
                        m,
                        const MovementEdit(duplicate: true),
                      );
                      return 'Odłożone jako duplikat: ${movementAmount(m)}';
                    }),
                  ),
            onDelete: m == null
                ? null
                : () async {
                    if (!await confirmRemove(
                      context,
                      'ruch ${movementAmount(m)}',
                    )) {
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

/// A list of movements with the chosen one beside it: the cursor chooses, and
/// what is typed in the form is asked about before another takes its place.
mixin MovementBeside<T extends ConsumerStatefulWidget> on ConsumerState<T> {
  /// The one beside the list; stays, though it left the list, while its form
  /// holds unsaved text.
  MoneyMovement? shown;
  GlobalKey<MovementFormState> form = GlobalKey();
  bool dirty = false;

  /// The page has two columns, so the cursor chooses.
  bool wide = false;

  /// The narrow page shows the form it took over from the two columns.
  bool keptNarrow = false;

  bool _settling = false;
  KeyListController? _list;

  /// Where the page says it holds unsaved text.
  late final StateController<Map<Object, String>> unsaved;

  /// The movements listed now.
  List<MoneyMovement> get listed;

  /// A row's id for the list keys.
  String rowId(MoneyMovement m) => 'movement-${m.id}';

  @override
  void initState() {
    super.initState();
    unsaved = ref.read(unsavedEditsProvider.notifier);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Heard, not depended on: the list is not built again at each step.
    final list = context
        .getInheritedWidgetOfExactType<KeyListScope>()
        ?.notifier;
    if (identical(list, _list)) return;
    _list?.removeListener(_cursorMoved);
    _list = list?..addListener(_cursorMoved);
  }

  @override
  void dispose() {
    _list?.removeListener(_cursorMoved);
    if (dirty) Future.microtask(() => markUnsaved(unsaved, this, null));
    super.dispose();
  }

  void _cursorMoved() {
    final id = _list?.cursorId;
    if (!mounted || !wide || id == null) return;
    final to = listed.where((m) => rowId(m) == id).firstOrNull;
    if (to == null || to.id == shown?.id) return;
    show(to);
  }

  /// The movement as the list has it now; gone from it, it goes from here
  /// too, unless something is typed. Called while building.
  void refreshShown() {
    final id = shown?.id;
    if (id == null) return;
    final now = listed.where((m) => m.id == id).firstOrNull;
    if (now != null || !dirty) shown = now;
    // The next one has a form of its own.
    if (shown == null) form = GlobalKey();
  }

  /// Puts the cursor on the row of [m], and the form with it.
  void choose(MoneyMovement m) {
    // Enter and Space are the row's now, not those of a button left focused.
    WindowKeys.take(context);
    point(m);
  }

  /// The cursor on the row of [m], the focus where it was.
  void point(MoneyMovement m) {
    if (_list?.cursorId != rowId(m) || shown?.id != m.id) {
      _list?.select(rowId(m));
    }
  }

  /// To the first field of [m]'s form.
  void edit(MoneyMovement m) {
    if (shown?.id == m.id) {
      point(m);
      form.currentState?.edit();
      return;
    }
    choose(m);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && shown?.id == m.id) form.currentState?.edit();
    });
  }

  /// [m] beside the list (null: none), once what is typed is saved or
  /// dropped; else the cursor goes back.
  Future<void> show(MoneyMovement? m) async {
    if (_settling) return;
    if (dirty) {
      _settling = true;
      final settled =
          await (form.currentState?.settled() ?? Future.value(true));
      _settling = false;
      if (!mounted) return;
      if (!settled) {
        if (shown case final back?) _list?.select(rowId(back));
        return;
      }
    }
    replace(m);
    if (m == null) _list?.clearCursor();
  }

  /// [m] beside the list, whatever was typed.
  void replace(MoneyMovement? m) {
    if (!mounted) return;
    setState(() {
      shown = m;
      form = GlobalKey();
      keptNarrow = false;
    });
    setDirty(false);
  }

  /// A write on [m] went through: it goes from beside the list. When it took
  /// a while another may stand there by now, with something typed.
  void finished(MoneyMovement m) {
    if (shown?.id == m.id) replace(null);
  }

  void setDirty(bool now) {
    if (!mounted || now == dirty) return;
    setState(() => dirty = now);
    final name = shown == null ? 'ruch' : 'ruch ${movementAmount(shown!)}';
    Future.microtask(() => markUnsaved(unsaved, this, now ? name : null));
  }

  /// The part beside the list: ⌘S saves what is typed, and Tab goes through
  /// it, not to the list's row.
  Widget beside(Widget child) => ShortcutScope(
    onSave: dirty ? () => form.currentState?.save() : null,
    child: KeyListScope.none(child: child),
  );
}
