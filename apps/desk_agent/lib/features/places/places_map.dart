import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:pa_core/features/places/domain/place.dart';

import 'package:desk_agent/features/places/place_editor.dart';

/// Poland, as the web's map opens when there is nothing to fit.
const placesMapHome = LatLng(52.07, 19.48);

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
    final scheme = Theme.of(context).colorScheme;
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
                color: scheme.primary.withValues(alpha: 0.15),
                borderColor: scheme.primary,
                borderStrokeWidth: 2,
              ),
            if (draftPoint != null)
              CircleMarker(
                point: draftPoint,
                radius: (d!.radiusM ?? Place.defaultRadiusM).toDouble(),
                useRadiusInMeter: true,
                color: scheme.tertiary.withValues(alpha: 0.2),
                borderColor: scheme.tertiary,
                borderStrokeWidth: 3,
              ),
          ],
        ),
        MarkerLayer(
          markers: [
            for (final p in saved)
              Marker(
                point: LatLng(p.latitude, p.longitude),
                width: 160,
                height: 22,
                alignment: Alignment.topCenter,
                child: IgnorePointer(child: _Label(text: p.name)),
              ),
            if (draftPoint != null)
              Marker(
                key: const Key('place-draft-pin'),
                point: draftPoint,
                width: 36,
                height: 36,
                alignment: Alignment.topCenter,
                child: IgnorePointer(
                  child: Icon(Icons.location_pin,
                      size: 36, color: scheme.tertiary),
                ),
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
