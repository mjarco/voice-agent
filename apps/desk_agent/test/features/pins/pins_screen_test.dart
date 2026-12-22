import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pa_core/core/models/pin.dart';
import 'package:pa_core/features/pins/domain/pins_repository.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:desk_agent/config/desk_config_provider.dart';
import 'package:desk_agent/config/desk_config_service.dart';
import 'package:desk_agent/config/token_store.dart';
import 'package:desk_agent/features/pins/pins_providers.dart';
import 'package:desk_agent/features/pins/pins_screen.dart';

class InMemoryTokenStore implements TokenStore {
  String? value;
  @override
  Future<String?> read() async => value;
  @override
  Future<void> write(String v) async => value = v;
  @override
  Future<void> delete() async => value = null;
}

class FakePinsRepository implements PinsRepository {
  FakePinsRepository({this.items, this.error});
  final List<PinSummary>? items;
  final Object? error;

  @override
  Future<List<PinSummary>> fetchPins() async {
    if (error != null) throw error!;
    return items!;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('not used in this slice');
}

final _sample = [
  PinSummary.fromMap({
    'record_id': 'r1',
    'pin_name': 'Numer do hydraulika',
    'created_at': '2026-12-20T10:00:00Z',
  }),
  PinSummary.fromMap({
    'record_id': 'r2',
    'pin_name': 'Rozmiar buta córki',
    'created_at': '2026-12-18T12:00:00Z',
  }),
];

Future<Widget> _host({
  required String? apiBaseUrl,
  required PinsRepository repo,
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
      pinsRepositoryProvider.overrideWithValue(repo),
    ],
    child: const MaterialApp(home: Scaffold(body: PinsScreen())),
  );
}

void main() {
  testWidgets('unconfigured shows the connect prompt, not the pins', (t) async {
    await t.pumpWidget(await _host(
      apiBaseUrl: null,
      repo: FakePinsRepository(items: _sample),
    ));
    await t.pumpAndSettle();
    expect(find.text('Najpierw połącz z personal-agent'), findsOneWidget);
    expect(find.text('Numer do hydraulika'), findsNothing);
  });

  testWidgets('configured renders pins with their date', (t) async {
    await t.pumpWidget(await _host(
      apiBaseUrl: 'http://host:8898/api/v1',
      repo: FakePinsRepository(items: _sample),
    ));
    await t.pumpAndSettle();
    expect(find.text('Numer do hydraulika'), findsOneWidget);
    expect(find.text('Rozmiar buta córki'), findsOneWidget);
    expect(find.text('2026-12-20'), findsOneWidget);
  });

  testWidgets('empty shows the no-pins state', (t) async {
    await t.pumpWidget(await _host(
      apiBaseUrl: 'http://host:8898/api/v1',
      repo: FakePinsRepository(items: const []),
    ));
    await t.pumpAndSettle();
    expect(find.text('Brak pinezek.'), findsOneWidget);
  });

  testWidgets('an error shows the message and a retry', (t) async {
    await t.pumpWidget(await _host(
      apiBaseUrl: 'http://host:8898/api/v1',
      repo: FakePinsRepository(error: PinsGeneralException('Brak sieci')),
    ));
    await t.pumpAndSettle();
    expect(find.textContaining('Brak sieci'), findsOneWidget);
    expect(find.text('Spróbuj ponownie'), findsOneWidget);
  });
}
