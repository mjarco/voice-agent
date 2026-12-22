import 'package:flutter_test/flutter_test.dart';

import 'package:desk_agent/features/places/place_editor.dart';

void main() {
  test('a decimal may be typed with a comma; junk is not a number', () {
    expect(parseDecimal(' 52,2297 '), 52.2297);
    expect(parseDecimal('21.0122'), 21.0122);
    expect(parseDecimal(''), isNull);
    expect(parseDecimal('abc'), isNull);
  });

  test('tags drop blanks and repeats, whatever their case', () {
    expect(parseTags('sklep, , Sklep,galeria ,'), ['sklep', 'galeria']);
    expect(parseTags(''), isEmpty);
  });

  test('a new draft is rounded to about 10 cm and has the default radius',
      () {
    final d = PlaceDraft.newAt(52.123456789, 21.987654321, id: 'x');
    expect(d.latText, '52.123457');
    expect(d.lonText, '21.987654');
    expect(d.radiusM, 150);
    expect(d.isNew, isTrue);
  });

  test('a position out of range is no position', () {
    final d = PlaceDraft.newAt(0, 0, id: 'x')
        .copyWith(name: 'A', latText: '91', lonText: '10');
    expect(d.latitude, isNull);
    expect(d.problem, startsWith('Szerokość i długość'));
  });
}
