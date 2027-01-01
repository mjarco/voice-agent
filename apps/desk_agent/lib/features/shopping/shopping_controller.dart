import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pa_core/core/models/shopping_proposal.dart';
import 'package:pa_core/core/network/shopping_proposals_port.dart';
import 'package:pa_core/features/shopping/domain/shopping_models.dart';
import 'package:pa_core/features/shopping/domain/shopping_repository.dart';
import 'package:pa_core/features/shopping/domain/shopping_state.dart';

import 'package:desk_agent/core/changes/pa_changes_provider.dart';
import 'package:desk_agent/core/shopping_proposals_provider.dart';
import 'package:desk_agent/features/shopping/shopping_providers.dart';

/// What became of a save, for the screen to say.
enum ShoppingAddOutcome { added, addedNotShown, alreadyOnList, failed }

/// Zakupy's list and its writes: add, edit, bought, back on the list, remove,
/// and the waiting proposals. The phone's `ShoppingNotifier` without the
/// arrival alert's place selection (the desk has no location), with the
/// desk's Polish messages (A12 D1).
class ShoppingController extends StateNotifier<ShoppingState> {
  ShoppingController(
    this._repository,
    this._proposals, {
    this.rereadDelay = const Duration(seconds: 4),
  }) : super(const ShoppingLoading()) {
    load();
  }

  final ShoppingRepository _repository;
  final ShoppingProposalsPort _proposals;

  /// The server tags in the background, so the list is read once more after a
  /// save, to show the tags. There is no polling.
  final Duration rereadDelay;

  ShoppingView _view = ShoppingView.toBuy;
  String? _filter;
  int _generation = 0;
  Timer? _reread;

  /// Why the last write failed, in Polish; null after a success.
  String? lastActionError;

  ShoppingState get current => state;

  /// Reads the catalogue, the list and the waiting proposals. The list of the
  /// current selection stays until the new one arrives; a failed read of a
  /// new selection says so.
  Future<void> load() async {
    final generation = ++_generation;
    final view = _view;
    final filter = _filter;
    try {
      final results = await Future.wait([
        _repository.fetchCatalogue(),
        _repository.fetchItems(view, storeType: filter),
        _readWaiting(),
      ]);
      if (!mounted || generation != _generation) return;
      final waiting = results[2] as List<ShoppingProposal>?;
      state = ShoppingLoaded(
        catalogue: results[0] as ShoppingCatalogue,
        items: results[1] as List<ShoppingItem>,
        proposals: waiting == null
            ? _proposalRows
            : ShoppingProposalRow.fromRead(waiting, _proposalRows),
        view: view,
        filter: filter,
      );
    } catch (e) {
      if (!mounted || generation != _generation) return;
      final current = state;
      if (current is! ShoppingLoaded) {
        state = ShoppingError(message: '$e');
      } else if (current.reading) {
        state = ShoppingLoaded(
          catalogue: current.catalogue,
          items: current.items,
          proposals: current.proposals,
          view: current.view,
          filter: current.filter,
          readError: '$e',
        );
      }
    }
  }

  /// The list stands without the proposals: null when their read failed,
  /// which keeps the cards already shown.
  Future<List<ShoppingProposal>?> _readWaiting() async {
    try {
      return await _proposals.list();
    } on ShoppingProposalsException {
      return null;
    }
  }

  List<ShoppingProposalRow> get _proposalRows => switch (state) {
    ShoppingLoaded(proposals: final rows) => rows,
    _ => const [],
  };

  /// A load from an error, which shows the spinner again.
  Future<void> retry() {
    if (state is ShoppingLoaded) {
      _showSelection();
    } else {
      state = const ShoppingLoading();
    }
    return load();
  }

  Future<void> selectView(ShoppingView view) {
    _view = view;
    _showSelection();
    return load();
  }

  /// [storeType] is a store type id, or null for all.
  Future<void> selectFilter(String? storeType) {
    _filter = storeType;
    _showSelection();
    return load();
  }

  void _showSelection() {
    final current = state;
    if (current is! ShoppingLoaded) return;
    state = ShoppingLoaded(
      catalogue: current.catalogue,
      items: current.items,
      proposals: current.proposals,
      view: _view,
      filter: _filter,
      reading: true,
    );
  }

  Future<ShoppingAddOutcome> add(
    String text, {
    List<String> storeTypes = const [],
  }) async {
    lastActionError = null;
    try {
      final result = await _repository.addItem(text, storeTypes: storeTypes);
      await load();
      if (result.item.isTagging) _scheduleReread();
      if (!result.created) return ShoppingAddOutcome.alreadyOnList;
      return _shown(result.item)
          ? ShoppingAddOutcome.added
          : ShoppingAddOutcome.addedNotShown;
    } on ShoppingConflictException catch (e) {
      if (e.message == 'Already on the list') {
        return ShoppingAddOutcome.alreadyOnList;
      }
      lastActionError = _polish(e);
      return ShoppingAddOutcome.failed;
    } on ShoppingException catch (e) {
      lastActionError = _polish(e);
      return ShoppingAddOutcome.failed;
    }
  }

  bool _shown(ShoppingItem item) {
    if (_view != ShoppingView.toBuy) return false;
    final filter = _filter;
    if (filter == null || item.storeTypes.contains(filter)) return true;
    return filter == 'other' && item.storeTypes.isEmpty;
  }

  /// A corrected text, corrected types, or both; null leaves that part.
  Future<bool> edit(String id, {String? text, List<String>? storeTypes}) =>
      _act(() => _repository.edit(id, text: text, storeTypes: storeTypes));

  /// Under a store filter, the item was bought in that kind of shop.
  Future<bool> markBought(String id) =>
      _act(() => _repository.markBought(id, storeType: _filter));

  Future<bool> remove(String id) => _act(() => _repository.remove(id));

  Future<bool> restore(String id) => _act(() async {
    final item = await _repository.restore(id);
    if (item.isTagging) _scheduleReread();
  });

  /// Answers a proposal from its card. A second click while one is on its way
  /// does nothing.
  Future<void> answerProposal(String id, {required bool accept}) async {
    final row = _proposalRows.where((r) => r.proposal.id == id).firstOrNull;
    if (row == null || row.answering) return;
    _updateProposalRow(id, (r) => r.asAnswering());
    final answer = accept
        ? await _proposals.accept(id)
        : await _proposals.skip(id);
    if (!mounted) return;
    _updateProposalRow(id, (r) => r.after(answer));
    if (!answer.settled) return;
    await load();
    if (accept && row.proposal.kind == 'add') _scheduleReread();
  }

  void _updateProposalRow(
    String id,
    ShoppingProposalRow Function(ShoppingProposalRow) update,
  ) {
    final current = state;
    if (current is! ShoppingLoaded) return;
    state = ShoppingLoaded(
      catalogue: current.catalogue,
      items: current.items,
      proposals: [
        for (final row in current.proposals)
          row.proposal.id == id ? update(row) : row,
      ],
      view: current.view,
      filter: current.filter,
      reading: current.reading,
      readError: current.readError,
    );
  }

  Future<bool> _act(Future<void> Function() action) async {
    lastActionError = null;
    try {
      await action();
      await load();
      return true;
    } on ShoppingException catch (e) {
      lastActionError = _polish(e);
      // The list may be out of date, which is why the write failed.
      unawaited(load());
      return false;
    }
  }

  /// `pa_core` words its errors in English for the phone.
  static String _polish(ShoppingException e) => switch (e) {
    ShoppingConflictException(message: 'Already on the list') =>
      'Już jest na liście.',
    ShoppingConflictException() => 'Tej rzeczy nie ma już na liście.',
    ShoppingGeneralException(message: final m) => 'Nie udało się: $m',
  };

  void _scheduleReread() {
    _reread?.cancel();
    _reread = Timer(rereadDelay, load);
  }

  @override
  void dispose() {
    _reread?.cancel();
    super.dispose();
  }
}

/// Zakupy's controller; read afresh each time the section opens.
final shoppingControllerProvider =
    StateNotifierProvider.autoDispose<ShoppingController, ShoppingState>((ref) {
      final controller = ShoppingController(
        ref.watch(shoppingRepositoryProvider),
        ref.watch(deskShoppingProposalsProvider),
      );
      // Read again in place when PA says the list changed (a task taken up, a
      // tick on the phone); the page keeps its view and its filter.
      ref.listen(
        areaTicksProvider.select((t) => AreaTicks.sumOf(t, [PaArea.shopping])),
        (_, _) => controller.load(),
      );
      return controller;
    });

/// What was bought in the last 7 days, newest first, for the line under the
/// chat (Z13); read again with each read of the list.
final recentlyBoughtProvider =
    FutureProvider.autoDispose<List<ShoppingItem>>((ref) async {
  ref.watch(
    shoppingControllerProvider.select(
      (s) => s is ShoppingLoaded ? s.items : null,
    ),
  );
  final items = await ref
      .watch(shoppingRepositoryProvider)
      .fetchItems(ShoppingView.bought);
  return [...items]..sort((a, b) {
    final x = a.boughtAt, y = b.boughtAt;
    if (x == null || y == null) return x == y ? 0 : (x == null ? 1 : -1);
    return y.compareTo(x);
  });
});
