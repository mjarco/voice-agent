import 'package:flutter_test/flutter_test.dart';
import 'package:pa_core/features/files/domain/files_repository.dart';

import 'package:desk_agent/core/files_provider.dart';
import 'package:pa_core/core/words/fuzzy_search.dart';
import 'package:desk_agent/features/journal/link_picker.dart';

TreeFile _f(String path, [int day = 1]) => (
  path: path,
  entry: FileEntry(
    name: baseTreeName(path),
    isDir: false,
    modified: DateTime(2026, 12, day),
  ),
);

void main() {
  const week = 'matters/dziennik/2026/2026-W53.md';

  test(
    'fuzzy: whole words first, then letters in order; no scattered ones',
    () {
      expect(fuzzyScore('remont', 'Remont łazienki'), isNotNull);
      expect(fuzzyScore('lazienki rem', 'Remont łazienki'), isNotNull);
      expect(fuzzyScore('rmnt', 'Remont łazienki'), isNotNull);
      expect(fuzzyScore('rmnt', 'rower mamy na tydzień'), isNull);
      expect(
        fuzzyScore('plan', 'plan')!,
        greaterThan(fuzzyScore('plan', 'nowy plan')!),
      );
    },
  );

  test('the name counts before the folder, then the last change', () {
    final files = [
      _f('matters/plytki/wycena.md', 9),
      _f('matters/remont/plytki.md', 2),
      _f('matters/remont/plytki-2.md', 5),
    ];
    expect(findFiles(files, 'płytki').map((f) => f.path), [
      'matters/remont/plytki-2.md',
      'matters/remont/plytki.md',
      'matters/plytki/wycena.md',
    ]);
    expect(findFiles(files, '').first.path, 'matters/plytki/wycena.md');
  });

  test('a link reads back to what it names', () {
    for (final to in [
      'matters/remont łazienki/Wycena (nowa) 50%.md',
      'matters/dziennik/2026/2026-W52.md',
      'matters/dziennik/2025/2025-W01.md',
    ]) {
      final link = markdownLink(week, to, 'a [b]');
      expect(link, startsWith(r'[a \[b\]]('));
      final href = link.substring(link.indexOf('](') + 2, link.length - 1);
      expect(href, isNot(matches(r'[ ()]')));
      expect(resolveTreeLink(week, href), to);
    }
    expect(
      linkLabel('matters/dziennik/2026/2026-W02.md'),
      'Dziennik, tydzień 2 (2026)',
    );
    expect(linkLabel('matters/a/plan.pdf'), 'plan.pdf');
    expect(linkLabel('matters/a/plan.md'), 'plan');
  });
}
