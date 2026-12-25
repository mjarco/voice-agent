import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pa_core/core/network/api_client.dart';
import 'package:pa_core/features/files/data/api_files_repository.dart';
import 'package:pa_core/features/files/domain/files_repository.dart';

/// Answers what the test queued and keeps every request, so the real
/// [ApiClient.sendRaw] runs: escaping, headers, bytes.
class _Adapter implements HttpClientAdapter {
  final requests = <RequestOptions>[];
  final bodies = <List<int>>[];
  final answers = <ResponseBody>[];
  DioException? throwing;

  void answer(
    int status, {
    Object? json,
    List<int>? bytes,
    Map<String, List<String>> headers = const {},
  }) {
    final data =
        bytes ?? (json == null ? <int>[] : utf8.encode(jsonEncode(json)));
    answers.add(
      ResponseBody.fromBytes(
        data,
        status,
        headers: {
          if (json != null) 'content-type': ['application/json'],
          ...headers,
        },
      ),
    );
  }

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    final body = <int>[];
    if (requestStream != null) {
      await for (final chunk in requestStream) {
        body.addAll(chunk);
      }
    }
    bodies.add(body);
    if (throwing != null) throw throwing!;
    return answers.removeAt(0);
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  late _Adapter adapter;
  late ApiFilesRepository repo;

  setUp(() {
    adapter = _Adapter();
    final dio = Dio()..httpClientAdapter = adapter;
    repo = ApiFilesRepository(
      ApiClient(dio: dio, baseUrl: 'http://pa/api/v1', token: 't0k'),
    );
  });

  Map<String, Object?> err(String code, String message) => {
    'data': null,
    'error': {'code': code, 'message': message},
  };

  group('list', () {
    test('the top lists docs and matters; folders before files', () async {
      adapter.answer(
        200,
        json: {
          'data': {
            'path': 'matters',
            'writable': true,
            'entries': [
              {
                'name': 'README.md',
                'kind': 'file',
                'size': 12,
                'modified': '2026-12-24T23:07:03Z',
                'etag': '"c-1"',
              },
              {
                'name': 'remont-kuchni',
                'kind': 'dir',
                'modified': '2026-12-24T23:07:20Z',
                'anchor': {'kind': 'matter', 'id': 'm1'},
              },
              {
                'name': '_loose',
                'kind': 'dir',
                'modified': '2026-12-24T23:04:13Z',
              },
            ],
          },
        },
      );
      final l = await repo.list('matters');
      expect(
        adapter.requests.single.uri.toString(),
        'http://pa/api/v1/files/matters',
      );
      expect(adapter.requests.single.headers['Authorization'], 'Bearer t0k');
      expect(l.writable, isTrue);
      expect(l.entries.map((e) => e.name), [
        '_loose',
        'remont-kuchni',
        'README.md',
      ]);
      expect(l.entries[1].anchor?.id, 'm1');
      expect(l.entries[2].etag, '"c-1"');
      expect(l.entries[2].isMarkdown, isTrue);
    });

    test('each segment is escaped on its own', () async {
      adapter.answer(
        200,
        json: {
          'data': {'path': 'x', 'writable': false, 'entries': []},
        },
      );
      await repo.list('matters/Remont łazienki/a#b');
      expect(
        adapter.requests.single.uri.path,
        '/api/v1/files/matters/Remont%20%C5%82azienki/a%23b',
      );
    });

    test('a file is not a folder', () async {
      adapter.answer(
        200,
        json: {
          'data': {'x': 1},
        },
      );
      expect(repo.list('matters/a.json'), throwsA(isA<FilesException>()));
    });

    test('404 and a network failure', () async {
      adapter.answer(404, json: err('not_found', 'no such file or folder'));
      await expectLater(
        repo.list('matters/nie'),
        throwsA(isA<FileNotFoundException>()),
      );
      adapter.throwing = DioException.connectionError(
        requestOptions: RequestOptions(),
        reason: 'refused',
      );
      await expectLater(
        repo.list('matters'),
        throwsA(isA<FilesUnavailableException>()),
      );
    });
  });

  group('read', () {
    test('bytes, type and version', () async {
      adapter.answer(
        200,
        bytes: utf8.encode('# Notatki'),
        headers: {
          'content-type': ['text/markdown; charset=utf-8'],
          'etag': ['"9-abc"'],
        },
      );
      final f = await repo.read('matters/remont-kuchni/notatki.md');
      expect(utf8.decode(f.bytes), '# Notatki');
      expect(f.etag, '"9-abc"');
      expect(f.contentType, startsWith('text/markdown'));
    });

    test('If-None-Match answered 304 is FileNotModified', () async {
      adapter.answer(304);
      await expectLater(
        repo.read('docs/a.md', ifNoneMatch: '"1-2"'),
        throwsA(isA<FileNotModified>()),
      );
      expect(adapter.requests.single.headers['If-None-Match'], '"1-2"');
    });
  });

  group('writes', () {
    test(
      'create sends If-None-Match: * and the bytes; the version comes back',
      () async {
        adapter.answer(
          201,
          json: {
            'data': {'name': 'n.md', 'kind': 'file'},
          },
          headers: {
            'etag': ['"2-x"'],
          },
        );
        final w = await repo.create('matters/n.md', utf8.encode('hi'));
        final rq = adapter.requests.single;
        expect(rq.method, 'PUT');
        expect(rq.headers['If-None-Match'], '*');
        expect(rq.headers.containsKey('If-Match'), isFalse);
        expect(adapter.bodies.single, utf8.encode('hi'));
        expect(w.etag, '"2-x"');
      },
    );

    test('create on a taken name: 412 exists', () async {
      adapter.answer(412, json: err('exists', 'the path exists'));
      await expectLater(
        repo.create('matters/n.md', [1]),
        throwsA(isA<FileExistsException>()),
      );
    });

    test(
      'replace sends If-Match; 412 changed is FileChangedException',
      () async {
        adapter.answer(
          412,
          json: err('changed', 'the file changed since it was read'),
        );
        await expectLater(
          repo.replace('matters/n.md', [1], etag: '"1-a"'),
          throwsA(
            isA<FileChangedException>().having(
              (e) => e.message,
              'message',
              contains('changed'),
            ),
          ),
        );
        expect(adapter.requests.single.headers['If-Match'], '"1-a"');
      },
    );

    test('428, 405, 413 by their types', () async {
      adapter
        ..answer(428, json: err('precondition_required', 'send If-None-Match'))
        ..answer(405, json: err('read_only', 'this folder is read-only'))
        ..answer(413, json: err('too_large', 'at most 100 MB'));
      await expectLater(
        repo.replace('matters/a', [1], etag: 'x'),
        throwsA(isA<FilePreconditionRequired>()),
      );
      await expectLater(
        repo.create('docs/a', [1]),
        throwsA(isA<FileReadOnlyException>()),
      );
      await expectLater(
        repo.create('matters/big', [1]),
        throwsA(isA<FileTooLargeException>()),
      );
    });

    test('mkdir is POST ?mkdir', () async {
      adapter.answer(
        201,
        json: {
          'data': {'name': 'nowy', 'kind': 'dir'},
        },
      );
      await repo.makeDir('matters/nowy');
      final rq = adapter.requests.single;
      expect(rq.method, 'POST');
      expect(rq.uri.queryParameters.containsKey('mkdir'), isTrue);
    });

    test('delete names the version; 204', () async {
      adapter.answer(204);
      await repo.delete('matters/n.md', etag: '"1-a"');
      expect(adapter.requests.single.method, 'DELETE');
      expect(adapter.requests.single.headers['If-Match'], '"1-a"');
    });
  });

  group('a matter or a commitment folder', () {
    test('none yet: path null', () async {
      adapter.answer(
        200,
        json: {
          'data': {'path': null, 'entries': []},
        },
      );
      final f = await repo.folderOf(const MatterFilesOwner('m1'));
      expect(adapter.requests.single.uri.path, '/api/v1/matters/m1/files');
      expect(f.path, isNull);
    });

    test('a commitment goes by its routine', () async {
      adapter.answer(
        200,
        json: {
          'data': {
            'path': 'matters/remont/zamowic-blat',
            'entries': [
              {
                'name': 'faktura.pdf',
                'kind': 'file',
                'size': 13,
                'modified': '2026-12-24T23:04:56Z',
                'etag': '"d-1"',
              },
            ],
          },
        },
      );
      final f = await repo.folderOf(const CommitmentFilesOwner('r1'));
      expect(adapter.requests.single.uri.path, '/api/v1/routines/r1/files');
      expect(f.path, 'matters/remont/zamowic-blat');
      expect(f.entries.single.name, 'faktura.pdf');
    });

    test('make the folder: 201 made, 200 existed', () async {
      adapter
        ..answer(
          201,
          json: {
            'data': {'path': 'matters/remont', 'entries': []},
          },
        )
        ..answer(
          200,
          json: {
            'data': {'path': 'matters/remont', 'entries': []},
          },
        );
      expect(
        await repo.makeFolderOf(const MatterFilesOwner('m1')),
        'matters/remont',
      );
      expect(
        await repo.makeFolderOf(const MatterFilesOwner('m1')),
        'matters/remont',
      );
      expect(
        adapter.requests.first.uri.path,
        '/api/v1/matters/m1/files/folder',
      );
    });

    test('a file into it: the landed path; 409 of a proposed matter', () async {
      adapter
        ..answer(
          201,
          json: {
            'data': {
              'path': 'matters/remont/zdjęcie 1.jpg',
              'name': 'zdjęcie 1.jpg',
              'kind': 'file',
            },
          },
          headers: {
            'etag': ['"3-z"'],
          },
        )
        ..answer(409, json: err('proposed', 'a proposed matter has no folder'));
      final w = await repo.putInto(
        const MatterFilesOwner('m1'),
        'zdjęcie 1.jpg',
        [1, 2, 3],
      );
      expect(
        adapter.requests.first.uri.path,
        '/api/v1/matters/m1/files/zdj%C4%99cie%201.jpg',
      );
      expect(adapter.requests.first.headers['If-None-Match'], '*');
      expect(w.path, 'matters/remont/zdjęcie 1.jpg');
      expect(w.etag, '"3-z"');
      await expectLater(
        repo.putInto(const MatterFilesOwner('m2'), 'a.md', [1]),
        throwsA(
          isA<FilesException>().having((e) => e.code, 'code', 'proposed'),
        ),
      );
    });
  });
}
