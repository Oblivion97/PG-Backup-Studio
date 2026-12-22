/// What kind of value a column takes: which input suits it, what may be typed and what is wrong with it.
library;

import 'dart:convert';

enum ValueKind { text, yesNo, whole, decimal, date, time, moment, choice, uuid, json }

final _dateText = RegExp(r'^(\d{4,})-(\d\d)-(\d\d)( BC)?$');
final _timeText = RegExp(r'^(\d\d):(\d\d)(?::(\d\d)(?:\.\d{1,6})?)?(?: ?(?:Z|[+-]\d\d(?::?\d\d(?::\d\d)?)?))?$', caseSensitive: false);
final _momentText = RegExp(r'^(\d{4,}-\d\d-\d\d)(?:[ T](\d\d:\d\d.*?))?( BC)?$', caseSensitive: false);
final _infinity = RegExp(r'^[+-]?infinity$', caseSensitive: false);

/// A PostgreSQL type as format_type writes it, such as `numeric(10,2)` or `timestamp with time zone`.
class ValueType {
  ValueType(this.type, {this.options}) {
    final m = RegExp(r'^([^(\[]+?)\s*(?:\((\d+)(?:,(-?\d+))?\))?(\s+with(?:out)? time zone)?$').firstMatch(type);
    final base = m?[1] ?? '';
    _size = int.tryParse(m?[2] ?? '');
    _scale = int.tryParse(m?[3] ?? '');
    zoned = m?[4]?.trim() == 'with time zone' || base == 'timestamptz' || base == 'timetz' || base.endsWith(' with time zone');
    kind = options != null
        ? ValueKind.choice
        : m == null
        ? ValueKind
              .text // Lists and other types: as text.
        : switch (base) {
            'boolean' || 'bool' => ValueKind.yesNo,
            'smallint' || 'integer' || 'bigint' || 'int2' || 'int4' || 'int8' || 'int' => ValueKind.whole,
            'numeric' || 'decimal' || 'real' || 'double precision' || 'float4' || 'float8' => ValueKind.decimal,
            'date' => ValueKind.date,
            'timestamptz' => ValueKind.moment,
            'timetz' => ValueKind.time,
            'uuid' => ValueKind.uuid,
            'json' || 'jsonb' => ValueKind.json,
            _ when base.startsWith('timestamp') => ValueKind.moment,
            _ when base == 'time' || base.startsWith('time with') => ValueKind.time,
            _ => ValueKind.text,
          };
    _base = base;
  }

  final String type;
  final List<String>? options;
  late final ValueKind kind;

  /// With a time zone.
  late final bool zoned;
  late final String _base;
  late final int? _size, _scale;

  bool get isNumeric => _base == 'numeric' || _base == 'decimal';

  /// The longest text, for `character varying(50)`.
  int? get length => kind == ValueKind.text && const {'character varying', 'character', 'varchar', 'char'}.contains(_base) ? _size : null;

  /// Digits behind the point; null is no limit.
  int? get decimals => isNumeric && _size != null ? (_scale ?? 0) : null;

  /// May stand in a number field while it is being typed.
  bool typing(String t) => switch (kind) {
    ValueKind.whole => RegExp(r'^-?\d*$').hasMatch(t),
    ValueKind.decimal when decimals != null && decimals! <= 0 => RegExp(r'^-?\d*$').hasMatch(t),
    ValueKind.decimal => RegExp('^-?\\d*(\\.\\d${decimals == null ? '*' : '{0,$decimals}'})?\$').hasMatch(t),
    _ => true,
  };

  /// What is wrong with [v], or null.
  String? problem(String v) {
    switch (kind) {
      case ValueKind.whole:
        final n = RegExp(r'^-?\d+$').hasMatch(v) ? BigInt.parse(v) : null;
        if (n == null) return 'Enter a whole number';
        final bits = switch (_base) {
          'smallint' || 'int2' => 15,
          'bigint' || 'int8' => 63,
          _ => 31,
        };
        final top = BigInt.one << bits;
        if (n >= top) return 'The largest $type is ${top - BigInt.one}';
        if (n < -top) return 'The smallest $type is ${-top}';
        return null;
      case ValueKind.decimal:
        if (RegExp(r'^nan$', caseSensitive: false).hasMatch(v) || _infinity.hasMatch(v)) return null;
        final m = RegExp(r'^-?(\d*)(?:\.(\d*))?(e[+-]?\d+)?$', caseSensitive: false).firstMatch(v);
        if (m == null || (m[1]!.isEmpty && (m[2] ?? '').isEmpty)) return 'Enter a number';
        final size = _size, places = decimals;
        if (size == null || places == null || places < 0 || places > size || m[3] != null) return null;
        if (m[1]!.replaceFirst(RegExp('^0+'), '').length > size - places) return 'At most ${size - places} digits before the point';
        if ((m[2] ?? '').replaceFirst(RegExp(r'0+$'), '').length > places) return places == 0 ? 'No digits after the point' : 'At most $places digits after the point';
        return null;
      case ValueKind.date:
        return _infinity.hasMatch(v) || _realDate(v) ? null : 'Use a real date as YYYY-MM-DD';
      case ValueKind.time:
        return _realTime(v) ? null : 'Use a time as HH:MM or HH:MM:SS';
      case ValueKind.moment:
        final m = _momentText.firstMatch(v);
        final fine = _infinity.hasMatch(v) || m != null && _realDate('${m[1]}${m[3] ?? ''}') && (m[2] == null || _realTime(m[2]!));
        return fine ? null : 'Use a real date and time as YYYY-MM-DD HH:MM';
      case ValueKind.uuid:
        return RegExp(r'^[0-9a-f]{32}$', caseSensitive: false).hasMatch(v.replaceAll(RegExp('[{}-]'), '')) ? null : 'Enter a UUID: 32 digits and letters from a to f';
      case ValueKind.json:
        try {
          jsonDecode(v);
          return null;
        } on FormatException {
          return 'This is not valid JSON yet';
        }
      case ValueKind.text:
        final n = length;
        return n != null && v.runes.length > n ? 'At most $n characters; this has ${v.runes.length}' : null;
      case ValueKind.yesNo:
      case ValueKind.choice:
        return null;
    }
  }

  static bool _realDate(String v) {
    final m = _dateText.firstMatch(v);
    if (m == null) return false;
    // The calendar repeats every 400 years, and Dart turns the 31st of February into a day in March.
    // The year before 1 is 1 BC.
    final year = int.parse(m[1]!), d = DateTime.utc(2000 + (m[4] == null ? year : 1 - year) % 400, int.parse(m[2]!), int.parse(m[3]!));
    return year > 0 && d.month == int.parse(m[2]!) && d.day == int.parse(m[3]!);
  }

  static bool _realTime(String v) {
    final m = _timeText.firstMatch(v);
    if (m == null) return false;
    final h = int.parse(m[1]!), min = int.parse(m[2]!), s = int.parse(m[3] ?? '0');
    return h < 24 && min < 60 && s < 60 || h == 24 && min == 0 && s == 0;
  }
}

String _two(int n) => '$n'.padLeft(2, '0');
String dateText(DateTime d) => '${'${d.year}'.padLeft(4, '0')}-${_two(d.month)}-${_two(d.day)}';
String timeText(int hour, int minute, [int second = 0]) => '${_two(hour)}:${_two(minute)}:${_two(second)}';

/// `+06:00`, so that "now" is the same moment in every time zone.
String offsetText(Duration d) => '${d.isNegative ? '-' : '+'}${_two(d.inMinutes.abs() ~/ 60)}:${_two(d.inMinutes.abs() % 60)}';

/// The day and the time in a value, as far as a calendar and a clock can show them.
({DateTime? day, int? hour, int? minute}) partsOf(String? v) {
  final t = v ?? '';
  final d = RegExp(r'^(\d{4})-(\d\d)-(\d\d)(?!.*BC)', caseSensitive: false).firstMatch(t);
  final c = RegExp(r'(?:^|[ T])(\d\d):(\d\d)').firstMatch(t);
  final day = d == null || !ValueType._realDate(t.substring(0, 10)) ? null : DateTime(int.parse(d[1]!), int.parse(d[2]!), int.parse(d[3]!));
  final h = int.tryParse(c?[1] ?? ''), m = int.tryParse(c?[2] ?? '');
  return (day: day, hour: h != null && h < 24 ? h : null, minute: m != null && m < 60 ? m : null);
}
