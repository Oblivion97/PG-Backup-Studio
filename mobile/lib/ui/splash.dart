/// The first screen: the mark, the app's name and its author.
library;

import 'package:flutter/material.dart';

import 'glass.dart';
import 'kit.dart';

const appName = 'PG Studio Mobile', author = 'H. M Mahmudul Hasan';

/// Always dark: it carries on from the start screen that Android shows first (`@color/start`).
class SplashScreen extends StatelessWidget {
  const SplashScreen(this.onSkip, {super.key});
  final VoidCallback onSkip;

  @override
  Widget build(BuildContext context) {
    const look = Palette.dark;
    return AnnotatedRegion(
      value: barStyle(dark: true),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onSkip,
        child: NightSky(
          child: SizedBox.expand(
            child: SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: DefaultTextStyle(
                    style: TextStyle(fontFamily: 'Inter', color: look.text, decoration: TextDecoration.none),
                    textAlign: TextAlign.center,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        CustomPaint(
                          foregroundPainter: Glass.on ? const Shine(BorderRadius.all(Radius.circular(48)), true) : null,
                          child: Container(
                            padding: const EdgeInsets.fromLTRB(42, 46, 38, 46),
                            decoration: BoxDecoration(color: Glass.on ? const Color(0x1affffff) : null, borderRadius: BorderRadius.circular(48)),
                            child: CustomPaint(size: const Size(112, 92), painter: _Mark(look.link, look.amber)),
                          ),
                        ),
                        const SizedBox(height: 28),
                        const Text(appName, style: TextStyle(fontSize: 28, fontWeight: FontWeight.w600)),
                        const SizedBox(height: 10),
                        Text('by $author', style: TextStyle(fontSize: 16, color: look.dim)),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The prompt from the app icon, sharp at every size.
class _Mark extends CustomPainter {
  const _Mark(this.arrow, this.line);
  final Color arrow, line;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width / 112;
    Paint pen(Color c) => Paint()
      ..color = c
      ..style = PaintingStyle.stroke
      ..strokeWidth = 16 * w
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(
      Path()
        ..moveTo(8 * w, 10 * w)
        ..lineTo(43 * w, 45 * w)
        ..lineTo(8 * w, 80 * w),
      pen(arrow),
    );
    canvas.drawLine(Offset(59 * w, 82 * w), Offset(104 * w, 82 * w), pen(line));
  }

  @override
  bool shouldRepaint(_Mark old) => old.arrow != arrow || old.line != line;
}
