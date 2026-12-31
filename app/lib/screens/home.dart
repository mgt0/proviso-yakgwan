// 홈, 기록, 설정 세 탭.
import 'package:material_ui/material_ui.dart';

import '../calc.dart';
import '../session.dart';
import '../ui.dart';
import 'coach.dart';
import 'compare.dart';
import 'cover.dart';
import 'quote.dart';
import 'settings.dart';
import 'terms.dart';

class Home extends StatefulWidget {
  const Home({super.key, required this.leave});
  final VoidCallback leave;

  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> {
  int tab = 0;

  @override
  Widget build(BuildContext context) {
    final t = Tone.of(context);
    return Scaffold(
      body: SafeArea(child: AnimatedSwitcher(duration: ms(context, 200), child: KeyedSubtree(key: ValueKey(tab), child: ListenableBuilder(
        listenable: session, builder: (_, _) => switch (tab) { 0 => const _Main(), 1 => const Records(), _ => Settings(leave: widget.leave) })))),
      bottomNavigationBar: DecoratedBox(decoration: BoxDecoration(border: Border(top: BorderSide(color: t.line))), child: SafeArea(top: false, child: SizedBox(height: 62, child: Row(children: [
        for (final (i, (icon, name)) in const [(Icons.home_outlined, '홈'), (Icons.notes_rounded, '기록'), (Icons.tune_rounded, '설정')].indexed)
          Expanded(child: Semantics(selected: i == tab, button: true, child: Press(onTap: () => setState(() => tab = i), child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            Icon(icon, size: 24, color: i == tab ? t.ink : t.dim), const Gap(2),
            Text(name, style: Theme.of(context).textTheme.titleSmall!.copyWith(fontSize: 12, color: i == tab ? t.ink : t.dim))]))))])))));
  }
}

class _Main extends StatelessWidget {
  const _Main();

  @override
  Widget build(BuildContext context) {
    final s = Theme.of(context).textTheme;
    final parts = [
      Row(children: [const Brand(), const Spacer(), Chip2('AI 코치', false, () => openCoach(context))]), const Gap(12),
      for (final (record, day) in _soon()) Block(warm: true, padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 6), children: [
        Go('${record['title']} 해지 알릴 날까지 ${daysTo(today(), day)}일', () => _open(context, record), note: '${day.month}월 ${day.day}일까지 해지 의사를 알려 주세요')]),
      Block(children: [
        Text('어려운 약관,\n쉬운 말로 풀어 드려요', style: s.headlineSmall!.copyWith(fontSize: 24)), const Gap(16),
        Marked('회원이 중도 해지하는 경우 이용일수 1일당 10,000원을 공제한다.', mark: '이용일수 1일당 10,000원', style: s.bodyMedium!.copyWith(color: Tone.of(context).dim, height: 1.7)), const Gap(6),
        Text('660,000원을 냈다면 60일째부터는\n돌려받을 돈이 없어요', style: s.titleMedium), const Gap(18),
        Main('약관 올리기', () => openTerms(context)),
        Center(child: Plain('예시 약관으로 먼저 보기', () => sampleTerms(context)))]),
      Block(children: [
        Text('나에게 필요한 보험 혜택,\n빠진 것부터 찾아요', style: s.headlineSmall!.copyWith(fontSize: 24)), const Gap(8),
        Note('질문 세 개로 추리고, 보험 증권을 올리면 이미 있는지 맞춰 봐요', big: true), const Gap(18),
        Soft('보험 혜택 찾기', () => go(context, const Situation()), raised: true)]),
      if (session.records.isNotEmpty) ...[
        const Gap(8), const Label('최근 기록'),
        for (final r in session.records.take(3)) Go('${r['title']}', () => _open(context, r), topic: _names[r['kind']], note: _when(r['saved'])), const Gap(20)],
      Block(padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8), children: [
        Go('견적서 쓰기', () => go(context, const QuoteForm()), note: '부품을 찾아 담고 PDF로 내보내요'),
        Go('비용 비교', () => go(context, const Compare()), note: '끝까지 내는 돈으로 비교해요')]),
    ];
    return RefreshIndicator(onRefresh: session.check, child: ListView(
      padding: const EdgeInsets.fromLTRB(20, 10, 20, 20), children: [for (final (i, w) in parts.indexed) Rise(i, child: w)]));
  }

  /// 해지를 알릴 날이 아직 지나지 않은 약관. 가까운 순서로 둘까지.
  List<(Json, DateTime)> _soon() {
    final out = [for (final r in session.records) if (r['kind'] == 'terms' && (r['body'] as Json)['remind'] is String)
      if (DateTime.tryParse((r['body'] as Json)['remind'] as String) case final day? when !day.isBefore(today())) (r, day)];
    out.sort((a, b) => a.$2.compareTo(b.$2));
    return out.take(2).toList();
  }
}

void _open(BuildContext c, Json record) {
  final body = record['body'] as Json, id = record['id'] as int;
  if (record['kind'] == 'compare') return openCompare(c, body, id);
  go(c, switch (record['kind']) {
    'terms' => TermsResult(body, id: id),
    'quote' => QuoteEdit(Quote.from(body), id: id),
    _ => CoverResult(body, id: id),
  });
}

const _names = {'terms': '약관', 'cover': '보험 혜택', 'quote': '견적서', 'compare': '비교'};

String? _when(Object? saved) => saved is num ? korean(DateTime.fromMillisecondsSinceEpoch((saved * 1000).round())) : null;

class Records extends StatefulWidget {
  const Records({super.key});

  @override
  State<Records> createState() => _RecordsState();
}

class _RecordsState extends State<Records> {
  String? kind;

  @override
  Widget build(BuildContext context) {
    final t = Tone.of(context);
    final shown = session.records.where((r) => kind == null || r['kind'] == kind).toList();
    final (empty, start, begin) = switch (kind) {
      'terms' => ('아직 풀어 본 약관이 없어요', '약관 올리기', () => openTerms(context)),
      'cover' => ('아직 찾아본 보험 혜택이 없어요', '보험 혜택 찾기', () => go(context, const Situation())),
      'quote' => ('아직 쓴 견적서가 없어요', '견적서 쓰기', () => go(context, const QuoteForm())),
      'compare' => ('아직 비교한 곳이 없어요', '비용 비교', () => go(context, const Compare())),
      _ => ('아직 남은 기록이 없어요', '약관 올리기', () => openTerms(context)),
    };
    return ListView(padding: const EdgeInsets.fromLTRB(20, 16, 20, 24), children: [
      const Align(alignment: Alignment.centerLeft, child: Brand()), const Gap(16), const Head('기록'),
      Wrap(spacing: 8, runSpacing: 8, children: [for (final (k, name) in [(null, '전체'), ..._names.entries.map((e) => (e.key, e.value))])
        Chip2(name, kind == k, () => setState(() => kind = k))]),
      const Gap(12),
      if (!session.signedIn) Padding(padding: const EdgeInsets.only(top: 8), child: Note('로그인하지 않으면 앱을 닫을 때 기록이 사라져요.')),
      if (shown.isEmpty) Padding(padding: const EdgeInsets.only(top: 72), child: Column(children: [
        Text(empty, style: Theme.of(context).textTheme.titleMedium), const Gap(16),
        SizedBox(width: 200, child: Soft(start, begin))])),
      for (final (i, r) in shown.indexed) Rise(i, key: ValueKey(r['id']), child: Go('${r['title']}', () => _open(context, r), topic: _names[r['kind']], note: _when(r['saved']),
        tail: IconButton(tooltip: '${r['title']} 지우기', icon: Icon(Icons.close_rounded, size: 20, color: t.dim), onPressed: () async {
          if (!await sure(context, '이 기록을 지울까요?', '${r['title']} 기록을 지워요. 되돌릴 수 없어요.', '지우기')) return;
          try {
            await session.remove(r['id'] as int);
          } on Exception catch (e) {
            if (context.mounted) toast(context, '$e');
          }
        }))),
    ]);
  }
}
