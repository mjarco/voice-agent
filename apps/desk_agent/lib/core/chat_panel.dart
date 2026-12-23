import 'package:flutter/widgets.dart';
import 'package:pa_core/core/subject/utterance_subject.dart';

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
      context
          .dependOnInheritedWidgetOfExactType<ChatPanelHost>()
          ?.build(spec, key: key);

  @override
  bool updateShouldNotify(ChatPanelHost oldWidget) => false;
}
