import 'package:flutter_test/flutter_test.dart';
import 'package:pa_core/features/files/domain/files_repository.dart';

void main() {
  const from = 'docs/explorations/2026-12/07-matter-files/drafts/02-x.md';

  test('a relative link resolves against the file\'s folder', () {
    expect(
      resolveTreeLink(from, '03-assignments.md'),
      'docs/explorations/2026-12/07-matter-files/drafts/03-assignments.md',
    );
    expect(
      resolveTreeLink(from, '../source/a.md#m10'),
      'docs/explorations/2026-12/07-matter-files/source/a.md',
    );
    expect(
      resolveTreeLink(from, './img/plan%201.png'),
      'docs/explorations/2026-12/07-matter-files/drafts/img/plan 1.png',
    );
  });

  test('a link from docs reaches matters, as in the workspace', () {
    expect(
      resolveTreeLink(from, '../../../../../matters/remont-kuchni/README.md'),
      'matters/remont-kuchni/README.md',
    );
  });

  test(
    'links that leave the tree or name another address are not followed',
    () {
      expect(resolveTreeLink(from, '../../../../../../etc/passwd'), isNull);
      expect(resolveTreeLink(from, 'https://example.com/a.png'), isNull);
      expect(resolveTreeLink(from, 'mailto:a@b.c'), isNull);
      expect(resolveTreeLink(from, '//evil.example/x'), isNull);
      expect(resolveTreeLink(from, '#heading'), isNull);
      expect(resolveTreeLink(from, 'file:///etc/passwd'), isNull);
    },
  );

  test('a root-absolute link starts at the top', () {
    expect(resolveTreeLink(from, '/matters/a.md'), 'matters/a.md');
  });

  test('paths', () {
    expect(joinTreePath('', 'docs'), 'docs');
    expect(joinTreePath('matters', 'a.md'), 'matters/a.md');
    expect(parentTreePath('matters/a.md'), 'matters');
    expect(parentTreePath('docs'), '');
    expect(baseTreeName('matters/x/a.md'), 'a.md');
    expect(isMarkdownName('A.MD'), isTrue);
    expect(isImageName('z.JPeg'), isTrue);
  });
}
