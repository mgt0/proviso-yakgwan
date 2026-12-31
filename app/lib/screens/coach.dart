// AI 코치. ChatGPT처럼 질문은 오른쪽 말풍선, 답은 본문으로 둔다 [D-20261231-24].
import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../calc.dart';
import '../session.dart';
import '../ui.dart';
import 'terms.dart';

/// 홈에서 여는 코치. 푼 약관이 여럿이면 고른다.
void openCoach(BuildContext c) {
  final list = session.records.where((r) => r['kind'] == 'terms').toList();
  void open(Json r) => go(c, Coach(r['body'] as Json, id: r['id'] as int));
  if (list.length == 1) return open(list.single);
  if (list.isNotEmpty) {
    panel<void>(c, (p) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text('어떤 약관을 물어볼까요?', style: Theme.of(p).textTheme.titleLarge), const Gap(12),
      for (final r in list) Go('${r['title']}', () {
        Navigator.pop(p);
        open(r);
      }, note: ((r['body'] as Json)['talk'] as List? ?? const []).where((m) => m['role'] == 'user').lastOrNull?['text'] as String?)]));
    return;
  }
  panel<void>(c, (p) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
    Text('어떤 약관을 물어볼까요?', style: Theme.of(p).textTheme.titleLarge), const Gap(8),
    Text('코치는 풀어 둔 약관 안에서만 답해요. 먼저 약관을 올려 주세요.', style: Theme.of(p).textTheme.bodyMedium), const Gap(24),
    Pair(Soft('예시로 보기', () {
      Navigator.pop(p);
      sampleTerms(c);
    }), Main('약관 올리기', () {
      Navigator.pop(p);
      openTerms(c);
    }))]));
}

class Coach extends StatefulWidget {
  const Coach(this.body, {super.key, this.id});
  final Json body;
  final int? id; // 있으면 대화를 약관 기록에 함께 남긴다

  @override
  State<Coach> createState() => _CoachState();
}

class _CoachState extends State<Coach> {
  static bool agreed = false; // 앱을 켠 동안 한 번만 묻는다
  final at = TextEditingController(), scroll = ScrollController();
  late final talk = <Json>[...((widget.body['talk'] ?? const []) as List).cast<Json>()]; // {role, text, known, steps, source}
  Completer<void>? stop;
  String? failed;

  List<Json> get ready => ((widget.body['coach'] ?? const []) as List).cast<Json>();
  List<Json> get given => (widget.body['clauses'] as List).cast<Json>();
  bool get waiting => stop != null;

  @override
  void dispose() {
    stop?.complete();
    at.dispose();
    scroll.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    if (talk.isNotEmpty) _down();
  }

  /// 마지막 40마디만 남긴다. 서버가 기록 하나의 크기를 막는다.
  Future<void> _keep() async {
    widget.body['talk'] = talk.length > 40 ? talk.sublist(talk.length - 40) : [...talk];
    try {
      await session.update(widget.id, widget.body);
    } on Problem {
      // 남기지 못해도 화면의 대화는 그대로다
    }
  }

  Future<void> _ask(String text) async {
    final said = text.trim();
    if (said.isEmpty || waiting) return;
    final known = ready.where((q) => q['question'] == said).firstOrNull;
    if (known == null && !await _agree()) return;
    if (!mounted) return;
    at.clear();
    setState(() => talk.add({'role': 'user', 'text': said}));
    await _answer(known);
  }

  Future<bool> _agree() async => agreed = agreed || await sure(context, '코치에게 보낼까요?',
    '질문과 약관 조항이 Google의 Gemini로 가요. Google이 제품을 개선하는 데 쓰고 담당자가 읽을 수 있어요. 이름이나 연락처는 적지 마세요. 만 18세 이상만 쓸 수 있어요.', '동의하고 보내기');

  Future<void> _answer([Json? known]) async {
    final mine = stop = Completer<void>();
    setState(() => failed = null);
    _down();
    try {
      final Json got;
      if (known != null) {
        await Future.any([Future<void>.delayed(const Duration(milliseconds: 500)), mine.future]);
        if (mine.isCompleted) throw Problem('STOPPED', '');
        got = known;
      } else {
        var recent = talk.length > 19 ? talk.sublist(talk.length - 19) : talk;
        if (recent.first['role'] != 'user') recent = recent.sublist(1);
        final clauses = [for (final c in given.take(120)) if (usable(c)) {'article': c['article'], 'quote': c['quote'], 'page': c['page']}];
        if (clauses.isEmpty) throw Problem('NO_CLAUSE', '원문에서 확인한 조항이 없어 답할 수 없어요.');
        got = await session.api.post('coach', {
          'clauses': clauses,
          'talk': [for (final m in recent) {'role': m['role'], 'text': m['text']}], 'consent': true}, stop: mine.future) as Json;
      }
      if (!mounted) return;
      setState(() => talk.add({...got, 'role': 'assistant', 'text': got['answer']}));
      _keep();
    } on Problem catch (e) {
      if (mounted) setState(() => failed = e.code == 'STOPPED' ? '답을 멈췄어요.' : e.message);
    } finally {
      stop = null;
      if (mounted) setState(() {});
      _down();
    }
  }

  /// 마지막 답을 지우고 같은 질문을 다시 보낸다.
  Future<void> _again() async {
    if (waiting) return;
    final asked = talk.lastWhere((m) => m['role'] == 'user')['text'];
    final known = ready.where((q) => q['question'] == asked).firstOrNull;
    if (known == null && !await _agree()) return;
    if (!mounted) return;
    if (talk.last['role'] == 'assistant') talk.removeLast();
    await _answer(known);
  }

  void _down() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (!mounted || !scroll.hasClients) return;
    final end = scroll.position.maxScrollExtent;
    MediaQuery.disableAnimationsOf(context) ? scroll.jumpTo(end) : scroll.animateTo(end, duration: const Duration(milliseconds: 300), curve: curve);
  });

  @override
  Widget build(BuildContext context) {
    final t = Tone.of(context), s = Theme.of(context).textTheme;
    return Screen(title: 'AI 코치', action: talk.isEmpty ? null : IconButton(tooltip: '새 대화', icon: Icon(Icons.edit_square, size: 21, color: t.ink), onPressed: waiting ? null : () => setState(() {
        talk.clear();
        failed = null;
        _keep();
      })),
      body: talk.isEmpty ? _empty(s) : ListView(controller: scroll, padding: const EdgeInsets.fromLTRB(20, 8, 20, 20), children: [
        for (final (i, m) in talk.indexed) m['role'] == 'user' ? _question(m['text'] as String, t, s) : _reply(m, i == talk.length - 1, t, s),
        if (waiting) const _Dots(),
        if (failed != null) Row(children: [Expanded(child: Text(failed!, style: s.bodyMedium!.copyWith(color: t.dim))), Plain('다시 보내기', _again)])]),
      bottom: _input(t, s));
  }

  Widget _empty(TextTheme s) {
    final asks = ready.isNotEmpty ? [for (final q in ready) q['question'] as String]
      : const ['중간에 그만두면 얼마를 돌려받아요?', '자동으로 연장돼요?', '언제까지 알려야 해요?', '사인하기 전에 뭘 물어봐야 해요?'];
    return Center(child: SingleChildScrollView(padding: const EdgeInsets.all(20), child: Column(children: [
      const Rise(0, child: Mark(size: 40)), const Gap(16),
      Rise(1, child: Text('무엇이 궁금하세요?', style: s.headlineSmall)), const Gap(8),
      Rise(2, child: Text('${widget.body['company'] == null ? '올린 약관' : '${widget.body['company']} 약관'} 안에서만 답해요.\n없는 내용은 모른다고 하고, 법률 판단은 하지 않아요.', textAlign: TextAlign.center, style: s.bodySmall)), const Gap(28),
      for (final (i, q) in asks.indexed) Rise(i + 3, child: Padding(padding: const EdgeInsets.only(bottom: 8), child: Press(radius: 14, onTap: () => _ask(q), child: Container(
        width: double.infinity, padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14), decoration: BoxDecoration(border: Border.all(color: Tone.of(context).line), borderRadius: BorderRadius.circular(14)),
        child: Text(q, style: s.bodyMedium)))))])));
  }

  Widget _question(String text, Tone t, TextTheme s) => Align(alignment: Alignment.centerRight, child: Container(
    margin: const EdgeInsets.only(left: 48, top: 12, bottom: 20), padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 11),
    decoration: BoxDecoration(color: t.soft, borderRadius: BorderRadius.circular(22)), child: Text(text, style: s.bodyLarge)));

  Widget _reply(Json m, bool last, Tone t, TextTheme s) {
    final steps = (m['steps'] as List).cast<Json>(), source = m['source'] as Json?;
    Widget tool(String name, IconData icon, VoidCallback onTap) => IconButton(tooltip: name, onPressed: onTap, icon: Icon(icon, size: 19, color: t.dim));
    return Rise(0, child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      SelectableText(m['text'] as String, style: s.bodyLarge!.copyWith(height: 1.7)),
      if (steps.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 12), child: Column(children: [for (final p in steps) Fact('${p['label']}', '${p['amount']}')])),
      if (source != null) Container(margin: const EdgeInsets.only(top: 14), padding: const EdgeInsets.only(left: 14), decoration: BoxDecoration(border: Border(left: BorderSide(color: t.accent, width: 3))),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text([?source['article'], '${source['page']}쪽', if (given.any((c) => c['status'] == 'photo' && c['quote'] == source['quote'])) '사진에서 읽음'].join(' · '), style: s.titleSmall!.copyWith(fontSize: 14)), Note('${source['quote']}')])),
      Transform.translate(offset: const Offset(-12, 0), child: Row(children: [
        tool('답 복사', Icons.copy_rounded, () => copy(context, m['text'] as String)),
        if (last && !waiting) tool('다시 답하기', Icons.refresh_rounded, _again)])), const Gap(8)]));
  }

  Widget _input(Tone t, TextTheme s) => Column(mainAxisSize: MainAxisSize.min, children: [
    DecoratedBox(decoration: BoxDecoration(color: t.soft, borderRadius: BorderRadius.circular(28)), child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
      Expanded(child: Semantics(label: '질문', child: TextField(controller: at, minLines: 1, maxLines: 5, maxLength: 2000, textInputAction: TextInputAction.send, onSubmitted: _ask, style: s.bodyLarge!.copyWith(height: 1.4),
        decoration: const InputDecoration(hintText: '약관에 대해 물어보세요', counterText: '', filled: false, border: InputBorder.none, enabledBorder: InputBorder.none, focusedBorder: InputBorder.none, contentPadding: EdgeInsets.fromLTRB(20, 16, 8, 16))))),
      Padding(padding: const EdgeInsets.all(6), child: ValueListenableBuilder(valueListenable: at, builder: (c, v, _) {
        final on = waiting || v.text.trim().isNotEmpty;
        return IconButton(tooltip: waiting ? '멈추기' : '보내기', onPressed: !on ? null : waiting ? () => stop!.isCompleted ? null : stop!.complete() : () => _ask(at.text),
          style: IconButton.styleFrom(backgroundColor: t.ink, disabledBackgroundColor: t.line, minimumSize: const Size(44, 44)),
          icon: AnimatedSwitcher(duration: ms(c, 180), child: Icon(waiting ? Icons.stop_rounded : Icons.arrow_upward_rounded, key: ValueKey(waiting), size: 23, color: on ? t.onInk : t.dim)));
      }))])), const Gap(8),
    Text(session.ai ? 'AI가 틀릴 수 있어요. 근거 문장을 함께 확인하세요.' : session.waiting ? '서버를 깨우는 중이에요. 1분쯤 걸려요.' : ready.isEmpty ? 'AI가 연결되지 않아 지금은 답할 수 없어요.' : 'AI 연결 전이라 준비된 질문에만 답해요.', textAlign: TextAlign.center, style: s.bodySmall!.copyWith(fontSize: 12))]);
}

/// 답을 기다리는 점.
class _Dots extends StatefulWidget {
  const _Dots();

  @override
  State<_Dots> createState() => _DotsState();
}

class _DotsState extends State<_Dots> with SingleTickerProviderStateMixin {
  late final beat = AnimationController(vsync: this, duration: const Duration(milliseconds: 900));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    MediaQuery.disableAnimationsOf(context) ? beat.value = 1 : beat.repeat(reverse: true);
  }

  @override
  void dispose() {
    beat.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Semantics(liveRegion: true, label: '답을 쓰는 중', child: Align(alignment: Alignment.centerLeft, child: Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: FadeTransition(
    opacity: Tween(begin: .25, end: 1.0).animate(beat), child: Container(width: 14, height: 14, decoration: BoxDecoration(color: Tone.of(context).ink, shape: BoxShape.circle))))));
}
