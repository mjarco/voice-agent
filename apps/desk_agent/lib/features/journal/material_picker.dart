import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pa_core/features/files/domain/file_writes.dart';
import 'package:pa_core/features/files/domain/files_repository.dart';

import 'package:desk_agent/core/file_favourites.dart';
import 'package:desk_agent/core/files_provider.dart';
import 'package:desk_agent/core/shortcuts/picker_search.dart';

/// Picks a file of the tree to lie beside the journal (Z14): those that lay
/// there last, Ulubione, then the folders. Null when the owner left it.
Future<String?> pickMaterial(
  BuildContext context, {
  required List<String> recent,
  String? current,
}) => showDialog<String>(
  context: context,
  builder: (_) => _MaterialPicker(
    recent: recent,
    folder: current == null ? '' : parentTreePath(current),
  ),
);

class _MaterialPicker extends ConsumerStatefulWidget {
  const _MaterialPicker({required this.recent, required this.folder});

  final List<String> recent;
  final String folder;

  @override
  ConsumerState<_MaterialPicker> createState() => _MaterialPickerState();
}

/// One line: a file to pick or a folder to go into.
typedef _Line = ({String path, String name, bool isDir, bool shown});

class _MaterialPickerState extends ConsumerState<_MaterialPicker> {
  late String _folder = widget.folder;
  final _search = TextEditingController();
  final _searchFocus = FocusNode();

  @override
  void dispose() {
    _search.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  void _take(_Line l) {
    if (!l.isDir) return Navigator.pop(context, l.path);
    _enter(l.path);
  }

  void _enter(String folder) {
    _search.clear();
    setState(() => _folder = folder);
    _searchFocus.requestFocus();
  }

  static _Line _line(String path, {required bool isDir, String? name}) => (
    path: path,
    name: name ?? baseTreeName(path),
    isDir: isDir,
    // What the panel can show.
    shown: isDir || isMarkdownName(path) || isImageName(path),
  );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final query = _search.text.trim().toLowerCase();
    bool fits(_Line l) => query.isEmpty || l.name.toLowerCase().contains(query);
    final recent = [
      for (final p in widget.recent) _line(p, isDir: false),
    ].where(fits).toList();
    final saved = [
      for (final f in ref.watch(fileFavouritesProvider))
        if (!widget.recent.contains(f.path)) _line(f.path, isDir: f.isDir),
    ].where((l) => fits(l) && l.shown).toList();
    final listing = ref.watch(folderListingProvider(_folder));
    final here = [
      for (final e in listing.valueOrNull?.entries ?? const <FileEntry>[])
        _line(joinTreePath(_folder, e.name), isDir: e.isDir, name: e.name),
    ].where(fits).toList();
    final all = [
      ...recent,
      ...saved,
      ...here,
    ].where((l) => l.shown);
    return AlertDialog(
      key: const Key('material-picker'),
      title: const Text('Co położyć obok?'),
      content: SizedBox(
        width: 560,
        height: 480,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            PickerSearch(
              onEnter: () {
                if (all.isNotEmpty) _take(all.first);
              },
              child: TextField(
                key: const Key('material-search'),
                controller: _search,
                focusNode: _searchFocus,
                autofocus: true,
                decoration: const InputDecoration(
                  prefixIcon: Icon(Icons.search),
                  hintText: 'Filtruj po nazwie',
                ),
                onChanged: (_) => setState(() {}),
              ),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: ListView(
                children: [
                  if (recent.isNotEmpty) ...[
                    _heading('Ostatnio obok', theme),
                    for (final l in recent) _row(l, theme, where: true),
                  ],
                  if (saved.isNotEmpty) ...[
                    _heading('Ulubione', theme),
                    for (final l in saved) _row(l, theme, where: true),
                  ],
                  _heading(_folder.isEmpty ? 'Pliki' : '/$_folder', theme),
                  if (_folder.isNotEmpty)
                    ListTile(
                      key: const Key('material-up'),
                      dense: true,
                      leading: const Icon(Icons.arrow_upward, size: 20),
                      title: const Text('Folder wyżej'),
                      onTap: () => _enter(parentTreePath(_folder)),
                    ),
                  if (listing.isLoading && !listing.hasValue)
                    const LinearProgressIndicator()
                  else if (listing.hasError && !listing.hasValue)
                    ListTile(
                      dense: true,
                      title: Text(filesErrorText(listing.error!)),
                      trailing: IconButton(
                        tooltip: 'Spróbuj ponownie',
                        icon: const Icon(Icons.refresh),
                        onPressed: () =>
                            ref.invalidate(folderListingProvider(_folder)),
                      ),
                    )
                  else if (here.isEmpty)
                    ListTile(
                      dense: true,
                      title: Text(
                        query.isEmpty ? 'Pusty folder.' : 'Nic o tej nazwie.',
                      ),
                    ),
                  for (final l in here) _row(l, theme),
                ],
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Anuluj'),
        ),
      ],
    );
  }

  Widget _heading(String s, ThemeData theme) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
    child: Text(
      s,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: theme.textTheme.labelMedium?.copyWith(
        color: theme.colorScheme.onSurfaceVariant,
      ),
    ),
  );

  Widget _row(_Line l, ThemeData theme, {bool where = false}) {
    final folder = parentTreePath(l.path);
    return ListTile(
      key: Key('${where ? 'material-kept' : 'material'}-${l.path}'),
      dense: true,
      enabled: l.shown,
      leading: Icon(
        l.isDir
            ? Icons.folder_outlined
            : isImageName(l.name)
            ? Icons.image_outlined
            : Icons.description_outlined,
        size: 20,
      ),
      title: Text(l.name, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: where
          ? Text(
              folder.isEmpty ? '/' : '/$folder',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            )
          : l.shown
          ? null
          : const Text('tego pliku panel nie pokaże'),
      onTap: () => _take(l),
    );
  }
}
