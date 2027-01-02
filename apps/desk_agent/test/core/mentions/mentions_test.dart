import 'dart:convert';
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
    test('keeps the picks standing in a saved text, each once', () async {
      final (api, server, picked) = _client();
      picked
        ..add('Kuchnia', _kitchen)
        ..add('Bigos', _bigos);
      await api.patch('/routines/k1', data: {'name': 'Kran do Kuchnia'});
      expect(
        server.sent.last,
        'POST /mentions {"source":{"kind":"commitment","id":"k1"},'
        '"links":[{"label":"Kuchnia","target":{"kind":"matter","id":"m1"}}]}',
      );
      await api.patch('/routines/k1', data: {'name': 'Kran do Kuchnia'});
      expect(server.sent, hasLength(3));
    });

    test('a text in the steps counts, one not saved does not', () async {
      final (api, server, picked) = _client(
        answers: {
          '/routines/bad': (422, {'error': <String, Object?>{}}),
        },
      );
      picked.add('Bigos', _bigos);
      await api.patch('/routines/bad', data: {'name': 'Bigos'});
      expect(server.sent, hasLength(1));
      await api.patch(
        '/routines/k1',
        data: {
          'steps': [
            {'text': 'ugotować Bigos'},
          ],
        },
      );
      expect(server.sent, hasLength(3));
    });

    test('a pick whose field is long gone links nothing', () async {
      var now = DateTime(2027);
      final (api, server, picked) = _client(now: () => now);
      picked
        ..add('Bigos', _bigos)
        ..expire(['Bigos']);
      now = now.add(const Duration(minutes: 1));
      await api.patch('/routines/k1', data: {'name': 'Bigos'});
      expect(server.sent, hasLength(1));
    });

    test('links not kept are told; the text is saved all the same', () async {
      var failed = 0;
      final (api, _, picked) = _client(
        answers: {'/mentions': (500, null)},
        onFailed: () => failed++,
      );
      picked.add('Bigos', _bigos);
      final r = await api.patch('/routines/k1', data: {'name': 'Bigos'});
      expect((r is ApiSuccess, failed), (true, 1));
    });

    test('a thing is not linked to itself', () async {
      final (api, server, picked) = _client();
      picked.add('Kuchnia', _kitchen);
      await api.patch('/matters/m1', data: {'title': 'Kuchnia'});
      expect(server.sent, hasLength(1));
    });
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
