import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pa_core/features/places/domain/place.dart';
import 'package:uuid/uuid.dart';

import 'package:desk_agent/features/places/places_providers.dart';

/// The bounds PA puts on a radius (personal-agent `places.MinRadiusM`,
/// `MaxRadiusM`).
const placeMinRadiusM = 25;
const placeMaxRadiusM = 5000;

/// A coordinate kept to about 10 cm, as the web does.
double roundCoord(double x) => (x * 1e6).roundToDouble() / 1e6;

/// A number typed with a comma or a dot; null when it is not one.
double? parseDecimal(String raw) {
  final t = raw.trim().replaceAll(',', '.');
  if (t.isEmpty) return null;
  final v = double.tryParse(t);
  return v != null && v.isFinite ? v : null;
}

/// Tags typed as "a, b, c": trimmed, blanks dropped, repeats dropped.
List<String> parseTags(String raw) {
  final out = <String>[];
  final seen = <String>{};
  for (final t in raw.split(',')) {
    final tag = t.trim();
    if (tag.isEmpty || !seen.add(tag.toLowerCase())) continue;
    out.add(tag);
  }
  return out;
}

/// The place in the form: a new one (no [original]) or a saved one being
/// changed. Numbers are kept as typed, so a half-typed field is not lost.
class PlaceDraft {
  const PlaceDraft({
    required this.id,
    required this.original,
    required this.name,
    required this.latText,
    required this.lonText,
    required this.radiusText,
    required this.tagsText,
    required this.storeTypes,
    this.foundName = '',
    this.foundTypes = const {},
    this.revision = 0,
  });

  factory PlaceDraft.newAt(
    double latitude,
    double longitude, {
    String name = '',
    List<String> storeTypes = const [],
    String? id,
  }) => PlaceDraft(
    id: id ?? const Uuid().v4(),
    original: null,
    name: name,
    latText: '${roundCoord(latitude)}',
    lonText: '${roundCoord(longitude)}',
    radiusText: '${Place.defaultRadiusM}',
    tagsText: '',
    storeTypes: {...storeTypes},
    foundName: name,
    foundTypes: {...storeTypes},
  );

  factory PlaceDraft.of(Place place) => PlaceDraft(
    id: place.id,
    original: place,
    name: place.name,
    latText: '${place.latitude}',
    lonText: '${place.longitude}',
    radiusText: '${place.radiusM}',
    tagsText: place.tags.join(', '),
    storeTypes: {...place.storeTypes},
  );

  final String id;
  final Place? original;
  final String name;
  final String latText;
  final String lonText;
  final String radiusText;
  final String tagsText;
  final Set<String> storeTypes;

  /// What the search gave a new place, not typed by the owner.
  final String foundName;
  final Set<String> foundTypes;

  /// Raised when the fields change from outside the form (a click on the map,
  /// a found address), so the form re-reads them.
  final int revision;

  bool get isNew => original == null;

  /// Something typed or picked would be lost: a saved place differs from
  /// PA's, a new one from what it opened with (its point aside).
  bool get isDirty {
    final o = original;
    final was = o == null ? null : PlaceDraft.of(o);
    return name.trim() != (was?.name ?? foundName).trim() ||
        tagsText.trim() != (was?.tagsText ?? '') ||
        radiusText.trim() != (was?.radiusText ?? '${Place.defaultRadiusM}') ||
        storeTypes.length != (was?.storeTypes ?? foundTypes).length ||
        !storeTypes.containsAll(was?.storeTypes ?? foundTypes) ||
        (was != null && (latText != was.latText || lonText != was.lonText));
  }

  double? get latitude {
    final v = parseDecimal(latText);
    return v != null && v >= -90 && v <= 90 ? v : null;
  }

  double? get longitude {
    final v = parseDecimal(lonText);
    return v != null && v >= -180 && v <= 180 ? v : null;
  }

  int? get radiusM {
    final v = parseDecimal(radiusText);
    return v?.round();
  }

  /// Why this cannot be saved yet, in Polish; null when it can.
  String? get problem {
    if (name.trim().isEmpty) return 'Podaj nazwę miejsca.';
    if (name.trim().length > 120) return 'Nazwa ma więcej niż 120 znaków.';
    if (latitude == null || longitude == null) {
      return 'Szerokość i długość muszą być liczbami (−90…90, −180…180).';
    }
    final r = radiusM;
    if (r == null || r < placeMinRadiusM || r > placeMaxRadiusM) {
      return 'Promień musi mieć od $placeMinRadiusM do $placeMaxRadiusM m.';
    }
    return null;
  }

  PlaceDraft copyWith({
    String? name,
    String? latText,
    String? lonText,
    String? radiusText,
    String? tagsText,
    Set<String>? storeTypes,
    int? revision,
  }) => PlaceDraft(
    id: id,
    original: original,
    name: name ?? this.name,
    latText: latText ?? this.latText,
    lonText: lonText ?? this.lonText,
    radiusText: radiusText ?? this.radiusText,
    tagsText: tagsText ?? this.tagsText,
    storeTypes: storeTypes ?? this.storeTypes,
    foundName: foundName,
    foundTypes: foundTypes,
    revision: revision ?? this.revision,
  );

  /// The place to send: a moved place loses its old accuracy, since that
  /// said how good the old position was (as the web does).
  Place toPlace(DateTime now) {
    final lat = latitude!;
    final lon = longitude!;
    final o = original;
    final moved = o == null || o.latitude != lat || o.longitude != lon;
    final at = now.toUtc();
    return Place(
      id: id,
      name: name.trim(),
      latitude: lat,
      longitude: lon,
      accuracyM: moved ? null : o.accuracyM,
      radiusM: radiusM!,
      tags: parseTags(tagsText),
      storeTypes: storeTypes.toList(),
      createdAt: o?.createdAt ?? at,
      updatedAt: at,
    );
  }
}

class PlaceEditorState {
  const PlaceEditorState({
    this.draft,
    this.moveArmed = false,
    this.saving = false,
    this.error,
  });

  final PlaceDraft? draft;

  /// The next click on the map moves the saved place being edited. Without
  /// it a stray click never shifts a saved place.
  final bool moveArmed;
  final bool saving;
  final String? error;
}

/// The place form's state, shared by the map (where clicks land) and the side
/// panel (where it is typed).
class PlaceEditor extends StateNotifier<PlaceEditorState> {
  PlaceEditor(this._ref) : super(const PlaceEditorState());

  final Ref _ref;

  /// Opens a new place at a point; nothing is saved until Zapisz.
  void startNew(
    double latitude,
    double longitude, {
    String name = '',
    List<String> storeTypes = const [],
  }) {
    final prev = state.draft;
    state = PlaceEditorState(
      draft: PlaceDraft.newAt(
        latitude,
        longitude,
        name: name,
        storeTypes: storeTypes,
      ).copyWith(revision: (prev?.revision ?? 0) + 1),
    );
  }

  void edit(Place place) {
    final prev = state.draft;
    state = PlaceEditorState(
      draft: PlaceDraft.of(place).copyWith(revision: (prev?.revision ?? 0) + 1),
    );
  }

  /// A click on the map: moves the place in the form there.
  void moveTo(double latitude, double longitude) {
    final d = state.draft;
    if (d == null) return;
    state = PlaceEditorState(
      draft: d.copyWith(
        latText: '${roundCoord(latitude)}',
        lonText: '${roundCoord(longitude)}',
        revision: d.revision + 1,
      ),
    );
  }

  /// What the form typed; the form already shows it, so no new revision.
  void update(PlaceDraft Function(PlaceDraft) change) {
    final d = state.draft;
    if (d == null) return;
    state = PlaceEditorState(
      draft: change(d),
      moveArmed: state.moveArmed,
      error: null,
    );
  }

  void armMove(bool on) {
    state = PlaceEditorState(draft: state.draft, moveArmed: on);
  }

  void cancel() => state = const PlaceEditorState();

  /// Sends the place; true when PA stored it.
  Future<bool> save() async {
    final d = state.draft;
    if (d == null || state.saving) return false;
    final problem = d.problem;
    if (problem != null) {
      state = PlaceEditorState(
        draft: d,
        moveArmed: state.moveArmed,
        error: problem,
      );
      return false;
    }
    state = PlaceEditorState(draft: d, saving: true);
    try {
      final now = _ref.read(placesClockProvider)();
      await _ref.read(placesRepositoryProvider).put(d.toPlace(now));
    } catch (e) {
      if (!mounted) return false;
      state = PlaceEditorState(draft: d, error: 'Nie zapisano: $e');
      return false;
    }
    if (!mounted) return true;
    state = const PlaceEditorState();
    _ref.invalidate(placesProvider);
    return true;
  }

  /// Deletes the saved place being edited; true when PA removed it.
  Future<bool> delete() async {
    final d = state.draft;
    if (d == null || d.isNew || state.saving) return false;
    state = PlaceEditorState(draft: d, saving: true);
    try {
      await _ref.read(placesRepositoryProvider).delete(d.id);
    } catch (e) {
      if (!mounted) return false;
      state = PlaceEditorState(draft: d, error: 'Nie usunięto: $e');
      return false;
    }
    if (!mounted) return true;
    state = const PlaceEditorState();
    _ref.invalidate(placesProvider);
    return true;
  }
}

final placeEditorProvider =
    StateNotifierProvider.autoDispose<PlaceEditor, PlaceEditorState>(
      PlaceEditor.new,
    );
