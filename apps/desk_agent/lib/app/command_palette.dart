import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:pa_core/core/models/matter.dart';
import 'package:pa_core/core/models/mention.dart';
import 'package:pa_core/features/files/domain/files_repository.dart';

import 'package:desk_agent/app/desk_keys.dart' show openSettings;
import 'package:desk_agent/core/day_words.dart';
import 'package:desk_agent/core/file_favourites.dart';
import 'package:pa_core/core/words/fuzzy_search.dart';
import 'package:desk_agent/core/mentions/mentions_provider.dart';
import 'package:desk_agent/core/navigation.dart';
import 'package:desk_agent/core/page_request.dart';
import 'package:desk_agent/core/shortcuts/shortcut_scope.dart';
import 'package:desk_agent/features/common/signals.dart';
import 'package:desk_agent/features/conversations/conversations_providers.dart';
import 'package:desk_agent/features/diet/diet_providers.dart';
import 'package:desk_agent/features/diet/recipes_screen.dart';
import 'package:desk_agent/features/files/favourites_panel.dart';
import 'package:desk_agent/features/matters/matters_providers.dart';

/// One line of the palette: what it is called, what kind of thing it is,
/// and what Enter does.
@immutable
class PaletteEntry {
  const PaletteEntry(this.label, this.kind, this.run, {this.line = ''});

  final String label;

  /// "Tutaj", "Sekcja", "Sprawa", "Zadanie", "Przepis", "Ulubione",
  /// "Rozmowa", "Plik"; its key may follow ("Tutaj · ⌘N").
  final String kind;

  /// Under the label; it is not searched.
  final String line;

  /// [kind] without the key: what the entries are grouped by (Z13).
  String get group => kind.split(' · ').first;
  String get keys => kind.contains(' · ') ? kind.split(' · ').last : '';
  final VoidCallback run;
}

/// The entries that answer [query], found as @ finds its things.
List<PaletteEntry> filterPalette(List<PaletteEntry> all, String query) =>
    findBest(all, query, (e) => e.label);

/// [entries] with those of a group together, the groups by their first hit,
/// so the best one stays first.
List<PaletteEntry> groupPalette(List<PaletteEntry> entries) {
  final groups = <String, List<PaletteEntry>>{};
  for (final e in entries) {
    (groups[e.group] ??= []).add(e);
  }
  return [for (final g in groups.values) ...g];
}

/// A group's heading, the colour and the icon of its rows.
({String title, String kind, IconData icon}) _look(PaletteEntry e) =>
    switch (e.group) {
      'Tutaj' => (
        title: 'Tutaj',
        kind: '',
        icon: e.keys == '⌘N' ? Icons.add : Icons.touch_app_outlined,
      ),
      'Sekcja' => (
        title: 'Widoki',
        kind: '',
        icon:
            DeskSection.values
                .where((s) => s.label == e.label)
                .firstOrNull
                ?.icon ??
            Icons.settings_outlined,
      ),
      'Sprawa' => (
        title: 'Sprawy',
        kind: 'errand',
        icon: Icons.topic_outlined,
      ),
      'Zadanie' => (title: 'Zadania', kind: '', icon: Icons.task_alt),
      'Plik' => (
        title: 'Pliki',
        kind: '',
        icon: Icons.description_outlined,
      ),
      'Przepis' => (
        title: 'Przepisy',
        kind: 'ongoing',
        icon: Icons.menu_book_outlined,
      ),
      'Ulubione' => (title: 'Ulubione', kind: 'idea', icon: Icons.star_border),
      'Rozmowa' => (
        title: 'Rozmowy',
        kind: 'ongoing',
        icon: Icons.forum_outlined,
      ),
      final other => (title: other, kind: '', icon: Icons.chevron_right),
    };

/// The buttons of the page shown (A32): the labelled, enabled buttons of
/// [route]'s page outside the list rows (a row's buttons are Tab's, A28 D4)
/// and outside an embedded chat box, each once by its label.
List<PaletteEntry> pageActions(Route<Object?>? route) {
  final context = route is ModalRoute ? route.subtreeContext : null;
  if (context == null) return const [];
  final seen = <String>{};
  final out = <PaletteEntry>[];

  String? labelOf(Element e) {
    String? text;
    void find(Element c) {
      if (text != null) return;
      final w = c.widget;
      if (w is Text && (w.data?.trim().isNotEmpty ?? false)) {
        text = w.data!.trim();
        return;
      }
      c.visitChildElements(find);
    }

    e.visitChildElements(find);
    return text;
  }

  void visit(Element e) {
    final w = e.widget;
    if (w is KeyRow ||
        w.key == const Key('chat-panel') ||
        w.key == const Key('talk-beside')) {
      return;
    }
    String? label;
    VoidCallback? press;
    if (w is ButtonStyleButton && w.onPressed != null) {
      label = labelOf(e);
      press = w.onPressed;
    } else if (w is IconButton && w.onPressed != null) {
      label = w.tooltip;
      press = w.onPressed;
    }
    if (label != null && press != null) {
      // "Odśwież (⌘R)" → "Odśwież": the key is shown by the palette's kind.
      final plain = label.replaceAll(RegExp(r'\s*\(.*\)$'), '').trim();
      if (plain.isNotEmpty && seen.add(plain)) {
        out.add(PaletteEntry(plain, 'Tutaj', press));
      }
      return;
    }
    e.visitChildElements(visit);
  }

  (context as Element).visitChildElements(visit);
  return out;
}

/// ⌘K (A32): one field over the view's actions, the sections, the
/// conversations and everything @ links to (matters, tasks, recipes, files); typing narrows, ↑ ↓ move the
/// highlight, Enter does the highlighted one, Esc closes. [here] are the
/// view's own actions, gathered before the palette covers it.
void showCommandPalette(WidgetRef ref, {List<PaletteEntry> here = const []}) {
  final context = ref.read(rootNavigatorKeyProvider).currentContext;
  if (context == null) return;
  showDialog<VoidCallback>(
    context: context,
    builder: (_) => CommandPalette(here: here),
  ).then((run) => run?.call());
}

class CommandPalette extends ConsumerStatefulWidget {
  const CommandPalette({super.key, this.here = const []});

  final List<PaletteEntry> here;

  @override
  ConsumerState<CommandPalette> createState() => _CommandPaletteState();
}

class _CommandPaletteState extends ConsumerState<CommandPalette> {
  /// Of every row and of a heading, grown with the text; the list scrolls by
  /// them to the highlight.
  double _row = 0;
  double _heading = 0;
  final _scroll = ScrollController();
  String _query = '';
  int _highlight = 0;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  /// Everything the palette finds. The lists are those the sections read
  /// already; one not read yet fills in when it comes.
  List<PaletteEntry> _all() {
    void open(PageRequest request) => requestPage(ref, request);
    final read = ref.watch(mattersProvider).valueOrNull;
    final known = {
      for (final m in [...?read?.proposed, ...?read?.matters]) m.id: m,
    };
    final own = ref.watch(ownMealsProvider).valueOrNull ?? const [];
    // What @ offers, and what only ⌘K has: proposed and closed matters.
    final offers = ref.watch(mentionOffersProvider) ?? const <MentionRef>[];
    Iterable<MentionRef> offered(String kind) =>
        offers.where((t) => t.kind == kind);
    MentionRef ofMatter(MatterSummary m) =>
        MentionRef(MentionRef.matter, m.id, m.title);
    // Each thing once: the same id is the same thing.
    final matters = {
      ...?read?.proposed.map(ofMatter),
      ...offered(MentionRef.matter),
      ...?read?.matters.map(ofMatter),
    };
    final recipes = {
      ...offered(MentionRef.recipe),
      for (final r in own) MentionRef(MentionRef.recipe, r.id, r.name),
    };
    final talks = ref.watch(conversationsProvider).valueOrNull ?? const [];
    final favourites = ref.watch(fileFavouritesProvider);
    final starred = {
      for (final f in favourites)
        if (!f.isDir) f.path,
    };
    return [
      ...widget.here,
      for (final s in DeskSection.values)
        PaletteEntry(s.label, 'Sekcja', () => selectSection(ref, s)),
      PaletteEntry('Ustawienia', 'Sekcja', () => openSettings(ref)),
      for (final t in matters)
        PaletteEntry(
          switch (known[t.id]?.path) {
            null || [] => t.name,
            final path =>
              '${t.name} — ${path.map((p) => p.title).join(' › ')}',
          },
          'Sprawa',
          () => openMention(ref, t),
          line: switch (known[t.id]?.waitingFor) {
            null || '' => '',
            final who => 'czeka na: $who',
          },
        ),
      for (final t in offered(MentionRef.commitment))
        PaletteEntry(t.name, 'Zadanie', () => openMention(ref, t)),
      for (final t in recipes)
        PaletteEntry(t.name, 'Przepis', () {
          final initial = own.where((r) => r.id == t.id).firstOrNull;
          // In Jedzenie, where the recipes live: Back leads to Jedzenie,
          // not to the section the palette was opened over.
          final navigators = ref.read(sectionNavigatorKeysProvider);
          selectSection(ref, DeskSection.jedzenie);
          WidgetsBinding.instance.addPostFrameCallback((_) {
            navigators[DeskSection.jedzenie]?.currentState?.push(
              deskPageRoute<void>(
                RecipePageRequest(t.id, initial: initial),
                (_) => RecipeScreen(id: t.id, initial: initial),
              ),
            );
          });
        }),
      for (final f in favourites)
        PaletteEntry(
          switch (favouriteName(f)) {
            (final name, final folder) => '$name — $folder',
          },
          'Ulubione',
          () => openFavourite(ref, f),
        ),
      for (final c in talks)
        PaletteEntry(
          conversationTitle(c),
          'Rozmowa',
          () => open(ConversationPageRequest(c)),
          line: _day((c.lastEventAt ?? c.createdAt).toLocal()),
        ),
      for (final t in offered(MentionRef.file))
        if (!starred.contains(t.id))
          PaletteEntry(
            t.name,
            'Plik',
            () => openMention(ref, t),
            line: '/${parentTreePath(t.id)}',
          ),
    ];
  }

  String _day(DateTime d) {
    final now = DateTime.now();
    return dayTitle(
      DateTime(d.year, d.month, d.day),
      DateTime(now.year, now.month, now.day),
    );
  }

  static bool _starts(List<PaletteEntry> shown, int i) =>
      i == 0 || shown[i - 1].group != shown[i].group;

  double _height(List<PaletteEntry> shown, int i) =>
      _row + (_starts(shown, i) ? _heading : 0);

  void _move(int delta, List<PaletteEntry> shown) {
    final count = shown.length;
    if (count == 0) return;
    setState(() => _highlight = (_highlight + delta).clamp(0, count - 1));
    // Keep the highlighted row in view.
    if (!_scroll.hasClients) return;
    var top = 0.0;
    for (var i = 0; i < _highlight; i++) {
      top += _height(shown, i);
    }
    final bottom = top + _height(shown, _highlight);
    final view = _scroll.position.viewportDimension;
    final offset = _scroll.offset;
    if (top < offset) {
      _scroll.jumpTo(top);
    } else if (bottom > offset + view) {
      _scroll.jumpTo(bottom - view);
    }
  }

  @override
  Widget build(BuildContext context) {
    final shown = groupPalette(filterPalette(_all(), _query));
    final text = MediaQuery.textScalerOf(context);
    _row = 6 + math.max(52, 12 + text.scale(41));
    _heading = 18 + text.scale(21);
    // A list that filled in under the highlight keeps it on a real row.
    final hi = shown.isEmpty ? 0 : _highlight.clamp(0, shown.length - 1);
    final theme = Theme.of(context);
    void pick(PaletteEntry e) => Navigator.of(context).pop<VoidCallback>(e.run);
    return Dialog(
      key: const Key('command-palette'),
      alignment: const Alignment(0, -0.6),
      child: SizedBox(
        width: 560,
        height: 480,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
              child: CallbackShortcuts(
                bindings: {
                  const SingleActivator(LogicalKeyboardKey.arrowDown): () =>
                      _move(1, shown),
                  const SingleActivator(LogicalKeyboardKey.arrowUp): () =>
                      _move(-1, shown),
                  const SingleActivator(LogicalKeyboardKey.enter): () {
                    if (shown.isNotEmpty) pick(shown[hi]);
                  },
                },
                child: TextField(
                  key: const Key('command-palette-field'),
                  autofocus: true,
                  decoration: const InputDecoration(
                    prefixIcon: Icon(Icons.search),
                    hintText: 'Sekcja, akcja, sprawa, zadanie, przepis, plik…',
                  ),
                  onChanged: (q) => setState(() {
                    _query = q;
                    _highlight = 0;
                    if (_scroll.hasClients) _scroll.jumpTo(0);
                  }),
                ),
              ),
            ),
            Expanded(
              child: shown.isEmpty
                  ? const Center(child: Text('Nic nie pasuje.'))
                  : ListView.builder(
                      controller: _scroll,
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                      itemExtentBuilder: (i, _) =>
                          i < shown.length ? _height(shown, i) : null,
                      itemCount: shown.length,
                      itemBuilder: (_, i) {
                        final e = shown[i];
                        final look = _look(e);
                        final row = Semantics(
                          selected: i == hi,
                          button: true,
                          child: Container(
                            height: _row - 6,
                            margin: const EdgeInsets.only(bottom: 6),
                            foregroundDecoration: i == hi
                                ? BoxDecoration(
                                    border: Border.all(
                                      color: theme.colorScheme.primary,
                                      width: 2,
                                    ),
                                    borderRadius: BorderRadius.circular(8),
                                  )
                                : null,
                            child: SignalRow(
                              key: Key('palette-$i'),
                              title: e.label,
                              titleLines: 1,
                              kind: look.kind,
                              icon: look.icon,
                              subtitle: e.line.isEmpty
                                  ? null
                                  : Text(
                                      e.line,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                              when: [
                                if (e.keys.isNotEmpty) e.keys,
                                if (i == hi) '↵',
                              ].join('  '),
                              onTap: () => pick(e),
                            ),
                          ),
                        );
                        if (!_starts(shown, i)) return row;
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            SizedBox(
                              height: _heading,
                              child: GroupHeading(look.title),
                            ),
                            row,
                          ],
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
