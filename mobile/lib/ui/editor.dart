/// The SQL editor: line numbers, colours, no line wrapping.
library;

import 'dart:math';

import 'package:flutter/material.dart';

import '../pg/sql.dart';
import 'kit.dart';

const _functions = {'COUNT', 'SUM', 'MAX', 'MIN', 'AVG', 'NOW', 'COALESCE', 'ROUND', 'LOWER', 'UPPER', 'LENGTH', 'DATE_TRUNC', 'STRING_AGG'};

TextSpan colourSql(String sql, TextStyle style) {
  // Colouring a very long text on every key press would make typing slow.
  if (sql.length > 20000) return TextSpan(text: sql, style: style);
  return TextSpan(
    style: style,
    children: [
      for (final t in scanSql(sql).tokens)
        TextSpan(
          text: t.text,
          style: switch (t.kind) {
            TokenKind.string => const TextStyle(color: C.string),
            TokenKind.comment => const TextStyle(color: C.faint),
            TokenKind.number => const TextStyle(color: C.number),
            TokenKind.word when keywords.contains(t.upper) => const TextStyle(color: C.keyword),
            TokenKind.word when _functions.contains(t.upper) => const TextStyle(color: C.function),
            _ => null,
          },
        ),
    ],
  );
}

/// Shows the plain controller's text in colour; the text itself stays in [source].
class _ColourController extends TextEditingController {
  _ColourController(this.source) : super.fromValue(source.value) {
    source.addListener(_pull);
  }
  final TextEditingController source;

  void _pull() {
    if (value != source.value) value = source.value;
  }

  @override
  set value(TextEditingValue v) {
    super.value = v;
    if (source.value != v) source.value = v;
  }

  @override
  void dispose() {
    source.removeListener(_pull);
    super.dispose();
  }

  @override
  TextSpan buildTextSpan({required BuildContext context, TextStyle? style, required bool withComposing}) => colourSql(text, style ?? mono);
}

class SqlEditor extends StatefulWidget {
  const SqlEditor({super.key, required this.controller, required this.focus, this.errorOffset});
  final TextEditingController controller;
  final FocusNode focus;
  final int? errorOffset;
  @override
  State<SqlEditor> createState() => _SqlEditorState();
}

class _SqlEditorState extends State<SqlEditor> {
  late final _ColourController _text = _ColourController(widget.controller);
  static const line = 25.0;
  static const style = TextStyle(fontFamily: 'JetBrains Mono', fontSize: 14, height: line / 14, color: C.text);

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_changed);
  }

  void _changed() => setState(() {});

  @override
  void dispose() {
    widget.controller.removeListener(_changed);
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final text = widget.controller.text, sel = widget.controller.selection;
    final lines = text.split('\n');
    final at = sel.isValid ? sel.extentOffset.clamp(0, text.length) : text.length;
    final current = '\n'.allMatches(text.substring(0, at)).length;
    final scaler = MediaQuery.textScalerOf(context), row = scaler.scale(14) * line / 14;
    final cell =
        (TextPainter(
          text: const TextSpan(text: 'MMMMMMMMMM', style: style),
          textDirection: TextDirection.ltr,
          textScaler: scaler,
        )..layout()).width /
        10;
    final longest = lines.fold(0, (n, l) => max(n, l.runes.fold(0, (w, r) => w + (r > 0x2e80 ? 2 : 1))));
    final gutter = max(38.0, cell * '${lines.length}'.length + 22);
    return LayoutBuilder(
      builder: (context, box) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.focus.requestFocus,
        child: SingleChildScrollView(
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: box.maxHeight),
            child: Stack(
              children: [
                Positioned(
                  left: 0,
                  right: 0,
                  top: 12 + current * row,
                  height: row,
                  child: const ColoredBox(color: C.current),
                ),
                Positioned(
                  left: gutter - 1,
                  top: 0,
                  bottom: 0,
                  width: 1,
                  child: const ColoredBox(color: C.line),
                ),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    ExcludeSemantics(
                      child: Container(
                        width: gutter,
                        padding: const EdgeInsets.fromLTRB(0, 12, 11, 12),
                        child: Text(
                          [for (var i = 1; i <= lines.length; i++) i].join('\n'),
                          textAlign: TextAlign.right,
                          style: style.copyWith(color: C.faint),
                        ),
                      ),
                    ),
                    Expanded(
                      child: SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: SizedBox(
                          width: max(box.maxWidth - gutter, longest * cell + 40),
                          child: Semantics(
                            label: 'SQL editor',
                            child: TextField(
                              controller: _text,
                              focusNode: widget.focus,
                              maxLines: null,
                              keyboardType: TextInputType.multiline,
                              autocorrect: false,
                              enableSuggestions: false,
                              smartDashesType: SmartDashesType.disabled,
                              smartQuotesType: SmartQuotesType.disabled,
                              textCapitalization: TextCapitalization.none,
                              scrollPadding: const EdgeInsets.all(24),
                              strutStyle: const StrutStyle(fontFamily: 'JetBrains Mono', fontSize: 14, height: line / 14, forceStrutHeight: true),
                              style: style,
                              decoration: const InputDecoration(border: InputBorder.none, isDense: true, contentPadding: EdgeInsets.fromLTRB(8, 12, 12, 12)),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
