import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pa_core/features/files/domain/file_writes.dart';

import 'package:desk_agent/config/desk_config_provider.dart';
import 'package:desk_agent/core/changes/pa_changes_provider.dart';
import 'package:desk_agent/core/day_words.dart';
import 'package:desk_agent/core/mentions/mention_words.dart';
import 'package:desk_agent/core/navigation.dart';
import 'package:desk_agent/core/panel_sizes.dart';
import 'package:desk_agent/core/shortcuts/shortcut_scope.dart';
import 'package:desk_agent/features/common/files/writing_field.dart';
import 'package:desk_agent/features/common/section_view.dart';
import 'package:desk_agent/features/common/signals.dart';
import 'package:desk_agent/features/journal/journal_preview.dart';
import 'package:desk_agent/features/journal/journal_side.dart';
import 'package:desk_agent/features/journal/journal_text.dart';
import 'package:desk_agent/features/journal/journal_week.dart';
import 'package:desk_agent/features/journal/link_picker.dart';

/// Dziennik (Z6.1): this week's file with the caret under today's heading,
/// saved by itself; earlier weeks by ‹ › or ← →, a day by its tile. Beside it
/// a panel with the preview or another file (Z14).
class JournalScreen extends ConsumerStatefulWidget {
  const JournalScreen({super.key, this.onOpenSettings});

  final VoidCallback? onOpenSettings;

  @override
  ConsumerState<JournalScreen> createState() => _JournalScreenState();
}

class _JournalScreenState extends ConsumerState<JournalScreen> {
  late var _field = _newField();
  String? _editor;

  /// The two halves move whole between a wide window and a narrow one.
  final _writing = GlobalKey();
  final _beside = GlobalKey();
  final _preview = GlobalKey<JournalPreviewState>();

  /// In a narrow window the panel stands in the text's place, when asked for.
  bool _wide = true;
  bool _sideOver = false;

  /// The panel was open once: closed, it keeps where it was scrolled.
  bool _sideMade = false;

  /// What the field shows, for saving when the page goes.
  JournalWeek? _shown;
  late final AppLifecycleListener _lifecycle;
  Timer? _midnight;

  /// The Monday of a week picked; null for the week of today.
  DateTime? _picked;
  late DateTime _today = _now();

  DateTime _now() {
    final n = ref.read(journalClockProvider)();
    return DateTime(n.year, n.month, n.day);
  }

  DateTime get _monday => _picked ?? mondayOf(_today);
  JournalWeek get _week => ref.read(journalWeekProvider(_monday));

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onResume: _back, onInactive: _saveNow);
    _waitForMidnight();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _open();
      _openDrafts();
    });
  }

  @override
  void dispose() {
    // After the frame: a save tells its listeners.
    final week = _shown;
    if (week != null && week.dirty) scheduleMicrotask(week.save);
    _lifecycle.dispose();
    _midnight?.cancel();
    _field.dispose();
    super.dispose();
  }

  /// The owner left the text: it is not kept waiting (Z14).
  void _saveNow() {
    final week = _shown;
    if (week != null && week.loaded && week.dirty && week.saveError == null) {
      unawaited(week.save());
    }
  }

  FocusNode _newField() {
    final node = FocusNode(debugLabel: 'journal');
    node.addListener(() {
      if (mounted && node == _field && !node.hasFocus) _saveNow();
    });
    return node;
  }

  /// To the text, from wherever the owner is; the panel over it gives way.
  void _toField() {
    if (_sideOver) setState(() => _sideOver = false);
    WidgetsBinding.instance
      ..addPostFrameCallback((_) {
        if (mounted) _field.requestFocus();
      })
      ..scheduleFrame();
  }

  void _toggleSide() {
    if (_wide) return ref.read(journalSideProvider.notifier).toggle();
    if (_sideOver) return _toField();
    setState(() => _sideOver = true);
    _field.unfocus();
  }

  /// A link to another file at the caret, or around the words selected (Z16).
  Future<void> _insertLink() async {
    final week = _week;
    if (!week.loaded || week.resolving) return;
    final to = await pickLinkTarget(context, from: week.path);
    if (!mounted) return;
    // Another week came meanwhile, or the text is being settled.
    if (to == null || week != _week || week.resolving) return _toField();
    final c = week.controller;
    final at = c.selection.isValid
        ? c.selection
        : TextSelection.collapsed(offset: c.text.length);
    // The line's end a triple click takes along stays where it is, or the next
    // line, a day's heading, would join this one.
    final picked = at.textInside(c.text);
    final words = picked.trim();
    final start = words.isEmpty ? at.start : at.start + picked.indexOf(words);
    final end = words.isEmpty ? start : start + words.length;
    final link = markdownLink(
      week.path,
      to,
      words.isEmpty ? linkLabel(to) : words,
    );
    c.value = TextEditingValue(
      text: c.text.replaceRange(start, end, link),
      selection: TextSelection.collapsed(offset: start + link.length),
    );
    _toField();
  }

  /// A window left open over midnight writes under the new day.
  void _waitForMidnight() {
    final now = ref.read(journalClockProvider)();
    _midnight = Timer(
      dayAfter(now).difference(now) + const Duration(seconds: 1),
      () {
        _back();
        _waitForMidnight();
      },
    );
  }

  bool get _configured => ref.read(deskConfigProvider).isConfigured;

  /// Shows the week and reads it; today's week is ready to write under today
  /// at once when it is held already, else when it is read.
  Future<void> _open() async {
    if (!mounted || !_configured) return;
    final week = _week;
    final held = week.loaded;
    if (held && _picked == null) _write(_today);
    await week.open();
    if (held || !mounted || week != _week || !week.loaded) return;
    if (_picked == null) _write(_today);
  }

  /// Weeks with text kept from a run before save when they are opened.
  Future<void> _openDrafts() async {
    if (!mounted || !_configured) return;
    final address = ref.read(deskConfigProvider).apiBaseUrl ?? '';
    for (final monday in await journalDrafts(address)) {
      if (!mounted) return;
      unawaited(ref.read(journalWeekProvider(monday)).open());
    }
  }

  void _write(DateTime day) {
    _week.goTo(day);
    // After the frame: a week just read is shown by a new editor.
    WidgetsBinding.instance
      ..addPostFrameCallback((_) {
        if (mounted && _mayFocus) _field.requestFocus();
      })
      ..scheduleFrame();
  }

  /// Not over a dialog or a page, nor out of another field being written in.
  bool get _mayFocus {
    if (!(ModalRoute.of(context)?.isCurrent ?? true)) return false;
    final now = FocusManager.instance.primaryFocus;
    return now == _field ||
        now?.context?.findAncestorWidgetOfExactType<EditableText>() == null;
  }

  /// The window came back, or midnight passed: maybe another day, maybe an
  /// entry made elsewhere. Who writes over midnight is left where they are.
  void _back() {
    if (!mounted || !_configured) return;
    final now = _now();
    if (now == _today) return unawaited(_week.open());
    final week = _week;
    final edited = week.editedAt;
    final writing =
        edited != null &&
        ref.read(journalClockProvider)().difference(edited) <
            const Duration(minutes: 5);
    setState(() {
      _today = now;
      if (writing && _monday != week.monday) _picked = week.monday;
    });
    if (writing) {
      if (_picked == null) week.goTo(now, moveCaret: false);
    } else {
      unawaited(_open());
    }
  }

  Future<void> _reread() => _week.open();

  /// A new editor for each week and each file read (its ⌘Z starts anew), the
  /// focus carried over.
  void _renewField(String editor) {
    if (_editor == editor) return;
    final first = _editor == null;
    _editor = editor;
    if (first) return;
    final old = _field;
    final focused = old.hasFocus;
    _field = _newField();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (focused && mounted) _field.requestFocus();
      old.dispose();
    });
  }

  void _step(int delta) => _show(dayAfter(_monday, 7 * delta));

  void _show(DateTime monday) {
    final current = mondayOf(_today);
    if (monday.isAfter(current)) return;
    _saveNow();
    setState(() => _picked = monday == current ? null : monday);
    // An earlier week opens for reading: ← and → go on.
    if (_picked != null) _field.unfocus();
    unawaited(_open());
  }

  @override
  Widget build(BuildContext context) {
    // The address is read from the preferences after the first frame, and
    // another one is another journal.
    ref.listen(deskConfigProvider.select((c) => c.apiBaseUrl), (_, _) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _open();
        _openDrafts();
      });
    });
    if (!ref.watch(deskConfigProvider).isConfigured) {
      return NotConnected(onOpenSettings: widget.onOpenSettings);
    }
    ref.listen(
      areaTicksProvider.select((t) => AreaTicks.sumOf(t, [PaArea.files])),
      (_, _) => unawaited(_reread()),
    );
    // Another section: this one may stay in the tree.
    ref.listen(selectedSectionProvider, (_, _) => _saveNow());
    final week = ref.watch(journalWeekProvider(_monday));
    _shown = week;
    final editor = '${week.path}#${week.version}';
    _renewField(editor);
    final unsaved = [
      ...ref.watch(journalUnsavedProvider).where((m) => m != _monday),
    ]..sort();
    return ShortcutScope(
      onRefresh: _reread,
      onFocusField: _toField,
      onStep: _step,
      onSide: _toggleSide,
      onLink: week.loaded && !week.resolving ? _insertLink : null,
      child: CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.keyS, meta: true): week.save,
        },
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SectionHeader(
              title: 'Dziennik',
              onRefresh: _reread,
              actions: [
                TextFieldTapRegion(
                  child: IconButton(
                    key: const Key('journal-link'),
                    tooltip: 'Wstaw link do notatki albo wpisu (⇧⌘K)',
                    icon: const Icon(Icons.add_link),
                    onPressed: week.loaded && !week.resolving
                        ? _insertLink
                        : null,
                  ),
                ),
                // Part of the text field: a click does not take the keyboard.
                TextFieldTapRegion(
                  child: IconButton(
                    key: const Key('journal-side-toggle'),
                    tooltip: 'Panel obok: podgląd albo materiał (⌘\\)',
                    isSelected: _wide
                        ? ref.watch(journalSideProvider.select((s) => s.open))
                        : _sideOver,
                    icon: const Icon(Icons.vertical_split_outlined),
                    selectedIcon: const Icon(Icons.vertical_split),
                    onPressed: _toggleSide,
                  ),
                ),
              ],
            ),
            const Divider(height: 1),
            _WeekBar(
              week: week,
              today: _today,
              onStep: _step,
              onDay: (day) {
                week.goTo(day);
                _preview.currentState?.resume();
                _toField();
              },
              onThisWeek: _picked == null
                  ? null
                  : () => _show(mondayOf(_today)),
            ),
            if (unsaved.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
                child: TextButton.icon(
                  key: const Key('journal-unsaved'),
                  icon: const Icon(Icons.warning_amber_outlined),
                  label: Text(
                    'Tydzień ${isoWeekOf(unsaved.first).week} nie jest '
                    'zapisany. Pokaż',
                  ),
                  onPressed: () => _show(unsaved.first),
                ),
              ),
            if (week.conflict) _Conflict(week, onDone: _open),
            Expanded(child: _body(week)),
          ],
        ),
      ),
    );
  }

  Widget _body(JournalWeek week) {
    if (!week.loaded) {
      final e = week.loadError;
      return e == null
          ? const Center(child: CircularProgressIndicator())
          : SectionError(message: filesErrorText(e), onRetry: _open);
    }
    final editor = KeyedSubtree(
      key: _writing,
      child: Card(
        margin: EdgeInsets.zero,
        clipBehavior: Clip.antiAlias,
        child: WritingField(
          key: ValueKey(_editor),
          fieldKey: const Key('journal-editor'),
          readOnly: week.resolving,
          controller: week.controller,
          focusNode: _field,
          mention: (t) => mentionInFile(week.path, t),
          hintText: _picked == null
              ? null
              : 'Nic nie zapisano w tym tygodniu. Wybierz dzień, żeby dopisać.',
        ),
      ),
    );
    final open = ref.watch(journalSideProvider.select((s) => s.open));
    ref.watch(panelSizesProvider);
    final side = KeyedSubtree(
      key: _beside,
      child: JournalSidePanel(
        week: week,
        previewKey: _preview,
        onClose: _toggleSide,
        onResume: _toField,
      ),
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 12, 24, 24),
      child: LayoutBuilder(
        builder: (context, box) {
          final wide = box.maxWidth >= 852;
          if (wide != _wide) {
            // The header's button shows which of the two it moves.
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted) setState(() => _wide = wide);
            });
          }
          _sideMade = _sideMade || (wide ? open : _sideOver);
          if (!wide) {
            return IndexedStack(
              index: _sideOver ? 1 : 0,
              sizing: StackFit.expand,
              children: [
                ExcludeFocus(excluding: _sideOver, child: editor),
                if (_sideMade) ExcludeFocus(excluding: !_sideOver, child: side),
              ],
            );
          }
          const name = 'columns.journal';
          final room = box.maxWidth - ResizeHandle.thickness;
          final share = columnShare(ref, name, initial: 0.5, width: room);
          return Stack(
            children: [
              Positioned(
                left: 0,
                top: 0,
                bottom: 0,
                width: open ? room * share : box.maxWidth,
                child: editor,
              ),
              if (open)
                Positioned(
                  left: room * share,
                  top: 0,
                  bottom: 0,
                  child: ColumnHandle(name: name, share: share, width: room),
                ),
              if (_sideMade)
                Positioned(
                  right: 0,
                  top: 0,
                  bottom: 0,
                  width: room * (1 - share),
                  child: Offstage(
                    offstage: !open,
                    child: ExcludeFocus(excluding: !open, child: side),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

/// "Zapisano", or what keeps the text from being saved.
class _SaveState extends StatelessWidget {
  const _SaveState(this.week);

  final JournalWeek week;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final error = week.saveError;
    final text = !week.loaded
        ? ''
        : error != null
        ? 'Nie zapisano: ${filesErrorText(error)}'
        : week.conflict
        ? 'Nie zapisano'
        : week.saving
        ? 'Zapisuję…'
        : week.dirty
        ? 'Zapisze się za chwilę'
        : week.hasFile
        ? 'Zapisano'
        : '';
    return Text(
      text,
      key: const Key('journal-state'),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      textAlign: TextAlign.end,
      style: theme.textTheme.bodySmall?.copyWith(
        color: error != null || week.conflict
            ? theme.colorScheme.error
            : text == 'Zapisano'
            ? toneColors(context, SignalTone.moved)?.ink
            : theme.colorScheme.onSurfaceVariant,
      ),
    );
  }
}

const _short = ['pon.', 'wt.', 'śr.', 'czw.', 'pt.', 'sob.', 'niedz.'];

/// ‹ the week › and whether it is saved, and a tile per day: today framed, a
/// dot when the day has an entry, off for a day ahead.
class _WeekBar extends StatelessWidget {
  const _WeekBar({
    required this.week,
    required this.today,
    required this.onStep,
    required this.onDay,
    required this.onThisWeek,
  });

  final JournalWeek week;
  final DateTime today;
  final ValueChanged<int> onStep;
  final ValueChanged<DateTime> onDay;
  final VoidCallback? onThisWeek;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final monday = week.monday;
    final text = week.controller.text;
    final written = {
      for (final d in journalDays(text, monday))
        if (text.substring(d.body, d.end).trim().isNotEmpty) d.day,
    };
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 8, 24, 0),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: Row(
                  children: [
                    IconButton(
                      key: const Key('journal-earlier'),
                      tooltip: 'Tydzień wcześniej (Esc, potem ←)',
                      icon: const Icon(Icons.chevron_left),
                      onPressed: () => onStep(-1),
                    ),
                    Flexible(
                      child: Text(
                        'Tydzień ${isoWeekOf(monday).week} · ${weekTitle(monday)}',
                        key: const Key('journal-week'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleSmall,
                      ),
                    ),
                    IconButton(
                      key: const Key('journal-later'),
                      tooltip: 'Tydzień później (→)',
                      icon: const Icon(Icons.chevron_right),
                      onPressed: onThisWeek == null ? null : () => onStep(1),
                    ),
                    if (onThisWeek != null)
                      TextButton(
                        key: const Key('journal-this-week'),
                        onPressed: onThisWeek,
                        child: const Text('Ten tydzień'),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 320),
                child: _SaveState(week),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              for (var i = 0; i < 7; i++) ...[
                if (i > 0) const SizedBox(width: 8),
                if (dayAfter(monday, i) case final day)
                  Expanded(
                    child: _DayTile(
                      key: Key('journal-day-$i'),
                      name: _short[i],
                      day: day,
                      today: day == today,
                      written: written.contains(day),
                      onTap: !week.loaded || day.isAfter(today)
                          ? null
                          : () => onDay(day),
                    ),
                  ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

class _DayTile extends StatelessWidget {
  const _DayTile({
    super.key,
    required this.name,
    required this.day,
    required this.today,
    required this.written,
    required this.onTap,
  });

  final String name;
  final DateTime day;
  final bool today;
  final bool written;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final quiet = theme.colorScheme.onSurfaceVariant;
    return Semantics(
      button: true,
      enabled: onTap != null,
      label:
          '${weekdays[day.weekday - 1]} ${dayMonth(day)}'
          '${today ? ', dziś' : ''}${written ? ', jest wpis' : ''}',
      excludeSemantics: true,
      onTap: onTap,
      child: Opacity(
        opacity: onTap == null ? 0.45 : 1,
        child: Card(
          margin: EdgeInsets.zero,
          clipBehavior: Clip.antiAlias,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: today
                ? BorderSide(color: theme.colorScheme.primary, width: 2)
                : BorderSide.none,
          ),
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Column(
                children: [
                  Text(
                    name,
                    maxLines: 1,
                    style: theme.textTheme.bodySmall?.copyWith(color: quiet),
                  ),
                  Text(
                    '${day.day}',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Container(
                    key: written ? Key('journal-written-${day.weekday}') : null,
                    width: 7,
                    height: 7,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: written
                          ? toneColors(context, SignalTone.moved)?.ink
                          : null,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The week was written elsewhere since it was read here: nothing is
/// overwritten, the owner says which text stays.
class _Conflict extends StatelessWidget {
  const _Conflict(this.week, {required this.onDone});

  final JournalWeek week;
  final VoidCallback onDone;

  Future<void> _take({required bool keepMine}) async {
    await week.takeTheirs(keepMine: keepMine);
    onDone();
  }

  @override
  Widget build(BuildContext context) => MaterialBanner(
    key: const Key('journal-conflict'),
    content: const Text(
      'Ten tydzień zapisano gdzie indziej, odkąd go tu wczytano. Twój tekst '
      'nie jest jeszcze zapisany.',
    ),
    actions: [
      TextButton(
        key: const Key('journal-conflict-theirs'),
        onPressed: week.resolving ? null : () => _take(keepMine: false),
        child: const Text('Odrzuć mój tekst'),
      ),
      FilledButton(
        key: const Key('journal-conflict-copy'),
        onPressed: week.resolving ? null : () => _take(keepMine: true),
        child: const Text('Zapisz mój jako kopię'),
      ),
    ],
  );
}
