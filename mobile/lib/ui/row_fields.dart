/// The fields to edit one row, used by the table page and by query results.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/draft.dart';
import '../core/value_kind.dart';
import 'glass.dart';
import 'icons.dart';
import 'kit.dart';
import 'liquid.dart';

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

  /// Dates that are typed instead of picked, such as `infinity`.
  final _typed = <String>{};

  void fill() => _controllers = {for (final c in columns) c.id: TextEditingController(text: values[c.id] ?? '')};

  /// The first thing that is wrong, or null.
  String? problem() {
    for (final c in columns) {
      if (c.pk && !fresh) continue;
      // A saved value is fine as it is, whatever the server's date style.
      if (!fresh && values[c.id] == orig![c.id]) continue;
      final p = draft.problem(c, values[c.id], missing: fresh && !values.containsKey(c.id));
      if (p != null) return '${c.name}: $p';
    }
    return null;
  }

  List<Widget> fields({required bool editable, required void Function(VoidCallback) change}) => [for (final c in columns) _field(c, editable, change)];

  Widget _field(DraftColumn c, bool editable, void Function(VoidCallback) change) {
    final off = !editable || c.filled || (c.pk && !fresh);
    final v = values[c.id], has = values.containsKey(c.id), saved = !fresh && v == orig![c.id];
    final kind = c.kind;
    final bad = off || !has || saved ? null : draft.problem(c, v);
    String shown(String? x) => x == null
        ? 'NULL'
        : kind.kind == ValueKind.yesNo
        ? _yesNo(x)
        : x;
    final old = !fresh && c.orig != null && !saved ? 'Was ${shown(orig![c.id])}' : null;
    void put(String? x) => change(() {
      values[c.id] = x;
      if (_controllers[c.id]!.text != (x ?? '')) _controllers[c.id]!.text = x ?? '';
    });
    final empty = has && v == null
        ? 'NULL'
        : c.filled
        ? 'Filled in by the database'
        : c.def.isNotEmpty
        ? 'Default: ${c.def}'
        : c.nullable
        ? 'NULL'
        : null;
    final none = c.nullable && !off ? Choice('NULL', has && v == null, () => put(null)) : null;
    Widget row(Widget field) => none == null
        ? field
        : Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(child: field),
              const SizedBox(width: 8),
              none,
            ],
          );
    Widget text({void Function()? onTap, Widget? action}) => Field(
      c.name,
      extra: c.type,
      controller: _controllers[c.id],
      enabled: !off,
      number: kind.kind == ValueKind.whole || kind.kind == ValueKind.decimal,
      whole: kind.kind == ValueKind.whole || kind.decimals == 0,
      formatters: kind.kind == ValueKind.whole || kind.kind == ValueKind.decimal ? [NumberInput(kind)] : null,
      lines: c.type == 'text' && (v?.contains('\n') ?? false) || kind.kind == ValueKind.json ? 3 : 1,
      hint: empty,
      onTap: onTap,
      action: action,
      onChanged: (x) => change(() => values[c.id] = x),
    );

    final Widget input;
    if (off) {
      input = kind.kind == ValueKind.yesNo && v != null ? Field(c.name, key: ValueKey('${c.id} $v'), extra: c.type, initial: _yesNo(v), enabled: false) : text();
    } else {
      input = switch (kind.kind) {
        ValueKind.yesNo => _checkBox(c, v, empty ?? 'Not set', none, put),
        ValueKind.choice => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            FieldLabel(c.name, extra: c.type),
            Wrap(spacing: 6, runSpacing: 6, children: [for (final o in c.options!) Choice(o, v == o, () => put(o)), ?none]),
            if (!has && empty != null)
              Padding(
                padding: const EdgeInsets.only(top: 3),
                child: Text(empty, style: dim14),
              ),
          ],
        ),
        ValueKind.date || ValueKind.time || ValueKind.moment => Builder(
          builder: (context) {
            final typed = _typed.contains(c.id), clock = kind.kind == ValueKind.time;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                row(
                  text(
                    onTap: typed ? null : () => _pick(context, kind, v, put),
                    action: IconBtn(tooltip: clock ? 'Pick a time' : 'Pick a date', onPressed: () => _pick(context, kind, v, put), icon: AppIcon(clock ? Ic.clock : Ic.calendar)),
                  ),
                ),
                Wrap(children: [LinkBtn(kind.kind == ValueKind.date ? 'Today' : 'Now', () => put(_now(kind))), if (!typed) LinkBtn('Type it', () => change(() => _typed.add(c.id)))]),
              ],
            );
          },
        ),
        _ => row(text()),
      };
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          input,
          if (bad != null || old != null)
            Padding(
              padding: const EdgeInsets.only(top: 3),
              child: Text(bad ?? old!, style: TextStyle(fontSize: 14, color: bad != null ? C.error : C.amber)),
            ),
        ],
      ),
    );
  }

  static String _yesNo(String v) => switch (v) {
    't' => 'true',
    'f' => 'false',
    _ => v,
  };

  /// PostgreSQL shows t and f, so these are the values to compare with.
  Widget _checkBox(DraftColumn c, String? v, String empty, Widget? none, void Function(String?) put) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      FieldLabel(c.name, extra: c.type),
      Row(
        children: [
          Expanded(
            child: MergeSemantics(
              child: InkWell(
                onTap: () => put(v == 't' ? 'f' : 't'),
                child: Row(
                  children: [
                    Semantics(
                      label: c.name,
                      child: Checkbox(tristate: true, value: v == null ? null : v == 't', onChanged: (_) => put(v == 't' ? 'f' : 't')),
                    ),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Text(v == null ? empty : _yesNo(v), style: TextStyle(fontSize: 16, color: v == null ? C.faint : C.text)),
                    ),
                  ],
                ),
              ),
            ),
          ),
          ?none,
        ],
      ),
    ],
  );

  static String _now(ValueType kind) {
    final n = DateTime.now(), time = timeText(n.hour, n.minute, n.second), zone = kind.zoned ? offsetText(n.timeZoneOffset) : '';
    return switch (kind.kind) {
      ValueKind.date => dateText(n),
      ValueKind.time => '$time$zone',
      _ => '${dateText(n)} $time$zone',
    };
  }

  static Future<void> _pick(BuildContext context, ValueType kind, String? v, void Function(String?) put) async {
    final was = partsOf(v), now = DateTime.now();
    var day = '', time = '';
    if (kind.kind != ValueKind.time) {
      final d = await showDatePicker(
        context: context,
        initialDate: was.day ?? DateTime(now.year, now.month, now.day),
        firstDate: DateTime(1),
        lastDate: DateTime(9999, 12, 31),
        builder: (_, child) => glassDialog(child!),
      );
      if (d == null || !context.mounted) return;
      day = dateText(d);
    }
    if (kind.kind != ValueKind.date) {
      final t = await showTimePicker(
        context: context,
        initialTime: was.hour == null || was.minute == null ? TimeOfDay.fromDateTime(now) : TimeOfDay(hour: was.hour!, minute: was.minute!),
        builder: (context, child) => glassDialog(MediaQuery(data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true), child: child!)),
      );
      if (t == null || !context.mounted) return;
      // The same minute keeps its seconds.
      final old = RegExp(r'\d\d:\d\d(:\d\d(\.\d+)?)?').firstMatch(v ?? '')?[0];
      time = old != null && t.hour == was.hour && t.minute == was.minute ? old : timeText(t.hour, t.minute);
    }
    // Without an offset a moment is read in the time zone the server shows it in, also when the
    // new day has summer time. A bare time has no day, so it keeps its own offset.
    final offset = RegExp(r'(Z|[+-]\d\d(:?\d\d)*)$', caseSensitive: false).stringMatch(v ?? '') ?? '';
    final zone = kind.kind == ValueKind.time && kind.zoned ? offset : '';
    put([day, '$time$zone'].where((x) => x.isNotEmpty).join(' '));
  }
}

/// Lets only numbers through. A pasted `1,234.50` and Bengali digits become plain numbers.
class NumberInput extends TextInputFormatter {
  NumberInput(this.kind);
  final ValueType kind;

  @override
  TextEditingValue formatEditUpdate(TextEditingValue old, TextEditingValue now) {
    var t = now.text.replaceAllMapped(RegExp('[\u09e6-\u09ef]'), (m) => '${m[0]!.codeUnitAt(0) - 0x9e6}');
    if (t.length - old.text.length > 1) {
      t = t.trim();
      if (RegExp(r'^-?\d{1,3}(,\d{2,3})+(\.\d*)?$').hasMatch(t)) t = t.replaceAll(',', '');
    } else {
      // The comma of keyboards that have no point.
      t = t.replaceAll(',', '.');
    }
    final fine =
        kind.typing(t) ||
        // NaN or 1e20 can be pasted, and a value like that can be deleted.
        t.length - old.text.length > 1 && kind.problem(t) == null ||
        !kind.typing(old.text) && t.length < old.text.length;
    if (!fine) return old;
    return t == now.text
        ? now
        : TextEditingValue(
            text: t,
            selection: TextSelection.collapsed(offset: now.selection.end.clamp(0, t.length)),
          );
  }
}
