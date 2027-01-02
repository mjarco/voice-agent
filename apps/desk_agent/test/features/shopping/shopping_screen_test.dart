import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pa_core/core/subject/utterance_subject.dart';
import 'package:pa_core/core/models/home_thing.dart';
import 'package:pa_core/core/models/needs.dart';
import 'package:pa_core/core/network/needs_port.dart';
import 'package:pa_core/core/models/shopping_proposal.dart';
import 'package:pa_core/features/shopping/domain/shopping_models.dart';
import 'package:pa_core/features/shopping/domain/shopping_repository.dart';
import 'package:pa_core/features/shopping/domain/shopping_state.dart';
import 'package:pa_core/testing/fake_needs.dart';
import 'package:pa_core/testing/fake_shopping_proposals.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:desk_agent/config/desk_config_provider.dart';
import 'package:desk_agent/config/desk_config_service.dart';
import 'package:desk_agent/config/token_store.dart';
import 'package:desk_agent/core/changes/pa_changes_provider.dart';
import 'package:desk_agent/core/needs_provider.dart';
import 'package:desk_agent/core/page_request.dart';
import 'package:desk_agent/core/shopping_proposals_provider.dart';
import 'package:pa_core/core/changes/pa_changes.dart';
import 'package:desk_agent/features/shopping/shopping_providers.dart';
import 'package:desk_agent/features/shopping/shopping_screen.dart';
import 'package:flutter/services.dart';
import 'package:desk_agent/app/desk_keys.dart';
import 'package:desk_agent/core/chat_panel.dart';
import '../../app/keys.dart';

class InMemoryTokenStore implements TokenStore {
  String? value;
  @override
  Future<String?> read() async => value;
  @override
  Future<void> write(String v) async => value = v;
  @override
  Future<void> delete() async => value = null;
}

/// A list in memory that records every write.
class FakeShoppingRepository implements ShoppingRepository {
  FakeShoppingRepository({
    ShoppingCatalogue? catalogue,
    List<ShoppingItem>? items,
    this.error,
  }) : catalogue = catalogue ?? _catalogue,
       items = [...?items];

  ShoppingCatalogue catalogue;
  List<ShoppingItem> items;
  Object? error;

  /// Thrown by the next write, once.
  ShoppingException? failNext;
  bool addReturnsExisting = false;

  final calls = <String>[];
  final reads = <String>[];

  @override
  Future<ShoppingCatalogue> fetchCatalogue() async {
    if (error != null) throw error!;
    return catalogue;
  }

  @override
  Future<List<ShoppingItem>> fetchItems(
    ShoppingView view, {
    String? storeType,
  }) async {
    if (error != null) throw error!;
    reads.add('${view.name}:${storeType ?? '-'}');
    final state = view == ShoppingView.bought ? 'bought' : 'to_buy';
    return [
      for (final i in items)
        if (i.state == state &&
            (storeType == null || i.storeTypes.contains(storeType)))
          i,
    ];
  }

  void _maybeFail() {
    final f = failNext;
    failNext = null;
    if (f != null) throw f;
  }

  @override
  Future<ShoppingAddResult> addItem(
    String text, {
    List<String> storeTypes = const [],
  }) async {
    calls.add('add:$text:${storeTypes.join(',')}');
    _maybeFail();
    final item = _item('n${items.length + 1}', text, 'to_buy', storeTypes);
    if (addReturnsExisting) {
      return ShoppingAddResult(item: item, created: false);
    }
    items.add(item);
    return ShoppingAddResult(item: item, created: true);
  }

  @override
  Future<void> edit(String id, {String? text, List<String>? storeTypes}) async {
    calls.add('edit:$id:${text ?? '-'}:${storeTypes?.join(',') ?? '-'}');
    _maybeFail();
    items = [
      for (final i in items)
        i.id == id
            ? _item(id, text ?? i.text, i.state, storeTypes ?? i.storeTypes)
            : i,
    ];
  }

  @override
  Future<void> markBought(String id, {String? storeType}) async {
    calls.add('bought:$id:${storeType ?? '-'}');
    _maybeFail();
    items = [
      for (final i in items)
        i.id == id ? _item(id, i.text, 'bought', i.storeTypes) : i,
    ];
  }

  @override
  Future<ShoppingItem> restore(String id) async {
    calls.add('restore:$id');
    _maybeFail();
    items = [
      for (final i in items)
        i.id == id ? _item(id, i.text, 'to_buy', i.storeTypes) : i,
    ];
    return items.firstWhere((i) => i.id == id);
  }

  @override
  Future<void> remove(String id) async {
    calls.add('remove:$id');
    _maybeFail();
    items.removeWhere((i) => i.id == id);
  }
}

ShoppingItem _item(String id, String text, String state, List<String> types) =>
    ShoppingItem.fromMap({
      'id': id,
      'text': text,
      'state': state,
      'store_types': types,
      'types_source': 'owner',
      if (state == 'bought') 'bought_at': '2026-12-20T10:00:00Z',
    });

final _catalogue = ShoppingCatalogue.fromMap({
  'store_types': [
    {'id': 'drogeria', 'label': 'Drogeria', 'count': 2},
    {'id': 'spozywczy', 'label': 'Spożywczy', 'count': 1},
  ],
  'total': 3,
});

List<ShoppingItem> _items() => [
  _item('1', 'Pasta do zębów', 'to_buy', ['drogeria']),
  _item('2', 'Mleko', 'to_buy', ['spozywczy']),
  _item('3', 'Mydło', 'to_buy', ['drogeria']),
];

Future<Widget> _host({
  required String? apiBaseUrl,
  required ShoppingRepository repo,
  FakeShoppingProposals? proposals,
  FakeNeeds? needs,
  Widget body = const ShoppingScreen(),
}) async {
  SharedPreferences.setMockInitialValues(
    apiBaseUrl == null ? {} : {'pa_api_base_url': apiBaseUrl},
  );
  final service = DeskConfigService(
    prefs: await SharedPreferences.getInstance(),
    tokenStore: InMemoryTokenStore(),
  );
  return ProviderScope(
    overrides: [
      deskConfigServiceProvider.overrideWithValue(service),
      shoppingRepositoryProvider.overrideWithValue(repo),
      deskNeedsPortProvider.overrideWithValue(needs ?? FakeNeeds()),
      deskShoppingProposalsProvider.overrideWithValue(
        proposals ?? FakeShoppingProposals(),
      ),
    ],
    child: MaterialApp(
      home: DeskKeys(child: Scaffold(body: body)),
    ),
  );
}

const _url = 'http://host:8898/api/v1';

void main() {
  List<HomeThing> home() => HomeThing.listFrom([
    {
      'thing': 'mleko 2%',
      'answer': 'maybe',
      'how': 'bought',
      'since': '2026-12-28T12:00:00Z',
      'lasting': false,
      'days': 8,
      'names': [
        {'name': 'mleko'},
      ],
    },
    {
      'thing': 'wiertarka',
      'answer': 'have',
      'how': 'said',
      'since': '2026-12-28T12:00:00Z',
      'lasting': true,
      'by_hand': true,
    },
    {
      'thing': 'chleb',
      'answer': 'gone',
      'how': 'bought',
      'since': '2026-12-20T12:00:00Z',
      'lasting': false,
      'days': 3,
    },
  ]);

  Future<void> open(
    WidgetTester t,
    FakeNeeds needs, {
    double width = 1200,
  }) async {
    t.view.physicalSize = Size(width, 1000);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      await _host(
        apiBaseUrl: _url,
        repo: FakeShoppingRepository(),
        needs: needs,
      ),
    );
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('shopping-view-home')));
    await t.pumpAndSettle();
  }


  testWidgets('W domu: what is believed, and why', (t) async {
    final needs = FakeNeeds()..things = home();
    await open(t, needs);
    expect(find.text('mleko 2%'), findsOneWidget);
    expect(
      find.text('kupione 28 grudnia · starcza na 8 dni, do 5 stycznia'),
      findsOneWidget,
    );
    expect(find.text('to samo co: mleko'), findsOneWidget);
    // What is gone is folded.
    expect(find.text('chleb'), findsNothing);
    final toggle = find.byKey(const Key('home-gone-toggle'));
    await t.ensureVisible(toggle);
    await t.tap(toggle);
    await t.pumpAndSettle();
    expect(find.text('chleb'), findsOneWidget);
  });

  testWidgets('W domu: the owner answers', (t) async {
    final needs = FakeNeeds()..things = home();
    await open(t, needs);
    await t.tap(find.byKey(const Key('home-have-mleko 2%')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('home-out-mleko 2%')));
    await t.pumpAndSettle();
    await t.tap(find.text('Cofnij'));
    await t.pumpAndSettle();
    expect(needs.calls, ['have:mleko 2%', 'ranOut:mleko 2%', 'undo:mleko 2%']);
    needs.calls.clear();
    Future<void> choose(String thing, String label) async {
      final menu = find.byKey(Key('home-menu-$thing'));
      await t.ensureVisible(menu);
      await t.tap(menu);
      await t.pumpAndSettle();
      await t.tap(find.text(label).last);
      await t.pumpAndSettle();
    }

    await choose('mleko 2%', '„mleko” to co innego');
    await choose('wiertarka', 'Usuń z listy');
    await choose('mleko 2%', 'Na ile starcza…');
    await t.enterText(find.byKey(const Key('life-days')), '12');
    await t.tap(find.byKey(const Key('life-save')));
    await t.pumpAndSettle();
    expect(needs.calls, [
      'settle:mleko:mleko 2%:false',
      'forget:wiertarka',
      'life:mleko 2%:12',
    ]);
  });

  testWidgets('W domu: one field finds and adds', (t) async {
    final needs = FakeNeeds()..things = home();
    await open(t, needs);
    final field = find.byKey(const Key('home-text'));
    FilledButton add() =>
        t.widget<FilledButton>(find.byKey(const Key('home-add')));
    await t.enterText(field, 'Chleb');
    await t.pumpAndSettle();
    expect(find.text('chleb'), findsOneWidget);
    expect(find.text('wiertarka'), findsNothing);
    expect(add().onPressed, isNull, reason: 'it is there already');
    await t.enterText(field, 'rower');
    await t.pumpAndSettle();
    needs.failNext = NeedsException('nie teraz');
    await t.tap(find.byKey(const Key('home-add')));
    await t.pumpAndSettle();
    expect(find.text('Nie zapisano: nie teraz'), findsOneWidget);
    expect(t.widget<TextField>(field).controller!.text, 'rower');
    await t.tap(find.byKey(const Key('home-add')));
    await t.pumpAndSettle();
    expect(needs.calls, ['have:rower', 'have:rower']);
    expect(t.widget<TextField>(field).controller!.text, isEmpty);
  });

  testWidgets('W domu: left and back', (t) async {
    final needs = FakeNeeds()..things = home();
    await open(t, needs);
    await t.enterText(find.byKey(const Key('home-text')), 'mleko');
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('home-out-mleko 2%')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('shopping-view-to-buy')));
    await t.pumpAndSettle();
    // Cofnij works on the other list too.
    await t.tap(find.text('Cofnij'));
    await t.pumpAndSettle();
    expect(needs.calls, ['ranOut:mleko 2%', 'undo:mleko 2%']);
    await t.tap(find.byKey(const Key('shopping-view-home')));
    await t.pumpAndSettle();
    expect(
      t.widget<TextField>(find.byKey(const Key('home-text'))).controller!.text,
      'mleko',
    );
  });

  testWidgets('W domu: a failed read again keeps the list and says so',
      (t) async {
    final needs = FakeNeeds()..things = home();
    await open(t, needs);
    needs.error = NeedsException('brak sieci');
    ProviderScope.containerOf(
      t.element(find.byType(ShoppingScreen)),
    ).invalidate(homeThingsProvider);
    await t.pumpAndSettle();
    expect(find.textContaining('poprzednia lista'), findsOneWidget);
    expect(find.text('mleko 2%'), findsOneWidget);
  });

  testWidgets('W domu: fits with large text', (t) async {
    t.platformDispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    await open(t, FakeNeeds()..things = home(), width: 420);
    expect(find.text('mleko 2%'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('W domu: an older personal-agent has no such list', (t) async {
    await open(t, FakeNeeds()..error = NeedsException('404', unsupported: true));
    expect(find.textContaining('jest starszy'), findsOneWidget);
  });

  group('what things are for (N2)', () {
    testWidgets('an item says what it is for, and a click opens it', (t) async {
      final repo = FakeShoppingRepository(items: [
        ShoppingItem.fromMap(const {
          'id': '1',
          'text': 'kran',
          'state': 'to_buy',
          'store_types': ['drogeria'],
          'for': [
            {'kind': 'commitment', 'id': 't1', 'name': 'Wymiana kranu'},
            {'kind': 'meal', 'id': 'e1', 'name': 'Pierogi', 'day': '2027-01-03'},
            {'kind': 'later', 'id': 'x', 'name': 'nieznane'},
          ],
        }),
      ]);
      await t.pumpWidget(await _host(apiBaseUrl: _url, repo: repo));
      await t.pumpAndSettle();
      expect(find.text('do: Pierogi (03.01)'), findsOneWidget);
      expect(find.textContaining('nieznane'), findsNothing);
      await t.tap(find.text('do: Wymiana kranu'));
      await t.pumpAndSettle();
      final container = ProviderScope.containerOf(
        t.element(find.byType(ShoppingScreen)),
      );
      final page = container.read(pageRequestProvider);
      expect((page! as RoutinePageRequest).routineId, 't1');
      // The link opens its page, not the item's dialog.
      expect(find.byType(AlertDialog), findsNothing);
    });

    testWidgets('the background is folded; the switch reads the list again',
        (t) async {
      final needs = FakeNeeds([
        const NeedBoard(
          subject: NeedSubject(
            kind: NeedSubjectKind.commitment,
            id: 't1',
            name: 'Wymiana kranu',
          ),
          needs: [
            Need(id: 'a', text: 'kran', state: NeedState.proposed),
            Need(
              id: 'b',
              text: 'taśma',
              state: NeedState.approved,
              place: NeedPlace.background,
            ),
          ],
        ),
      ]);
      final repo = FakeShoppingRepository();
      await t.pumpWidget(
        await _host(apiBaseUrl: _url, repo: repo, needs: needs),
      );
      await t.pumpAndSettle();
      expect(find.text('Lista zakupów jest pusta.'), findsOneWidget);
      expect(find.text('kran'), findsNothing);
      await t.tap(find.text('W tle (2)'));
      await t.pumpAndSettle();
      expect(find.text('kran'), findsOneWidget);
      final before = repo.reads.length;
      await t.tap(find.byKey(const Key('needs-buying-t1')));
      await t.pumpAndSettle();
      expect(needs.calls, ['buying:t1:true']);
      expect(repo.reads.length, greaterThan(before));
      expect(find.text('W tle (1)'), findsOneWidget);
    });

    testWidgets('a change of the list elsewhere is read in place, the filter '
        'stays', (t) async {
      final repo = FakeShoppingRepository(items: _items());
      await t.pumpWidget(await _host(apiBaseUrl: _url, repo: repo));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('shopping-filter-drogeria')));
      await t.pumpAndSettle();
      repo.items.add(_item('8', 'Szampon', 'to_buy', ['drogeria']));
      ProviderScope.containerOf(t.element(find.byType(ShoppingScreen)))
          .read(areaTicksProvider.notifier)
          .take(const PaChange(seq: 1, areas: {'shopping'}));
      await t.pumpAndSettle();
      expect(find.text('Szampon'), findsOneWidget);
      expect(find.text('Mleko'), findsNothing);
    });
  });

  testWidgets('a chat box stands beside the list: a general talk, ⌘L stays '
      'the add field\'s, the list is read again after an answer (A28 D8)', (
    t,
  ) async {
    t.view.physicalSize = const Size(1200, 800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final repo = FakeShoppingRepository(items: _items());
    ChatPanelSpec? spec;
    await t.pumpWidget(await _host(
      apiBaseUrl: _url,
      repo: repo,
      body: ChatPanelHost(
        build: (s, {key}) {
          spec = s;
          return Text('box: ${s.title}', key: key);
        },
        child: const ShoppingScreen(),
      ),
    ));
    await t.pumpAndSettle();
    expect(find.text('box: Pomoc w zakupach'), findsOneWidget);
    expect(spec!.subject, UtteranceSubject.day);
    expect(spec!.takesFocusKey, isFalse);
    // Beside the list, on the right, at this width.
    expect(
      t.getTopLeft(find.text('box: Pomoc w zakupach')).dx,
      greaterThan(t.getTopLeft(find.byKey(const Key('shopping-text'))).dx),
    );
    // The list itself; what was bought last is read beside it.
    int reads() => repo.reads.where((r) => r.startsWith('toBuy')).length;
    final before = reads();
    spec!.onAnswered!();
    await t.pumpAndSettle();
    expect(reads(), before + 1);
    await press(t, LogicalKeyboardKey.keyL, meta: true);
    final field = t.widget<TextField>(find.byKey(const Key('shopping-text')));
    expect(field.focusNode!.hasFocus, isTrue);
  });

  group('the list keys (A24 D4)', () {
    testWidgets('↓ Space marks bought, Cofnij puts it back', (t) async {
      final repo = FakeShoppingRepository(items: _items());
      await t.pumpWidget(await _host(apiBaseUrl: _url, repo: repo));
      await t.pumpAndSettle();
      await press(t, LogicalKeyboardKey.arrowDown);
      await press(t, LogicalKeyboardKey.arrowDown);
      await press(t, LogicalKeyboardKey.space);
      // By shop: Pasta, Mydło (Drogeria), then Mleko (Spożywczy).
      expect(repo.calls, ['bought:3:-']);
      expect(find.text('Kupione: Mydło'), findsOneWidget);
      await t.tap(find.text('Cofnij'));
      await t.pumpAndSettle();
      expect(repo.calls, ['bought:3:-', 'restore:3']);
    });

    testWidgets('⌘⌫ removes at once, Cofnij adds it again', (t) async {
      final repo = FakeShoppingRepository(items: _items());
      await t.pumpWidget(await _host(apiBaseUrl: _url, repo: repo));
      await t.pumpAndSettle();
      await press(t, LogicalKeyboardKey.arrowDown);
      await press(t, LogicalKeyboardKey.backspace, meta: true);
      expect(repo.calls, ['remove:1']);
      expect(find.text('Usuń z listy?'), findsNothing);
      await t.tap(find.text('Cofnij'));
      await t.pumpAndSettle();
      expect(repo.calls, ['remove:1', 'add:Pasta do zębów:drogeria']);
    });

    testWidgets('a held Space or ⌘⌫ acts once, and the next press does not '
        'reach the row that moved up (D6)', (t) async {
      final repo = FakeShoppingRepository(items: _items());
      await t.pumpWidget(await _host(apiBaseUrl: _url, repo: repo));
      await t.pumpAndSettle();
      await press(t, LogicalKeyboardKey.arrowDown);
      await hold(t, LogicalKeyboardKey.space);
      expect(repo.calls, ['bought:1:-']);
      // The row left the list; the cursor points at nothing now.
      await press(t, LogicalKeyboardKey.space);
      await hold(t, LogicalKeyboardKey.backspace, meta: true);
      expect(repo.calls, ['bought:1:-']);
      // ↓ goes on to the row now in its place.
      await press(t, LogicalKeyboardKey.arrowDown);
      await hold(t, LogicalKeyboardKey.backspace, meta: true);
      expect(repo.calls, ['bought:1:-', 'remove:3']);
    });

    testWidgets('Cofnij of a removal lets PA tag a model-tagged item again '
        '(D8)', (t) async {
      final repo = FakeShoppingRepository(items: [
        ShoppingItem.fromMap(const {
          'id': '7',
          'text': 'Chleb',
          'state': 'to_buy',
          'store_types': ['spozywczy'],
          'types_source': 'model',
        }),
      ]);
      await t.pumpWidget(await _host(apiBaseUrl: _url, repo: repo));
      await t.pumpAndSettle();
      await press(t, LogicalKeyboardKey.arrowDown);
      await press(t, LogicalKeyboardKey.backspace, meta: true);
      await t.tap(find.text('Cofnij'));
      await t.pumpAndSettle();
      expect(repo.calls, ['remove:7', 'add:Chleb:']);
    });

    testWidgets('in Kupione ⌘⌫ asks first and offers no Cofnij (D8)',
        (t) async {
      final repo = FakeShoppingRepository(items: [
        ..._items(),
        _item('9', 'Kawa', 'bought', ['spozywczy']),
      ]);
      await t.pumpWidget(await _host(apiBaseUrl: _url, repo: repo));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('shopping-view-bought')));
      await t.pumpAndSettle();
      await press(t, LogicalKeyboardKey.arrowDown);
      await press(t, LogicalKeyboardKey.backspace, meta: true);
      expect(find.text('Usunąć z listy?'), findsOneWidget);
      expect(repo.calls, isEmpty);
      await t.tap(find.widgetWithText(FilledButton, 'Usuń'));
      await t.pumpAndSettle();
      expect(repo.calls, ['remove:9']);
      expect(find.text('Usunięte: Kawa'), findsOneWidget);
      expect(find.text('Cofnij'), findsNothing);
    });

    testWidgets('Cofnij still works after the owner left Zakupy (D7)',
        (t) async {
      final repo = FakeShoppingRepository(items: _items());
      final shown = ValueNotifier(true);
      await t.pumpWidget(await _host(
        apiBaseUrl: _url,
        repo: repo,
        body: ValueListenableBuilder<bool>(
          valueListenable: shown,
          builder: (_, on, _) =>
              on ? const ShoppingScreen() : const Text('inna sekcja'),
        ),
      ));
      await t.pumpAndSettle();
      await press(t, LogicalKeyboardKey.arrowDown);
      await press(t, LogicalKeyboardKey.space);
      expect(repo.calls, ['bought:1:-']);
      shown.value = false;
      await t.pump();
      expect(find.text('inna sekcja'), findsOneWidget);
      await t.tap(find.text('Cofnij'));
      await t.pumpAndSettle();
      expect(repo.calls, ['bought:1:-', 'restore:1']);
      expect(t.takeException(), isNull);
    });

    testWidgets('Enter opens the row; ↑ first goes to the last row',
        (t) async {
      final repo = FakeShoppingRepository(items: _items());
      await t.pumpWidget(await _host(apiBaseUrl: _url, repo: repo));
      await t.pumpAndSettle();
      await press(t, LogicalKeyboardKey.arrowUp);
      await press(t, LogicalKeyboardKey.enter);
      expect(find.text('Popraw'), findsOneWidget);
      expect(find.widgetWithText(TextField, 'Mleko'), findsOneWidget);
    });

    testWidgets('in the add field Space and ↓ are the field\'s', (t) async {
      final repo = FakeShoppingRepository(items: _items());
      await t.pumpWidget(await _host(apiBaseUrl: _url, repo: repo));
      await t.pumpAndSettle();
      await press(t, LogicalKeyboardKey.arrowDown);
      await t.tap(find.byKey(const Key('shopping-text')));
      await t.pumpAndSettle();
      await press(t, LogicalKeyboardKey.space);
      await press(t, LogicalKeyboardKey.arrowDown);
      expect(repo.calls, isEmpty);
    });
  });

  testWidgets('⌘L and ⌘N put the cursor in the add field, ⌘R reads again '
      '(A24 D3)', (t) async {
    final repo = FakeShoppingRepository(items: _items());
    await t.pumpWidget(await _host(apiBaseUrl: _url, repo: repo));
    await t.pumpAndSettle();
    TextField field() =>
        t.widget<TextField>(find.byKey(const Key('shopping-text')));
    expect(field().focusNode!.hasFocus, isFalse);
    await press(t, LogicalKeyboardKey.keyL, meta: true);
    expect(field().focusNode!.hasFocus, isTrue);
    await press(t, LogicalKeyboardKey.escape);
    expect(field().focusNode!.hasFocus, isFalse);
    await press(t, LogicalKeyboardKey.keyN, meta: true);
    expect(field().focusNode!.hasFocus, isTrue);
    final before = repo.reads.length;
    await press(t, LogicalKeyboardKey.keyR, meta: true);
    expect(repo.reads.length, greaterThan(before));
  });

  testWidgets('unconfigured shows the connect prompt, not the list', (t) async {
    await t.pumpWidget(
      await _host(
        apiBaseUrl: null,
        repo: FakeShoppingRepository(items: _items()),
      ),
    );
    await t.pumpAndSettle();
    expect(find.text('Najpierw połącz z personal-agent'), findsOneWidget);
    expect(find.text('Pasta do zębów'), findsNothing);
  });

  testWidgets('configured renders a card per kind of shop', (t) async {
    await t.pumpWidget(
      await _host(
        apiBaseUrl: _url,
        repo: FakeShoppingRepository(items: _items()),
      ),
    );
    await t.pumpAndSettle();
    expect(find.text('Pasta do zębów'), findsOneWidget);
    expect(find.text('Mleko'), findsOneWidget);
    // The counts of the two cards; the whole count is on "Wszystko".
    Finder inShop(String id, String text) => find.descendant(
      of: find.byKey(Key('shopping-shop-$id')),
      matching: find.text(text),
    );
    expect(inShop('drogeria', '2'), findsOneWidget);
    expect(inShop('drogeria', 'Mydło'), findsOneWidget);
    expect(inShop('spozywczy', '1'), findsOneWidget);
    expect(inShop('spozywczy', 'Mleko'), findsOneWidget);
    expect(find.text('Wszystko (3)'), findsOneWidget);
    expect(find.text('Drogeria (2)'), findsOneWidget);
  });

  testWidgets('empty shows the empty-list state', (t) async {
    await t.pumpWidget(
      await _host(
        apiBaseUrl: _url,
        repo: FakeShoppingRepository(
          catalogue: ShoppingCatalogue.fromMap(const {'total': 0}),
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(find.text('Lista zakupów jest pusta.'), findsOneWidget);
  });

  testWidgets('an error shows the message and a retry', (t) async {
    await t.pumpWidget(
      await _host(
        apiBaseUrl: _url,
        repo: FakeShoppingRepository(
          error: ShoppingGeneralException('Brak sieci'),
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(find.textContaining('Brak sieci'), findsOneWidget);
    expect(find.text('Spróbuj ponownie'), findsOneWidget);
  });

  testWidgets('adds an item with the store types picked', (t) async {
    final repo = FakeShoppingRepository(items: _items());
    await t.pumpWidget(await _host(apiBaseUrl: _url, repo: repo));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const Key('shopping-text')), 'Szampon');
    await t.pump();
    await t.tap(find.byKey(const Key('shopping-new-type-drogeria')));
    await t.pump();
    await t.tap(find.byKey(const Key('shopping-save')));
    await t.pumpAndSettle();
    expect(repo.calls, ['add:Szampon:drogeria']);
    expect(find.text('Szampon'), findsOneWidget);
    // The field is empty again and the type chips are gone.
    expect(find.byKey(const Key('shopping-new-type-drogeria')), findsNothing);
  });

  testWidgets('an item already on the list says so', (t) async {
    final repo = FakeShoppingRepository(items: _items())
      ..addReturnsExisting = true;
    await t.pumpWidget(await _host(apiBaseUrl: _url, repo: repo));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const Key('shopping-text')), 'Mleko');
    await t.testTextInput.receiveAction(TextInputAction.done);
    await t.pumpAndSettle();
    expect(find.text('„Mleko” już jest na liście.'), findsOneWidget);
  });

  testWidgets('a failed add keeps the text and says why', (t) async {
    final repo = FakeShoppingRepository(items: _items())
      ..failNext = ShoppingGeneralException('timeout');
    await t.pumpWidget(await _host(apiBaseUrl: _url, repo: repo));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const Key('shopping-text')), 'Chleb');
    await t.pump();
    await t.tap(find.byKey(const Key('shopping-save')));
    await t.pumpAndSettle();
    expect(find.text('Nie zapisano. Nie udało się: timeout'), findsOneWidget);
    expect(find.widgetWithText(TextField, 'Chleb'), findsOneWidget);
  });

  testWidgets('the check marks bought in the filtered kind of shop', (t) async {
    final repo = FakeShoppingRepository(items: _items());
    await t.pumpWidget(await _host(apiBaseUrl: _url, repo: repo));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('shopping-filter-drogeria')));
    await t.pumpAndSettle();
    expect(find.text('Mleko'), findsNothing);
    await t.tap(find.byKey(const Key('shopping-bought-1')));
    await t.pumpAndSettle();
    expect(repo.calls, ['bought:1:drogeria']);
    expect(find.text('Pasta do zębów'), findsNothing);
  });

  testWidgets('Kupione lists bought items and puts one back', (t) async {
    final repo = FakeShoppingRepository(
      items: [
        ..._items(),
        _item('9', 'Kawa', 'bought', ['spozywczy']),
      ],
    );
    await t.pumpWidget(await _host(apiBaseUrl: _url, repo: repo));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('shopping-view-bought')));
    await t.pumpAndSettle();
    expect(find.text('Kawa'), findsOneWidget);
    expect(find.text('Mleko'), findsNothing);
    expect(find.text('20.12'), findsOneWidget);
    await t.tap(find.byKey(const Key('shopping-restore-9')));
    await t.pumpAndSettle();
    expect(repo.calls, ['restore:9']);
    expect(find.text('Nic nie kupiono w ostatnich 7 dniach.'), findsOneWidget);
  });

  testWidgets('a click opens the dialog; the edit sends only what changed', (
    t,
  ) async {
    final repo = FakeShoppingRepository(items: _items());
    await t.pumpWidget(await _host(apiBaseUrl: _url, repo: repo));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('shopping-item-2')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('shopping-edit-type-drogeria')));
    await t.pump();
    await t.tap(find.byKey(const Key('shopping-edit-save')));
    await t.pumpAndSettle();
    expect(repo.calls, ['edit:2:-:spozywczy,drogeria']);

    await t.tap(find.byKey(const Key('shopping-item-2')));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const Key('shopping-edit-text')), 'Mleko 2%');
    await t.tap(find.byKey(const Key('shopping-edit-save')));
    await t.pumpAndSettle();
    expect(repo.calls.last, 'edit:2:Mleko 2%:-');
    expect(find.text('Mleko 2%'), findsOneWidget);
  });

  testWidgets('types once changed may not be emptied', (t) async {
    final repo = FakeShoppingRepository(items: _items());
    await t.pumpWidget(await _host(apiBaseUrl: _url, repo: repo));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('shopping-item-2')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('shopping-edit-type-spozywczy')));
    await t.pump();
    final save = t.widget<FilledButton>(
      find.byKey(const Key('shopping-edit-save')),
    );
    expect(save.onPressed, isNull);
  });

  testWidgets('remove asks first, then deletes', (t) async {
    final repo = FakeShoppingRepository(items: _items());
    await t.pumpWidget(await _host(apiBaseUrl: _url, repo: repo));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('shopping-item-3')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('shopping-remove')));
    await t.pumpAndSettle();
    expect(find.text('Usunąć z listy?'), findsOneWidget);
    expect(repo.calls, isEmpty);
    await t.tap(find.byKey(const Key('shopping-remove-confirm')));
    await t.pumpAndSettle();
    expect(repo.calls, ['remove:3']);
    expect(find.text('Mydło'), findsNothing);
  });

  testWidgets('a write on a removed item says it is gone', (t) async {
    final repo = FakeShoppingRepository(items: _items())
      ..failNext = ShoppingConflictException();
    await t.pumpWidget(await _host(apiBaseUrl: _url, repo: repo));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('shopping-bought-2')));
    await t.pumpAndSettle();
    expect(find.text('Tej rzeczy nie ma już na liście.'), findsOneWidget);
  });

  testWidgets('waiting proposals stand above the list; accept adds', (t) async {
    final repo = FakeShoppingRepository(items: _items());
    final proposals = FakeShoppingProposals()
      ..rows = [sampleProposal(id: 'p1', text: 'filtr do wody')];
    proposals.onAnswer = () {
      proposals.rows = [];
      repo.items.add(_item('p', 'filtr do wody', 'to_buy', const []));
    };
    await t.pumpWidget(
      await _host(apiBaseUrl: _url, repo: repo, proposals: proposals),
    );
    await t.pumpAndSettle();
    expect(find.text('Dodać do zakupów: filtr do wody'), findsOneWidget);
    await t.tap(find.byKey(const Key('shopping-proposal-accept-p1')));
    await t.pumpAndSettle();
    expect(proposals.accepted, ['p1']);
    expect(find.text('Dodać do zakupów: filtr do wody'), findsNothing);
    expect(find.text('filtr do wody'), findsOneWidget);
  });

  testWidgets('a skipped proposal, and one whose item is gone', (t) async {
    final repo = FakeShoppingRepository(items: _items());
    final proposals = FakeShoppingProposals()
      ..rows = [sampleProposal(id: 'p2', kind: 'bought', text: 'Mleko')]
      ..nextAnswer = const ProposalItemRemoved();
    await t.pumpWidget(
      await _host(apiBaseUrl: _url, repo: repo, proposals: proposals),
    );
    await t.pumpAndSettle();
    expect(find.text('Odhaczyć: Mleko'), findsOneWidget);
    await t.tap(find.byKey(const Key('shopping-proposal-accept-p2')));
    await t.pumpAndSettle();
    expect(find.text('Tej rzeczy nie ma już na liście.'), findsOneWidget);
    // Only skip is left.
    expect(find.byKey(const Key('shopping-proposal-accept-p2')), findsNothing);
    proposals.nextAnswer = null;
    proposals.onAnswer = () => proposals.rows = [];
    await t.tap(find.byKey(const Key('shopping-proposal-skip-p2')));
    await t.pumpAndSettle();
    expect(proposals.skipped, ['p2']);
    expect(find.text('Odhaczyć: Mleko'), findsNothing);
  });

  testWidgets(
    'an item with no store types shows Inne, as the filter counts it',
    (t) async {
      final catalogue = ShoppingCatalogue.fromMap({
        'store_types': [
          {'id': 'drogeria', 'label': 'Drogeria', 'count': 0},
          {'id': 'other', 'label': 'Inne', 'count': 1},
        ],
        'total': 1,
      });
      final repo = FakeShoppingRepository(
        catalogue: catalogue,
        items: [
          ShoppingItem.fromMap({
            'id': '7',
            'text': 'Płyn do naczyń',
            'state': 'to_buy',
            'store_types': <String>[],
            'types_source': 'failed',
          }),
          ShoppingItem.fromMap({
            'id': '8',
            'text': 'Gąbki',
            'state': 'to_buy',
            'store_types': <String>[],
          }),
        ],
      );
      await t.pumpWidget(await _host(apiBaseUrl: _url, repo: repo));
      await t.pumpAndSettle();
      expect(find.text('Inne'), findsOneWidget);
      // Still being tagged: no label yet.
      expect(find.text('przypisuję sklep…'), findsOneWidget);
    },
  );

  test('each item stands once: under the filter, its first kind, or other', () {
    final items = [
      _item('1', 'a', 'to_buy', ['spozywczy', 'drogeria']),
      _item('2', 'b', 'to_buy', const []),
      _item('3', 'c', 'to_buy', ['drogeria']),
    ];
    List<(String, String)> shown(String? filter) => [
      for (final (id, mine) in itemsByShop(items, _catalogue, filter: filter))
        (id, mine.map((i) => i.text).join()),
    ];
    // The catalogue's order; a kind it does not know comes last.
    expect(shown(null), [('drogeria', 'c'), ('spozywczy', 'a'), ('other', 'b')]);
    expect(shown('drogeria'), [('drogeria', 'abc')]);
  });

  testWidgets('two columns read left to right, then down, as ↓ goes; the '
      'bin of a row asks first', (t) async {
    t.view.physicalSize = const Size(1200, 800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final repo = FakeShoppingRepository(items: [
      for (var i = 1; i <= 3; i++) _item('$i', 'rzecz $i', 'to_buy', ['drogeria']),
    ]);
    await t.pumpWidget(await _host(apiBaseUrl: _url, repo: repo));
    await t.pumpAndSettle();
    Offset at(int i) => t.getTopLeft(find.text('rzecz $i'));
    expect(at(2).dy, at(1).dy);
    expect(at(2).dx, greaterThan(at(1).dx));
    expect(at(3).dx, at(1).dx);
    expect(at(3).dy, greaterThan(at(1).dy));
    await press(t, LogicalKeyboardKey.arrowDown);
    await press(t, LogicalKeyboardKey.arrowDown);
    await t.tap(find.byKey(const Key('shopping-delete-2')));
    await t.pumpAndSettle();
    expect(repo.calls, isEmpty);
    await t.tap(find.byKey(const Key('shopping-remove-confirm')));
    await t.pumpAndSettle();
    expect(repo.calls, ['remove:2']);
  });

  testWidgets('what was bought last stands under the chat and opens Kupione',
      (t) async {
    t.view.physicalSize = const Size(1200, 800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final repo = FakeShoppingRepository(items: [
      ..._items(),
      _item('9', 'Kawa', 'bought', ['spozywczy']),
    ]);
    await t.pumpWidget(await _host(
      apiBaseUrl: _url,
      repo: repo,
      body: ChatPanelHost(
        build: (s, {key}) => Text('box', key: key),
        child: const ShoppingScreen(),
      ),
    ));
    await t.pumpAndSettle();
    expect(find.text('Kawa'), findsOneWidget);
    // Also from "W domu".
    await t.tap(find.byKey(const Key('shopping-view-home')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('shopping-recent')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('shopping-recent')), findsNothing);
    expect(find.byKey(const Key('shopping-restore-9')), findsOneWidget);
  });

  testWidgets('Kupione: many kinds of shop fit a narrow row with large text '
      '(D11)', (t) async {
    t.view.physicalSize = const Size(620, 800);
    t.view.devicePixelRatio = 1;
    t.platformDispatcher.textScaleFactorTestValue = 1.5;
    addTearDown(t.view.reset);
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    final repo = FakeShoppingRepository(items: [
      _item('9', 'Kawa ziarnista', 'bought', ['spozywczy', 'drogeria', 'other']),
    ]);
    await t.pumpWidget(await _host(apiBaseUrl: _url, repo: repo));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('shopping-view-bought')));
    await t.pumpAndSettle();
    expect(find.text('Kawa ziarnista'), findsOneWidget);
    expect(t.takeException(), isNull);
  });
}
