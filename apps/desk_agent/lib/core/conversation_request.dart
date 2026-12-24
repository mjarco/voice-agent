import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pa_core/core/models/conversation.dart';

/// A conversation to open in Rozmowy, asked for by a part of the app that is
/// not Rozmowy (A15 D3: the popover's answer, to go on with it in the full
/// window). Rozmowy takes it, clears it and opens the thread.
final openConversationProvider = StateProvider<Conversation?>((ref) => null);
