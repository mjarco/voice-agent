import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pa_core/core/models/opened.dart';
import 'package:pa_core/core/openings/opening_watch.dart';
import 'package:pa_core/features/files/domain/file_writes.dart';
import 'package:pa_core/features/files/domain/files_repository.dart';
import 'package:voice_agent/features/files/data/file_picking.dart';
import 'package:voice_agent/features/files/presentation/file_actions.dart';
import 'package:voice_agent/features/files/presentation/files_providers.dart';
import 'package:voice_agent/features/files/presentation/tree_markdown.dart';
import 'package:voice_agent/core/widgets/mention_text.dart';
import 'package:pa_core/core/models/mention.dart';

/// Opens a path of the tree: a folder as a list, markdown and images in the
/// app, anything else in another app of the phone. Pushed over the whole app
/// (the root navigator), so the editor has the screen and Back returns.
Future<void> openTreePath(
  BuildContext context,
  WidgetRef ref,
  String path, {
  bool? isDir,
  bool edit = false,
}) async {
  final nav = Navigator.of(context, rootNavigator: true);
  final dir = isDir ?? !baseTreeName(path).contains('.');
  final name = baseTreeName(path);
  if (dir || path.isEmpty) {
    await nav.push(
      MaterialPageRoute<void>(builder: (_) => FolderScreen(path: path)),
    );
  } else if (isMarkdownName(name) || isImageName(name)) {
    await nav.push(
      MaterialPageRoute<void>(
        builder: (_) => FileScreen(path: path, edit: edit),
      ),
    );
  } else {
    await openInOtherApp(context, ref, path);
  }
}

/// Adds what [askAddition] picks to [target]; a new note opens in the
/// editor.
Future<void> addTo(
  BuildContext context,
  WidgetRef ref,
  FilesTarget target,
) async {
  final a = await askAddition(context);
  if (a == null || !context.mounted) return;
  switch (a) {
    case FilesAddition.note:
      final path = await newNote(context, ref, target);
      if (path != null && context.mounted) {
        await openTreePath(context, ref, path, isDir: false, edit: true);
      }
    case FilesAddition.camera:
      await pickAndUpload(context, ref, target, UploadSource.camera);
    case FilesAddition.gallery:
      await pickAndUpload(context, ref, target, UploadSource.gallery);
    case FilesAddition.files:
      await pickAndUpload(context, ref, target, UploadSource.files);
  }
}

IconData _iconOf(FileEntry e) {
  if (e.isDir) return e.anchor != null ? Icons.folder_special : Icons.folder;
  if (e.isMarkdown) return Icons.description_outlined;
  if (isImageName(e.name)) return Icons.image_outlined;
  return Icons.insert_drive_file_outlined;
}

String _sizeOf(int bytes) {
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(0)} KB';
  return '${(bytes / 1024 / 1024).toStringAsFixed(1)} MB';
}

/// One entry of a folder: a tap opens it, a long press offers delete (in
/// `matters` only).
class FileEntryTile extends ConsumerWidget {
  const FileEntryTile({
    super.key,
    required this.folder,
    required this.entry,
    required this.writable,
  });

  final String folder;
  final FileEntry entry;
  final bool writable;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final path = joinTreePath(folder, entry.name);
    final kind = switch (entry.anchor?.kind) {
      'matter' => 'sprawa',
      'commitment' => 'zobowiązanie',
      _ => null,
    };
    return ListTile(
      key: Key('file-entry-${entry.name}'),
      leading: Icon(_iconOf(entry)),
      title: Text(entry.name),
      subtitle: entry.isDir
          ? (kind == null ? null : Text(kind))
          : Text(_sizeOf(entry.size)),
      onTap: () => openTreePath(context, ref, path, isDir: entry.isDir),
      onLongPress: writable && !entry.isDir
          ? () => deleteFile(context, ref, path, entry)
          : null,
    );
  }
}

/// A folder of the tree, opened from a matter's files or a link.
class FolderScreen extends ConsumerWidget {
  const FolderScreen({super.key, required this.path});

  final String path;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final listing = ref.watch(folderListingProvider(path));
    final writable = listing.valueOrNull?.writable ?? false;
    return Scaffold(
      appBar: AppBar(
        title: Text(path.isEmpty ? 'Pliki' : baseTreeName(path)),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(20),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                path.isEmpty ? '/' : path,
                style: Theme.of(context).textTheme.bodySmall,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ),
        ),
      ),
      floatingActionButton: writable
          ? FloatingActionButton(
              key: const Key('folder-add'),
              tooltip: 'Dodaj',
              onPressed: () => addTo(context, ref, FolderTarget(path)),
              child: const Icon(Icons.add),
            )
          : null,
      body: RefreshIndicator(
        onRefresh: () => ref.refresh(folderListingProvider(path).future),
        child: listing.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (e, _) => ListView(
            children: [
              ListTile(
                leading: const Icon(Icons.error_outline),
                title: Text(filesErrorText(e)),
              ),
            ],
          ),
          data: (l) => ListView(
            padding: const EdgeInsets.only(bottom: 88),
            children: [
              if (l.entries.isEmpty)
                const ListTile(title: Text('Pusty folder.')),
              for (final e in l.entries)
                FileEntryTile(folder: path, entry: e, writable: l.writable),
            ],
          ),
        ),
      ),
    );
  }
}

/// A markdown file or an image of the tree. Markdown is shown rendered; in
/// `matters` it is edited (text or preview) and saved with the version read
/// (`If-Match`): if the file changed meanwhile, PA refuses (412) and the
/// screen offers to read it again, or to keep the text as a copy.
class FileScreen extends ConsumerStatefulWidget {
  const FileScreen({super.key, required this.path, this.edit = false});

  final String path;

  /// Opens in the editor (a new note).
  final bool edit;

  @override
  ConsumerState<FileScreen> createState() => _FileScreenState();
}

class _FileScreenState extends ConsumerState<FileScreen> {
  final _text = TextEditingController();
  FileContent? _content;
  Object? _error;
  String _saved = '';
  bool _editing = false;
  bool _preview = false;
  bool _saving = false;

  String get _path => widget.path;
  String get _name => baseTreeName(_path);
  bool get _markdown => isMarkdownName(_name);
  bool get _writable => _path.startsWith('matters/');
  bool get _dirty => _editing && _text.text != _saved;

  @override
  void initState() {
    super.initState();
    _editing = widget.edit;
    _text.addListener(() {
      if (mounted) setState(() {});
    });
    _load();
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final c = await ref.read(filesRepositoryProvider).read(_path);
      if (!mounted) return;
      final text = _markdown ? utf8.decode(c.bytes, allowMalformed: true) : '';
      setState(() {
        _content = c;
        _saved = text;
        _text.text = text;
      });
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  Future<void> _save() async {
    final c = _content;
    if (c == null || !_dirty || _saving) return;
    final etag = c.etag;
    if (etag == null) {
      say(context, 'Nie zapisano: PA nie podał wersji pliku.');
      return;
    }
    setState(() => _saving = true);
    final text = _text.text;
    final bytes = utf8.encode(text);
    try {
      final w = await ref
          .read(filesRepositoryProvider)
          .replace(_path, bytes, etag: etag);
      if (!mounted) return;
      setState(() {
        _content = FileContent(
          path: _path,
          bytes: bytes,
          contentType: c.contentType,
          etag: w.etag,
        );
        _saved = text;
      });
      filesChanged(ref);
      say(context, 'Zapisano $_name');
    } on FileChangedException {
      if (mounted) await _conflict(text);
    } catch (e) {
      if (mounted) say(context, 'Nie zapisano: ${filesErrorText(e)}');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  /// 412: the file changed since it was read.
  Future<void> _conflict(String text) async {
    final choice = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        key: const Key('file-conflict'),
        title: const Text('Plik zmienił się'),
        content: Text(
          '$_name zapisano gdzie indziej, odkąd go tu wczytano. Twoje zmiany '
          'nie zostały zapisane.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(c).pop('stay'),
            child: const Text('Wróć'),
          ),
          TextButton(
            key: const Key('file-conflict-copy'),
            onPressed: () => Navigator.of(c).pop('copy'),
            child: const Text('Zapisz kopię'),
          ),
          FilledButton(
            key: const Key('file-conflict-reload'),
            onPressed: () => Navigator.of(c).pop('reload'),
            child: const Text('Wczytaj'),
          ),
        ],
      ),
    );
    if (!mounted) return;
    if (choice == 'reload') {
      await _load();
    } else if (choice == 'copy') {
      final stem = _name.replaceFirst(
        RegExp(r'\.(md|markdown)$', caseSensitive: false),
        '',
      );
      try {
        final w = await writeUnique(
          ref.read(filesRepositoryProvider),
          FolderTarget(parentTreePath(_path)),
          '$stem (kopia).md',
          utf8.encode(text),
        );
        filesChanged(ref);
        if (mounted) say(context, 'Zapisano jako ${baseTreeName(w.path)}');
        await _load();
      } catch (e) {
        if (mounted) say(context, 'Nie zapisano kopii: ${filesErrorText(e)}');
      }
    }
  }

  Future<bool> _confirmDiscard() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Niezapisane zmiany'),
        content: Text('Odrzucić zmiany w $_name?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(c).pop(false),
            child: const Text('Wróć'),
          ),
          FilledButton(
            key: const Key('file-discard'),
            onPressed: () => Navigator.of(c).pop(true),
            child: const Text('Odrzuć'),
          ),
        ],
      ),
    );
    return ok == true;
  }

  Future<void> _stopEditing() async {
    if (_dirty && !await _confirmDiscard()) return;
    if (!mounted) return;
    setState(() {
      _editing = false;
      _preview = false;
      _text.text = _saved;
    });
  }

  @override
  Widget build(BuildContext context) => OpeningWatch(
    kind: OpenedKind.file,
    id: _path,
    child: _page(context),
  );

  Widget _page(BuildContext context) {
    final c = _content;
    return PopScope(
      canPop: !_dirty,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        if (await _confirmDiscard() && context.mounted) {
          setState(() => _editing = false);
          Navigator.of(context).pop();
        }
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(
            _dirty ? '$_name •' : _name,
            key: const Key('file-title'),
          ),
          actions: [
            if (c != null && _markdown && _writable && !_editing)
              IconButton(
                key: const Key('file-edit'),
                tooltip: 'Edytuj',
                icon: const Icon(Icons.edit_outlined),
                onPressed: () => setState(() => _editing = true),
              ),
            if (_editing) ...[
              IconButton(
                key: const Key('file-stop-edit'),
                tooltip: 'Zakończ edycję',
                icon: const Icon(Icons.close),
                onPressed: _stopEditing,
              ),
              IconButton(
                key: const Key('file-save'),
                tooltip: 'Zapisz',
                icon: const Icon(Icons.save_outlined),
                onPressed: _dirty && !_saving ? _save : null,
              ),
            ],
            if (!_editing)
              PopupMenuButton<String>(
                key: const Key('file-menu'),
                onSelected: (v) {
                  if (v == 'other') openInOtherApp(context, ref, _path);
                  if (v == 'refresh') _load();
                },
                itemBuilder: (_) => const [
                  PopupMenuItem(
                    value: 'other',
                    child: Text('Otwórz w innej aplikacji'),
                  ),
                  PopupMenuItem(value: 'refresh', child: Text('Odśwież')),
                ],
              ),
          ],
        ),
        body: _body(c),
      ),
    );
  }

  Widget _body(FileContent? c) {
    if (_error != null) {
      return ListView(
        children: [
          ListTile(
            leading: const Icon(Icons.error_outline),
            title: Text(filesErrorText(_error!)),
            trailing: TextButton(onPressed: _load, child: const Text('Ponów')),
          ),
        ],
      );
    }
    if (c == null) return const Center(child: CircularProgressIndicator());
    if (!_markdown) {
      return InteractiveViewer(
        maxScale: 8,
        child: Center(
          child: Image.memory(
            c.bytes,
            semanticLabel: _name,
            errorBuilder: (_, _, _) => const Text('Nie da się pokazać obrazu.'),
          ),
        ),
      );
    }
    Widget rendered(String text, {bool links = false}) => ListView(
      key: const Key('file-preview'),
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
      children: [
        TreeMarkdown(
          key: const Key('file-markdown'),
          path: _path,
          text: text,
          onOpenPath: (p) => openTreePath(context, ref, p),
        ),
        if (links)
          LinksPart(
            thing: MentionRef(MentionRef.file, _path),
            padding: const EdgeInsets.only(top: 24),
          ),
      ],
    );
    if (!_editing) return rendered(_saved, links: true);
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: SegmentedButton<bool>(
            key: const Key('file-mode'),
            segments: const [
              ButtonSegment(
                value: false,
                label: Text('Tekst'),
                icon: Icon(Icons.edit_note),
              ),
              ButtonSegment(
                value: true,
                label: Text('Podgląd'),
                icon: Icon(Icons.visibility_outlined),
              ),
            ],
            selected: {_preview},
            onSelectionChanged: (s) => setState(() => _preview = s.first),
          ),
        ),
        Expanded(
          child: _preview
              ? rendered(_text.text)
              : Padding(
                  padding: const EdgeInsets.all(12),
                  child: TextField(
                    key: const Key('file-editor'),
                    controller: _text,
                    autofocus: true,
                    expands: true,
                    maxLines: null,
                    keyboardType: TextInputType.multiline,
                    textCapitalization: TextCapitalization.sentences,
                    textAlignVertical: TextAlignVertical.top,
                    style: const TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 14,
                      height: 1.4,
                    ),
                    decoration: const InputDecoration(
                      border: OutlineInputBorder(),
                      hintText: 'Markdown…',
                    ),
                  ),
                ),
        ),
      ],
    );
  }
}
