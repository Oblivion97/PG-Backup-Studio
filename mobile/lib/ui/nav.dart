/// The bar with the five tabs: glass, with a drop of light that springs to the tab in use.
library;

import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';

import '../app.dart';
import 'glass.dart';
import 'icons.dart';
import 'kit.dart';

const _tabs = [(Nav.query, 'Query', Ic.query), (Nav.tables, 'Tables', Ic.tables), (Nav.saved, 'Saved', Ic.saved), (Nav.servers, 'Servers', Ic.servers), (Nav.settings, 'Settings', Ic.settings)];

class NavBar extends StatefulWidget {
  const NavBar(this.app, {super.key, this.side = false});
  final AppState app;

  /// Along the side, when the phone lies on its side.
  final bool side;

  static const height = 64.0, _gap = 10.0;

  /// The room that a page leaves free at its end, so that nothing stays hidden behind the bar.
  static double room(BuildContext context) => height + 2 * _gap + MediaQuery.paddingOf(context).bottom;

  @override
  State<NavBar> createState() => _NavBarState();
}

class _NavBarState extends State<NavBar> with TickerProviderStateMixin {
  int get now => _tabs.indexWhere((t) => t.$1 == widget.app.nav);
  late final AnimationController _place;
  late int _shown;
  bool _dragging = false;

  @override
  void initState() {
    super.initState();
    // Not on first use: by then another tab may be open.
    _shown = now;
    _place = AnimationController.unbounded(vsync: this, value: now.toDouble());
  }

  void _pick(int i) => widget.app.update(() => widget.app.nav = _tabs[i].$1);

  void _spring() {
    if (MediaQuery.disableAnimationsOf(context)) {
      _place.value = now.toDouble();
    } else {
      _place.animateWith(
        SpringSimulation(SpringDescription.withDampingRatio(mass: 1, stiffness: 340, ratio: .66), _place.value, now.toDouble(), _place.velocity)
          ..tolerance = const Tolerance(distance: .002, velocity: .01),
      );
    }
  }

  @override
  void didUpdateWidget(NavBar old) {
    super.didUpdateWidget(old);
    if (_shown != now && !_dragging) {
      _shown = now;
      _spring();
    }
  }

  @override
  void dispose() {
    _place.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final app = widget.app, side = widget.side;
    Widget tab(int i) {
      final (n, label, icon) = _tabs[i];
      final (Color, String)? sign = switch (n) {
        Nav.query when app.pending => (C.amber, 'changes not committed'),
        Nav.servers when app.server != null => (C.green, 'connected'),
        _ => null,
      };
      return Semantics(
        selected: i == now,
        button: true,
        label: sign?.$2,
        child: InkWell(
          onTap: () => _pick(i),
          splashFactory: Glass.on ? NoSplash.splashFactory : null,
          highlightColor: Glass.on ? Colors.transparent : null,
          child: AnimatedBuilder(
            animation: _place,
            builder: (_, _) {
              final near = (1 - (_place.value - i).abs()).clamp(0.0, 1.0), color = Color.lerp(C.dim, C.link, near)!;
              return Center(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Transform.scale(
                          scale: 1 + .08 * near,
                          child: CustomPaint(
                            size: const Size.square(26),
                            painter: IconPainter(icon, color, on: near, tint: .3 * near, sign: sign?.$1),
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          label,
                          maxLines: 1,
                          // The five share one row, so they grow only a little with large text.
                          textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.15),
                          style: TextStyle(fontSize: 13, height: 1.15, fontWeight: FontWeight.w600, color: color),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      );
    }

    final bar = LayoutBuilder(
      builder: (context, box) {
        final step = (side ? box.maxHeight : box.maxWidth) / _tabs.length;
        double under(Offset p) => ((side ? p.dy : p.dx) / step - .5).clamp(0, _tabs.length - 1).toDouble();
        void slide(Offset p) {
          _dragging = true;
          _place.value = under(p);
        }

        void drop() {
          if (!_dragging) return;
          _dragging = false;
          final i = _place.value.round();
          if (i == now) {
            _spring();
          } else {
            _pick(i);
          }
        }

        return GestureDetector(
          onHorizontalDragUpdate: side ? null : (d) => slide(d.localPosition),
          onHorizontalDragEnd: side ? null : (_) => drop(),
          onHorizontalDragCancel: side ? null : drop,
          child: Stack(
            children: [
              AnimatedBuilder(
                animation: _place,
                builder: (_, _) {
                  // Longer along its way while it is fast, and a little thinner.
                  final long = (_place.velocity.abs() * .012).clamp(0.0, .22), at = _place.value * step;
                  final w = side ? box.maxWidth : step, h = side ? step : box.maxHeight;
                  return Positioned(
                    left: side ? 0 : at,
                    top: side ? at : 0,
                    width: w,
                    height: h,
                    child: Transform.scale(
                      scaleX: side ? 1 - long * .5 : 1 + long,
                      scaleY: side ? 1 + long : 1 - long * .5,
                      child: Gloss(
                        shape: BorderRadius.circular(min(27, min(w, h) / 2)),
                        strength: .8,
                        moves: _place,
                        child: CustomPaint(painter: _Drop(C.now.isDark, C.link)),
                      ),
                    ),
                  );
                },
              ),
              Flex(
                direction: side ? Axis.vertical : Axis.horizontal,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [for (var i = 0; i < _tabs.length; i++) Expanded(child: tab(i))],
              ),
            ],
          ),
        );
      },
    );
    final pane = GlassPane(
      tint: C.panel.withValues(alpha: C.now.isDark ? .62 : .58),
      radius: side ? 24 : NavBar.height / 2,
      child: Material(
        type: MaterialType.transparency,
        child: Padding(padding: const EdgeInsets.all(5), child: bar),
      ),
    );
    return SafeArea(
      top: side,
      right: false,
      left: side,
      child: Padding(
        padding: side ? const EdgeInsets.fromLTRB(8, 6, 4, 6) : const EdgeInsets.fromLTRB(12, 0, 12, NavBar._gap),
        child: SizedBox(width: side ? 74 : null, height: side ? null : NavBar.height, child: pane),
      ),
    );
  }
}

class _Drop extends CustomPainter {
  const _Drop(this.dark, this.color);
  final bool dark;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final shape = BorderRadius.circular(min(27, size.shortestSide / 2));
    canvas.drawRRect(shape.toRRect(Offset.zero & size), Paint()..color = dark ? Color.alphaBlend(color.withValues(alpha: .10), const Color(0x1affffff)) : const Color(0x99ffffff));
  }

  @override
  bool shouldRepaint(_Drop o) => o.dark != dark || o.color != color;
}
