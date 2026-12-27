import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pa_core/core/changes/pa_changes.dart';
import 'package:pa_core/core/network/api_client.dart';

import 'package:desk_agent/core/api_client_provider.dart';
import 'package:desk_agent/core/changes/pa_changes_provider.dart';

void main() {
  test('a read watching an area reads again only for its areas', () async {
    var reads = 0;
    final filesRead = FutureProvider.autoDispose<int>((ref) {
      watchAreas(ref, [PaArea.files, PaArea.matters]);
      return ++reads;
    });
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final sub = container.listen(filesRead, (_, _) {});
    addTearDown(sub.close);
    await container.read(filesRead.future);
    expect(reads, 1);

    final ticks = container.read(areaTicksProvider.notifier);
    // The first hello is the start: nothing to read again.
    ticks.take(const PaChange.hello(1));
    await container.read(filesRead.future);
    expect(reads, 1);

    ticks.take(const PaChange(seq: 2, areas: {'shopping'}));
    await container.read(filesRead.future);
    expect(reads, 1, reason: 'shopping is not shown');

    ticks.take(const PaChange(seq: 3, areas: {'files'}));
    await container.read(filesRead.future);
    expect(reads, 2);

    // A later hello (a new connection) and "all" read everything.
    ticks.take(const PaChange.hello(3));
    await container.read(filesRead.future);
    expect(reads, 3);
    ticks.take(const PaChange(seq: 4, areas: {PaChange.all}));
    await container.read(filesRead.future);
    expect(reads, 4);
  });

  test('the listener is not started without an address', () {
    final container = ProviderContainer(
      overrides: [apiClientProvider.overrideWithValue(ApiClient())],
    );
    addTearDown(container.dispose);
    expect(container.read(paChangesListenerProvider).running, isFalse);
  });
}
