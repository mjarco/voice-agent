import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pa_core/core/network/api_client.dart';
import 'package:pa_core/core/network/sse_client.dart';
import 'package:voice_agent/core/providers/agenda_changes_provider.dart';
import 'package:voice_agent/core/providers/agent_turns_provider.dart';
import 'package:voice_agent/core/providers/api_client_provider.dart';
import 'package:voice_agent/core/providers/app_foreground_provider.dart';
import 'package:voice_agent/core/providers/pa_changes_provider.dart';
import 'package:voice_agent/core/providers/progress_changes_provider.dart';
import 'package:voice_agent/core/providers/shopping_list_changes_provider.dart';

/// Every GET opens a new connection the test writes into.
class _Sse extends SseClient {
  _Sse(String? url) : super(apiClient: ApiClient(baseUrl: url));

  final open = <StreamController<SseEvent>>[];

  @override
  Stream<SseEvent> get(String path) {
    final c = StreamController<SseEvent>();
    open.add(c);
    return c.stream;
  }

  void hello() =>
      open.last.add(const SseEvent(event: 'hello', data: '{"seq":1}'));

  void change(String area) => open.last.add(
    SseEvent(event: 'change', data: '{"seq":2,"areas":["$area"]}'),
  );
}

void main() {
  Future<void> settle() =>
      Future<void>.delayed(const Duration(milliseconds: 60));

  (ProviderContainer, _Sse) start({
    String? url = 'http://pa.test/api/v1',
    Duration fresh = const Duration(seconds: 5),
  }) {
    final sse = _Sse(url);
    final c = ProviderContainer(
      overrides: [
        sseClientProvider.overrideWithValue(sse),
        paChangesTimingProvider.overrideWithValue(
          PaChangesTiming(
            gather: const Duration(milliseconds: 20),
            leave: const Duration(milliseconds: 20),
            fresh: fresh,
          ),
        ),
      ],
    );
    addTearDown(c.dispose);
    c.listen(paChangesBridgeProvider, (_, _) {});
    return (c, sse);
  }

  test('a change reaches the screens of its area, gathered into one', () async {
    final (c, sse) = start();
    sse
      ..hello()
      ..change('commitments')
      ..change('commitments')
      ..change('shopping');
    await settle();
    expect(c.read(agendaChangesProvider), 1);
    expect(c.read(progressChangesProvider), 1);
    expect(c.read(shoppingListChangesProvider), 1);
    expect(c.read(agentTurnsProvider), 0);
    expect(c.read(paChangeProvider)!.touches('shopping'), isTrue);
    expect(c.read(paChangeProvider)!.touches('pins'), isFalse);
  });

  test('a written day story is not passed on: reading it would loop', () async {
    final (c, sse) = start();
    sse
      ..hello()
      ..change('today');
    await settle();
    expect(c.read(agentTurnsProvider), 0);
    expect(c.read(progressChangesProvider), 0);
  });

  test('closed in the background; back on screen everything is read again',
      () async {
    final (c, sse) = start();
    sse.hello();
    await settle();
    expect(c.read(paChangeProvider), isNull);

    c.read(appForegroundedProvider.notifier).state = false;
    await settle();
    expect(sse.open.single.hasListener, isFalse);

    c.read(appForegroundedProvider.notifier).state = true;
    await settle();
    expect(sse.open, hasLength(2));
    sse.hello();
    await settle();
    expect(c.read(paChangeProvider)!.touches('pins'), isTrue);
    expect(c.read(agendaChangesProvider), 1);
  });

  test('a short look away keeps the connection', () async {
    final (c, sse) = start();
    c.read(appForegroundedProvider.notifier).state = false;
    c.read(appForegroundedProvider.notifier).state = true;
    await settle();
    expect(sse.open, hasLength(1));
    expect(sse.open.single.hasListener, isTrue);
  });

  test('a first hello that came late is a change: the server was away',
      () async {
    final (c, sse) = start(fresh: Duration.zero);
    sse.hello();
    await settle();
    expect(c.read(agendaChangesProvider), 1);
  });

  test('nothing listens without an address', () {
    final (_, sse) = start(url: null);
    expect(sse.open, isEmpty);
  });
}
