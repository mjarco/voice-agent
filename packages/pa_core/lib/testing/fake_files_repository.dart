import 'dart:convert';
import 'dart:typed_data';

import 'package:pa_core/features/files/domain/files_repository.dart';

/// An in-memory file tree for the apps' tests: files by tree path, versions
/// that change on every write, the preconditions of ADR-API-145, and an
/// owner's folder made on its first file.
class FakeFilesRepository implements FilesRepository {
  FakeFilesRepository({Map<String, String> files = const {}}) {
    files.forEach((p, t) => put(p, utf8.encode(t)));
  }

  final Map<String, Uint8List> _files = {};
  final Map<String, String> _etags = {};
  final Set<String> _dirs = {'docs', 'matters'};
  final Map<FilesOwner, String> ownerFolders = {};
  final List<String> calls = [];
  var _version = 0;

  /// The folder PA would make for an owner on its first file.
  String Function(FilesOwner owner) folderFor = (o) => 'matters/${o.id}';

  String? etagOf(String path) => _etags[path];
  String? textOf(String path) =>
      _files[path] == null ? null : utf8.decode(_files[path]!);

  /// Writes behind the client's back (another device), changing the version.
  void put(String path, List<int> bytes) {
    _files[path] = Uint8List.fromList(bytes);
    _etags[path] = '"${bytes.length}-${++_version}"';
    var p = parentTreePath(path);
    while (p.isNotEmpty) {
      _dirs.add(p);
      p = parentTreePath(p);
    }
  }

  List<FileEntry> _entriesOf(String folder) {
    final out = <FileEntry>[];
    final prefix = folder.isEmpty ? '' : '$folder/';
    for (final d in _dirs) {
      if (d.startsWith(prefix) &&
          !d.substring(prefix.length).contains('/') &&
          d != folder) {
        out.add(FileEntry(name: d.substring(prefix.length), isDir: true));
      }
    }
    _files.forEach((p, b) {
      if (p.startsWith(prefix) && !p.substring(prefix.length).contains('/')) {
        out.add(
          FileEntry(
            name: p.substring(prefix.length),
            isDir: false,
            size: b.length,
            etag: _etags[p],
          ),
        );
      }
    });
    out.sort(
      (a, b) =>
          a.isDir != b.isDir ? (a.isDir ? -1 : 1) : a.name.compareTo(b.name),
    );
    return out;
  }

  @override
  Future<FolderListing> list(String path) async {
    calls.add('list $path');
    if (path.isNotEmpty && !_dirs.contains(path)) {
      throw const FileNotFoundException('no such folder');
    }
    return FolderListing(
      path: path,
      writable: path.startsWith('matters'),
      entries: _entriesOf(path),
    );
  }

  @override
  Future<FileContent> read(String path, {String? ifNoneMatch}) async {
    calls.add('read $path');
    final b = _files[path];
    if (b == null) throw const FileNotFoundException('no such file');
    if (ifNoneMatch != null && ifNoneMatch == _etags[path]) {
      throw const FileNotModified();
    }
    return FileContent(path: path, bytes: b, etag: _etags[path]);
  }

  void _writable(String path) {
    if (!path.startsWith('matters/')) {
      throw const FileReadOnlyException('read-only');
    }
  }

  @override
  Future<WrittenFile> create(String path, List<int> bytes) async {
    calls.add('create $path');
    _writable(path);
    if (_files.containsKey(path)) {
      throw const FileExistsException('the path exists', code: 'exists');
    }
    put(path, bytes);
    return WrittenFile(path: path, etag: _etags[path]);
  }

  @override
  Future<WrittenFile> replace(
    String path,
    List<int> bytes, {
    required String etag,
  }) async {
    calls.add('replace $path $etag');
    _writable(path);
    // As PA: a file that is gone is 404, not 412.
    if (!_etags.containsKey(path)) {
      throw const FileNotFoundException('not found', code: 'not_found');
    }
    if (_etags[path] != etag) {
      throw const FileChangedException('changed', code: 'changed');
    }
    put(path, bytes);
    return WrittenFile(path: path, etag: _etags[path]);
  }

  @override
  Future<void> makeDir(String path) async {
    calls.add('mkdir $path');
    _writable(path);
    if (_dirs.contains(path)) {
      throw const FileExistsException('exists', code: 'exists');
    }
    _dirs.add(path);
  }

  @override
  Future<void> delete(String path, {String etag = '*'}) async {
    calls.add('delete $path $etag');
    _writable(path);
    if (_files.remove(path) == null && !_dirs.remove(path)) {
      throw const FileNotFoundException('no such file');
    }
  }

  @override
  Future<OwnerFolder> folderOf(FilesOwner owner) async {
    calls.add('folderOf ${owner.id}');
    final p = ownerFolders[owner];
    return OwnerFolder(path: p, entries: p == null ? const [] : _entriesOf(p));
  }

  @override
  Future<String> makeFolderOf(FilesOwner owner) async {
    final p = ownerFolders[owner] ??= folderFor(owner);
    _dirs.add(p);
    return p;
  }

  @override
  Future<WrittenFile> putInto(
    FilesOwner owner,
    String name,
    List<int> bytes, {
    String? etag,
  }) async {
    final folder = await makeFolderOf(owner);
    final path = joinTreePath(folder, name);
    return etag == null
        ? create(path, bytes)
        : replace(path, bytes, etag: etag);
  }
}
