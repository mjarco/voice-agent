import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:desk_agent/core/file_favourites.dart';

/// Ulubione of Pliki (F10): saved paths, the most recently visited first,
/// kept in the preferences.
void main() {
  var clock = DateTime(2026, 12, 25, 12);
  DateTime now() => clock = clock.add(const Duration(minutes: 1));

  Future<void> settle() => Future<void>.delayed(Duration.zero);

  test(
    'the star saves, a visit moves to the top, a second star removes',
    () async {
      SharedPreferences.setMockInitialValues({});
      final c = FileFavouritesController(
        SharedPreferences.getInstance,
        now: now,
      );
      await settle();
      c.toggle('matters/a', isDir: true);
      c.toggle('matters/b.md', isDir: false);
      c.toggle('docs/c', isDir: true);
      expect(c.state.map((f) => f.path), [
        'docs/c',
        'matters/b.md',
        'matters/a',
      ]);

      c.visited('matters/a');
      expect(c.state.map((f) => f.path), [
        'matters/a',
        'docs/c',
        'matters/b.md',
      ]);
      // A path not saved is not added by a visit.
      c.visited('matters/x');
      expect(c.state, hasLength(3));

      c.toggle('docs/c', isDir: true);
      expect(c.state.map((f) => f.path), ['matters/a', 'matters/b.md']);
      expect(c.contains('docs/c'), isFalse);
    },
  );

  test('the list survives a restart, in its order', () async {
    SharedPreferences.setMockInitialValues({});
    final c = FileFavouritesController(SharedPreferences.getInstance, now: now);
    await settle();
    c.toggle('matters/a', isDir: true);
    c.toggle('matters/b.md', isDir: false);
    c.visited('matters/a');
    await settle();

    final again = FileFavouritesController(
      SharedPreferences.getInstance,
      now: now,
    );
    await settle();
    expect(again.state.map((f) => (f.path, f.isDir)), [
      ('matters/a', true),
      ('matters/b.md', false),
    ]);
  });

  test(
    'a broken stored value gives an empty list, a broken entry is left out',
    () async {
      SharedPreferences.setMockInitialValues({
        FileFavouritesController.prefsKey: jsonEncode([
          {'path': 'matters/ok', 'dir': true, 'added': '2026-12-25T10:00:00'},
          {'path': '', 'added': '2026-12-25T10:00:00'},
          'nie',
        ]),
      });
      final c = FileFavouritesController(
        SharedPreferences.getInstance,
        now: now,
      );
      await settle();
      expect(c.state.map((f) => f.path), ['matters/ok']);

      SharedPreferences.setMockInitialValues({
        FileFavouritesController.prefsKey: '{zepsute',
      });
      final broken = FileFavouritesController(
        SharedPreferences.getInstance,
        now: now,
      );
      await settle();
      expect(broken.state, isEmpty);
    },
  );
}
