import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pa_core/features/shopping/domain/shopping_models.dart';
import 'package:pa_core/features/shopping/domain/shopping_repository.dart';
import 'package:pa_core/features/shopping/domain/shopping_state.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:desk_agent/config/desk_config_provider.dart';
import 'package:desk_agent/config/desk_config_service.dart';
import 'package:desk_agent/config/token_store.dart';
import 'package:desk_agent/features/shopping/shopping_providers.dart';
import 'package:desk_agent/features/shopping/shopping_screen.dart';

class InMemoryTokenStore implements TokenStore {
  String? value;
  @override
  Future<String?> read() async => value;
  @override
  Future<void> write(String v) async => value = v;
  @override
  Future<void> delete() async => value = null;
}

class FakeShoppingRepository implements ShoppingRepository {
  FakeShoppingRepository({this.catalogue, this.items, this.error});
  final ShoppingCatalogue? catalogue;
  final List<ShoppingItem>? items;
  final Object? error;

  @override
  Future<ShoppingCatalogue> fetchCatalogue() async {
    if (error != null) throw error!;
    return catalogue!;
  }

  @override
  Future<List<ShoppingItem>> fetchItems(ShoppingView view,
      {String? storeType}) async {
    if (error != null) throw error!;
    return items!;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('not used in this slice');
}

final _catalogue = ShoppingCatalogue.fromMap({
  'store_types': [
    {'id': 'drogeria', 'label': 'Drogeria', 'count': 2},
    {'id': 'spozywczy', 'label': 'Spożywczy', 'count': 1},
  ],
  'total': 3,
});

final _items = [
  ShoppingItem.fromMap({
    'id': '1',
    'text': 'Pasta do zębów',
    'state': 'to_buy',
    'store_types': ['drogeria'],
  }),
  ShoppingItem.fromMap({
    'id': '2',
    'text': 'Mleko',
    'state': 'to_buy',
    'store_types': ['spozywczy'],
  }),
  ShoppingItem.fromMap({
    'id': '3',
    'text': 'Mydło',
    'state': 'to_buy',
    'store_types': ['drogeria'],
  }),
];

Future<Widget> _host({
  required String? apiBaseUrl,
  required ShoppingRepository repo,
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
      shoppingRepositoryProvider.overrideWithValue(repo),
    ],
    child: const MaterialApp(home: Scaffold(body: ShoppingScreen())),
  );
}

void main() {
  testWidgets('unconfigured shows the connect prompt, not the list', (t) async {
    await t.pumpWidget(await _host(
      apiBaseUrl: null,
      repo: FakeShoppingRepository(catalogue: _catalogue, items: _items),
    ));
    await t.pumpAndSettle();
    expect(find.text('Najpierw połącz z personal-agent'), findsOneWidget);
    expect(find.text('Pasta do zębów'), findsNothing);
  });

  testWidgets('configured renders items with store-type chips', (t) async {
    await t.pumpWidget(await _host(
      apiBaseUrl: 'http://host:8898/api/v1',
      repo: FakeShoppingRepository(catalogue: _catalogue, items: _items),
    ));
    await t.pumpAndSettle();
    expect(find.text('Pasta do zębów'), findsOneWidget);
    expect(find.text('Mleko'), findsOneWidget);
    expect(find.text('3 rzeczy'), findsOneWidget);
    expect(find.text('Drogeria'), findsNWidgets(2));
    expect(find.text('Spożywczy'), findsOneWidget);
  });

  testWidgets('empty shows the empty-list state', (t) async {
    await t.pumpWidget(await _host(
      apiBaseUrl: 'http://host:8898/api/v1',
      repo: FakeShoppingRepository(
          catalogue: ShoppingCatalogue.fromMap(const {'total': 0}),
          items: const []),
    ));
    await t.pumpAndSettle();
    expect(find.text('Lista zakupów jest pusta.'), findsOneWidget);
  });

  testWidgets('an error shows the message and a retry', (t) async {
    await t.pumpWidget(await _host(
      apiBaseUrl: 'http://host:8898/api/v1',
      repo: FakeShoppingRepository(
          error: ShoppingGeneralException('Brak sieci')),
    ));
    await t.pumpAndSettle();
    expect(find.textContaining('Brak sieci'), findsOneWidget);
    expect(find.text('Spróbuj ponownie'), findsOneWidget);
  });
}
