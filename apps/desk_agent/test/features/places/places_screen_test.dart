import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pa_core/features/places/domain/place.dart';
import 'package:pa_core/features/places/domain/places_ports.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:desk_agent/config/desk_config_provider.dart';
import 'package:desk_agent/config/desk_config_service.dart';
import 'package:desk_agent/config/token_store.dart';
import 'package:desk_agent/features/places/places_providers.dart';
import 'package:desk_agent/features/places/places_screen.dart';

class InMemoryTokenStore implements TokenStore {
  String? value;
  @override
  Future<String?> read() async => value;
  @override
  Future<void> write(String v) async => value = v;
  @override
  Future<void> delete() async => value = null;
}

class FakePlacesRepository implements PlacesRepository {
  FakePlacesRepository({this.places, this.storeTypes, this.error});
  final List<Place>? places;
  final List<PlaceStoreType>? storeTypes;
  final Object? error;

  @override
  Future<List<Place>> fetchPlaces() async {
    if (error != null) throw error!;
    return places!;
  }

  @override
  Future<List<PlaceStoreType>> fetchStoreTypes() async {
    if (error != null) throw error!;
    return storeTypes ?? const [];
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('not used in this slice');
}

final _places = [
  Place.fromMap({
    'id': 'p1',
    'name': 'Dom',
    'latitude': 52.1,
    'longitude': 21.0,
    'radius_m': 100,
    'tags': ['home'],
    'store_types': <String>[],
    'created_at': '2026-12-01T10:00:00Z',
    'updated_at': '2026-12-01T10:00:00Z',
  }),
  Place.fromMap({
    'id': 'p2',
    'name': 'Biedronka obok',
    'latitude': 52.2,
    'longitude': 21.1,
    'radius_m': 60,
    'tags': <String>[],
    'store_types': ['spozywczy'],
    'created_at': '2026-12-02T10:00:00Z',
    'updated_at': '2026-12-02T10:00:00Z',
  }),
];

final _storeTypes = [
  PlaceStoreType.fromMap({'id': 'spozywczy', 'label': 'Spożywczy'}),
];

Future<Widget> _host({
  required String? apiBaseUrl,
  required PlacesRepository repo,
}) async {
  SharedPreferences.setMockInitialValues(
      apiBaseUrl == null ? {} : {'pa_api_base_url': apiBaseUrl});
  final service = DeskConfigService(
    prefs: await SharedPreferences.getInstance(),
    tokenStore: InMemoryTokenStore(),
  );
  return ProviderScope(
    overrides: [
      deskConfigServiceProvider.overrideWithValue(service),
      placesRepositoryProvider.overrideWithValue(repo),
    ],
    child: const MaterialApp(home: Scaffold(body: PlacesScreen())),
  );
}

void main() {
  testWidgets('unconfigured shows the connect prompt, not the places',
      (t) async {
    await t.pumpWidget(await _host(
      apiBaseUrl: null,
      repo: FakePlacesRepository(places: _places, storeTypes: _storeTypes),
    ));
    await t.pumpAndSettle();
    expect(find.text('Najpierw połącz z personal-agent'), findsOneWidget);
    expect(find.text('Dom'), findsNothing);
  });

  testWidgets('configured renders places with radius and chips', (t) async {
    await t.pumpWidget(await _host(
      apiBaseUrl: 'http://host:8898/api/v1',
      repo: FakePlacesRepository(places: _places, storeTypes: _storeTypes),
    ));
    await t.pumpAndSettle();
    expect(find.text('Dom'), findsOneWidget);
    expect(find.text('Biedronka obok'), findsOneWidget);
    expect(find.text('promień 100 m'), findsOneWidget);
    expect(find.text('home'), findsOneWidget);
    expect(find.text('Spożywczy'), findsOneWidget);
  });

  testWidgets('empty shows the no-places state', (t) async {
    await t.pumpWidget(await _host(
      apiBaseUrl: 'http://host:8898/api/v1',
      repo: FakePlacesRepository(places: const [], storeTypes: const []),
    ));
    await t.pumpAndSettle();
    expect(find.text('Brak miejsc.'), findsOneWidget);
  });

  testWidgets('an error shows the message and a retry', (t) async {
    await t.pumpWidget(await _host(
      apiBaseUrl: 'http://host:8898/api/v1',
      repo: FakePlacesRepository(
          error: const PlacesException('Brak sieci', temporary: true)),
    ));
    await t.pumpAndSettle();
    expect(find.textContaining('Brak sieci'), findsOneWidget);
    expect(find.text('Spróbuj ponownie'), findsOneWidget);
  });
}
