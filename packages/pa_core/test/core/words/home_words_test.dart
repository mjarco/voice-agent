import 'package:pa_core/core/models/home_thing.dart';
import 'package:pa_core/core/words/home_words.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> _thing(
  String name,
  String answer, {
  String since = '2026-12-28T12:00:00Z',
  int? days,
  Map<String, dynamic> more = const {},
}) => {
  'thing': name,
  'answer': answer,
  'how': 'bought',
  'since': since,
  'lasting': days == null,
  'days': ?days,
  ...more,
};

void main() {
  final things = HomeThing.listFrom([
    _thing('wiertarka', 'have', more: {'how': 'said', 'by_hand': true}),
    _thing('ser', 'maybe', days: 20),
    _thing(
      'mleko 2%',
      'maybe',
      days: 8,
      more: {
        'names': [
          {'name': 'mleko'},
          {'name': 'śmietanka', 'doubt': true},
        ],
      },
    ),
    _thing('chleb', 'gone', days: 3),
    _thing('syfon', 'have', more: {'bought_for': 'Kuchnia'}),
    _thing('kabel', 'unread'),
    _thing('taśma', 'gone', more: {'lasting': false}),
    _thing('coś', 'later'),
    'nonsense',
  ]);

  test('a later answer and nonsense are left out', () {
    expect(things.map((t) => t.name), isNot(contains('coś')));
    expect(things, hasLength(7));
  });

  test('the unsure stand first, the soonest to end before the rest', () {
    expect(
      [
        for (final (g, mine) in homeGroups(things, ' '))
          '${g.title}: ${mine.map((t) => t.name).join(', ')}',
      ],
      [
        'Może masz: mleko 2%, ser',
        'Masz: syfon, wiertarka',
        'Jeszcze nie ocenione: kabel',
        'Brak: chleb, taśma',
      ],
    );
  });

  test('a thing is found by a name taken for it', () {
    final found = homeGroups(things, 'smietan');
    expect(found.single.$2.single.name, 'mleko 2%');
    expect(homeGroups(things, 'rower'), isEmpty);
  });

  test('a name as typed', () {
    expect(knowsThing(things, ' Mleko 2% '), isTrue);
    expect(knowsThing(things, 'mleko'), isFalse);
    expect(knowsThing(things, 'tasma'), isFalse);
  });

  test('each says why', () {
    String of(String name) =>
        homeThingLine(things.firstWhere((t) => t.name == name));
    expect(of('mleko 2%'), 'kupione 28 grudnia · starcza na 8 dni, do 5 stycznia');
    expect(of('chleb'), 'ostatnio kupione 28 grudnia · zwykle starcza na 3 dni');
    expect(of('wiertarka'), 'mówisz, że jest, od 28 grudnia · nie zużywa się');
    expect(of('syfon'), 'kupione 28 grudnia · nie zużywa się · czeka na: Kuchnia');
    expect(
      of('taśma'),
      'ostatnio kupione 28 grudnia · nie wiadomo, na ile starcza',
    );
    expect(of('kabel'), 'kupione 28 grudnia · nie wiadomo, na ile starcza');
    expect(
      homeNamesLine(things.firstWhere((t) => t.name == 'mleko 2%')),
      'to samo co: mleko · może to samo co: śmietanka',
    );
    expect(homeNamesLine(things.first), isNull);
  });
}
