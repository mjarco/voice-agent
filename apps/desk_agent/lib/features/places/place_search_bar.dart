import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:desk_agent/core/shortcuts/shortcut_scope.dart';
import 'package:desk_agent/features/places/place_search.dart';

/// The search box over the map: an address or a store's name searched on
/// Enter, or a pasted Google Maps link / "lat, lon" read without a search.
class PlaceSearchBar extends ConsumerStatefulWidget {
  const PlaceSearchBar({
    super.key,
    required this.viewbox,
    required this.onFound,
    required this.onLink,
  });

  /// The map's view (west, north, east, south), or null before it is ready.
  final List<double>? Function() viewbox;
  final void Function(FoundPlace) onFound;
  final void Function(LinkedPoint) onLink;

  @override
  ConsumerState<PlaceSearchBar> createState() => _PlaceSearchBarState();
}

class _PlaceSearchBarState extends ConsumerState<PlaceSearchBar> {
  final _q = TextEditingController();
  final _focus = FocusNode();

  @override
  void dispose() {
    _q.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _submit(String text) {
    final search = ref.read(placeSearchControllerProvider.notifier);
    final link = placeFromLink(text);
    if (link != null) {
      search.clear();
      widget.onLink(link);
      return;
    }
    if (RegExp(r'^https?://(maps\.app\.goo\.gl|goo\.gl)/', caseSensitive: false)
        .hasMatch(text.trim())) {
      search.say('Krótkiego linku nie da się tu odczytać. Otwórz go i wklej '
          'pełny adres z paska przeglądarki.');
      return;
    }
    search.run(text, viewbox: widget.viewbox());
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(placeSearchControllerProvider);
    final theme = Theme.of(context);
    // ⌘L puts the cursor here (A24 D3).
    return ShortcutScope(
      onFocusField: _focus.requestFocus,
      child: Material(
      elevation: 3,
      borderRadius: BorderRadius.circular(8),
      color: theme.colorScheme.surface,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            key: const Key('places-search'),
            controller: _q,
            focusNode: _focus,
            textInputAction: TextInputAction.search,
            decoration: InputDecoration(
              hintText: 'Szukaj adresu lub sklepu (Enter), albo wklej link',
              prefixIcon: const Icon(Icons.search),
              border: InputBorder.none,
              suffixIcon: _q.text.isEmpty && state.results.isEmpty
                  ? null
                  : IconButton(
                      key: const Key('places-search-clear'),
                      tooltip: 'Wyczyść',
                      icon: const Icon(Icons.close),
                      onPressed: () {
                        _q.clear();
                        ref.read(placeSearchControllerProvider.notifier).clear();
                        setState(() {});
                      },
                    ),
            ),
            onChanged: (_) => setState(() {}),
            onSubmitted: _submit,
          ),
          if (state.message != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              child: Text(
                state.message!,
                key: const Key('places-search-message'),
                style: theme.textTheme.bodySmall,
              ),
            ),
          if (state.results.isNotEmpty)
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 320),
              child: ListView(
                shrinkWrap: true,
                padding: EdgeInsets.zero,
                children: [
                  for (final (i, r) in state.results.indexed)
                    ListTile(
                      key: Key('places-result-$i'),
                      dense: true,
                      leading: Icon(r.isStore
                          ? Icons.storefront_outlined
                          : Icons.map_outlined),
                      title: Text(r.name,
                          maxLines: 1, overflow: TextOverflow.ellipsis),
                      subtitle: Text(r.displayName,
                          maxLines: 2, overflow: TextOverflow.ellipsis),
                      onTap: () {
                        ref
                            .read(placeSearchControllerProvider.notifier)
                            .clear();
                        widget.onFound(r);
                      },
                    ),
                ],
              ),
            ),
        ],
      ),
      ),
    );
  }
}
