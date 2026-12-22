import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pa_core/features/diet/domain/diet_models.dart';
import 'package:pa_core/features/diet/domain/diet_repository.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:desk_agent/config/desk_config_provider.dart';
import 'package:desk_agent/config/desk_config_service.dart';
import 'package:desk_agent/config/token_store.dart';
import 'package:desk_agent/features/diet/diet_providers.dart';
import 'package:desk_agent/features/diet/diet_screen.dart';

class InMemoryTokenStore implements TokenStore {
  String? value;
  @override
  Future<String?> read() async => value;
  @override
  Future<void> write(String v) async => value = v;
  @override
  Future<void> delete() async => value = null;
}

class FakeDietRepository implements DietRepository {
  FakeDietRepository({this.value, this.error});
  final DietDay? value;
  final Object? error;

  @override
  Future<DietDay> day(String day) async {
    if (error != null) throw error!;
    return value!;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('not used in this slice');
}

final _day = DietDay.fromMap({
  'day': '2026-12-22',
  'target': {
    'from': '2026-12-01',
    'kcal_min': 1800,
    'kcal_max': 2200,
    'reserve_kcal': 200,
  },
  'meals': [
    {
      'id': 'm1',
      'day': '2026-12-22',
      'time': '08:30',
      'name': 'Owsianka',
      'estimate': {'kcal': 420},
    },
    {
      'id': 'm2',
      'day': '2026-12-22',
      'time': '13:00',
      'name': 'Kurczak z ryżem',
      'estimate': {'kcal': 650, 'kcal_low': 600, 'kcal_high': 700},
    },
  ],
  'eaten': {'kcal': 1070},
  'left_kcal': 1130,
  'warning': '',
  'planned': [
    {
      'id': 'p1',
      'day': '2026-12-22',
      'slot': 'dinner',
      'name': 'Sałatka',
      'estimate': {'kcal': 300},
    },
  ],
});

Future<Widget> _host({
  required String? apiBaseUrl,
  required DietRepository repo,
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
      dietRepositoryProvider.overrideWithValue(repo),
    ],
    child: const MaterialApp(home: Scaffold(body: DietScreen())),
  );
}

void main() {
  testWidgets('unconfigured shows the connect prompt, not the day', (t) async {
    await t.pumpWidget(await _host(
      apiBaseUrl: null,
      repo: FakeDietRepository(value: _day),
    ));
    await t.pumpAndSettle();
    expect(find.text('Najpierw połącz z personal-agent'), findsOneWidget);
    expect(find.text('Owsianka'), findsNothing);
  });

  testWidgets('configured renders eaten, planned and the target', (t) async {
    await t.pumpWidget(await _host(
      apiBaseUrl: 'http://host:8898/api/v1',
      repo: FakeDietRepository(value: _day),
    ));
    await t.pumpAndSettle();
    expect(find.text('Zostało 1130 kcal'), findsOneWidget);
    expect(find.textContaining('Cel: 1800–2200 kcal'), findsOneWidget);
    expect(find.text('Owsianka'), findsOneWidget);
    expect(find.text('420 kcal'), findsOneWidget);
    expect(find.text('Sałatka'), findsOneWidget);
    expect(find.text('Kolacja'), findsOneWidget);
  });

  testWidgets('an error shows the message and a retry', (t) async {
    await t.pumpWidget(await _host(
      apiBaseUrl: 'http://host:8898/api/v1',
      repo: FakeDietRepository(error: DietException('Brak sieci')),
    ));
    await t.pumpAndSettle();
    expect(find.textContaining('Brak sieci'), findsOneWidget);
    expect(find.text('Spróbuj ponownie'), findsOneWidget);
  });
}
