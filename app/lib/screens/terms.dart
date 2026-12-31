// 약관 풀이: 결과, 조항, 환불 계산, 물어볼 말, 해지 알림.
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../calc.dart';
import '../session.dart';
import '../ui.dart';
import 'coach.dart';
import 'files.dart';

void openTerms(BuildContext c) => go(c, Upload(
  title: '어떤 약관을\n풀어 볼까요?', hint: '헬스장, 자취방, 보험 약관처럼 사인하기 전에 받은 문서면 돼요.', reading: '약관을 읽고 있어요',
  sample: () => sampleTerms(c),
  read: (docs, stop) async {
    final d = docs.single;
    final body = await session.api.upload('terms', d.name, d.bytes, fields: {'masks': d.sent, 'consent': 'true'}, stop: stop) as Json;
    final title = body['company'] as String? ?? d.name;
    int? id;
    try {
      id = await session.record('terms', title, body);
    } on Problem {
      // 기록하지 못해도 방금 읽은 결과는 보여 준다
    }
    return TermsResult(body, id: id, doc: d);
  }));

Future<void> sampleTerms(BuildContext c) async {
  try {
    final body = await session.api.get('terms/sample') as Json;
    final doc = Doc.sample(body.remove('file') as Json);
    if (c.mounted) go(c, TermsResult(body, doc: doc));
  } on Problem catch (e) {
    if (c.mounted) toast(c, e.message);
  }
}

const _counts = ['', '한', '두', '세', '네', '다섯', '여섯', '일곱', '여덟', '아홉', '열'];
/// 사진에는 대조할 글자가 없다. 풀이는 보여 주되 맞춰 보지 못했다고 적는다.
bool usable(Json c) => c['status'] == 'matched' || c['status'] == 'photo';
String kinds(int n) => n < _counts.length ? '${_counts[n]} 가지' : '$n가지';

class TermsResult extends StatefulWidget {
  const TermsResult(this.body, {super.key, this.id, this.doc});
  final Json body;
  final int? id;
  final Doc? doc; // 방금 올렸을 때만 있다. 기록에서 열면 원문 그림이 없다

  @override
  State<TermsResult> createState() => _TermsResultState();
}

class _TermsResultState extends State<TermsResult> {
  int? get id => widget.id;
  bool rest = false;

  Json get body => widget.body;

  Future<void> _remind() async {
    final day = await go<DateTime>(context, Remind(body));
    if (day == null) return;
    body['remind'] = iso(day);
    try {
      await session.update(id, body);
      if (mounted) toast(context, id == null || !session.keep ? '기록 저장을 꺼 두어 홈에는 나오지 않아요' : '홈에서도 남은 날을 알려 드려요');
    } on Problem catch (e) {
      if (mounted) toast(context, e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = Theme.of(context).textTheme;
    final clauses = (body['clauses'] as List).cast<Json>();
    final first = [for (final c in clauses) if (usable(c) && c['first'] == true) c];
    final unsure = [for (final c in clauses) if (!usable(c)) c];
    final photo = clauses.any((c) => c['status'] == 'photo');
    final others = [for (final c in clauses) if (usable(c) && c['first'] != true) c];
    final asks = [for (final c in clauses) if (c['ask'] is String) c['ask'] as String];
    final refund = Refund.of(body['facts'] as Json);
    Widget row(Json c) => Go(c['title'] as String, () => _open(c), topic: '${c['topic']}', note: c['article'] as String?);
    return Screen(title: body['company'] as String? ?? '약관 풀이',
      bottom: Pair(Soft('해지 알림', _remind), Main('AI 코치에게 묻기', () => go(context, Coach(body, id: id)))),
      children: [
        Head(unsure.isNotEmpty && unsure.length == clauses.length ? '원문에서 확인한\n조항이 없어요' : first.isEmpty ? '돈이나 기한이 걸린\n조항은 찾지 못했어요' : '먼저 볼 조항은\n${kinds(first.length)}예요', note: body['example'] == true ? '프로비소가 만든 예시 약관이에요.' : null),
        if (photo) Block(warm: true, children: [Text('사진에서 읽은 내용이에요', style: s.titleMedium), const Gap(4),
          Note('옮긴 문장이 맞는지 자동으로 맞춰 보지 못했어요. 사인하기 전에 사진과 비교해 주세요.', big: true)]),
        for (final c in first) row(c),
        if (first.isNotEmpty) const Gap(16),
        if (refund != null) Block(onTap: () => go(context, RefundView(body['facts'] as Json)), children: [
          Text('${refund.zeroDay}일째부터는 돌려받을 돈이 없어요', style: s.titleMedium), const Gap(4),
          Note('낸 돈 ${won(refund.fee)}, 위약금 ${num2(refund.percent)}%, 하루 ${won(refund.daily)}으로 계산했어요'), const Gap(16),
          SizedBox(height: 88, child: Slope(refund, refund.zeroDay))]),
        if (unsure.isNotEmpty) Block(warm: true, children: [
          Text('직접 확인할 조항 ${unsure.length}개', style: s.titleMedium), const Gap(4),
          Note('풀이에 맞는 문장을 원문에서 찾지 못했어요', big: true), const Gap(8),
          for (final c in unsure) Go('${c['article'] ?? c['topic']}', () => _open(c), light: true)]),
        if (asks.isNotEmpty) Go('업체에 물어볼 말', () => go(context, Asks(asks)), value: '${asks.length}개'),
        if (others.isNotEmpty) Go('나머지 조항 ${others.length}개', () => setState(() => rest = !rest), note: '눈에 띄는 조건이 없는 조항이에요',
          tail: AnimatedRotation(turns: rest ? .5 : 0, duration: ms(context, 240), curve: curve, child: const Icon(Icons.expand_more_rounded))),
        AnimatedSize(duration: ms(context, 240), curve: curve, alignment: Alignment.topCenter, child: Column(children: [if (rest) for (final c in others) row(c)])),
        const Gap(16),
        Note('AI가 풀어 쓴 내용이에요. 법률 판단은 아니에요.'),
      ]);
  }

  void _open(Json c) => go(context, Clause(c, body['facts'] as Json, widget.doc));
}

class Clause extends StatelessWidget {
  const Clause(this.clause, this.facts, this.doc, {super.key});
  final Json clause, facts;
  final Doc? doc;

  /// 환불 계산에 쓴 문장이 든 조항이면 그래프도 보여 준다.
  bool get _pays {
    String tight(Object? t) => '$t'.replaceAll(RegExp(r'\s'), '');
    final here = tight(clause['quote']);
    return [for (final k in ['penalty', 'daily']) if (facts[k] != null) tight((facts[k] as Json)['quote'])].any((q) => here.contains(q) || q.contains(here));
  }

  @override
  Widget build(BuildContext context) {
    final s = Theme.of(context).textTheme, t = Tone.of(context);
    final matched = clause['status'] == 'matched', photo = clause['status'] == 'photo';
    final refund = _pays && matched ? Refund.of(facts) : null;
    final d = doc;
    final buttons = [
      if ((matched || photo) && d != null) Soft(photo ? '사진 보기' : '원문 보기', () => go(context, Source(d, clause, quote: clause['quote'] as String, note: photo ? '사진에 이 문장이 있는지 봐 주세요' : '풀이에 쓴 문장을 그대로 찾았어요'))),
      if (clause['ask'] is String) Main('물어볼 말', () => go(context, Asks([clause['ask'] as String])))];
    return Screen(title: '${clause['article'] ?? clause['topic']}',
      bottom: buttons.isEmpty ? null : buttons.length == 2 ? Pair(buttons[0], buttons[1]) : buttons.single,
      children: [
        Label('${clause['topic']}', warm: true),
        Head(clause['title'] as String), Text(clause['easy'] as String, style: s.bodyLarge), const Gap(24),
        if (refund != null) ...[RefundBox(refund), const Gap(12)],
        Block(warm: !matched, children: [
          Label(matched ? '약관에 적힌 문장' : photo ? '사진에서 읽은 문장' : '원문에서 찾지 못한 문장'),
          matched ? Marked('${clause['quote']}', style: s.bodyLarge!.copyWith(height: 1.75)) : Text('${clause['quote']}', style: s.bodyLarge), const Gap(12),
          Text(matched ? '${clause['page']}쪽 · 원문과 일치' : photo ? '${clause['page']}쪽 · 자동으로 맞춰 보지 못했어요. 사진과 비교해 주세요.' : 'AI가 잘못 옮겼을 수 있어요. 문서에서 이 내용을 직접 확인해 주세요.', style: s.bodySmall!.copyWith(color: matched ? t.ok : t.warn))])]);
  }
}

class RefundView extends StatelessWidget {
  const RefundView(this.facts, {super.key});
  final Json facts;

  @override
  Widget build(BuildContext context) => Screen(title: '환불 계산', children: [
    const Head('며칠 다니고\n그만두나요?'), RefundBox(Refund.of(facts)!), const Gap(12),
    for (final (key, name) in const [('fee', '낸 돈'), ('penalty', '위약금'), ('daily', '하루 이용료')]) if (facts[key] != null)
      Block(children: [Label('$name · ${facts[key]['page']}쪽'), Text('${facts[key]['quote']}', style: Theme.of(context).textTheme.bodyLarge)])]);
}

/// 그만두는 날을 움직이면 돌려받을 돈이 바로 바뀐다.
class RefundBox extends StatefulWidget {
  const RefundBox(this.refund, {super.key});
  final Refund refund;

  @override
  State<RefundBox> createState() => _RefundBoxState();
}

class _RefundBoxState extends State<RefundBox> {
  late int days = min(30, widget.refund.zeroDay);

  @override
  Widget build(BuildContext context) {
    final r = widget.refund, t = Tone.of(context), last = max(1, (r.zeroDay * 1.2).ceil());
    return Block(children: [
      Label('$days일 이용하고 그만두면'), Amount(r.after(days), won), const Gap(20),
      SizedBox(height: 130, child: Slope(r, days)),
      Slider(value: days.toDouble(), min: 0, max: last.toDouble(), divisions: last, activeColor: t.ink, inactiveColor: t.line, semanticFormatterCallback: (v) => '${v.round()}일', onChanged: (v) => setState(() => days = v.round())), const Gap(8),
      Fact('낸 돈', won(r.fee)), Fact('위약금 ${num2(r.percent)}%', won(-r.penalty)), Fact('$days일 이용료 (하루 ${won(r.daily)})', won(-r.daily * days)),
      Divider(color: t.line, height: 20), Fact('돌려받을 돈', won(r.after(days)), strong: true), const Gap(6),
      Note('약관에 적힌 금액으로만 계산했어요. 실제로 받는 돈은 업체와 확인하세요.')]);
  }
}

/// 날마다 줄어드는 환불금.
class Slope extends StatelessWidget {
  const Slope(this.refund, this.day, {super.key});
  final Refund refund;
  final int day;

  @override
  Widget build(BuildContext context) {
    final t = Tone.of(context);
    return Semantics(label: '첫날 ${won(refund.after(0))}에서 ${refund.zeroDay}일째 0원까지 줄어드는 그래프', child: TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1), duration: ms(context, 600), curve: curve,
      builder: (c, v, _) => CustomPaint(size: Size.infinite, painter: _Line(refund, day, v, t, Theme.of(c).textTheme.bodySmall!.copyWith(fontSize: 13)))));
  }
}

class _Line extends CustomPainter {
  _Line(this.r, this.day, this.part, this.t, this.text);
  final Refund r;
  final int day;
  final double part;
  final Tone t;
  final TextStyle text;

  @override
  void paint(Canvas canvas, Size size) {
    final last = max(1, r.zeroDay * 1.2), top = max(1, r.after(0)), h = size.height - 24;
    Offset at(num d) => Offset(d / last * size.width, 8 + (1 - r.after(d.ceil()) / top) * (h - 8));
    canvas.drawLine(Offset(0, h), Offset(size.width, h), Paint()..color = t.line..strokeWidth = 1);
    final path = Path()..moveTo(0, at(0).dy)..lineTo(at(r.zeroDay).dx, h)..lineTo(size.width, h);
    final m = path.computeMetrics().first;
    canvas.drawPath(m.extractPath(0, m.length * part), Paint()..color = t.accent..style = PaintingStyle.stroke..strokeWidth = 3..strokeJoin = StrokeJoin.round);
    if (part == 1) {
      final p = at(min(day, last));
      canvas.drawCircle(p, 7, Paint()..color = t.soft);
      canvas.drawCircle(p, 5, Paint()..color = t.accent);
    }
    void write(String s, double x, [bool center = false]) {
      final p = TextPainter(text: TextSpan(text: s, style: text), textDirection: TextDirection.ltr)..layout();
      p.paint(canvas, Offset((center ? x - p.width / 2 : x).clamp(0, max(0, size.width - p.width)), h + 5));
      p.dispose();
    }
    write('첫날', 0);
    write('${r.zeroDay}일째 0원', at(r.zeroDay).dx, true);
  }

  @override
  bool shouldRepaint(_Line old) => old.day != day || old.part != part || old.t != t;
}

class Asks extends StatelessWidget {
  const Asks(this.asks, {super.key});
  final List<String> asks;

  @override
  Widget build(BuildContext context) => Screen(
    bottom: Main(asks.length > 1 ? '모두 복사' : '복사', () => copy(context, asks.join('\n'))),
    children: [
      const Head('사인하기 전에\n물어보세요', note: '문자나 메신저에 그대로 붙여 넣을 수 있어요. 답은 글로 받아 두세요.'),
      for (final a in asks) Block(children: [Text(a, style: Theme.of(context).textTheme.bodyLarge)])]);
}

/// 해지를 알려야 하는 날을 캘린더 파일로 만든다. 알릴 날을 돌려준다.
class Remind extends StatefulWidget {
  const Remind(this.body, {super.key});
  final Json body;

  @override
  State<Remind> createState() => _RemindState();
}

class _RemindState extends State<Remind> {
  int? _fact(String k) => ((widget.body['facts'] as Json)[k] as Map?)?['value'] as int?;
  late int notice = _fact('notice') ?? 7;
  late DateTime end = () {
    final n = today(), months = _fact('term') ?? 12, last = DateTime(n.year, n.month + months + 1, 0).day;
    return DateTime(n.year, n.month + months, min(n.day, last));
  }();
  int before = 3;
  bool saved = false;

  DateTime get day => DateTime(end.year, end.month, end.day - notice);

  Future<void> _save() async {
    final name = widget.body['company'] as String? ?? '계약';
    final text = calendar(title: '$name 해지 알리는 날', note: '${korean(end)}에 끝나는 계약이에요. 이어 가지 않으려면 오늘까지 알려 주세요.', day: day, before: before);
    if (await save(context, '$name 해지 알림.ics', Uint8List.fromList(utf8.encode(text)), 'text/calendar') && mounted) setState(() => saved = true);
  }

  @override
  Widget build(BuildContext context) {
    final s = Theme.of(context).textTheme, late = day.isBefore(today());
    if (saved) {
      return Screen(bottom: Main('확인', () => Navigator.pop(context, day)), children: [const Gap(56), const Center(child: Done()), const Gap(24),
        Text('캘린더 파일을 만들었어요', textAlign: TextAlign.center, style: s.titleLarge), const Gap(8),
        Text('받은 파일을 열면 ${korean(day)} 일정과 $before일 전 알림이 들어가요.', textAlign: TextAlign.center, style: s.bodyMedium)]);
    }
    return Screen(title: '해지 알림', bottom: Main('캘린더 파일 만들기', late ? null : _save), children: [
      Head(late ? '알릴 날이\n이미 지났어요' : '${day.month}월 ${day.day}일까지\n알리면 돼요', note: korean(day)),
      Block(children: [
        Go('계약이 끝나는 날', () async {
          final d = await pickDay(context, end);
          if (d != null) setState(() => end = d);
        }, value: korean(end)),
        Note(_fact('term') == null ? '약관에서 기간을 찾지 못해 1년 뒤로 넣었어요. 계약서를 보고 고쳐 주세요.' : '오늘 시작하는 계약으로 보고 넣었어요. 다르면 고쳐 주세요.')]),
      Block(children: [
        _row('알릴 날', '$notice일 전', () => setState(() => notice--), () => setState(() => notice++), notice > 0),
        Note(_fact('notice') == null ? '약관에서 찾지 못한 값이에요. 계약서를 보고 고쳐 주세요.' : '약관에 적힌 값이에요.'), const Gap(12),
        _row('미리 알림', '$before일 전', () => setState(() => before--), () => setState(() => before++), before > 0)])]);
  }

  Widget _row(String name, String text, VoidCallback less, VoidCallback more, bool can) => Row(children: [
    Expanded(child: Text(name, style: Theme.of(context).textTheme.titleMedium)), Count(name, text, less: can ? less : null, more: more)]);
}
