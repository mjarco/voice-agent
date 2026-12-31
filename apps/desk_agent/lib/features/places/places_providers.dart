import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pa_core/features/places/data/api_places_repository.dart';
import 'package:pa_core/features/places/domain/place.dart';
import 'package:pa_core/features/places/domain/places_ports.dart';
import 'package:pa_core/features/shopping/data/api_shopping_repository.dart';
import 'package:pa_core/features/shopping/domain/shopping_state.dart';

import 'package:desk_agent/core/changes/pa_changes_provider.dart';
import 'package:desk_agent/core/api_client_provider.dart';

final placesRepositoryProvider = Provider<PlacesRepository>((ref) {
  return ApiPlacesRepository(ref.watch(apiClientProvider));
});

/// The owner's places with the store-type catalogue that labels them.
class PlacesData {
  const PlacesData({required this.places, required this.storeTypes});
  final List<Place> places;
  final List<PlaceStoreType> storeTypes;

  /// The label of store-type [id], or [id] when the catalogue lacks it.
  String storeLabel(String id) {
    for (final t in storeTypes) {
      if (t.id == id) return t.label;
    }
    return id;
  }
}

/// The owner's places, read from personal-agent (`GET /places`), with the
/// store-type catalogue that labels them. Refetched on refresh, after a save
/// or a delete (A16), and whenever the client changes.
final placesProvider = FutureProvider.autoDispose<PlacesData>((ref) async {
  watchAreas(ref, [PaArea.places]);
  final repo = ref.watch(placesRepositoryProvider);
  final places = await repo.fetchPlaces();
  final storeTypes = await repo.fetchStoreTypes();
  return PlacesData(places: places, storeTypes: storeTypes);
});

/// Whether the map draws OpenStreetMap's tiles; widget tests turn it off,
/// having no network.
final placesMapTilesProvider = Provider<bool>((ref) => true);

/// The clock a saved place is stamped with (`created_at`, `updated_at`).
final placesClockProvider = Provider<DateTime Function()>((ref) => DateTime.now);

/// The kinds of shop of each thing to buy, read from the shopping list
/// (`GET /shopping/items`); a thing of no kind is left out, as no place says
/// it sells it.
final placesToBuyProvider = FutureProvider.autoDispose<List<List<String>>>((
  ref,
) async {
  watchAreas(ref, [PaArea.shopping]);
  final items = await ApiShoppingRepository(
    ref.watch(apiClientProvider),
  ).fetchItems(ShoppingView.toBuy);
  return [
    for (final i in items)
      if (i.storeTypes.isNotEmpty) i.storeTypes,
  ];
});

/// How many things of the list [place] sells, each counted once.
int thingsToBuyAt(Place place, List<List<String>> toBuy) =>
    toBuy.where((types) => types.any(place.storeTypes.contains)).length;
