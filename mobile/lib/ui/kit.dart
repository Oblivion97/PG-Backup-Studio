/// Colours and small parts shared by every screen, from the "IDE style" design.
library;

import 'package:flutter/material.dart';

import '../core/store.dart';

abstract final class C {
  static const bg = Color(0xff1c1e22),
      panel = Color(0xff262930),
      line = Color(0xff363a42),
      line2 =
          Color(0xff454a55), //
      button = Color(0xff343942),
      picked = Color(0xff4a505c),
      text = Color(0xffdfe2e7),
      dim = Color(0xffa9afba),
      faint = Color(0xff949ba7),
      link = Color(0xff82b3fa),
      blue = Color(0xff2d6bdb),
      soft = Color(0xff273b5e),
      softText = Color(0xffb4d0fc),
      field = Color(0xff626975),
      redBg = Color(0xff4b282b),
      redText = Color(0xfff5a3a3),
      redSoft = Color(0xfff7bcbc),
      red = Color(0xffb2383d),
      error = Color(0xfff59a9a),
      greenBg = Color(0xff21402d),
      green = Color(0xff8bd3a0),
      amberBg = Color(0xff51431c),
      amber = Color(0xffe8c274),
      txBg = Color(0xff3b3321),
      commit = Color(0xff8a5a14),
      idea = Color(0xff2b4470),
      ideaBg = Color(0xff2f333a),
      current = Color(0xff282c33),
      keyword = Color(0xffdd9a72),
      string = Color(0xff85bd85),
      number = Color(0xff5cbcc8),
      function = Color(0xff78b5f7),
      column = Color(0xffc9a4e6);
}

const mono = TextStyle(fontFamily: 'JetBrains Mono', fontSize: 14, height: 1.5, color: C.text);
const bold = TextStyle(fontWeight: FontWeight.w600);
const dim14 = TextStyle(fontSize: 14, color: C.dim);

Color envColor(Env e) => switch (e) {
  Env.production => const Color(0xff5a2528),
  Env.staging => const Color(0xff51401a),
  Env.development => const Color(0xff234a31),
};

// Material spaces letters out; the design does not.
const _tight = TextStyle(letterSpacing: 0), _body = TextStyle(letterSpacing: 0, fontSize: 15);

ThemeData theme() {
  final base = ThemeData(brightness: Brightness.dark, fontFamily: 'Inter', colorSchemeSeed: C.blue);
  return base.copyWith(
    scaffoldBackgroundColor: C.bg,
    splashFactory: InkSparkle.splashFactory,
    textTheme: base.textTheme.apply(bodyColor: C.text, displayColor: C.text).merge(const TextTheme(bodyLarge: _tight, bodyMedium: _body, bodySmall: _tight, labelLarge: _tight, titleMedium: _tight)),
    textSelectionTheme: const TextSelectionThemeData(cursorColor: Colors.white, selectionColor: Color(0x662d6bdb), selectionHandleColor: C.link),
    checkboxTheme: CheckboxThemeData(fillColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? C.link : null), checkColor: const WidgetStatePropertyAll(C.bg)),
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

/// A filled button from the design.
class Btn extends StatelessWidget {
  const Btn(this.label, this.onTap, {super.key, this.color = C.button, this.textColor = C.text, this.height = 48, this.padding = 14, this.size = 15});
  const Btn.main(this.label, this.onTap, {super.key, this.height = 52, this.padding = 14, this.size = 16}) : color = C.blue, textColor = Colors.white;
  const Btn.soft(this.label, this.onTap, {super.key, this.height = 48, this.padding = 14, this.size = 15}) : color = C.soft, textColor = C.softText;
  const Btn.danger(this.label, this.onTap, {super.key, this.height = 48, this.padding = 14, this.size = 15}) : color = C.redBg, textColor = C.redText;

  final String label;
  final VoidCallback? onTap;
  final Color color, textColor;
  final double height, padding, size;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    enabled: onTap != null,
    child: Material(
      color: onTap == null ? C.button : color,
      borderRadius: BorderRadius.circular(8),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: height),
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: padding, vertical: 6),
            child: Center(
              widthFactor: 1,
              heightFactor: 1,
              child: Text(
                label,
                textAlign: TextAlign.center,
                style: TextStyle(fontWeight: FontWeight.w600, fontSize: size, color: onTap == null ? C.dim : textColor),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

class LinkBtn extends StatelessWidget {
  const LinkBtn(this.label, this.onTap, {super.key, this.color = C.link, this.size = 14});
  final String label;
  final VoidCallback? onTap;
  final Color color;
  final double size;
  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    child: InkWell(
      onTap: onTap,
      child: Container(
        constraints: const BoxConstraints(minHeight: 44, minWidth: 44),
        padding: const EdgeInsets.symmetric(horizontal: 6),
        child: Center(
          widthFactor: 1,
          heightFactor: 1,
          child: Text(
            label,
            style: TextStyle(fontWeight: FontWeight.w600, fontSize: size, color: color),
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
    child: Btn(label, onTap, color: on ? C.blue : C.button, textColor: on ? Colors.white : C.text, height: 44, padding: 12),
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
    final parts = [
      for (final (i, l) in labels.indexed)
        Semantics(
          selected: i == index,
          button: true,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => onPick(i),
            child: Container(
              height: 40,
              padding: const EdgeInsets.symmetric(horizontal: 14),
              alignment: Alignment.center,
              decoration: BoxDecoration(color: i == index ? C.picked : null, borderRadius: BorderRadius.circular(7)),
              child: Text(l, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
            ),
          ),
        ),
    ];
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(color: C.button, borderRadius: BorderRadius.circular(9)),
      child: Row(
        mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
        children: [for (final p in parts) expand ? Expanded(child: p) : p],
      ),
    );
  }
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
  });
  final String label;
  final String? extra, initial, hint;
  final TextEditingController? controller;
  final void Function(String)? onChanged;
  final bool enabled, number, secret, autofocus;

  /// Names, SQL and values: no capitals, no corrections.
  final bool code;
  final int lines;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      if (label.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(bottom: 4),
          child: Text.rich(
            TextSpan(
              text: label,
              style: extra == null ? null : bold.copyWith(color: C.text),
              children: [
                if (extra != null)
                  TextSpan(
                    text: '  $extra',
                    style: const TextStyle(color: C.dim, fontWeight: FontWeight.w400),
                  ),
              ],
            ),
            style: dim14,
          ),
        ),
      Semantics(
        label: label,
        child: TextFormField(
          controller: controller,
          initialValue: initial,
          onChanged: onChanged,
          enabled: enabled,
          autofocus: autofocus,
          obscureText: secret,
          minLines: secret ? 1 : lines,
          maxLines: secret ? 1 : (lines > 1 ? lines + 3 : 1),
          autocorrect: !code,
          enableSuggestions: !code && !secret,
          smartDashesType: SmartDashesType.disabled,
          smartQuotesType: SmartQuotesType.disabled,
          textCapitalization: code ? TextCapitalization.none : TextCapitalization.sentences,
          keyboardType: number ? const TextInputType.numberWithOptions(decimal: true, signed: true) : null,
          style: TextStyle(fontSize: 16, color: enabled ? C.text : C.dim),
          decoration: InputDecoration(
            isDense: true,
            hintText: hint,
            hintStyle: const TextStyle(color: C.faint),
            filled: true,
            fillColor: enabled ? C.bg : C.panel,
            contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 13),
            enabledBorder: _border(C.field),
            disabledBorder: _border(const Color(0xff3f444d)),
            focusedBorder: _border(C.link),
          ),
        ),
      ),
    ],
  );

  static OutlineInputBorder _border(Color c) => OutlineInputBorder(
    borderRadius: BorderRadius.circular(8),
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
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    child: Container(
      constraints: BoxConstraints(minHeight: minHeight),
      padding: const EdgeInsets.symmetric(vertical: 8),
      alignment: Alignment.centerLeft,
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: C.line)),
      ),
      child: child,
    ),
  );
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
      borderRadius: BorderRadius.circular(8),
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
  useSafeArea: true,
  backgroundColor: C.panel,
  barrierColor: const Color(0xa608090b),
  shape: const RoundedRectangleBorder(
    borderRadius: BorderRadius.vertical(top: Radius.circular(12)),
    side: BorderSide(color: C.line2),
  ),
  builder: (_) => StatefulBuilder(
    builder: (context, set) => Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 10, 14, 4),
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
                decoration: const BoxDecoration(
                  border: Border(top: BorderSide(color: C.line)),
                ),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: foot(context, set)),
              ),
          ],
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
              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500, color: C.error),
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
  Widget build(BuildContext context) => Material(
    color: envColor(env),
    child: SafeArea(
      bottom: false,
      child: Padding(
        padding: EdgeInsets.fromLTRB(onBack == null ? 16 : 4, lowScreen(context) ? 3 : 11, 12, lowScreen(context) ? 3 : 11),
        child: Row(
          children: [
            if (onBack != null)
              IconButton(
                onPressed: onBack,
                tooltip: 'Back',
                icon: const Icon(Icons.chevron_left, size: 30, color: Colors.white),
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
              IconButton(
                onPressed: onSearch,
                tooltip: 'Find anything',
                icon: const Icon(Icons.search, size: 24, color: Colors.white),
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
                          Icon(canEdit ? Icons.lock_open_outlined : Icons.lock_outline, size: 17, color: Colors.white),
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
  );
}

/// Short messages above the buttons.
class NoteBar extends StatelessWidget {
  const NoteBar(this.note, {super.key});
  final String? note;
  @override
  Widget build(BuildContext context) => note == null
      ? const SizedBox.shrink()
      : Positioned(
          left: 16,
          right: 16,
          bottom: 100,
          child: IgnorePointer(
            child: Semantics(
              liveRegion: true,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                decoration: BoxDecoration(color: C.line2, borderRadius: BorderRadius.circular(8)),
                child: Text(note!, style: const TextStyle(fontSize: 14, color: Colors.white)),
              ),
            ),
          ),
        );
}

class Letter extends StatelessWidget {
  const Letter(this.kind, {super.key});
  final String kind;
  static const _tints = {'keyword': C.keyword, 'table': C.link, 'column': C.column, 'function': C.number, 'primary': C.amber, 'link': C.number};
  static const _letters = {'primary': 'k', 'keyword': 'k', 'table': 't', 'column': 'c', 'function': 'f', 'link': 'l'};
  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Container(
      width: 20,
      height: 20,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: _tints[kind], borderRadius: BorderRadius.circular(4)),
      child: Text(
        _letters[kind]!,
        style: mono.copyWith(fontSize: 13, height: 1, fontWeight: FontWeight.w600, color: C.bg),
      ),
    ),
  );
}
