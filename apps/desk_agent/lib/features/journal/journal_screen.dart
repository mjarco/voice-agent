import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pa_core/features/files/domain/file_writes.dart';

import 'package:desk_agent/config/desk_config_provider.dart';
import 'package:desk_agent/core/changes/pa_changes_provider.dart';
import 'package:desk_agent/core/day_words.dart';
import 'package:desk_agent/core/shortcuts/shortcut_scope.dart';
import 'package:desk_agent/features/common/files/file_pages.dart';
import 'package:desk_agent/features/common/files/tree_markdown.dart';
import 'package:desk_agent/features/common/section_view.dart';
import 'package:desk_agent/features/journal/journal_text.dart';
import 'package:desk_agent/features/journal/journal_week.dart';

/// Dziennik (Z6.1): this week's file with the caret under today's heading,
/// saved by itself; earlier weeks by ‹ › or ← →, a day by its button.
class JournalScreen extends ConsumerStatefulWidget {
  const JournalScreen({super.key, this.onOpenSettings});

  final VoidCallback? onOpenSettings;

  @override
  ConsumerState<JournalScreen> createState() => _JournalScreenState();
}

class _JournalScreenState extends ConsumerState<JournalScreen> {
  var _field = FocusNode(debugLabel: 'journal');
  String? _editor;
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
    _lifecycle = AppLifecycleListener(onResume: _back);
    _waitForMidnight();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _open();
      _openDrafts();
    });
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _midnight?.cancel();
    _field.dispose();
    super.dispose();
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
    _field = FocusNode(debugLabel: 'journal');
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (focused && mounted) _field.requestFocus();
      old.dispose();
    });
  }

  void _step(int delta) => _show(dayAfter(_monday, 7 * delta));

  void _show(DateTime monday) {
    final current = mondayOf(_today);
    if (monday.isAfter(current)) return;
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
    final week = ref.watch(journalWeekProvider(_monday));
    final editor = '${week.path}#${week.version}';
    _renewField(editor);
    final unsaved = [
      ...ref.watch(journalUnsavedProvider).where((m) => m != _monday),
    ]..sort();
    return ShortcutScope(
      onRefresh: _reread,
      onFocusField: () => _field.requestFocus(),
      onStep: _step,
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
              actions: [_SaveState(week)],
            ),
            const Divider(height: 1),
            _WeekBar(
              week: week,
              today: _today,
              onStep: _step,
              onDay: (day) {
                week.goTo(day);
                _field.requestFocus();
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
    final editor = Padding(
      key: ValueKey(_editor),
      padding: const EdgeInsets.all(16),
      child: TextField(
        key: const Key('journal-editor'),
        readOnly: week.resolving,
        controller: week.controller,
        focusNode: _field,
        expands: true,
        maxLines: null,
        textAlignVertical: TextAlignVertical.top,
        style: const TextStyle(fontFamily: 'Menlo', fontSize: 13, height: 1.4),
        decoration: InputDecoration(
          border: const OutlineInputBorder(),
          hintText: _picked == null
              ? null
              : 'Nic nie zapisano w tym tygodniu. Wybierz dzień, żeby dopisać.',
        ),
      ),
    );
    final view = ListView(
      key: const Key('journal-preview'),
      padding: const EdgeInsets.all(16),
      children: [
        TreeMarkdown(
          path: week.path,
          text: week.controller.text,
          onOpenPath: (p) => openTreePath(context, ref, p),
        ),
      ],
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
          // A narrow window is for writing.
          : editor,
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
        : week.saving || week.dirty
        ? 'Zapisuję…'
        : week.hasFile
        ? 'Zapisano'
        : '';
    return Flexible(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: Text(
          text,
          key: const Key('journal-state'),
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.bodySmall?.copyWith(
            color: error != null || week.conflict
                ? theme.colorScheme.error
                : theme.colorScheme.outline,
          ),
        ),
      ),
    );
  }
}

const _short = ['pn', 'wt', 'śr', 'cz', 'pt', 'so', 'nd'];

/// ‹ › and the week, and a button per day: bold today, marked when the day
/// has an entry, off for a day ahead.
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
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: Wrap(
        spacing: 4,
        runSpacing: 4,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          IconButton(
            key: const Key('journal-earlier'),
            tooltip: 'Tydzień wcześniej (Esc, potem ←)',
            icon: const Icon(Icons.chevron_left),
            onPressed: () => onStep(-1),
          ),
          IconButton(
            key: const Key('journal-later'),
            tooltip: 'Tydzień później (→)',
            icon: const Icon(Icons.chevron_right),
            onPressed: onThisWeek == null ? null : () => onStep(1),
          ),
          Text(
            'Tydzień ${isoWeekOf(monday).week} · ${weekTitle(monday)}',
            key: const Key('journal-week'),
            style: theme.textTheme.titleSmall,
          ),
          const SizedBox(width: 8),
          for (var i = 0; i < 7; i++)
            if (dayAfter(monday, i) case final day)
              TextButton(
                key: Key('journal-day-$i'),
                onPressed: !week.loaded || day.isAfter(today)
                    ? null
                    : () => onDay(day),
                child: Text(
                  '${_short[i]} ${day.day}'
                  '${written.contains(day) ? ' •' : ''}',
                  style: day == today
                      ? const TextStyle(fontWeight: FontWeight.bold)
                      : null,
                ),
              ),
          if (onThisWeek != null)
            TextButton(
              key: const Key('journal-this-week'),
              onPressed: onThisWeek,
              child: const Text('Ten tydzień'),
            ),
        ],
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
