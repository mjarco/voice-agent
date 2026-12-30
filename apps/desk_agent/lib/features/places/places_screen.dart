import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import 'package:pa_core/features/places/domain/place.dart';

import 'package:desk_agent/core/shortcuts/shortcut_scope.dart';
import 'package:desk_agent/config/desk_config_provider.dart';
import 'package:desk_agent/features/common/section_view.dart';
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

  @override
  void dispose() {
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
    ref.read(placeEditorProvider.notifier).startNew(c.latitude, c.longitude);
  }

  void _open(Place p) {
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
    _moveMap(f.latitude, f.longitude, 17);
    ref.read(placeEditorProvider.notifier).startNew(
          f.latitude,
          f.longitude,
          name: f.name,
          storeTypes: osmStoreTypes(f, data.storeTypes),
        );
  }

  void _onLink(LinkedPoint p) {
    _moveMap(p.latitude, p.longitude, 17);
    ref
        .read(placeEditorProvider.notifier)
        .startNew(p.latitude, p.longitude, name: p.name);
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
            TextButton.icon(
              key: const Key('places-new'),
              onPressed: places.hasValue ? _newAtCentre : null,
              icon: const Icon(Icons.add_location_alt_outlined),
              label: const Text('Nowe'),
            ),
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
            data: (data) => Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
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
                        child: _MapHint(armed: ref.watch(
                            placeEditorProvider.select((s) => s.moveArmed))),
                      ),
                    ],
                  ),
                ),
                const VerticalDivider(width: 1),
                SizedBox(
                  width: 380,
                  child: editing == null
                      ? _PlacesList(data: data, onOpen: _open)
                      : PlaceForm(storeTypes: data.storeTypes),
                ),
              ],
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
  const _PlacesList({required this.data, required this.onOpen});

  final PlacesData data;
  final void Function(Place) onOpen;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (data.places.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.place_outlined,
                size: 40, color: theme.colorScheme.outline),
            const SizedBox(height: 12),
            Text('Brak miejsc.', style: theme.textTheme.bodyLarge),
          ],
        ),
      );
    }
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
      children: [
        // The list keys (A24 D4): Enter opens the place's form. No ⌘⌫: a
        // place is removed in its form, after a question.
        for (final (i, p) in data.places.indexed)
          KeyRow(
            index: i,
            id: p.id,
            onOpen: () => onOpen(p),
            onEdit: () => onOpen(p),
            child: _PlaceCard(place: p, data: data, onOpen: () => onOpen(p)),
          ),
      ],
    );
  }
}

class _PlaceCard extends StatelessWidget {
  const _PlaceCard({
    required this.place,
    required this.data,
    required this.onOpen,
  });

  final Place place;
  final PlacesData data;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final chips = <String>[
      ...place.tags,
      ...place.storeTypes.map(data.storeLabel),
    ];
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        key: Key('place-row-${place.id}'),
        onTap: onOpen,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.place_outlined, color: theme.colorScheme.primary),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(place.name, style: theme.textTheme.titleMedium),
                    const SizedBox(height: 2),
                    Text('promień ${place.radiusM} m',
                        style: theme.textTheme.bodySmall
                            ?.copyWith(color: theme.colorScheme.outline)),
                    if (chips.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        children: [for (final c in chips) _Chip(label: c)],
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip({required this.label});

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
      child: Text(label,
          style: Theme.of(context)
              .textTheme
              .labelSmall
              ?.copyWith(color: scheme.onSecondaryContainer)),
    );
  }
}
