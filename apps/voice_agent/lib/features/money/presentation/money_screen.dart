import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:pa_core/features/money/domain/money.dart';
import 'package:voice_agent/core/providers/pa_changes_provider.dart';
import 'package:voice_agent/core/widgets/glass.dart';
import 'package:voice_agent/features/money/presentation/money_providers.dart';
import 'package:voice_agent/features/money/presentation/money_words.dart';

/// "Do doprecyzowania": the movements the bank's notifications left open,
/// each to settle in the form, and "+" for one typed by hand. The budget and
/// the list of movements are desk-agent's.
class MoneyScreen extends ConsumerWidget {
  const MoneyScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    listenToArea(ref, 'finance', () => ref.invalidate(moneyProvider));
    final state = ref.watch(moneyProvider);
    final view = state.valueOrNull;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Do doprecyzowania'),
        actions: [
          GlassIconButton(
            key: const Key('money-add'),
            icon: Icons.add,
            tooltip: 'Dodaj ruch',
            onPressed: () => context.push('/money/new'),
          ),
          const SizedBox(width: 14),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () async {
          ref.invalidate(moneyProvider);
          try {
            await ref.read(moneyProvider.future);
          } on Object {
            // Said on the page.
          }
        },
        child: ListView(
          key: const Key('money-list'),
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.only(top: 8, bottom: 32),
          children: [
            if (state.hasError)
              Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  errorText(state.error!),
                  key: const Key('money-error'),
                  textAlign: TextAlign.center,
                ),
              ),
            if (view == null && !state.hasError)
              const Padding(
                padding: EdgeInsets.only(top: 96),
                child: Center(child: CircularProgressIndicator()),
              ),
            if (view != null && view.rows.isEmpty)
              const Padding(
                padding: EdgeInsets.fromLTRB(32, 96, 32, 0),
                child: Text(
                  'Wszystko doprecyzowane.',
                  textAlign: TextAlign.center,
                ),
              ),
            if (view != null && view.rows.isNotEmpty)
              GlassList(
                children: [for (final m in view.rows) _row(context, view, m)],
              ),
          ],
        ),
      ),
    );
  }

  Widget _row(BuildContext context, MoneyView view, MoneyMovement m) {
    final who = m.counterparty.isNotEmpty
        ? m.counterparty
        : m.suggestion?.place ?? '';
    return ListTile(
      key: Key('money-movement-${m.id}'),
      title: Text(
        [movementAmount(m), if (who.isNotEmpty) who].join(' · '),
      ),
      subtitle: Text(
        [
          [
            dayTime(m.at),
            if (view.account(m.accountId) case final a?) a.name,
          ].join(' · '),
          m.pair != null
              ? 'Przelew własny?'
              : 'Do ustalenia: ${m.clarify.map(clarifyLabel).join(', ')}',
        ].join('\n'),
      ),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => context.push('/money/${m.id}'),
    );
  }
}

/// Several reads fail as one [ParallelWaitError]; the owner reads the first
/// one's words.
String errorText(Object e) {
  if (e is ParallelWaitError<dynamic, dynamic>) {
    final errors = e.errors;
    if (errors is (AsyncError?, AsyncError?, AsyncError?)) {
      final first = errors.$1 ?? errors.$2 ?? errors.$3;
      if (first != null) return '${first.error}';
    }
  }
  return '$e';
}
