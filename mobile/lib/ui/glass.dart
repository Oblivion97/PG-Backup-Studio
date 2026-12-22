/// The glass look: a lens that bends what is behind it, a rim and a glint that face
/// the light, and soft colour behind it all. Without Impeller the lens becomes frosted glass.
library;

import 'dart:async';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import 'kit.dart';
import 'liquid.dart';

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

  /// The strongest part of the reflection that runs across all glass. White would not show on white cards.
  static Color sheen(bool dark, [double by = 1]) => (dark ? Colors.white : const Color(0xff3f5fe6)).withValues(alpha: (dark ? .085 : .065) * by);
  static const night = [Color(0xff3b4df5), Color(0xff7a33d6), Color(0xff0a6cff), Color(0xff0e9f8f)];
  static List<Color> get colours => C.now.isDark ? night : const [Color(0xff8fa2ff), Color(0xffe3a8ff), Color(0xff7fd4ff), Color(0xff9beed6)];
}

/// Where the light comes from, 0..1 across the screen. It follows how the phone is tilted, on a spring:
/// the sensor only says where to go, and every frame moves the light a little.
class GlassLight extends ValueNotifier<Offset> {
  GlassLight._() : super(home);
  static final now = GlassLight._();
  static const home = Offset(.36, .24);
  static const _channel = EventChannel('pgbs/tilt');
  static StreamSubscription<Object?>? _tilt;

  /// Set by main(): there is a phone to ask.
  static bool live = false;

  /// Smaller movements are noise of a phone that lies still; the glass can rest.
  static const still = .006;

  static void follow(bool on) {
    if (!on || !live) {
      _tilt?.cancel();
      _tilt = null;
      now._usual = null;
    } else {
      _tilt ??= _channel.receiveBroadcastStream().listen((e) {
        if (e case [final double side, final double raised]) now.tilt(side, raised);
      }, onError: (_) {});
    }
  }

  Offset _to = home, _speed = Offset.zero;

  /// How far the top of the phone is usually raised. People hold it flat or upright, so the light goes
  /// by the difference, and this follows slowly.
  double? _usual;
  late final Ticker _ticker = Ticker(_step);
  Duration _last = Duration.zero;

  /// [side]: how far the right edge hangs down. [raised]: how far the top is up. In radians.
  void tilt(double side, double raised) {
    if (SchedulerBinding.instance.platformDispatcher.accessibilityFeatures.disableAnimations) return;
    var usual = _usual ?? raised;
    usual += (raised - usual) * .006;
    // Turned much further: go along at once, so tilting back shows directly.
    _usual = usual = usual.clamp(raised - .5, raised + .5);
    _to = Offset((home.dx + side / .8).clamp(-.25, 1.25), (home.dy - (raised - usual) / .7).clamp(-.35, 1.0));
    if (!_ticker.isActive && (_to - value).distance > still) {
      _last = Duration.zero;
      _ticker.start();
    }
  }

  void _step(Duration at) {
    final dt = min((at - _last).inMicroseconds / 1e6, 1 / 30);
    _last = at;
    if (dt <= 0) return;
    // A little less damping than needed to stop dead: it runs on and settles, like a drop.
    _speed += ((_to - value) * 110 - _speed * 14.5) * dt;
    value += _speed * dt;
    if ((_to - value).distance < .001 && _speed.distance < .01) {
      _speed = Offset.zero;
      _ticker.stop();
    }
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
      child: Gloss(
        shape: shape,
        child: ClipRRect(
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

/// The light on a piece of glass. All of them share one light and one reflection, which runs across the
/// screen from piece to piece when the phone tilts, the page scrolls or a sheet rises.
class Gloss extends StatelessWidget {
  const Gloss({super.key, required this.child, required this.shape, this.dark, this.strength = 1, this.sheen = 1, this.moves});
  final Widget child;
  final BorderRadius shape;
  final bool? dark;
  final double strength;

  /// Weaker on strong colours, where white text needs its contrast.
  final double sheen;

  /// Anything else that carries this piece along.
  final Listenable? moves;

  @override
  Widget build(BuildContext context) {
    if (!Glass.on) return child;
    final route = ModalRoute.of(context)?.animation, scroll = Scrollable.maybeOf(context)?.position;
    return Stack(
      fit: StackFit.passthrough,
      children: [
        child,
        // On its own layer: only the light is painted again, not what lies under it.
        Positioned.fill(
          child: IgnorePointer(
            child: RepaintBoundary(
              child: CustomPaint(painter: _Shine(shape, MediaQuery.sizeOf(context), context, dark ?? C.now.isDark, strength, sheen, Listenable.merge([GlassLight.now, route, scroll, moves]))),
            ),
          ),
        ),
      ],
    );
  }
}

/// Two bright arcs on opposite edges that face the light, a glint, and the shared reflection.
class _Shine extends CustomPainter {
  const _Shine(this.shape, this.screen, this.context, this.dark, this.strength, this.sheen, Listenable moves) : super(repaint: moves);
  final BorderRadius shape;
  final Size screen;
  final BuildContext context;
  final bool dark;
  final double strength, sheen;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final box = context.mounted ? context.findRenderObject() : null;
    final at = box is RenderBox && box.attached && box.hasSize ? box.localToGlobal(Offset.zero) : Offset.zero;
    final sun = GlassLight.now.value, light = Offset(sun.dx * screen.width, sun.dy * screen.height) - at;
    final area = Offset.zero & size, whole = shape.toRRect(area), rim = whole.deflate(.6);
    Color white(double a) => Colors.white.withValues(alpha: a);

    // Slanted bands in the coordinates of the screen, so neighbours show parts of the same one.
    final long = screen.shortestSide * 1.35, start = Offset((sun.dx * 1.1 + sun.dy * .7 - .55) * long, 0) - at;
    Color band(double a) => Glass.sheen(dark, a * sheen);
    canvas.drawRRect(
      whole,
      Paint()
        ..shader = ui.Gradient.linear(
          start,
          start + Offset(long * .94, long * .34),
          [band(0), band(0), band(1), band(.35), band(.6), band(0), band(0)],
          const [0, .26, .45, .52, .56, .70, 1],
          TileMode.repeated,
        ),
    );
    canvas.drawRRect(whole, Paint()..shader = ui.Gradient.radial(light, max(size.width, size.height) * .75, [white((dark ? .09 : .10) * sheen), white(0)]));

    final to = light - size.center(Offset.zero);
    final pen = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2;
    canvas.drawRRect(rim, pen..color = dark ? white(.14 * strength) : const Color(0x24283860));
    canvas.drawRRect(
      rim,
      pen
        ..color = Colors.white
        ..shader = SweepGradient(
          colors: [
            for (final a in dark ? const [.62, 0.0, 0.0, .32, 0.0, 0.0, .62] : const [.95, 0.0, 0.0, .5, 0.0, 0.0, .95]) white(a * strength),
          ],
          stops: const [0, .14, .36, .5, .64, .86, 1],
          transform: GradientRotation(atan2(to.dy, to.dx)),
        ).createShader(area),
    );
  }

  @override
  bool shouldRepaint(_Shine o) => true;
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

/// Soft colour for the glass to bend. It lies deeper than the glass: it shifts a little against the light.
class Aurora extends StatelessWidget {
  const Aurora({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => !Glass.on || C.bg == Colors.black
      ? child
      : Stack(
          fit: StackFit.expand,
          children: [
            ClipRect(
              child: ValueListenableBuilder(
                valueListenable: GlassLight.now,
                builder: (_, at, sky) => Transform.translate(
                  offset: (GlassLight.home - at) * 18,
                  child: Transform.scale(scale: 1.09, child: sky),
                ),
                child: RepaintBoundary(child: CustomPaint(painter: _Sky(C.bg, Glass.colours, Glass.aurora))),
              ),
            ),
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
          Rise(sheet: false, child: dialog),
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

/// Goes to [to] on a spring, and keeps its speed when that changes on the way.
class SpringTo extends StatefulWidget {
  const SpringTo(this.to, {super.key, required this.builder, this.stiffness = 340, this.damping = .6, this.push = 0, this.child});
  final double to, stiffness, damping;

  /// The speed it starts with, so that a short tap shows too.
  final double push;
  final Widget Function(BuildContext context, Animation<double> at, Widget? child) builder;
  final Widget? child;
  @override
  State<SpringTo> createState() => _SpringToState();
}

class _SpringToState extends State<SpringTo> with SingleTickerProviderStateMixin {
  late final AnimationController _at;

  @override
  void initState() {
    super.initState();
    _at = AnimationController.unbounded(vsync: this, value: widget.to);
  }

  @override
  void didUpdateWidget(SpringTo old) {
    super.didUpdateWidget(old);
    if (old.to == widget.to) return;
    if (!Glass.on || MediaQuery.disableAnimationsOf(context)) {
      _at.value = widget.to;
      return;
    }
    _at.animateWith(
      SpringSimulation(SpringDescription.withDampingRatio(mass: 1, stiffness: widget.stiffness, ratio: widget.damping), _at.value, widget.to, _at.velocity + widget.push, snapToEnd: true)
        ..tolerance = const Tolerance(distance: .0005, velocity: .005),
    );
  }

  @override
  void dispose() {
    _at.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _at, widget.child);
}

/// Swells under the finger and wobbles back, like a drop.
class Swell extends StatelessWidget {
  const Swell(this.pressed, {super.key, required this.child, this.by = 1.05});
  final bool pressed;
  final double by;
  final Widget child;

  @override
  Widget build(BuildContext context) => SpringTo(
    pressed && Glass.on ? by : 1,
    stiffness: pressed ? 260 : 420,
    damping: pressed ? .72 : .38,
    push: pressed ? (by - 1) * 9 : 0,
    builder: (_, at, child) => ScaleTransition(scale: at, child: child),
    child: child,
  );
}

/// Tells its child when it is held down, and swells meanwhile.
class Pressable extends StatefulWidget {
  const Pressable({super.key, required this.builder, this.by = 1.05});
  final double by;
  final Widget Function(ValueChanged<bool> down) builder;
  @override
  State<Pressable> createState() => _PressableState();
}

class _PressableState extends State<Pressable> {
  bool _down = false;
  @override
  Widget build(BuildContext context) => Swell(_down, by: widget.by, child: widget.builder((v) => mounted ? setState(() => _down = v) : null));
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
    return Gloss(
      shape: r,
      strength: .85,
      sheen: color == null ? 1 : .6,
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
