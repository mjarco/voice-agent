import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:pa_core/core/models/needs.dart';
import 'package:pa_core/core/network/needs_port.dart';
import 'package:pa_core/core/words/need_words.dart';
import 'package:voice_agent/core/providers/needs_provider.dart';
import 'package:voice_agent/core/providers/shopping_list_changes_provider.dart';
import 'package:voice_agent/core/widgets/glass.dart';

/// Writes through personal-agent's needs; every board and the shopping list
/// are read again. False, said on the screen, when it was refused. The page
/// may close meanwhile.
Future<bool> writeNeed(
  BuildContext context,
  Future<void> Function(NeedsPort port) write,
) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  // Over a sheet the screen's message would stand behind it.
  final sheet = ModalRoute.of(context) is PopupRoute
      ? Navigator.of(context)
      : null;
  final container = ProviderScope.containerOf(context, listen: false);
  final port = container.read(needsPortProvider);
  if (port == null) return false;
  var ok = true;
  try {
    await write(port);
  } on Object catch (e) {
    ok = false;
    final said = Text('Nie zapisano: $e');
    if (sheet != null && sheet.mounted) {
      unawaited(
        showDialog<void>(
          context: sheet.context,
          builder: (c) => AlertDialog(
            content: said,
            actions: [
              TextButton(
                onPressed: () => Navigator.of(c).pop(),
                child: const Text('OK'),
              ),
            ],
          ),
        ),
      );
    } else {
      messenger
        ?..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: said));
    }
  }
  // Also after a refusal: what is shown may be out of date.
  container
    ..invalidate(needBoardProvider)
    ..invalidate(needBackgroundProvider)
    ..invalidate(homeThingsProvider);
  container.read(shoppingListChangesProvider.notifier).state++;
  return ok;
}

/// The page of what something is bought for; a planned meal stands on the
/// menu.
String needSubjectRoute(NeedSubject s) => switch (s.kind) {
  NeedSubjectKind.commitment => '/routine/${Uri.encodeComponent(s.id)}',
  NeedSubjectKind.matter => '/matter/${Uri.encodeComponent(s.id)}',
  NeedSubjectKind.meal => '/diet/menu',
};

/// "Potrzebne" on the page of a task, a matter or a planned meal (N6 of
/// 2027-01/01-linked-things), as in desk-agent: what it needs, the owner's
/// answer to each, and the switch "Kupuję do tego". Nothing from an older
/// personal-agent.
class NeedsPart extends ConsumerStatefulWidget {
  const NeedsPart({
    super.key,
    required this.kind,
    required this.id,
    this.live = true,
  });

  final NeedSubjectKind kind;
  final String id;

  /// Not over: one that is over only shows what it needed.
  final bool live;

  @override
  ConsumerState<NeedsPart> createState() => _NeedsPartState();
}

class _NeedsPartState extends ConsumerState<NeedsPart>
    with AutomaticKeepAliveClientMixin {
  /// Scrolled away it stays: read again from nothing it would push the page
  /// under the finger, and lose what was typed.
  @override
  bool get wantKeepAlive => true;

  final _text = TextEditingController();
  final _focus = FocusNode();
  bool _turnedDown = false;
  bool _adding = false;

  @override
  void dispose() {
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  NeedKey get _key => (kind: widget.kind, id: widget.id);

  Future<void> _add() async {
    final text = _text.text.trim();
    if (text.isEmpty || _adding) return;
    _adding = true;
    // A failed save keeps the text in the field.
    final ok = await writeNeed(
      context,
      (port) => port.add(widget.kind, widget.id, text),
    );
    _adding = false;
    if (!ok || !mounted) return;
    // What was typed while it was sent stays.
    if (_text.text.trim() == text) _text.clear();
    _focus.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final read = ref.watch(needBoardProvider(_key));
    final board = read.valueOrNull;
    if (board == null) {
      if (!read.hasError) return const SizedBox.shrink();
      return _framed(null, [
        ListTile(
          dense: true,
          title: const Text('Nie udało się wczytać potrzebnych'),
          trailing: TextButton(
            key: const Key('needs-retry'),
            onPressed: () => ref.invalidate(needBoardProvider(_key)),
            child: const Text('Ponów'),
          ),
        ),
      ]);
    }
    if (!widget.live && board.needs.isEmpty) return const SizedBox.shrink();
    final down = [
      for (final n in board.needs)
        if (n.state == NeedState.unneeded) n,
    ];
    Widget row(Need n) => NeedRow(
      key: ValueKey('need-${n.id}-${n.text}'),
      need: n,
      subject: _key,
      live: widget.live,
    );
    return _framed(needsLine(board), [
      if (widget.live && board.subject.kind != NeedSubjectKind.meal)
        BuyingSwitch(board: board),
      for (final n in board.needs)
        if (n.state != NeedState.unneeded) row(n),
      if (down.isNotEmpty)
        ListTile(
          key: const Key('needs-turned-down'),
          dense: true,
          title: Text('Niepotrzebne (${down.length})'),
          trailing: Icon(_turnedDown ? Icons.expand_less : Icons.expand_more),
          onTap: () => setState(() => _turnedDown = !_turnedDown),
        ),
      if (_turnedDown)
        for (final n in down) row(n),
      if (widget.live)
        Padding(
          padding: const EdgeInsets.only(left: 16, right: 4),
          child: TextField(
            key: const Key('needs-add'),
            controller: _text,
            focusNode: _focus,
            maxLength: needTextMaxLength,
            textCapitalization: TextCapitalization.sentences,
            textInputAction: TextInputAction.done,
            // Done keeps the keyboard, for the next one.
            onEditingComplete: () {},
            onSubmitted: (_) => _add(),
            decoration: InputDecoration(
              hintText: 'Dodaj, co jest potrzebne…',
              counterText: '',
              filled: false,
              border: InputBorder.none,
              enabledBorder: InputBorder.none,
              focusedBorder: InputBorder.none,
              suffixIcon: IconButton(
                key: const Key('needs-add-send'),
                tooltip: 'Dodaj',
                icon: const Icon(Icons.add),
                onPressed: _add,
              ),
            ),
          ),
        ),
    ]);
  }

  Widget _framed(String? line, List<Widget> rows) => Column(
    key: const Key('needs-part'),
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      SectionLabel(['Potrzebne', ?line].join(' · ')),
      GlassList(children: rows),
    ],
  );
}

/// "Kupuję do tego": the owner has taken the thing up, and what it needs goes
/// on the shopping list.
class BuyingSwitch extends StatefulWidget {
  const BuyingSwitch({super.key, required this.board});

  final NeedBoard board;

  @override
  State<BuyingSwitch> createState() => _BuyingSwitchState();
}

class _BuyingSwitchState extends State<BuyingSwitch> {
  bool _busy = false;

  Future<void> _set(bool on) async {
    final s = widget.board.subject;
    setState(() => _busy = true);
    await writeNeed(context, (port) => port.setBuying(s.kind, s.id, on: on));
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final b = widget.board;
    final byMatter = b.buying && !b.switched;
    return SwitchListTile(
      key: Key('needs-buying-${b.subject.id}'),
      dense: true,
      title: const Text('Kupuję do tego'),
      subtitle: Text(
        byMatter
            ? 'Włączone dla całej sprawy'
            : b.buying
            ? 'Zatwierdzone rzeczy są na liście zakupów'
            : 'Zatwierdzone rzeczy czekają w tle listy zakupów',
      ),
      value: b.buying,
      // The matter's switch is turned off on the matter.
      onChanged: _busy || byMatter ? null : _set,
    );
  }
}

/// One needed thing: its text, where it stands, and the owner's answers.
class NeedRow extends StatefulWidget {
  const NeedRow({
    super.key,
    required this.need,
    required this.subject,
    this.live = true,
  });

  final Need need;
  final NeedKey subject;
  final bool live;

  @override
  State<NeedRow> createState() => _NeedRowState();
}

class _NeedRowState extends State<NeedRow> {
  bool _busy = false;

  Need get _need => widget.need;

  Future<void> _write(Future<void> Function(NeedsPort port) write) async {
    if (_busy) return;
    setState(() => _busy = true);
    await writeNeed(context, write);
    if (mounted) setState(() => _busy = false);
  }

  /// An ingredient a recipe offers is answered by its text.
  Future<void> _answer(NeedState state) => _write(
    (port) => _need.isStored
        ? port.edit(_need.id, state: state)
        : port.add(
            widget.subject.kind,
            widget.subject.id,
            _need.text,
            state: state,
          ),
  );

  Future<void> _rename() async {
    final text = await showDialog<String>(
      context: context,
      builder: (_) => _NeedTextDialog(text: _need.text),
    );
    if (text == null || text == _need.text || !mounted) return;
    await _write((port) => port.edit(_need.id, text: text));
  }

  Future<void> _life(NeedHome home) async {
    final life = await askLife(context, home.thing, known: true, days: home.days);
    if (life == null || life.days == home.days || !mounted) return;
    await _write((port) => port.setLife(home.thing, days: life.days));
  }

  PopupMenuItem<VoidCallback> _item(String label, VoidCallback run) =>
      PopupMenuItem(value: run, child: Text(label));

  /// What is known of having it; a tap offers the owner's corrections.
  Widget _home(Need n, NeedHome home, TextStyle? style) {
    final label = Text(homeLine(n, home), style: style);
    if (!widget.live) return label;
    return PopupMenuButton<VoidCallback>(
      key: Key('need-home-${n.isStored ? n.id : n.text}'),
      tooltip: 'Popraw, czy to masz',
      enabled: !_busy,
      onSelected: (run) => run(),
      itemBuilder: (_) => [
        if (home.doubt)
          _item(
            'Tak, to jest to',
            () => _write(
              (port) => port.settleName(n.text, home.thing, same: true),
            ),
          ),
        if (home.thing.toLowerCase() != n.text.toLowerCase())
          _item(
            'To co innego',
            () => _write(
              (port) => port.settleName(n.text, home.thing, same: false),
            ),
          ),
        if (home.answer != HomeAnswer.gone)
          _item('Już nie mam', () => _write((port) => port.ranOut(home.thing))),
        _item(
          home.days == null
              ? 'Nie zużywa się. Zmień…'
              : 'Starcza na ${daysPl(home.days!)}. Zmień…',
          () => unawaited(_life(home)),
        ),
      ],
      // Taller than it looks, for the thumb.
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(child: label),
            Icon(Icons.arrow_drop_down, size: 16, color: style?.color),
          ],
        ),
      ),
    );
  }

  Widget _menu(Need n, String id) => PopupMenuButton<VoidCallback>(
    key: Key('need-menu-$id'),
    tooltip: 'Zmień',
    enabled: !_busy,
    onSelected: (run) => run(),
    itemBuilder: (_) => [
      if (n.state != NeedState.approved)
        _item('Jednak kup', () => _answer(NeedState.approved)),
      if (n.place == NeedPlace.bought)
        _item('Kup jeszcze raz', () => _answer(NeedState.approved)),
      if (n.place == NeedPlace.background)
        _item(
          'Na listę już teraz',
          () => _write((port) => port.edit(n.id, front: true)),
        ),
      if (n.place == NeedPlace.list && n.front)
        _item(
          'Z powrotem w tło',
          () => _write((port) => port.edit(n.id, front: false)),
        ),
      if (n.state != NeedState.have)
        _item('Mam', () => _answer(NeedState.have)),
      if (n.state != NeedState.unneeded)
        _item('Niepotrzebne', () => _answer(NeedState.unneeded)),
      _item('Popraw…', () => unawaited(_rename())),
      _item('Usuń', () => _write((port) => port.remove(n.id))),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final n = _need;
    final quiet = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final id = n.isStored ? n.id : n.text;
    final (icon, word) = switch (n.state) {
      NeedState.proposed => (Icons.help_outline, 'propozycja'),
      NeedState.have => (Icons.inventory_2_outlined, 'masz'),
      NeedState.unneeded => (Icons.block, 'niepotrzebne'),
      NeedState.approved => switch (n.place) {
        NeedPlace.list => (Icons.shopping_cart_outlined, 'na liście'),
        NeedPlace.bought => (Icons.check, 'kupione'),
        _ => (Icons.schedule, 'w tle'),
      },
    };
    final asks = widget.live && n.state == NeedState.proposed;
    Widget answer(NeedState state, String label) => TextButton(
      key: Key('need-${state.name}-$id'),
      onPressed: _busy ? null : () => _answer(state),
      child: Text(label),
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 4, 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 2, right: 12),
            child: Icon(icon, size: 20, color: theme.colorScheme.outline),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(n.text, style: theme.textTheme.bodyMedium),
                Text(word, style: quiet),
                if (n.home case final home?) _home(n, home, quiet),
                if (asks)
                  Wrap(
                    children: [
                      answer(NeedState.approved, 'Kup'),
                      answer(NeedState.have, 'Mam'),
                      answer(NeedState.unneeded, 'Niepotrzebne'),
                    ],
                  ),
              ],
            ),
          ),
          if (widget.live && !asks) _menu(n, id),
        ],
      ),
    );
  }
}

/// What waits behind the shopping list: proposals not answered yet and things
/// for what the owner has not taken up. Folded, so it does not stand in the
/// way in a shop. Nothing when nothing waits.
class NeedsBackground extends ConsumerStatefulWidget {
  const NeedsBackground({super.key});

  @override
  ConsumerState<NeedsBackground> createState() => _NeedsBackgroundState();
}

class _NeedsBackgroundState extends ConsumerState<NeedsBackground> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final boards = ref.watch(needBackgroundProvider).valueOrNull ?? const [];
    final count = boards.fold(0, (n, b) => n + b.needs.length);
    if (count == 0) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: TextButton.icon(
              key: const Key('needs-background'),
              onPressed: () => setState(() => _open = !_open),
              icon: Icon(_open ? Icons.expand_less : Icons.expand_more),
              label: Text('W tle ($count)'),
            ),
          ),
        ),
        if (_open)
          for (final b in boards)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: GlassList(
                key: ValueKey('needs-background-${b.subject.id}'),
                children: [
                  ListTile(
                    dense: true,
                    title: Text(needSubjectName(b.subject)),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => context.push(needSubjectRoute(b.subject)),
                  ),
                  if (b.subject.kind != NeedSubjectKind.meal)
                    BuyingSwitch(board: b),
                  for (final n in b.needs)
                    NeedRow(
                      key: ValueKey('need-${n.id}-${n.text}'),
                      need: n,
                      subject: (kind: b.subject.kind, id: b.subject.id),
                    ),
                ],
              ),
            ),
      ],
    );
  }
}

/// Asks how long [thing] usually lasts; null when the owner left it, days null
/// for good. [known] is whether [days] says anything yet.
Future<({int? days})?> askLife(
  BuildContext context,
  String thing, {
  required bool known,
  int? days,
}) => showDialog<({int? days})>(
  context: context,
  builder: (_) =>
      _LifeDialog(thing: thing, days: days, lasting: known && days == null),
);

/// How long a thing usually lasts, in days or for good.
class _LifeDialog extends StatefulWidget {
  const _LifeDialog({required this.thing, this.days, this.lasting = false});

  final String thing;
  final int? days;
  final bool lasting;

  @override
  State<_LifeDialog> createState() => _LifeDialogState();
}

class _LifeDialogState extends State<_LifeDialog> {
  late bool _lasting = widget.lasting;
  late final _text = TextEditingController(
    text: widget.days?.toString() ?? '',
  );

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _save() {
    final days = int.tryParse(_text.text.trim());
    if (_lasting) {
      Navigator.of(context).pop((days: null));
    } else if (days != null && days >= 1 && days <= 3660) {
      Navigator.of(context).pop((days: days));
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text('Na ile starcza: ${widget.thing}'),
    scrollable: true,
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        TextField(
          key: const Key('life-days'),
          controller: _text,
          autofocus: !_lasting,
          enabled: !_lasting,
          keyboardType: TextInputType.number,
          inputFormatters: [
            FilteringTextInputFormatter.digitsOnly,
            LengthLimitingTextInputFormatter(4),
          ],
          onSubmitted: (_) => _save(),
          decoration: const InputDecoration(labelText: 'Dni od zakupu'),
        ),
        CheckboxListTile(
          key: const Key('life-lasting'),
          contentPadding: EdgeInsets.zero,
          controlAffinity: ListTileControlAffinity.leading,
          title: const Text('Nie zużywa się'),
          value: _lasting,
          onChanged: (on) => setState(() => _lasting = on ?? false),
        ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('Anuluj'),
      ),
      FilledButton(
        key: const Key('life-save'),
        onPressed: _save,
        child: const Text('Zapisz'),
      ),
    ],
  );
}

class _NeedTextDialog extends StatefulWidget {
  const _NeedTextDialog({required this.text});

  final String text;

  @override
  State<_NeedTextDialog> createState() => _NeedTextDialogState();
}

class _NeedTextDialogState extends State<_NeedTextDialog> {
  late final _text = TextEditingController(text: widget.text);

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _save() {
    final text = _text.text.trim();
    if (text.isNotEmpty) Navigator.of(context).pop(text);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Popraw'),
    content: TextField(
      key: const Key('need-text'),
      controller: _text,
      autofocus: true,
      maxLength: needTextMaxLength,
      onSubmitted: (_) => _save(),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('Anuluj'),
      ),
      FilledButton(
        key: const Key('need-text-save'),
        onPressed: _save,
        child: const Text('Zapisz'),
      ),
    ],
  );
}
