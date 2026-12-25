import 'dart:convert';
import 'dart:typed_data';

import 'package:pa_core/core/network/api_client.dart';
import 'package:pa_core/features/files/domain/files_repository.dart';

/// [FilesRepository] over personal-agent's routes: `/files/{path...}` for the
/// tree (ADR-API-144, writes ADR-API-145) and `/{matters,routines}/{id}/files`
/// for a folder of a matter or a commitment (ADR-API-146). Every path segment
/// is escaped on its own, so a name with a space, `#` or `ą` reaches PA as is.
class ApiFilesRepository implements FilesRepository {
  ApiFilesRepository(this._api);

  final ApiClient _api;

  static String _escape(String path) => path
      .split('/')
      .where((s) => s.isNotEmpty)
      .map(Uri.encodeComponent)
      .join('/');

  static String _filesPath(String path) => '/files/${_escape(path)}';

  static String _ownerPath(FilesOwner owner) => switch (owner) {
    MatterFilesOwner(:final id) => '/matters/${Uri.encodeComponent(id)}/files',
    CommitmentFilesOwner(:final id) =>
      '/routines/${Uri.encodeComponent(id)}/files',
  };

  @override
  Future<FolderListing> list(String path) async {
    final r = await _api.sendRaw('GET', _filesPath(path));
    final data = _data(r, 200);
    if (data is! Map<String, dynamic> || data['entries'] is! List) {
      // A file, not a folder (a JSON file answers JSON too, without entries).
      throw FilesException('Not a folder: $path', code: 'not_a_folder');
    }
    return FolderListing(
      path: data['path'] as String? ?? path,
      writable: data['writable'] == true,
      entries: _entries(data['entries']),
    );
  }

  @override
  Future<FileContent> read(String path, {String? ifNoneMatch}) async {
    final r = await _api.sendRaw(
      'GET',
      _filesPath(path),
      headers: {'If-None-Match': ?ifNoneMatch},
    );
    if (r.status == 304) throw const FileNotModified();
    if (r.status != 200) _fail(r);
    return FileContent(
      path: path,
      bytes: Uint8List.fromList(r.bytes),
      contentType: r.header('content-type'),
      etag: r.header('etag'),
    );
  }

  @override
  Future<WrittenFile> create(String path, List<int> bytes) =>
      _put(_filesPath(path), bytes, {'If-None-Match': '*'}, 201, path);

  @override
  Future<WrittenFile> replace(
    String path,
    List<int> bytes, {
    required String etag,
  }) => _put(_filesPath(path), bytes, {'If-Match': etag}, 200, path);

  @override
  Future<void> makeDir(String path) async {
    final r = await _api.sendRaw(
      'POST',
      _filesPath(path),
      queryParameters: {'mkdir': ''},
    );
    _data(r, 201);
  }

  @override
  Future<void> delete(String path, {String etag = '*'}) async {
    final r = await _api.sendRaw(
      'DELETE',
      _filesPath(path),
      headers: {'If-Match': etag},
    );
    if (r.status != 204) _fail(r);
  }

  @override
  Future<OwnerFolder> folderOf(FilesOwner owner) async {
    final r = await _api.sendRaw('GET', _ownerPath(owner));
    final data = _data(r, 200);
    if (data is! Map<String, dynamic>) throw _envelopeMissing();
    return OwnerFolder(
      path: data['path'] as String?,
      entries: _entries(data['entries']),
    );
  }

  @override
  Future<String> makeFolderOf(FilesOwner owner) async {
    final r = await _api.sendRaw('POST', '${_ownerPath(owner)}/folder');
    final data = _data(r, r.status == 200 ? 200 : 201);
    final path = data is Map<String, dynamic> ? data['path'] : null;
    if (path is! String) throw _envelopeMissing();
    return path;
  }

  @override
  Future<WrittenFile> putInto(
    FilesOwner owner,
    String name,
    List<int> bytes, {
    String? etag,
  }) async {
    final r = await _api.sendRaw(
      'PUT',
      '${_ownerPath(owner)}/${_escape(name)}',
      body: bytes,
      headers: etag == null ? {'If-None-Match': '*'} : {'If-Match': etag},
    );
    final data = _data(r, etag == null ? 201 : 200);
    final path = data is Map<String, dynamic> ? data['path'] : null;
    if (path is! String) throw _envelopeMissing();
    return WrittenFile(path: path, etag: r.header('etag'));
  }

  Future<WrittenFile> _put(
    String route,
    List<int> bytes,
    Map<String, String> pre,
    int ok,
    String path,
  ) async {
    final r = await _api.sendRaw('PUT', route, body: bytes, headers: pre);
    _data(r, ok);
    return WrittenFile(path: path, etag: r.header('etag'));
  }

  static List<FileEntry> _entries(Object? list) {
    final out = [
      if (list is List)
        for (final e in list.whereType<Map<String, dynamic>>())
          FileEntry.fromMap(e),
    ];
    out.sort((a, b) {
      if (a.isDir != b.isDir) return a.isDir ? -1 : 1;
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
    return out;
  }

  /// The `data` of a JSON answer with status [ok]; any other status throws.
  static Object? _data(RawResponse r, int ok) {
    if (r.status != ok) _fail(r);
    if (r.bytes.isEmpty) return null;
    try {
      final body = jsonDecode(utf8.decode(r.bytes));
      return body is Map<String, dynamic> ? body['data'] : null;
    } on FormatException {
      return null;
    }
  }

  static FilesException _envelopeMissing() =>
      const FilesException('Missing data envelope', code: 'bad_answer');

  /// Throws the failure [r] says, by its status and PA's error code.
  static Never _fail(RawResponse r) {
    if (r.status == 0) {
      throw FilesUnavailableException(
        'Nie ma połączenia z personal-agentem (${r.failure ?? 'brak odpowiedzi'})',
      );
    }
    var code = '';
    var message = 'HTTP ${r.status}';
    try {
      final body = jsonDecode(utf8.decode(r.bytes));
      final error = body is Map ? body['error'] : null;
      if (error is Map) {
        code = error['code'] as String? ?? '';
        message = error['message'] as String? ?? message;
      }
    } on FormatException {
      // Not JSON: the status says it.
    }
    final s = r.status;
    switch (s) {
      case 404:
        throw FileNotFoundException(message, code: code);
      case 405:
        throw FileReadOnlyException(message, code: code);
      case 412:
        if (code == 'exists') throw FileExistsException(message, code: code);
        throw FileChangedException(message, code: code);
      case 413:
        throw FileTooLargeException(message, code: code);
      case 428:
        throw FilePreconditionRequired(message, code: code);
    }
    if (s == 408 || s == 429 || s >= 500) {
      throw FilesUnavailableException(message, status: s, code: code);
    }
    throw FilesException(message, status: s, code: code);
  }
}
