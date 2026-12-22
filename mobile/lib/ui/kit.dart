/// Colours and small parts shared by every screen, from the "IDE style" design.
library;

import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/store.dart';
import 'glass.dart';
import 'icons.dart';
import 'liquid.dart';

/// The colours of one theme.
class Palette {
  const Palette({
    required this.isDark,
    required this.bg,
    required this.panel,
    required this.line,
    required this.line2,
    required this.button,
    required this.picked,
    required this.text,
    required this.dim,
    required this.faint,
    required this.link,
    required this.blue,
    required this.soft,
    required this.softText,
    required this.field,
    required this.redBg,
    required this.redText,
    required this.redSoft,
    required this.red,
    required this.error,
    required this.greenBg,
    required this.green,
    required this.amberBg,
    required this.amber,
    required this.txBg,
    required this.commit,
    required this.idea,
    required this.ideaBg,
    required this.current,
    required this.keyword,
    required this.string,
    required this.number,
    required this.function,
    required this.column,
    required this.production,
    required this.staging,
    required this.development,
    required this.ideaLabel,
    required this.changed,
    required this.note,
  });
  final bool isDark;
  final Color bg,
      panel,
      line,
      line2,
      button,
      picked,
      text,
      dim,
      faint,
      link,
      blue,
      soft,
      softText,
      field,
      redBg,
      redText,
      redSoft,
      red,
      error,
      greenBg,
      green,
      amberBg,
      amber,
      txBg,
      commit,
      idea,
      ideaBg,
      current,
      keyword,
      string,
      number,
      function,
      column,
      production,
      staging,
      development,
      ideaLabel,
      changed,
      note;

  static const dark = Palette(
    isDark: true,
    bg: Color(0xff1c1e22),
    panel: Color(0xff262930),
    line: Color(0xff363a42),
    line2: Color(0xff454a55),
    button: Color(0xff343942),
    picked: Color(0xff4a505c),
    text: Color(0xffdfe2e7),
    dim: Color(0xffa9afba),
    faint: Color(0xff949ba7),
    link: Color(0xff82b3fa),
    blue: Color(0xff2d6bdb),
    soft: Color(0xff273b5e),
    softText: Color(0xffb4d0fc),
    field: Color(0xff626975),
    redBg: Color(0xff4b282b),
    redText: Color(0xfff5a3a3),
    redSoft: Color(0xfff7bcbc),
    red: Color(0xffb2383d),
    error: Color(0xfff59a9a),
    greenBg: Color(0xff21402d),
    green: Color(0xff8bd3a0),
    amberBg: Color(0xff51431c),
    amber: Color(0xffe8c274),
    txBg: Color(0xff3b3321),
    commit: Color(0xff8a5a14),
    idea: Color(0xff2b4470),
    ideaBg: Color(0xff2f333a),
    current: Color(0xff282c33),
    keyword: Color(0xffdd9a72),
    string: Color(0xff85bd85),
    number: Color(0xff5cbcc8),
    function: Color(0xff78b5f7),
    column: Color(0xffc9a4e6),
    production: Color(0xff5a2528),
    staging: Color(0xff51401a),
    development: Color(0xff234a31),
    ideaLabel: Color(0xffbcc2cd),
    changed: Color(0xfff2d594),
    note: Color(0xff454a55),
  );

  static const light = Palette(
    isDark: false,
    bg: Color(0xffffffff),
    panel: Color(0xfff2f3f5),
    line: Color(0xffdfe1e5),
    line2: Color(0xffc4c8d0),
    button: Color(0xffe3e5ea),
    picked: Color(0xffffffff),
    text: Color(0xff1f2329),
    dim: Color(0xff535965),
    faint: Color(0xff636a76),
    link: Color(0xff1f5fc4),
    blue: Color(0xff2d6bdb),
    soft: Color(0xffdce8fd),
    softText: Color(0xff1b4c9e),
    field: Color(0xff848b98),
    redBg: Color(0xfffbe3e4),
    redText: Color(0xffa12329),
    redSoft: Color(0xff8a1f25),
    red: Color(0xffb2383d),
    error: Color(0xffb3262d),
    greenBg: Color(0xffdff2e5),
    green: Color(0xff1e6b3d),
    amberBg: Color(0xfffbeccb),
    amber: Color(0xff775200),
    txBg: Color(0xfffdf3dc),
    commit: Color(0xff8a5a14),
    idea: Color(0xffdce8fd),
    ideaBg: Color(0xffeceef2),
    current: Color(0xfff1f5fb),
    keyword: Color(0xff9a4a12),
    string: Color(0xff2b6e35),
    number: Color(0xff0f6977),
    function: Color(0xff1f5fb0),
    column: Color(0xff7b3fa8),
    production: Color(0xff9c3238),
    staging: Color(0xff77570f),
    development: Color(0xff2a6641),
    ideaLabel: Color(0xff49505c),
    changed: Color(0xff6b4a00),
    note: Color(0xff3a3f4a),
  );

  /// True black saves power on OLED screens.
  static const black = Palette(
    isDark: true,
    bg: Color(0xff000000),
    panel: Color(0xff121417),
    line: Color(0xff2a2d33),
    line2: Color(0xff454a55),
    button: Color(0xff24272d),
    picked: Color(0xff434955),
    text: Color(0xffdfe2e7),
    dim: Color(0xffa9afba),
    faint: Color(0xff949ba7),
    link: Color(0xff82b3fa),
    blue: Color(0xff2d6bdb),
    soft: Color(0xff1c2f52),
    softText: Color(0xffb4d0fc),
    field: Color(0xff626975),
    redBg: Color(0xff4b282b),
    redText: Color(0xfff5a3a3),
    redSoft: Color(0xfff7bcbc),
    red: Color(0xffb2383d),
    error: Color(0xfff59a9a),
    greenBg: Color(0xff21402d),
    green: Color(0xff8bd3a0),
    amberBg: Color(0xff51431c),
    amber: Color(0xffe8c274),
    txBg: Color(0xff2a2415),
    commit: Color(0xff8a5a14),
    idea: Color(0xff2b4470),
    ideaBg: Color(0xff1b1e23),
    current: Color(0xff15181c),
    keyword: Color(0xffdd9a72),
    string: Color(0xff85bd85),
    number: Color(0xff5cbcc8),
    function: Color(0xff78b5f7),
    column: Color(0xffc9a4e6),
    production: Color(0xff5a2528),
    staging: Color(0xff51401a),
    development: Color(0xff234a31),
    ideaLabel: Color(0xffbcc2cd),
    changed: Color(0xfff2d594),
    note: Color(0xff454a55),
  );
}

/// The colours in use. [StudioApp] sets [now] and rebuilds every widget, so none of these may be kept in a constant.
abstract final class C {
  static Palette now = Palette.dark;
  static Color get bg => now.bg;
  static Color get panel => now.panel;
  static Color get line => now.line;
  static Color get line2 => now.line2;
  static Color get button => now.button;
  static Color get picked => now.picked;
  static Color get text => now.text;
  static Color get dim => now.dim;
  static Color get faint => now.faint;
  static Color get link => now.link;
  static Color get blue => now.blue;
  static Color get soft => now.soft;
  static Color get softText => now.softText;
  static Color get field => now.field;
  static Color get redBg => now.redBg;
  static Color get redText => now.redText;
  static Color get redSoft => now.redSoft;
  static Color get red => now.red;
  static Color get error => now.error;
  static Color get greenBg => now.greenBg;
  static Color get green => now.green;
  static Color get amberBg => now.amberBg;
  static Color get amber => now.amber;
  static Color get txBg => now.txBg;
  static Color get commit => now.commit;
  static Color get idea => now.idea;
  static Color get ideaBg => now.ideaBg;
  static Color get current => now.current;
  static Color get keyword => now.keyword;
  static Color get string => now.string;
  static Color get number => now.number;
  static Color get function => now.function;
  static Color get column => now.column;
  static Color get production => now.production;
  static Color get staging => now.staging;
  static Color get development => now.development;
  static Color get ideaLabel => now.ideaLabel;
  static Color get changed => now.changed;
  static Color get note => now.note;
}

/// How large SQL and table cells are shown.
abstract final class Cells {
  static double size = 14;
  static bool compact = false;
  static double get row => (compact ? 34 : 47) + (size - 14) * 1.5;
}

/// Takes the colours and sizes from the settings; true when something changed.
bool applyLook(Store s, Brightness phone) {
  final p = switch (s.look) {
    Look.system => phone == Brightness.dark ? Palette.dark : Palette.light,
    Look.light => Palette.light,
    Look.dark => Palette.dark,
    Look.black => Palette.black,
  };
  final size = s.textSize.toDouble();
  if (C.now == p && Cells.size == size && Cells.compact == s.compact && Glass.on == s.glass) return false;
  C.now = p;
  Cells.size = size;
  Cells.compact = s.compact;
  Glass.on = s.glass;
  GlassLight.follow(s.glass);
  return true;
}

/// Light signs on the phone's own bars for dark colours behind them.
SystemUiOverlayStyle barStyle({required bool dark}) => SystemUiOverlayStyle(
  statusBarColor: Colors.transparent,
  statusBarIconBrightness: dark ? Brightness.light : Brightness.dark,
  statusBarBrightness: dark ? Brightness.dark : Brightness.light,
  systemNavigationBarColor: Colors.transparent,
  systemNavigationBarContrastEnforced: false,
  systemNavigationBarIconBrightness: C.now.isDark ? Brightness.light : Brightness.dark,
);

TextStyle get mono => TextStyle(fontFamily: 'JetBrains Mono', fontSize: 14, height: 1.5, color: C.text);
const bold = TextStyle(fontWeight: FontWeight.w600);
TextStyle get dim14 => TextStyle(fontSize: 14, color: C.dim);

Color envColor(Env e) => switch (e) {
  Env.production => C.production,
  Env.staging => C.staging,
  Env.development => C.development,
};

// Material spaces letters out; the design does not.
const _tight = TextStyle(letterSpacing: 0), _body = TextStyle(letterSpacing: 0, fontSize: 15);

ShapeBorder get _dialog => RoundedRectangleBorder(borderRadius: const BorderRadius.all(Radius.circular(30)), side: Glass.on ? glassEdge : BorderSide.none);
Color get _dialogColor => Glass.on ? C.panel.withValues(alpha: .86) : C.panel;

ThemeData theme() {
  final base = ThemeData(brightness: C.now.isDark ? Brightness.dark : Brightness.light, fontFamily: 'Inter', colorSchemeSeed: C.blue);
  return base.copyWith(
    scaffoldBackgroundColor: C.bg,
    // Glass swells instead.
    splashFactory: Glass.on ? NoSplash.splashFactory : InkSparkle.splashFactory,
    datePickerTheme: DatePickerThemeData(backgroundColor: _dialogColor, surfaceTintColor: Colors.transparent, shape: _dialog),
    timePickerTheme: TimePickerThemeData(backgroundColor: _dialogColor, shape: _dialog),
    textTheme: base.textTheme.apply(bodyColor: C.text, displayColor: C.text).merge(const TextTheme(bodyLarge: _tight, bodyMedium: _body, bodySmall: _tight, labelLarge: _tight, titleMedium: _tight)),
    textSelectionTheme: TextSelectionThemeData(cursorColor: C.text, selectionColor: Color(0x662d6bdb), selectionHandleColor: C.link),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? Colors.white : C.dim),
      trackColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? C.blue : C.button),
      trackOutlineColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? C.blue : C.field),
    ),
    checkboxTheme: CheckboxThemeData(fillColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? C.link : null), checkColor: WidgetStatePropertyAll(C.bg)),
  );
}

/// A phone on its side.
bool lowScreen(BuildContext context) => MediaQuery.sizeOf(context).height < 480;

/// The height the keyboard leaves, counted in normal-size text: large text needs more room. A page inside a Scaffold cannot ask MediaQuery, which hides the keyboard from it.
double roomAboveKeyboard(BuildContext context) {
  final view = View.of(context);
  final scale = MediaQuery.textScalerOf(context).scale(100) / 100;
  return (MediaQuery.sizeOf(context).height - view.viewInsets.bottom / view.devicePixelRatio) / (scale < 1 ? 1 : scale);
}

enum _Kind { plain, main, soft, danger }

/// A filled button from the design.
class Btn extends StatelessWidget {
  const Btn(this.label, this.onTap, {super.key, this.icon, this.color, this.textColor, this.height = 48, this.padding = 14, this.size = 15}) : _kind = _Kind.plain;
  const Btn.main(this.label, this.onTap, {super.key, this.icon, this.height = 52, this.padding = 14, this.size = 16}) : _kind = _Kind.main, color = null, textColor = null;
  const Btn.soft(this.label, this.onTap, {super.key, this.icon, this.height = 48, this.padding = 14, this.size = 15}) : _kind = _Kind.soft, color = null, textColor = null;
  const Btn.danger(this.label, this.onTap, {super.key, this.icon, this.height = 48, this.padding = 14, this.size = 15}) : _kind = _Kind.danger, color = null, textColor = null;

  final String label;
  final VoidCallback? onTap;
  final Ic? icon;
  final _Kind _kind;
  final Color? color, textColor;
  final double height, padding, size;

  @override
  Widget build(BuildContext context) {
    final (back, front) = switch (_kind) {
      _Kind.plain => (color ?? C.button, textColor ?? C.text),
      _Kind.main => (C.blue, Colors.white),
      _Kind.soft => (C.soft, C.softText),
      _Kind.danger => (C.redBg, C.redText),
    };
    final ink = onTap == null ? C.dim : front,
        words = Text(
          label,
          textAlign: TextAlign.center,
          style: TextStyle(fontWeight: FontWeight.w600, fontSize: size, color: ink),
        );
    final shape = BorderRadius.circular(Glass.round(min(height / 2, 18), 8));
    return Semantics(
      button: true,
      enabled: onTap != null,
      child: Pressable(
        builder: (down) => Gloss(
          shape: shape,
          strength: .8,
          glint: _kind == _Kind.main || onTap == null ? .3 : .6,
          child: Material(
            color: onTap == null ? C.button : back,
            borderRadius: shape,
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: onTap,
              onHighlightChanged: down,
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: height),
                child: Padding(
                  padding: EdgeInsets.symmetric(horizontal: padding, vertical: 6),
                  child: Center(
                    widthFactor: 1,
                    heightFactor: 1,
                    child: icon == null
                        ? words
                        : Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              AppIcon(icon!, size: size + 4, color: ink),
                              const SizedBox(width: 7),
                              Flexible(child: words),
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

class LinkBtn extends StatelessWidget {
  const LinkBtn(this.label, this.onTap, {super.key, this.icon, this.color, this.size = 14});
  final Ic? icon;
  final String label;
  final VoidCallback? onTap;
  final Color? color;
  final double size;
  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    child: Pressable(
      by: 1.12,
      builder: (down) => InkWell(
        onTap: onTap,
        onHighlightChanged: down,
        borderRadius: BorderRadius.circular(Glass.round(14, 0)),
        child: Container(
          constraints: const BoxConstraints(minHeight: 44, minWidth: 44),
          padding: const EdgeInsets.symmetric(horizontal: 6),
          child: Center(
            widthFactor: 1,
            heightFactor: 1,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (icon != null) ...[AppIcon(icon!, size: size + 4, color: color ?? C.link), const SizedBox(width: 6)],
                Flexible(
                  child: Text(
                    label,
                    style: TextStyle(fontWeight: FontWeight.w600, fontSize: size, color: color ?? C.link),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

/// A choice in a row of choices.
class Choice extends StatelessWidget {
  const Choice(this.label, this.on, this.onTap, {super.key});
  final String label;
  final bool on;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Semantics(
    selected: on,
    child: Btn(label, onTap, color: on ? C.blue : C.button, textColor: on ? Colors.white : C.text, height: 44, padding: 13),
  );
}

class Segments extends StatelessWidget {
  const Segments(this.labels, this.index, this.onPick, {super.key, this.expand = false});
  final List<String> labels;
  final int index;
  final void Function(int) onPick;
  final bool expand;
  @override
  Widget build(BuildContext context) {
    final round = BorderRadius.circular(Glass.round(20, 7));
    final row = Stack(
      children: [
        // One piece of glass that slides over to the picked part.
        Positioned.fill(
          child: SpringTo(
            index.toDouble(),
            stiffness: 300,
            damping: .68,
            builder: (_, at, thumb) => AnimatedBuilder(
              animation: at,
              builder: (_, thumb) => Align(
                alignment: Alignment(labels.length < 2 ? 0 : 2 * at.value / (labels.length - 1) - 1, 0),
                child: FractionallySizedBox(widthFactor: 1 / labels.length, heightFactor: 1, child: thumb),
              ),
              child: Gloss(
                shape: round,
                strength: .8,
                glint: .6,
                moves: at,
                child: DecoratedBox(
                  decoration: BoxDecoration(color: C.picked, borderRadius: round),
                ),
              ),
            ),
          ),
        ),
        Row(
          children: [
            for (final (i, l) in labels.indexed)
              Expanded(
                child: Semantics(
                  selected: i == index,
                  button: true,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => onPick(i),
                    child: Container(
                      height: 40,
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      alignment: Alignment.center,
                      child: Text(l, maxLines: 1, softWrap: false, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ],
    );
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(color: C.button, borderRadius: BorderRadius.circular(Glass.round(23, 9))),
      child: expand ? row : IntrinsicWidth(child: row),
    );
  }
}

/// Shows a password while the eye is on. Every new form starts hidden.
class _Eye extends StatefulWidget {
  const _Eye(this.build);
  final Widget Function(bool hidden, Widget eye) build;

  @override
  State<_Eye> createState() => _EyeState();
}

class _EyeState extends State<_Eye> {
  bool hidden = true;

  @override
  Widget build(BuildContext context) => widget.build(
    hidden,
    IconBtn(
      tooltip: hidden ? 'Show the password' : 'Hide the password',
      onPressed: () => setState(() => hidden = !hidden),
      icon: AppIcon(Ic.view, on: !hidden),
    ),
  );
}

/// The name above a field, with the type behind it.
class FieldLabel extends StatelessWidget {
  const FieldLabel(this.label, {super.key, this.extra});
  final String label;
  final String? extra;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 4),
    child: Text.rich(
      TextSpan(
        text: label,
        style: extra == null ? null : bold.copyWith(color: C.text),
        children: [
          if (extra != null)
            TextSpan(
              text: '  $extra',
              style: TextStyle(color: C.dim, fontWeight: FontWeight.w400),
            ),
        ],
      ),
      style: dim14,
    ),
  );
}

class Field extends StatelessWidget {
  const Field(
    this.label, {
    super.key,
    this.controller,
    this.initial,
    this.onChanged,
    this.hint,
    this.enabled = true,
    this.lines = 1,
    this.number = false,
    this.secret = false,
    this.extra,
    this.autofocus = false,
    this.code = true,
    this.whole = false,
    this.formatters,
    this.onTap,
    this.action,
  });
  final String label;
  final String? extra, initial, hint;
  final TextEditingController? controller;
  final void Function(String)? onChanged;
  final bool enabled, number, secret, autofocus;

  /// Names, SQL and values: no capitals, no corrections.
  final bool code;

  /// Of a [number]: without a decimal point.
  final bool whole;
  final List<TextInputFormatter>? formatters;

  /// Picks the value some other way; the keyboard stays away.
  final VoidCallback? onTap;

  /// A button inside the field, at the end.
  final Widget? action;
  final int lines;

  @override
  Widget build(BuildContext context) => secret ? _Eye((hidden, eye) => _build(hidden, eye)) : _build(false, action);

  Widget _build(bool hidden, Widget? eye) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      if (label.isNotEmpty) FieldLabel(label, extra: extra),
      Semantics(
        label: label,
        child: TextFormField(
          controller: controller,
          initialValue: initial,
          onChanged: onChanged,
          enabled: enabled,
          autofocus: autofocus,
          obscureText: hidden,
          enableIMEPersonalizedLearning: !secret,
          minLines: secret ? 1 : lines,
          maxLines: secret ? 1 : (lines > 1 ? lines + 3 : 1),
          autocorrect: !code,
          enableSuggestions: !code && !secret,
          smartDashesType: SmartDashesType.disabled,
          smartQuotesType: SmartQuotesType.disabled,
          textCapitalization: code ? TextCapitalization.none : TextCapitalization.sentences,
          keyboardType: number ? TextInputType.numberWithOptions(decimal: !whole, signed: true) : null,
          inputFormatters: formatters,
          readOnly: onTap != null,
          onTap: onTap,
          style: TextStyle(fontSize: 16, color: enabled ? C.text : C.dim),
          decoration: InputDecoration(
            isDense: true,
            hintText: hint,
            suffixIcon: eye,
            hintStyle: TextStyle(color: C.faint),
            filled: true,
            fillColor: enabled ? C.bg : C.panel,
            contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 13),
            enabledBorder: _border(C.field),
            disabledBorder: _border(C.line2),
            focusedBorder: _border(C.link),
          ),
        ),
      ),
    ],
  );

  static OutlineInputBorder _border(Color c) => OutlineInputBorder(
    borderRadius: BorderRadius.circular(Glass.round(14, 8)),
    borderSide: BorderSide(color: c),
  );
}

class Tick extends StatelessWidget {
  const Tick(this.label, this.on, this.onChanged, {super.key});
  final String label;
  final bool on;
  final void Function(bool) onChanged;
  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: InkWell(
      onTap: () => onChanged(!on),
      child: Row(
        children: [
          Expanded(
            child: Text(label, style: const TextStyle(fontWeight: FontWeight.w500)),
          ),
          Checkbox(value: on, onChanged: (v) => onChanged(v ?? false)),
        ],
      ),
    ),
  );
}

class Heading extends StatelessWidget {
  const Heading(this.text, {super.key});
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 20, bottom: 6),
    child: Text(text, style: dim14.copyWith(fontWeight: FontWeight.w600)),
  );
}

/// A row in a list with a line under it.
class ListRow extends StatelessWidget {
  const ListRow({super.key, required this.child, this.onTap, this.minHeight = 54});
  final Widget child;
  final VoidCallback? onTap;
  final double minHeight;
  @override
  Widget build(BuildContext context) => Pressable(
    by: 1.025,
    builder: (down) => InkWell(
      onTap: onTap,
      onHighlightChanged: onTap == null ? null : down,
      child: Container(
        constraints: BoxConstraints(minHeight: minHeight),
        padding: const EdgeInsets.symmetric(vertical: 8),
        alignment: Alignment.centerLeft,
        decoration: BoxDecoration(
          border: LastRow.at(context) ? null : Border(bottom: BorderSide(color: C.line)),
        ),
        child: child,
      ),
    ),
  );
}

/// Rows on one card, with lines between them.
class Group extends StatelessWidget {
  const Group(this.rows, {super.key});
  final List<Widget> rows;
  @override
  Widget build(BuildContext context) => Frost(
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [for (final (i, x) in rows.indexed) i == rows.length - 1 ? LastRow(child: x) : x],
      ),
    ),
  );
}

/// The [ListRow]s inside end a card and need no line under them.
class LastRow extends InheritedWidget {
  const LastRow({super.key, required super.child});
  static bool at(BuildContext context) => context.dependOnInheritedWidgetOfExactType<LastRow>() != null;
  @override
  bool updateShouldNotify(LastRow old) => false;
}

/// One row on a card of its own.
class CardRow extends StatelessWidget {
  const CardRow({super.key, required this.child, this.onTap, this.minHeight = 54});
  final Widget child;
  final VoidCallback? onTap;
  final double minHeight;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Pressable(
      by: 1.02,
      builder: (down) => Frost(
        child: InkWell(
          onTap: onTap,
          onHighlightChanged: down,
          child: Container(
            constraints: BoxConstraints(minHeight: minHeight),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
            alignment: Alignment.centerLeft,
            child: child,
          ),
        ),
      ),
    ),
  );
}

/// SQL and tables keep a plain background, so every character is easy to read.
class Solid extends StatelessWidget {
  const Solid({super.key, required this.child, this.whole = false});
  final Widget child;

  /// Up to the edges, where there is little room.
  final bool whole;
  @override
  Widget build(BuildContext context) {
    final r = BorderRadius.circular(whole ? 0 : Glass.round(18, 8));
    return Container(
      margin: whole ? EdgeInsets.zero : const EdgeInsets.symmetric(horizontal: 10),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(color: C.bg, borderRadius: r),
      foregroundDecoration: whole
          ? null
          : BoxDecoration(
              border: Border.all(color: C.line2),
              borderRadius: r,
            ),
      child: child,
    );
  }
}

class CodeBox extends StatelessWidget {
  const CodeBox(this.text, {super.key, this.danger = false});
  final String text;
  final bool danger;
  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    constraints: const BoxConstraints(maxHeight: 180),
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: danger ? C.redBg : null,
      border: danger ? null : Border.all(color: C.line2),
      borderRadius: BorderRadius.circular(Glass.round(14, 8)),
    ),
    child: SingleChildScrollView(
      child: Text(text, style: mono.copyWith(color: danger ? C.redSoft : C.text)),
    ),
  );
}

/// Opens a sheet from the bottom: a title with Close, the scrolling body, and buttons that stay in view.
Future<T?> openSheet<T>(BuildContext context, String title, List<Widget> Function(BuildContext, StateSetter) body, {List<Widget> Function(BuildContext, StateSetter)? foot}) => showModalBottomSheet<T>(
  context: context,
  isScrollControlled: true,
  sheetAnimationStyle: sheetMotion,
  useSafeArea: true,
  backgroundColor: Colors.transparent,
  elevation: 0,
  // The glass bends what is behind it, so that stays in sight.
  barrierColor: Glass.on ? const Color(0x5c08090b) : const Color(0xa608090b),
  builder: (_) => Rise(
    child: StatefulBuilder(
      builder: (context, set) => GlassPane(
        sheet: true,
        radius: Glass.round(30, 12),
        blur: 14,
        tint: C.panel.withValues(alpha: C.now.isDark ? .86 : .84),
        child: Material(
          type: MaterialType.transparency,
          child: Padding(
            padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
            child: SafeArea(
              top: false,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                    child: Container(
                      width: 38,
                      height: 5,
                      margin: const EdgeInsets.only(top: 9),
                      decoration: BoxDecoration(color: C.line2, borderRadius: BorderRadius.circular(3)),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 4, 14, 4),
                    child: Row(
                      children: [
                        Expanded(
                          child: Semantics(
                            header: true,
                            child: Text(title, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w600)),
                          ),
                        ),
                        LinkBtn('Close', () => Navigator.pop(context), size: 15),
                      ],
                    ),
                  ),
                  Flexible(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: body(context, set)),
                    ),
                  ),
                  if (foot != null)
                    Container(
                      padding: const EdgeInsets.fromLTRB(20, 10, 20, 14),
                      decoration: BoxDecoration(
                        border: Border(top: BorderSide(color: C.line)),
                      ),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: foot(context, set)),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  ),
);

class ErrorLine extends StatelessWidget {
  const ErrorLine(this.text, {super.key});
  final String? text;
  @override
  Widget build(BuildContext context) => text == null
      ? const SizedBox.shrink()
      : Semantics(
          liveRegion: true,
          child: Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Text(
              text!,
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w500, color: C.error),
            ),
          ),
        );
}

/// The coloured bar at the top, with the lock.
class TopBar extends StatelessWidget {
  const TopBar({super.key, required this.title, required this.line, required this.env, required this.canEdit, required this.onLock, this.onBack, this.onSearch, this.onTitle});
  final String title, line;
  final Env env;
  final bool canEdit;
  final VoidCallback? onLock, onBack, onSearch, onTitle;

  @override
  Widget build(BuildContext context) => SafeArea(
    bottom: false,
    child: Padding(
      padding: EdgeInsets.fromLTRB(10, lowScreen(context) ? 4 : 6, 10, lowScreen(context) ? 2 : 6),
      child: Frost(
        color: envColor(env).withValues(alpha: .92),
        radius: 26,
        child: Padding(
          padding: EdgeInsets.fromLTRB(onBack == null ? 18 : 4, lowScreen(context) ? 2 : 8, 9, lowScreen(context) ? 2 : 8),
          child: Row(
            children: [
              if (onBack != null)
                IconBtn(
                  onPressed: onBack,
                  tooltip: 'Back',
                  icon: const AppIcon(Ic.back, size: 26, color: Colors.white),
                ),
              Expanded(
                child: InkWell(
                  onTap: onTitle,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 18, height: 1.25, fontWeight: FontWeight.w600, color: Colors.white),
                      ),
                      Text(
                        line,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 14, height: 1.3, color: Colors.white),
                      ),
                    ],
                  ),
                ),
              ),
              if (onSearch != null)
                IconBtn(
                  onPressed: onSearch,
                  tooltip: 'Find anything',
                  icon: const AppIcon(Ic.search, size: 24, color: Colors.white),
                ),
              if (onLock != null)
                Semantics(
                  button: true,
                  child: Material(
                    color: const Color(0x40000000),
                    shape: const StadiumBorder(),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: onLock,
                      child: Container(
                        constraints: const BoxConstraints(minHeight: 44),
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            AppIcon(Ic.lock, on: canEdit, size: 19, color: Colors.white),
                            const SizedBox(width: 7),
                            Text(
                              canEdit ? 'Can edit' : 'Read only',
                              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: Colors.white),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    ),
  );
}

/// Short messages above the buttons.
class NoteBar extends StatelessWidget {
  const NoteBar(this.note, {super.key});
  final String? note;
  @override
  Widget build(BuildContext context) => Positioned(
    left: 16,
    right: 16,
    bottom: 104 + MediaQuery.paddingOf(context).bottom,
    child: IgnorePointer(
      child: AnimatedSwitcher(
        duration: Duration(milliseconds: Glass.on ? 420 : 0),
        reverseDuration: Duration(milliseconds: Glass.on ? 180 : 0),
        switchInCurve: SpringCurve.jelly,
        switchOutCurve: Curves.easeIn,
        // Not faded: glass that is partly transparent shows nothing behind it.
        transitionBuilder: (child, at) => ScaleTransition(scale: at, child: child),
        child: note == null
            ? const SizedBox.shrink()
            : Semantics(
                key: ValueKey(note),
                liveRegion: true,
                child: GlassPane(
                  tint: C.note.withValues(alpha: .86),
                  radius: Glass.round(20, 8),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
                    child: Text(note!, style: const TextStyle(fontSize: 14, color: Colors.white)),
                  ),
                ),
              ),
      ),
    ),
  );
}

class Letter extends StatelessWidget {
  const Letter(this.kind, {super.key});
  final String kind;
  static Map<String, Color> get _tints => {'keyword': C.keyword, 'table': C.link, 'column': C.column, 'function': C.number, 'primary': C.amber, 'link': C.number};
  static const _letters = {'primary': 'k', 'keyword': 'k', 'table': 't', 'column': 'c', 'function': 'f', 'link': 'l'};
  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Container(
      width: 20,
      height: 20,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: _tints[kind], borderRadius: BorderRadius.circular(Glass.round(7, 4))),
      child: Text(
        _letters[kind]!,
        style: mono.copyWith(fontSize: 13, height: 1, fontWeight: FontWeight.w600, color: C.bg),
      ),
    ),
  );
}
