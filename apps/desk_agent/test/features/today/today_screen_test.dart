import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pa_core/core/models/today.dart';
import 'package:pa_core/features/today/domain/today_repository.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:desk_agent/config/desk_config_provider.dart';
import 'package:desk_agent/config/desk_config_service.dart';
import 'package:desk_agent/config/token_store.dart';
import 'package:desk_agent/features/today/today_providers.dart';
import 'package:desk_agent/features/today/today_screen.dart';

class InMemoryTokenStore implements TokenStore {
  String? value;
  @override
  Future<String?> read() async => value;
  @override
  Future<void> write(String v) async => value = v;
  @override
  Future<void> delete() async => value = null;
}

class FakeTodayRepository implements TodayRepository {
  FakeTodayRepository({this.view, this.error});
  final TodayView? view;
  final Object? error;
  @override
  Future<TodayView> fetchToday() async {
    if (error != null) throw error!;
    return view!;
  }

  @override
  Future<void> run(TodayAction action) async {}
}

final _sampleView = TodayView.fromMap({
  'day': '2026-12-21',
  'title': 'Spokojny dzień',
  'agenda': {
    'items': [
      {'kind': 'event', 'title': 'Spotkanie zespołu', 'time': '10:00'},
    ],
    'line': '',
  },
  'matters': {
    'items': [
      {'id': '1', 'title': 'Projekt X', 'line': 'czeka na Ciebie'},
    ],
  },
  'shopping': {'to_buy': 3, 'line': '3 rzeczy do kupienia'},
  'food': {'line': 'Zostało 540 kcal'},
});

Future<Widget> _host({
  required String? apiBaseUrl,
  required TodayRepository repo,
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
      todayRepositoryProvider.overrideWithValue(repo),
    ],
    child: const MaterialApp(home: Scaffold(body: TodayScreen())),
  );
}

void main() {
  testWidgets('unconfigured shows the connect prompt, not the day', (t) async {
    await t.pumpWidget(await _host(
      apiBaseUrl: null,
      repo: FakeTodayRepository(view: _sampleView),
    ));
    await t.pumpAndSettle();
    expect(find.text('Najpierw połącz z personal-agent'), findsOneWidget);
    expect(find.text('Spokojny dzień'), findsNothing);
  });

  testWidgets('configured renders the day from the repository', (t) async {
    await t.pumpWidget(await _host(
      apiBaseUrl: 'http://host:8898/api/v1',
      repo: FakeTodayRepository(view: _sampleView),
    ));
    await t.pumpAndSettle();
    expect(find.text('Spokojny dzień'), findsOneWidget);
    expect(find.text('Spotkanie zespołu'), findsOneWidget);
    expect(find.text('Projekt X'), findsOneWidget);
    expect(find.text('3 rzeczy do kupienia'), findsOneWidget);
    expect(find.text('Zostało 540 kcal'), findsOneWidget);
  });

  // ADR-CORE-158 of personal-agent: the pinned matters come first, each
  // with its line of state, apart from the other matters.
  testWidgets('pinned matters come first, with their line', (t) async {
    final view = TodayView.fromMap({
      'day': '2026-12-21',
      'title': 'Spokojny dzień',
      'agenda': {
        'items': [
          {'kind': 'event', 'title': 'Spotkanie zespołu', 'time': '10:00'},
        ],
      },
      'matters': {
        'items': [
          {'id': '1', 'title': 'Projekt X', 'line': 'czeka na Ciebie'},
        ],
        'pinned': [
          {'id': 't', 'title': 'Trening', 'line': 'następny: dzień B'},
        ],
      },
    });
    await t.pumpWidget(await _host(
      apiBaseUrl: 'http://host:8898/api/v1',
      repo: FakeTodayRepository(view: view),
    ));
    await t.pumpAndSettle();
    expect(find.text('Przypięte'), findsOneWidget);
    expect(find.text('następny: dzień B'), findsOneWidget);
    expect(t.getTopLeft(find.text('Trening')).dy,
        lessThan(t.getTopLeft(find.text('Spotkanie zespołu')).dy));
    expect(find.text('Projekt X'), findsOneWidget);
    expect(
      t.widget<ListTile>(find.ancestor(of: find.text('Trening'), matching: find.byType(ListTile))).onTap,
      isNotNull,
      reason: 'a click opens the pinned matter',
    );
    expect(
      t.widget<ListTile>(find.ancestor(of: find.text('Projekt X'), matching: find.byType(ListTile))).onTap,
      isNotNull,
      reason: 'a click opens any matter of Dziś (owner, 2026-12-26)',
    );
  });

  testWidgets('no pinned matter, no Przypięte', (t) async {
    await t.pumpWidget(await _host(
      apiBaseUrl: 'http://host:8898/api/v1',
      repo: FakeTodayRepository(view: _sampleView),
    ));
    await t.pumpAndSettle();
    expect(find.text('Przypięte'), findsNothing);
  });

  testWidgets('an error shows the message and a retry', (t) async {
    await t.pumpWidget(await _host(
      apiBaseUrl: 'http://host:8898/api/v1',
      repo: FakeTodayRepository(error: TodayException('Brak połączenia')),
    ));
    await t.pumpAndSettle();
    expect(find.textContaining('Brak połączenia'), findsOneWidget);
    expect(find.text('Spróbuj ponownie'), findsOneWidget);
  });
}
