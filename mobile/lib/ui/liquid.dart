/// Motion like a liquid: pages grow out of the spot that was touched, sections flow aside, sheets rise
/// and wobble. Everything keeps still where the glass look is off.
library;

import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import 'glass.dart';

/// A spring as a curve. Below a [damping] of 1 it runs past the end and comes back.
class SpringCurve extends Curve {
  const SpringCurve(this.damping, this.speed);
  final double damping, speed;

  static const calm = SpringCurve(1, 9.5), flow = SpringCurve(.72, 11), jelly = SpringCurve(.5, 14);

  @override
  double transformInternal(double t) {
    final fade = exp(-damping * speed * t);
    if (damping >= 1) return 1 - fade * (1 + speed * t);
    final turn = speed * sqrt(1 - damping * damping);
    return 1 - fade * (cos(turn * t) + damping * speed / turn * sin(turn * t));
  }
}

/// Remembers where the screen was touched last, for the pages that grow from there.
class TouchPoint extends StatelessWidget {
  const TouchPoint({super.key, required this.child});
  final Widget child;
  static Offset? last;
  @override
  Widget build(BuildContext context) => Listener(behavior: HitTestBehavior.translucent, onPointerDown: (e) => last = e.position, child: child);
}

/// A page that opens like a drop from the touched spot, and closes into it.
Route<T> liquidRoute<T>(WidgetBuilder builder) {
  if (!Glass.on) return MaterialPageRoute<T>(builder: builder);
  final from = TouchPoint.last;
  return PageRouteBuilder<T>(
    transitionDuration: const Duration(milliseconds: 520),
    reverseTransitionDuration: const Duration(milliseconds: 380),
    pageBuilder: (context, _, _) => builder(context),
    transitionsBuilder: (_, at, _, child) => _FromDrop(at: at, from: from, child: child),
  );
}

class _FromDrop extends AnimatedWidget {
  const _FromDrop({required Animation<double> at, required this.from, required this.child}) : super(listenable: at);
  final Offset? from;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final at = listenable as Animation<double>, size = MediaQuery.sizeOf(context), spot = from ?? size.center(Offset.zero);
    final v = at.status == AnimationStatus.reverse ? Curves.easeInOutCubic.transform(at.value) : SpringCurve.calm.transform(at.value);
    final open = at.isCompleted;
    final hole = RRect.fromRectAndRadius(Rect.lerp(Rect.fromCenter(center: spot, width: 120, height: 52), Offset.zero & size, v)!, Radius.circular(ui.lerpDouble(26, 46, v)! * min(1, (1 - v) * 6)));
    return CustomPaint(
      foregroundPainter: open ? null : _Edge(hole, 1 - v),
      child: ClipRRect(
        clipper: _Hole(hole),
        // The same widgets when it is open, so the page keeps its state.
        clipBehavior: open ? Clip.none : Clip.antiAlias,
        child: Transform.scale(scale: open ? 1 : 1 + .10 * (1 - SpringCurve.jelly.transform(at.value)).abs(), origin: spot - size.center(Offset.zero), child: child),
      ),
    );
  }
}

class _Hole extends CustomClipper<RRect> {
  const _Hole(this.hole);
  final RRect hole;
  @override
  RRect getClip(Size size) => hole;
  @override
  bool shouldReclip(_Hole old) => old.hole != hole;
}

class _Edge extends CustomPainter {
  const _Edge(this.hole, this.bright);
  final RRect hole;
  final double bright;
  @override
  void paint(Canvas canvas, Size size) => canvas.drawRRect(
    hole,
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6
      ..color = Colors.white.withValues(alpha: (.7 * bright).clamp(0, 1)),
  );
  @override
  bool shouldRepaint(_Edge old) => old.hole != hole || old.bright != bright;
}

/// Shows [child]. When [place] changes, the new one flows in from that side and the old one flows out.
class Tide extends StatefulWidget {
  const Tide(this.place, {super.key, required this.child, this.upright = false});
  final int place;

  /// The places lie below each other instead of side by side.
  final bool upright;
  final Widget child;
  @override
  State<Tide> createState() => _TideState();
}

class _TideState extends State<Tide> with SingleTickerProviderStateMixin {
  final _key = GlobalKey();
  late final AnimationController _at;

  /// A picture of what was there: the old page itself is gone, with its fields and focus.
  ui.Image? _old;
  int _side = 1;

  @override
  void initState() {
    super.initState();
    _at = AnimationController(vsync: this, duration: const Duration(milliseconds: 480), value: 1)
      ..addStatusListener((s) {
        if (s == AnimationStatus.completed) setState(_drop);
      });
  }

  void _drop() {
    _old?.dispose();
    _old = null;
  }

  @override
  void didUpdateWidget(Tide old) {
    super.didUpdateWidget(old);
    if (old.place == widget.place || !Glass.on || MediaQuery.disableAnimationsOf(context)) return;
    _drop();
    _side = widget.place > old.place ? 1 : -1;
    try {
      _old = (_key.currentContext?.findRenderObject() as RenderRepaintBoundary?)?.toImageSync(pixelRatio: MediaQuery.devicePixelRatioOf(context));
    } catch (_) {
      // Not painted yet: only the new one moves.
    }
    _at.forward(from: 0);
  }

  @override
  void dispose() {
    _drop();
    _at.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _at,
    builder: (_, page) {
      final t = _at.value, still = _at.isCompleted, v = SpringCurve.flow.transform(t), old = _old;
      Offset along(double d) => widget.upright ? Offset(0, d) : Offset(d, 0);
      return Stack(
        fit: StackFit.passthrough,
        children: [
          if (old != null)
            Positioned.fill(
              child: IgnorePointer(child: CustomPaint(painter: _Picture(old, (1 - t * 2.4).clamp(0, 1), along(-_side * 90 * SpringCurve.calm.transform(t))))),
            ),
          Opacity(
            key: const ValueKey('page'),
            opacity: still ? 1 : (t * 3.2).clamp(0, 1),
            child: Transform.translate(
              offset: still ? Offset.zero : along(_side * 90 * (1 - v)),
              child: Transform.scale(scale: still ? 1 : .95 + .05 * v, child: page),
            ),
          ),
        ],
      );
    },
    child: RepaintBoundary(key: _key, child: widget.child),
  );
}

class _Picture extends CustomPainter {
  const _Picture(this.picture, this.alpha, this.by);
  final ui.Image picture;
  final double alpha;
  final Offset by;
  @override
  void paint(Canvas canvas, Size size) {
    if (alpha <= 0) return;
    final all = Offset.zero & Size(picture.width.toDouble(), picture.height.toDouble());
    canvas.drawImageRect(picture, all, by & size, Paint()..color = Color.fromRGBO(0, 0, 0, alpha));
  }

  @override
  bool shouldRepaint(_Picture old) => old.alpha != alpha || old.by != by || old.picture != picture;
}

/// How a sheet comes and goes.
AnimationStyle? get sheetMotion =>
    Glass.on ? const AnimationStyle(duration: Duration(milliseconds: 540), curve: SpringCurve.calm, reverseDuration: Duration(milliseconds: 300), reverseCurve: Curves.easeInOutCubic) : null;

/// A sheet or dialog that stretches a little while it comes and settles with a wobble.
class Rise extends StatelessWidget {
  const Rise({super.key, required this.child, this.sheet = true});
  final Widget child;
  final bool sheet;

  @override
  Widget build(BuildContext context) {
    final at = ModalRoute.of(context)?.animation;
    if (!Glass.on || at == null) return child;
    return AnimatedBuilder(
      animation: at,
      builder: (_, child) {
        final leaves = at.status == AnimationStatus.reverse, t = at.value;
        final wide = leaves ? .9 + .1 * t : .9 + .1 * SpringCurve.flow.transform(t);
        final tall = leaves ? (sheet ? 1.0 : wide) : .8 + .2 * SpringCurve.jelly.transform(t);
        return Transform(alignment: sheet ? Alignment.bottomCenter : Alignment.center, transform: Matrix4.diagonal3Values(wide, tall, 1), child: child);
      },
      child: child,
    );
  }
}

/// Opens and closes below something, as if it poured out.
class Pour extends StatelessWidget {
  const Pour({super.key, this.child});
  final Widget? child;
  @override
  Widget build(BuildContext context) {
    final inside = child ?? const SizedBox(width: double.infinity);
    return !Glass.on || MediaQuery.disableAnimationsOf(context)
        ? inside
        : AnimatedSize(duration: const Duration(milliseconds: 460), curve: SpringCurve.flow, alignment: Alignment.topCenter, child: inside);
  }
}

/// An [IconButton] that swells under the finger.
class IconBtn extends StatefulWidget {
  const IconBtn({super.key, required this.onPressed, required this.icon, this.tooltip});
  final VoidCallback? onPressed;
  final Widget icon;
  final String? tooltip;
  @override
  State<IconBtn> createState() => _IconBtnState();
}

class _IconBtnState extends State<IconBtn> {
  bool _down = false;
  void _set(bool v) => setState(() => _down = v && widget.onPressed != null);
  @override
  Widget build(BuildContext context) => Listener(
    onPointerDown: (_) => _set(true),
    onPointerUp: (_) => _set(false),
    onPointerCancel: (_) => _set(false),
    child: Swell(
      _down,
      by: 1.18,
      child: IconButton(onPressed: widget.onPressed, tooltip: widget.tooltip, icon: widget.icon),
    ),
  );
}
