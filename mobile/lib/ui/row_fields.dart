/// The fields to edit one row, used by the table page and by query results.
library;

import 'package:flutter/material.dart';

import '../core/draft.dart';
import 'kit.dart';

class RowForm {
  RowForm(this.draft, Map<String, String?> from, {this.orig}) : values = {...from}, columns = draft.live.toList() {
    fill();
  }
  final TableDraft draft;
  final List<DraftColumn> columns;
  final Map<String, String?> values;

  /// The saved values; null for a new row.
  Map<String, String?>? orig;
  bool get fresh => orig == null;
  var _controllers = <String, TextEditingController>{};

  void fill() => _controllers = {for (final c in columns) c.id: TextEditingController(text: values[c.id] ?? '')};

  /// The first thing that is wrong, or null.
  String? problem() {
    for (final c in columns) {
      if (c.pk && !fresh) continue;
      final p = draft.problem(c, values[c.id], missing: fresh && !values.containsKey(c.id));
      if (p != null) return '${c.name}: $p';
    }
    return null;
  }

  List<Widget> fields({required bool editable, required void Function(VoidCallback) change}) => [for (final c in columns) _field(c, editable, change)];

  Widget _field(DraftColumn c, bool editable, void Function(VoidCallback) change) {
    final off = !editable || c.filled || (c.pk && !fresh);
    final v = values[c.id], has = values.containsKey(c.id);
    final bad = off || !has ? null : draft.problem(c, v);
    final old = !fresh && c.orig != null && v != orig![c.id] ? 'Was ${orig![c.id] ?? 'NULL'}' : null;
    void put(String? x) => change(() {
      values[c.id] = x;
      if (_controllers[c.id]!.text != (x ?? '')) _controllers[c.id]!.text = x ?? '';
    });
    final options = c.options ?? (c.type == 'boolean' ? const ['true', 'false'] : null);
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: Field(
                  c.name,
                  extra: c.type,
                  controller: _controllers[c.id],
                  enabled: !off,
                  number: c.isNumber,
                  lines: c.type == 'text' && (v?.contains('\n') ?? false) || c.type.startsWith('json') ? 3 : 1,
                  hint: has && v == null
                      ? 'NULL'
                      : c.filled
                      ? 'Filled in by the database'
                      : c.def.isNotEmpty
                      ? 'Default: ${c.def}'
                      : c.nullable
                      ? 'NULL'
                      : null,
                  onChanged: (x) => change(() => values[c.id] = x),
                ),
              ),
              if (c.nullable && !off) ...[const SizedBox(width: 8), Choice('NULL', has && v == null, () => put(null))],
            ],
          ),
          if (options != null && !off)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Wrap(spacing: 6, runSpacing: 6, children: [for (final o in options) Choice(o, v == o || (c.type == 'boolean' && v == o[0]), () => put(o))]),
            ),
          if (bad != null || old != null)
            Padding(
              padding: const EdgeInsets.only(top: 3),
              child: Text(bad ?? old!, style: TextStyle(fontSize: 14, color: bad != null ? C.error : C.amber)),
            ),
        ],
      ),
    );
  }
}
