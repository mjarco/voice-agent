import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pa_core/features/finance/domain/gem.dart';
import 'package:pa_core/features/money/domain/money.dart' show parseMonth;

import 'package:desk_agent/features/common/section_view.dart';
import 'package:desk_agent/features/common/signals.dart';
import 'package:desk_agent/features/finance/finance_cards.dart';
import 'package:desk_agent/features/finance/finance_chart.dart';
import 'package:desk_agent/features/finance/finance_providers.dart';
import 'package:desk_agent/features/finance/finance_words.dart';
import 'package:desk_agent/features/finance/money_words.dart';

/// GEM: the rule's last final signal and what it says to hold, the current
/// month read so far (not final), when to look next, each governed account
/// against the signal with its steps, the kept signals and the rule itself.
/// Shown here only: no reminder, no notification (the owner, 2026-12-26).
class GemView extends ConsumerWidget {
  const GemView({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final report = ref.watch(gemReportProvider);
    return report.when(
      skipLoadingOnReload: true,
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => SectionError(
        message: '$e',
        onRetry: () => ref.invalidate(gemReportProvider),
      ),
      data: (r) => _Body(report: r),
    );
  }
}

/// "maj 2026" from "2026-05".
String _month(String key) => monthKeyName(key);

/// The month after "2026-05": "czerwiec 2026".
String _nextMonth(String key) {
  final m = parseMonth(key);
  return m == null ? key : monthName(DateTime(m.year, m.month + 1));
}

class _Body extends ConsumerWidget {
  const _Body({required this.report});

  final GemReport report;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final r = report;
    final s = r.signal;
    final agree = r.accounts.where((a) => a.compliant).length;
    final toDo = r.accounts.length - agree;
    return SignalColumns(
      name: 'gem',
      padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
      leftFlex: 3,
      rightFlex: 2,
      top: [
        if (r.missing.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              'PA nie ma jeszcze notowań: ${r.missing.join(', ')}.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: toneColors(context, SignalTone.waiting)!.ink,
              ),
            ),
          ),
        SignalTiles(
          tiles: [
            SignalTile(
              icon: Icons.trending_up,
              label: 'Sygnał wskazuje',
              value: s == null
                  ? 'jeszcze nic'
                  : s.pickName.isEmpty
                  ? s.pick
                  : s.pickName,
              tone: s == null ? SignalTone.none : SignalTone.moved,
            ),
            SignalTile(
              key: const Key('gem-since'),
              icon: Icons.history,
              label: 'Bez zmiany',
              value: s == null ? '–' : _unchanged(s, r.history),
            ),
            SignalTile(
              key: const Key('gem-agree'),
              icon: toDo > 0 ? Icons.warning_amber : Icons.check,
              label: 'Konta zgodne',
              value: s == null || r.accounts.isEmpty
                  ? '–'
                  : '$agree z ${r.accounts.length}',
              tone: s == null || r.accounts.isEmpty
                  ? SignalTone.none
                  : toDo > 0
                  ? SignalTone.waiting
                  : SignalTone.moved,
            ),
            SignalTile(
              key: const Key('gem-next-check'),
              icon: Icons.event_outlined,
              label: 'Następne sprawdzenie',
              value: r.nextCheck.isEmpty ? '–' : dayKeyName(r.nextCheck),
            ),
          ],
        ),
      ],
      left: [
        FinanceCard(
          title: 'Co zrobić',
          icon: Icons.checklist,
          about: 'Konta wobec sygnału; zgodne: poza wskazaniem mniej niż 2 %.',
          child: s == null
              ? const Text('Bez sygnału nie ma z czym porównać.')
              : r.accounts.isEmpty
              ? const Text('Rejestr nie ma kont tej reguły.')
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // What asks for something first.
                    for (final a in [
                      ...r.accounts.where((a) => !a.compliant),
                      ...r.accounts.where((a) => a.compliant),
                    ])
                      _Account(account: a, pick: s.pickName),
                  ],
                ),
        ),
        FinanceCard(
          title: s == null ? 'Sygnał' : 'Sygnał za ${_month(s.month)}',
          icon: Icons.flag_outlined,
          about: s == null
              ? null
              : 'Ostateczny, z zamknięcia ${dayKeyName(s.day)}; obowiązuje '
                    'w następnym miesiącu: ${_nextMonth(s.month)}.',
          child: s == null
              ? const Text(
                  'Nie ma jeszcze ostatecznego sygnału: pierwszy przyjdzie '
                  'po końcu miesiąca, gdy PA będzie mieć notowania.',
                )
              : _Signal(signal: s, settings: r.settings),
        ),
        if (r.backtest.length > 1)
          FinanceCard(
            title: 'Gdyby trzymać wskazania',
            icon: Icons.show_chart,
            about:
                '100 na starcie, każde wskazanie przez następny miesiąc, w '
                'USD, bez kosztów.',
            child: FinanceLineChart(
              key: const Key('gem-backtest'),
              label: 'Wzrost 100 trzymając wskazania GEM',
              tick: (v) => number(v, 0),
              height: 170,
              head: monthName,
              series: [
                FinanceSeries(
                  name: 'GEM',
                  color: FinanceColors.of(context).series[0],
                  points: [
                    for (final p in r.backtest)
                      if (parseMonth(p.month) case final d?) (d, p.index),
                  ],
                ),
              ],
              tip: (d) {
                final p = r.backtest.firstWhere(
                  (x) => parseMonth(x.month) == d,
                );
                return [
                  ('Wartość', number(p.index), null),
                  ('Wskazanie', r.settings.nameOf(p.pick), null),
                ];
              },
            ),
          ),
      ],
      right: [
        FinanceCard(
          title: r.preview == null
              ? 'Podgląd bieżącego miesiąca'
              : 'Podgląd: ${_month(r.preview!.month)}',
          icon: Icons.visibility_outlined,
          about: r.preview == null
              ? null
              : 'Z zamknięcia ${dayKeyName(r.preview!.day)}; nie '
                    'ostateczny, może się jeszcze zmienić. Sprawdzenie jest w '
                    'ostatni dzień roboczy miesiąca.',
          child: r.preview == null
              ? const Text('Bez notowań nie ma podglądu.')
              : _Signal(signal: r.preview!, settings: r.settings, against: s),
        ),
        FinanceCard(
          title: 'Historia sygnałów',
          icon: Icons.history,
          about:
              'Od najnowszego; zmiana: inne wskazanie niż miesiąc wcześniej.',
          child: _History(history: r.history),
        ),
        FinanceCard(
          title: 'Reguła',
          icon: Icons.tune,
          about: r.isDefault
              ? 'Klasyczna (nie zapisano własnej).'
              : 'Nowa reguła liczy nowe miesiące; zapisane sygnały zostają.',
          trailing: TextButton(
            key: const Key('gem-edit'),
            onPressed: () => _editSettings(context, ref, r.settings),
            child: const Text('Zmień'),
          ),
          child: _Settings(settings: r.settings),
        ),
      ],
    );
  }

  /// How long the signal has pointed at the same: the newest months of
  /// [history] (newest first) with its pick. At least so long when the
  /// history does not reach the change.
  static String _unchanged(GemSignal s, List<GemSignal> history) {
    final n = history.takeWhile((h) => h.pick == s.pick).length;
    if (n == 0) return '–';
    if (n == 1 && s.changed) return 'zmiana w tym sygnale';
    final months = monthsCount(n);
    final known = history[n - 1].changed || n < history.length;
    return known ? months : 'co najmniej $months';
  }
}

class _Signal extends StatelessWidget {
  const _Signal({required this.signal, required this.settings, this.against});

  final GemSignal signal;
  final GemSettings settings;

  /// The final signal a preview is compared with.
  final GemSignal? against;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = FinanceColors.of(context);
    final s = signal;
    final preview = !s.isFinal;
    final differs =
        preview &&
        against != null &&
        s.pick.isNotEmpty &&
        s.pick != against!.pick;
    final highlight = preview && (s.changed || differs);
    final style = theme.textTheme.bodySmall;
    // Larger text leaves no place for the role beside the name.
    final large = MediaQuery.textScalerOf(context).scale(10) > 12;
    Widget row(GemReturn r, String role, {bool bold = false}) {
      final said = Text(role, style: style?.copyWith(color: colors.label));
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    '${r.name.isEmpty ? settings.nameOf(r.symbol) : r.name} (${r.symbol})',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: style?.copyWith(
                      fontWeight: bold ? FontWeight.w700 : null,
                    ),
                  ),
                  if (large) said,
                ],
              ),
            ),
            const SizedBox(width: 8),
            if (!large)
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 130),
                child: said,
              ),
            ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 80),
              child: Text(
                pct(r.returnPct),
                textAlign: TextAlign.end,
                style: style?.copyWith(color: colors.of(r.returnPct)),
              ),
            ),
          ],
        ),
      );
    }

    final tested = s.testedReturn;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          key: Key(preview ? 'gem-preview-pick' : 'gem-pick'),
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: highlight
                ? theme.colorScheme.tertiaryContainer
                : theme.colorScheme.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                preview ? 'Na dziś wskazuje' : 'Trzymaj',
                style: theme.textTheme.bodySmall,
              ),
              Text(
                s.pickName.isEmpty ? s.pick : '${s.pickName} (${s.pick})',
                style: theme.textTheme.titleMedium?.copyWith(
                  color: highlight
                      ? theme.colorScheme.onTertiaryContainer
                      : null,
                ),
              ),
              Text(
                s.buy.isEmpty
                    ? 'Instrument nie wybrany: ustaw go w regule.'
                    : 'Na kontach: ${s.buy}',
                style: theme.textTheme.bodySmall,
              ),
              if (highlight)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    against == null
                        ? 'Zmiana wobec poprzedniego miesiąca.'
                        : 'Zmiana: obecny sygnał to '
                              '${against!.pickName.isEmpty ? against!.pick : against!.pickName}.',
                    style: theme.textTheme.bodySmall?.copyWith(
                      fontWeight: FontWeight.w600,
                      color: theme.colorScheme.onTertiaryContainer,
                    ),
                  ),
                )
              else if (!preview && s.changed)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    'Zmiana wobec poprzedniego miesiąca.',
                    style: theme.textTheme.bodySmall?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        Text(
          'Zwroty z ${settings.windowMonths} mies.'
          '${s.returns.isEmpty ? '' : ' (${dayKeyName(s.returns.first.from)} – ${dayKeyName(s.returns.first.to)})'}',
          style: style?.copyWith(fontWeight: FontWeight.w600),
        ),
        for (final r in s.returns)
          row(
            r,
            r.symbol == s.tested ? 'kandydat, testowany' : 'kandydat',
            bold: r.symbol == s.pick,
          ),
        row(s.defensive, 'obligacje', bold: s.defensive.symbol == s.pick),
        row(s.benchmark, 'bony (próg)'),
        const SizedBox(height: 6),
        Text(
          key: Key(preview ? 'gem-preview-absolute' : 'gem-absolute'),
          s.tested.isEmpty
              ? 'Test bezwzględny: –'
              : 'Test bezwzględny: ${settings.nameOf(s.tested)} '
                    '${tested == null ? '' : pct(tested)} wobec bonów '
                    '${pct(s.benchmark.returnPct)}: '
                    '${s.absolute ? 'zdany, akcje' : 'niezdany, obligacje'}.',
          style: style,
        ),
      ],
    );
  }
}

/// An account against the signal: agreed in one row, else its steps in
/// order.
class _Account extends StatelessWidget {
  const _Account({required this.account, required this.pick});

  final GemAccount account;
  final String pick;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final a = account;
    final holds =
        '${zl(a.valuePln)}; we wskazaniu ${zl(a.inPickPln)} '
        '(${number(a.inPickPct, 0)} %)'
        '${a.cashPln > 0 ? ', gotówka ${zl(a.cashPln)}' : ''}';
    final mark = SignalChip(
      a.compliant ? 'zgodne' : 'niezgodne',
      key: Key('gem-compliant-${a.account}'),
      tone: a.compliant ? SignalTone.moved : SignalTone.waiting,
    );
    if (a.compliant) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: SignalRow(
          title: a.account,
          kind: 'ongoing',
          icon: Icons.check,
          subtitle: Text(holds),
          trailing: mark,
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(a.account, style: theme.textTheme.titleSmall),
              ),
              mark,
            ],
          ),
          const SizedBox(height: 2),
          Text(holds, style: theme.textTheme.bodySmall),
          const SizedBox(height: 6),
          for (final (i, s) in a.steps.indexed)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: SignalRow(
                title: gemStepText(s, pick: pick),
                kind: switch (s.action) {
                  'sell' => 'deadline',
                  'buy' => 'errand',
                  _ => 'idea',
                },
                icon: switch (s.action) {
                  'sell' => Icons.swap_horiz,
                  'buy' => Icons.add,
                  _ => Icons.help_outline,
                },
                when: 'krok ${i + 1}',
              ),
            ),
          if (a.steps.isEmpty)
            Text('Brak kroków.', style: theme.textTheme.bodySmall),
        ],
      ),
    );
  }
}

class _History extends StatelessWidget {
  const _History({required this.history});

  final List<GemSignal> history;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (history.isEmpty) {
      return const Text('Nie ma jeszcze zapisanych sygnałów.');
    }
    return Column(
      children: [
        for (final s in history)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(
              children: [
                Expanded(
                  flex: 2,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(_month(s.month), style: theme.textTheme.bodyMedium),
                      Text(
                        s.absolute ? 'test zdany' : 'test niezdany',
                        style: theme.textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  flex: 3,
                  child: Text(
                    s.pickName.isEmpty ? s.pick : '${s.pickName} (${s.pick})',
                    textAlign: TextAlign.end,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                if (s.changed) ...[
                  const SizedBox(width: 8),
                  SignalChip(
                    'zmiana',
                    key: Key('gem-changed-${s.month}'),
                    tone: SignalTone.waiting,
                  ),
                ],
              ],
            ),
          ),
      ],
    );
  }
}

class _Settings extends StatelessWidget {
  const _Settings({required this.settings});

  final GemSettings settings;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.bodySmall;
    final g = settings;
    String asset(GemAsset a) =>
        '${a.label} → ${a.buy.isEmpty ? 'instrument nie wybrany' : a.buy}';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final c in g.candidates)
          Text('Kandydat: ${asset(c)}', style: style),
        Text('Obligacje: ${asset(g.defensive)}', style: style),
        Text('Próg (bony): ${g.benchmark.label}', style: style),
        Text(
          'Test bezwzględny: '
          '${g.absoluteOn.isEmpty ? 'najsilniejszy kandydat' : g.nameOf(g.absoluteOn)}',
          style: style,
        ),
        Text('Okno: ${g.windowMonths} mies.', style: style),
        Text('Konta: ${g.accounts.join(', ')}', style: style),
      ],
    );
  }
}

/// The rule's instruments, window, test and accounts; the funds themselves
/// are changed in the browser.
Future<void> _editSettings(
  BuildContext context,
  WidgetRef ref,
  GemSettings settings,
) async {
  final saved = await showDialog<GemSettings>(
    context: context,
    builder: (c) => GemSettingsDialog(settings: settings),
  );
  if (saved == null || !context.mounted) return;
  final messenger = ScaffoldMessenger.maybeOf(context);
  try {
    await ref.read(gemRepositoryProvider).saveSettings(saved);
    messenger?.showSnackBar(const SnackBar(content: Text('Reguła zapisana.')));
  } on Object catch (e) {
    messenger?.showSnackBar(SnackBar(content: Text('Nie zapisano: $e')));
  }
  ref.invalidate(gemReportProvider);
}

class GemSettingsDialog extends StatefulWidget {
  const GemSettingsDialog({super.key, required this.settings});

  final GemSettings settings;

  @override
  State<GemSettingsDialog> createState() => _GemSettingsDialogState();
}

class _GemSettingsDialogState extends State<GemSettingsDialog> {
  late final List<TextEditingController> _buys = [
    for (final a in widget.settings.candidates)
      TextEditingController(text: a.buy),
  ];
  late final TextEditingController _defensive = TextEditingController(
    text: widget.settings.defensive.buy,
  );
  late final TextEditingController _window = TextEditingController(
    text: '${widget.settings.windowMonths}',
  );
  late final TextEditingController _accounts = TextEditingController(
    text: widget.settings.accounts.join(', '),
  );
  late String _absolute = widget.settings.absoluteOn;
  String? _error;

  @override
  void dispose() {
    for (final c in [..._buys, _defensive, _window, _accounts]) {
      c.dispose();
    }
    super.dispose();
  }

  void _save() {
    final window = int.tryParse(_window.text.trim());
    if (window == null || window < 1 || window > 24) {
      setState(() => _error = 'Okno: od 1 do 24 miesięcy.');
      return;
    }
    final accounts = [
      for (final a in _accounts.text.split(RegExp(r'[,\s]+')))
        if (a.trim().isNotEmpty) a.trim().toUpperCase(),
    ];
    if (accounts.isEmpty) {
      setState(() => _error = 'Co najmniej jedno konto.');
      return;
    }
    final g = widget.settings;
    Navigator.pop(
      context,
      g.copyWith(
        candidates: [
          for (final (i, a) in g.candidates.indexed)
            a.withBuy(_buys[i].text.trim().toUpperCase()),
        ],
        defensive: g.defensive.withBuy(_defensive.text.trim().toUpperCase()),
        absoluteOn: _absolute,
        windowMonths: window,
        accounts: accounts,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final g = widget.settings;
    InputDecoration deco(String label, [String? helper]) =>
        InputDecoration(labelText: label, helperText: helper, isDense: true);
    return AlertDialog(
      title: const Text('Reguła GEM'),
      content: SizedBox(
        width: 460,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (i, a) in g.candidates.indexed)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: TextField(
                    key: Key('gem-buy-${a.symbol}'),
                    controller: _buys[i],
                    decoration: deco(
                      'Instrument dla ${a.label}',
                      'Kod z rejestru, pusty: nie wybrany',
                    ),
                  ),
                ),
              TextField(
                key: const Key('gem-buy-defensive'),
                controller: _defensive,
                decoration: deco('Instrument dla ${g.defensive.label}'),
              ),
              const SizedBox(height: 8),
              DropdownMenu<String>(
                key: const Key('gem-absolute'),
                label: const Text('Test bezwzględny'),
                expandedInsets: EdgeInsets.zero,
                initialSelection: _absolute,
                dropdownMenuEntries: [
                  const DropdownMenuEntry(
                    value: '',
                    label: 'Najsilniejszy kandydat',
                  ),
                  for (final a in g.candidates)
                    DropdownMenuEntry(value: a.symbol, label: a.label),
                ],
                onSelected: (v) => setState(() => _absolute = v ?? ''),
              ),
              const SizedBox(height: 8),
              TextField(
                key: const Key('gem-window'),
                controller: _window,
                decoration: deco('Okno (miesiące)', '1–24'),
              ),
              const SizedBox(height: 8),
              TextField(
                key: const Key('gem-accounts'),
                controller: _accounts,
                decoration: deco('Konta', 'np. IKE, IKZE'),
              ),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    _error!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
              const SizedBox(height: 8),
              Text(
                'Fundusze reguły (symbole) zmienia się w przeglądarce.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Anuluj'),
        ),
        FilledButton(
          key: const Key('gem-save'),
          onPressed: _save,
          child: const Text('Zapisz'),
        ),
      ],
    );
  }
}
