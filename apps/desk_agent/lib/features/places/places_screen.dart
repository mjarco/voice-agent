import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import 'package:pa_core/features/places/domain/place.dart';

import 'package:desk_agent/core/navigation.dart';
import 'package:desk_agent/core/shortcuts/shortcut_scope.dart';
import 'package:desk_agent/config/desk_config_provider.dart';
import 'package:desk_agent/features/common/section_view.dart';
import 'package:desk_agent/features/common/signals.dart';
import 'package:desk_agent/features/places/place_editor.dart';
import 'package:desk_agent/features/places/place_form.dart';
import 'package:desk_agent/features/places/place_search.dart';
import 'package:desk_agent/features/places/place_search_bar.dart';
import 'package:desk_agent/features/places/places_map.dart';
import 'package:desk_agent/features/places/places_providers.dart';

/// Miejsca — the owner's saved places on a map, with a side panel that lists
/// them or holds the form of one (A16 D1). A click on the map adds a place
/// there; a click inside a saved place's circle opens it. The search box over
/// the map finds an address or a store (A16 D2).
class PlacesScreen extends ConsumerStatefulWidget {
  const PlacesScreen({super.key, this.onOpenSettings});

  final VoidCallback? onOpenSettings;

  @override
  ConsumerState<PlacesScreen> createState() => _PlacesScreenState();
}

class _PlacesScreenState extends ConsumerState<PlacesScreen> {
  final _map = MapController();
  bool _mapReady = false;

  late final StateController<Map<Object, String>> _unsaved;
  String? _marked;

  @override
  void initState() {
    super.initState();
    _unsaved = ref.read(unsavedEditsProvider.notifier);
    // Leaving the section or closing the tab stops at what is typed.
    ref.listenManual(placeEditorProvider, (_, next) {
      final d = next.draft;
      final name = d == null || !d.isDirty
          ? null
          : d.name.trim().isEmpty
          ? 'nowe miejsce'
          : d.name.trim();
      if (name == _marked) return;
      _marked = name;
      markUnsaved(_unsaved, this, name);
    });
  }

  @override
  void dispose() {
    if (_marked != null) {
      Future.microtask(() => markUnsaved(_unsaved, this, null));
    }
    _map.dispose();
    super.dispose();
  }

  void _onMapTap(LatLng point, PlacesData data) {
    final editor = ref.read(placeEditorProvider.notifier);
    final state = ref.read(placeEditorProvider);
    final d = state.draft;
    if (d != null && (d.isNew || state.moveArmed)) {
      editor.moveTo(point.latitude, point.longitude);
      return;
    }
    // A saved place moves only after "Przesuń", so a stray click cannot
    // shift it.
    if (d != null) return;
    final hit = Place.containing(
      data.places,
      PlaceReading(
        latitude: point.latitude,
        longitude: point.longitude,
        accuracyM: null,
        age: Duration.zero,
      ),
    );
    if (hit != null) {
      editor.edit(hit);
    } else {
      editor.startNew(point.latitude, point.longitude);
    }
  }

  void _newAtCentre() {
    final c = _mapReady ? _map.camera.center : placesMapHome;
    _startNew(c.latitude, c.longitude);
  }

  /// A new place in the form, once what is typed there may go; with [show]
  /// the map goes there too.
  Future<void> _startNew(
    double latitude,
    double longitude, {
    String name = '',
    List<String> storeTypes = const [],
    bool show = false,
  }) async {
    if (ref.read(placeEditorProvider).saving) return;
    if (!await _mayLeave() || !mounted) return;
    if (show) _moveMap(latitude, longitude, 17);
    ref
        .read(placeEditorProvider.notifier)
        .startNew(latitude, longitude, name: name, storeTypes: storeTypes);
  }

  /// Whether what is typed in the form may go; asked when something is. The
  /// list stands beside the form (Z13), so a click there could take it away.
  Future<bool> _mayLeave() async {
    final d = ref.read(placeEditorProvider).draft;
    if (d == null || !d.isDirty) return true;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Porzucić zmiany?'),
        content: Text(
          d.name.trim().isEmpty
              ? 'Nowe miejsce nie jest zapisane.'
              : '„${d.name.trim()}” ma niezapisane zmiany.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Wróć'),
          ),
          FilledButton(
            key: const Key('place-leave-confirm'),
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Porzuć'),
          ),
        ],
      ),
    );
    return ok ?? false;
  }

  Future<void> _open(Place p) async {
    final state = ref.read(placeEditorProvider);
    if (state.saving || state.draft?.id == p.id) return;
    if (!await _mayLeave() || !mounted) return;
    ref.read(placeEditorProvider.notifier).edit(p);
    if (_mapReady) {
      final z = _map.camera.zoom;
      _map.move(LatLng(p.latitude, p.longitude), z < 15 ? 16 : z);
    }
  }

  List<double>? _viewbox() {
    if (!_mapReady) return null;
    final b = _map.camera.visibleBounds;
    return [b.west, b.north, b.east, b.south];
  }

  void _moveMap(double lat, double lon, double zoom) {
    if (_mapReady) _map.move(LatLng(lat, lon), zoom);
  }

  /// A found store opens a new place, named and typed from OpenStreetMap; a
  /// town or a street only moves the map (A16 D2, the web's rule).
  void _onFound(FoundPlace f, PlacesData data) {
    if (!f.isStore) {
      _moveMap(f.latitude, f.longitude, f.isArea ? 14 : 17);
      return;
    }
    _startNew(
      f.latitude,
      f.longitude,
      name: f.name,
      storeTypes: osmStoreTypes(f, data.storeTypes),
      show: true,
    );
  }

  void _onLink(LinkedPoint p) =>
      _startNew(p.latitude, p.longitude, name: p.name, show: true);

  /// The list, and the form of the open place under it (Z13); in a low or a
  /// narrow window the form in the list's place.
  Widget _side(PlacesData data, PlaceDraft? editing) {
    final toBuy = ref.watch(placesToBuyProvider).valueOrNull ?? const [];
    Widget list() => _PlacesList(
      data: data,
      toBuy: toBuy,
      openId: editing?.id,
      onOpen: _open,
    );
    if (editing == null) return list();
    final original = editing.original;
    return LayoutBuilder(
      builder: (context, box) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (box.maxHeight >= 560 &&
              data.places.isNotEmpty &&
              MediaQuery.sizeOf(context).width >= 1000)
            ConstrainedBox(
              constraints: BoxConstraints(maxHeight: box.maxHeight * 0.34),
              // The gap goes with the list: none above the form alone.
              child: Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: list(),
              ),
            ),
          Expanded(
            // The same place in the tree with or without the list, so what
            // has the focus keeps it.
            key: const ValueKey('place-form'),
            child: SignalCard(
              color: original == null
                  ? Theme.of(context).colorScheme.primary
                  : placeLook(context, original).color,
              margin: EdgeInsets.zero,
              padding: EdgeInsets.zero,
              child: PlaceForm(storeTypes: data.storeTypes),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final configured = ref.watch(deskConfigProvider).isConfigured;
    if (!configured) {
      return NotConnected(onOpenSettings: widget.onOpenSettings);
    }

    final places = ref.watch(placesProvider);
    final editing = ref.watch(placeEditorProvider.select((s) => s.draft));
    // ⌘N a new place at the map's centre, ⌘R read again (A24 D3); ⌘L is
    // the search box's own.
    return ShortcutScope(
      newLabel: 'Nowe miejsce na środku mapy',
      onNew: places.hasValue ? _newAtCentre : null,
      onRefresh: () => ref.invalidate(placesProvider),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionHeader(
            title: 'Miejsca',
            onRefresh: () => ref.invalidate(placesProvider),
            busy: places.isLoading,
            actions: [
              FilledButton.icon(
                key: const Key('places-new'),
                onPressed: places.hasValue ? _newAtCentre : null,
                icon: const Icon(Icons.add_location_alt_outlined, size: 18),
                label: const Text('Nowe'),
              ),
              const SizedBox(width: 8),
            ],
          ),
          const Divider(height: 1),
          Expanded(
            child: places.when(
              skipLoadingOnRefresh: true,
              skipLoadingOnReload: true,
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (e, _) => SectionError(
                message: '$e',
                onRetry: () => ref.invalidate(placesProvider),
              ),
              data: (data) => Padding(
                padding: const EdgeInsets.fromLTRB(24, 16, 24, 16),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(12),
                        child: Stack(
                          children: [
                            Positioned.fill(
                              child: PlacesMap(
                                controller: _map,
                                places: data.places,
                                draft: editing,
                                showTiles: ref.watch(placesMapTilesProvider),
                                onReady: () => _mapReady = true,
                                onTap: (p) => _onMapTap(p, data),
                              ),
                            ),
                            Positioned(
                              left: 12,
                              top: 12,
                              width: 440,
                              child: PlaceSearchBar(
                                viewbox: _viewbox,
                                onFound: (f) => _onFound(f, data),
                                onLink: _onLink,
                              ),
                            ),
                            Positioned(
                              left: 12,
                              bottom: 12,
                              child: _MapHint(
                                armed: ref.watch(
                                  placeEditorProvider.select(
                                    (s) => s.moveArmed,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 16),
                    SizedBox(width: 380, child: _side(data, editing)),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _MapHint extends StatelessWidget {
  const _MapHint({required this.armed});

  final bool armed;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return IgnorePointer(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: theme.colorScheme.surface.withValues(alpha: 0.9),
          borderRadius: BorderRadius.circular(6),
        ),
        child: Text(
          armed
              ? 'Kliknij mapę tam, gdzie miejsce ma stać.'
              : 'Kliknij mapę, by dodać miejsce; kliknij koło, by je zmienić.',
          style: theme.textTheme.bodySmall,
        ),
      ),
    );
  }
}

class _PlacesList extends StatelessWidget {
  const _PlacesList({
    required this.data,
    required this.toBuy,
    required this.openId,
    required this.onOpen,
  });

  final PlacesData data;
  final List<List<String>> toBuy;

  /// The place in the form under the list.
  final String? openId;
  final void Function(Place) onOpen;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (data.places.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.place_outlined,
              size: 40,
              color: theme.colorScheme.outline,
            ),
            const SizedBox(height: 12),
            Text('Brak miejsc.', style: theme.textTheme.bodyLarge),
          ],
        ),
      );
    }
    return ListView(
      shrinkWrap: openId != null,
      children: [
        // The list keys (A24 D4): Enter opens the place's form. No ⌘⌫: a
        // place is removed in its form, after a question.
        for (final (i, p) in data.places.indexed)
          KeyRow(
            index: i,
            id: p.id,
            onOpen: () => onOpen(p),
            onEdit: () => onOpen(p),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(2, 2, 2, 4),
              child: _PlaceRow(
                place: p,
                data: data,
                toBuy: thingsToBuyAt(p, toBuy),
                open: p.id == openId,
                onOpen: () => onOpen(p),
              ),
            ),
          ),
      ],
    );
  }
}

class _PlaceRow extends StatefulWidget {
  const _PlaceRow({
    required this.place,
    required this.data,
    required this.toBuy,
    required this.open,
    required this.onOpen,
  });

  final Place place;
  final PlacesData data;

  /// Things on the shopping list the place sells.
  final int toBuy;

  /// Its form is open.
  final bool open;
  final VoidCallback onOpen;

  @override
  State<_PlaceRow> createState() => _PlaceRowState();
}

class _PlaceRowState extends State<_PlaceRow> {
  @override
  void initState() {
    super.initState();
    if (widget.open) _show();
  }

  @override
  void didUpdateWidget(_PlaceRow old) {
    super.didUpdateWidget(old);
    if (widget.open && !old.open) _show();
  }

  /// The list is lower while a form is open: the open place in sight.
  void _show() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (mounted) Scrollable.ensureVisible(context, alignment: 0.5);
  });

  @override
  Widget build(BuildContext context) {
    final p = widget.place;
    final look = placeLook(context, p);
    final n = widget.toBuy;
    return Semantics(
      selected: widget.open,
      child: Container(
        foregroundDecoration: widget.open
            ? BoxDecoration(
                border: Border.all(color: look.color),
                borderRadius: BorderRadius.circular(8),
              )
            : null,
        child: SignalRow(
          key: Key('place-row-${p.id}'),
          color: look.color,
          icon: look.icon,
          title: p.name,
          subtitle: Wrap(
            spacing: 8,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text('promień ${p.radiusM} m'),
              if (n > 0)
                Text(
                  n == 1 ? '1 rzecz na liście' : '$n rzeczy na liście',
                  key: Key('place-to-buy-${p.id}'),
                ),
              for (final c in [
                ...p.tags,
                ...p.storeTypes.map(widget.data.storeLabel),
              ])
                SignalChip(c),
            ],
          ),
          onTap: widget.onOpen,
        ),
      ),
    );
  }
}
