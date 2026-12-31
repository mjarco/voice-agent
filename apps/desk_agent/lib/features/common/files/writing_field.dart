import 'package:flutter/material.dart';

/// A field for writing longer text, as tall as its room: it scrolls as one
/// with [freeLines] empty lines under the text, so the line being written
/// never stands at the lower edge (Z14; the owner's "padding na trzy linie
/// tekstu").
class WritingField extends StatefulWidget {
  const WritingField({
    super.key,
    this.fieldKey,
    required this.controller,
    required this.focusNode,
    this.readOnly = false,
    this.hintText,
  });

  final Key? fieldKey;
  final TextEditingController controller;
  final FocusNode focusNode;
  final bool readOnly;
  final String? hintText;

  static const freeLines = 3;
  static const _style = TextStyle(
    fontFamily: 'Menlo',
    fontSize: 13,
    height: 1.4,
  );

  @override
  State<WritingField> createState() => _WritingFieldState();
}

class _WritingFieldState extends State<WritingField> {
  final _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      const edge = 16.0;
      final line = MediaQuery.textScalerOf(context).scale(13) * 1.4;
      final free = line * WritingField.freeLines;
      final room = box.maxHeight - 2 * edge - free;
      // Fills its room, so a click anywhere in it is a click in the text.
      final lines = room < line ? 1 : room ~/ line;
      final rest = (room - lines * line).clamp(0.0, line);
      return Scrollbar(
        controller: _scroll,
        child: SingleChildScrollView(
          controller: _scroll,
          child: TextField(
            key: widget.fieldKey,
            readOnly: widget.readOnly,
            controller: widget.controller,
            focusNode: widget.focusNode,
            minLines: lines,
            maxLines: null,
            keyboardType: TextInputType.multiline,
            style: WritingField._style,
            // The caret comes into sight with the free lines under it.
            scrollPadding: EdgeInsets.only(top: line, bottom: free),
            decoration: InputDecoration(
              border: InputBorder.none,
              enabledBorder: InputBorder.none,
              focusedBorder: InputBorder.none,
              filled: false,
              isDense: true,
              contentPadding: EdgeInsets.fromLTRB(
                edge,
                edge,
                edge,
                edge + free + rest,
              ),
              hintText: widget.hintText,
              hintMaxLines: 4,
            ),
          ),
        ),
      );
    },
  );
}
