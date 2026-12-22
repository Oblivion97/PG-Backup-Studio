import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pgbs_mobile/core/draft.dart';
import 'package:pgbs_mobile/core/value_kind.dart';
import 'package:pgbs_mobile/ui/row_fields.dart';

void main() {
  test('types', () {
    ValueKind of(String t) => ValueType(t).kind;
    for (final (t, k) in [
      ('boolean', ValueKind.yesNo),
      ('bigint', ValueKind.whole),
      ('numeric(10,2)', ValueKind.decimal),
      ('double precision', ValueKind.decimal),
      ('date', ValueKind.date),
      ('timestamptz', ValueKind.moment),
      ('timestamp(3) with time zone', ValueKind.moment),
      ('timestamp without time zone', ValueKind.moment),
      ('time without time zone', ValueKind.time),
      ('uuid', ValueKind.uuid),
      ('jsonb', ValueKind.json),
      ('integer[]', ValueKind.text),
      ('numeric(10,2)[]', ValueKind.text),
      ('interval', ValueKind.text),
      ('money', ValueKind.text),
    ]) {
      expect(of(t), k, reason: t);
    }
    expect(ValueType('mood', options: ['a']).kind, ValueKind.choice);
    expect((ValueType('timestamp(3) with time zone').zoned, ValueType('timestamp').zoned, ValueType('timestamptz').zoned), (true, false, true));
    expect((ValueType('character varying(50)').length, ValueType('varchar(5)').length, ValueType('text').length), (50, 5, null));
  });

  test('what is wrong with a value', () {
    void check(String type, List<String> good, List<String> bad) {
      final t = ValueType(type);
      for (final v in good) {
        expect(t.problem(v), isNull, reason: '$type $v');
      }
      for (final v in bad) {
        expect(t.problem(v), isNotNull, reason: '$type $v');
      }
    }

    check('smallint', ['0', '-32768', '32767'], ['', '-', '1.5', '32768', '-32769']);
    check('integer', ['2147483647'], ['2147483648']);
    check('bigint', ['9223372036854775807', '-9223372036854775808'], ['9223372036854775808', 'x']);
    check('numeric(6,2)', ['1234.56', '.5', '-0001234.5', 'NaN', '1.500'], ['12345', '1.234', '', '-', '.', '1.2.3']);
    check('numeric', ['123456789012345678901234567890.123456789', '1e5'], ['1e', 'ten']);
    check('double precision', ['1e-300', 'Infinity', '-infinity'], ['1,5']);
    check('date', ['2024-02-29', '2000-02-29', '10000-01-01', '0001-02-29 BC', 'infinity'], ['2023-02-29', '1900-02-29', '2026-02-31', '2026-13-01', '0000-01-01', '1/2/2026', '']);
    check(
      'timestamptz',
      ['2026-02-10', '2026-02-10 08:30', '2026-02-10T08:30:15.123456Z', '2026-02-10 08:30:15+05:30', '2026-02-10 08:30:15.5+06'],
      ['2026-02-30 08:30', '2026-02-10 25:00', '2026-02-10 8', 'now'],
    );
    check('time without time zone', ['08:30', '24:00:00', '23:59:59.5'], ['24:01', '8:30', '12:60']);
    check('uuid', ['A0EEBC99-9C0B-4EF8-BB6D-6BB9BD380A11', '{a0eebc999c0b4ef8bb6d6bb9bd380a11}'], ['a0eebc99', 'g0eebc99-9c0b-4ef8-bb6d-6bb9bd380a11']);
    check('jsonb', ['{"a": [1, null]}', '1'], ['{a: 1}', '']);
    check('varchar(3)', ['abc', '😀😀😀', ''], ['abcd']);
  });

  test('the number field', () {
    String after(String type, String old, String now) => NumberInput(ValueType(type))
        .formatEditUpdate(
          TextEditingValue(text: old),
          TextEditingValue(
            text: now,
            selection: TextSelection.collapsed(offset: now.length),
          ),
        )
        .text;
    expect(after('bigint', '12', '12a'), '12');
    expect(after('bigint', '12', '12.'), '12');
    expect(after('bigint', '', '-'), '-');
    expect(after('bigint', '1', '1\u09e8'), '12');
    expect(after('bigint', '', '1,234,567'), '1234567');
    expect(after('numeric(6,2)', '1', '1,'), '1.');
    expect(after('numeric(6,2)', '1.23', '1.234'), '1.23');
    expect(after('numeric(6,0)', '1', '1.'), '1');
    expect(after('numeric', '', ' 12,34,567.50 '), '1234567.50');
    expect(after('numeric', '', 'NaN'), 'NaN');
    expect(after('numeric', 'NaN', 'Na'), 'Na');
    expect(after('numeric', '', 'abc'), '');
  });

  test('parts and SQL', () {
    expect(partsOf('2026-02-10 08:30:15+00'), (day: DateTime(2026, 2, 10), hour: 8, minute: 30));
    expect(partsOf('09:15:20'), (day: null, hour: 9, minute: 15));
    expect(partsOf('infinity'), (day: null, hour: null, minute: null));
    expect(partsOf('0044-03-15 BC').day, isNull);
    expect((offsetText(const Duration(hours: 6)), offsetText(const Duration(hours: -3, minutes: -30))), ('+06:00', '-03:30'));
    final c = DraftColumn('c', 'ok', 'boolean'), d = TableDraft.create();
    expect([d.value('t', c), d.value('f', c), d.value(null, c)], ['true', 'false', 'NULL']);
  });
}
