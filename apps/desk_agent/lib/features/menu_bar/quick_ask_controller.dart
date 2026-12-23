import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:desk_agent/core/chat_repository_provider.dart';
import 'package:desk_agent/features/common/ask_controller.dart';

export 'package:desk_agent/features/common/ask_controller.dart';

/// The popover's quick-ask controller, on the general subject. autoDispose: a
/// fresh question each time the popover is opened and closed.
final quickAskControllerProvider =
    StateNotifierProvider.autoDispose<QuickAskController, QuickAskState>((ref) {
  return QuickAskController(ref.watch(chatRepositoryProvider));
});
