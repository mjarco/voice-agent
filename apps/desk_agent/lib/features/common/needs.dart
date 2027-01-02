import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pa_core/core/models/needs.dart';
import 'package:pa_core/core/network/needs_port.dart';

import 'package:desk_agent/core/day_words.dart';
import 'package:desk_agent/core/needs_provider.dart';
import 'package:desk_agent/core/page_request.dart';

/// "Potrzebne" on the page of a task, a matter or a planned meal (N2 of
/// 2027-01/01-linked-things): what it needs, the owner's answer to each, and
/// the switch "Kupuję do tego", which puts what is approved on the shopping
/// list. Nothing from an older personal-agent.
class NeedsPart extends ConsumerStatefulWidget {
  const NeedsPart({
    super.key,
    required this.kind,
    required this.id,
    this.live = true,
    this.wrap,
  });

  final NeedSubjectKind kind;
  final String id;

  /// Not over: one that is over only shows what it needed.
  final bool live;

  /// The frame around it (a card), used only when there is something to show.
  final Widget Function(Widget part)? wrap;

  @override
  ConsumerState<NeedsPart> createState() => _NeedsPartState();
}

class _NeedsPartState extends ConsumerState<NeedsPart> {
  final _text = TextEditingController();
  final _focus = FocusNode();
  bool _turnedDown = false;

  @override
  void dispose() {
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  NeedKey get _key => (kind: widget.kind, id: widget.id);

  Future<void> _add() async {
    final text = _text.text.trim();
    if (text.isEmpty) return;
    // A failed save keeps the text in the field.
    if (!await writeNeed(
      context,
      _key,
      (port) => port.add(widget.kind, widget.id, text),
    )) {
      return;
    }
    if (!mounted) return;
    _text.clear();
    _focus.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    final read = ref.watch(needBoardProvider(_key));
    final board = read.valueOrNull;
    if (board == null) {
      if (!read.hasError) return const SizedBox.shrink();
      return _framed(
        Row(
          children: [
            const Expanded(child: Text('Nie udało się wczytać potrzebnych')),
            TextButton(
              key: const Key('needs-retry'),
              onPressed: () => ref.invalidate(needBoardProvider(_key)),
              child: const Text('Ponów'),
            ),
          ],
        ),
      );
    }
    if (!widget.live && board.needs.isEmpty) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final shown = [
      for (final n in board.needs)
        if (n.state != NeedState.unneeded) n,
    ];
    final down = [
      for (final n in board.needs)
        if (n.state == NeedState.unneeded) n,
    ];
    return _framed(
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            ['Potrzebne', ?needsLine(board)].join(' · '),
            key: const Key('needs-title'),
            style: theme.textTheme.titleSmall,
          ),
          if (widget.live && board.subject.kind != NeedSubjectKind.meal)
            BuyingSwitch(board: board),
          for (final n in shown)
            NeedRow(
              key: ValueKey('need-${n.id}-${n.text}'),
              need: n,
              subject: _key,
              live: widget.live,
            ),
          if (down.isNotEmpty) ...[
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                key: const Key('needs-turned-down'),
                onPressed: () => setState(() => _turnedDown = !_turnedDown),
                child: Text(
                  _turnedDown
                      ? 'Ukryj niepotrzebne'
                      : 'Niepotrzebne (${down.length})',
                ),
              ),
            ),
            if (_turnedDown)
              for (final n in down)
                NeedRow(
                  key: ValueKey('need-${n.id}-${n.text}'),
                  need: n,
                  subject: _key,
                  live: widget.live,
                ),
          ],
          if (widget.live)
            TextField(
              key: const Key('needs-add'),
              controller: _text,
              focusNode: _focus,
              maxLength: needTextMaxLength,
              textAlignVertical: TextAlignVertical.center,
              // Enter keeps the cursor, for the next one.
              onEditingComplete: () {},
              onSubmitted: (_) => _add(),
              decoration: const InputDecoration(
                hintText: 'Dodaj, co jest potrzebne…',
                counterText: '',
                isDense: true,
                border: InputBorder.none,
                prefixIcon: Icon(Icons.add, size: 20),
              ),
            ),
        ],
      ),
    );
  }

  Widget _framed(Widget part) => widget.wrap?.call(part) ?? part;
}

/// What a board says in one line; null when it says nothing yet.
String? needsLine(NeedBoard b) {
  if (b.ready) return 'masz już wszystko';
  final parts = [
    if (b.missing > 0) 'do kupienia ${b.missing}',
    if (b.waiting > 0) 'do odpowiedzi ${b.waiting}',
  ];
  return parts.isEmpty ? null : parts.join(', ');
}

/// Writes through personal-agent's needs and reads the boards again; false,
/// said on the screen, when it was refused. The page may close meanwhile.
Future<bool> writeNeed(
  BuildContext context,
  NeedKey key,
  Future<void> Function(NeedsPort port) write,
) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  final container = ProviderScope.containerOf(context, listen: false);
  var ok = true;
  try {
    await write(container.read(deskNeedsPortProvider));
  } on Object catch (e) {
    ok = false;
    messenger?.showSnackBar(SnackBar(content: Text('Nie zapisano: $e')));
  }
  // Also after a refusal: what is shown may be out of date.
  container
    // What is at home shows on every board.
    ..invalidate(needBoardProvider)
    ..invalidate(needBackgroundProvider);
  return ok;
}

/// "Kupuję do tego": the owner has taken the thing up, and what it needs goes
/// on the shopping list.
class BuyingSwitch extends StatefulWidget {
  const BuyingSwitch({super.key, required this.board, this.onWritten});

  final NeedBoard board;
  final VoidCallback? onWritten;

  @override
  State<BuyingSwitch> createState() => _BuyingSwitchState();
}

class _BuyingSwitchState extends State<BuyingSwitch> {
  bool _busy = false;

  Future<void> _set(bool on) async {
    final s = widget.board.subject;
    setState(() => _busy = true);
    await writeNeed(
      context,
      (kind: s.kind, id: s.id),
      (port) => port.setBuying(s.kind, s.id, on: on),
    );
    if (!mounted) return;
    setState(() => _busy = false);
    widget.onWritten?.call();
  }

  @override
  Widget build(BuildContext context) {
    final b = widget.board;
    final byMatter = b.buying && !b.switched;
    return SwitchListTile(
      key: Key('needs-buying-${b.subject.id}'),
      dense: true,
      contentPadding: EdgeInsets.zero,
      controlAffinity: ListTileControlAffinity.leading,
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
    this.onWritten,
  });

  final Need need;
  final NeedKey subject;
  final bool live;

  /// After each write, also a refused one.
  final VoidCallback? onWritten;

  @override
  State<NeedRow> createState() => _NeedRowState();
}

class _NeedRowState extends State<NeedRow> {
  bool _busy = false;

  Need get _need => widget.need;

  Future<void> _write(Future<void> Function(NeedsPort port) write) async {
    if (_busy) return;
    setState(() => _busy = true);
    await writeNeed(context, widget.subject, write);
    if (mounted) setState(() => _busy = false);
    widget.onWritten?.call();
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

  /// What is known of having it; a tap offers the owner's corrections.
  Widget _home(Need n, NeedHome home, TextStyle? style) {
    final other = home.thing.toLowerCase() != n.text.toLowerCase();
    final label = Text(homeLine(n, home), style: style);
    if (!widget.live) return label;
    return PopupMenuButton<VoidCallback>(
      key: Key('need-home-${n.isStored ? n.id : n.text}'),
      tooltip: 'Popraw, czy to masz',
      enabled: !_busy,
      onSelected: (run) => run(),
      itemBuilder: (_) => [
        if (home.doubt)
          PopupMenuItem(
            value: () => _write(
              (port) => port.settleName(n.text, home.thing, same: true),
            ),
            child: const Text('Tak, to jest to'),
          ),
        if (other)
          PopupMenuItem(
            value: () => _write(
              (port) => port.settleName(n.text, home.thing, same: false),
            ),
            child: const Text('To co innego'),
          ),
        if (home.answer != HomeAnswer.gone)
          PopupMenuItem(
            value: () => _write((port) => port.ranOut(home.thing)),
            child: const Text('Już nie mam'),
          ),
        PopupMenuItem(
          value: () => _life(home),
          child: Text(
            home.days == null
                ? 'Nie zużywa się. Zmień…'
                : 'Starcza na ${_days(home.days!)}. Zmień…',
          ),
        ),
      ],
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(child: label),
          Icon(Icons.arrow_drop_down, size: 16, color: style?.color),
        ],
      ),
    );
  }

  Future<void> _life(NeedHome home) async {
    final life = await showDialog<({int? days})>(
      context: context,
      builder: (_) => _LifeDialog(home: home),
    );
    if (life == null || life.days == home.days || !mounted) return;
    await _write((port) => port.setLife(home.thing, days: life.days));
  }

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
    final onTap = _busy || !widget.live ? null : _answer;
    Widget answer(NeedState state, String label) => TextButton(
      key: Key('need-${state.name}-$id'),
      style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
      onPressed: onTap == null ? null : () => onTap(state),
      child: Text(label),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Icon(icon, size: 20, color: theme.colorScheme.outline),
          ),
          Expanded(
            child: Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              children: [
                Text(n.text, style: theme.textTheme.bodyMedium),
                Text(word, style: quiet),
                if (n.home case final home?) _home(n, home, quiet),
              ],
            ),
          ),
          if (widget.live && n.state == NeedState.proposed) ...[
            answer(NeedState.approved, 'Kup'),
            answer(NeedState.have, 'Mam'),
            answer(NeedState.unneeded, 'Niepotrzebne'),
          ] else if (widget.live)
            PopupMenuButton<VoidCallback>(
              key: Key('need-menu-$id'),
              tooltip: 'Zmień',
              enabled: !_busy,
              onSelected: (run) => run(),
              itemBuilder: (_) => [
                if (n.state != NeedState.approved)
                  PopupMenuItem(
                    value: () => _answer(NeedState.approved),
                    child: const Text('Jednak kup'),
                  ),
                if (n.place == NeedPlace.bought)
                  PopupMenuItem(
                    value: () => _answer(NeedState.approved),
                    child: const Text('Kup jeszcze raz'),
                  ),
                if (n.place == NeedPlace.background)
                  PopupMenuItem(
                    value: () =>
                        _write((port) => port.edit(n.id, front: true)),
                    child: const Text('Na listę już teraz'),
                  ),
                if (n.place == NeedPlace.list && n.front)
                  PopupMenuItem(
                    value: () =>
                        _write((port) => port.edit(n.id, front: false)),
                    child: const Text('Z powrotem w tło'),
                  ),
                if (n.state != NeedState.have)
                  PopupMenuItem(
                    value: () => _answer(NeedState.have),
                    child: const Text('Mam'),
                  ),
                if (n.state != NeedState.unneeded)
                  PopupMenuItem(
                    value: () => _answer(NeedState.unneeded),
                    child: const Text('Niepotrzebne'),
                  ),
                PopupMenuItem(value: _rename, child: const Text('Popraw…')),
                PopupMenuItem(
                  value: () => _write((port) => port.remove(n.id)),
                  child: const Text('Usuń'),
                ),
              ],
            ),
        ],
      ),
    );
  }
}

String _days(int n) => n == 1 ? '1 dzień' : '$n dni';

/// "może masz: bateria umywalkowa, kupione 5 listopada".
String homeLine(Need n, NeedHome h) {
  final since = h.since;
  final when = since == null ? null : dayMonth(since);
  final facts = [
    if (h.thing.toLowerCase() != n.text.toLowerCase()) h.thing,
    if (when != null)
      switch ((h.answer, h.said)) {
        (HomeAnswer.gone, true) => 'ostatnio było $when',
        (HomeAnswer.gone, false) => 'ostatnio kupione $when',
        (_, true) => 'mówisz, że jest, od $when',
        (_, false) => 'kupione $when',
      },
    if (h.boughtFor case final what?) 'do: $what',
  ];
  final word = switch (h.answer) {
    HomeAnswer.have => 'masz',
    HomeAnswer.maybe => 'może masz',
    HomeAnswer.gone => 'brak',
  };
  return facts.isEmpty ? word : '$word: ${facts.join(', ')}';
}

/// How long a thing usually lasts, in days or for good.
class _LifeDialog extends StatefulWidget {
  const _LifeDialog({required this.home});

  final NeedHome home;

  @override
  State<_LifeDialog> createState() => _LifeDialogState();
}

class _LifeDialogState extends State<_LifeDialog> {
  late bool _lasting = widget.home.days == null;
  late final _text = TextEditingController(
    text: widget.home.days?.toString() ?? '',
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
    title: Text('Na ile starcza: ${widget.home.thing}'),
    content: SizedBox(
      width: 420,
      child: Column(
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
    content: SizedBox(
      width: 420,
      child: TextField(
        key: const Key('need-text'),
        controller: _text,
        autofocus: true,
        maxLength: needTextMaxLength,
        onSubmitted: (_) => _save(),
      ),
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

/// The name of what something is bought for, as a link to its page; a planned
/// meal opens the menu, where it stands.
class NeedSubjectLink extends ConsumerWidget {
  const NeedSubjectLink({
    super.key,
    required this.subject,
    this.prefix = '',
    this.style,
    this.onClosed,
  });

  final NeedSubject subject;
  final String prefix;
  final TextStyle? style;

  /// After the opened page closes.
  final VoidCallback? onClosed;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final day = subject.day;
    final name = [
      subject.name.isEmpty ? 'bez nazwy' : subject.name,
      if (day != null && day.length == 10)
        '(${day.substring(8)}.${day.substring(5, 7)})',
    ].join(' ');
    return Tooltip(
      message: switch (subject.kind) {
        NeedSubjectKind.commitment => 'Otwórz zadanie',
        NeedSubjectKind.matter => 'Otwórz sprawę',
        NeedSubjectKind.meal => 'Otwórz jadłospis',
      },
      child: InkWell(
        onTap: () => requestPage(ref, switch (subject.kind) {
          NeedSubjectKind.commitment => RoutinePageRequest(
            subject.id,
            onClosed: onClosed,
          ),
          NeedSubjectKind.matter => MatterPageRequest(
            subject.id,
            onClosed: onClosed,
          ),
          NeedSubjectKind.meal => MenuPageRequest(onClosed: onClosed),
        }),
        child: Text(
          '$prefix$name',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: (style ?? theme.textTheme.bodySmall)?.copyWith(
            color: theme.colorScheme.primary,
          ),
        ),
      ),
    );
  }
}
