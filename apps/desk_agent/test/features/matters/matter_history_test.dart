import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pa_core/core/models/matter.dart';
import 'package:pa_core/testing/fake_matters_repository.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:desk_agent/config/desk_config_provider.dart';
import 'package:desk_agent/config/desk_config_service.dart';
import 'package:desk_agent/config/token_store.dart';
import 'package:desk_agent/features/matters/matter_page.dart';
import 'package:desk_agent/features/matters/matters_providers.dart';

class InMemoryTokenStore implements TokenStore {
  String? value;
  @override
  Future<String?> read() async => value;
  @override
  Future<void> write(String v) async => value = v;
  @override
  Future<void> delete() async => value = null;
}

final _today = DateTime(2026, 12, 23, 10);

/// A matter with one conversation of its own and one of a mini matter.
FakeMattersRepository _repo() {
  final m = MatterSummary.fromMap({
    'id': 'm1',
    'title': 'Prezenty',
    'status': 'active',
  });
  return FakeMattersRepository(
    matters: [m],
    details: {
      'm1': MatterDetail(
        matter: m,
        links: [
          MatterLink(
            id: 'l1',
            kind: MatterLinkKind.conversation,
            targetId: 'c1',
            label: 'Co kupić na święta',
            turns: 6,
            lastAt: _today.subtract(const Duration(days: 2)),
          ),
        ],
        miniConversations: [
          MatterLink(
            id: 'l9',
            kind: MatterLinkKind.conversation,
            targetId: 'c9',
            label: 'Szal czy rękawiczki',
            turns: 4,
            lastAt: _today.subtract(const Duration(days: 1)),
            matterId: 'm2',
            matterTitle: 'Prezent dla mamy',
          ),
        ],
      ),
    },
  );
}

Future<Widget> _host(FakeMattersRepository repo) async {
  SharedPreferences.setMockInitialValues({
    'pa_api_base_url': 'http://host:8898/api/v1',
  });
  final service = DeskConfigService(
    prefs: await SharedPreferences.getInstance(),
    tokenStore: InMemoryTokenStore(),
  );
  return ProviderScope(
    overrides: [
      deskConfigServiceProvider.overrideWithValue(service),
      mattersRepositoryProvider.overrideWithValue(repo),
      mattersClockProvider.overrideWithValue(() => _today),
      matterTasksProvider.overrideWith((ref, id) async => const []),
    ],
    child: const MaterialApp(home: MatterPage(matterId: 'm1')),
  );
}

Future<void> _wide(WidgetTester t) async {
  t.view.physicalSize = const Size(1400, 1000);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
}

void main() {
  testWidgets('a mini matter\'s conversation shows in the history with its '
      'matter, and is not unlinked here', (t) async {
    await _wide(t);
    await t.pumpWidget(await _host(_repo()));
    await t.pumpAndSettle();

    final own = find.byKey(const Key('matter-story-conversation-c1'));
    final mini = find.byKey(const Key('matter-story-mini-conversation-l9'));
    expect(own, findsOneWidget);
    expect(mini, findsOneWidget);
    expect(find.text('Rozmowa: Co kupić na święta (6)'), findsOneWidget);
    expect(
      find.text('Rozmowa w „Prezent dla mamy”: Szal czy rękawiczki (4)'),
      findsOneWidget,
    );
    // Newest first: the mini matter's talk of yesterday above.
    expect(t.getTopLeft(mini).dy, lessThan(t.getTopLeft(own).dy));
    expect(find.byKey(const Key('matter-link-remove-l1')), findsOneWidget);
    expect(find.byKey(const Key('matter-link-remove-l9')), findsNothing);
  });
}
