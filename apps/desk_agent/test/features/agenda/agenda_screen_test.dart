import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pa_core/core/models/agenda.dart';
import 'package:pa_core/core/models/routine.dart';
import 'package:pa_core/features/agenda/domain/agenda_repository.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:desk_agent/config/desk_config_provider.dart';
import 'package:desk_agent/config/desk_config_service.dart';
import 'package:desk_agent/config/token_store.dart';
import 'package:desk_agent/core/matter_paths.dart';
import 'package:desk_agent/core/page_request.dart';
import 'package:desk_agent/features/agenda/agenda_providers.dart';
import 'package:desk_agent/features/agenda/agenda_screen.dart';

class InMemoryTokenStore implements TokenStore {
  String? value;
  @override
  Future<String?> read() async => value;
  @override
  Future<void> write(String v) async => value = v;
  @override
  Future<void> delete() async => value = null;
}

class FakeAgendaRepository implements AgendaRepository {
  FakeAgendaRepository({this.response, this.error});
  final AgendaResponse? response;
  final Object? error;

  int fetches = 0;

  @override
  Future<AgendaResponse> fetchAgenda(String date) async {
    fetches++;
    if (error != null) throw error!;
    return response!;
  }

  @override
  Future<CachedAgenda?> getCachedAgenda(String date) async => null;
  @override
  Future<void> cacheAgenda(String date, AgendaResponse response) async {}
  @override
  Future<void> refreshCalendars() async {}
  @override
  Future<void> resolveOccurrence(String routineId, OccurrenceStatus status,
      {String? scheduledFor}) async {}
  @override
  Future<void> unresolveOccurrence(String routineId,
      {String? scheduledFor}) async {}
}

final _sample = AgendaResponse.fromMap({
  'date': '2026-12-22',
  'granularity': 'day',
  'from': '2026-12-22',
  'to': '2026-12-22',
  'routine_items': [
    {
      'routine_id': 'r1',
      'routine_name': 'Poranne leki',
      'kind': 'recurring',
      'scheduled_for': '2026-12-22',
      'start_time': '08:00',
      'overdue': false,
      'templates': [
        {'id': 's1', 'text': 'magnez', 'sort_order': 0, 'done': true},
        {'id': 's2', 'text': 'witamina D', 'sort_order': 1, 'done': false},
      ],
    },
    {
      'routine_id': 'r2',
      'routine_name': 'Zapłacić rachunek',
      'kind': 'one_off',
      'scheduled_for': '2026-12-20',
      'due_window': 'day',
      'overdue': true,
      'matter': {'id': 'm1', 'title': 'Rachunki domowe'},
    },
  ],
  'calendar_items': [
    {
      'calendar': 'PRIV',
      'uid': 'u1',
      'title': 'Dentysta',
      'start': '2026-12-22T09:30',
      'end': '2026-12-22T10:00',
      'all_day': false,
    },
  ],
  'ticked_items': [
    {
      'routine_id': 'r3',
      'routine_name': 'Śniadanie',
      'kind': 'recurring',
      'scheduled_for': '2026-12-22',
      'status': 'done',
      'ticked_at': '2026-12-22T07:15:00',
    },
  ],
});

Future<Widget> _host({
  required String? apiBaseUrl,
  required AgendaRepository repo,
  Map<String, List<String>> paths = const {},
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
      agendaRepositoryProvider.overrideWithValue(repo),
      matterPathsProvider.overrideWith((_) async => paths),
    ],
    child: const MaterialApp(home: Scaffold(body: AgendaScreen())),
  );
}

void main() {
  testWidgets('unconfigured shows the connect prompt, not the agenda',
      (t) async {
    await t.pumpWidget(await _host(
      apiBaseUrl: null,
      repo: FakeAgendaRepository(response: _sample),
    ));
    await t.pumpAndSettle();
    expect(find.text('Najpierw połącz z personal-agent'), findsOneWidget);
    expect(find.text('Dentysta'), findsNothing);
  });

  testWidgets('configured renders meetings, due routines and ticks',
      (t) async {
    await t.pumpWidget(await _host(
      apiBaseUrl: 'http://host:8898/api/v1',
      repo: FakeAgendaRepository(response: _sample),
    ));
    await t.pumpAndSettle();
    expect(find.text('Dentysta'), findsOneWidget);
    expect(find.text('09:30–10:00'), findsOneWidget);
    expect(find.text('PRIV'), findsOneWidget);
    expect(find.text('Poranne leki'), findsOneWidget);
    expect(find.text('Zapłacić rachunek'), findsOneWidget);
    expect(find.text('Zaległe'), findsOneWidget);
    expect(find.text('od 20.12'), findsOneWidget);
    expect(find.text('Śniadanie'), findsOneWidget);
    expect(find.text('1 z 2'), findsOneWidget); // Z5
  });

  testWidgets('opened again it reads the day again, also when the reminders '
      'kept the last one', (t) async {
    final repo = FakeAgendaRepository(response: _sample);
    final app = await _host(apiBaseUrl: 'http://host:8898/api/v1', repo: repo);
    await t.pumpWidget(app);
    await t.pumpAndSettle();
    final container =
        ProviderScope.containerOf(t.element(find.byType(AgendaScreen)));
    container.listen(agendaProvider, (_, _) {});
    final screen = t.element(find.byType(AgendaScreen));
    unawaited(Navigator.of(screen).pushReplacement(
        MaterialPageRoute<void>(builder: (_) => const SizedBox())));
    await t.pumpAndSettle();
    final before = repo.fetches;
    unawaited(Navigator.of(t.element(find.byType(SizedBox).first)).push(
        MaterialPageRoute<void>(
            builder: (_) => const Scaffold(body: AgendaScreen()))));
    await t.pumpAndSettle();
    expect(repo.fetches, before + 1);
    expect(find.text('Zapłacić rachunek'), findsOneWidget);
  });

  testWidgets('a row in a matter shows its title; a click asks for its page '
      '(A23)', (t) async {
    await t.pumpWidget(await _host(
      apiBaseUrl: 'http://host:8898/api/v1',
      repo: FakeAgendaRepository(response: _sample),
    ));
    await t.pumpAndSettle();

    // Beside the overdue row, after "zaległe"; the row with no matter has
    // no link.
    expect(find.byKey(const Key('agenda-matter-r2')), findsOneWidget);
    expect(find.text('Rachunki domowe'), findsOneWidget);
    expect(find.byKey(const Key('agenda-matter-r1')), findsNothing);
    expect(find.byTooltip('Otwórz sprawę'), findsOneWidget);

    await t.tap(find.text('Rachunki domowe'));
    await t.pump();
    final container =
        ProviderScope.containerOf(t.element(find.byType(AgendaScreen)));
    final request = container.read(pageRequestProvider);
    expect(request, isA<MatterPageRequest>());
    expect((request! as MatterPageRequest).matterId, 'm1');
    expect(request.onClosed, isNotNull);
  });

  testWidgets('a row in a mini matter shows its path (A27)', (t) async {
    await t.pumpWidget(await _host(
      apiBaseUrl: 'http://host:8898/api/v1',
      repo: FakeAgendaRepository(response: _sample),
      paths: {
        'm1': ['Dom', 'Rachunki domowe'],
      },
    ));
    await t.pumpAndSettle();
    expect(find.text('Dom › Rachunki domowe'), findsOneWidget);
    await t.tap(find.text('Dom › Rachunki domowe'));
    await t.pump();
    final container =
        ProviderScope.containerOf(t.element(find.byType(AgendaScreen)));
    expect(
      (container.read(pageRequestProvider)! as MatterPageRequest).matterId,
      'm1',
    );
  });

  testWidgets('Porozmawiaj asks for a talk in the row\'s matter, or a '
      'general one, with the row named in the field (A23)', (t) async {
    await t.pumpWidget(await _host(
      apiBaseUrl: 'http://host:8898/api/v1',
      repo: FakeAgendaRepository(response: _sample),
    ));
    await t.pumpAndSettle();
    final container =
        ProviderScope.containerOf(t.element(find.byType(AgendaScreen)));

    await t.tap(find.byKey(const Key('agenda-talk-r2')));
    await t.pump();
    var talk = container.read(pageRequestProvider)! as TalkPageRequest;
    expect(talk.text, 'O zadaniu „Zapłacić rachunek”: ');
    expect(talk.matterId, 'm1');
    expect(talk.matterTitle, 'Rachunki domowe');
    expect(talk.onClosed, isNotNull);

    await t.tap(find.byKey(const Key('agenda-talk-r1')));
    await t.pump();
    talk = container.read(pageRequestProvider)! as TalkPageRequest;
    expect(talk.text, 'O zadaniu „Poranne leki”: ');
    expect(talk.matterId, isNull);
  });

  testWidgets('empty agenda shows the nothing-today state', (t) async {
    final empty = AgendaResponse.fromMap({
      'date': '2026-12-22',
      'granularity': 'day',
      'from': '2026-12-22',
      'to': '2026-12-22',
      'routine_items': <dynamic>[],
    });
    await t.pumpWidget(await _host(
      apiBaseUrl: 'http://host:8898/api/v1',
      repo: FakeAgendaRepository(response: empty),
    ));
    await t.pumpAndSettle();
    expect(find.text('Nic na dziś.'), findsOneWidget);
  });

  testWidgets('an error shows the message and a retry', (t) async {
    await t.pumpWidget(await _host(
      apiBaseUrl: 'http://host:8898/api/v1',
      repo: FakeAgendaRepository(error: AgendaException('Brak połączenia')),
    ));
    await t.pumpAndSettle();
    expect(find.textContaining('Brak połączenia'), findsOneWidget);
    expect(find.text('Spróbuj ponownie'), findsOneWidget);
  });
}
