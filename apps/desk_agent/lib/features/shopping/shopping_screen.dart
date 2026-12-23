import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pa_core/core/models/shopping_proposal.dart';
import 'package:pa_core/core/subject/utterance_subject.dart';
import 'package:pa_core/features/shopping/domain/shopping_models.dart';
import 'package:pa_core/features/shopping/domain/shopping_repository.dart';
import 'package:pa_core/features/shopping/domain/shopping_state.dart';

import 'package:desk_agent/core/chat_panel.dart';
import 'package:desk_agent/core/shortcuts/shortcut_scope.dart';
import 'package:desk_agent/config/desk_config_provider.dart';
import 'package:desk_agent/features/common/section_view.dart';
import 'package:desk_agent/features/common/shopping_proposal_card.dart';
import 'package:desk_agent/features/shopping/shopping_controller.dart';
import 'package:desk_agent/features/shopping/shopping_providers.dart';

/// Zakupy — the owner's shopping list in personal-agent, written from the
/// desk (A12 D1): an add field with store types on top; "Do kupienia" and
/// "Kupione" (the last 7 days) with a store filter; a round check marks an
/// item bought (in the filtered kind of shop), "Z powrotem" puts a bought one
/// back; a click on an item corrects its text and types or removes it. The
/// waiting proposals from conversations stand above the list.
class ShoppingScreen extends ConsumerWidget {
  const ShoppingScreen({super.key, this.onOpenSettings});

  final VoidCallback? onOpenSettings;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final configured = ref.watch(deskConfigProvider).isConfigured;
    if (!configured) {
      return NotConnected(onOpenSettings: onOpenSettings);
    }
    return const _ShoppingSection();
  }
}

class _ShoppingSection extends ConsumerStatefulWidget {
  const _ShoppingSection();

  @override
  ConsumerState<_ShoppingSection> createState() => _ShoppingSectionState();
}

class _ShoppingSectionState extends ConsumerState<_ShoppingSection> {
  final _text = TextEditingController();
  final _focus = FocusNode();
  final Set<String> _newTypes = {};
  final Set<String> _busyIds = {};
  bool _saving = false;

  /// The chat box keeps its talk when the layout changes (A28 D8).
  final _chatKey = GlobalKey(debugLabel: 'shopping chat');

  @override
  void initState() {
    super.initState();
    _text.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  ShoppingController get _controller =>
      ref.read(shoppingControllerProvider.notifier);

  void _say(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  // A failed save keeps the text in the field.
  Future<void> _save() async {
    final text = _text.text.trim();
    if (text.isEmpty || _saving) return;
    setState(() => _saving = true);
    final controller = _controller;
    final outcome = await controller.add(text, storeTypes: _newTypes.toList());
    if (!mounted) return;
    setState(() => _saving = false);
    if (outcome == ShoppingAddOutcome.failed) {
      _say('Nie zapisano. ${controller.lastActionError ?? ''}'.trim());
      return;
    }
    _text.clear();
    setState(_newTypes.clear);
    _focus.requestFocus();
    switch (outcome) {
      case ShoppingAddOutcome.alreadyOnList:
        _say('„$text” już jest na liście.');
      case ShoppingAddOutcome.addedNotShown:
        _say('Dodane; nie widać go w tym widoku.');
      case ShoppingAddOutcome.added || ShoppingAddOutcome.failed:
        break;
    }
  }

  Future<void> _act(String id, Future<bool> Function() action) async {
    setState(() => _busyIds.add(id));
    final ok = await action();
    if (!mounted) return;
    setState(() => _busyIds.remove(id));
    if (!ok) _say(_controller.lastActionError ?? 'Nie udało się.');
  }

  /// The message of a key's write, with Cofnij. The message lives on the
  /// window's messenger and may outlive this page (the owner switches
  /// sections), so Cofnij runs on what is taken here: PA's repository and the
  /// messenger, never this page's state; it reads the list again only while
  /// the page is still shown (A24 D7).
  void _sayUndo(
    String message,
    Future<void> Function(ShoppingRepository repo) undo,
  ) {
    final messenger = ScaffoldMessenger.of(context);
    final repo = ref.read(shoppingRepositoryProvider);
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(message),
        action: SnackBarAction(
          label: 'Cofnij',
          onPressed: () async {
            try {
              await undo(repo);
            } on Object catch (e) {
              messenger.showSnackBar(
                  SnackBar(content: Text('Nie cofnięto: $e')));
            }
            if (mounted) await _controller.load();
          },
        ),
      ));
  }

  /// Space on the row under the cursor: bought (or back on the list, in
  /// Kupione), with Cofnij that turns it back (A24 D4).
  Future<void> _toggleByKey(ShoppingItem item, {required bool toBuy}) async {
    final controller = _controller;
    setState(() => _busyIds.add(item.id));
    final ok = toBuy
        ? await controller.markBought(item.id)
        : await controller.restore(item.id);
    if (!mounted) return;
    setState(() => _busyIds.remove(item.id));
    if (!ok) {
      _say(controller.lastActionError ?? 'Nie udało się.');
      return;
    }
    _sayUndo(
      toBuy ? 'Kupione: ${item.text}' : 'Z powrotem na liście: ${item.text}',
      (repo) async {
        if (toBuy) {
          await repo.restore(item.id);
        } else {
          await repo.markBought(item.id);
        }
      },
    );
  }

  /// ⌘⌫ on the row under the cursor (A24 D4, D8). In Do kupienia: removed
  /// at once, with Cofnij that adds the same text again (a new item: PA has
  /// no "un-remove"); the kinds of shop go with it only when the owner gave
  /// them, else PA tags it again as it tags any new item. In Kupione it asks
  /// first and offers no Cofnij: adding again would put a bought item back
  /// on the list to buy.
  Future<void> _removeByKey(ShoppingItem item, {required bool toBuy}) async {
    final controller = _controller;
    if (!toBuy && !await _confirmRemove(item)) return;
    if (!mounted) return;
    setState(() => _busyIds.add(item.id));
    final ok = await controller.remove(item.id);
    if (!mounted) return;
    setState(() => _busyIds.remove(item.id));
    if (!ok) {
      _say(controller.lastActionError ?? 'Nie udało się.');
      return;
    }
    if (!toBuy) {
      _say('Usunięte: ${item.text}');
      return;
    }
    final ownTypes = item.typesSource == 'owner';
    _sayUndo(
      'Usunięte: ${item.text}',
      (repo) => repo.addItem(
        item.text,
        storeTypes: ownTypes ? item.storeTypes : const [],
      ),
    );
  }

  Future<void> _openItem(ShoppingItem item, ShoppingCatalogue catalogue) async {
    final controller = _controller;
    final result = await showDialog<_ItemEdit>(
      context: context,
      builder: (_) => _ItemDialog(item: item, catalogue: catalogue),
    );
    if (result == null || !mounted) return;
    if (result.remove) {
      if (await _confirmRemove(item) && mounted) {
        await _act(item.id, () => controller.remove(item.id));
      }
    } else if (result.text != null || result.types != null) {
      await _act(
        item.id,
        () => controller.edit(
          item.id,
          text: result.text,
          storeTypes: result.types,
        ),
      );
    }
  }

  Future<bool> _confirmRemove(ShoppingItem item) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Usunąć z listy?'),
        content: Text(item.text),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Anuluj'),
          ),
          FilledButton(
            key: const Key('shopping-remove-confirm'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Usuń'),
          ),
        ],
      ),
    );
    return confirmed ?? false;
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(shoppingControllerProvider);
    final loaded = state is ShoppingLoaded ? state : null;
    // ⌘N and ⌘L both put the cursor in the add field: a new item is typed
    // there. ⌘R reads again (A24 D3).
    return ShortcutScope(
      newLabel: 'Do pola dodawania',
      onNew: _focus.requestFocus,
      onFocusField: _focus.requestFocus,
      onRefresh: () => _controller.retry(),
      child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader(
          title: 'Zakupy',
          onRefresh: () => _controller.retry(),
          busy: state is ShoppingLoading || (loaded?.reading ?? false),
        ),
        const Divider(height: 1),
        Expanded(
          child: LayoutBuilder(
            builder: (context, box) {
              final list = Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _addField(loaded?.catalogue),
                  Expanded(
                    child: switch (state) {
                      ShoppingLoading() => const Center(
                        child: CircularProgressIndicator(),
                      ),
                      ShoppingError(message: final m) => SectionError(
                        message: m,
                        onRetry: () => _controller.retry(),
                      ),
                      ShoppingLoaded() => _loaded(state),
                    },
                  ),
                ],
              );
              final chat = _chat();
              if (chat == null) return list;
              if (box.maxWidth >= 900) {
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(child: list),
                    SizedBox(
                      width: 380,
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(0, 16, 24, 16),
                        child: chat,
                      ),
                    ),
                  ],
                );
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(child: list),
                  SizedBox(
                    height: 300,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
                      child: chat,
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ],
      ),
    );
  }

  /// A chat box beside the list (A28 D8; the owner's "ciągle nie mam pomocy
  /// w dodawaniu elementów do listy zakupów, tutaj także mogło by być
  /// okienko z chatem"): a general talk, whose agent has the shopping tools:
  /// it adds what is plain, and proposes what is not (a card to accept, in
  /// the box and above the list). The list is read again after each answer. ⌘L stays the add
  /// field's. Null where the app gave no box (tests).
  Widget? _chat() => ChatPanelHost.panel(
    context,
    ChatPanelSpec(
      subject: UtteranceSubject.day,
      title: 'Pomoc w zakupach',
      hint: 'Napisz, czego potrzebujesz, np. „składniki na pierogi dla '
          'czterech osób” albo „co kupić na śniadania na tydzień”. Agent '
          'dopisze to do listy albo zapyta, czy dopisać.',
      onAnswered: () {
        if (mounted) _controller.load();
      },
      takesFocusKey: false,
    ),
    key: _chatKey,
  );

  Widget _addField(ShoppingCatalogue? catalogue) {
    final typing = _text.text.trim().isNotEmpty;
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 16, 24, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: TextField(
                  key: const Key('shopping-text'),
                  controller: _text,
                  focusNode: _focus,
                  maxLength: 200,
                  textInputAction: TextInputAction.done,
                  onSubmitted: (_) => _save(),
                  decoration: const InputDecoration(
                    hintText: 'Dodaj do listy…  (⌘L)',
                    counterText: '',
                    isDense: true,
                    border: OutlineInputBorder(),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              FilledButton(
                key: const Key('shopping-save'),
                onPressed: _saving || !typing ? null : _save,
                child: const Text('Dodaj'),
              ),
            ],
          ),
          // Store types for the new item, offered once something is typed;
          // without any, personal-agent tags it in the background.
          if (typing && catalogue != null && catalogue.storeTypes.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final type in catalogue.storeTypes)
                    FilterChip(
                      key: Key('shopping-new-type-${type.id}'),
                      label: Text(type.label),
                      selected: _newTypes.contains(type.id),
                      onSelected: (on) => setState(() {
                        on ? _newTypes.add(type.id) : _newTypes.remove(type.id);
                      }),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _loaded(ShoppingLoaded state) {
    final toBuy = state.view == ShoppingView.toBuy;
    // Counts are of items to buy, so Kupione offers every type. The active
    // filter stays after its last item goes.
    final filters = state.catalogue.storeTypes.where(
      (t) => !toBuy || t.count > 0 || t.id == state.filter,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 12, 24, 4),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SegmentedButton<ShoppingView>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(
                    value: ShoppingView.toBuy,
                    label: Text(
                      'Do kupienia',
                      key: Key('shopping-view-to-buy'),
                    ),
                  ),
                  ButtonSegment(
                    value: ShoppingView.bought,
                    label: Text('Kupione', key: Key('shopping-view-bought')),
                  ),
                ],
                selected: {state.view},
                onSelectionChanged: (s) => _controller.selectView(s.first),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    ChoiceChip(
                      key: const Key('shopping-filter-all'),
                      label: Text(
                        toBuy
                            ? 'Wszystko (${state.catalogue.total})'
                            : 'Wszystko',
                      ),
                      selected: state.filter == null,
                      onSelected: (_) => _controller.selectFilter(null),
                    ),
                    for (final type in filters)
                      ChoiceChip(
                        key: Key('shopping-filter-${type.id}'),
                        label: Text(
                          toBuy ? '${type.label} (${type.count})' : type.label,
                        ),
                        selected: type.id == state.filter,
                        onSelected: (_) => _controller.selectFilter(type.id),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
        Expanded(child: _list(state)),
      ],
    );
  }

  Widget _list(ShoppingLoaded state) {
    final readError = state.readError;
    if (readError != null) {
      return SectionError(
        message: readError,
        onRetry: () => _controller.retry(),
      );
    }
    if (state.reading) return const Center(child: CircularProgressIndicator());
    final theme = Theme.of(context);
    final toBuy = state.view == ShoppingView.toBuy;
    final proposals = toBuy ? state.proposals : const <ShoppingProposalRow>[];
    return ListView(
      padding: const EdgeInsets.fromLTRB(24, 12, 24, 24),
      children: [
        for (final row in proposals)
          ShoppingProposalCard(
            row: row,
            onAccept: () =>
                _controller.answerProposal(row.proposal.id, accept: true),
            onSkip: () =>
                _controller.answerProposal(row.proposal.id, accept: false),
          ),
        if (state.items.isEmpty)
          Padding(
            padding: const EdgeInsets.all(32),
            child: Column(
              children: [
                Icon(
                  Icons.shopping_cart_outlined,
                  size: 40,
                  color: theme.colorScheme.outline,
                ),
                const SizedBox(height: 12),
                Text(
                  toBuy
                      ? 'Lista zakupów jest pusta.'
                      : 'Nic nie kupiono w ostatnich 7 dniach.',
                  style: theme.textTheme.bodyLarge,
                ),
              ],
            ),
          )
        else
          SectionCard(
            icon: toBuy ? Icons.shopping_cart_outlined : Icons.check_circle,
            title: toBuy ? 'Do kupienia' : 'Kupione',
            line:
                '${state.items.length} '
                '${state.items.length == 1 ? 'rzecz' : 'rzeczy'}',
            children: [
              for (final (i, item) in state.items.indexed)
                KeyRow(
                  index: i,
                  id: item.id,
                  onOpen: () => _openItem(item, state.catalogue),
                  onDone: _busyIds.contains(item.id)
                      ? null
                      : () => _toggleByKey(item, toBuy: toBuy),
                  onDelete: _busyIds.contains(item.id)
                      ? null
                      : () => _removeByKey(item, toBuy: toBuy),
                  child: _ItemRow(
                    item: item,
                    catalogue: state.catalogue,
                    busy: _busyIds.contains(item.id),
                    onOpen: () => _openItem(item, state.catalogue),
                    onBought: () =>
                        _act(item.id, () => _controller.markBought(item.id)),
                    onRestore: () =>
                        _act(item.id, () => _controller.restore(item.id)),
                  ),
                ),
            ],
          ),
      ],
    );
  }
}

class _ItemRow extends StatelessWidget {
  const _ItemRow({
    required this.item,
    required this.catalogue,
    required this.busy,
    required this.onOpen,
    required this.onBought,
    required this.onRestore,
  });

  final ShoppingItem item;
  final ShoppingCatalogue catalogue;
  final bool busy;
  final VoidCallback onOpen;
  final VoidCallback onBought;
  final VoidCallback onRestore;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final bought = item.state == 'bought';
    final boughtAt = item.boughtAt;
    return InkWell(
      key: Key('shopping-item-${item.id}'),
      borderRadius: BorderRadius.circular(8),
      onTap: onOpen,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(
          children: [
            if (bought)
              Padding(
                padding: const EdgeInsets.all(12),
                child: Icon(
                  Icons.check_circle,
                  size: 20,
                  color: theme.colorScheme.outline,
                ),
              )
            else
              IconButton(
                key: Key('shopping-bought-${item.id}'),
                tooltip: 'Kupione',
                onPressed: busy ? null : onBought,
                icon: Icon(
                  Icons.radio_button_unchecked,
                  color: theme.colorScheme.primary,
                ),
              ),
            const SizedBox(width: 4),
            Expanded(
              child: Text(
                item.text,
                style: theme.textTheme.bodyLarge?.copyWith(
                  decoration: bought ? TextDecoration.lineThrough : null,
                  color: bought ? theme.colorScheme.outline : null,
                ),
              ),
            ),
            if (item.isTagging)
              Text(
                'przypisuję sklep…',
                style: theme.textTheme.labelSmall?.copyWith(
                  fontStyle: FontStyle.italic,
                ),
              )
            else
              // An item with no types counts under "other", as the filter
              // and the phone count it (A12 D4).
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: [
                  for (final id
                      in item.storeTypes.isEmpty
                          ? const ['other']
                          : item.storeTypes)
                    _StoreChip(label: catalogue.label(id)),
                ],
              ),
            if (bought) ...[
              if (boughtAt != null)
                Padding(
                  padding: const EdgeInsets.only(left: 10),
                  child: Text(
                    '${boughtAt.day.toString().padLeft(2, '0')}.'
                    '${boughtAt.month.toString().padLeft(2, '0')}',
                    style: theme.textTheme.labelSmall,
                  ),
                ),
              const SizedBox(width: 6),
              TextButton(
                key: Key('shopping-restore-${item.id}'),
                onPressed: busy ? null : onRestore,
                child: const Text('Z powrotem'),
              ),
            ],
          ],
        ),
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
      child: Text(
        label,
        style: Theme.of(
          context,
        ).textTheme.labelSmall?.copyWith(color: scheme.onSecondaryContainer),
      ),
    );
  }
}

/// What the item dialog asks for: a correction, or the removal.
class _ItemEdit {
  const _ItemEdit.edit({this.text, this.types}) : remove = false;
  const _ItemEdit.remove() : text = null, types = null, remove = true;

  /// The corrected text, null when it did not change.
  final String? text;

  /// The corrected types, null when they did not change.
  final List<String>? types;
  final bool remove;
}

/// Corrects an item's text and store types; an item to buy can also be
/// removed here (the phone's sheet, as a dialog).
class _ItemDialog extends StatefulWidget {
  const _ItemDialog({required this.item, required this.catalogue});

  final ShoppingItem item;
  final ShoppingCatalogue catalogue;

  @override
  State<_ItemDialog> createState() => _ItemDialogState();
}

class _ItemDialogState extends State<_ItemDialog> {
  late final Set<String> _types = widget.item.storeTypes.toSet();
  late final _text = TextEditingController(text: widget.item.text);

  @override
  void initState() {
    super.initState();
    _text.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  bool get _typesChanged =>
      !(_types.length == widget.item.storeTypes.length &&
          _types.containsAll(widget.item.storeTypes));

  _ItemEdit _result() {
    final text = _text.text.trim();
    return _ItemEdit.edit(
      text: text == widget.item.text ? null : text,
      types: _typesChanged ? _types.toList() : null,
    );
  }

  @override
  Widget build(BuildContext context) {
    // An item without types may have its text corrected alone; types, once
    // changed, may not be emptied.
    final canSave =
        _text.text.trim().isNotEmpty && (_types.isNotEmpty || !_typesChanged);
    return AlertDialog(
      title: const Text('Popraw'),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              key: const Key('shopping-edit-text'),
              controller: _text,
              autofocus: true,
              maxLength: 200,
              decoration: const InputDecoration(
                labelText: 'Rzecz',
                counterText: '',
              ),
              onSubmitted: (_) {
                if (canSave) Navigator.of(context).pop(_result());
              },
            ),
            const SizedBox(height: 16),
            Text('Sklepy', style: Theme.of(context).textTheme.labelLarge),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final type in widget.catalogue.storeTypes)
                  FilterChip(
                    key: Key('shopping-edit-type-${type.id}'),
                    label: Text(type.label),
                    selected: _types.contains(type.id),
                    onSelected: (on) => setState(() {
                      on ? _types.add(type.id) : _types.remove(type.id);
                    }),
                  ),
              ],
            ),
          ],
        ),
      ),
      actions: [
        if (widget.item.state != 'bought')
          TextButton(
            key: const Key('shopping-remove'),
            onPressed: () =>
                Navigator.of(context).pop(const _ItemEdit.remove()),
            child: Text(
              'Usuń',
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Anuluj'),
        ),
        FilledButton(
          key: const Key('shopping-edit-save'),
          onPressed: canSave
              ? () => Navigator.of(context).pop(_result())
              : null,
          child: const Text('Zapisz'),
        ),
      ],
    );
  }
}
