import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pa_core/core/models/conversation.dart';
import 'package:pa_core/core/models/shopping_proposal.dart';
import 'package:pa_core/core/network/shopping_proposals_port.dart';

import 'package:desk_agent/core/shopping_proposals_provider.dart';

/// The shopping proposals one conversation made, in any state, with accept
/// and skip on the waiting ones: the cards under the replies (A12 D3, the
/// phone's thread). Read with the turns, again after each reply, and after
/// each answer.
class ConversationProposalsController
    extends StateNotifier<List<ShoppingProposalRow>> {
  ConversationProposalsController(this._port, this._conversationId)
    : super(const []) {
    load();
  }

  final ShoppingProposalsPort _port;
  final String _conversationId;

  List<ShoppingProposalRow> get current => state;

  /// A failed read keeps the cards already shown: the turns stand without
  /// them.
  Future<void> load() async {
    try {
      final read = await _port.list(conversationId: _conversationId);
      if (!mounted) return;
      state = ShoppingProposalRow.fromRead(read, state);
    } on ShoppingProposalsException {
      // Keep what is shown.
    }
  }

  /// A second click while an answer is on its way does nothing.
  Future<void> answer(String id, {required bool accept}) async {
    final row = state.where((r) => r.proposal.id == id).firstOrNull;
    if (row == null || row.answering) return;
    _update(id, (r) => r.asAnswering());
    final answer = accept ? await _port.accept(id) : await _port.skip(id);
    if (!mounted) return;
    _update(id, (r) => r.after(answer));
    if (answer.settled) await load();
  }

  void _update(
    String id,
    ShoppingProposalRow Function(ShoppingProposalRow) change,
  ) {
    state = [
      for (final row in state) row.proposal.id == id ? change(row) : row,
    ];
  }
}

final conversationProposalsControllerProvider = StateNotifierProvider
    .autoDispose
    .family<ConversationProposalsController, List<ShoppingProposalRow>, String>(
      (ref, conversationId) {
        return ConversationProposalsController(
          ref.watch(deskShoppingProposalsProvider),
          conversationId,
        );
      },
    );

/// The turn each card sits under: the reply to the message that proposed it,
/// or the message itself when no reply followed. A proposal whose message is
/// not among [turns] is not shown. The phone's `_proposalsByAnchor`.
Map<String, List<ShoppingProposalRow>> proposalsByAnchor(
  List<ConversationEvent> turns,
  List<ShoppingProposalRow> rows,
) {
  final indexById = {
    for (var i = 0; i < turns.length; i++) turns[i].eventId: i,
  };
  final anchors = <String, List<ShoppingProposalRow>>{};
  for (final row in rows) {
    final index = indexById[row.proposal.userEventId];
    if (index == null) continue;
    final next = index + 1 < turns.length ? turns[index + 1] : null;
    final anchor = next?.role == EventRole.agent ? next! : turns[index];
    anchors.putIfAbsent(anchor.eventId, () => []).add(row);
  }
  return anchors;
}
