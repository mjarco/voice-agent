import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pa_core/core/models/mention.dart';
import 'package:pa_core/core/network/api_client.dart';
import 'package:pa_core/features/mentions/data/api_mentions.dart';

import 'package:desk_agent/core/mentions/linking_api_client.dart';
import 'package:desk_agent/core/mentions/mention_words.dart';
import 'package:desk_agent/core/mentions/mentions_provider.dart';

const _kitchen = MentionRef(MentionRef.matter, 'm1', 'Kuchnia');
const _bigos = MentionRef(MentionRef.recipe, 'r1', 'Bigos');

Mention _link(MentionRef to, List<String> found) => Mention(
  source: const MentionRef(MentionRef.commitment, 'k1'),
  target: to,
  label: to.name,
  found: found,
);

/// Answers by path and keeps what was sent.
class _Server implements HttpClientAdapter {
  _Server(this.answers);
  final Map<String, (int, Object?)> answers;
  final sent = <String>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions o,
    Stream<Uint8List>? _,
    Future<void>? _,
  ) async {
    final path = o.uri.path;
    sent.add(
      '${o.method} $path${o.uri.hasQuery ? '?${o.uri.query}' : ''} '
              '${o.data == null ? '' : jsonEncode(o.data)}'
          .trim(),
    );
    final (code, body) = answers[path] ?? (200, {'data': <Object?>[]});
    return ResponseBody.fromString(
      jsonEncode(body),
      code,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

(LinkingApiClient, _Server, PickedMentions) _client({
  Map<String, (int, Object?)> answers = const {},
  void Function()? onFailed,
  DateTime Function()? now,
}) {
  final server = _Server(answers);
  final picked = PickedMentions(now: now);
  return (
    LinkingApiClient(
      picked: picked,
      onFailed: onFailed,
      baseUrl: 'http://pa',
      dio: Dio(BaseOptions(validateStatus: (_) => true))
        ..httpClientAdapter = server,
    ),
    server,
    picked,
  );
}

void main() {
  group('cutByMentions', () {
    String cut(String text, List<Mention> links) => [
      for (final p in cutByMentions(text, links))
        p.target == null ? p.text : '<${p.text}:${p.target!.id}>',
    ].join();

    test('whole words, every time they stand, the longest first', () {
      final kitchen = _link(_kitchen, ['Kuchni']);
      expect(cut('do Kuchni i Kuchnia', [kitchen]), 'do <Kuchni:m1> i Kuchnia');
      expect(cut('Kuchni, Kuchni', [kitchen]), '<Kuchni:m1>, <Kuchni:m1>');
      expect(
        cut('Zupa krem', [
          _link(_kitchen, ['Zupa']),
          _link(_bigos, ['Zupa krem']),
        ]),
        '<Zupa krem:r1>',
      );
      expect(
        cut('Żółć i Żółćka', [
          _link(_bigos, ['Żółć']),
        ]),
        '<Żółć:r1> i Żółćka',
      );
      expect(cut('', [kitchen]), '');
    });

    test('markdown keeps its code, links and addresses', () {
      final links = [
        _link(_kitchen, ['Kuchnia']),
      ];
      expect(
        markdownWithMentions(
          '**Kuchnia** `Kuchnia` [Kuchnia](x) '
          'https://a.b/Kuchnia',
          links,
        ),
        '**[Kuchnia](pa:matter/m1)** `Kuchnia` [Kuchnia](x) '
        'https://a.b/Kuchnia',
      );
      expect(markdownWithMentions('Kuchnia', const []), 'Kuchnia');
      for (final kept in [
        '``a Kuchnia``',
        '[Kuchnia][k]',
        '[k]: http://x Kuchnia',
      ]) {
        expect(markdownWithMentions(kept, links), kept);
      }
      const over = 'Zupa **krem**';
      expect(
        markdownWithMentions(over, [
          _link(_bigos, ['Zupa **krem']),
        ]),
        over,
      );
    });
  });

  test('a link written in a file, and read back', () {
    expect(
      mentionInFile('matters/a/n.md', const MentionRef('matter', 'm', 'A [b]')),
      r'[A \[b\]](pa:matter/m)',
    );
    expect(
      mentionInFile(
        'matters/a/n.md',
        const MentionRef(MentionRef.file, 'matters/b/plan.md', 'plan'),
      ),
      '[plan](../b/plan.md)',
    );
    expect(mentionOfHref('pa:matter/m-1'), const MentionRef('matter', 'm-1'));
    expect(mentionOfHref('https://x.y'), isNull);
  });

  test('which thing a write changed', () {
    for (final (method, path, answer, want) in [
      (
        'POST',
        '/routines',
        {
          'data': {'id': 'a'},
        },
        'commitment/a',
      ),
      ('PATCH', '/routines/a', null, 'commitment/a'),
      ('POST', '/routines/a/progress', null, 'commitment/a'),
      ('POST', '/routines/a/resolve', null, 'null'),
      ('POST', '/pins/suggest', null, 'null'),
      (
        'POST',
        '/matters',
        {
          'data': {'id': 'b'},
        },
        'matter/b',
      ),
      (
        'POST',
        '/matters/b/entries',
        {
          'data': {'id': 'e'},
        },
        'matter/b',
      ),
      (
        'POST',
        '/pins',
        {
          'data': {'record_id': 'p'},
        },
        'pin/p',
      ),
      (
        'POST',
        '/shopping/items',
        {
          'data': {
            'item': {'id': 's'},
          },
        },
        'shopping/s',
      ),
      ('PUT', '/diet/own-meals/r', null, 'recipe/r'),
      (
        'POST',
        '/diet/meals',
        {
          'data': {'id': 'x'},
        },
        'null',
      ),
      ('DELETE', '/routines/a', null, 'null'),
      ('POST', '/routines', 'odd', 'null'),
    ]) {
      expect('${writtenThing(method, path, answer)}', want, reason: path);
    }
  });

  group('LinkingApiClient', () {
    Object field() => Object();

    test('a pick goes with the text of its own field, once', () async {
      final (api, server, picked) = _client();
      final f = field();
      picked
        ..add(f, 'Kuchnia', _kitchen, 'Kran do Kuchnia')
        ..wrote(f, 'Nowy kran do Kuchnia ');
      await api.postJson('/shopping/items', data: {'text': 'farba Kuchnia'});
      await api.postJson('/pins/propose', data: {'t': 'Nowy kran do Kuchnia'});
      expect(server.sent, hasLength(2));
      await api.patch('/routines/k1', data: {'name': 'Nowy kran do Kuchnia'});
      expect(
        server.sent.last,
        'POST /mentions {"source":{"kind":"commitment","id":"k1"},'
        '"links":[{"label":"Kuchnia","target":{"kind":"matter","id":"m1"}}]}',
      );
      await api.patch('/routines/k1', data: {'name': 'Nowy kran do Kuchnia'});
      expect(server.sent, hasLength(5));
    });

    test('whole words only, and the last pick of the same words', () async {
      final (_, _, picked) = _client();
      final f = field();
      picked
        ..add(f, 'Kran', _kitchen, 'Kran')
        ..wrote(f, 'Kranówka');
      // Personal-agent is asked, and says no.
      expect(picked.take(['Kranówka']).single.asPicked, isFalse);
      picked.add(f, 'Kran', _bigos, 'Kran');
      expect(picked.take(['Kran']).single.target, _bigos);
      expect(picked.isEmpty, isTrue);
    });

    test('an ending corrected before the save is for personal-agent to know; '
        'words taken out are no failure', () async {
      var failed = 0;
      final (api, server, picked) = _client(
        answers: {
          '/mentions': (422, {'error': <String, Object?>{}}),
        },
        onFailed: () => failed++,
      );
      final f = field();
      picked
        ..add(f, 'Kuchnia', _kitchen, 'Lista\nKran do Kuchnia\nkoniec')
        ..wrote(f, 'Lista\nKran do Kuchni\nkoniec')
        ..wrote(f, 'Nowa\nLista\nKran do Kuchni\nkoniec');
      await api.patch(
        '/routines/k1',
        data: {'description': 'Nowa\nLista\nKran do Kuchni\nkoniec'},
      );
      expect(server.sent.last, contains('"label":"Kuchnia"'));
      expect(server.sent.last, contains('"in":"Kran do Kuchni"'));
      expect(failed, 0);
    });

    test('the same line in two fields: the one written in last is saved', () {
      final (_, _, picked) = _client();
      final (step, item) = (field(), field());
      picked
        ..add(step, 'Kuchnia', _kitchen, 'Kuchnia')
        ..wrote(item, 'Kuchnia');
      expect(picked.take(['Kuchnia']), isEmpty);
      picked.wrote(item, '');
      expect(picked.take(['Kuchnia']), hasLength(1));
    });

    test('a field only shown, or saved and emptied, does not own a line', () {
      final (_, _, picked) = _client();
      final (step, item) = (field(), field());
      picked
        ..add(step, 'Kuchnia', _kitchen, 'Kuchnia')
        ..shown(field(), 'Kuchnia')
        ..add(item, 'Kuchnia', _bigos, 'Kuchnia');
      final first = picked.take(['Kuchnia']);
      expect(first.single.target, _bigos);
      picked
        ..saved(first)
        ..wrote(item, '');
      expect(picked.take(['Kuchnia']).single.target, _kitchen);
    });

    test('the last line taken out, and put back', () {
      final (_, _, picked) = _client();
      final f = field();
      picked
        ..add(f, 'Kuchnia', _kitchen, 'a\nKuchnia')
        ..wrote(f, 'a')
        ..wrote(f, 'ab');
      expect(picked.take(['ab']), isEmpty);
      picked.wrote(f, 'ab\nKuchnia');
      expect(picked.take(['ab\nKuchnia']), hasLength(1));
    });

    test('no order of edits breaks it, and words still there are kept', () {
      final random = Random(7);
      const parts = ['a', 'Kuchnia', 'do Kuchnia', 'do Kuchni', '', '- b'];
      for (var run = 0; run < 2000; run++) {
        final (_, _, picked) = _client();
        final fields = [field(), field()];
        String text() => [
          for (var i = random.nextInt(4); i >= 0; i--)
            parts[random.nextInt(parts.length)],
        ].join('\n');
        var back = <MentionPick>[];
        for (var step = 0; step < 12; step++) {
          final f = fields[random.nextInt(2)];
          final t = text();
          switch (random.nextInt(6)) {
            case 0:
              picked.add(f, 'Kuchnia', _kitchen, t);
            case 1:
              picked.left(f);
            case 2:
              picked.shown(f, t, draft: random.nextBool());
            case 3:
              back = picked.take([t]);
            case 4:
              picked.putBack(back);
            default:
              picked.wrote(f, t);
          }
        }
        final f = field();
        picked
          ..add(f, 'Kuchnia', _kitchen, 'x$run Kuchnia')
          ..wrote(f, '${text()}\nx$run Kuchnia');
        expect(
          picked.take(['x$run Kuchnia']).map((p) => p.target),
          contains(_kitchen),
        );
      }
    });

    test('a message given back late keeps its links', () {
      var now = DateTime(2027);
      final (_, _, picked) = _client(now: () => now);
      final chat = field();
      picked
        ..add(chat, 'Bigos', _bigos, 'o Bigos')
        ..wrote(chat, '');
      final sent = picked.take(['o Bigos']);
      now = now.add(const Duration(minutes: 2));
      picked
        ..left(field())
        ..wrote(chat, 'następna')
        ..putBack(sent)
        ..wrote(chat, 'o Bigos');
      expect(picked.take(['o Bigos']), hasLength(1));
    });

    test('cut and undone it stays; written anew after a send it does not', () {
      var now = DateTime(2027);
      final (_, _, picked) = _client(now: () => now);
      final f = field();
      picked
        ..add(f, 'Bigos', _bigos, 'zjeść Bigos')
        ..wrote(f, '')
        ..wrote(f, 'zjeść Bigos');
      now = now.add(const Duration(minutes: 1));
      expect(picked.take(['zjeść Bigos']), hasLength(1));
      picked
        ..add(f, 'Bigos', _bigos, 'zjeść Bigos')
        ..wrote(f, '')
        ..wrote(f, 'kupić Bigos');
      expect(picked.take(['kupić Bigos']), isEmpty);
    });

    test('two forms with the same name keep a link each', () {
      final (_, _, picked) = _client();
      picked
        ..add(field(), 'Dom', _kitchen, 'malowanie Dom')
        ..add(field(), 'Dom', _bigos, 'obiad Dom');
      expect(picked.take(['malowanie Dom']).single.target, _kitchen);
      expect(picked.take(['obiad Dom']).single.target, _bigos);
    });

    test('a text cut into steps, and one not saved', () async {
      final (api, server, picked) = _client(
        answers: {
          '/diet/own-meals/bad': (422, {'error': <String, Object?>{}}),
        },
      );
      picked.add(field(), 'Bigos', _bigos, 'Wyjąć Bigos\n- i Bigos podgrzać');
      final data = {
        'steps': ['Wyjąć Bigos\ni Bigos podgrzać'],
      };
      await api.request('PUT', '/diet/own-meals/bad', data: data);
      expect(server.sent, hasLength(1));
      await api.request('PUT', '/diet/own-meals/r2', data: data);
      expect(server.sent, hasLength(3));
    });

    test('a field gone or emptied waits for its save a moment only', () {
      var now = DateTime(2027);
      final (_, _, picked) = _client(now: () => now);
      final a = field();
      picked
        ..add(a, 'Bigos', _bigos, 'Bigos')
        ..wrote(a, '');
      expect(picked.take(['Bigos']), hasLength(1));
      picked
        ..add(a, 'Bigos', _bigos, 'Bigos')
        ..left(a);
      now = now.add(const Duration(minutes: 1));
      expect(picked.take(['Bigos']), isEmpty);
      // The same field shown again, or a kept draft in a new one.
      picked.shown(a, 'Bigos');
      expect(picked.take(['Bigos']), hasLength(1));
      picked
        ..add(a, 'Bigos', _bigos, 'Bigos')
        ..left(a);
      now = now.add(const Duration(minutes: 1));
      picked.shown(field(), 'Bigos');
      expect(picked.take(['Bigos']), isEmpty);
      picked.shown(field(), 'Bigos', draft: true);
      expect(picked.take(['Bigos']), hasLength(1));
    });

    test('links not kept are told; the text is saved all the same', () async {
      var failed = 0;
      final (api, _, picked) = _client(
        answers: {'/mentions': (500, null)},
        onFailed: () => failed++,
      );
      picked.add(field(), 'Bigos', _bigos, 'Bigos');
      final r = await api.patch('/routines/k1', data: {'name': 'Bigos'});
      expect((r is ApiSuccess, failed), (true, 1));
    });

    test(
      'a thing is not linked to itself; a triage writes of its subject',
      () async {
        final (api, server, picked) = _client(
          answers: {
            '/triages/t/moved': (
              200,
              {
                'data': {'subject_kind': 'task', 'subject_id': 'k9'},
              },
            ),
          },
        );
        picked.add(field(), 'Kuchnia', _kitchen, 'Kuchnia');
        await api.patch('/matters/m1', data: {'title': 'Kuchnia'});
        expect(server.sent, hasLength(1));
        picked.add(field(), 'Kuchnia', _kitchen, 'Kuchnia');
        await api.postJson('/triages/t/moved', data: {'text': 'Kuchnia'});
        expect(server.sent.last, contains('"id":"k9"'));
      },
    );
  });

  test('reads the links, and nothing from an older personal-agent', () async {
    final (api, server, _) = _client(
      answers: {
        '/mentions': (
          200,
          {
            'data': [
              {
                'source': {'kind': 'commitment', 'id': 'k', 'name': 'Kran'},
                'target': {'kind': 'matter', 'id': 'm1', 'name': 'Kuchnia'},
                'label': 'Kuchnia',
                'found': ['Kuchni'],
              },
              {'source': 'odd'},
            ],
          },
        ),
        '/mentions/targets': (404, null),
      },
    );
    final m = (await ApiMentions(api).all()).single;
    expect((m.target, m.target.name), (_kitchen, 'Kuchnia'));
    expect(m.found, ['Kuchni']);
    expect(await ApiMentions(api).targets(), isEmpty);
    expect(await ApiMentions(api).remove(m), isTrue);
    expect(server.sent.last, 'DELETE /mentions/commitment/k?label=Kuchnia');
  });
}
