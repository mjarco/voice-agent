import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pa_core/features/files/domain/file_writes.dart';
import 'package:pa_core/features/files/domain/files_repository.dart';

import 'package:desk_agent/core/files_provider.dart';
import 'package:pa_core/core/words/fuzzy_search.dart';
import 'package:desk_agent/core/shortcuts/picker_search.dart';
import 'package:desk_agent/features/journal/journal_text.dart';

/// What a link to [path] is called: a week of the journal by its number, any
/// other note by its name without the ending.
String linkLabel(String path) {
  final name = baseTreeName(path);
  final week = RegExp(r'^(\d{4})-W(\d{2})\.md$').firstMatch(name);
  if (week != null && path.startsWith('$journalFolder/')) {
    return 'Dziennik, tydzień ${int.parse(week[2]!)} (${week[1]})';
  }
  return isMarkdownName(name) ? name.substring(0, name.lastIndexOf('.')) : name;
}

/// The markdown of a link to [to] written in the file at [from].
String markdownLink(String from, String to, String label) {
  final text = label
      .replaceAll(RegExp(r'\s+'), ' ')
      .replaceAllMapped(RegExp(r'[\[\]\\]'), (m) => '\\${m[0]}');
  return '[$text](${relativeTreeLink(from, to)})';
}

/// [files] that answer [query], the best first; with no query, and among
/// equals, the one changed last. A file's name counts before its folders.
List<TreeFile> findFiles(List<TreeFile> files, String query) {
  final found = <({TreeFile file, int score})>[];
  for (final f in files) {
    final name = fuzzyScore(query, linkLabel(f.path));
    final whole = name == null ? fuzzyScore(query, f.path) : null;
    if (name == null && whole == null) continue;
    found.add((file: f, score: name == null ? whole! : name + 10000));
  }
  final old = DateTime.fromMillisecondsSinceEpoch(0);
  found.sort((a, b) {
    if (a.score != b.score) return b.score.compareTo(a.score);
    final when = (b.file.entry.modified ?? old).compareTo(
      a.file.entry.modified ?? old,
    );
    return when != 0 ? when : a.file.path.compareTo(b.file.path);
  });
  return [for (final f in found) f.file];
}

/// Picks a file of `matters` to link to from the one at [from] (Z16; the
/// owner's "szybko wyszukać w wybieraku"). Null when the owner left it.
Future<String?> pickLinkTarget(BuildContext context, {required String from}) =>
    showDialog<String>(
      context: context,
      builder: (_) => _LinkPicker(from: from),
    );

class _LinkPicker extends ConsumerStatefulWidget {
  const _LinkPicker({required this.from});

  final String from;

  @override
  ConsumerState<_LinkPicker> createState() => _LinkPickerState();
}

class _LinkPickerState extends ConsumerState<_LinkPicker> {
  final _search = TextEditingController();

  /// More lines than are read through: the owner types on instead.
  static const _most = 50;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final files = ref.watch(matterFilesProvider);
    final found = findFiles([
      for (final f in files.valueOrNull ?? const <TreeFile>[])
        if (f.path != widget.from) f,
    ], _search.text);
    return AlertDialog(
      key: const Key('link-picker'),
      title: const Text('Link do…'),
      content: SizedBox(
        width: 560,
        height: 440,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            PickerSearch(
              onEnter: () {
                if (found.isNotEmpty) Navigator.pop(context, found.first.path);
              },
              child: TextField(
                key: const Key('link-search'),
                controller: _search,
                autofocus: true,
                decoration: const InputDecoration(
                  prefixIcon: Icon(Icons.search),
                  hintText: 'Notatka, plik albo tydzień dziennika',
                ),
                onChanged: (_) => setState(() {}),
              ),
            ),
            const SizedBox(height: 8),
            if (files.isLoading && !files.hasValue)
              const LinearProgressIndicator()
            else if (files.hasError && !files.hasValue)
              ListTile(
                dense: true,
                title: Text(filesErrorText(files.error!)),
                trailing: IconButton(
                  tooltip: 'Spróbuj ponownie',
                  icon: const Icon(Icons.refresh),
                  onPressed: () => ref.invalidate(matterFilesProvider),
                ),
              )
            else if (found.isEmpty)
              const ListTile(dense: true, title: Text('Nic o tej nazwie.')),
            Expanded(
              child: ListView(
                children: [
                  for (final f in found.take(_most))
                    ListTile(
                      key: Key('link-${f.path}'),
                      dense: true,
                      leading: Icon(
                        f.path.startsWith('$journalFolder/')
                            ? Icons.menu_book_outlined
                            : isImageName(f.path)
                            ? Icons.image_outlined
                            : Icons.description_outlined,
                        size: 20,
                      ),
                      title: Text(
                        linkLabel(f.path),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      subtitle: Text(
                        '/${parentTreePath(f.path)}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      onTap: () => Navigator.pop(context, f.path),
                    ),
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
}
