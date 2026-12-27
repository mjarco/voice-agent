import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:desk_agent/app/desk_keys.dart' show openSettings;
import 'package:desk_agent/core/file_favourites.dart';
import 'package:desk_agent/core/navigation.dart';
import 'package:desk_agent/core/page_request.dart';
import 'package:desk_agent/core/shortcuts/shortcut_scope.dart';
import 'package:desk_agent/features/conversations/conversations_providers.dart';
import 'package:desk_agent/features/diet/diet_providers.dart';
import 'package:desk_agent/features/diet/recipes_screen.dart';
import 'package:desk_agent/features/files/favourites_panel.dart';
import 'package:desk_agent/features/matters/matters_providers.dart';

/// One line of the palette: what it is called, what kind of thing it is,
/// and what Enter does.
@immutable
class PaletteEntry {
  const PaletteEntry(this.label, this.kind, this.run);

  final String label;

  /// "Tutaj", "Sekcja", "Sprawa", "Przepis", "Rozmowa".
  final String kind;
  final VoidCallback run;
}

/// Polish letters folded to plain ones and the case dropped, so "dzis"
/// finds "Dziś" and "zolc" finds "żółć".
String foldForSearch(String text) {
  const from = 'ąćęłńóśźżĄĆĘŁŃÓŚŹŻ';
  const to = 'acelnoszzACELNOSZZ';
  final out = StringBuffer();
  for (final ch in text.split('')) {
    final i = from.indexOf(ch);
    out.write(i < 0 ? ch : to[i]);
  }
  return out.toString().toLowerCase();
}

/// The entries whose label holds every word of [query], those starting
/// with it first; the order of [all] is kept otherwise.
List<PaletteEntry> filterPalette(List<PaletteEntry> all, String query) {
  final words = foldForSearch(query).split(RegExp(r'\s+'))
    ..removeWhere((w) => w.isEmpty);
  if (words.isEmpty) return all;
  final hits = [
    for (final e in all)
      if (words.every(foldForSearch(e.label).contains)) e,
  ];
  final first = words.first;
  return [
    ...hits.where((e) => foldForSearch(e.label).startsWith(first)),
    ...hits.where((e) => !foldForSearch(e.label).startsWith(first)),
  ];
}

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
    if (w is KeyRow || w.key == const Key('chat-panel')) return;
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

/// ⌘K (A32): one field over the view's actions, the sections, the matters,
/// the recipes and the conversations; typing narrows, ↑ ↓ move the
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
  static const _rowHeight = 44.0;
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
    final matters = ref.watch(mattersProvider).valueOrNull;
    final recipes = ref.watch(ownMealsProvider).valueOrNull ?? const [];
    final talks = ref.watch(conversationsProvider).valueOrNull ?? const [];
    final favourites = ref.watch(fileFavouritesProvider);
    return [
      ...widget.here,
      for (final s in DeskSection.values)
        PaletteEntry(s.label, 'Sekcja', () => selectSection(ref, s)),
      PaletteEntry('Ustawienia', 'Sekcja', () => openSettings(ref)),
      if (matters != null)
        for (final m in [...matters.proposed, ...matters.matters])
          PaletteEntry(
            m.path.isEmpty
                ? m.title
                : '${m.title} — ${m.path.map((p) => p.title).join(' › ')}',
            'Sprawa',
            () => open(MatterPageRequest(m.id)),
          ),
      for (final r in recipes)
        PaletteEntry(r.name, 'Przepis', () {
          // In Jedzenie, where the recipes live: Back leads to Jedzenie,
          // not to the section the palette was opened over.
          final navigators = ref.read(sectionNavigatorKeysProvider);
          selectSection(ref, DeskSection.jedzenie);
          WidgetsBinding.instance.addPostFrameCallback((_) {
            navigators[DeskSection.jedzenie]?.currentState?.push(
              deskPageRoute<void>(
                RecipePageRequest(r.id, initial: r),
                (_) => RecipeScreen(id: r.id, initial: r),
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
        ),
    ];
  }

  void _move(int delta, int count) {
    if (count == 0) return;
    setState(() => _highlight = (_highlight + delta).clamp(0, count - 1));
    // Keep the highlighted row in view.
    if (!_scroll.hasClients) return;
    final top = _highlight * _rowHeight;
    final view = _scroll.position.viewportDimension;
    final offset = _scroll.offset;
    if (top < offset) {
      _scroll.jumpTo(top);
    } else if (top + _rowHeight > offset + view) {
      _scroll.jumpTo(top + _rowHeight - view);
    }
  }

  @override
  Widget build(BuildContext context) {
    final shown = filterPalette(_all(), _query);
    // A list that filled in under the highlight keeps it on a real row.
    final hi = shown.isEmpty ? 0 : _highlight.clamp(0, shown.length - 1);
    final theme = Theme.of(context);
    void pick(PaletteEntry e) => Navigator.of(context).pop<VoidCallback>(e.run);
    return Dialog(
      key: const Key('command-palette'),
      alignment: const Alignment(0, -0.6),
      child: SizedBox(
        width: 560,
        height: 420,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
              child: CallbackShortcuts(
                bindings: {
                  const SingleActivator(LogicalKeyboardKey.arrowDown): () =>
                      _move(1, shown.length),
                  const SingleActivator(LogicalKeyboardKey.arrowUp): () =>
                      _move(-1, shown.length),
                  const SingleActivator(LogicalKeyboardKey.enter): () {
                    if (shown.isNotEmpty) pick(shown[hi]);
                  },
                },
                child: TextField(
                  key: const Key('command-palette-field'),
                  autofocus: true,
                  decoration: const InputDecoration(
                    prefixIcon: Icon(Icons.search),
                    hintText: 'Sekcja, akcja, sprawa, przepis, rozmowa…',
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
                      itemExtent: _rowHeight,
                      itemCount: shown.length,
                      itemBuilder: (_, i) {
                        final e = shown[i];
                        return ListTile(
                          key: Key('palette-$i'),
                          dense: true,
                          selected: i == hi,
                          selectedTileColor: theme.colorScheme.primaryContainer,
                          title: Text(
                            e.label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          trailing: Text(
                            e.kind,
                            style: theme.textTheme.labelSmall,
                          ),
                          onTap: () => pick(e),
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
