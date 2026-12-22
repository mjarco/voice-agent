import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pa_core/features/places/domain/place.dart';

/// One thing an address search found.
class FoundPlace {
  const FoundPlace({
    required this.name,
    required this.displayName,
    required this.latitude,
    required this.longitude,
    required this.category,
    required this.type,
  });

  /// Reads one row of Nominatim's `jsonv2`; null when it has no position.
  static FoundPlace? fromNominatim(Map<String, dynamic> m) {
    final lat = double.tryParse('${m['lat']}');
    final lon = double.tryParse('${m['lon']}');
    if (lat == null || lon == null) return null;
    final display = (m['display_name'] as String?) ?? '';
    final name = (m['name'] as String?) ?? '';
    return FoundPlace(
      name: name.isNotEmpty ? name : display.split(',').first.trim(),
      displayName: display,
      latitude: lat,
      longitude: lon,
      category: (m['category'] as String?) ?? '',
      type: (m['type'] as String?) ?? '',
    );
  }

  final String name;
  final String displayName;
  final double latitude;
  final double longitude;

  /// OpenStreetMap's main tag, e.g. `shop` / `chemist`.
  final String category;
  final String type;

  /// A store opens a new place; a town or a street only moves the map (the
  /// web's rule).
  bool get isStore =>
      category == 'shop' ||
      (category == 'amenity' && (type == 'pharmacy' || type == 'fuel'));

  /// A town or a region is looked at from further away.
  bool get isArea => category == 'place' || category == 'boundary';
}

/// OpenStreetMap tags that mean a type of PA's store catalogue, as the web
/// maps them (`OSM_STORE_TAGS` in personal-agent's `ui/index.html`).
const osmStoreTags = <String, List<(String, String)>>{
  'grocery': [
    ('shop', 'supermarket'),
    ('shop', 'convenience'),
    ('shop', 'greengrocer'),
    ('shop', 'bakery'),
    ('shop', 'butcher'),
  ],
  'pharmacy': [('amenity', 'pharmacy')],
  'drugstore': [('shop', 'chemist')],
  'diy': [('shop', 'doityourself'), ('shop', 'hardware')],
  'electrical': [('shop', 'electronics'), ('shop', 'electrical')],
  'sports': [('shop', 'sports'), ('shop', 'outdoor')],
  'clothing': [('shop', 'clothes'), ('shop', 'shoes')],
  'pets': [('shop', 'pet')],
  'garden': [('shop', 'garden_centre')],
  'fuel': [('amenity', 'fuel')],
};

/// The catalogue's types a found store's tag matches, if any.
List<String> osmStoreTypes(FoundPlace f, List<PlaceStoreType> catalogue) => [
  for (final e in osmStoreTags.entries)
    if (catalogue.any((t) => t.id == e.key) &&
        e.value.any((kv) => kv.$1 == f.category && kv.$2 == f.type))
      e.key,
];

/// A position read out of a pasted Google Maps link or a typed "lat, lon".
class LinkedPoint {
  const LinkedPoint(this.latitude, this.longitude, this.name);
  final double latitude;
  final double longitude;
  final String name;
}

/// The web's `placeFromLink`: the place's own pin (`!3d…!4d…`) before the
/// view's centre (`@…`), then `?q=lat,lon`, then a bare "lat, lon".
LinkedPoint? placeFromLink(String text) {
  const num = r'(-?\d{1,3}(?:\.\d+)?)';
  final m = RegExp('!3d$num!4d$num').firstMatch(text) ??
      RegExp('@$num,$num').firstMatch(text) ??
      RegExp('[?&](?:q|query|ll|center)=$num,\\s*$num').firstMatch(text) ??
      RegExp('^\\s*$num\\s*[,;\\s]\\s*$num\\s*\$').firstMatch(text);
  if (m == null) return null;
  final lat = double.parse(m.group(1)!);
  final lon = double.parse(m.group(2)!);
  if (lat.abs() > 90 || lon.abs() > 180) return null;
  var name = '';
  final named = RegExp(r'/maps/place/([^/@?]+)').firstMatch(text);
  if (named != null) {
    try {
      name = Uri.decodeComponent(named.group(1)!.replaceAll('+', ' '));
    } catch (_) {
      name = '';
    }
  }
  return LinkedPoint(lat, lon, name);
}

/// An address search.
abstract class PlaceSearch {
  /// [viewbox] is west, north, east, south: results near it come first.
  Future<List<FoundPlace>> search(String query, {List<double>? viewbox});
}

/// Nominatim, as the web asks it: only the typed words (and the map's view
/// box) leave the desk, under an app User-Agent that names no person. Its
/// usage policy allows one request a second and no search-as-you-type, so
/// the desk searches on Enter only and spaces its calls.
class NominatimPlaceSearch implements PlaceSearch {
  NominatimPlaceSearch({
    Dio? dio,
    DateTime Function()? now,
    Future<void> Function(Duration)? wait,
  }) : _dio = dio ?? Dio(),
       _now = now ?? DateTime.now,
       _wait = wait ?? Future<void>.delayed;

  static const endpoint = 'https://nominatim.openstreetmap.org/search';
  static const userAgent = 'desk-agent (personal-agent desktop client)';
  static const spacing = Duration(milliseconds: 1100);

  final Dio _dio;
  final DateTime Function() _now;
  final Future<void> Function(Duration) _wait;
  DateTime? _last;

  @override
  Future<List<FoundPlace>> search(String query, {List<double>? viewbox}) async {
    // The slot is taken before the wait, so two searches still go out a
    // second apart.
    final now = _now();
    final last = _last;
    final at = last == null || now.isAfter(last.add(spacing))
        ? now
        : last.add(spacing);
    _last = at;
    final wait = at.difference(now);
    if (wait > Duration.zero) await _wait(wait);

    final res = await _dio.get<List<dynamic>>(
      endpoint,
      queryParameters: {
        'q': query,
        'format': 'jsonv2',
        'accept-language': 'pl',
        'limit': '8',
        if (viewbox != null) ...{
          'viewbox': viewbox.map((x) => x.toStringAsFixed(5)).join(','),
          'bounded': '0',
        },
      },
      options: Options(
        headers: {'User-Agent': userAgent},
        responseType: ResponseType.json,
        receiveTimeout: const Duration(seconds: 15),
        sendTimeout: const Duration(seconds: 15),
      ),
    );
    return [
      for (final row in res.data ?? const [])
        if (row is Map<String, dynamic>) ?FoundPlace.fromNominatim(row),
    ];
  }
}

final placeSearchProvider = Provider<PlaceSearch>(
  (ref) => NominatimPlaceSearch(),
);

/// What the search box shows.
class PlaceSearchState {
  const PlaceSearchState({
    this.busy = false,
    this.results = const [],
    this.message,
  });

  final bool busy;
  final List<FoundPlace> results;

  /// "Nic nie znaleziono.", a failure, or a hint; null for none.
  final String? message;
}

class PlaceSearchController extends StateNotifier<PlaceSearchState> {
  PlaceSearchController(this._search) : super(const PlaceSearchState());

  final PlaceSearch _search;
  int _seq = 0;

  Future<void> run(String query, {List<double>? viewbox}) async {
    final q = query.trim();
    final seq = ++_seq;
    if (q.isEmpty) {
      state = const PlaceSearchState();
      return;
    }
    state = const PlaceSearchState(busy: true, message: 'Szukam…');
    try {
      final found = await _search.search(q, viewbox: viewbox);
      if (!mounted || seq != _seq) return;
      state = PlaceSearchState(
        results: found,
        message: found.isEmpty ? 'Nic nie znaleziono.' : null,
      );
    } catch (e) {
      if (!mounted || seq != _seq) return;
      state = PlaceSearchState(message: 'Wyszukiwanie nie powiodło się: $e');
    }
  }

  void say(String message) {
    _seq++;
    state = PlaceSearchState(message: message);
  }

  void clear() {
    _seq++;
    state = const PlaceSearchState();
  }
}

final placeSearchControllerProvider =
    StateNotifierProvider.autoDispose<PlaceSearchController, PlaceSearchState>(
      (ref) => PlaceSearchController(ref.watch(placeSearchProvider)),
    );
