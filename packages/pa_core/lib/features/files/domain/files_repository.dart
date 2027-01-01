import 'dart:typed_data';

/// The owner's file tree that personal-agent serves (ADR-API-144/145/146):
/// `docs` (read-only) and `matters` side by side under one top, and the folder
/// of a matter or a commitment inside `matters`.
///
/// Paths are tree paths, segments joined by `/` with no leading slash:
/// `''` is the top, `matters/remont-kuchni/notatki.md` a file.

/// What a folder's entry is anchored to: the matter or commitment whose
/// folder it is (`.anchor.yaml`, ADR-API-146).
class FileAnchor {
  const FileAnchor({required this.kind, required this.id});

  /// `matter` or `commitment`.
  final String kind;
  final String id;

  static FileAnchor? fromMap(Object? m) {
    if (m is! Map) return null;
    final kind = m['kind'], id = m['id'];
    if (kind is! String || id is! String) return null;
    return FileAnchor(kind: kind, id: id);
  }
}

/// One file or folder in a listing.
class FileEntry {
  const FileEntry({
    required this.name,
    required this.isDir,
    this.size = 0,
    this.modified,
    this.etag,
    this.anchor,
  });

  final String name;
  final bool isDir;
  final int size;
  final DateTime? modified;

  /// The version of a file, as PA writes it (`"<size>-<mtime>"`, quotes
  /// included); null for a folder.
  final String? etag;
  final FileAnchor? anchor;

  bool get isMarkdown => isMarkdownName(name);

  factory FileEntry.fromMap(Map<String, dynamic> m) => FileEntry(
    name: m['name'] as String? ?? '',
    isDir: m['kind'] == 'dir',
    size: (m['size'] as num?)?.toInt() ?? 0,
    modified: DateTime.tryParse(m['modified'] as String? ?? '')?.toLocal(),
    etag: m['etag'] as String?,
    anchor: FileAnchor.fromMap(m['anchor']),
  );
}

/// A folder's content.
class FolderListing {
  const FolderListing({
    required this.path,
    required this.writable,
    required this.entries,
  });

  /// The folder's tree path; `''` for the top.
  final String path;

  /// Whether files may be written here (`matters`, not `docs`).
  final bool writable;

  /// Folders first, then files, each by name.
  final List<FileEntry> entries;
}

/// A file's bytes as read, with the version a save must name.
class FileContent {
  const FileContent({
    required this.path,
    required this.bytes,
    this.contentType,
    this.etag,
  });

  final String path;
  final Uint8List bytes;
  final String? contentType;
  final String? etag;
}

/// Whose folder: a matter's or a commitment's (a routine in PA's API).
sealed class FilesOwner {
  const FilesOwner(this.id);
  final String id;

  @override
  bool operator ==(Object other) =>
      other.runtimeType == runtimeType && other is FilesOwner && other.id == id;

  @override
  int get hashCode => Object.hash(runtimeType, id);
}

class MatterFilesOwner extends FilesOwner {
  const MatterFilesOwner(super.id);
}

class CommitmentFilesOwner extends FilesOwner {
  const CommitmentFilesOwner(super.id);
}

/// The folder of a matter or a commitment. [path] is null while it has none
/// (PA makes it on the first file, or on [FilesRepository.makeFolderOf]).
class OwnerFolder {
  const OwnerFolder({required this.path, required this.entries});

  final String? path;
  final List<FileEntry> entries;
}

/// A file written: where it landed and its new version.
class WrittenFile {
  const WrittenFile({required this.path, this.etag});

  final String path;
  final String? etag;
}

abstract class FilesRepository {
  /// The folder at [path]; `''` lists the two roots.
  Future<FolderListing> list(String path);

  /// The file at [path]. With [ifNoneMatch], an unchanged file throws
  /// [FileNotModified].
  Future<FileContent> read(String path, {String? ifNoneMatch});

  /// A new file; [FileExistsException] when the path is taken.
  Future<WrittenFile> create(String path, List<int> bytes);

  /// Replaces the file read as [etag]; [FileChangedException] when it
  /// changed since.
  Future<WrittenFile> replace(
    String path,
    List<int> bytes, {
    required String etag,
  });

  /// A new folder whose parent exists.
  Future<void> makeDir(String path);

  /// Moves a file or a folder to the bin (`.trash/`). A file may name the
  /// version read; a folder takes `*`.
  Future<void> delete(String path, {String etag = '*'});

  /// The folder of [owner], null path when it has none yet.
  Future<OwnerFolder> folderOf(FilesOwner owner);

  /// Makes the folder of [owner] (and its parents' folders) when missing.
  Future<String> makeFolderOf(FilesOwner owner);

  /// Writes [name] (may hold `/`) into [owner]'s folder, making the folder
  /// first: a new file, or the one read as [etag].
  Future<WrittenFile> putInto(
    FilesOwner owner,
    String name,
    List<int> bytes, {
    String? etag,
  });
}

/// Whether [name] is a markdown file, by its extension.
bool isMarkdownName(String name) {
  final n = name.toLowerCase();
  return n.endsWith('.md') || n.endsWith('.markdown');
}

/// Whether [name] is an image the clients show inline.
bool isImageName(String name) {
  final n = name.toLowerCase();
  return const [
    '.png',
    '.jpg',
    '.jpeg',
    '.gif',
    '.webp',
    '.bmp',
  ].any(n.endsWith);
}

/// The tree path of [target], a relative (or root-absolute `/…`) link written
/// in the file at [from]. Null for a link that leaves the tree (`..` past the
/// top), an address with a scheme (`https:`, `mailto:`), or a bare fragment.
/// The fragment and query are dropped; `%xx` escapes are decoded.
String? resolveTreeLink(String from, String target) {
  var t = target.trim();
  if (t.isEmpty || t.startsWith('#')) return null;
  if (RegExp(r'^[a-zA-Z][a-zA-Z0-9+.-]*:').hasMatch(t)) return null;
  if (t.startsWith('//')) return null;
  final cut = t.indexOf(RegExp('[?#]'));
  if (cut >= 0) t = t.substring(0, cut);
  try {
    t = Uri.decodeComponent(t);
  } on ArgumentError {
    return null;
  }
  final base = t.startsWith('/') ? <String>[] : _dirOf(from);
  final out = [...base];
  for (final seg in t.split('/')) {
    if (seg.isEmpty || seg == '.') continue;
    if (seg == '..') {
      if (out.isEmpty) return null;
      out.removeLast();
      continue;
    }
    out.add(seg);
  }
  return out.join('/');
}

/// The link to the tree path [to] as written in the file at [from]: relative,
/// so it holds outside the app too; [resolveTreeLink] reads it back. What
/// would end a markdown link early is escaped.
String relativeTreeLink(String from, String to) {
  final base = _dirOf(from);
  final target = to.split('/').where((s) => s.isNotEmpty).toList();
  var same = 0;
  while (same < base.length &&
      same < target.length - 1 &&
      base[same] == target[same]) {
    same++;
  }
  return [
    for (var i = same; i < base.length; i++) '..',
    for (final s in target.skip(same)) Uri.encodeComponent(s)
        .replaceAll('(', '%28')
        .replaceAll(')', '%29'),
  ].join('/');
}

List<String> _dirOf(String path) {
  final segs = path.split('/').where((s) => s.isNotEmpty).toList();
  if (segs.isNotEmpty) segs.removeLast();
  return segs;
}

/// The tree path of [name] inside [folder].
String joinTreePath(String folder, String name) =>
    folder.isEmpty ? name : '$folder/$name';

/// The folder part of [path] (`''` at the top).
String parentTreePath(String path) {
  final i = path.lastIndexOf('/');
  return i < 0 ? '' : path.substring(0, i);
}

/// The last segment of [path].
String baseTreeName(String path) {
  final i = path.lastIndexOf('/');
  return i < 0 ? path : path.substring(i + 1);
}

// ── Failures ────────────────────────────────────────────────────────────────

/// A refusal or failure of the file tree, with PA's code and message.
class FilesException implements Exception {
  const FilesException(this.message, {this.status = 0, this.code = ''});

  final String message;
  final int status;
  final String code;

  @override
  String toString() => message;
}

/// 404: no such file or folder (or a hidden one).
class FileNotFoundException extends FilesException {
  const FileNotFoundException(super.message, {super.status = 404, super.code});
}

/// 412 `changed`: the file changed since it was read. Reload, then save.
class FileChangedException extends FilesException {
  const FileChangedException(super.message, {super.status = 412, super.code});
}

/// 412 `exists`: a new file or folder whose name is taken.
class FileExistsException extends FilesException {
  const FileExistsException(super.message, {super.status = 412, super.code});
}

/// 405 `read_only`: a write in `docs`.
class FileReadOnlyException extends FilesException {
  const FileReadOnlyException(super.message, {super.status = 405, super.code});
}

/// 428: a write sent without its precondition (a client bug).
class FilePreconditionRequired extends FilesException {
  const FilePreconditionRequired(
    super.message, {
    super.status = 428,
    super.code,
  });
}

/// 413: over the size PA takes (100 MB).
class FileTooLargeException extends FilesException {
  const FileTooLargeException(super.message, {super.status = 413, super.code});
}

/// No answer (network), or a server error: worth trying again.
class FilesUnavailableException extends FilesException {
  const FilesUnavailableException(super.message, {super.status, super.code});
}

/// 304 to a read with `If-None-Match`: the copy held is current.
class FileNotModified implements Exception {
  const FileNotModified();
}
