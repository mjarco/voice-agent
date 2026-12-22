import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pa_core/features/places/domain/place.dart';

import 'package:desk_agent/features/places/place_search.dart';

class _Adapter implements HttpClientAdapter {
  final requests = <RequestOptions>[];
  String body = '[]';

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    return ResponseBody.fromString(body, 200, headers: {
      Headers.contentTypeHeader: ['application/json'],
    });
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  group('placeFromLink', () {
    test('a Google Maps link gives the pin before the view centre, and the '
        'name', () {
      final p = placeFromLink('https://www.google.com/maps/place/Rossmann+Z%C5%82ote/'
          '@52.2300,21.0000,17z/data=!3d52.2297!4d21.0122');
      expect(p!.latitude, 52.2297);
      expect(p.longitude, 21.0122);
      expect(p.name, 'Rossmann Złote');
    });

    test('a typed "lat, lon" is a point', () {
      final p = placeFromLink(' 52.1, 21.05 ');
      expect(p!.latitude, 52.1);
      expect(p.longitude, 21.05);
      expect(p.name, '');
    });

    test('words and out-of-range numbers are not a point', () {
      expect(placeFromLink('Rossmann Marszałkowska'), isNull);
      expect(placeFromLink('95, 10'), isNull);
    });
  });

  test('a found store gets the catalogue types its tag means', () {
    final f = FoundPlace.fromNominatim({
      'lat': '52.2',
      'lon': '21.0',
      'name': '',
      'display_name': 'Rossmann, Marszałkowska, Warszawa',
      'category': 'shop',
      'type': 'chemist',
    })!;
    expect(f.name, 'Rossmann');
    expect(f.isStore, isTrue);
    final catalogue = [
      const PlaceStoreType(id: 'drugstore', label: 'Drogeria'),
      const PlaceStoreType(id: 'grocery', label: 'Spożywczy'),
    ];
    expect(osmStoreTypes(f, catalogue), ['drugstore']);
    // A type PA's catalogue lacks is not offered.
    expect(osmStoreTypes(f, const []), isEmpty);
  });

  test('a town is no store and is looked at from further away', () {
    final f = FoundPlace.fromNominatim({
      'lat': '50.06',
      'lon': '19.94',
      'name': 'Kraków',
      'display_name': 'Kraków, małopolskie, Polska',
      'category': 'boundary',
      'type': 'administrative',
    })!;
    expect(f.isStore, isFalse);
    expect(f.isArea, isTrue);
  });

  group('NominatimPlaceSearch', () {
    test('sends only the words, the view box and the app\'s User-Agent',
        () async {
      final adapter = _Adapter()
        ..body = jsonEncode([
          {
            'lat': '52.2',
            'lon': '21.0',
            'name': 'Rossmann',
            'display_name': 'Rossmann, Warszawa',
            'category': 'shop',
            'type': 'chemist',
          },
          {'name': 'no position'},
        ]);
      final search = NominatimPlaceSearch(
        dio: Dio()..httpClientAdapter = adapter,
      );
      final found = await search.search('rossmann',
          viewbox: [20.9, 52.3, 21.1, 52.1]);
      expect(found, hasLength(1));
      final r = adapter.requests.single;
      expect(r.uri.host, 'nominatim.openstreetmap.org');
      expect(r.uri.queryParameters, {
        'q': 'rossmann',
        'format': 'jsonv2',
        'accept-language': 'pl',
        'limit': '8',
        'viewbox': '20.90000,52.30000,21.10000,52.10000',
        'bounded': '0',
      });
      expect(r.headers['User-Agent'],
          'desk-agent (personal-agent desktop client)');
    });

    test('two searches in a row go out at least 1.1 s apart', () async {
      final adapter = _Adapter();
      var now = DateTime(2026, 12, 22, 15);
      final waits = <Duration>[];
      final search = NominatimPlaceSearch(
        dio: Dio()..httpClientAdapter = adapter,
        now: () => now,
        wait: (d) async => waits.add(d),
      );
      await search.search('a');
      now = now.add(const Duration(milliseconds: 300));
      await search.search('b');
      expect(waits, [const Duration(milliseconds: 800)]);
      now = now.add(const Duration(seconds: 5));
      await search.search('c');
      expect(waits, hasLength(1));
      expect(adapter.requests, hasLength(3));
    });
  });
}
