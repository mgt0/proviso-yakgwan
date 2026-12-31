// 화면들이 함께 쓰는 조각과 움직임.
import 'dart:math';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import 'api.dart';
import 'calc.dart';
import 'theme.dart';

export 'theme.dart';

/* 이동 */

Future<T?> go<T>(BuildContext c, Widget page) => Navigator.push<T>(c, MaterialPageRoute(builder: (_) => page));
void swap(BuildContext c, Widget page) => Navigator.pushReplacement(c, MaterialPageRoute<void>(builder: (_) => page));

/// 홈으로 돌아간 다음 page를 연다. 읽기나 저장을 마친 뒤 가운데 화면으로 되돌아가지 않게 한다.
void homeThen(BuildContext c, Widget page) =>
    Navigator.pushAndRemoveUntil(c, MaterialPageRoute<void>(builder: (_) => page), (r) => r.isFirst);

/// 아래에서 올라오는 판.
Future<T?> panel<T>(BuildContext c, Widget Function(BuildContext) child) => showModalBottomSheet<T>(
  context: c, isScrollControlled: true, useSafeArea: true, backgroundColor: Tone.of(c).page, barrierColor: const Color(0x73000000),
  shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
  sheetAnimationStyle: AnimationStyle(duration: ms(c, 320), reverseDuration: ms(c, 240), curve: curve),
  builder: (c) => SingleChildScrollView(
    padding: EdgeInsets.fromLTRB(20, 28, 20, 20 + MediaQuery.viewInsetsOf(c).bottom),
    child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [child(c)])));

/// 되돌리기 어려운 일을 하기 전에 묻는다.
Future<bool> sure(BuildContext c, String title, String text, String yes, {String no = '취소'}) async =>
    await panel<bool>(c, (c) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(title, style: Theme.of(c).textTheme.titleLarge), const Gap(8),
      Text(text, style: Theme.of(c).textTheme.bodyMedium), const Gap(24),
      Pair(Soft(no, () => Navigator.pop(c, false)), Main(yes, () => Navigator.pop(c, true)))])) ?? false;

void toast(BuildContext c, String text) => ScaffoldMessenger.of(c)
  ..hideCurrentSnackBar()
  ..showSnackBar(SnackBar(
    content: Text(text, style: Theme.of(c).textTheme.titleSmall!.copyWith(color: Tone.of(c).onInk)),
    behavior: SnackBarBehavior.floating, margin: const EdgeInsets.fromLTRB(20, 0, 20, 92), backgroundColor: Tone.of(c).ink, elevation: 0,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)), duration: const Duration(seconds: 3)));

Future<void> copy(BuildContext c, String text) async {
  await Clipboard.setData(ClipboardData(text: text));
  if (c.mounted) toast(c, '복사했어요');
}

/// 바깥 주소를 브라우저로 연다. 서버가 준 주소라도 http(s)만 연다.
Future<void> openLink(BuildContext c, String link) async {
  final url = Uri.tryParse(link);
  final ok = url != null && url.isScheme('http') | url.isScheme('https') && await launchUrl(url, mode: LaunchMode.externalApplication);
  if (!ok && c.mounted) toast(c, '주소를 열지 못했어요');
}

/// 달력에서 하루를 고른다.
Future<DateTime?> pickDay(BuildContext c, DateTime day) => panel<DateTime>(c, (_) => _Month(day));

class _Month extends StatefulWidget {
  const _Month(this.day);
  final DateTime day;

  @override
  State<_Month> createState() => _MonthState();
}

class _MonthState extends State<_Month> {
  late DateTime month = DateTime(widget.day.year, widget.day.month);
  void _move(int n) => setState(() => month = DateTime(month.year, month.month + n));

  @override
  Widget build(BuildContext context) {
    final t = Tone.of(context), s = Theme.of(context).textTheme;
    final blank = month.weekday % 7, days = DateTime(month.year, month.month + 1, 0).day;
    return Column(children: [
      Row(children: [
        Expanded(child: Text('${month.year}년 ${month.month}월', style: s.titleLarge)),
        IconButton(tooltip: '이전 달', onPressed: () => _move(-1), icon: const Icon(Icons.chevron_left_rounded)),
        IconButton(tooltip: '다음 달', onPressed: () => _move(1), icon: const Icon(Icons.chevron_right_rounded))]), const Gap(8),
      Row(children: [for (final d in '일월화수목금토'.split('')) Expanded(child: Text(d, textAlign: TextAlign.center, style: s.bodySmall))]),
      GridView.count(crossAxisCount: 7, shrinkWrap: true, physics: const NeverScrollableScrollPhysics(), children: [
        for (var i = 0; i < blank; i++) const SizedBox(),
        for (var d = 1; d <= days; d++) () {
          final day = DateTime(month.year, month.month, d), on = day == widget.day;
          return Semantics(label: korean(day), selected: on, button: true, excludeSemantics: true, onTap: () => Navigator.pop(context, day), child: InkWell(
            borderRadius: BorderRadius.circular(12), onTap: () => Navigator.pop(context, day), child: Container(
              margin: const EdgeInsets.all(2), alignment: Alignment.center, decoration: BoxDecoration(color: on ? t.ink : null, borderRadius: BorderRadius.circular(12)),
              child: Text('$d', style: s.bodyLarge!.copyWith(color: on ? t.onInk : t.ink)))));
        }()])]);
  }
}

/// − 값 + 로 고치는 수.
class Count extends StatelessWidget {
  const Count(this.name, this.text, {super.key, this.less, this.more, this.onTap});
  final String name, text;
  final VoidCallback? less, more, onTap;

  @override
  Widget build(BuildContext context) {
    final t = Tone.of(context);
    Widget side(IconData icon, String tip, VoidCallback? go) => IconButton(tooltip: '$name $tip', onPressed: go, icon: Icon(icon, size: 20),
      style: IconButton.styleFrom(backgroundColor: t.raised, foregroundColor: t.ink, disabledBackgroundColor: t.raised, minimumSize: const Size(44, 44), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))));
    return Row(mainAxisSize: MainAxisSize.min, children: [
      side(Icons.remove_rounded, '줄이기', less),
      InkWell(onTap: onTap, borderRadius: BorderRadius.circular(12), child: Container(constraints: const BoxConstraints(minWidth: 56, minHeight: 44), alignment: Alignment.center,
        padding: const EdgeInsets.symmetric(horizontal: 6), child: Text(text, style: Theme.of(context).textTheme.titleMedium))),
      side(Icons.add_rounded, '늘리기', more)]);
  }
}

/// 파일로 저장한다. 저장했으면 true.
Future<bool> save(BuildContext c, String name, Uint8List bytes, String type) async {
  final safe = name.replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1f]'), '_');
  final at = await FilePicker.saveFile(fileName: safe, bytes: bytes, mimeType: type);
  return kIsWeb || at != null; // 웹은 저장한 곳을 알려 주지 않는다
}

/// 기다리는 동안 단추를 잠그고, 오류는 알림으로 보여 준다.
mixin Busy<T extends StatefulWidget> on State<T> {
  bool busy = false;

  Future<void> run(Future<void> Function() work, {void Function(Problem)? failed}) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      await work();
    } on Problem catch (e) {
      if (mounted && e.code != 'STOPPED') failed == null ? toast(context, e.message) : failed(e);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }
}

/* 배치 */

class Gap extends StatelessWidget {
  const Gap(this.size, {super.key});
  final double size;

  @override
  Widget build(BuildContext context) => SizedBox(width: size, height: size);
}

/// 뒤로 가기, 작은 제목, 본문, 아래에 붙은 단추로 된 화면.
class Screen extends StatelessWidget {
  const Screen({super.key, this.title = '', this.action, this.children = const [], this.body, this.bottom, this.gutter = 20, this.back});
  final String title;
  final Widget? action, body, bottom; // body가 있으면 children 대신 화면을 꽉 채운다
  final List<Widget> children;
  final double gutter;
  final VoidCallback? back;

  @override
  Widget build(BuildContext context) {
    final t = Tone.of(context);
    return Scaffold(
      backgroundColor: t.page,
      body: SafeArea(child: Column(children: [
        SizedBox(height: 56, child: Stack(alignment: Alignment.center, children: [
          Padding(padding: const EdgeInsets.symmetric(horizontal: 92),
            child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.titleSmall)),
          Align(alignment: Alignment.centerLeft, child: Padding(padding: const EdgeInsets.only(left: 6), child: IconButton(
            tooltip: '뒤로', onPressed: back ?? () => Navigator.maybePop(context), icon: Icon(Icons.arrow_back_ios_new_rounded, size: 21, color: t.ink)))),
          if (action != null) Align(alignment: Alignment.centerRight, child: Padding(padding: const EdgeInsets.only(right: 8), child: action)),
        ])),
        Expanded(child: body ?? ListView(
          padding: EdgeInsets.fromLTRB(gutter, 8, gutter, 28), keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          children: [for (final (i, w) in children.indexed) Rise(i, child: w)])),
        if (bottom != null) Padding(padding: const EdgeInsets.fromLTRB(20, 10, 20, 16), child: bottom),
      ])));
  }
}

/// 한국어 낱말이 줄 끝에서 가운데가 끊기지 않게 글자 사이를 붙인다(U+2060).
String keep(String s) => s.replaceAll(RegExp(r'(?<=\S)(?=\S)', unicode: true), '\u2060');

/// 낱말 가운데에서 줄이 바뀌지 않는 설명 글.
class Note extends StatelessWidget {
  const Note(this.text, {super.key, this.big = false});
  final String text;
  final bool big;

  @override
  Widget build(BuildContext context) {
    final s = Theme.of(context).textTheme;
    return Text(keep(text), semanticsLabel: text, style: big ? s.bodyMedium : s.bodySmall);
  }
}

class Head extends StatelessWidget {
  const Head(this.text, {super.key, this.note});
  final String text;
  final String? note;

  @override
  Widget build(BuildContext context) => Padding(padding: const EdgeInsets.only(bottom: 22), child: Column(
    crossAxisAlignment: CrossAxisAlignment.start, children: [
      Semantics(header: true, child: Text(keep(text), semanticsLabel: text, style: Theme.of(context).textTheme.headlineSmall)),
      if (note != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(keep(note!), semanticsLabel: note, style: Theme.of(context).textTheme.bodySmall)),
    ]));
}

class Label extends StatelessWidget {
  const Label(this.text, {super.key, this.warm = false});
  final String text;
  final bool warm;

  @override
  Widget build(BuildContext context) => Padding(padding: const EdgeInsets.only(bottom: 6),
    child: Text(text, style: Theme.of(context).textTheme.titleSmall!.copyWith(fontSize: 14, color: warm ? Tone.of(context).warn : Tone.of(context).dim)));
}

/// 연한 회색 면.
class Block extends StatelessWidget {
  const Block({super.key, required this.children, this.warm = false, this.padding = const EdgeInsets.all(20), this.onTap});
  final List<Widget> children;
  final bool warm;
  final EdgeInsets padding;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final t = Tone.of(context);
    final box = Container(
      margin: onTap == null ? const EdgeInsets.only(bottom: 12) : null, padding: padding,
      decoration: BoxDecoration(color: warm ? t.warnSoft : t.soft, borderRadius: BorderRadius.circular(20)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children));
    return onTap == null ? box : Padding(padding: const EdgeInsets.only(bottom: 12), child: Press(onTap: onTap, child: box));
  }
}

class Pair extends StatelessWidget {
  const Pair(this.left, this.right, {super.key});
  final Widget left, right;

  @override
  Widget build(BuildContext context) => Row(children: [Expanded(child: left), const Gap(10), Expanded(child: right)]);
}

/// 이름과 값 한 줄.
class Fact extends StatelessWidget {
  const Fact(this.name, this.value, {super.key, this.strong = false});
  final String name, value;
  final bool strong;

  @override
  Widget build(BuildContext context) {
    final s = Theme.of(context).textTheme;
    return Padding(padding: const EdgeInsets.symmetric(vertical: 5), child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Expanded(child: Text(name, style: strong ? s.titleMedium : s.bodyMedium!.copyWith(color: Tone.of(context).dim))), const Gap(12),
      Expanded(child: Text(value, textAlign: TextAlign.end, style: strong ? s.titleMedium : s.bodyLarge!.copyWith(height: 1.4)))]));
  }
}

/* 누르는 것 */

/// 누르면 살짝 작아진다. 키보드와 읽기 도구는 InkWell이 맡는다.
class Press extends StatefulWidget {
  const Press({super.key, required this.child, this.onTap, this.radius = 20});
  final Widget child;
  final VoidCallback? onTap;
  final double radius;

  @override
  State<Press> createState() => _PressState();
}

class _PressState extends State<Press> {
  bool down = false;

  @override
  Widget build(BuildContext context) => AnimatedScale(
    scale: down && widget.onTap != null ? .97 : 1, duration: ms(context, 140), curve: curve,
    child: Material(type: MaterialType.transparency, child: InkWell(
      onTap: widget.onTap, borderRadius: BorderRadius.circular(widget.radius), hoverColor: Colors.transparent,
      focusColor: Tone.of(context).marker.withValues(alpha: .5),
      onHighlightChanged: (v) => setState(() => down = v), child: widget.child)));
}

class _Button extends StatelessWidget {
  const _Button(this.text, this.onTap, this.back, this.front, {this.busy = false, this.icon});
  final String text;
  final VoidCallback? onTap;
  final Color back, front;
  final bool busy;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final on = onTap != null && !busy;
    return Semantics(button: true, enabled: on, child: Press(onTap: on ? onTap : null, radius: 16, child: AnimatedOpacity(
      opacity: on || busy ? 1 : .4, duration: ms(context, 140),
      child: Container(
        constraints: const BoxConstraints(minHeight: 56), alignment: Alignment.center, padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(color: back, borderRadius: BorderRadius.circular(16)),
        child: busy
          ? SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2.4, color: front, semanticsLabel: '기다리는 중'))
          : Row(mainAxisAlignment: MainAxisAlignment.center, mainAxisSize: MainAxisSize.min, children: [
              if (icon != null) ...[Icon(icon, size: 20, color: front), const Gap(8)],
              Flexible(child: Text(text, textAlign: TextAlign.center, style: Theme.of(context).textTheme.labelLarge!.copyWith(color: front)))])))));
  }
}

class Main extends StatelessWidget {
  const Main(this.text, this.onTap, {super.key, this.busy = false});
  final String text;
  final VoidCallback? onTap;
  final bool busy;

  @override
  Widget build(BuildContext context) => _Button(text, onTap, Tone.of(context).ink, Tone.of(context).onInk, busy: busy);
}

class Soft extends StatelessWidget {
  const Soft(this.text, this.onTap, {super.key, this.raised = false, this.busy = false, this.icon});
  final String text;
  final VoidCallback? onTap;
  final bool raised, busy;
  final IconData? icon;

  @override
  Widget build(BuildContext context) =>
      _Button(text, onTap, raised ? Tone.of(context).raised : Tone.of(context).soft, Tone.of(context).ink, busy: busy, icon: icon);
}

class Plain extends StatelessWidget {
  const Plain(this.text, this.onTap, {super.key});
  final String text;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => TextButton(onPressed: onTap,
    style: TextButton.styleFrom(minimumSize: const Size(48, 48), foregroundColor: Tone.of(context).dim), child: Text(text, style: Theme.of(context).textTheme.titleSmall!.copyWith(color: Tone.of(context).dim)));
}

/// 제목, 설명, 오른쪽 값과 꺾쇠로 된 줄.
class Go extends StatelessWidget {
  const Go(this.title, this.onTap, {super.key, this.note, this.topic, this.value, this.tail, this.inset = 0, this.light = false});
  final String title;
  final String? note, topic, value;
  final VoidCallback? onTap;
  final Widget? tail;
  final double inset;
  final bool light; // 설정처럼 값이 있는 줄과 없는 줄이 섞이면 굵기를 맞춘다

  @override
  Widget build(BuildContext context) {
    final s = Theme.of(context).textTheme;
    final t = Tone.of(context);
    return Press(onTap: onTap, radius: 12, child: Padding(padding: EdgeInsets.symmetric(vertical: 12, horizontal: inset), child: ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 28), child: Row(children: [
        Expanded(flex: note == null ? 2 : 3, child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (topic != null) Text(topic!, style: s.titleSmall!.copyWith(fontSize: 13, color: t.warn)),
          Text(keep(title), semanticsLabel: title, style: value == null && !light ? s.titleMedium : s.bodyLarge),
          if (note != null) Padding(padding: const EdgeInsets.only(top: 2), child: Text(keep(note!), semanticsLabel: note, style: s.bodySmall))])),
        if (value != null) Expanded(flex: note == null ? 3 : 2, child: Padding(padding: const EdgeInsets.only(left: 12),
          child: Text(value!, textAlign: TextAlign.end, maxLines: 2, overflow: TextOverflow.ellipsis, style: s.bodyMedium!.copyWith(color: t.dim)))),
        ?tail,
        if (onTap != null && tail == null) Padding(padding: const EdgeInsets.only(left: 8), child: Icon(Icons.chevron_right_rounded, size: 24, color: t.dim)),
      ]))));
  }
}

/// 목록을 거르는 작은 단추.
class Chip2 extends StatelessWidget {
  const Chip2(this.text, this.on, this.onTap, {super.key});
  final String text;
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = Tone.of(context);
    return Semantics(selected: on, button: true, child: Press(radius: 12, onTap: onTap, child: AnimatedContainer(duration: ms(context, 180),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11), decoration: BoxDecoration(color: on ? t.ink : t.soft, borderRadius: BorderRadius.circular(12)),
      child: Text(text, style: Theme.of(context).textTheme.titleSmall!.copyWith(color: on ? t.onInk : t.ink)))));
  }
}

/// 여럿 가운데 고르는 줄. 고르면 테두리와 체크가 생긴다.
class Pick extends StatelessWidget {
  const Pick(this.text, this.on, this.onTap, {super.key, this.note, this.raised = false});
  final String text;
  final String? note;
  final bool on, raised;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = Tone.of(context), back = raised ? t.raised : t.soft;
    return Padding(padding: const EdgeInsets.only(bottom: 10), child: Semantics(selected: on, button: true, child: Press(onTap: onTap, radius: 16, child: AnimatedContainer(
      duration: ms(context, 180), curve: curve, padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 17),
      decoration: BoxDecoration(color: back, borderRadius: BorderRadius.circular(16), border: Border.all(width: 1.5, color: on ? t.ink : back)),
      child: Row(children: [
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(text, style: Theme.of(context).textTheme.titleMedium),
          if (note != null) Text(note!, style: Theme.of(context).textTheme.bodySmall)])),
        AnimatedScale(scale: on ? 1 : 0, duration: ms(context, 180), curve: curve, child: Icon(Icons.check_rounded, color: t.accent))])))));
  }
}

class Agree extends StatelessWidget {
  const Agree(this.text, this.on, this.onChanged, {super.key, this.more});
  final String text;
  final bool on;
  final ValueChanged<bool> onChanged;
  final VoidCallback? more;

  @override
  Widget build(BuildContext context) => Row(children: [
    Expanded(child: MergeSemantics(child: InkWell(onTap: () => onChanged(!on), child: Row(children: [
      Checkbox(value: on, onChanged: (v) => onChanged(v ?? false), activeColor: Tone.of(context).ink, side: BorderSide(color: Tone.of(context).dim, width: 1.5)),
      Expanded(child: Text(text, style: Theme.of(context).textTheme.bodyMedium))])))),
    if (more != null) Plain('보기', more)]);
}

class Field extends StatelessWidget {
  const Field(this.label, this.at, {super.key, this.hint, this.error, this.number = false, this.hidden = false, this.raised = false, this.lines = 1, this.max = 200, this.onDone, this.onChanged, this.auto = false, this.fill});
  final String label;
  final TextEditingController at;
  final String? hint, error;
  final bool number, hidden, raised, auto;
  final int lines, max;
  final VoidCallback? onDone;
  final ValueChanged<String>? onChanged;
  final List<String>? fill;

  @override
  Widget build(BuildContext context) => Padding(padding: const EdgeInsets.only(bottom: 14), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
    if (label.isNotEmpty) ExcludeSemantics(child: Label(label)),
    Semantics(label: label.isEmpty ? hint : label, child: TextField(
      controller: at, obscureText: hidden, minLines: 1, maxLines: hidden ? 1 : lines, autofocus: auto, autofillHints: fill, onChanged: onChanged,
      keyboardType: number ? const TextInputType.numberWithOptions(decimal: true) : lines > 1 ? TextInputType.multiline : null,
      inputFormatters: [LengthLimitingTextInputFormatter(max)], style: Theme.of(context).textTheme.bodyLarge!.copyWith(height: 1.4),
      onSubmitted: onDone == null ? null : (_) => onDone!(),
      decoration: InputDecoration(hintText: hint, errorText: error, fillColor: raised ? Tone.of(context).raised : null)))]));
}

/* 움직임 */

/// 화면이 열릴 때 위에서부터 차례로 떠오른다.
class Rise extends StatefulWidget {
  const Rise(this.order, {super.key, required this.child});
  final int order;
  final Widget child;

  @override
  State<Rise> createState() => _RiseState();
}

class _RiseState extends State<Rise> with SingleTickerProviderStateMixin {
  late final _wait = min(widget.order, 8) * 40;
  late final _move = AnimationController(vsync: this, duration: Duration(milliseconds: 320 + _wait));
  late final _in = CurvedAnimation(parent: _move, curve: Interval(_wait / (320 + _wait), 1, curve: curve));
  bool _begun = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_begun) return;
    _begun = true;
    MediaQuery.disableAnimationsOf(context) ? _move.value = 1 : _move.forward();
  }

  @override
  void dispose() {
    _in.dispose();
    _move.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(opacity: _in, child: AnimatedBuilder(animation: _in, child: widget.child,
    builder: (_, child) => Transform.translate(offset: Offset(0, 14 * (1 - _in.value)), child: child)));
}

/// 금액이 바뀌면 숫자가 이어서 올라가거나 내려간다.
class Amount extends StatelessWidget {
  const Amount(this.value, this.show, {super.key, this.style});
  final num value;
  final String Function(num) show;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) => Semantics(label: show(value), excludeSemantics: true, child: TweenAnimationBuilder<double>(
    tween: Tween(end: value.toDouble()), duration: ms(context, 280), curve: curve,
    builder: (_, v, _) => FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text(show(v.round()), style: (style ?? Theme.of(context).textTheme.displaySmall)!.copyWith(fontFeatures: const [FontFeature.tabularFigures()])))));
}

/// 틀렸을 때 좌우로 흔들린다. times가 늘 때마다 한 번.
class Shake extends StatelessWidget {
  const Shake(this.times, {super.key, required this.child});
  final int times;
  final Widget child;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(begin: 0, end: times.toDouble()), duration: ms(context, 300), child: child,
    builder: (_, v, child) => Transform.translate(offset: Offset(sin(v % 1 * pi * 4) * 7, 0), child: child));
}

/// 끝났을 때 그려지는 체크.
class Done extends StatelessWidget {
  const Done({super.key});

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(begin: 0, end: 1), duration: ms(context, 400), curve: curve,
    builder: (c, v, _) => CustomPaint(size: const Size(56, 56), painter: _Check(v, Tone.of(c).accent)));
}

class _Check extends CustomPainter {
  _Check(this.part, this.color);
  final double part;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()..moveTo(size.width * .1, size.height * .54)..lineTo(size.width * .38, size.height * .8)..lineTo(size.width * .92, size.height * .22);
    final m = path.computeMetrics().first;
    canvas.drawPath(m.extractPath(0, m.length * part), Paint()..color = color..style = PaintingStyle.stroke..strokeWidth = 7);
  }

  @override
  bool shouldRepaint(_Check old) => old.part != part || old.color != color;
}

/// 문장 가운데 mark 부분에 형광펜을 긋는다. mark가 없으면 문장 전체.
class Marked extends StatelessWidget {
  const Marked(this.text, {super.key, this.mark, this.style});
  final String text;
  final String? mark;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    final base = style ?? Theme.of(context).textTheme.bodyLarge!;
    final at = mark == null ? 0 : text.indexOf(mark!);
    final from = max(at, 0), to = at < 0 ? 0 : at + (mark ?? text).length;
    final span = TextSpan(style: base, children: [
      TextSpan(text: text.substring(0, from)),
      TextSpan(text: text.substring(from, to), style: const TextStyle(fontWeight: FontWeight.w600)),
      TextSpan(text: text.substring(to))]);
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1), duration: ms(context, 600), curve: Curves.easeInOutCubic, child: Text.rich(span),
      builder: (c, v, child) => CustomPaint(painter: _Pen(span, from, to, v, Tone.of(c).marker, MediaQuery.textScalerOf(c)), child: child));
  }
}

class _Pen extends CustomPainter {
  _Pen(this.span, this.from, this.to, this.part, this.color, this.scaler);
  final TextSpan span;
  final int from, to;
  final double part;
  final Color color;
  final TextScaler scaler;

  @override
  void paint(Canvas canvas, Size size) {
    if (to <= from) return;
    final text = TextPainter(text: span, textDirection: TextDirection.ltr, textScaler: scaler)..layout(maxWidth: size.width);
    final boxes = text.getBoxesForSelection(TextSelection(baseOffset: from, extentOffset: to));
    var left = boxes.fold(0.0, (sum, b) => sum + b.right - b.left) * part;
    for (final b in boxes) {
      if (left <= 0) break;
      final h = b.bottom - b.top;
      canvas.drawRect(Rect.fromLTRB(b.left, b.top + h * .55, b.left + min(left, b.right - b.left), b.bottom - h * .1), Paint()..color = color);
      left -= b.right - b.left;
    }
    text.dispose();
  }

  @override
  bool shouldRepaint(_Pen old) => old.part != part || old.color != color || old.from != from || old.to != to || old.span != span;
}

/* 로고: 약관의 '다만' 줄처럼, P 안쪽에 짧은 줄 하나 */

class Mark extends StatelessWidget {
  const Mark({super.key, this.size = 24});
  final double size;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(child: CustomPaint(size: Size.square(size), painter: _Logo(Tone.of(context).ink, Tone.of(context).accent)));
}

class _Logo extends CustomPainter {
  _Logo(this.ink, this.accent);
  final Color ink, accent;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 48);
    final pen = Paint()..style = PaintingStyle.stroke..strokeWidth = 7..color = ink;
    canvas.drawPath(Path()..moveTo(11, 44)..lineTo(11, 7)..lineTo(27, 7)..arcToPoint(const Offset(27, 30), radius: const Radius.circular(11.5)), pen);
    canvas.drawLine(const Offset(27, 30), const Offset(19, 30), pen..color = accent);
  }

  @override
  bool shouldRepaint(_Logo old) => old.ink != ink;
}

class Brand extends StatelessWidget {
  const Brand({super.key});

  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, children: [
    const Mark(size: 24), const Gap(5),
    Text('Proviso', style: Theme.of(context).textTheme.titleLarge!.copyWith(fontWeight: FontWeight.w600, letterSpacing: -.7))]);
}
