import 'package:pa_core/features/files/domain/files_repository.dart';

/// Where a new file goes: a folder of the tree, or the folder of a matter or
/// a commitment (made by PA on the first file, ADR-API-146). Shared by
/// desk-agent (F5) and the phone (F7).
sealed class FilesTarget {
  const FilesTarget();

  Future<WrittenFile> write(FilesRepository repo, String name, List<int> b);
}

class FolderTarget extends FilesTarget {
  const FolderTarget(this.path);
  final String path;

  @override
  Future<WrittenFile> write(FilesRepository repo, String name, List<int> b) =>
      repo.create(joinTreePath(path, name), b);
}

class OwnerTarget extends FilesTarget {
  const OwnerTarget(this.owner);
  final FilesOwner owner;

  @override
  Future<WrittenFile> write(FilesRepository repo, String name, List<int> b) =>
      repo.putInto(owner, name, b);
}

/// The most PA takes in one file (ADR-API-145).
const maxUploadBytes = 100 * 1024 * 1024;

/// What a failure of the tree says to the owner.
String filesErrorText(Object e) => switch (e) {
  FileChangedException() => 'Plik zmienił się, odkąd go wczytano.',
  FileExistsException() => 'Taka nazwa już jest w tym folderze.',
  FileReadOnlyException() => 'docs są tylko do odczytu.',
  FileTooLargeException() => 'Plik jest za duży (najwyżej 100 MB).',
  FileNotFoundException() => 'Nie ma takiego pliku ani folderu.',
  FilesException(code: 'proposed') =>
    'Proponowana sprawa nie ma jeszcze folderu: najpierw ją przyjmij.',
  FilesException(:final message) => message,
  _ => '$e',
};

/// [name] with ` (2)`, ` (3)`… before its extension.
String numberedName(String name, int n) {
  if (n <= 1) return name;
  final dot = name.lastIndexOf('.');
  if (dot <= 0) return '$name ($n)';
  return '${name.substring(0, dot)} ($n)${name.substring(dot)}';
}

/// Writes a new file under [name], or `name (2)`… when the name is taken:
/// an upload never replaces a file. The name it landed under is in the
/// result's path.
Future<WrittenFile> writeUnique(
  FilesRepository repo,
  FilesTarget target,
  String name,
  List<int> bytes,
) async {
  for (var n = 1; ; n++) {
    try {
      return await target.write(repo, numberedName(name, n), bytes);
    } on FileExistsException {
      if (n >= 50) rethrow;
    }
  }
}

/// A note's file name for [name] (`.md` added when missing) and its first
/// heading.
({String file, String body}) newNoteOf(String name) {
  final file = isMarkdownName(name) ? name : '$name.md';
  final title = file.replaceFirst(
    RegExp(r'\.(md|markdown)$', caseSensitive: false),
    '',
  );
  return (file: file, body: '# $title\n\n');
}

/// Why [v] is not a name for a new file or folder (null when it is).
String? fileNameProblem(String v) {
  final s = v.trim();
  if (s.isEmpty) return 'Podaj nazwę';
  if (s.contains('/') || s.contains('\\')) return 'Bez ukośnika';
  if (s.startsWith('.')) return 'Nazwa nie może zaczynać się kropką';
  return null;
}
