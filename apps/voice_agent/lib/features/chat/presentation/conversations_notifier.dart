import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pa_core/core/models/conversation.dart';
import 'package:pa_core/features/chat/domain/chat_repository.dart';
import 'package:pa_core/features/chat/domain/chat_state.dart';

class ConversationsNotifier extends StateNotifier<ChatListState> {
  ConversationsNotifier(this._repository) : super(const ChatListLoading()) {
    load();
  }

  final ChatRepository _repository;

  Future<void> load() async {
    state = const ChatListLoading();
    try {
      final conversations = await _repository.listConversations();
      final sorted = _sort(conversations);
      state = ChatListLoaded(sorted);
    } catch (e) {
      state = ChatListError(e.toString());
    }
  }

  Future<void> refresh() => load();

  /// Reads the list again behind the one shown, which stays when it cannot be
  /// read.
  Future<void> reread() async {
    if (state is! ChatListLoaded) return load();
    try {
      final conversations = await _repository.listConversations();
      if (mounted) state = ChatListLoaded(_sort(conversations));
    } catch (_) {
      // What was read is still worth showing.
    }
  }

  List<Conversation> _sort(List<Conversation> conversations) {
    final withActivity = conversations
        .where((c) => c.lastEventAt != null)
        .toList()
      ..sort((a, b) => b.lastEventAt!.compareTo(a.lastEventAt!));
    final withoutActivity = conversations
        .where((c) => c.lastEventAt == null)
        .toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return [...withActivity, ...withoutActivity];
  }
}
