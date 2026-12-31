import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pa_core/core/models/nature.dart';
import 'package:pa_core/core/models/today.dart';
import 'package:pa_core/features/today/domain/today_repository.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:desk_agent/features/common/signals.dart';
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
  List<Override> more = const [],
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
      ...more,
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

  // Z13: the look with signals.
  testWidgets('current rows by the hour with "teraz" between them, the late '
      'ones under them; food first on the right', (t) async {
    t.view.physicalSize = const Size(1300, 900);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    Map<String, dynamic> task(String key, String time, {bool late = false}) => {
      'kind': 'task',
      'key': key,
      'title': key,
      if (time.isNotEmpty) 'time': time,
      if (late) 'overdue': true,
      if (late) 'note': 'od 20.12',
    };
    final view = TodayView.fromMap({
      'day': '2026-12-21',
      'title': 'Poniedziałek, 21 grudnia',
      'agenda': {
        'items': [
          {'kind': 'meeting', 'title': 'Spotkanie', 'time': '15:00'},
          task('Spóźnione', '', late: true),
          task('Kiedyś dziś', ''),
          task('Rano', '09:00'),
        ],
      },
      'matters': {
        'items': [
          {'id': '1', 'title': 'Remont', 'status': 'waiting', 'line': 'czeka na wycenę'},
          {'id': '2', 'title': 'Auto', 'status': 'active', 'line': 'umówić'},
        ],
      },
      'shopping': {'to_buy': 3, 'line': '3 rzeczy do kupienia'},
      'food': {
        'has_target': true,
        'left_kcal': 640,
        'kcal_max': 2000,
        'line': 'Zostało 640 kcal',
      },
    });
    final host = await _host(
      apiBaseUrl: 'http://host:8898/api/v1',
      repo: FakeTodayRepository(view: view),
      more: [
        todayClockProvider.overrideWithValue(
          () => DateTime(2026, 12, 21, 10, 40),
        ),
      ],
    );
    await t.pumpWidget(host);
    await t.pumpAndSettle();
    double top(String text) => t.getTopLeft(find.text(text)).dy;
    final order = [
      'Rano', 'teraz 10:40', 'Spotkanie', 'Kiedyś dziś', 'Zaległe', 'Spóźnione',
    ].map(top).toList();
    expect(order, [...order]..sort());
    expect(find.text('od 20.12'), findsOneWidget);
    expect(find.textContaining('640', findRichText: true), findsOneWidget);
    final right = t.getTopLeft(find.byKey(const Key('today-food')));
    expect(right.dx, greaterThan(700));
    final waiting = find.byKey(const Key('today-waiting'));
    expect(right.dy, lessThan(t.getTopLeft(waiting).dy));
    expect(
      find.descendant(of: waiting, matching: find.text('Remont')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: waiting, matching: find.text('Auto')),
      findsNothing,
    );
  });

  testWidgets('the panel of "Nie dziś" stays open as the hour passes its row',
      (t) async {
    t.view.physicalSize = const Size(1300, 900);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    var now = DateTime(2026, 12, 21, 10, 29);
    Map<String, dynamic> task(String id, String time) => {
      'kind': 'task', 'key': id, 'title': id, 'time': time,
      'routine_id': id, 'routine_kind': 'one_off',
      'scheduled_for': '2026-12-21',
      'actions': {
        'skip': {'method': 'POST', 'path': '/routines/$id/resolve',
          'body': {'status': 'skipped'}},
      },
    };
    await t.pumpWidget(await _host(
      apiBaseUrl: 'http://host:8898/api/v1',
      repo: FakeTodayRepository(view: TodayView.fromMap({
        'day': '2026-12-21', 'title': 'x',
        'agenda': {'items': [task('a', '10:30'), task('b', '12:00')]},
      })),
      more: [todayClockProvider.overrideWithValue(() => now)],
    ));
    await t.pumpAndSettle();
    final before = t.state(find.byType(SignalRow).first);
    now = DateTime(2026, 12, 21, 10, 31);
    await t.pump(const Duration(minutes: 1));
    await t.pumpAndSettle();
    expect(find.text('teraz 10:31'), findsOneWidget);
    expect(
      t.getTopLeft(find.text('a')).dy,
      lessThan(t.getTopLeft(find.text('teraz 10:31')).dy),
    );
    expect(t.state(find.byType(SignalRow).first), same(before));
  });

  testWidgets('a narrow row keeps its name; nothing overflows with large text',
      (t) async {
    Future<double> nameWidth(double width, double scale) async {
      await t.pumpWidget(MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(textScaler: TextScaler.linear(scale)),
          child: Scaffold(
            body: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: width,
                child: SignalRow(
                  title: 'Umówić przegląd pieca',
                  when: 'cyklicznie · niedz 20.12',
                  late: Lateness.orange,
                  steps: (done: 1, total: 4),
                  actions: [
                    for (var i = 0; i < 5; i++)
                      IconButton(onPressed: () {}, icon: const Icon(Icons.check)),
                  ],
                ),
              ),
            ),
          ),
        ),
      ));
      expect(t.takeException(), isNull);
      return t.getSize(find.text('Umówić przegląd pieca')).width;
    }

    // A half of the default window, and of a window just wide enough.
    expect(await nameWidth(480, 1), greaterThan(200));
    expect(await nameWidth(400, 1), greaterThan(160));
    expect(await nameWidth(400, 2), greaterThan(160));
  });
}
