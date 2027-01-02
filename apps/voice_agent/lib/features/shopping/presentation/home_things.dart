import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pa_core/core/models/home_thing.dart';
import 'package:pa_core/core/network/needs_port.dart';
import 'package:pa_core/core/words/home_words.dart';

import 'package:voice_agent/core/providers/needs_provider.dart';
import 'package:voice_agent/core/widgets/glass.dart';
import 'package:voice_agent/core/widgets/needs.dart';

/// "W domu" (N8 of 2027-01/01-linked-things): what personal-agent believes is
/// at home and why, for the owner to check and correct. One field finds a
/// thing and, when there is none of that name, adds it.
class HomeThingsView extends ConsumerStatefulWidget {
  const HomeThingsView({
    super.key,
    required this.views,
    required this.text,
    this.focusNode,
  });

  /// The choice of the section's views, between the field and the list.
  final Widget views;

  /// The section's, so what was typed survives a look at the list.
  final TextEditingController text;
  final FocusNode? focusNode;

  @override
  ConsumerState<HomeThingsView> createState() => _HomeThingsViewState();
}

class _HomeThingsViewState extends ConsumerState<HomeThingsView> {
  TextEditingController get _text => widget.text;
  final _busy = <String>{};
  bool _gone = false;

  void _typed() => setState(() {});

  @override
  void initState() {
    super.initState();
    _text.addListener(_typed);
  }

  @override
  void dispose() {
    _text.removeListener(_typed);
    super.dispose();
  }

  Future<bool> _write(
    String thing,
    Future<void> Function(NeedsPort port) write,
  ) async {
    if (!_busy.add(thing)) return false;
    setState(() {});
    final ok = await writeNeed(context, write);
    if (mounted) setState(() => _busy.remove(thing));
    return ok;
  }

  void _say(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _add() async {
    final text = _text.text.trim();
    final things = ref.read(homeThingsProvider).valueOrNull;
    // One that is there is answered in its row.
    if (text.isEmpty || things == null || knowsThing(things, text)) return;
    // A failed save keeps the text in the field.
    if (!await _write(text, (port) => port.have(text)) || !mounted) return;
    if (_text.text.trim() == text) _text.clear();
    _say('Zapisane, że masz: $text');
  }

  /// Cofnij may be pressed after the view is left, so it runs on what is taken
  /// here and not on this state.
  Future<void> _ranOut(HomeThing t) async {
    final container = ProviderScope.containerOf(context, listen: false);
    final messenger = ScaffoldMessenger.of(context);
    if (!await _write(t.name, (port) => port.ranOut(t.name))) return;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text('Już nie masz: ${t.name}'),
          action: SnackBarAction(
            label: 'Cofnij',
            onPressed: () async {
              try {
                await container.read(needsPortProvider)?.undoRanOut(t.name);
              } on Object catch (e) {
                messenger.showSnackBar(
                  SnackBar(content: Text('Nie cofnięto: $e')),
                );
              }
              container
                ..invalidate(homeThingsProvider)
                ..invalidate(needBoardProvider)
                ..invalidate(needBackgroundProvider);
            },
          ),
        ),
      );
  }

  Future<void> _have(HomeThing t) =>
      _write(t.name, (port) => port.have(t.name));

  Future<void> _life(HomeThing t) async {
    final days = t.home?.days;
    final life = await askLife(
      context,
      t.name,
      known: t.home != null && days != 0,
      days: days == 0 ? null : days,
    );
    if (life == null || !mounted) return;
    if (t.home != null && life.days == days) return;
    await _write(t.name, (port) => port.setLife(t.name, days: life.days));
  }

  @override
  Widget build(BuildContext context) {
    final read = ref.watch(homeThingsProvider);
    final things = read.valueOrNull;
    final text = _text.text.trim();
    final isNew =
        text.isNotEmpty && things != null && !knowsThing(things, text);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  key: const Key('home-text'),
                  controller: _text,
                  focusNode: widget.focusNode,
                  maxLength: needTextMaxLength,
                  textInputAction: TextInputAction.done,
                  onSubmitted: (_) => _add(),
                  decoration: InputDecoration(
                    hintText: 'Szukaj albo dopisz, co masz…',
                    counterText: '',
                    isDense: true,
                    suffixIcon: text.isEmpty
                        ? null
                        : IconButton(
                            key: const Key('home-clear'),
                            tooltip: 'Wyczyść',
                            icon: const Icon(Icons.close, size: 18),
                            onPressed: _text.clear,
                          ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              FilledButton(
                key: const Key('home-add'),
                onPressed: isNew && !_busy.contains(text) ? _add : null,
                child: const Text('Mam to'),
              ),
            ],
          ),
        ),
        widget.views,
        Expanded(child: _list(read, text)),
      ],
    );
  }

  Widget _list(AsyncValue<List<HomeThing>?> read, String text) {
    final things = read.valueOrNull;
    if (things == null) {
      if (read.isLoading) {
        return const Center(child: CircularProgressIndicator());
      }
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                read.hasError
                    ? 'Nie udało się wczytać: ${read.error}'
                    : 'Ten personal-agent jest starszy i nie zna tej listy.',
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 16),
              FilledButton(
                key: const Key('home-retry'),
                onPressed: () => ref.invalidate(homeThingsProvider),
                child: const Text('Ponów'),
              ),
            ],
          ),
        ),
      );
    }
    final searching = text.isNotEmpty;
    final failed = read.hasError && !read.isLoading;
    final groups = homeGroups(things, text);
    Widget row(HomeThing t) => _ThingRow(
      key: ValueKey('home-thing-${t.name}'),
      thing: t,
      busy: _busy.contains(t.name),
      onHave: () => _have(t),
      onOut: () => _ranOut(t),
      onLife: () => _life(t),
      onName: (name, {required same}) =>
          _write(t.name, (port) => port.settleName(name, t.name, same: same)),
      onForget: () => _write(t.name, (port) => port.forgetThing(t.name)),
    );
    return RefreshIndicator(
      onRefresh: () async {
        try {
          ref.invalidate(homeThingsProvider);
          await ref.read(homeThingsProvider.future);
        } on Object {
          // The list says it.
        }
      },
      child: ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.only(top: 6, bottom: 120),
      children: [
        if (failed)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Text(
              'Nie odświeżono, to poprzednia lista: ${read.error}',
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
        if (groups.isEmpty)
          Padding(
            padding: const EdgeInsets.all(32),
            child: Text(
              searching
                  ? 'Nic o tej nazwie. „Mam to” dopisze.'
                  : 'Nic jeszcze nie wiadomo. Rzeczy przychodzą tu z zakupów.',
              textAlign: TextAlign.center,
            ),
          ),
        for (final (group, mine) in groups)
          ...[
            if (group == HomeGroup.gone && !searching)
              Align(
                alignment: Alignment.centerLeft,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                  child: TextButton.icon(
                    key: const Key('home-gone-toggle'),
                    onPressed: () => setState(() => _gone = !_gone),
                    icon: Icon(_gone ? Icons.expand_less : Icons.expand_more),
                    label: Text('${group.title} (${mine.length})'),
                  ),
                ),
              )
            else
              SectionLabel('${group.title} (${mine.length})'),
            if (group != HomeGroup.gone || _gone || searching)
              GlassList(
                key: Key('home-${group.name}'),
                children: [for (final t in mine) row(t)],
              ),
          ],
      ],
    ),
    );
  }
}

/// One thing: why it is believed to be there, and the owner's word.
class _ThingRow extends StatelessWidget {
  const _ThingRow({
    super.key,
    required this.thing,
    required this.busy,
    required this.onHave,
    required this.onOut,
    required this.onLife,
    required this.onName,
    required this.onForget,
  });

  final HomeThing thing;
  final bool busy;
  final VoidCallback onHave;
  final VoidCallback onOut;
  final VoidCallback onLife;
  final void Function(String name, {required bool same}) onName;
  final VoidCallback onForget;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final quiet = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final t = thing;
    final group = homeGroupOf(t);
    final asks = group == HomeGroup.maybe || group == HomeGroup.unread;
    PopupMenuItem<VoidCallback> item(String label, VoidCallback run) =>
        PopupMenuItem(value: run, child: Text(label));
    final words = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(t.name, style: theme.textTheme.bodyMedium),
        Text(homeThingLine(t), style: quiet),
        if (homeNamesLine(t) case final names?) Text(names, style: quiet),
      ],
    );
    final have = TextButton(
      key: Key('home-have-${t.name}'),
      onPressed: busy ? null : onHave,
      child: const Text('Mam'),
    );
    final out = TextButton(
      key: Key('home-out-${t.name}'),
      onPressed: busy ? null : onOut,
      child: const Text('Już nie mam'),
    );
    final menu = PopupMenuButton<VoidCallback>(
      key: Key('home-menu-${t.name}'),
      tooltip: 'Popraw',
      enabled: !busy,
      onSelected: (run) => run(),
      itemBuilder: (_) => [
        if (group == HomeGroup.have) ...[
          item('Już nie mam', onOut),
          item('Mam, licz od dziś', onHave),
        ],
        item('Na ile starcza…', onLife),
        for (final n in t.names) ...[
          if (n.doubt)
            item('„${n.name}” to to samo', () => onName(n.name, same: true)),
          item(
            '„${n.name}” to co innego',
            () => onName(n.name, same: false),
          ),
        ],
        if (t.byHand) item('Usuń z listy', onForget),
      ],
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 4, 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                words,
                // Under the words: a narrow screen has no room beside them.
                if (asks || group == HomeGroup.gone)
                  Wrap(children: [have, if (asks) out]),
              ],
            ),
          ),
          menu,
        ],
      ),
    );
  }
}
