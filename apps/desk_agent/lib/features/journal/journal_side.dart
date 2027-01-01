import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pa_core/features/files/domain/files_repository.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:desk_agent/features/common/files/file_pages.dart';
import 'package:desk_agent/features/common/files/file_preview.dart';
import 'package:desk_agent/features/journal/journal_preview.dart';
import 'package:desk_agent/features/journal/journal_week.dart';
import 'package:desk_agent/features/journal/material_picker.dart';

/// What lies beside the journal's text (Z14): the preview of the week, or
/// another file to have at hand; or nothing. Kept on this Mac.
@immutable
class JournalSide {
  const JournalSide({
    this.open = true,
    this.onMaterial = false,
    this.material,
    this.recent = const [],
  });

  final bool open;

  /// The material, not the preview, is shown.
  final bool onMaterial;

  /// The tree path of the other file.
  final String? material;

  /// The files that lay here last, the newest first.
  final List<String> recent;

  JournalSide copyWith({
    bool? open,
    bool? onMaterial,
    String? material,
    List<String>? recent,
  }) => JournalSide(
    open: open ?? this.open,
    onMaterial: onMaterial ?? this.onMaterial,
    material: material ?? this.material,
    recent: recent ?? this.recent,
  );
}

class JournalSideController extends StateNotifier<JournalSide> {
  JournalSideController(this._prefs) : super(const JournalSide()) {
    _load();
  }

  static const prefsKey = 'desk_journal_side';
  static const _recentKept = 10;

  final Future<SharedPreferences> Function() _prefs;

  /// Changed before what was kept is read: that then does not come back.
  bool _touched = false;

  Future<void> _load() async {
    try {
      final raw = (await _prefs()).getString(prefsKey);
      if (raw == null || !mounted || _touched) return;
      final j = jsonDecode(raw) as Map<String, dynamic>;
      state = JournalSide(
        open: j['open'] != false,
        onMaterial: j['on_material'] == true,
        material: j['material'] as String?,
        recent: [...?(j['recent'] as List?)?.whereType<String>()],
      );
    } on Object {
      // Nothing kept, or a broken value: the preview, as ever.
    }
  }

  void toggle() => _set(state.copyWith(open: !state.open));
  void close() => _set(state.copyWith(open: false));
  void show({required bool material}) =>
      _set(state.copyWith(open: true, onMaterial: material));

  void lay(String path) => _set(
    JournalSide(
      onMaterial: true,
      material: path,
      recent: [
        path,
        ...state.recent.where((p) => p != path),
      ].take(_recentKept).toList(),
    ),
  );

  void _set(JournalSide s) {
    _touched = true;
    state = s;
    final raw = jsonEncode({
      'open': s.open,
      'on_material': s.onMaterial,
      'material': s.material,
      'recent': s.recent,
    });
    _prefs().then((p) => p.setString(prefsKey, raw)).catchError((_) => false);
  }
}

final journalSideProvider =
    StateNotifierProvider<JournalSideController, JournalSide>(
      (_) => JournalSideController(SharedPreferences.getInstance),
    );

/// The panel beside the text: both its sides stay laid out, so each is found
/// where it was left.
class JournalSidePanel extends ConsumerWidget {
  const JournalSidePanel({
    super.key,
    required this.week,
    required this.previewKey,
    required this.onClose,
    required this.onResume,
  });

  final JournalWeek week;
  final GlobalKey<JournalPreviewState> previewKey;
  final VoidCallback onClose;

  /// The keyboard back to the text.
  final VoidCallback onResume;

  Future<void> _pick(BuildContext context, WidgetRef ref) async {
    final side = ref.read(journalSideProvider);
    final path = await pickMaterial(
      context,
      recent: side.recent,
      current: side.material,
    );
    if (path != null) ref.read(journalSideProvider.notifier).lay(path);
  }

  /// A link of the preview or of the material: what the panel can show opens
  /// in it (Z16; the owner's "w tym samym podglądzie"), the rest, and any with
  /// ⌘, on its page.
  void _follow(BuildContext context, WidgetRef ref, String path) {
    final shown = isMarkdownName(path) || isImageName(path);
    if (shown && !HardwareKeyboard.instance.isMetaPressed) {
      ref.read(journalSideProvider.notifier).lay(path);
    } else {
      openTreePath(context, ref, path);
    }
  }

  Future<void> _openFile(
    BuildContext context,
    WidgetRef ref,
    JournalSide side,
  ) async {
    if (side.onMaterial) return openTreePath(context, ref, side.material!);
    // The page reads the file: what is not in it yet goes there first.
    await week.save();
    // Written on during that save.
    if (week.dirty && week.saveError == null) await week.save();
    if (!context.mounted) return;
    if (week.hasFile && !week.dirty) {
      return openTreePath(context, ref, week.path);
    }
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Pliku nie otwarto: ostatnie zmiany nie są zapisane.'),
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final side = ref.watch(journalSideProvider);
    final theme = Theme.of(context);
    final material = side.material;
    return Card(
      key: const Key('journal-side'),
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 4, 4),
            child: Row(
              children: [
                Expanded(
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: SegmentedButton<bool>(
                      key: const Key('journal-side-kind'),
                      showSelectedIcon: false,
                      style: const ButtonStyle(
                        visualDensity: VisualDensity.compact,
                      ),
                      segments: const [
                        ButtonSegment(value: false, label: Text('Podgląd')),
                        ButtonSegment(value: true, label: Text('Materiał')),
                      ],
                      selected: {side.onMaterial},
                      onSelectionChanged: (s) {
                        ref
                            .read(journalSideProvider.notifier)
                            .show(material: s.first);
                        if (s.first && material == null) {
                          unawaited(_pick(context, ref));
                        }
                      },
                    ),
                  ),
                ),
                IconButton(
                  key: const Key('journal-side-open'),
                  tooltip: 'Otwórz plik na jego stronie',
                  icon: const Icon(Icons.open_in_full, size: 18),
                  onPressed: side.onMaterial
                      ? material == null
                            ? null
                            : () => _openFile(context, ref, side)
                      : week.loaded && (week.hasFile || week.dirty)
                      ? () => _openFile(context, ref, side)
                      : null,
                ),
                TextFieldTapRegion(
                  child: IconButton(
                    key: const Key('journal-side-close'),
                    tooltip: 'Zamknij panel (⌘\\)',
                    icon: const Icon(Icons.close, size: 18),
                    onPressed: onClose,
                  ),
                ),
              ],
            ),
          ),
          if (side.onMaterial && material != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 8, 4),
              child: Row(
                children: [
                  Expanded(
                    child: Align(
                      // As wide as the name, so the menu opens under it.
                      alignment: Alignment.centerLeft,
                      child: PopupMenuButton<String>(
                        key: const Key('journal-material-menu'),
                        tooltip: '/$material\nOstatnie pliki',
                        position: PopupMenuPosition.under,
                        onSelected: (p) => p.isEmpty
                            ? _pick(context, ref)
                            : ref.read(journalSideProvider.notifier).lay(p),
                        itemBuilder: (_) => [
                          for (final p in side.recent)
                            CheckedPopupMenuItem(
                              key: Key('journal-recent-$p'),
                              value: p,
                              checked: p == material,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    baseTreeName(p),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  Text(
                                    '/${parentTreePath(p)}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: theme.textTheme.bodySmall,
                                  ),
                                ],
                              ),
                            ),
                          const PopupMenuDivider(),
                          const PopupMenuItem(
                            key: Key('journal-recent-other'),
                            value: '',
                            child: Text('Inny plik…'),
                          ),
                        ],
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Flexible(
                                child: Text(
                                  baseTreeName(material),
                                  key: const Key('journal-material-name'),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.titleSmall,
                                ),
                              ),
                              const Icon(Icons.arrow_drop_down, size: 20),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  TextButton(
                    key: const Key('journal-material-change'),
                    onPressed: () => _pick(context, ref),
                    child: const Text('Zmień'),
                  ),
                ],
              ),
            ),
          const Divider(height: 1),
          Expanded(
            child: IndexedStack(
              index: side.onMaterial ? 1 : 0,
              sizing: StackFit.expand,
              children: [
                JournalPreview(
                  key: previewKey,
                  path: week.path,
                  controller: week.controller,
                  onOpenPath: (p) => _follow(context, ref, p),
                  onResume: onResume,
                ),
                if (material == null)
                  Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Padding(
                          padding: EdgeInsets.all(16),
                          child: Text(
                            'Notatka albo obraz, który chcesz mieć pod ręką.',
                            textAlign: TextAlign.center,
                          ),
                        ),
                        FilledButton.tonal(
                          key: const Key('journal-material-pick'),
                          onPressed: () => _pick(context, ref),
                          child: const Text('Wybierz plik'),
                        ),
                      ],
                    ),
                  )
                else
                  _Material(
                    key: ValueKey(material),
                    path: material,
                    onOpenPath: (p) => _follow(context, ref, p),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Another file, to read and copy from.
class _Material extends StatelessWidget {
  const _Material({super.key, required this.path, required this.onOpenPath});

  final String path;
  final void Function(String path) onOpenPath;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) => SingleChildScrollView(
      key: const Key('journal-material'),
      primary: false,
      padding: const EdgeInsets.all(16),
      child: FilePreview(
        path: path,
        entry: FileEntry(name: baseTreeName(path), isDir: false),
        imageHeight: (box.maxHeight - 32).clamp(120, 1600),
        whole: true,
        onOpenPath: onOpenPath,
      ),
    ),
  );
}
