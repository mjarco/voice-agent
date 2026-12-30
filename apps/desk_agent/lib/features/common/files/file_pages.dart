import 'dart:async';
import 'dart:convert';

import 'package:desktop_drop/desktop_drop.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pa_core/core/models/opened.dart';
import 'package:pa_core/core/openings/opening_watch.dart';
import 'package:pa_core/features/files/domain/files_repository.dart';

import 'package:desk_agent/core/page_request.dart';
import 'package:desk_agent/core/file_favourites.dart';
import 'package:desk_agent/core/files_provider.dart';
import 'package:desk_agent/core/navigation.dart';
import 'package:desk_agent/core/shortcuts/shortcut_scope.dart';
import 'package:desk_agent/features/common/files/file_actions.dart';
import 'package:desk_agent/features/common/files/tree_markdown.dart';
import 'package:desk_agent/features/common/section_view.dart';

// ── Opening ────────────────────────────────────────────────────────────────

/// Opens a path of the tree where it is shown: a folder or a markdown file
/// or an image as a page over the section, any other file in the system's
/// own app. [isDir] null guesses by the name (a dot: a file); a folder page
/// that finds a file offers to open it. [navigator] is where the page goes
/// when [context] sits outside one (Ulubione beside the section's pages).
void openTreePath(
  BuildContext context,
  WidgetRef ref,
  String path, {
  bool? isDir,
  NavigatorState? navigator,
}) {
  final name = baseTreeName(path);
  final dir = isDir ?? !name.contains('.');
  NavigatorState nav() => navigator ?? Navigator.of(context);
  if (dir) {
    pushDeskPage<void>(
      context,
      FolderPageRequest(path),
      (_) => FolderPage(path: path),
      navigator: nav(),
    );
  } else if (isMarkdownName(name) || isImageName(name)) {
    pushDeskPage<void>(
      context,
      FilePageRequest(path),
      (_) => FilePage(path: path),
      navigator: nav(),
    );
  } else {
    // No page of ours to watch: opening it is meant.
    unawaited(ref.read(openingsLogProvider)?.opened(OpenedKind.file, path));
    openInSystemApp(context, ref, path);
  }
}

void openFile(
  BuildContext context,
  WidgetRef ref,
  String path, {
  bool edit = false,
}) {
  pushDeskPage<void>(
    context,
    FilePageRequest(path, edit: edit),
    (_) => FilePage(path: path, edit: edit),
  );
}

/// The star of a folder or a file (F10): fills when the path is in Ulubione;
/// a click, like ⌘D, saves it or takes it out.
class FavouriteStar extends ConsumerWidget {
  const FavouriteStar({super.key, required this.path, required this.isDir});

  final String path;
  final bool isDir;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final saved = ref.watch(
      fileFavouritesProvider.select((l) => l.any((f) => f.path == path)),
    );
    return IconButton(
      key: const Key('files-favourite'),
      tooltip: saved ? 'Usuń z ulubionych (⌘D)' : 'Dodaj do ulubionych (⌘D)',
      isSelected: saved,
      icon: const Icon(Icons.star_border),
      selectedIcon: Icon(Icons.star, color: Colors.amber.shade600),
      onPressed: () =>
          ref.read(fileFavouritesProvider.notifier).toggle(path, isDir: isDir),
    );
  }
}

/// What ⌘D says it will do with [path], for ⌘/ and ⌘K.
String favouriteLabel(WidgetRef ref, String path) =>
    ref.watch(fileFavouritesProvider).any((f) => f.path == path)
    ? 'Usuń z ulubionych'
    : 'Dodaj do ulubionych';

/// Tells Ulubione that [path] was opened, after the frame being built.
void markVisited(WidgetRef ref, String path) => Future.microtask(
  () => ref.read(fileFavouritesProvider.notifier).visited(path),
);

String _size(int n) {
  if (n < 1024) return '$n B';
  if (n < 1024 * 1024) return '${(n / 1024).toStringAsFixed(0)} KB';
  return '${(n / (1024 * 1024)).toStringAsFixed(1)} MB';
}

String _when(DateTime? t) {
  if (t == null) return '';
  String two(int v) => v.toString().padLeft(2, '0');
  return '${t.year}-${two(t.month)}-${two(t.day)} ${two(t.hour)}:${two(t.minute)}';
}

IconData _icon(FileEntry e) {
  if (e.isDir) {
    return switch (e.anchor?.kind) {
      'matter' => Icons.topic_outlined,
      'commitment' => Icons.task_alt_outlined,
      _ => Icons.folder_outlined,
    };
  }
  if (e.isMarkdown) return Icons.description_outlined;
  if (isImageName(e.name)) return Icons.image_outlined;
  if (e.name.toLowerCase().endsWith('.pdf')) {
    return Icons.picture_as_pdf_outlined;
  }
  return Icons.insert_drive_file_outlined;
}

/// One entry of a folder: a row of the key list (↑ ↓, Enter opens, ⌘⌫
/// deletes where it may), its size and time, and a menu.
class FileEntryRow extends ConsumerWidget {
  const FileEntryRow({
    super.key,
    required this.index,
    required this.folder,
    required this.entry,
    required this.writable,
    this.onTap,
  });

  /// What a click does with the row's path and its opening; null opens it.
  final void Function(String path, VoidCallback open)? onTap;

  final int index;
  final String folder;
  final FileEntry entry;
  final bool writable;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final e = entry;
    final path = joinTreePath(folder, e.name);
    void open() => openTreePath(context, ref, path, isDir: e.isDir);
    final anchor = switch (e.anchor?.kind) {
      'matter' => 'sprawa',
      'commitment' => 'zobowiązanie',
      _ => null,
    };
    return KeyRow(
      index: index,
      id: path,
      onOpen: open,
      // A note opens in its editor.
      onEdit: writable && e.isMarkdown
          ? () => openFile(context, ref, path, edit: true)
          : null,
      onDelete: writable ? () => deleteEntry(context, ref, folder, e) : null,
      child: ListTile(
        key: Key('files-row-${e.name}'),
        dense: true,
        leading: Icon(_icon(e)),
        title: Text(e.name),
        subtitle: Text(
          [?anchor, if (!e.isDir) _size(e.size), _when(e.modified)].join(' · '),
        ),
        onTap: onTap == null ? open : () => onTap!(path, open),
        trailing: e.isDir && !writable
            ? null
            : PopupMenuButton<String>(
                tooltip: 'Więcej',
                icon: const Icon(Icons.more_horiz),
                onSelected: (v) {
                  if (v == 'system') openInSystemApp(context, ref, path);
                  if (v == 'delete') deleteEntry(context, ref, folder, e);
                },
                itemBuilder: (_) => [
                  if (!e.isDir)
                    const PopupMenuItem(
                      value: 'system',
                      child: Text('Otwórz w aplikacji systemu'),
                    ),
                  if (writable)
                    const PopupMenuItem(value: 'delete', child: Text('Usuń')),
                ],
              ),
      ),
    );
  }
}

/// Takes files dragged onto it from Finder into [target] (null: the place
/// is read-only, and a drop says so).
class FilesDropZone extends ConsumerStatefulWidget {
  const FilesDropZone({super.key, required this.target, required this.child});

  final FilesTarget? target;
  final Widget child;

  @override
  ConsumerState<FilesDropZone> createState() => _FilesDropZoneState();
}

class _FilesDropZoneState extends ConsumerState<FilesDropZone> {
  bool _over = false;

  Future<void> _drop(DropDoneDetails d) async {
    setState(() => _over = false);
    final target = widget.target;
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (target == null) {
      messenger?.showSnackBar(
        const SnackBar(content: Text('docs są tylko do odczytu.')),
      );
      return;
    }
    final files = d.files.whereType<DropItemFile>().toList();
    if (files.length < d.files.length) {
      messenger?.showSnackBar(
        const SnackBar(content: Text('Foldery nie są wgrywane, tylko pliki.')),
      );
    }
    await uploadFiles(context, ref, target, [
      for (final f in files) XFile(f.path, name: f.name),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return DropTarget(
      onDragEntered: (_) => setState(() => _over = true),
      onDragExited: (_) => setState(() => _over = false),
      onDragDone: _drop,
      child: DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: BoxDecoration(
          border: _over ? Border.all(color: scheme.primary, width: 2) : null,
          color: _over ? scheme.primary.withValues(alpha: 0.06) : null,
          borderRadius: BorderRadius.circular(8),
        ),
        child: widget.child,
      ),
    );
  }
}

// ── A folder ───────────────────────────────────────────────────────────────

/// A folder of the tree: its path, its entries, and in `matters` the new
/// note, the new folder and the upload (by the dialog or by a drop). At the
/// top it lists `docs` and `matters` side by side.
class FolderBrowser extends ConsumerWidget {
  const FolderBrowser({super.key, required this.path});

  final String path;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final listing = ref.watch(folderListingProvider(path));
    final writable = listing.valueOrNull?.writable ?? false;
    final target = writable ? FolderTarget(path) : null;
    Future<void> note() async {
      final p = await newNote(context, ref, FolderTarget(path));
      if (p != null && context.mounted) openFile(context, ref, p, edit: true);
    }

    return ShortcutScope(
      onRefresh: () => ref.invalidate(folderListingProvider(path)),
      onNew: writable ? note : null,
      newLabel: 'Nowa notatka',
      onFavourite: path.isEmpty
          ? null
          : () => ref
                .read(fileFavouritesProvider.notifier)
                .toggle(path, isDir: true),
      favouriteLabel: path.isEmpty ? null : favouriteLabel(ref, path),
      child: FilesDropZone(
        target: target,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 16, 8),
              child: Row(
                children: [
                  if (path.isNotEmpty)
                    IconButton(
                      key: const Key('files-up'),
                      tooltip: 'Wyżej',
                      icon: const Icon(Icons.arrow_upward),
                      onPressed: () => openTreePath(
                        context,
                        ref,
                        parentTreePath(path),
                        isDir: true,
                      ),
                    ),
                  Expanded(
                    child: SelectableText(
                      '/$path',
                      key: const Key('files-path'),
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                  ),
                  if (path.isNotEmpty) FavouriteStar(path: path, isDir: true),
                  if (writable) ...[
                    TextButton.icon(
                      key: const Key('files-new-note'),
                      onPressed: note,
                      icon: const Icon(Icons.note_add_outlined, size: 18),
                      label: const Text('Nowa notatka'),
                    ),
                    TextButton.icon(
                      key: const Key('files-new-folder'),
                      onPressed: () => newFolder(context, ref, path),
                      icon: const Icon(
                        Icons.create_new_folder_outlined,
                        size: 18,
                      ),
                      label: const Text('Nowy folder'),
                    ),
                    TextButton.icon(
                      key: const Key('files-upload'),
                      onPressed: () =>
                          pickAndUpload(context, ref, FolderTarget(path)),
                      icon: const Icon(Icons.upload_file_outlined, size: 18),
                      label: const Text('Wgraj…'),
                    ),
                  ] else if (path.isNotEmpty)
                    Text(
                      'tylko do odczytu',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                ],
              ),
            ),
            Expanded(
              child: listing.when(
                // Keeps what it shows while it reads again (a change notice, ⌘R).
                skipLoadingOnReload: true,
                loading: () => const Center(child: CircularProgressIndicator()),
                error: (e, _) {
                  if (e is FilesException && e.code == 'not_a_folder') {
                    return Center(
                      child: FilledButton(
                        onPressed: () =>
                            openTreePath(context, ref, path, isDir: false),
                        child: Text('To plik — otwórz ${baseTreeName(path)}'),
                      ),
                    );
                  }
                  return SectionError(
                    message: filesErrorText(e),
                    onRetry: () => ref.invalidate(folderListingProvider(path)),
                  );
                },
                data: (l) => l.entries.isEmpty
                    ? Center(
                        child: Text(
                          writable
                              ? 'Pusty folder. Przeciągnij tu pliki albo dodaj notatkę.'
                              : 'Pusty folder.',
                        ),
                      )
                    : ListView(
                        key: const Key('files-list'),
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                        children: [
                          for (final (i, e) in l.entries.indexed)
                            FileEntryRow(
                              index: i,
                              folder: path,
                              entry: e,
                              writable: l.writable,
                            ),
                        ],
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A folder opened over a section (from a list, a link, a matter's page or
/// Ulubione). Opening it counts as a visit for Ulubione.
class FolderPage extends ConsumerStatefulWidget {
  const FolderPage({super.key, required this.path});

  final String path;

  @override
  ConsumerState<FolderPage> createState() => _FolderPageState();
}

class _FolderPageState extends ConsumerState<FolderPage> {
  @override
  void initState() {
    super.initState();
    markVisited(ref, widget.path);
  }

  @override
  Widget build(BuildContext context) {
    final path = widget.path;
    return Scaffold(
      appBar: AppBar(title: Text(path.isEmpty ? 'Pliki' : baseTreeName(path))),
      body: Padding(
        padding: const EdgeInsets.only(top: 8),
        child: FolderBrowser(path: path),
      ),
    );
  }
}

// ── A file ─────────────────────────────────────────────────────────────────

/// A markdown file or an image of the tree. Markdown is shown rendered; in
/// `matters` it is edited beside its preview and saved with the version read
/// (`If-Match`): if the file changed meanwhile, PA refuses (412) and the page
/// offers to read it again, or to keep the text as a copy.
class FilePage extends ConsumerStatefulWidget {
  const FilePage({super.key, required this.path, this.edit = false});

  final String path;

  /// Opens in the editor (a new note).
  final bool edit;

  @override
  ConsumerState<FilePage> createState() => _FilePageState();
}

class _FilePageState extends ConsumerState<FilePage> {
  final _text = TextEditingController();
  FileContent? _content;
  Object? _error;
  String _saved = '';
  bool _editing = false;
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
    markVisited(ref, _path);
    _guard = ref.read(unsavedEditsProvider.notifier);
    _text.addListener(() {
      if (mounted) setState(() {});
      _markUnsaved();
    });
    _load();
  }

  late final StateController<Map<Object, String>> _guard;
  bool _marked = false;

  /// Tells the shell this page holds unsaved text, so a section switch does
  /// not drop it (Back asks through the PopScope).
  void _markUnsaved() {
    final dirty = _dirty;
    if (dirty == _marked) return;
    _marked = dirty;
    // Not during a build or a dispose: a provider is not changed there.
    Future.microtask(() => markUnsaved(_guard, this, dirty ? _name : null));
  }

  @override
  void setState(VoidCallback fn) {
    super.setState(fn);
    _markUnsaved();
  }

  @override
  void dispose() {
    if (_marked) Future.microtask(() => markUnsaved(_guard, this, null));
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

  void _say(String text) => ScaffoldMessenger.maybeOf(context)
    ?..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));

  Future<void> _save() async {
    final c = _content;
    if (c == null || !_dirty || _saving) return;
    final etag = c.etag;
    if (etag == null) {
      _say('Nie zapisano: PA nie podał wersji pliku.');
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
      _say('Zapisano $_name');
    } on FileChangedException {
      if (mounted) await _conflict(text);
    } catch (e) {
      if (mounted) _say('Nie zapisano: ${filesErrorText(e)}');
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
            child: const Text('Wróć do edycji'),
          ),
          TextButton(
            key: const Key('file-conflict-copy'),
            onPressed: () => Navigator.of(c).pop('copy'),
            child: const Text('Zapisz jako kopię'),
          ),
          FilledButton(
            key: const Key('file-conflict-reload'),
            onPressed: () => Navigator.of(c).pop('reload'),
            child: const Text('Wczytaj ponownie'),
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
        _say('Zapisano jako ${baseTreeName(w.path)}');
        await _load();
      } catch (e) {
        _say('Nie zapisano kopii: ${filesErrorText(e)}');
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
      _text.text = _saved;
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = _content;
    final canEdit = c != null && _markdown && _writable && !_editing;
    return OpeningWatch(
      kind: OpenedKind.file,
      id: _path,
      child: PopScope(
      canPop: !_dirty,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        if (await _confirmDiscard() && context.mounted) {
          setState(() => _editing = false);
          Navigator.of(context).pop();
        }
      },
      child: ShortcutScope(
        onEdit: canEdit ? () => setState(() => _editing = true) : null,
        onFavourite: () => ref
            .read(fileFavouritesProvider.notifier)
            .toggle(_path, isDir: false),
        favouriteLabel: favouriteLabel(ref, _path),
        child: CallbackShortcuts(
          bindings: {
            const SingleActivator(LogicalKeyboardKey.keyS, meta: true): _save,
            const SingleActivator(LogicalKeyboardKey.keyS, control: true):
                _save,
          },
          child: Scaffold(
            appBar: AppBar(
              title: Text(
                _dirty ? '$_name •' : _name,
                key: const Key('file-title'),
              ),
              actions: [
                if (canEdit)
                  TextButton.icon(
                    key: const Key('file-edit'),
                    onPressed: () => setState(() => _editing = true),
                    icon: const Icon(Icons.edit_outlined),
                    label: const Text('Edytuj'),
                  ),
                if (_editing) ...[
                  TextButton(
                    key: const Key('file-stop-edit'),
                    onPressed: _stopEditing,
                    child: const Text('Zakończ edycję'),
                  ),
                  FilledButton.icon(
                    key: const Key('file-save'),
                    onPressed: _dirty && !_saving ? _save : null,
                    icon: const Icon(Icons.save_outlined),
                    label: const Text('Zapisz (⌘S)'),
                  ),
                ],
                FavouriteStar(path: _path, isDir: false),
                IconButton(
                  tooltip: 'Otwórz w aplikacji systemu',
                  icon: const Icon(Icons.open_in_new),
                  onPressed: () => openInSystemApp(context, ref, _path),
                ),
                if (!_editing)
                  IconButton(
                    tooltip: 'Odśwież',
                    icon: const Icon(Icons.refresh),
                    onPressed: _load,
                  ),
                const SizedBox(width: 8),
              ],
            ),
            body: _body(c),
          ),
        ),
      ),
      ),
    );
  }

  Widget _body(FileContent? c) {
    if (_error != null) {
      return SectionError(message: filesErrorText(_error!), onRetry: _load);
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
    Widget preview(String text) => TreeMarkdown(
      key: const Key('file-markdown'),
      path: _path,
      text: text,
      onOpenPath: (p) => openTreePath(context, ref, p),
    );
    if (!_editing) {
      return Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 860),
          child: ListView(
            padding: const EdgeInsets.all(24),
            children: [preview(_saved)],
          ),
        ),
      );
    }
    final editor = Padding(
      padding: const EdgeInsets.all(16),
      child: TextField(
        key: const Key('file-editor'),
        controller: _text,
        autofocus: true,
        expands: true,
        maxLines: null,
        textAlignVertical: TextAlignVertical.top,
        style: const TextStyle(fontFamily: 'Menlo', fontSize: 13, height: 1.4),
        decoration: const InputDecoration(
          border: OutlineInputBorder(),
          hintText: 'Markdown…',
        ),
      ),
    );
    final view = ListView(
      key: const Key('file-preview'),
      padding: const EdgeInsets.all(16),
      children: [preview(_text.text)],
    );
    return LayoutBuilder(
      builder: (context, box) => box.maxWidth >= 900
          ? Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(child: editor),
                const VerticalDivider(width: 1),
                Expanded(child: view),
              ],
            )
          : Column(
              children: [
                Expanded(child: editor),
                const Divider(height: 1),
                Expanded(child: view),
              ],
            ),
    );
  }
}
