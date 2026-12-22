/// The glass look: a lens that bends what is behind it, a rim and a glint that face
/// the light, and soft colour behind it all. Without Impeller the lens becomes frosted glass.
library;

import 'dart:async';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';

import 'kit.dart';

abstract final class Glass {
  /// The setting. Every widget is rebuilt when it changes.
  static bool on = true;
  static ui.FragmentProgram? _program;

  static Future<void> load() async {
    if (!ui.ImageFilter.isShaderFilterSupported) return;
    try {
      _program = await ui.FragmentProgram.fromAsset('shaders/lens.frag');
    } catch (_) {
      // Frosted glass instead.
    }
  }

  static double round(double glass, double plain) => on ? glass : plain;

  /// How strongly the colours behind the pages show; text over them stays readable.
  static double get aurora => C.now.isDark ? .30 : .34;
  static double get card => .62;
  static const night = [Color(0xff3b4df5), Color(0xff7a33d6), Color(0xff0a6cff), Color(0xff0e9f8f)];
  static List<Color> get colours => C.now.isDark ? night : const [Color(0xff8fa2ff), Color(0xffe3a8ff), Color(0xff7fd4ff), Color(0xff9beed6)];
}

/// Where the light comes from, 0..1 across the screen. It follows how the phone is tilted.
class GlassLight extends ValueNotifier<Offset> {
  GlassLight._() : super(const Offset(.3, .15));
  static final now = GlassLight._();
  static const _channel = EventChannel('pgbs/tilt');
  static StreamSubscription<Object?>? _tilt;

  /// Set by main(): there is a phone to ask.
  static bool live = false;

  /// Smaller movements are noise of a phone that lies still; the glass can rest.
  static const still = .015;

  static void follow(bool on) {
    if (!on || !live) {
      _tilt?.cancel();
      _tilt = null;
    } else {
      _tilt ??= _channel.receiveBroadcastStream().listen((e) {
        if (e case [final double pitch, final double roll]) now.tilt(pitch, roll);
      }, onError: (_) {});
    }
  }

  void tilt(double pitch, double roll) {
    final to = Offset((.5 + .5 * roll / .6).clamp(0, 1), (.35 + .5 * pitch / .6).clamp(0, 1)), d = to - value;
    if (!WidgetsBinding.instance.platformDispatcher.accessibilityFeatures.disableAnimations && (d.dx.abs() >= still || d.dy.abs() >= still)) value += d * .18;
  }
}

/// A piece of glass over whatever was painted before it.
class GlassPane extends StatelessWidget {
  const GlassPane({super.key, required this.child, required this.tint, this.radius = 28, this.sheet = false, this.blur = 4, this.shadow = 14});
  final Widget child;

  /// Partly transparent. Without glass it is painted solid.
  final Color tint;
  final double radius, blur, shadow;

  /// Stands on the bottom edge of the screen: only its top is round and bends light.
  final bool sheet;

  @override
  Widget build(BuildContext context) {
    final shape = sheet ? BorderRadius.vertical(top: Radius.circular(radius)) : BorderRadius.circular(radius);
    if (!Glass.on) {
      return DecoratedBox(
        decoration: BoxDecoration(
          color: tint.withAlpha(255),
          borderRadius: shape,
          border: Border.all(color: C.line2),
        ),
        child: ClipRRect(borderRadius: shape, child: child),
      );
    }
    return CustomPaint(
      painter: _Shadow(shape, C.now.isDark ? const Color(0x99000000) : const Color(0x3328386e), shadow),
      child: Stack(
        fit: StackFit.passthrough,
        children: [
          ClipRRect(
            borderRadius: shape,
            child: _Lens(
              route: ModalRoute.of(context),
              radius: radius,
              sheet: sheet,
              blur: blur,
              dpr: MediaQuery.devicePixelRatioOf(context),
              dark: C.now.isDark,
              child: ColoredBox(color: tint, child: child),
            ),
          ),
          // On its own layer: only the light is painted again when the phone tilts.
          Positioned.fill(
            child: IgnorePointer(
              child: RepaintBoundary(child: CustomPaint(painter: _Rim(shape, MediaQuery.sizeOf(context), context))),
            ),
          ),
        ],
      ),
    );
  }
}

class _Lens extends SingleChildRenderObjectWidget {
  const _Lens({required this.route, required this.radius, required this.sheet, required this.blur, required this.dpr, required this.dark, super.child});
  final double radius, blur, dpr;
  final bool sheet, dark;

  /// The glass moves with its page while that comes or goes.
  final ModalRoute<Object?>? route;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderLens(this);
  @override
  void updateRenderObject(BuildContext context, _RenderLens renderObject) => renderObject.look = this;
}

class _RenderLens extends RenderProxyBox {
  _RenderLens(this._look);
  _Lens _look;
  set look(_Lens v) {
    final o = _look;
    if (attached && o.route != v.route) _listen(false);
    _look = v;
    if (attached && o.route != v.route) _listen(true);
    if (o.radius == v.radius && o.sheet == v.sheet && o.blur == v.blur && o.dpr == v.dpr && o.dark == v.dark) return;
    _made = null;
    markNeedsPaint();
  }

  /// The place on the screen that [_filter] was made for.
  Rect? _made;
  ui.ImageFilter? _filter;

  void _listen(bool on) {
    for (final a in [_look.route?.animation, _look.route?.secondaryAnimation]) {
      on ? a?.addListener(markNeedsPaint) : a?.removeListener(markNeedsPaint);
    }
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _listen(true);
  }

  @override
  void detach() {
    _listen(false);
    super.detach();
  }

  @override
  bool get alwaysNeedsCompositing => true;

  @override
  void paint(PaintingContext context, Offset offset) {
    final at = localToGlobal(Offset.zero) & size;
    if (at != _made) {
      _made = at;
      _filter = _make(at);
    }
    // Two layers, first bent and then blurred: Impeller draws nothing for a shader composed with a blur.
    if (_filter != null) context.pushLayer((_bent.layer ??= BackdropFilterLayer())..filter = _filter, (_, _) {}, offset);
    layer = (layer as BackdropFilterLayer? ?? BackdropFilterLayer())..filter = _blur;
    context.pushLayer(layer!, super.paint, offset);
  }

  final _bent = LayerHandle<BackdropFilterLayer>();

  @override
  void dispose() {
    _bent.layer = null;
    super.dispose();
  }

  ui.ImageFilter get _blur {
    final s = _look.blur * (Glass._program == null ? 2.5 : 1);
    return ui.ImageFilter.blur(sigmaX: s, sigmaY: s, tileMode: TileMode.clamp);
  }

  /// The lens; null where shaders cannot be used.
  ui.ImageFilter? _make(Rect at) {
    final program = Glass._program, k = _look.dpr;
    if (program == null) return null;
    // Small panes bend less, so what lies on them stays calm.
    final band = min(16.0, at.shortestSide * .26), strength = min(18.0, 3 + band * .8);
    // The lower edge of a sheet lies outside the screen, where it bends nothing.
    final height = at.height + (_look.sheet ? _look.radius + band : 0);
    final s = program.fragmentShader();
    for (final (i, v) in [
      0.0, 0.0, // set by the engine
      at.left * k, at.top * k, at.width * k, height * k,
      min(_look.radius, min(at.width, height) / 2) * k, band * k, strength * k,
      .022, _look.dark ? 1.4 : 1.6, _look.dark ? .95 : 1.03,
    ].indexed) {
      s.setFloat(i, v);
    }
    return ui.ImageFilter.shader(s);
  }
}

/// Outside the glass only: under it, a shadow would show through.
class _Shadow extends CustomPainter {
  const _Shadow(this.shape, this.color, this.size);
  final BorderRadius shape;
  final Color color;
  final double size;

  @override
  void paint(Canvas canvas, Size s) {
    if (size == 0) return;
    final r = shape.toRRect(Offset.zero & s);
    canvas.save();
    canvas.clipPath(
      Path()
        ..fillType = PathFillType.evenOdd
        ..addRect((Offset.zero & s).inflate(size * 4))
        ..addRRect(r),
    );
    canvas.drawRRect(
      r.shift(Offset(0, size * .4)),
      Paint()
        ..color = color
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, size * .8),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_Shadow o) => o.shape != shape || o.color != color || o.size != size;
}

/// Two bright arcs on opposite edges and a faint glint, turned towards the light.
class _Rim extends CustomPainter {
  _Rim(this.shape, this.screen, this.context) : dark = C.now.isDark, super(repaint: GlassLight.now);
  final BorderRadius shape;
  final Size screen;
  final BuildContext context;
  final bool dark;

  @override
  void paint(Canvas canvas, Size size) {
    final box = context.mounted ? context.findRenderObject() : null;
    final at = box is RenderBox && box.attached && box.hasSize ? box.localToGlobal(Offset.zero) : Offset.zero;
    paintShine(canvas, size, shape, Offset(GlassLight.now.value.dx * screen.width, GlassLight.now.value.dy * screen.height) - at, dark);
  }

  @override
  bool shouldRepaint(_Rim o) => o.shape != shape || o.screen != screen || o.dark != dark;
}

void paintShine(Canvas canvas, Size size, BorderRadius shape, Offset light, bool dark, {double strength = 1, double? glint}) {
  final area = Offset.zero & size, rim = shape.toRRect(area).deflate(.6);
  Color white(double a) => Colors.white.withValues(alpha: a * strength);
  canvas.drawRRect(
    shape.toRRect(area),
    Paint()..shader = ui.Gradient.radial(light, max(size.width, size.height) * .75, [Colors.white.withValues(alpha: (dark ? .09 : .30) * (glint ?? strength)), white(0)]),
  );
  final to = light - size.center(Offset.zero);
  final pen = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = 1.2;
  canvas.drawRRect(rim, pen..color = dark ? white(.14) : const Color(0x24283860));
  canvas.drawRRect(
    rim,
    pen
      ..color = Colors.white
      ..shader = SweepGradient(
        colors: [white(dark ? .55 : .95), white(0), white(0), white(dark ? .28 : .5), white(0), white(0), white(dark ? .55 : .95)],
        stops: const [0, .14, .36, .5, .64, .86, 1],
        transform: GradientRotation(atan2(to.dy, to.dx)),
      ).createShader(area),
  );
}

/// The colour that [Aurora] shows at [at], for the tests that check that text on it can be read.
@visibleForTesting
Color skyAt(Offset at, Size size) {
  var c = C.bg;
  for (final (i, (x, y, r)) in _Sky._blobs.indexed) {
    final far = (at - Offset(size.width * x, size.height * y)).distance / (_Sky._long(size) * r);
    if (far < 1) c = Color.alphaBlend(Glass.colours[i].withValues(alpha: Glass.aurora * (1 - far)), c);
  }
  return c;
}

/// Soft colour for the glass to bend. It never moves, so nothing has to be drawn again.
class Aurora extends StatelessWidget {
  const Aurora({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => !Glass.on || C.bg == Colors.black
      ? child
      : Stack(
          fit: StackFit.expand,
          children: [
            RepaintBoundary(child: CustomPaint(painter: _Sky(C.bg, Glass.colours, Glass.aurora))),
            child,
          ],
        );
}

/// The dark sky of the splash screen, whatever the theme is.
class NightSky extends StatelessWidget {
  const NightSky({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    // It starts as plain as the screen Android shows first.
    tween: Tween(begin: 0, end: Glass.on && C.bg != Colors.black ? .3 : 0),
    duration: const Duration(milliseconds: 500),
    builder: (_, v, child) => CustomPaint(painter: _Sky(Palette.dark.bg, Glass.night, v), child: child),
    child: child,
  );
}

/// A dialog that Flutter draws itself, over a blurred page. Its own colour comes from [theme].
Widget glassDialog(Widget dialog) => !Glass.on
    ? dialog
    : Stack(
        children: [
          Positioned.fill(
            child: IgnorePointer(
              child: BackdropFilter(
                filter: ui.ImageFilter.blur(sigmaX: 9, sigmaY: 9, tileMode: TileMode.clamp),
                child: const SizedBox.expand(),
              ),
            ),
          ),
          dialog,
        ],
      );

class _Sky extends CustomPainter {
  const _Sky(this.bg, this.colours, this.alpha);
  final Color bg;
  final List<Color> colours;
  final double alpha;

  static const _blobs = [(.10, .12, .85), (1.0, .42, .75), (.15, .95, .90), (.85, .80, .55)];
  static double _long(Size size) => max(size.width, size.height * .5);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawColor(bg, BlendMode.src);
    final long = _long(size);
    for (final (i, (x, y, r)) in _blobs.indexed) {
      final at = Offset(size.width * x, size.height * y), c = colours[i];
      canvas.drawCircle(at, long * r, Paint()..shader = ui.Gradient.radial(at, long * r, [c.withValues(alpha: alpha), c.withValues(alpha: 0)]));
    }
  }

  @override
  bool shouldRepaint(_Sky o) => o.bg != bg || o.alpha != alpha || o.colours != colours;
}

/// Swells a little under the finger and springs back.
class Swell extends StatelessWidget {
  const Swell(this.pressed, {super.key, required this.child, this.by = 1.035});
  final bool pressed;
  final double by;
  final Widget child;

  @override
  Widget build(BuildContext context) => !Glass.on || MediaQuery.disableAnimationsOf(context)
      ? child
      : AnimatedScale(
          scale: pressed ? by : 1,
          duration: Duration(milliseconds: pressed ? 120 : 420),
          curve: pressed ? Curves.easeOut : Curves.elasticOut,
          child: child,
        );
}

/// Tells its child when it is held down, and swells meanwhile.
class Pressable extends StatefulWidget {
  const Pressable({super.key, required this.builder});
  final Widget Function(ValueChanged<bool> down) builder;
  @override
  State<Pressable> createState() => _PressableState();
}

class _PressableState extends State<Pressable> {
  bool _down = false;
  @override
  Widget build(BuildContext context) => Swell(_down, child: widget.builder((v) => mounted ? setState(() => _down = v) : null));
}

/// The rim and glint under a light that stays still: for the many small things, which cost nothing this way.
class Shine extends CustomPainter {
  const Shine(this.shape, this.dark, {this.strength = 1, this.glint});
  final BorderRadius shape;
  final bool dark;
  final double strength;

  /// Weaker on strong colours, where white text needs its contrast.
  final double? glint;

  @override
  void paint(Canvas canvas, Size size) => paintShine(canvas, size, shape, Offset(size.width * .2, -size.height * .6), dark, strength: strength, glint: glint);

  @override
  bool shouldRepaint(Shine o) => o.shape != shape || o.dark != dark || o.strength != strength || o.glint != glint;
}

/// A card: tinted like glass, but it bends nothing, so a list can hold hundreds.
class Frost extends StatelessWidget {
  const Frost({super.key, required this.child, this.color, this.radius = 20});
  final Widget child;
  final Color? color;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final r = BorderRadius.circular(Glass.round(radius, 8));
    return CustomPaint(
      foregroundPainter: Glass.on ? Shine(r, C.now.isDark, strength: .8, glint: color == null ? null : .2) : null,
      child: Material(
        color: Glass.on ? color ?? C.panel.withValues(alpha: Glass.card) : (color ?? C.panel).withAlpha(255),
        borderRadius: r,
        clipBehavior: Clip.antiAlias,
        child: child,
      ),
    );
  }
}

/// The rim around a page that Flutter draws itself, as a border.
BorderSide get glassEdge => BorderSide(color: C.now.isDark ? const Color(0x38ffffff) : const Color(0x24283860), width: 1.2);
