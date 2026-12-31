// 상황 세 가지를 묻고 먼저 볼 보장 종류를 추린다. 고르는 규칙은 서버(cover.py)에 있다.
import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../backs.dart';
import '../calc.dart';
import '../session.dart';
import '../ui.dart';
import 'files.dart';
import 'terms.dart' show kinds;

const _home = {'parents': ('부모님 집', '부모님 집'), 'rent': ('월세나 전세 자취방', '자취'), 'dorm': ('기숙사나 고시원', '기숙사·고시원'), 'own': ('내 명의의 집', '내 집')};
const _work = {'student': ('학생', '학생'), 'employee': ('직장인', '직장인'), 'freelance': ('아르바이트나 프리랜서', '프리랜서'), 'seeking': ('일을 구하는 중', '구직 중')};
const _extra = {'car': ('자동차 운전', '운전'), 'delivery': ('오토바이 배달', '오토바이 배달'), 'pet': ('반려동물과 살기', '반려동물'), 'abroad': ('해외여행이나 유학', '해외')};

String situationText(Json me) => [_home[me['home']]?.$2, _work[me['work']]?.$2, for (final e in me['extras'] as List) _extra[e]?.$2].nonNulls.join(' · ');

class Situation extends StatefulWidget {
  const Situation({super.key});

  @override
  State<Situation> createState() => _SituationState();
}

class _SituationState extends State<Situation> with Busy {
  int step = 0;
  late String? home = session.me?['home'] as String?, work = session.me?['work'] as String?;
  late final extras = <String>{for (final e in session.me?['extras'] as List? ?? const []) e as String};

  void _to(int n) => setState(() => backs.steps = step = n);

  @override
  void dispose() {
    backs.steps = 0;
    super.dispose();
  }

  Future<void> _find() => run(() async {
    final me = <String, dynamic>{'home': home, 'work': work, 'extras': extras.toList()};
    final found = await session.api.post('cover', me) as Json;
    session.set(me: me);
    final body = <String, dynamic>{'me': me, 'found': found};
    int? id;
    try {
      id = await session.record('cover', situationText(me), body);
    } on Problem {
      // 기록하지 못해도 결과는 보여 준다
    }
    if (mounted) homeThen(context, CoverResult(body, id: id));
  });

  @override
  Widget build(BuildContext context) {
    final (title, choices) = [('지금 어디에서\n지내고 있어요?', _home), ('요즘 어떤 일을\n하고 있어요?', _work), ('해당하는 걸\n모두 골라 주세요', _extra)][step];
    bool on(String k) => step == 0 ? home == k : step == 1 ? work == k : extras.contains(k);
    void pick(String k) => setState(() {
      if (step == 0) home = k;
      if (step == 1) work = k;
      if (step == 2 && !extras.remove(k)) extras.add(k);
    });
    final ready = step == 0 ? home != null : step == 1 ? work != null : true;
    return PopScope(canPop: step == 0, onPopInvokedWithResult: (done, _) => done ? null : _to(step - 1), child: Screen(
      title: '${step + 1} / 3', back: () => step == 0 ? Navigator.pop(context) : _to(step - 1),
      bottom: Main(step < 2 ? '다음' : extras.isEmpty ? '해당 없어요' : '보험 혜택 찾기', ready ? () => step < 2 ? _to(step + 1) : _find() : null, busy: busy),
      children: [KeyedSubtree(key: ValueKey(step), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Rise(0, child: Head(title)), for (final (i, e) in choices.entries.indexed) Rise(i + 1, child: Pick(e.value.$1, on(e.key), () => pick(e.key)))]))]));
  }
}

/// 증권을 올려 보장 목록과 맞춘다. 예시 증권은 기록에 남기지 않는다.
void openPolicy(BuildContext c, Json body, {int? id, Map<Json, Doc> docs = const {}}) {
  Json join(Json policy) => {...body, 'policies': [for (final p in body['policies'] as List? ?? const []) if ((p as Json)['example'] != true) p, policy]};
  go(c, Upload(
    title: '보험 증권을\n올려 주세요', hint: '보장 이름과 가입 금액이 보이는 쪽이면 돼요. 보험 앱의 가입 내역 화면도 괜찮아요.', reading: '증권을 읽고 있어요',
    sample: () async {
      try {
        final policy = await session.api.get('policy/sample') as Json, doc = Doc.sample(policy.remove('file') as Json);
        if (c.mounted) homeThen(c, CoverResult(join(policy), docs: {...docs, policy: doc}));
      } on Problem catch (e) {
        if (c.mounted) toast(c, e.message);
      }
    },
    read: (files, stop) async {
      final d = files.single;
      final policy = await session.api.upload('policy', d.name, d.bytes, fields: {'masks': d.sent, 'consent': 'true'}, stop: stop) as Json, next = join(policy);
      var at = id;
      try {
        id == null ? at = await session.record('cover', situationText(body['me'] as Json), next) : await session.update(id, next);
      } on Problem {
        // 기록하지 못해도 방금 읽은 결과는 보여 준다
      }
      return CoverResult(next, id: at, docs: {...docs, policy: d});
    }));
}

/// 끝난 날이 지난 증권은 가진 것으로 치지 않는다. 날짜를 모르면 친다.
bool _live(Json policy) {
  final until = DateTime.tryParse('${policy['until'] ?? ''}');
  return until == null || !until.isBefore(today());
}

class CoverResult extends StatefulWidget {
  const CoverResult(this.body, {super.key, this.id, this.docs = const {}});
  final Json body; // {me, found, mine: 직접 표시한 보장, policies: 읽은 증권}
  final int? id;
  final Map<Json, Doc> docs; // 방금 올린 증권의 원문

  @override
  State<CoverResult> createState() => _CoverResultState();
}

class _CoverResultState extends State<CoverResult> {
  Json get body => widget.body;
  Json get me => body['me'] as Json;
  List<Json> get policies => ((body['policies'] ?? const []) as List).cast<Json>();
  List<Object?> get mine => (body['mine'] ?? const []) as List;

  /// 증권에서 읽은 줄. 원문에서 확인된 것만 있는 것으로 세고, 사진처럼 맞춰 보지 못한 것은 사람이 정한다.
  List<(Json, Json)> _holds(Object? key, {bool sure = true}) => [for (final p in policies) if (_live(p)) for (final h in (p['holds'] as List).cast<Json>()) if (h['key'] == key && (h['status'] == 'matched' || !sure)) (p, h)];

  Future<void> _mark(Object? key) async {
    setState(() => body['mine'] = mine.contains(key) ? [for (final k in mine) if (k != key) k] : [...mine, key]);
    try {
      await session.update(widget.id, body);
    } on Problem catch (e) {
      if (mounted) toast(context, e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final found = body['found'] as Json, fresh = (found['fresh'] as List).cast<Json>(), have = (found['have'] as List).cast<Json>(), all = [...fresh, ...have];
    bool has(Json c) => mine.contains(c['key']) || _holds(c['key']).isNotEmpty;
    final kept = [for (final c in all) if (has(c)) c], left = [for (final c in all) if (!has(c)) c], started = kept.isNotEmpty || policies.isNotEmpty;
    String note(Json c) {
      final holds = _holds(c['key']);
      return holds.isNotEmpty ? '증권에 있어요 · ${holds.map((h) => h.$2['amount'] ?? '금액 확인 필요').join(', ')}' : mine.contains(c['key']) ? '있다고 직접 표시했어요'
        : _holds(c['key'], sure: false).isNotEmpty ? '증권에서 읽었는데 원문과 맞춰 보지 못했어요. 눌러서 확인해 주세요' : '${c['why']}';
    }
    List<Widget> part(String name, List<Json> list) => list.isEmpty ? [] : [
      Padding(padding: const EdgeInsets.fromLTRB(20, 8, 20, 0), child: Label(name)),
      for (final c in list) Go('${c['name']}', () => panel<void>(context, (_) => _Cover(c, _holds(c['key'], sure: false), widget.docs, mine.contains(c['key']), () => _mark(c['key']))), note: note(c), inset: 20)];
    final line = Container(height: 10, margin: const EdgeInsets.symmetric(vertical: 12), color: Tone.of(context).soft);
    return Screen(gutter: 0, action: Plain('다시 하기', () => swap(context, const Situation())),
      bottom: Main(policies.isEmpty ? '내 보험 증권과 맞춰 보기' : '다른 증권도 맞춰 보기', () => openPolicy(context, body, id: widget.id, docs: widget.docs)),
      children: [
        Padding(padding: const EdgeInsets.symmetric(horizontal: 20), child: Head(
          !started ? '${kinds(all.length)} 보험 혜택만\n먼저 확인하세요' : left.isEmpty ? '먼저 볼 보험 혜택이\n모두 있어요' : '${kinds(left.length)} 보험 혜택은\n아직 확인이 필요해요', note: '${situationText(me)} 기준')),
        for (final p in policies) ...[
          Go('${p['company'] ?? '보험 증권'}', () => go(context, PolicyView(p, widget.docs[p])), inset: 20,
            topic: p['example'] == true ? '예시 증권' : '올린 증권', note: ['보장 ${(p['holds'] as List).length}개', if (p['until'] != null) _live(p) ? '${p['until']}까지' : '${p['until']}에 끝난 증권이라 빼고 봤어요'].join(' · '))],
        if (policies.isNotEmpty) line,
        if (started) ...[
          ...part(policies.any(_live) && !left.any((c) => _holds(c['key'], sure: false).isNotEmpty) ? '증권에서 찾지 못한 것' : '아직 확인하지 않은 것', left), if (left.isNotEmpty && kept.isNotEmpty) line, ...part('이미 있는 것', kept)]
        else ...[...part('새로 챙길 것', fresh), if (fresh.isNotEmpty) line, ...part('이미 있는지 먼저 볼 것', have)],
        Padding(padding: const EdgeInsets.fromLTRB(20, 20, 20, 0), child: Note('보험 혜택의 종류만 알려 드려요. 보험사나 상품은 추천하지 않고, 금액이 충분한지도 판단하지 않아요.'))]);
  }
}

/// 증권에서 옮긴 보장 전부.
class PolicyView extends StatelessWidget {
  const PolicyView(this.policy, this.doc, {super.key});
  final Json policy;
  final Doc? doc; // 기록에서 열면 원문이 없다

  @override
  Widget build(BuildContext context) {
    final holds = (policy['holds'] as List).cast<Json>();
    return Screen(title: '${policy['company'] ?? '보험 증권'}', children: [
      Head('증권에 적힌 보장은\n${holds.length}개예요', note: [if (policy['example'] == true) '프로비소가 만든 예시 증권이에요', if (policy['until'] != null) '${policy['until']}까지'].join(' · ')),
      for (final h in holds) Go('${h['name']}', () => _source(context, doc, h), value: '${h['amount'] ?? '확인 필요'}', note: h['status'] == 'matched' ? null : '원문과 맞춰 보지 못했어요. 증권을 직접 확인해 주세요')]);
  }
}

void _source(BuildContext c, Doc? doc, Json hold) => doc != null && hold['status'] == 'matched'
  ? go(c, Source(doc, hold, note: '${hold['name']}', quote: '${hold['quote']}'))
  : panel<void>(c, (p) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text('${hold['name']}', style: Theme.of(p).textTheme.titleLarge), const Gap(8), Note('“${hold['quote']}”', big: true), const Gap(8),
      Note('증권 ${hold['page']}쪽${hold['status'] == 'matched' ? '' : ' · 사진이거나 글자가 달라 원문과 맞춰 보지 못했어요'}'), const Gap(24), Main('확인', () => Navigator.pop(p))]));

class _Cover extends StatelessWidget {
  const _Cover(this.cover, this.holds, this.docs, this.mine, this.mark);
  final Json cover;
  final List<(Json, Json)> holds;
  final Map<Json, Doc> docs;
  final bool mine;
  final VoidCallback mark;

  @override
  Widget build(BuildContext context) {
    final s = Theme.of(context).textTheme;
    Widget list(String name, List<dynamic> lines) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const Gap(20), Label(name), for (final l in lines) Padding(padding: const EdgeInsets.symmetric(vertical: 4), child: Text('$l', style: s.bodyLarge!.copyWith(height: 1.5)))]);
    final source = cover['source'] as String?, ok = Main('확인', () => Navigator.pop(context));
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text('${cover['name']}', style: s.titleLarge), const Gap(8), Text('${cover['what']}', style: s.bodyLarge),
      if (holds.isNotEmpty) ...[const Gap(20), const Label('증권에서 읽은 줄'), for (final (p, h) in holds) Go('${h['name']}', () => _source(context, docs[p], h), value: '${h['amount'] ?? '확인 필요'}')],
      list('이럴 때 필요해요', cover['when'] as List), list('가입하기 전에', cover['before'] as List), const Gap(16),
      source == null ? Note('공공기관 자료로 확인하지 못한 일반 설명이에요. 약관을 꼭 확인하세요.')
        : Go('근거 자료 보기', () => openLink(context, source), value: Uri.parse(source).host), const Gap(16),
      holds.any((h) => h.$2['status'] == 'matched') ? ok : Pair(Soft(mine ? '표시 지우기' : '이미 있어요', () {
        Navigator.pop(context);
        mark();
      }), ok)]);
  }
}
