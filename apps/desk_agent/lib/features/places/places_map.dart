import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:pa_core/features/places/domain/place.dart';

import 'package:desk_agent/features/common/signals.dart';
import 'package:desk_agent/features/common/store_kinds.dart';
import 'package:desk_agent/features/places/place_editor.dart';

/// Poland, as the web's map opens when there is nothing to fit.
const placesMapHome = LatLng(52.07, 19.48);

/// The place in the form: a colour that stands out on OpenStreetMap's light
/// tiles in either theme (A16 D3).
const draftColor = Color(0xFFE65100);

/// The icon and the colour of a saved place, on the map and in the list
/// (Z13): of its first kind of shop, or home's; plain for any other.
({IconData icon, Color color}) placeLook(BuildContext context, Place p) {
  final type = p.storeTypes.firstOrNull;
  if (type != null) return storeLook(context, type);
  final home = p.tags.any(
    (t) => const {'home', 'dom'}.contains(t.toLowerCase()),
  );
  return (
    icon: home ? Icons.home_outlined : Icons.place_outlined,
    color: home
        ? kindColor(context, 'ongoing')
        : Theme.of(context).colorScheme.primary,
  );
}

/// From this zoom a saved place is named on the map; below it, where the
/// names would pile up, it is a dot (A16 D3).
const placesLabelZoom = 14.0;

/// The map of places: OpenStreetMap's tiles under the saved places' circles
/// and the place in the form. Like the web's Leaflet map, OpenStreetMap sees
/// the area looked at, never a position of the owner's.
class PlacesMap extends StatelessWidget {
  const PlacesMap({
    super.key,
    required this.controller,
    required this.places,
    required this.draft,
    required this.onTap,
    required this.showTiles,
    this.onReady,
  });

  final MapController controller;
  final List<Place> places;
  final PlaceDraft? draft;
  final void Function(LatLng point) onTap;

  /// Off in widget tests, which have no network.
  final bool showTiles;

  /// The controller may be used from here on.
  final VoidCallback? onReady;

  @override
  Widget build(BuildContext context) {
    final d = draft;
    final dLat = d?.latitude;
    final dLon = d?.longitude;
    final draftPoint =
        dLat != null && dLon != null ? LatLng(dLat, dLon) : null;
    final saved = [
      for (final p in places)
        if (p.id != d?.id) p,
    ];
    final points = [for (final p in places) LatLng(p.latitude, p.longitude)];

    return FlutterMap(
      mapController: controller,
      options: MapOptions(
        initialCenter: placesMapHome,
        initialZoom: 6,
        initialCameraFit: points.isEmpty
            ? null
            : CameraFit.coordinates(
                coordinates: points,
                padding: const EdgeInsets.all(48),
                maxZoom: 16,
              ),
        onTap: (_, point) => onTap(point),
        onMapReady: onReady,
      ),
      children: [
        if (showTiles)
          TileLayer(
            urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
            userAgentPackageName: 'casa.jarco.deskAgent',
            maxZoom: 19,
          ),
        CircleLayer(
          circles: [
            for (final p in saved)
              CircleMarker(
                point: LatLng(p.latitude, p.longitude),
                radius: p.radiusM.toDouble(),
                useRadiusInMeter: true,
                color: placeLook(context, p).color.withValues(alpha: 0.15),
                borderColor: placeLook(context, p).color,
                borderStrokeWidth: 2,
              ),
            if (draftPoint != null)
              CircleMarker(
                point: draftPoint,
                radius: (d!.radiusM ?? Place.defaultRadiusM).toDouble(),
                useRadiusInMeter: true,
                color: draftColor.withValues(alpha: 0.18),
                borderColor: draftColor,
                borderStrokeWidth: 3,
              ),
          ],
        ),
        _SavedMarks(places: saved),
        if (draftPoint != null)
          MarkerLayer(
            markers: [
              Marker(
                key: const Key('place-draft-pin'),
                point: draftPoint,
                width: 44,
                height: 44,
                alignment: Alignment.topCenter,
                child: const IgnorePointer(child: _DraftPin()),
              ),
            ],
          ),
        SimpleAttributionLayer.singleLink(
          text: '© OpenStreetMap contributors',
        ),
      ],
    );
  }
}

/// The saved places' marks: names from [placesLabelZoom], dots below it.
class _SavedMarks extends StatelessWidget {
  const _SavedMarks({required this.places});

  final List<Place> places;

  @override
  Widget build(BuildContext context) {
    final labels = MapCamera.of(context).zoom >= placesLabelZoom;
    return MarkerLayer(
      markers: [
        for (final p in places)
          labels
              ? Marker(
                  point: LatLng(p.latitude, p.longitude),
                  width: 160,
                  height: 22,
                  alignment: Alignment.topCenter,
                  child: IgnorePointer(child: _Label(text: p.name)),
                )
              : Marker(
                  key: Key('place-dot-${p.id}'),
                  point: LatLng(p.latitude, p.longitude),
                  width: 12,
                  height: 12,
                  child: IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: placeLook(context, p).color,
                        shape: BoxShape.circle,
                        border: Border.all(color: Colors.white, width: 2),
                      ),
                    ),
                  ),
                ),
      ],
    );
  }
}

class _DraftPin extends StatelessWidget {
  const _DraftPin();

  @override
  Widget build(BuildContext context) {
    return const Stack(
      alignment: Alignment.center,
      children: [
        Icon(Icons.location_pin, size: 44, color: Colors.white),
        Icon(Icons.location_pin, size: 38, color: draftColor),
      ],
    );
  }
}

class _Label extends StatelessWidget {
  const _Label({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
        decoration: BoxDecoration(
          color: theme.colorScheme.surface.withValues(alpha: 0.85),
          borderRadius: BorderRadius.circular(4),
        ),
        child: Text(
          text,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.labelSmall,
        ),
      ),
    );
  }
}
