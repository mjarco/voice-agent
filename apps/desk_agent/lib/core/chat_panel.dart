import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pa_core/core/models/conversation.dart';
import 'package:pa_core/core/subject/utterance_subject.dart';

import 'package:desk_agent/core/panel_sizes.dart';

/// What a chat box embedded in a page talks about (A28 D7): a matter's page
/// (the matter's subject) or Zakupy (the general one, every tool). The box
/// starts a new conversation with the first message and goes on in it while
/// the page stays; it is not the thread page of Rozmowy, which a feature
/// cannot import.
@immutable
class ChatPanelSpec {
  const ChatPanelSpec({
    required this.subject,
    required this.title,
    this.matterTitle,
    this.hint,
    this.onAnswered,
    this.takesFocusKey = true,
    this.leadIn,
    this.conversation,
    this.firstMessage,
    this.onFirstSent,
    this.onNewTalk,
    this.text,
  });

  final UtteranceSubject subject;

  /// The box's header, e.g. "Rozmowa o sprawie".
  final String title;

  /// The matter's title, when [subject] is a matter.
  final String? matterTitle;

  /// What the empty box says, inviting a first message.
  final String? hint;

  /// After each answer of the agent: the page reads what the agent may have
  /// changed (a matter's tasks, the shopping list).
  final VoidCallback? onAnswered;

  /// Whether ⌘L puts the cursor into the box's field; off where the page has
  /// a field of its own for ⌘L (Zakupy's add field).
  final bool takesFocusKey;

  /// Put before the first message, so the agent knows what the page shows,
  /// e.g. "Przepis „Leczo”:" on a recipe's page (A31). Null adds nothing.
  final String? leadIn;

  /// A conversation PA holds, to go on with in the box (A34 D2: a matter's
  /// past talk shown in its page); null starts a new one.
  final Conversation? conversation;

  /// Sent as the first message as soon as the box opens (A34 D2: the
  /// triage's opening line); null waits for the owner.
  final String? firstMessage;

  /// Told once [firstMessage] is sent, so the page stops handing it to a
  /// box built again.
  final VoidCallback? onFirstSent;

  /// Shown as "Nowa rozmowa" in the box's header while it holds
  /// [conversation]: back to a fresh talk.
  final VoidCallback? onNewTalk;

  /// What is typed in the box and not sent, kept by the page's side (see
  /// [panelTextProvider]); null: it goes with the box.
  final TextEditingController? text;
}

/// What is typed in the chat box about [String] (`task:<id>`) and not sent
/// yet, kept while the owner goes back or to another section (Z13).
final panelTextProvider = Provider.family<TextEditingController, String>((
  ref,
  about,
) {
  final text = TextEditingController();
  ref.onDispose(text.dispose);
  return text;
});

/// A page's content with its chat box (A28 D8, A31): the box beside it from
/// 900 px of width, under it below that. With no box, the content alone.
/// Both keep their state when the window crosses 900 px (a talk in
/// progress, a search typed).
class ChatBeside extends ConsumerStatefulWidget {
  const ChatBeside({super.key, required this.child, required this.chat});

  final Widget child;
  final Widget? chat;

  @override
  ConsumerState<ChatBeside> createState() => _ChatBesideState();
}

class _ChatBesideState extends ConsumerState<ChatBeside> {
  final _childKey = GlobalKey();
  final _chatKey = GlobalKey();

  @override
  Widget build(BuildContext context) {
    final child = KeyedSubtree(key: _childKey, child: widget.child);
    final chat = widget.chat;
    if (chat == null) return child;
    final box = KeyedSubtree(key: _chatKey, child: chat);
    final sizes = ref.watch(panelSizesProvider);
    return LayoutBuilder(
      builder: (context, size) {
        if (size.maxWidth >= 900) {
          const least = 300.0;
          final most = size.maxWidth - 480;
          final width = (sizes['chat.width'] ?? 364).clamp(least, most);
          return Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(child: child),
              ResizeHandle(
                key: const Key('resize-chat.width'),
                name: 'chat.width',
                axis: Axis.horizontal,
                size: width,
                min: least,
                max: most,
                // To the left it grows.
                scale: -1,
              ),
              SizedBox(
                width: width,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(0, 16, 24, 16),
                  child: box,
                ),
              ),
            ],
          );
        }
        final most = (size.maxHeight - 200).clamp(200.0, 1600.0);
        final height = (sizes['chat.height'] ?? 292).clamp(200.0, most);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(child: child),
            ResizeHandle(
              key: const Key('resize-chat.height'),
              name: 'chat.height',
              axis: Axis.vertical,
              size: height,
              min: 200,
              max: most,
              scale: -1,
            ),
            SizedBox(
              height: height,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
                child: box,
              ),
            ),
          ],
        );
      },
    );
  }
}

/// The app's builder of the embedded chat box, set above the sections by the
/// app (it builds the conversations feature's thread as a box), so a feature
/// shows one without importing another feature.
class ChatPanelHost extends InheritedWidget {
  const ChatPanelHost({super.key, required this.build, required super.child});

  final Widget Function(ChatPanelSpec spec, {Key? key}) build;

  /// The box for [spec], or null where no app set the builder (a feature's
  /// own tests).
  static Widget? panel(BuildContext context, ChatPanelSpec spec, {Key? key}) =>
      context.dependOnInheritedWidgetOfExactType<ChatPanelHost>()?.build(
        spec,
        key: key,
      );

  /// Whether [panel] gives a box here.
  static bool given(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ChatPanelHost>() != null;

  @override
  bool updateShouldNotify(ChatPanelHost oldWidget) => false;
}
