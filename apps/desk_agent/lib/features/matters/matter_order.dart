import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pa_core/core/models/matter.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:pa_core/core/words/fuzzy_search.dart';
import 'package:desk_agent/features/common/signals.dart';
import 'package:desk_agent/features/matters/matter_tree.dart';

/// How the matters stand within each group of the list (Z16; the owner's
/// "wyjaśnić/opracować kolejność").
enum MatterOrder {
  activity(
    'Ostatni ruch',
    'Najpierw sprawa, w której coś zaszło ostatnio: wpis, plik, zadanie '
        'dodane albo odhaczone, rozmowa. Mini sprawy też się liczą.',
  ),
  urgency(
    'Co pilne',
    'Najpierw zaległe, potem według najbliższego terminu. Bez terminu: '
        'najpierw ważne.',
  ),
  name('Nazwa', 'Od A do Z.');

  const MatterOrder(this.label, this.meaning);
  final String label;
  final String meaning;
}

class MatterOrderController extends StateNotifier<MatterOrder> {
  MatterOrderController(this._prefs) : super(MatterOrder.activity) {
    _load();
  }

  static const prefsKey = 'desk_matter_order';

  final Future<SharedPreferences> Function() _prefs;
  bool _touched = false;

  Future<void> _load() async {
    try {
      final kept = (await _prefs()).getString(prefsKey);
      if (!mounted || _touched) return;
      state = MatterOrder.values.asNameMap()[kept] ?? state;
    } on Object {
      // Nothing kept: the order of the last move.
    }
  }

  void pick(MatterOrder order) {
    _touched = true;
    state = order;
    _prefs()
        .then((p) => p.setString(prefsKey, order.name))
        .catchError((_) => false);
  }
}

final matterOrderProvider =
    StateNotifierProvider<MatterOrderController, MatterOrder>(
      (_) => MatterOrderController(SharedPreferences.getInstance),
    );

/// [nodes] in [order]. They come from personal-agent by the last move in the
/// whole tree of each, which also settles what [order] leaves equal.
List<MatterTreeNode> inOrder(List<MatterTreeNode> nodes, MatterOrder order) {
  int byUrgency(MatterSummary a, MatterSummary b) {
    final p = a.progress, q = b.progress;
    final late = lateTone(q.late).index.compareTo(lateTone(p.late).index);
    if (late != 0) return late;
    final d = p.next?.dueOn, e = q.next?.dueOn;
    if (d != e) return d == null ? 1 : (e == null ? -1 : d.compareTo(e));
    int high(MatterSummary m) => m.nature?.isHigh ?? false ? 0 : 1;
    return high(a).compareTo(high(b));
  }

  int compare(MatterSummary a, MatterSummary b) => switch (order) {
    MatterOrder.activity => 0,
    MatterOrder.urgency => byUrgency(a, b),
    MatterOrder.name => foldForSearch(
      a.title,
    ).compareTo(foldForSearch(b.title)),
  };
  final placed = nodes.indexed.toList()
    ..sort((a, b) {
      final c = compare(a.$2.matter, b.$2.matter);
      return c != 0 ? c : a.$1.compareTo(b.$1);
    });
  return [for (final (_, n) in placed) n];
}

/// The order's name over the list; a click says what each one means.
class MatterOrderButton extends ConsumerWidget {
  const MatterOrderButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final order = ref.watch(matterOrderProvider);
    final theme = Theme.of(context);
    return PopupMenuButton<MatterOrder>(
      key: const Key('matters-order'),
      tooltip: 'Kolejność spraw. ${order.meaning}',
      position: PopupMenuPosition.under,
      constraints: const BoxConstraints(maxWidth: 360),
      onSelected: ref.read(matterOrderProvider.notifier).pick,
      itemBuilder: (_) => [
        for (final o in MatterOrder.values)
          CheckedPopupMenuItem(
            key: Key('matters-order-${o.name}'),
            value: o,
            checked: o == order,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(o.label),
                  Text(o.meaning, style: theme.textTheme.bodySmall),
                ],
              ),
            ),
          ),
      ],
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.sort, size: 18),
            const SizedBox(width: 8),
            Text(order.label, style: theme.textTheme.labelLarge),
          ],
        ),
      ),
    );
  }
}
