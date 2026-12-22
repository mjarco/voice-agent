import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pa_core/core/models/matter.dart';
import 'package:pa_core/features/matters/domain/matters_repository.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:desk_agent/config/desk_config_provider.dart';
import 'package:desk_agent/config/desk_config_service.dart';
import 'package:desk_agent/config/token_store.dart';
import 'package:desk_agent/features/matters/matters_providers.dart';
import 'package:desk_agent/features/matters/matters_screen.dart';

class InMemoryTokenStore implements TokenStore {
  String? value;
  @override
  Future<String?> read() async => value;
  @override
  Future<void> write(String v) async => value = v;
  @override
  Future<void> delete() async => value = null;
}

/// Read-only fake: only [fetchMatters] is exercised by this slice.
class FakeMattersRepository implements MattersRepository {
  FakeMattersRepository({this.items, this.error});
  final List<MatterSummary>? items;
  final Object? error;

  @override
  Future<List<MatterSummary>> fetchMatters(
      {MatterFilter filter = MatterFilter.current}) async {
    if (error != null) throw error!;
    return items!;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('not used in this slice');
}

final _sample = [
  MatterSummary.fromMap({
    'id': '1',
    'title': 'Przepisanie działki',
    'status': 'active',
    'next_step': 'Umówić notariusza',
  }),
  MatterSummary.fromMap({
    'id': '2',
    'title': 'Zwrot do sklepu',
    'status': 'waiting',
    'waiting_for': 'odpowiedź sklepu',
  }),
  MatterSummary.fromMap({
    'id': '3',
    'title': 'Stary projekt',
    'status': 'paused',
    'standing_still': true,
    'last_entry': 'nic od tygodnia',
  }),
];

Future<Widget> _host({
  required String? apiBaseUrl,
  required MattersRepository repo,
}) async {
  SharedPreferences.setMockInitialValues(
      apiBaseUrl == null ? {} : {'pa_api_base_url': apiBaseUrl});
  final service = DeskConfigService(
    prefs: await SharedPreferences.getInstance(),
    tokenStore: InMemoryTokenStore(),
  );
  return ProviderScope(
    overrides: [
      deskConfigServiceProvider.overrideWithValue(service),
      mattersRepositoryProvider.overrideWithValue(repo),
    ],
    child: const MaterialApp(home: Scaffold(body: MattersScreen())),
  );
}

void main() {
  testWidgets('unconfigured shows the connect prompt, not the matters',
      (t) async {
    await t.pumpWidget(await _host(
      apiBaseUrl: null,
      repo: FakeMattersRepository(items: _sample),
    ));
    await t.pumpAndSettle();
    expect(find.text('Najpierw połącz z personal-agent'), findsOneWidget);
    expect(find.text('Przepisanie działki'), findsNothing);
  });

  testWidgets('configured renders matters with status and detail', (t) async {
    await t.pumpWidget(await _host(
      apiBaseUrl: 'http://host:8898/api/v1',
      repo: FakeMattersRepository(items: _sample),
    ));
    await t.pumpAndSettle();
    expect(find.text('Przepisanie działki'), findsOneWidget);
    expect(find.text('aktywna'), findsOneWidget);
    expect(find.text('Umówić notariusza'), findsOneWidget);
    expect(find.text('Czeka na: odpowiedź sklepu'), findsOneWidget);
    expect(find.text('Stoi w miejscu'), findsOneWidget);
  });

  testWidgets('empty shows the no-matters state', (t) async {
    await t.pumpWidget(await _host(
      apiBaseUrl: 'http://host:8898/api/v1',
      repo: FakeMattersRepository(items: const []),
    ));
    await t.pumpAndSettle();
    expect(find.text('Brak spraw.'), findsOneWidget);
  });

  testWidgets('an error shows the message and a retry', (t) async {
    await t.pumpWidget(await _host(
      apiBaseUrl: 'http://host:8898/api/v1',
      repo: FakeMattersRepository(error: MattersGeneralException('Brak sieci')),
    ));
    await t.pumpAndSettle();
    expect(find.textContaining('Brak sieci'), findsOneWidget);
    expect(find.text('Spróbuj ponownie'), findsOneWidget);
  });
}
