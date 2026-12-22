/// A table that scrolls both ways and builds only the rows in view.
library;

import 'dart:math';

import 'package:flutter/material.dart';

import '../pg/catalog.dart';
import '../pg/wire.dart';
import 'kit.dart';

class GridCell {
  const GridCell(this.text, {this.color, this.bg, this.strong = false, this.struck = false});
  final String? text;
  final Color? color;
  final Color? bg;
  final bool strong, struck;
}

class DataGrid extends StatelessWidget {
  const DataGrid({super.key, required this.heads, required this.right, required this.rows, required this.cell, this.mark, this.onHead, this.onRow, this.arrow, this.fontFamily, this.footer});
  final List<String> heads;

  /// Which columns are numbers.
  final List<bool> right;
  final int rows;
  final GridCell Function(int row, int col) cell;
  final (String, Color) Function(int row)? mark;
  final void Function(int col)? onHead;
  final void Function(int row)? onRow;
  final String Function(int col)? arrow;
  final String? fontFamily;
  final Widget? footer;

  static String _short(String s) {
    final cut = s.length > 200 ? s.substring(0, 200) : s;
    return cut.replaceAll(RegExp(r'\s+'), ' ');
  }

  @override
  Widget build(BuildContext context) {
    final scale = MediaQuery.textScalerOf(context).scale(1);
    final height = Cells.row * max(1.0, scale);
    // The longest text of the first rows decides the width, measured in the real font.
    double measure(String text, double size) => (TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(fontFamily: fontFamily ?? 'Inter', fontSize: size, fontWeight: FontWeight.w600, letterSpacing: 0, fontFeatures: const [FontFeature.tabularFigures()]),
      ),
      textDirection: TextDirection.ltr,
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    )..layout()).width;
    final widths = [
      for (var c = 0; c < heads.length; c++)
        () {
          var longest = '';
          for (var r = 0; r < min(rows, 60); r++) {
            final s = _short(cell(r, c).text ?? 'NULL');
            if (s.length > longest.length) longest = s;
          }
          return (max(measure(longest, Cells.size), measure('${heads[c]} ↓', Cells.size - 1)) + 34).clamp(64.0, 300.0 * scale * Cells.size / 14);
        }(),
    ];
    final markWidth = mark == null ? 0.0 : max(40.0, 10.0 * '$rows'.length + 16) * scale * Cells.size / 14;
    final total = widths.fold(markWidth, (a, b) => a + b);
    Widget box(double w, Widget child, {bool r = false, Color? bg, bool side = false}) => Container(
      width: w,
      padding: const EdgeInsets.symmetric(horizontal: 14),
      alignment: r ? Alignment.centerRight : Alignment.centerLeft,
      decoration: BoxDecoration(
        color: bg,
        border: Border(
          bottom: BorderSide(color: C.line),
          right: side ? BorderSide(color: C.line) : BorderSide.none,
        ),
      ),
      child: child,
    );
    return LayoutBuilder(
      builder: (context, size) => SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: SizedBox(
          width: max(total, size.maxWidth),
          child: Column(
            children: [
              Container(
                height: (44 + (Cells.size - 14) * 1.5) * max(1.0, scale),
                color: C.panel,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (mark != null)
                      Container(
                        width: markWidth,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          border: Border(bottom: BorderSide(color: C.line)),
                        ),
                        child: Text(
                          '#',
                          style: TextStyle(fontFamily: fontFamily, fontSize: Cells.size - 1, color: C.dim),
                        ),
                      ),
                    for (var c = 0; c < heads.length; c++)
                      Semantics(
                        button: onHead != null,
                        child: InkWell(
                          onTap: onHead == null ? null : () => onHead!(c),
                          child: box(
                            widths[c],
                            Text(
                              '${heads[c]}${arrow?.call(c) ?? ''}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontFamily: fontFamily, fontSize: Cells.size - 1, fontWeight: FontWeight.w600, color: C.dim),
                            ),
                            r: right[c],
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              Expanded(
                child: ListView.builder(
                  padding: EdgeInsets.zero,
                  itemCount: rows + (footer == null ? 0 : 1),
                  itemBuilder: (context, r) {
                    if (r == rows) {
                      return Align(
                        alignment: Alignment.centerLeft,
                        child: SizedBox(width: size.maxWidth, child: footer),
                      );
                    }
                    final m = mark?.call(r);
                    return SizedBox(
                      height: height,
                      child: InkWell(
                        onTap: onRow == null ? null : () => onRow!(r),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (m != null)
                              Container(
                                width: markWidth,
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  color: C.panel,
                                  border: Border(
                                    bottom: BorderSide(color: C.line),
                                    right: BorderSide(color: C.line),
                                  ),
                                ),
                                child: Text(
                                  m.$1,
                                  style: TextStyle(fontFamily: 'JetBrains Mono', fontSize: Cells.size - 1, color: m.$2),
                                ),
                              ),
                            for (var c = 0; c < heads.length; c++)
                              () {
                                final x = cell(r, c);
                                return box(
                                  widths[c],
                                  Text(
                                    x.text == null ? 'NULL' : _short(x.text!),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontFamily: fontFamily,
                                      fontSize: Cells.size,
                                      color: x.text == null ? C.faint : x.color ?? C.text,
                                      fontWeight: x.strong ? FontWeight.w600 : null,
                                      decoration: x.struck ? TextDecoration.lineThrough : null,
                                      fontFeatures: const [FontFeature.tabularFigures()],
                                    ),
                                  ),
                                  r: right[c],
                                  bg: x.bg,
                                );
                              }(),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Row numbers in display order; NULL goes last either way.
List<int> sortRows(PgResult r, int? col, bool desc) {
  final order = [for (var i = 0; i < r.rows.length; i++) i];
  if (col == null) return order;
  final number = r.columns[col].isNumber;
  final keys = <Comparable<Object>?>[for (final x in r.rows) x[col] == null ? null : (number ? (double.tryParse(x[col]!) ?? 0) : x[col]!) as Comparable<Object>];
  order.sort((a, b) {
    final x = keys[a], y = keys[b];
    if (x == null || y == null) return x == y ? a - b : (x == null ? 1 : -1);
    final d = x.compareTo(y);
    return d == 0 ? a - b : (desc ? -d : d);
  });
  return order;
}

class ResultChart extends StatelessWidget {
  const ResultChart({super.key, required this.result, required this.order, required this.column, required this.onColumn});
  final PgResult result;
  final List<int> order;
  final int? column;
  final void Function(int) onColumn;

  @override
  Widget build(BuildContext context) {
    final numbers = [
      for (final (i, c) in result.columns.indexed)
        if (c.isNumber) i,
    ];
    if (numbers.isEmpty) {
      return Center(
        child: Padding(
          padding: EdgeInsets.all(28),
          child: Text(
            'A chart needs a number column. Add one, such as count(*).',
            textAlign: TextAlign.center,
            style: TextStyle(color: C.dim),
          ),
        ),
      );
    }
    final labels = [
      for (final (i, c) in result.columns.indexed)
        if (!c.isNumber) i,
    ];
    final by = labels.isEmpty ? (numbers.first) : labels.first;
    final v = column ?? numbers.firstWhere((i) => i != by && result.columns[i].name != 'id', orElse: () => numbers.last);
    final shown = order.take(50).toList();
    double value(int r) => double.tryParse(result.rows[r][v] ?? '') ?? 0;
    final top = shown.fold(0.0, (m, r) => max(m, value(r).abs()));
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
      children: [
        if (numbers.where((i) => i != by).length > 1)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Wrap(spacing: 6, runSpacing: 6, children: [for (final i in numbers.where((i) => i != by)) Choice(result.columns[i].name, i == v, () => onColumn(i))]),
          ),
        Text('${result.columns[v].name}, by ${result.columns[by].name}', style: bold),
        const SizedBox(height: 10),
        for (final r in shown)
          Padding(
            padding: const EdgeInsets.only(bottom: 9),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(result.rows[r][by] ?? 'NULL', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14)),
                    ),
                    Text(
                      result.rows[r][v] ?? 'NULL',
                      style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, fontFeatures: [FontFeature.tabularFigures()]),
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                FractionallySizedBox(
                  widthFactor: top == 0 ? 0 : (value(r).abs() / top).clamp(0.0, 1.0),
                  // Negative values get another colour, because the bar shows only the size.
                  child: Container(
                    height: 10,
                    decoration: BoxDecoration(color: value(r) < 0 ? C.red : C.blue, borderRadius: BorderRadius.circular(2)),
                  ),
                ),
              ],
            ),
          ),
        if (order.length > shown.length) Text('Showing the first ${shown.length} of ${count(order.length)}.', style: dim14),
      ],
    );
  }
}
