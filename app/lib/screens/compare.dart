// 비교: 분야 고르기 → 올리기 → 값 확인 → 결과. 금액은 서버가 계산하고 여기서는 보여 주기만 한다.
import 'dart:convert';
import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../calc.dart';
import '../session.dart';
import '../ui.dart';
import 'files.dart';
import 'terms.dart' show Asks;

class Compare extends StatelessWidget {
  const Compare({super.key});

  Future<void> _open(BuildContext c, String domain, Json rules) async {
    Doc hand(int n) => Doc.hand('업체 $n', jsonDecode(jsonEncode(rules['blank'])) as Json);
    go(c, Upload(title: '${rules['title']}\n문서를 올려 주세요', hint: rules['hint'] as String, reading: '문서를 읽고 있어요', many: true,
      sample: () async {
        try {
          final got = await session.api.get('sample/$domain') as Json;
          if (c.mounted) homeThen(c, Check(domain, [for (final f in got['files'] as List) Doc.sample(f as Json)], sample: true));
        } on Problem catch (e) {
          if (c.mounted) toast(c, e.message);
        }
      },
      byHand: () => homeThen(c, Check(domain, [hand(1), hand(2)])),
      read: (docs, stop) async {
        for (final d in docs) {
          if (d.values != null) continue; // 다시 읽을 때 끝난 문서는 또 보내지 않는다
          final got = await session.api.upload('extract', d.name, d.bytes, fields: {'domain': domain, 'masks': d.sent, 'consent': 'true'}, stop: stop) as Json;
          d..values = got['values'] as Json..warnings = (got['warnings'] as List).cast<String>();
        }
        return Check(domain, docs);
      }));
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(listenable: session, builder: (context, _) {
    const notes = {'purchase': '부가세와 배송비까지 같은 기준으로', 'subscription': '중간에 해지할 때 내는 돈까지', 'wedding': '빠진 추가금을 찾아서', 'rental': '달마다 그만둘 때 총액으로'};
    return Screen(children: [
      const Head('무엇을\n비교할까요?', note: '적힌 가격이 아니라 끝까지 내는 돈으로 비교해요.'),
      for (final e in session.domains.entries) Go('${(e.value as Json)['title']}', () => _open(context, e.key, e.value as Json), note: notes[e.key]),
      if (session.domains.isEmpty) Soft('다시 불러오기', session.check)]);
  });
}

/// 기록에 남긴 비교를 다시 연다. 원문 그림은 남기지 않아 값만 있다.
void openCompare(BuildContext c, Json saved, int id) {
  final body = jsonDecode(jsonEncode(saved)) as Json, domain = body['domain'] as String; // 고쳐도 기록은 저장할 때만 바뀐다
  if (session.domains[domain] == null) {
    session.check();
    toast(c, '서버에 닿지 않아 열지 못했어요. 잠시 뒤 다시 눌러 주세요');
    return;
  }
  go(c, Check(domain, [for (final (i, v) in (body['quotes'] as List).indexed) Doc.hand('업체 ${i + 1}', v as Json)], options: body['options'] as Json, id: id));
}

/* 값 확인 */

/// 고칠 칸 하나.
class _Input {
  const _Input(this.name, this.label, this.kind, this.value, {this.choices, this.hint});
  final String name, label, kind;
  final Object? value;
  final Map<String, String>? choices;
  final String? hint;
}

/// 표의 한 줄. save는 잘못된 값이면 이유를 돌려준다.
class _Spot {
  _Spot(this.label, this.text, this.cells, this.inputs, this.save, {this.extra = false, this.remove});
  final String label, text;
  final List<Json> cells;
  final List<_Input> inputs;
  final String? Function(Json) save;
  final bool extra; // 비어 있어도 되는 줄
  final VoidCallback? remove;

  bool get check => cells.any((c) => c['status'] == 'check');
  bool get mine => cells.any((c) => c['status'] == 'user');
  Json? get place => cells.where((c) => c['page'] != null && (c['box'] != null || c['cell'] != null)).firstOrNull;
}

const _units = {'won': '원', 'months': '개월', 'km': 'km', 'percent': '%'};
const _modes = {'separate': '따로 내요', 'included': '총액에 들어 있어요', 'not_mentioned': '몰라요'};
const _vats = {'included': '부가세 포함', 'separate': '부가세 별도', 'unknown': '몰라요'};
const _wrong = {
  'won': '0 이상의 정수로 적어 주세요. 예: 150,000', 'months': '1부터 120 사이의 개월 수로 적어 주세요.', 'km': '숫자나 "무제한"으로 적어 주세요.',
  'percent': '0부터 100 사이의 숫자로 적어 주세요.', 'qty': '숫자로 적어 주세요.'};

Json _cell() => {'value': null, 'status': 'missing'};

void _put(Json cell, Object? value) {
  if (value == null) {
    cell..['value'] = null..['status'] = 'missing';
  } else if (value != cell['value'] || cell['status'] != 'matched') {
    cell..['value'] = value..['status'] = 'user';
  }
}

String _show(String kind, Object? v, [Map<String, String>? choices]) => v == null ? '' : choices?[v] ?? (v is num ? '${num2(v)}${_units[kind] ?? ''}' : '$v');

/// 친 글을 값으로. 틀리면 이유를 던진다.
Object? _parse(String kind, String text) {
  final t = text.trim();
  if (t.isEmpty) return null;
  if (!_wrong.containsKey(kind) || (kind == 'km' && t == '무제한')) return t;
  final n = typed(t);
  final (least, most) = switch (kind) { 'months' => (1, 120), 'percent' => (0, 100), _ => (0, 1000000000000) };
  if (n == null || n.isNaN || n < least || n > most || (kind != 'percent' && kind != 'qty' && n != n.roundToDouble())) throw FormatException(_wrong[kind]!);
  return n;
}

_Spot _extra(String label, Json holder, {List<_Input> first = const [], VoidCallback? add, bool extra = false}) {
  final amount = holder['amount'] as Json, v = amount['value'] as num?, taxed = holder.containsKey('vat');
  return _Spot(label, v == 0 ? '포함' : v != null ? [won(v), if (taxed) _vats[holder['vat']] == '몰라요' ? '부가세 모름' : _vats[holder['vat']]].join(' · ') : holder['state'] == 'separate' ? '별도, 금액 모름' : '', [amount], [
    ...first,
    _Input('mode', first.isEmpty ? '' : '내는 방법', 'choice', v == 0 ? 'included' : v != null ? 'separate' : holder['state'] == 'separate' ? 'separate' : 'not_mentioned', choices: _modes),
    _Input('amount', '금액', 'won', v == 0 ? null : v),
    if (taxed) _Input('vat', '부가세', 'choice', holder['vat'], choices: _vats)], (got) {
      if (first.isNotEmpty && got['name'] == null) return '항목 이름을 적어 주세요.';
      holder['state'] = got['mode'];
      _put(amount, got['mode'] == 'included' ? 0 : got['mode'] == 'separate' ? got['amount'] : null);
      if (taxed) holder['vat'] = got['mode'] == 'included' ? 'included' : got['vat'];
      if (first.isNotEmpty) holder['label'] = got['name'];
      add?.call();
      return null;
    }, extra: extra);
}

_Spot _bands(Json row, Json values) {
  final list = (values[row['key']] as List).cast<Json>(), kind = row['unit'] == 'percent' ? 'percent' : 'won';
  final last = list.isEmpty ? 0 : list.last['to_month'] as int, term = (values['term'] as Json)['value'] as int? ?? 120;
  final draft = [...list, if (last < 120 && (list.isEmpty || last < term)) <String, dynamic>{'from_month': last + 1, 'to_month': max(last + 1, term), 'value': _cell()}];
  return _Spot('${row['label']}', list.map((b) => '${b['from_month']}~${b['to_month']}개월 ${_show(kind, (b['value'] as Json)['value'])}').join('\n'), [for (final b in list) b['value'] as Json], [
    for (final (i, b) in draft.indexed) ...[
      _Input('from$i', '${i + 1}구간 첫 달', 'months', b['from_month']), _Input('to$i', '${i + 1}구간 마지막 달', 'months', b['to_month']),
      _Input('value$i', '${row['label']}', kind, (b['value'] as Json)['value'], hint: i == draft.length - 1 && list.isNotEmpty ? '비워 두면 이 구간은 넣지 않아요' : null)]], (got) {
      for (var i = 0; i < draft.length; i++) {
        if (got['value$i'] == null) continue;
        final a = got['from$i'] as num?, z = got['to$i'] as num?;
        if (a == null || z == null || z < a) return '${i + 1}구간의 첫 달과 마지막 달을 확인해 주세요.';
      }
      values['${row['key']}'] = [for (final (i, b) in draft.indexed) if (got['value$i'] != null) () {
        _put(b['value'] as Json, got['value$i']);
        return b..['from_month'] = (got['from$i'] as num).toInt()..['to_month'] = (got['to$i'] as num).toInt();
      }()];
      return null;
    });
}

_Spot _item(Json? old, List<dynamic> list) {
  final it = old ?? {'name': '', 'spec': null, 'qty': _cell(), 'unit_price': _cell(), 'amount': _cell()};
  final qty = it['qty'] as Json, price = it['unit_price'] as Json, amount = it['amount'] as Json;
  final both = qty['value'] != null && price['value'] != null, sum = !both || amount['status'] == 'check';
  return _Spot(old == null ? '품목 추가' : '${it['name']}', old == null ? '' : both ? '${num2(qty['value'] as num)}개 × ${won(price['value'] as num)}' : _show('won', price['value'] ?? amount['value']),
    old == null ? [] : [qty, price, if (sum) amount], [
      _Input('name', '품목', 'text', it['name'] == '' ? null : it['name']), _Input('spec', '규격', 'text', it['spec']), _Input('qty', '수량', 'qty', qty['value']), _Input('unit_price', '단가', 'won', price['value']),
      if (sum) _Input('amount', '줄 합계', 'won', amount['value'], hint: '수량과 단가가 있으면 곱해서 계산해요')], (got) {
      if (got['name'] == null) return '품목 이름을 적어 주세요.';
      it..['name'] = got['name']..['spec'] = got['spec'];
      _put(qty, got['qty']);
      _put(price, got['unit_price']);
      if (sum) _put(amount, got['amount']);
      if (old == null) list.add(it);
      return null;
    }, extra: old == null, remove: old == null ? null : () => list.remove(old));
}

List<_Spot> _spots(List<Json> rows, Json values) => [
  _Spot('업체', '${values['vendor'] ?? ''}', [], [_Input('v', '업체 이름', 'text', values['vendor'])], (got) {
    values['vendor'] = got['v'];
    return null;
  }, extra: true),
  for (final row in rows) ...switch (row['kind']) {
    'items' => [for (final i in values['items'] as List) _item(i as Json, values['items'] as List), _item(null, values['items'] as List)],
    'extras' => () {
      final list = values['items'] as List, names = (row['names'] as Json).cast<String, String>();
      final other = <String, dynamic>{'key': 'other', 'label': '', 'state': 'not_mentioned', 'amount': _cell()};
      return [
        for (final e in names.entries) () {
          final old = list.where((i) => (i as Json)['key'] == e.key).firstOrNull as Json?;
          final holder = old ?? <String, dynamic>{'key': e.key, 'label': e.value, 'state': 'not_mentioned', 'amount': _cell()};
          return _extra(e.value, holder, add: old == null ? () => list.add(holder) : null);
        }(),
        for (final i in list) if ((i as Json)['key'] == 'other') _extra('${i['label']}', i),
        _extra('항목 추가', other, first: const [_Input('name', '항목 이름', 'text', null)], add: () => list.add(other), extra: true)];
    }(),
    'extra' => [_extra('${row['label']}', values[row['key']] as Json)],
    'bands' => [_bands(row, values)],
    'text' => [_Spot('${row['label']}', '${values[row['key']] ?? ''}', [], [_Input('v', '${row['label']}', 'text', values[row['key']])], (got) {
      values['${row['key']}'] = got['v'];
      return null;
    }, extra: true)],
    'list' => [_Spot('${row['label']}', (values[row['key']] as List).join(', '), [], [_Input('v', '${row['label']}', 'text', (values[row['key']] as List).isEmpty ? null : (values[row['key']] as List).join(', '), hint: '쉼표로 나눠 적어 주세요')], (got) {
      values['${row['key']}'] = [for (final t in '${got['v'] ?? ''}'.split(',')) if (t.trim().isNotEmpty) t.trim()];
      return null;
    }, extra: true)],
    _ => () {
      final cell = values[row['key']] as Json, kind = row['kind'] as String, choices = (row['choices'] as Json?)?.cast<String, String>();
      return [_Spot('${row['label']}', _show(kind, cell['value'], choices), [cell], [_Input('v', '${row['label']}', kind, cell['value'], choices: choices)], (got) {
        _put(cell, got['v']);
        return null;
      })];
    }()}];

class Check extends StatefulWidget {
  const Check(this.domain, this.docs, {super.key, this.sample = false, this.options = const {}, this.id});
  final String domain;
  final List<Doc> docs;
  final bool sample;
  final Json options;
  final int? id; // 기록에서 열었을 때만 있고, 바로 결과를 보여 준다

  @override
  State<Check> createState() => _CheckState();
}

class _CheckState extends State<Check> {
  late final options = <String, dynamic>{...widget.options};
  late int? id = widget.id;
  Future<void> _saving = Future.value();
  int at = 0;

  @override
  void initState() {
    super.initState();
    if (id != null) WidgetsBinding.instance.addPostFrameCallback((_) => mounted ? _result() : null);
  }

  /// 계산이 끝날 때마다 같은 기록에 덮어쓴다. 앞 저장이 끝나야 기록 번호를 안다.
  void _keep() {
    if (widget.sample) return;
    final title = [for (var i = 0; i < widget.docs.length; i++) name(i)].join(', ');
    final body = jsonDecode(jsonEncode({'domain': widget.domain, 'options': options, 'quotes': [for (final d in widget.docs) d.values]})) as Json;
    _saving = _saving.then((_) async {
      try {
        id = await session.record('compare', title, body, id: id) ?? id;
      } on Problem {
        // 기록하지 못해도 결과는 보여 준다
      }
    });
  }

  Json get rules => session.domains[widget.domain] as Json;
  List<Json> get rows => (rules['rows'] as List).cast<Json>();
  List<_Spot> spots(int i) => _spots(rows, widget.docs[i].values!);
  String name(int i) {
    final v = '${widget.docs[i].values!['vendor'] ?? ''}'.trim();
    return v.isEmpty ? '업체 ${i + 1}' : v;
  }

  Future<void> _edit(_Spot s) async {
    await panel<void>(context, (_) => _Editor(s, widget.docs[at]));
    if (mounted) setState(() {});
  }

  Future<void> _result() async {
    final back = await go<(int, String?)>(context, Result(widget.domain, widget.docs, options, _keep, sample: widget.sample, kept: widget.id != null));
    if (!mounted) return;
    setState(() => at = back?.$1 ?? at);
    if (back == null) return;
    final all = spots(at), found = all.where((s) => back.$2 == null ? s.check : s.label == back.$2).firstOrNull;
    if (found != null) await _edit(found);
  }

  @override
  Widget build(BuildContext context) {
    final t = Tone.of(context), s = Theme.of(context).textTheme, doc = widget.docs[at], list = spots(at);
    final checks = [for (var i = 0; i < widget.docs.length; i++) spots(i).where((s) => s.check).length], left = checks.fold(0, (a, b) => a + b);
    Widget row(_Spot p) => Go(p.label, () => _edit(p), value: p.text.contains('\n') || p.text.length > 16 ? null : p.text.isEmpty ? (p.extra ? null : '문서에 없음') : p.text,
      note: [if (p.text.contains('\n') || p.text.length > 16) p.text, if (p.mine) '직접 확인한 값'].join('\n').ifEmpty);
    return Screen(title: '${rules['title']}',
      bottom: Main(left > 0 ? '확인할 값 $left개 보기' : '비교하기', () {
        if (left == 0) {
          _result();
          return;
        }
        final i = checks[at] > 0 ? at : checks.indexWhere((n) => n > 0);
        setState(() => at = i);
        _edit(spots(i).firstWhere((s) => s.check));
      }),
      children: [
        Head('문서와\n같은지 봐 주세요', note: widget.sample ? '예시 문서예요. 값은 미리 만들어 둔 것이에요.' : null),
        SingleChildScrollView(scrollDirection: Axis.horizontal, child: Row(children: [
          for (var i = 0; i < widget.docs.length; i++) Semantics(selected: i == at, child: Padding(padding: const EdgeInsets.only(right: 8), child: Press(radius: 12, onTap: () => setState(() => at = i), child: AnimatedContainer(
            duration: ms(context, 180), constraints: const BoxConstraints(minHeight: 44), alignment: Alignment.center, padding: const EdgeInsets.symmetric(horizontal: 16), decoration: BoxDecoration(color: i == at ? t.ink : t.soft, borderRadius: BorderRadius.circular(12)),
            child: Text('${name(i)}${checks[i] > 0 ? ' · ${checks[i]}' : ''}', style: s.titleSmall!.copyWith(color: i == at ? t.onInk : t.ink)))))),
          if (widget.docs.length < 5 && !widget.sample) Plain('업체 추가', () => setState(() {
            widget.docs.add(Doc.hand('업체 ${widget.docs.length + 1}', jsonDecode(jsonEncode(rules['blank'])) as Json));
            at = widget.docs.length - 1;
          }))])), const Gap(16),
        for (final w in doc.warnings) Block(warm: true, children: [Text(w)]),
        if (checks[at] > 0) Block(warm: true, children: [const Label('원문에서 찾지 못했어요', warm: true), for (final p in list) if (p.check) row(p)]),
        for (final p in list) if (!p.check) row(p),
        if (left > 0) Center(child: Plain('확인하지 않고 비교하기', _result)),
        if (widget.docs.length > 1) Center(child: Plain('이 업체 빼기', () async {
          if (!await sure(context, '${name(at)} 뺄까요?', '적은 값도 함께 지워져요.', '빼기') || !mounted) return;
          setState(() {
            widget.docs.removeAt(at);
            at = 0;
          });
        }))]);
  }
}

extension on String {
  String? get ifEmpty => isEmpty ? null : this;
}

class _Editor extends StatefulWidget {
  const _Editor(this.spot, this.doc);
  final _Spot spot;
  final Doc doc;

  @override
  State<_Editor> createState() => _EditorState();
}

class _EditorState extends State<_Editor> {
  late final at = {for (final i in widget.spot.inputs) if (i.choices == null) i.name: TextEditingController(text: i.value is num ? num2(i.value as num) : '${i.value ?? ''}')};
  late final chosen = <String, Object?>{for (final i in widget.spot.inputs) if (i.choices != null) i.name: i.value};
  final wrong = <String, String>{};
  String? failed;

  @override
  void dispose() {
    for (final c in at.values) {
      c.dispose();
    }
    super.dispose();
  }

  void _save() {
    final got = <String, dynamic>{...chosen};
    wrong.clear();
    for (final i in widget.spot.inputs) {
      if (i.choices != null) continue;
      try {
        got[i.name] = _parse(i.kind, at[i.name]!.text);
      } on FormatException catch (e) {
        wrong[i.name] = e.message;
      }
    }
    failed = wrong.isEmpty ? widget.spot.save(got) : null;
    if (wrong.isEmpty && failed == null) return Navigator.pop(context);
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.spot, s = Theme.of(context).textTheme, place = p.place, off = p.inputs.any((i) => i.name == 'mode') && chosen['mode'] != 'separate';
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(p.label, style: s.titleLarge), const Gap(12),
      if (p.check) Block(warm: true, children: [const Text('AI가 옮긴 값을 원문에서 찾지 못했어요. 문서를 보고 맞는지 확인해 주세요.')]),
      for (final c in p.cells) if (c['quote'] != null) Padding(padding: const EdgeInsets.only(bottom: 12), child: Note('“${c['quote']}”')),
      if (place != null && widget.doc.pages.isNotEmpty) Padding(padding: const EdgeInsets.only(bottom: 16), child: Soft('원문 보기', () => go(context, Source(widget.doc, place, note: p.label, quote: '${place['quote'] ?? ''}')))),
      for (final i in p.inputs)
        if (i.choices != null) ...[
          if (off && i.name == 'vat') const SizedBox() else ...[if (i.label.isNotEmpty) Label(i.label), for (final e in i.choices!.entries) Pick(e.value, chosen[i.name] == e.key, () => setState(() => chosen[i.name] = e.key)), const Gap(12)]]
        else if (!(off && i.name == 'amount')) Field(_units[i.kind] == null ? i.label : '${i.label} (${_units[i.kind]})', at[i.name]!, hint: i.hint, number: _wrong.containsKey(i.kind) && i.kind != 'km', error: wrong[i.name]),
      if (failed != null) Padding(padding: const EdgeInsets.only(bottom: 12), child: Text(failed!, style: s.bodyMedium!.copyWith(color: Tone.of(context).bad))),
      p.remove == null ? Main(p.check ? '맞아요' : '저장', _save) : Pair(Soft('지우기', () {
        p.remove!();
        Navigator.pop(context);
      }), Main(p.check ? '맞아요' : '저장', _save))]);
  }
}

/* 결과 */

/// 결과에 나오는 모르는 값의 이름 → 값 확인 줄의 이름.
String _placeOf(Json values, String name) {
  bool lacks(String key) => (values[key] as Map?)?['value'] is! num;
  if (name == '품목 금액' && (values['items'] as List?)?.isEmpty == true) return '품목 추가';
  if (name == '위약금' && lacks('list_monthly')) return '할인 전 월 요금';
  if (name == '초과 주행료' && lacks('annual_km')) return '1년 약정 거리';
  return const {'초과 주행료': '초과 1km당', '해지 수수료': '해지 수수료율', '선납금 공제 여부': '월 렌트료는', '부가세 포함 여부': '부가세', '위약금': '위약금률'}[name] ?? name;
}

class Result extends StatefulWidget {
  const Result(this.domain, this.docs, this.options, this.done, {super.key, this.sample = false, this.kept = false});
  final String domain;
  final List<Doc> docs;
  final Json options;
  final VoidCallback done; // 계산이 끝났을 때
  final bool sample, kept;

  @override
  State<Result> createState() => _ResultState();
}

class _ResultState extends State<Result> with Busy {
  Json? got;
  Problem? failed;
  int turn = 0;
  final open = <String>{};

  Json get rules => session.domains[widget.domain] as Json;
  Json get _ask => {'domain': widget.domain, 'options': widget.options, 'quotes': [for (final d in widget.docs) d.values]};
  int? get month => got!['limit'] == null ? null : (widget.options['months'] as int? ?? got!['months'] as int).clamp(1, got!['limit'] as int);
  Json get view => month == null ? got! : (got!['by_month'] as List)[month! - 1] as Json;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final mine = ++turn;
    setState(() => failed = null);
    try {
      final next = await session.api.post('compare', _ask) as Json;
      if (!mounted || mine != turn) return;
      setState(() => got = next);
      widget.done();
    } on Problem catch (e) {
      if (mounted && mine == turn) setState(() => failed = e);
    }
  }

  Future<void> _excel() => run(() async {
    final bytes = await session.api.bytes('export', _ask);
    if (mounted && await save(context, '프로비소 비교.xlsx', bytes, 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet') && mounted) toast(context, '엑셀 파일을 만들었어요');
  });

  Future<void> _options() async {
    final next = await panel<Json>(context, (_) => _Options(rules, widget.docs, widget.options));
    if (next == null) return;
    widget.options..clear()..addAll(next);
    _load();
  }

  @override
  Widget build(BuildContext context) {
    if (failed != null) return Screen(bottom: Pair(Soft('값 확인으로', () => Navigator.pop(context)), Main('다시 계산', _load)), children: [Head('계산하지 못했어요', note: failed!.message)]);
    if (got == null) return const Screen(children: [Head('계산하고 있어요')]);
    final t = Tone.of(context), s = Theme.of(context).textTheme, r = got!, v = view, m = month;
    final vendors = (r['vendors'] as List).cast<String>(), many = vendors.length > 1;
    final ranked = (v['ranked'] as List).cast<Json>(), waiting = (v['waiting'] as List).cast<Json>(), notes = (r['notes'] as List).cast<String>(), caution = (r['caution'] as List? ?? const []).cast<String>();
    final asks = (r['questions'] as List).cast<Json>(), head = '${v['headline'] ?? ''}';
    return Screen(title: '${rules['title']}', action: (rules['options'] as List).isEmpty ? null : Plain('조건', _options),
      bottom: asks.isEmpty ? Main('엑셀로 저장', _excel, busy: busy) : Pair(Soft('엑셀로 저장', _excel, busy: busy), Main('물어볼 말', () => go(context, Asks([for (final q in asks) many ? '[${q['vendor']}] ${q['text']}' : '${q['text']}'])))),
      children: [
        Head(head.isNotEmpty ? head : ranked.isEmpty ? '아직 총액을\n정할 수 없어요' : m == null ? '총액이에요' : '$m개월 쓰면 내는 돈이에요'),
        if (ranked.isNotEmpty) ...[Label(many ? '${ranked.first['vendor']}' : '총액'), Amount(ranked.first['total'] as num, won), const Gap(12),
          for (final x in ranked.skip(1)) Fact('${x['rank']}위 ${x['vendor']}', '${won(x['total'] as num)}${(x['diff'] as num) > 0 ? '\n+${won(x['diff'] as num)}' : ''}'),
          if (!many && m != null) ...() {
            final name = vendors.single, series = (r['monthly'] as Json)[name] as List, base = (r['baselines'] as Json)[name] as Json?, limit = r['limit'] as int;
            return [if (m < limit) Fact('만기까지 $limit개월', series[limit - 1] == null ? '모름' : won(series[limit - 1] as num)),
              if (base != null) Fact('${base['label']}', (base['values'] as List)[m - 1] == null ? '모름' : won((base['values'] as List)[m - 1] as num))];
          }(), const Gap(12)],
        if (m != null) Block(children: [
          Row(children: [Expanded(child: Text('쓰는 기간', style: s.titleMedium)), Text('$m개월', style: s.titleMedium)]), const Gap(12),
          SizedBox(height: 150, child: _Graph(_series(r), m)),
          Slider(value: m.toDouble(), min: 1, max: max(2, r['limit'] as int).toDouble(), divisions: max(1, (r['limit'] as int) - 1), activeColor: t.ink, inactiveColor: t.line, semanticFormatterCallback: (x) => '${x.round()}개월',
            onChanged: (x) => setState(() => widget.options['months'] = x.round().clamp(1, r['limit'] as int))),
          for (final (i, e) in _series(r).indexed) Padding(padding: const EdgeInsets.symmetric(vertical: 3), child: Row(children: [
            Container(width: 14, height: 3, color: _Graph.color(i, t)), const Gap(8), Expanded(child: Text(e.$1, style: s.bodySmall)), Text(e.$2[m - 1] == null ? '모름' : won(e.$2[m - 1]!), style: s.bodySmall!.copyWith(color: t.ink))]))]),
        for (final w in waiting) _Wait(w, _holder(w), () {
          final i = vendors.indexOf(w['vendor'] as String), unknown = w['unknown'] as List;
          Navigator.pop(context, (i, w['pending'] != 0 || unknown.isEmpty ? null : _placeOf(widget.docs[i].values!, '${unknown.first}')));
        }, _load, key: ValueKey('${w['vendor']} ${w['unknown']}')),
        if ('${v['close'] ?? ''}'.isNotEmpty) Note('${v['close']}', big: true), const Gap(8),
        for (final x in [...ranked, ...waiting]) ...[
          Go('${many ? '${x['vendor']} ' : ''}계산 내역', () => setState(() => open.contains(x['vendor']) ? open.remove(x['vendor']) : open.add('${x['vendor']}')),
            tail: AnimatedRotation(turns: open.contains(x['vendor']) ? .5 : 0, duration: ms(context, 240), child: const Icon(Icons.expand_more_rounded))),
          AnimatedSize(duration: ms(context, 240), curve: curve, alignment: Alignment.topCenter, child: open.contains(x['vendor']) ? Block(children: [
            for (final l in x['lines'] as List) Fact('${(l as List)[0]}', won(l[1] as num)), Divider(color: t.line, height: 20),
            Fact(x['total'] == null ? '지금까지 확인한 합계' : '총액', won((x['total'] ?? x['known']) as num), strong: true),
            for (final n in x['notes'] as List) Note('$n')]) : const SizedBox(width: double.infinity))],
        const Gap(12),
        for (final n in [...notes, ...caution, widget.sample ? '예시 문서에 미리 만들어 둔 값으로 계산했어요.' : widget.kept ? '기록에 남긴 값으로 계산했어요.' : widget.docs.every((d) => d.pages.isEmpty) ? '직접 적은 값으로 계산했어요.' : 'AI가 읽은 값을 확인한 결과예요.'])
          Padding(padding: const EdgeInsets.only(bottom: 6), child: Text(n, style: s.bodySmall))]);
  }

  List<(String, List<num?>)> _series(Json r) {
    final vendors = (r['vendors'] as List).cast<String>(), limit = r['limit'] as int, base = (r['baselines'] as Json)[vendors.first] as Json?;
    return [for (final v in vendors) (v, ((r['monthly'] as Json)[v] as List).take(limit).toList().cast<num?>()),
      if (vendors.length == 1 && base != null) ('${base['label']}', (base['values'] as List).cast<num?>())];
  }

  /// 모르는 금액이 하나뿐이면 그 금액이 든 자리. 여기서 바로 넣어 볼 수 있다.
  Json? _holder(Json w) {
    final unknown = w['unknown'] as List;
    if (unknown.length != 1 || w['pending'] != 0) return null;
    final name = '${unknown.single}', values = widget.docs[(got!['vendors'] as List).indexOf(w['vendor'])].values!, rows = (rules['rows'] as List).cast<Json>();
    final row = rows.where((r) => r['label'] == name).firstOrNull;
    if (row?['kind'] == 'won') return {'amount': values[row!['key']]};
    if (row?['kind'] == 'extra') return values[row!['key']] as Json;
    if (!rows.any((r) => r['kind'] == 'extras')) return null;
    return (values['items'] as List).where((i) => (i as Json)['label'] == name).firstOrNull as Json?;
  }
}

/// 총액을 정할 수 없는 업체. 모르는 값이 하나면 바로 넣고 다시 계산한다.
class _Wait extends StatefulWidget {
  const _Wait(this.w, this.holder, this.review, this.again, {super.key});
  final Json w;
  final Json? holder;
  final VoidCallback review, again;

  @override
  State<_Wait> createState() => _WaitState();
}

class _WaitState extends State<_Wait> {
  final at = TextEditingController();
  String vat = 'included';
  String? wrong;

  @override
  void dispose() {
    at.dispose();
    super.dispose();
  }

  void _enter() {
    final h = widget.holder!;
    try {
      final v = _parse('won', at.text);
      if (v == null) throw FormatException(_wrong['won']!);
      _put(h['amount'] as Json, v);
      if (h.containsKey('state')) h['state'] = v == 0 ? 'included' : 'separate';
      if (h.containsKey('vat')) h['vat'] = vat;
      widget.again();
    } on FormatException catch (e) {
      setState(() => wrong = e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final w = widget.w, h = widget.holder, s = Theme.of(context).textTheme, names = (w['unknown'] as List).join(', ');
    return Block(warm: true, children: [
      const Label('아직 정할 수 없어요', warm: true), Text('${w['vendor']}', style: s.titleMedium), Text('${won(w['known'] as num)}${names.isEmpty ? '' : ' + $names'}', style: s.titleLarge), const Gap(6),
      Note('${w['text']}', big: true), const Gap(14),
      if (h == null) Soft(names.isEmpty ? '값 확인하기' : '값 넣으러 가기', widget.review, raised: true)
      else ...[
        Field('${w['unknown'][0]} (원)', at, hint: '업체에 물어본 금액', number: true, raised: true, error: wrong, onDone: _enter),
        if (h.containsKey('vat')) for (final e in const {'included': '부가세 포함', 'separate': '부가세 별도'}.entries) Pick(e.value, vat == e.key, () => setState(() => vat = e.key), raised: true),
        Soft('넣고 다시 계산', _enter, raised: true)]]);
  }
}

class _Options extends StatefulWidget {
  const _Options(this.rules, this.docs, this.old);
  final Json rules, old;
  final List<Doc> docs;

  @override
  State<_Options> createState() => _OptionsState();
}

class _OptionsState extends State<_Options> {
  late final next = <String, dynamic>{...widget.old};
  late final list = (widget.rules['options'] as List).cast<Json>();
  late final at = {for (final o in list) if (o['kind'] == 'won' || o['kind'] == 'km') '${o['key']}': TextEditingController(text: next[o['key']] == null ? '' : num2(next[o['key']] as num))};
  final wrong = <String, String>{};

  @override
  void dispose() {
    for (final c in at.values) {
      c.dispose();
    }
    super.dispose();
  }

  void _done() {
    wrong.clear();
    for (final e in at.entries) {
      try {
        final v = _parse('won', e.value.text);
        v == null ? next.remove(e.key) : next[e.key] = v;
      } on FormatException catch (x) {
        wrong[e.key] = x.message;
      }
    }
    wrong.isEmpty ? Navigator.pop(context, next) : setState(() {});
  }

  List<String> get _names {
    final row = (widget.rules['rows'] as List).cast<Json>().firstWhere((r) => r['kind'] == 'extras');
    return {...(row['names'] as Json).values.cast<String>(), for (final d in widget.docs) for (final i in d.values!['items'] as List) if ((i as Json)['key'] == 'other') '${i['label']}'}.toList();
  }

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
    Text('비교 조건', style: Theme.of(context).textTheme.titleLarge), const Gap(12),
    for (final o in list) ...switch (o['kind']) {
      'choice' => [Label('${o['label']}'), for (final e in (o['choices'] as Json).entries) Pick('${e.value}', (next[o['key']] ?? (o['choices'] as Json).keys.first) == e.key, () => setState(() => next['${o['key']}'] = e.key))],
      'skip' => [Label('${o['label']}'), for (final n in _names) Pick(n, (next[o['key']] as List? ?? const []).contains(n), () => setState(() {
        final off = [...(next[o['key']] as List? ?? const [])];
        if (!off.remove(n)) off.add(n);
        off.isEmpty ? next.remove(o['key']) : next['${o['key']}'] = off;
      }))],
      _ => [Field('${o['label']} (${_units[o['kind']]})', at[o['key']]!, number: true, error: wrong[o['key']])]},
    const Gap(16), Main('적용', _done)]);
}

/// 달마다 그만둘 때 내는 돈.
class _Graph extends StatelessWidget {
  const _Graph(this.series, this.month);
  final List<(String, List<num?>)> series;
  final int month;
  static Color color(int i, Tone t) => [t.accent, t.ink, t.dim, t.ok, t.marker][i % 5];

  @override
  Widget build(BuildContext context) => Semantics(label: '그만두는 달마다 내는 돈을 그린 그래프', child: TweenAnimationBuilder<double>(tween: Tween(begin: 0, end: 1), duration: ms(context, 600), curve: curve,
    builder: (_, v, _) => CustomPaint(size: Size.infinite, painter: _Lines(series, month, v, Tone.of(context)))));
}

class _Lines extends CustomPainter {
  _Lines(this.series, this.month, this.part, this.t);
  final List<(String, List<num?>)> series;
  final int month;
  final double part;
  final Tone t;

  @override
  void paint(Canvas canvas, Size size) {
    final all = [for (final s in series) ...s.$2.nonNulls], n = series.first.$2.length;
    if (all.isEmpty) return;
    final top = max(1, all.reduce(max)), h = size.height - 6;
    Offset at(int i, num v) => Offset(n == 1 ? 0 : i / (n - 1) * size.width, 6 + (1 - v / top) * (h - 6));
    canvas.drawLine(Offset(0, h), Offset(size.width, h), Paint()..color = t.line);
    canvas.drawLine(at(month - 1, 0), at(month - 1, top), Paint()..color = t.line..strokeWidth = 1.5);
    canvas.save();
    canvas.clipRect(Rect.fromLTWH(-8, -8, (size.width + 16) * part, size.height + 16));
    for (final (i, s) in series.indexed.toList().reversed) {
      final path = Path(), paint = Paint()..color = _Graph.color(i, t)..style = PaintingStyle.stroke..strokeWidth = 3..strokeJoin = StrokeJoin.round;
      var on = false;
      for (final (k, v) in s.$2.indexed) {
        if (v == null) {
          on = false;
          continue;
        }
        final p = at(k, v);
        on ? path.lineTo(p.dx, p.dy) : path.moveTo(p.dx, p.dy);
        on = true;
      }
      canvas.drawPath(path, paint);
      final v = s.$2[month - 1];
      if (v != null) canvas.drawCircle(at(month - 1, v), 5, Paint()..color = paint.color);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_Lines old) => true;
}
