import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pa_core/features/places/domain/place.dart';
import 'package:pa_core/features/places/domain/places_ports.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:desk_agent/config/desk_config_provider.dart';
import 'package:desk_agent/config/desk_config_service.dart';
import 'package:desk_agent/config/token_store.dart';
import 'package:desk_agent/core/navigation.dart';
import 'package:desk_agent/core/shortcuts/shortcut_scope.dart';
import 'package:desk_agent/features/places/place_search.dart';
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
  List<Place>? places;
  final List<PlaceStoreType>? storeTypes;
  final Object? error;
  final puts = <Place>[];
  final deletes = <String>[];
  int fetches = 0;

  @override
  Future<List<Place>> fetchPlaces() async {
    fetches++;
    if (error != null) throw error!;
    return places!;
  }

  @override
  Future<Place> put(Place place) async {
    puts.add(place);
    places = [
      for (final p in places!)
        if (p.id != place.id) p,
      place,
    ];
    return place;
  }

  @override
  Future<void> delete(String id) async {
    deletes.add(id);
    places = [
      for (final p in places!)
        if (p.id != id) p,
    ];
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
    'accuracy_m': 12.0,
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
  PlaceStoreType.fromMap({'id': 'drugstore', 'label': 'Drogeria'}),
];

final _now = DateTime.utc(2026, 12, 22, 15, 0);

class FakePlaceSearch implements PlaceSearch {
  FakePlaceSearch(this.found);
  final List<FoundPlace> found;
  final queries = <String>[];

  @override
  Future<List<FoundPlace>> search(String query, {List<double>? viewbox}) async {
    queries.add(query);
    return found;
  }
}

final _search = FakePlaceSearch([
  const FoundPlace(
    name: 'Rossmann',
    displayName: 'Rossmann, Marszałkowska, Warszawa',
    latitude: 52.2297,
    longitude: 21.0122,
    category: 'shop',
    type: 'chemist',
  ),
  const FoundPlace(
    name: 'Kraków',
    displayName: 'Kraków, małopolskie, Polska',
    latitude: 50.06,
    longitude: 19.94,
    category: 'boundary',
    type: 'administrative',
  ),
]);

Future<Widget> _host({
  required String? apiBaseUrl,
  required PlacesRepository repo,
  List<List<String>> toBuy = const [],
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
      placesMapTilesProvider.overrideWithValue(false),
      placesClockProvider.overrideWithValue(() => _now),
      placeSearchProvider.overrideWithValue(_search),
      placesToBuyProvider.overrideWith((ref) async => toBuy),
    ],
    child: const MaterialApp(home: Scaffold(body: PlacesScreen())),
  );
}

Future<void> _wide(WidgetTester t) async {
  t.view.physicalSize = const Size(1400, 900);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
}

Future<FakePlacesRepository> _open(WidgetTester t) async {
  await _wide(t);
  final repo = FakePlacesRepository(
    places: [..._places],
    storeTypes: _storeTypes,
  );
  await t.pumpWidget(await _host(
    apiBaseUrl: 'http://host:8898/api/v1',
    repo: repo,
  ));
  await t.pumpAndSettle();
  return repo;
}

Future<void> _tapMap(WidgetTester t, {Offset shift = Offset.zero}) async {
  await t.tapAt(t.getCenter(find.byType(FlutterMap)) + shift);
  await t.pump(const Duration(milliseconds: 400));
  await t.pumpAndSettle();
}

String _field(WidgetTester t, String key) =>
    t.widget<TextField>(find.byKey(Key(key))).controller!.text;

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
    // In the list; on the map, far apart at the opening zoom, dots (D3).
    expect(find.text('Dom'), findsOneWidget);
    expect(find.text('Biedronka obok'), findsOneWidget);
    expect(find.byKey(const Key('place-dot-p1')), findsOneWidget);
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

  group('writes (A16 D1)', () {
    testWidgets('a click on an empty spot opens a new place there; Zapisz '
        'sends every field', (t) async {
      final repo = await _open(t);
      await _tapMap(t);
      expect(find.text('Nowe miejsce'), findsOneWidget);
      final lat = double.parse(_field(t, 'place-lat'));
      final lon = double.parse(_field(t, 'place-lon'));
      expect(lat, closeTo(52.15, 0.05));
      expect(lon, closeTo(21.05, 0.05));
      expect(_field(t, 'place-radius'), '150');

      await t.enterText(find.byKey(const Key('place-name')), 'Rossmann');
      await t.enterText(find.byKey(const Key('place-radius')), '80');
      await t.enterText(
          find.byKey(const Key('place-tags')), 'sklep, , Sklep, galeria');
      await t.tap(find.byKey(const Key('place-type-drugstore')));
      await t.pump();
      await t.tap(find.byKey(const Key('place-save')));
      await t.pumpAndSettle();

      expect(repo.puts, hasLength(1));
      final p = repo.puts.single;
      expect(p.name, 'Rossmann');
      expect(p.latitude, lat);
      expect(p.longitude, lon);
      expect(p.radiusM, 80);
      expect(p.accuracyM, isNull);
      expect(p.tags, ['sklep', 'galeria']);
      expect(p.storeTypes, ['drugstore']);
      expect(p.createdAt, _now);
      expect(p.updatedAt, _now);
      expect(p.id, isNot(anyOf('p1', 'p2')));
      // Back to the list, read again.
      expect(find.text('Nowe miejsce'), findsNothing);
      expect(find.text('Rossmann'), findsWidgets);
    });

    testWidgets('a second click moves the new place; Anuluj sends nothing',
        (t) async {
      final repo = await _open(t);
      await _tapMap(t);
      final lat1 = _field(t, 'place-lat');
      await _tapMap(t, shift: const Offset(0, -120));
      expect(find.text('Nowe miejsce'), findsOneWidget);
      expect(double.parse(_field(t, 'place-lat')),
          greaterThan(double.parse(lat1)));
      await t.tap(find.byKey(const Key('place-cancel')));
      await t.pumpAndSettle();
      expect(repo.puts, isEmpty);
      expect(find.text('Dom'), findsWidgets);
    });

    testWidgets('a row opens the saved place; an edit keeps its id, birth '
        'and accuracy', (t) async {
      final repo = await _open(t);
      await t.tap(find.byKey(const Key('place-row-p1')));
      await t.pumpAndSettle();
      expect(find.text('Zmień miejsce'), findsOneWidget);
      expect(_field(t, 'place-name'), 'Dom');
      expect(_field(t, 'place-tags'), 'home');
      expect(_field(t, 'place-radius'), '100');

      // A stray click on the map does not move a saved place.
      await _tapMap(t, shift: const Offset(150, 0));
      expect(_field(t, 'place-lat'), '52.1');
      expect(_field(t, 'place-lon'), '21.0');

      await t.enterText(find.byKey(const Key('place-name')), 'Dom rodzinny');
      await t.tap(find.byKey(const Key('place-save')));
      await t.pumpAndSettle();
      final p = repo.puts.single;
      expect(p.id, 'p1');
      expect(p.name, 'Dom rodzinny');
      expect(p.latitude, 52.1);
      expect(p.accuracyM, 12.0);
      expect(p.createdAt, DateTime.utc(2026, 12, 1, 10));
      expect(p.updatedAt, _now);
    });

    testWidgets('Przesuń arms one click that moves the saved place and '
        'drops its old accuracy', (t) async {
      final repo = await _open(t);
      await t.tap(find.byKey(const Key('place-row-p1')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('place-move')));
      await t.pump();
      expect(find.text('Kliknij mapę tam, gdzie miejsce ma stać.'),
          findsOneWidget);
      await _tapMap(t, shift: const Offset(-100, 60));
      expect(_field(t, 'place-lat'), isNot('52.1'));
      await t.tap(find.byKey(const Key('place-save')));
      await t.pumpAndSettle();
      final p = repo.puts.single;
      expect(p.id, 'p1');
      expect(p.latitude, isNot(52.1));
      expect(p.accuracyM, isNull);
    });

    testWidgets('Usuń asks first, then deletes', (t) async {
      final repo = await _open(t);
      await t.tap(find.byKey(const Key('place-row-p2')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('place-delete')));
      await t.pumpAndSettle();
      expect(find.text('Usunąć „Biedronka obok”?'), findsOneWidget);
      await t.tap(find.byKey(const Key('place-delete-confirm')));
      await t.pumpAndSettle();
      expect(repo.deletes, ['p2']);
      expect(find.text('Biedronka obok'), findsNothing);
    });

    testWidgets('a radius out of PA\'s bounds or no name is refused here',
        (t) async {
      final repo = await _open(t);
      await t.tap(find.byKey(const Key('places-new')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('place-save')));
      await t.pumpAndSettle();
      expect(find.text('Podaj nazwę miejsca.'), findsOneWidget);
      await t.enterText(find.byKey(const Key('place-name')), 'X');
      await t.enterText(find.byKey(const Key('place-radius')), '10');
      await t.tap(find.byKey(const Key('place-save')));
      await t.pumpAndSettle();
      expect(find.text('Promień musi mieć od 25 do 5000 m.'), findsOneWidget);
      expect(repo.puts, isEmpty);
    });
  });

  testWidgets('close up, a saved place is named on the map (A16 D3)',
      (t) async {
    await _wide(t);
    await t.pumpWidget(await _host(
      apiBaseUrl: 'http://host:8898/api/v1',
      repo: FakePlacesRepository(places: [_places.first], storeTypes: _storeTypes),
    ));
    await t.pumpAndSettle();
    // One place fits at zoom 16: the list's card and the map's label.
    expect(find.text('Dom'), findsNWidgets(2));
    expect(find.byKey(const Key('place-dot-p1')), findsNothing);
  });

  group('address search (A16 D2)', () {
    testWidgets('Enter searches; a store opens a new place named and typed '
        'from it', (t) async {
      final repo = await _open(t);
      _search.queries.clear();
      await t.enterText(find.byKey(const Key('places-search')), 'rossmann');
      await t.pump();
      expect(_search.queries, isEmpty, reason: 'no search as you type');
      await t.testTextInput.receiveAction(TextInputAction.search);
      await t.pumpAndSettle();
      expect(_search.queries, ['rossmann']);
      expect(find.byKey(const Key('places-result-1')), findsOneWidget);
      await t.tap(find.byKey(const Key('places-result-0')));
      await t.pumpAndSettle();
      expect(find.text('Nowe miejsce'), findsOneWidget);
      expect(_field(t, 'place-name'), 'Rossmann');
      expect(_field(t, 'place-lat'), '52.2297');
      expect(
          t.widget<FilterChip>(find.byKey(const Key('place-type-drugstore')))
              .selected,
          isTrue);
      await t.tap(find.byKey(const Key('place-save')));
      await t.pumpAndSettle();
      expect(repo.puts.single.storeTypes, ['drugstore']);
      expect(repo.puts.single.longitude, 21.0122);
    });

    testWidgets('a town only moves the map', (t) async {
      final repo = await _open(t);
      await t.enterText(find.byKey(const Key('places-search')), 'krakow');
      await t.testTextInput.receiveAction(TextInputAction.search);
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('places-result-1')));
      await t.pumpAndSettle();
      expect(find.text('Nowe miejsce'), findsNothing);
      expect(find.byKey(const Key('places-result-0')), findsNothing);
      expect(repo.puts, isEmpty);
    });

    testWidgets('a pasted "lat, lon" opens a new place there without a '
        'search', (t) async {
      await _open(t);
      _search.queries.clear();
      await t.enterText(find.byKey(const Key('places-search')), '52.25, 21.1');
      await t.testTextInput.receiveAction(TextInputAction.search);
      await t.pumpAndSettle();
      expect(_search.queries, isEmpty);
      expect(find.text('Nowe miejsce'), findsOneWidget);
      expect(_field(t, 'place-lat'), '52.25');
      expect(_field(t, 'place-lon'), '21.1');
    });
  });

  group('the list beside the form (Z13)', () {
    testWidgets('things to buy are counted once at the places that sell them',
        (t) async {
      await _wide(t);
      await t.pumpWidget(await _host(
        apiBaseUrl: 'http://host:8898/api/v1',
        repo: FakePlacesRepository(places: _places, storeTypes: _storeTypes),
        toBuy: const [
          ['spozywczy', 'drugstore'],
          ['spozywczy'],
          ['drugstore'],
        ],
      ));
      await t.pumpAndSettle();
      expect(find.text('2 rzeczy na liście'), findsOneWidget);
      expect(find.byKey(const Key('place-to-buy-p1')), findsNothing);
    });

    testWidgets('another place opens from the list; typed text is asked about '
        'first', (t) async {
      await _open(t);
      await t.tap(find.byKey(const Key('place-row-p1')));
      await t.pumpAndSettle();
      // Nothing typed: no question.
      await t.tap(find.byKey(const Key('place-row-p2')));
      await t.pumpAndSettle();
      expect(_field(t, 'place-name'), 'Biedronka obok');

      await t.enterText(find.byKey(const Key('place-name')), 'Nowa nazwa');
      await t.pump();
      await t.tap(find.byKey(const Key('place-row-p1')));
      await t.pumpAndSettle();
      expect(find.text('Porzucić zmiany?'), findsOneWidget);
      await t.tap(find.text('Wróć'));
      await t.pumpAndSettle();
      expect(_field(t, 'place-name'), 'Nowa nazwa');
      await t.tap(find.byKey(const Key('place-row-p1')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('place-leave-confirm')));
      await t.pumpAndSettle();
      expect(_field(t, 'place-name'), 'Dom');
    });

    testWidgets('a narrow window shows the form alone and keeps what is typed',
        (t) async {
      await _open(t);
      await t.tap(find.byKey(const Key('place-row-p1')));
      await t.pumpAndSettle();
      await t.enterText(find.byKey(const Key('place-name')), 'Dom letni');
      t.view.physicalSize = const Size(900, 900);
      await t.pumpAndSettle();
      expect(find.byKey(const Key('place-row-p1')), findsNothing);
      expect(_field(t, 'place-name'), 'Dom letni');
    });
  });

  group('what is typed is asked about before a new place takes the form (D11)',
      () {
    Future<void> search(WidgetTester t, String text) async {
      await t.enterText(find.byKey(const Key('places-search')), text);
      await t.testTextInput.receiveAction(TextInputAction.search);
      await t.pumpAndSettle();
    }

    final ways = <String, Future<void> Function(WidgetTester)>{
      'Nowe': (t) => t.tap(find.byKey(const Key('places-new'))),
      '⌘N': (t) async => t
          .widgetList<ShortcutScope>(find.byType(ShortcutScope))
          .firstWhere((s) => s.onNew != null)
          .onNew!(),
      'a found store': (t) async {
        await search(t, 'rossmann');
        await t.tap(find.byKey(const Key('places-result-0')));
      },
      'a link': (t) => search(t, '52.25, 21.1'),
    };
    for (final way in ways.entries) {
      testWidgets(way.key, (t) async {
        await _open(t);
        await t.tap(find.byKey(const Key('place-row-p1')));
        await t.pumpAndSettle();
        await t.enterText(find.byKey(const Key('place-name')), 'Dom letni');
        await t.pump();
        await way.value(t);
        await t.pumpAndSettle();
        expect(find.text('Porzucić zmiany?'), findsOneWidget);
        await t.tap(find.text('Wróć'));
        await t.pumpAndSettle();
        expect(_field(t, 'place-name'), 'Dom letni');
        await way.value(t);
        await t.pumpAndSettle();
        await t.tap(find.byKey(const Key('place-leave-confirm')));
        await t.pumpAndSettle();
        expect(find.text('Nowe miejsce'), findsOneWidget);
        expect(_field(t, 'place-name'), isNot('Dom letni'));
      });
    }

    testWidgets('the section and the tab know of it until it is gone; a found '
        'name is not typed', (t) async {
      await _open(t);
      final c = ProviderScope.containerOf(t.element(find.byType(PlacesScreen)));
      await search(t, 'rossmann');
      await t.tap(find.byKey(const Key('places-result-0')));
      await t.pumpAndSettle();
      expect(c.read(unsavedEditProvider), isNull);
      await t.enterText(find.byKey(const Key('place-name')), 'Rossmann duży');
      await t.pump();
      expect(c.read(unsavedEditProvider), 'Rossmann duży');
      await t.tap(find.byKey(const Key('place-save')));
      await t.pumpAndSettle();
      expect(c.read(unsavedEditProvider), isNull);
    });
  });
}
