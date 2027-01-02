import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pa_core/core/models/mention.dart';

import 'package:desk_agent/core/api_client_provider.dart';
import 'package:desk_agent/core/fuzzy_search.dart';
import 'package:desk_agent/core/mentions/linking_api_client.dart';
import 'package:desk_agent/core/mentions/mention_words.dart';
import 'package:desk_agent/core/mentions/mentions_provider.dart';

/// Lets the text field in [child] link with @ (N5): typing @ offers the
/// matters, tasks, recipes and files; ↑ ↓ choose, Enter or Tab puts the name
/// in, Esc leaves the @ as typed. The field keeps only the name: the link is
/// saved with the text, by the client ([LinkingApiClient]).
class Mentionable extends ConsumerStatefulWidget {
  const Mentionable({
    super.key,
    required this.controller,
    required this.child,
    this.insert,
    this.draft = false,
  });

  /// The field's.
  final TextEditingController controller;
  final Widget child;

  /// What is written for a target in a file, whose links are markdown; null
  /// writes the name and keeps the link beside the text.
  final String Function(MentionRef target)? insert;

  /// The field takes up a text left unsaved in an earlier one.
  final bool draft;

  @override
  ConsumerState<Mentionable> createState() => _MentionableState();
}

class _MentionableState extends ConsumerState<Mentionable> {
  final _menu = OverlayPortalController();

  /// Where the @ being completed stands; null when none is.
  int? _at;

  /// An @ the owner said no to with Esc.
  int? _refused;
  List<MentionRef> _shown = const [];
  int _chosen = 0;
  Rect _caret = Rect.zero;
  Size _room = Size.zero;
  late final PickedMentions _picked;

  static const _most = 8;
  static final _typed = RegExp(r'(?:^|[\s(„"])@([^@\n]{0,40})$');

  @override
  void initState() {
    super.initState();
    _picked = ref.read(pickedMentionsProvider);
    _attach();
  }

  @override
  void didUpdateWidget(Mentionable old) {
    super.didUpdateWidget(old);
    if (old.controller != widget.controller) {
      old.controller.removeListener(_read);
      _picked.left(old.controller);
      _attach();
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_read);
    _picked.left(widget.controller);
    super.dispose();
  }

  void _attach() {
    final c = widget.controller..addListener(_read);
    _picked.shown(c, c.text, draft: widget.draft);
  }

  void _read() {
    final v = widget.controller.value;
    _picked.wrote(widget.controller, v.text);
    final caret = v.selection.isValid && v.selection.isCollapsed
        ? v.selection.baseOffset
        : -1;
    final m = caret < 0 ? null : _typed.firstMatch(v.text.substring(0, caret));
    final at = m == null ? null : caret - m[1]!.length - 1;
    if (at == null || at != _refused) _refused = null;
    final offers = at == null || at == _refused
        ? null
        : ref.read(mentionOffersProvider);
    final shown = offers == null ? const <MentionRef>[] : _find(offers, m![1]!);
    if (shown.isEmpty) return _close();
    _at = at;
    _shown = shown;
    _chosen = 0;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _at == null) return;
      final caret = _caretRect();
      if (caret == null) return _close();
      setState(() => _caret = caret);
      if (!_menu.isShowing) _menu.show();
    });
  }

  static List<MentionRef> _find(List<MentionRef> all, String query) {
    if (query.trim().isEmpty) return all.take(_most).toList();
    final found = <({MentionRef ref, int score, int order})>[];
    for (final (i, r) in all.indexed) {
      final s = fuzzyScore(query, r.name);
      if (s != null) found.add((ref: r, score: s, order: i));
    }
    found.sort(
      (a, b) => a.score != b.score
          ? b.score.compareTo(a.score)
          : a.order.compareTo(b.order),
    );
    return [for (final f in found.take(_most)) f.ref];
  }

  EditableTextState? _field() {
    EditableTextState? field;
    void visit(Element e) {
      if (field != null) return;
      if (e is StatefulElement && e.state is EditableTextState) {
        field = e.state as EditableTextState;
        return;
      }
      e.visitChildElements(visit);
    }

    (context as Element).visitChildElements(visit);
    return field;
  }

  /// The caret in the overlay the list is drawn in, which begins beside the
  /// window's panels; null when the field is not there.
  Rect? _caretRect() {
    final box = _field()?.renderEditable;
    if (box == null || !box.attached || _at! > widget.controller.text.length) {
      return null;
    }
    final r = box.getLocalRectForCaret(TextPosition(offset: _at!));
    final layer = Overlay.of(context).context.findRenderObject()! as RenderBox;
    _room = layer.size;
    return MatrixUtils.transformRect(box.getTransformTo(layer), r);
  }

  void _close() {
    _at = null;
    if (_menu.isShowing) _menu.hide();
  }

  void _pick(MentionRef target) {
    final at = _at;
    final v = widget.controller.value;
    if (at == null || at > v.selection.baseOffset) return;
    final name = target.name.replaceAll(RegExp(r'\s+'), ' ').trim();
    final words = widget.insert?.call(target) ?? name;
    final rest = v.text.substring(v.selection.baseOffset);
    final space = rest.startsWith(RegExp(r'[\s.,;:!?)]')) ? '' : ' ';
    final text = '${v.text.substring(0, at)}$words$space$rest';
    _close();
    // As typed: the field's length limit holds and its form hears of it.
    _field()?.userUpdateTextEditingValue(
      TextEditingValue(
        text: text,
        selection: TextSelection.collapsed(
          offset: at + words.length + space.length,
        ),
      ),
      SelectionChangedCause.keyboard,
    );
    final now = widget.controller.text;
    if (widget.insert == null && standsIn(now, name)) {
      _picked.add(widget.controller, name, target, now);
    }
  }

  KeyEventResult _key(FocusNode _, KeyEvent event) {
    if (!_menu.isShowing || _at == null || event is KeyUpEvent) {
      return KeyEventResult.ignored;
    }
    final keys = HardwareKeyboard.instance;
    if (keys.isMetaPressed ||
        keys.isControlPressed ||
        keys.isAltPressed ||
        keys.isShiftPressed) {
      return KeyEventResult.ignored;
    }
    switch (event.logicalKey) {
      case LogicalKeyboardKey.arrowDown:
        setState(() => _chosen = (_chosen + 1) % _shown.length);
      case LogicalKeyboardKey.arrowUp:
        setState(() => _chosen = (_chosen - 1) % _shown.length);
      case LogicalKeyboardKey.enter ||
          LogicalKeyboardKey.numpadEnter ||
          LogicalKeyboardKey.tab:
        _pick(_shown[_chosen]);
      case LogicalKeyboardKey.escape:
        _refused = _at;
        _close();
      default:
        return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    // Kept read, so the offers are there when @ is typed.
    ref.watch(mentionOffersProvider);
    return OverlayPortal(
      controller: _menu,
      overlayChildBuilder: _list,
      child: Focus(
        canRequestFocus: false,
        skipTraversal: true,
        onKeyEvent: _key,
        onFocusChange: (on) {
          if (!on) _close();
        },
        child: widget.child,
      ),
    );
  }

  Widget _list(BuildContext context) {
    final theme = Theme.of(context);
    final row = 20 + MediaQuery.textScalerOf(context).scale(20);
    final height = row * _shown.length + 8;
    final width = math.min(380.0, _room.width - 16);
    final below = _caret.bottom + 4 + height <= _room.height;
    return Positioned(
      left: math.max(8, math.min(_caret.left, _room.width - width - 8)),
      top: below ? _caret.bottom + 4 : math.max(8, _caret.top - 4 - height),
      width: width,
      height: height,
      // A click here is not a click outside the field.
      child: TextFieldTapRegion(
        child: Material(
          key: const Key('mention-menu'),
          elevation: 6,
          borderRadius: BorderRadius.circular(8),
          color: theme.colorScheme.surfaceContainerHigh,
          clipBehavior: Clip.antiAlias,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Column(
              children: [
                for (final (i, r) in _shown.indexed)
                  InkWell(
                    key: Key('mention-${r.kind}-${r.id}'),
                    canRequestFocus: false,
                    onTap: () => _pick(r),
                    child: Container(
                      height: row,
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      color: i == _chosen
                          ? theme.colorScheme.secondaryContainer
                          : null,
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              r.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Text(
                            mentionKindPl(r.kind),
                            style: theme.textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
