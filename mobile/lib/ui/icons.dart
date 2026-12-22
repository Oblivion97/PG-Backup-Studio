/// The app's own icons: round lines over a soft tint, on a grid of 24. Some answer to a state:
/// the lock opens, the eye closes, the arrow turns, and the icons of the tabs fill.
library;

import 'dart:math';

import 'package:flutter/material.dart';

import 'kit.dart';

/// Lines, then the tinted areas. M, L, Q, C and Z as in SVG; O is a circle (x y r) and R a box
/// (left top right bottom radius). [_Draw] adds the parts that move.
enum Ic {
  query('R2.5 3.5 21.5 20.5 5.5 M7 8.8 L10.2 12 L7 15.2', 'R2.5 3.5 21.5 20.5 5.5'),
  tables('R3 3.5 21 20.5 5 M3 9 L21 9 M9.2 9 L9.2 20.5', 'R3 3.5 21 9 3 R3 9 9.2 20.5 2'),
  saved(_mark, _mark),
  servers('$_drum M4 12 Q4 15 12 15 Q20 15 20 12', _drum),
  settings('', ''),
  view('M2.5 12 Q6.5 5.5 12 5.5 Q17.5 5.5 21.5 12 Q17.5 18.5 12 18.5 Q6.5 18.5 2.5 12 Z O12 12 2.8', 'O12 12 2.8'),
  lock('R4.5 10.5 19.5 20.5 4 M12 14.4 L12 16.6', 'R4.5 10.5 19.5 20.5 4'),
  search('O10.8 10.8 6.8 M16 16 L20.5 20.5', 'O10.8 10.8 6.8'),
  back('M14.5 5 L7.5 12 L14.5 19', ''),
  chevron('M9.5 6 L15.5 12 L9.5 18', ''),
  more('', ''),
  edit('M4.5 19.5 L5.4 15.2 L15.9 4.7 Q17 3.6 18.1 4.7 L19.3 5.9 Q20.4 7 19.3 8.1 L8.8 18.6 Z M14 6.8 L17.2 10', 'M4.5 19.5 L5.4 15.2 L15.9 4.7 L19.3 8.1 L8.8 18.6 Z'),
  close('M6.5 6.5 L17.5 17.5 M17.5 6.5 L6.5 17.5', ''),
  add('M12 5 L12 19 M5 12 L19 12', ''),
  check('M5 12.8 L9.8 17.5 L19 7', ''),
  clock('O12 12 8.8 M12 7 L12 12 L15.4 14', 'O12 12 8.8'),
  calendar('R3.5 5 20.5 20.5 4.5 M3.5 10 L20.5 10 M8 3 L8 6.6 M16 3 L16 6.6 M8 14.2 L10 14.2 M14 14.2 L16 14.2', 'R3.5 5 20.5 10 3'),
  filter('M4 6.5 L20 6.5 M7 12 L17 12 M10 17.5 L14 17.5', ''),
  play('M8 6.2 Q8 4 10 5.1 L18.4 10.3 Q20.4 12 18.4 13.7 L10 18.9 Q8 20 8 17.8 Z', 'M8 5 L20 12 L8 19 Z'),
  stop('R6 6 18 18 3.5', 'R6 6 18 18 3.5'),
  tools('R3.5 3.5 10.3 10.3 2.6 R13.7 3.5 20.5 10.3 2.6 R3.5 13.7 10.3 20.5 2.6 M17.1 13.7 L17.1 20.5 M13.7 17.1 L20.5 17.1', 'R3.5 3.5 10.3 10.3 2.6'),
  trash(
    'M4.5 7 L19.5 7 M9 7 L9.6 4 L14.4 4 L15 7 M6.4 7 L7.3 18.4 Q7.5 20.5 9.6 20.5 L14.4 20.5 Q16.5 20.5 16.7 18.4 L17.6 7 M10.2 11 L10.5 16.5 M13.8 11 L13.5 16.5',
    'M6.4 7 L7.4 20.5 L16.6 20.5 L17.6 7 Z',
  ),
  text('M4.5 7.5 L4.5 5 L15.5 5 L15.5 7.5 M10 5 L10 19 M8 19 L12 19 M15.5 13 L15.5 11.5 L21 11.5 L21 13 M18.2 11.5 L18.2 19', ''),
  rows('R3.5 4 20.5 9 2.2 R3.5 12 20.5 17 2.2 M6 20.5 L18 20.5', 'R3.5 4 20.5 9 2.2'),
  idea('M9 16.6 Q9 14.8 7.4 13.2 Q5.6 11.4 5.6 9.2 Q5.8 3.2 12 3.2 Q18.2 3.2 18.4 9.2 Q18.4 11.4 16.6 13.2 Q15 14.8 15 16.6 Z M9.8 20.4 L14.2 20.4', 'M9 16.6 L5.6 9.2 L12 3.2 L18.4 9.2 L15 16.6 Z'),
  history('M4.2 9.2 Q6.4 3.4 12.4 3.4 Q20.8 3.8 20.8 12 Q20.8 20.2 12.4 20.6 Q6.6 20.6 4.2 15.4 M3.6 4.4 L4 9.4 L9 9 M12.4 7.8 L12.4 12.2 L15.6 14', ''),
  plug('M8.5 3 L8.5 7.5 M15.5 3 L15.5 7.5 M5.5 7.5 L18.5 7.5 L18.5 11 Q18.5 16.5 12 16.5 Q5.5 16.5 5.5 11 Z M12 16.5 L12 21', 'M5.5 7.5 L18.5 7.5 L17.5 14 L12 16.5 L6.5 14 Z'),
  shield(_shield, _shield),
  phone('R6 2.5 18 21.5 3.6 M10.6 18.2 L13.4 18.2', 'R6 2.5 18 21.5 3.6'),
  key('O8 15.5 4.6 M11.4 12.2 L19.8 3.8 M16.4 7.2 L19.6 10.4', 'O8 15.5 4.6'),
  page('M13.6 3 L8 3 Q5 3 5 6 L5 18 Q5 21 8 21 L16 21 Q19 21 19 18 L19 8.4 Z M13.6 3 L13.6 8.4 L19 8.4 M9 13 L15 13 M9 16.6 L13 16.6', 'M13.6 3 L5 3 L5 21 L19 21 L19 8.4 Z'),
  users('O9 8.2 3.7 M2.8 20 Q2.8 14.4 9 14.4 Q15.2 14.4 15.2 20 M15.6 4.9 Q18.6 5.6 18.6 8.4 Q18.6 11 15.8 11.6 M18 14.9 Q21.2 16 21.2 20', 'O9 8.2 3.7'),
  pulse('M2.5 12.5 L6.8 12.5 L9.6 5 L14 19 L16.8 12.5 L21.5 12.5', ''),
  power('M12 3 L12 11.5 M7.2 6.4 Q3.8 9 3.8 13 Q4.2 20.6 12 20.8 Q19.8 20.6 20.2 13 Q20.2 9 16.8 6.4', ''),
  copy('R8.5 8.5 20.5 20.5 3.6 M5.4 15.5 Q3.5 15.3 3.5 13.2 L3.5 6.6 Q3.5 3.5 6.6 3.5 L13.2 3.5 Q15.3 3.5 15.5 5.4', 'R8.5 8.5 20.5 20.5 3.6'),
  undo('M8.5 4.5 L4 9 L8.5 13.5 M4 9 L14 9 Q20 9.3 20 14.4 Q20 19.5 14 19.5 L10 19.5', ''),
  share('M12 14.5 L12 3.5 M7.8 7.4 L12 3.4 L16.2 7.4 M5 11.5 L5 17 Q5 20.5 8.5 20.5 L15.5 20.5 Q19 20.5 19 17 L19 11.5', ''),
  plan('R9 3 15 8 1.8 R3 16 9 21 1.8 R15 16 21 21 1.8 M12 8 L12 12 M6 16 L6 12 L18 12 L18 16', 'R9 3 15 8 1.8'),
  network('O12 12 9 M3 12 L21 12 M12 3 Q16.4 7.4 16.4 12 Q16.4 16.6 12 21 Q7.6 16.6 7.6 12 Q7.6 7.4 12 3', 'O12 12 9'),
  drop('M12 3 Q18.6 10 18.6 14.6 Q18.4 21 12 21 Q5.6 21 5.4 14.6 Q5.4 10 12 3 Z M9 15.2 Q9.3 17.6 11.6 17.9', 'M12 3 Q18.6 10 18.6 14.6 Q18.4 21 12 21 Q5.6 21 5.4 14.6 Q5.4 10 12 3 Z'),
  lines('M4 6 L20 6 M4 10.7 L16 10.7 M4 15.3 L20 15.3 M4 20 L12 20', '');

  const Ic(this.line, this.fill);
  final String line, fill;
}

const _mark = 'M6 7 Q6 3.2 9.8 3.2 L14.2 3.2 Q18 3.2 18 7 L18 19.4 Q18 21.4 16.3 20.3 L12 17.2 L7.7 20.3 Q6 21.4 6 19.4 Z';
const _drum = 'M4 5.8 Q4 2.8 12 2.8 Q20 2.8 20 5.8 Q20 8.8 12 8.8 Q4 8.8 4 5.8 L4 18.2 Q4 21.2 12 21.2 Q20 21.2 20 18.2 L20 5.8';
const _shield = 'M12 2.8 Q15.4 5.2 19.8 5.4 L19.8 11.4 Q19.4 18.2 12 21.2 Q4.6 18.2 4.2 11.4 L4.2 5.4 Q8.6 5.2 12 2.8 Z';

final _paths = <String, Path>{};
Path _path(String d) => _paths[d] ??= () {
  final p = Path();
  for (final m in RegExp(r'([MLQCZOR])([^MLQCZOR]*)').allMatches(d)) {
    final n = [for (final x in m[2]!.trim().split(' ')) ?double.tryParse(x)];
    switch (m[1]) {
      case 'M':
        p.moveTo(n[0], n[1]);
      case 'L':
        p.lineTo(n[0], n[1]);
      case 'Q':
        p.quadraticBezierTo(n[0], n[1], n[2], n[3]);
      case 'C':
        p.cubicTo(n[0], n[1], n[2], n[3], n[4], n[5]);
      case 'Z':
        p.close();
      case 'O':
        p.addOval(Rect.fromCircle(center: Offset(n[0], n[1]), radius: n[2]));
      case 'R':
        p.addRRect(RRect.fromLTRBR(n[0], n[1], n[2], n[3], Radius.circular(n[4])));
    }
  }
  return p;
}();

/// Decoration only: the control around it carries the words for a screen reader.
class AppIcon extends StatelessWidget {
  const AppIcon(this.icon, {super.key, this.size = 22, this.color, this.on = false});
  final Ic icon;
  final double size;
  final Color? color;

  /// The other state of icons that have one: open, struck out or turned.
  final bool on;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(end: on ? 1 : 0),
    duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds: 260),
    curve: Curves.easeOutBack,
    builder: (_, v, _) => CustomPaint(
      size: Size.square(size),
      painter: IconPainter(icon, color ?? C.dim, on: v),
    ),
  );
}

/// An icon on a small tinted tile, in front of a row.
class IconTile extends StatelessWidget {
  const IconTile(this.icon, {super.key, this.color});
  final Ic icon;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final c = color ?? C.link;
    return Container(
      width: 34,
      height: 34,
      margin: const EdgeInsets.only(right: 12),
      alignment: Alignment.center,
      decoration: BoxDecoration(color: c.withValues(alpha: .14), borderRadius: BorderRadius.circular(11)),
      child: AppIcon(icon, size: 20, color: c),
    );
  }
}

class IconPainter extends CustomPainter {
  const IconPainter(this.icon, this.color, {this.on = 0, this.tint = .18, this.sign});
  final Ic icon;
  final Color color;
  final double on, tint;

  /// A dot for something worth knowing.
  final Color? sign;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 24);
    if (sign != null) canvas.saveLayer(const Rect.fromLTWH(-2, -2, 28, 28), Paint());
    final v = on.clamp(0.0, 1.0);
    final line = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.8
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final soft = Paint()..color = color.withValues(alpha: tint);
    if (icon == Ic.chevron) {
      canvas
        ..translate(12, 12)
        ..rotate(on * pi / 2)
        ..translate(-12, -12);
    }
    canvas
      ..drawPath(_path(icon.fill), soft)
      ..drawPath(_path(icon.line), line);
    switch (icon) {
      case Ic.query:
        canvas.drawLine(const Offset(12.6, 15.2), Offset(14.4 + 2.6 * v, 15.2), line);
      case Ic.tables:
        canvas.drawLine(const Offset(12.8, 14.6), Offset(15 + 2.2 * v, 14.6), line);
      case Ic.saved:
        canvas.drawLine(Offset(10.7 - 1.1 * v, 8.4), Offset(13.3 + 1.1 * v, 8.4), line);
      case Ic.settings:
        for (final (y, from, to) in const [(7.5, 8.0, 15.6), (16.5, 15.6, 8.4)]) {
          final x = from + (to - from) * v;
          canvas
            ..drawLine(Offset(3, y), Offset(x - 2.9, y), line)
            ..drawLine(Offset(x + 2.9, y), Offset(21, y), line)
            ..drawCircle(Offset(x, y), 2.9, soft)
            ..drawCircle(Offset(x, y), 2.9, line);
        }
      case Ic.view when v > 0:
        const from = Offset(4.5, 4);
        canvas.drawLine(from, from + const Offset(15, 16) * v, line);
      case Ic.lock:
        // The bow turns up and away as it opens.
        canvas
          ..save()
          ..translate(16, 10.5)
          ..rotate(v * .5)
          ..translate(-16, -10.5 - v)
          ..drawPath(_path('M8 10.5 L8 7.4 Q8 3.4 12 3.4 Q16 3.4 16 7.4 L16 10.5'), line)
          ..restore();
      case Ic.more:
        for (final y in const [5.5, 12.0, 18.5]) {
          canvas.drawCircle(Offset(12, y), 1.7, Paint()..color = color);
        }
      default:
    }
    if (sign != null) {
      const at = Offset(20.4, 4);
      canvas
        // A gap around the dot, so it stands apart from the lines.
        ..drawCircle(at, 5, Paint()..blendMode = BlendMode.clear)
        ..restore()
        ..drawCircle(at, 3.4, Paint()..color = sign!);
    }
  }

  @override
  bool shouldRepaint(IconPainter o) => o.icon != icon || o.color != color || o.on != on || o.tint != tint || o.sign != sign;
}
