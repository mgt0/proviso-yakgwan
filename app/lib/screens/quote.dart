// 견적서: 양식 고르기 → 부품 찾기·직접 적기 → 편집 → 대표 양식 미리보기 → PDF·엑셀.
import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../calc.dart';
import '../pdf.dart';
import '../quote.dart';
import '../session.dart';
import '../shops.dart';
import '../ui.dart';
import 'settings.dart' show Links;

export '../quote.dart' show Quote;

class QuoteForm extends StatefulWidget {
  const QuoteForm({super.key});

  @override
  State<QuoteForm> createState() => _QuoteFormState();
}

class _QuoteFormState extends State<QuoteForm> with Busy {
  void _start(Quote q) => swap(context, QuoteEdit(q));

  Future<void> _read() => run(() async {
    final f = await FilePicker.pickFile(type: FileType.custom, allowedExtensions: ['xlsx']);
    if (f == null) return;
    final got = await session.api.upload('bom/read', f.name, await f.readAsBytes()) as Json;
    final items = [for (final i in got['items'] as List) Item(i as Json)];
    if (items.isEmpty) throw Problem('EMPTY', '부품표를 찾지 못했어요. 첫 줄에 품명과 수량이 있는지 확인해 주세요.');
    bool has(String k) => items.any((i) => i.text[k]!.isNotEmpty);
    if (!mounted) return;
    final skipped = got['skipped'] as int? ?? 0;
    if (skipped > 0) toast(context, '$skipped줄은 수량을 읽지 못했거나 500개를 넘어 뺐어요');
    _start(Quote(has('material') || has('process') ? 'mechanical' : has('mpn') ? 'electronic' : 'goods', items: items));
  });

  @override
  Widget build(BuildContext context) => Screen(children: [
    const Head('어떤 부품표로\n시작할까요?', note: '고른 양식대로 견적서와 부품표 엑셀이 나와요.'),
    Go(forms['electronic']!, () => _start(Quote('electronic')), note: '품번, 제조사, 구매처를 적는 회로 부품표'),
    Go(forms['mechanical']!, () => _start(Quote('mechanical')), note: '재질, 치수, 가공을 적는 제작 부품표'),
    Go(forms['goods']!, () => _start(Quote('goods')), note: '규격과 단위를 적는 물품 목록'), const Gap(20),
    Soft('엑셀 부품표 불러오기', _read, busy: busy, icon: Icons.table_chart_outlined), const Gap(4),
    Center(child: Plain('예시로 먼저 보기', () => _start(Quote.sample())))]);
}

class QuoteEdit extends StatefulWidget {
  const QuoteEdit(this.quote, {super.key, this.id});
  final Quote quote;
  final int? id;

  @override
  State<QuoteEdit> createState() => _QuoteEditState();
}

class _QuoteEditState extends State<QuoteEdit> {
  late int? id = widget.id;
  Timer? _soon;
  Future<void> _saving = Future.value();
  late final to = TextEditingController(text: q.to), due = TextEditingController(text: q.due), pay = TextEditingController(text: q.pay), note = TextEditingController(text: q.note);

  Quote get q => widget.quote;

  /// 고칠 때마다 잠시 뒤 기록에 남긴다.
  void _edit(VoidCallback change) {
    setState(change);
    _soon?.cancel();
    _soon = Timer(const Duration(milliseconds: 700), _store);
  }

  void _store() {
    _soon = null;
    if (q.sample || q.items.isEmpty) return;
    _saving = _saving.then((_) async {
      try {
        id = await session.record('quote', q.title, q.json, id: id);
      } on Problem catch (e) {
        if (mounted) toast(context, '기록하지 못했어요. ${e.message}');
      }
    });
  }

  @override
  void dispose() {
    if (_soon != null) {
      _soon!.cancel();
      scheduleMicrotask(_store); // 화면을 닫는 중에는 홈을 다시 그릴 수 없다
    }
    for (final c in [to, due, pay, note]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _open(Item? old) async {
    final got = await go<Object>(context, ItemEdit(q.form, old));
    if (got is Item) _edit(() => old == null ? q.items.add(got) : q.items[q.items.indexOf(old)] = got);
    if (got == false) _edit(() => q.items.remove(old));
  }

  Future<void> _more() async {
    if (q.form == 'mechanical') return _open(null);
    await go<void>(context, PartSearch(q));
    if (mounted) _edit(() {});
  }

  @override
  Widget build(BuildContext context) {
    final t = Tone.of(context), s = Theme.of(context).textTheme;
    final more = q.form == 'mechanical' ? '부품 적기' : '부품 찾기';
    return Screen(title: '견적서', action: q.items.isEmpty ? null : Plain('직접 적기', () => _open(null)),
      bottom: q.items.isEmpty ? Pair(Soft('직접 적기', () => _open(null)), Main(more, _more)) : Pair(Soft(more, _more), Main('미리보기', () => go(context, QuotePreview(q)))),
      children: q.items.isEmpty ? [const Head('무엇을\n담을까요?', note: '부품을 찾아 담거나 직접 적을 수 있어요.')] : [
        const Label('부가세 포함 합계'), Amount(q.total, won), const Gap(4),
        Note('공급가액 ${won(q.supply)} · 부가세 ${won(q.tax)}'), const Gap(20),
        if (q.sample) const Block(warm: true, children: [Text('예시 견적서예요. 가격은 실제 값이 아니고 기록에 남지 않아요.')]),
        if (q.unknown > 0) Block(warm: true, children: [Text('단가를 모르는 품목 ${q.unknown}개는 합계에 넣지 않았어요.')]),
        for (final i in q.items) Block(key: ObjectKey(i), children: [
          InkWell(onTap: () => _open(i), child: Row(children: [
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(i.name, style: s.titleMedium), if (i.spec.isNotEmpty) Text(i.spec, style: s.bodySmall)])),
            Icon(Icons.chevron_right_rounded, color: t.dim, semanticLabel: '고치기')])), const Gap(14),
          Row(children: [
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(i.sum == null ? '단가 확인 필요' : won(i.sum!.supply), style: s.titleMedium!.copyWith(color: i.sum == null ? t.warn : null)),
              if (i.price != null) Note('개당 ${won(i.price!)}')])),
            Count('${i.name} 수량', num2(i.qty), less: i.qty <= i.least ? null : () => _edit(() => i.count(i.qty - i.step)), more: () => _edit(() => i.count(i.qty + i.step)), onTap: () => _open(i))])]),
        Block(children: [
          Field('받는 곳', to, hint: '회사나 사람 이름', raised: true, max: 60, onChanged: (v) => _edit(() => q.to = v.trim())),
          Go('보내는 곳', () async {
            await go<void>(context, const Party());
            if (mounted) setState(() {});
          }, value: '${session.party['name'] ?? '적어 주세요'}'),
          Go('견적일', () async {
            final d = await pickDay(context, q.day);
            if (d != null) _edit(() => q.day = d);
          }, value: korean(q.day)), const Gap(8),
          Row(children: [Expanded(child: Text('유효기간', style: s.titleMedium)), Count('유효기간', '${q.valid}일', less: q.valid > 1 ? () => _edit(() => q.valid--) : null, more: () => _edit(() => q.valid++))]), const Gap(20),
          Field('납기', due, hint: '예: 주문 뒤 7일', raised: true, max: 80, onChanged: (v) => _edit(() => q.due = v.trim())),
          Field('결제조건', pay, hint: '예: 납품 뒤 계좌이체', raised: true, max: 80, onChanged: (v) => _edit(() => q.pay = v.trim())),
          Field('비고', note, raised: true, lines: 4, max: 400, onChanged: (v) => _edit(() => q.note = v.trim()))])]);
  }
}

const _labels = {
  'electronic': {'name': '품명', 'mpn': '품번(MPN)', 'maker': '제조사', 'spec': '규격', 'ref': '참조 번호', 'shop': '구매처', 'link': '구매 링크'},
  'mechanical': {'name': '품명', 'ref': '부품 번호', 'material': '재질', 'spec': '치수(mm)', 'process': '가공', 'note': '비고'},
  'goods': {'name': '품명', 'spec': '규격', 'unit': '단위', 'shop': '구매처', 'link': '구매 링크', 'note': '비고'}};

/// 품목 하나를 적는다. 고친 Item을, 지우면 false를 돌려준다.
class ItemEdit extends StatefulWidget {
  const ItemEdit(this.form, this.old, {super.key, this.start});
  final String form;
  final Item? old, start; // start는 새 품목에 미리 적어 둘 값

  @override
  State<ItemEdit> createState() => _ItemEditState();
}

class _ItemEditState extends State<ItemEdit> {
  late final item = Item((widget.old ?? widget.start)?.json);
  late final at = {for (final k in _labels[widget.form]!.keys) k: TextEditingController(text: item.text[k])};
  late final qty = TextEditingController(text: num2(item.qty)), price = TextEditingController(text: item.price == null ? '' : num2(item.price!));
  Map<String, String> wrong = {};

  @override
  void dispose() {
    for (final c in [...at.values, qty, price]) {
      c.dispose();
    }
    super.dispose();
  }

  void _done() {
    final n = typed(qty.text), p = typed(price.text), link = at['link']?.text.trim() ?? '';
    wrong = {
      if (at['name']!.text.trim().isEmpty && (at['mpn']?.text.trim() ?? '').isEmpty) 'name': '품명을 적어 주세요.',
      if (n == null || n.isNaN || n != n.roundToDouble() || n < 1 || n > 10000000) 'qty': '1부터 10,000,000까지 정수로 적어 주세요.',
      if (p != null && (p.isNaN || p > 1000000000000)) 'price': '숫자로 적어 주세요. 모르면 비워 두세요.',
      if (link.isNotEmpty && !RegExp(r'^https://\S+$').hasMatch(link)) 'link': 'https://로 시작하는 주소를 붙여 넣어 주세요.'};
    if (wrong.isNotEmpty) return setState(() {});
    for (final e in at.entries) {
      item.text[e.key] = e.value.text.trim();
    }
    final kept = price.text == (item.price == null ? '' : num2(item.price!));
    if (kept && n!.toInt() != item.qty) {
      item.count(n.toInt());
    } else {
      item.qty = n!.toInt();
      item.price = kept ? item.price : p;
    }
    Navigator.pop(context, item);
  }

  @override
  Widget build(BuildContext context) => Screen(title: widget.old == null ? '품목 적기' : '품목 고치기',
    action: widget.old == null ? null : Plain('지우기', () => Navigator.pop(context, false)), bottom: Main(widget.old == null ? '담기' : '저장', _done), children: [
      Field('품명', at['name']!, error: wrong['name'], auto: widget.old == null),
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(flex: 2, child: Field('수량', qty, number: true, error: wrong['qty'])), const Gap(10),
        Expanded(flex: 3, child: Field('단가 (부가세 빼고)', price, number: true, hint: '모르면 비워 두세요', error: wrong['price']))]),
      for (final e in _labels[widget.form]!.entries) if (e.key != 'name') Field(e.value, at[e.key]!, error: wrong[e.key], max: e.key == 'link' ? 2000 : 200),
      if (widget.old == null && item.text['link']!.isNotEmpty) const Note('구매 링크에는 검색 화면 주소를 넣어 뒀어요. 고른 상품의 주소로 바꾸면 바로 찾아갈 수 있어요.', big: true),
      if (item.text['link']!.startsWith('https://')) Go('구매 페이지 열기', () => openLink(context, item.text['link']!))]);
}

class PartSearch extends StatefulWidget {
  const PartSearch(this.quote, {super.key});
  final Quote quote;

  @override
  State<PartSearch> createState() => _PartSearchState();
}

class _PartSearchState extends State<PartSearch> with Busy {
  final word = TextEditingController();
  Json? found;
  String? failed, visited; // visited는 방금 연 쇼핑몰
  bool cheap = false, stocked = false, more = false;
  String get shop => widget.quote.form;

  @override
  void dispose() {
    word.dispose();
    super.dispose();
  }

  Future<void> _find() => run(() async {
    if (word.text.trim().length < 2) return setState(() => failed = '두 글자 이상 적어 주세요.');
    setState(() => failed = found = null);
    try {
      final got = await session.api.post('parts', {'shop': shop, 'word': word.text.trim()}) as Json;
      if (mounted) setState(() => found = got);
    } on Problem catch (e) {
      if (mounted) setState(() => failed = e.message);
    }
  });

  /// 쇼핑몰의 검색 화면을 연다. 돌아오면 고른 상품을 적을 수 있게 이름을 남긴다.
  Future<void> _visit(String name, String url) async {
    final said = word.text.trim();
    if (said.length < 2) return setState(() => failed = '두 글자 이상 적어 주세요.');
    setState(() {
      failed = null;
      visited = name;
    });
    if (!takesWord(url)) await copy(context, said);
    if (mounted) await openLink(context, shopLink(url, said));
  }

  Future<void> _byHand([String? from]) async {
    final link = from == null ? '' : shopLink(shops[shop]![from]!, word.text);
    final got = await go<Object>(context, ItemEdit(shop, null, start: Item({'name': word.text.trim(), 'shop': from ?? '', 'link': link})));
    if (got is Item) setState(() => widget.quote.items.add(got));
  }

  Future<void> _pick(Json p) async {
    final item = await panel<Item>(context, (_) => _Tiers(p));
    if (item == null || !mounted) return;
    setState(() => widget.quote.items.add(item));
    toast(context, '${item.name} 담았어요');
  }

  @override
  Widget build(BuildContext context) {
    final s = Theme.of(context).textTheme, n = widget.quote.items.length;
    final all = (found?['parts'] as List?)?.cast<Json>() ?? [], off = shop == 'goods' && (session.health['parts'] as Map?)?[shop] != true;
    final list = [for (final p in all) if (!stocked || (p['stock'] as num? ?? 1) > 0) p];
    if (cheap) list.sort((a, b) => _least(a).compareTo(_least(b)));
    final rates = (found?['rates'] as Json? ?? {}).entries, missing = (found?['missing'] as List? ?? []).join(', ');
    return Screen(title: shop == 'goods' ? '물품 찾기' : '부품 찾기', bottom: n == 0 ? null : Main('담은 품목 $n개 보기', () => Navigator.pop(context)), children: [
      Field('', word, hint: shop == 'goods' ? '물품 이름' : '품번이나 부품 이름', error: failed, auto: true, max: 80, onDone: off ? null : _find),
      if (!off) ...[Soft('찾기', _find, busy: busy, icon: Icons.search_rounded), const Gap(8),
        Go('쇼핑몰 ${shops[shop]!.length}곳에서 찾기', () => setState(() => more = !more), note: '적은 말로 쇼핑몰의 검색 화면을 열어요', tail: Icon(more ? Icons.expand_less_rounded : Icons.expand_more_rounded, color: Tone.of(context).dim))],
      if (off || more) ...[
        if (off) const Label('어디에서 찾을까요?'), const Gap(4),
        Wrap(spacing: 8, runSpacing: 8, children: [for (final e in shops[shop]!.entries) Chip2(e.key, visited == e.key, () => _visit(e.key, e.value))]), const Gap(16)],
      if (visited != null) Block(warm: true, children: [
        Text('$visited에서 골랐나요?', style: s.titleMedium), const Gap(4),
        const Note('상품 이름과 가격, 주소를 적으면 견적서와 엑셀에 함께 들어가요.', big: true), const Gap(12),
        Soft('고른 상품 적기', () => _byHand(visited), raised: true)]),
      if (off) ...[
        const Note('앱 안에서 가격까지 바로 보려면 11번가 검색 키가 필요해요.', big: true),
        Center(child: Plain('연결 상태 보기', () => go(context, const Links())))]
      else ...[const Gap(8),
        if (found == null && failed == null && !busy && shop == 'electronic') Wrap(spacing: 8, runSpacing: 8, children: [
          for (final w in const ['ESP32', '모터 드라이버', '온도 센서', '저항 10k 0603']) Chip2(w, false, () {
            word.text = w;
            _find();
          })]),
        if (found != null && all.isEmpty) Note('맞는 상품이 없어요. 품번이나 영어 이름으로 다시 찾아보세요.', big: true),
        if (missing.isNotEmpty) Block(warm: true, children: [Note('$missing에서는 답이 없었어요. 나머지에서 찾은 결과예요.', big: true)]),
        if (all.isNotEmpty) ...[
          Wrap(spacing: 8, runSpacing: 8, children: [
            Chip2('낮은 가격순', cheap, () => setState(() => cheap = !cheap)),
            if (shop == 'electronic') Chip2('재고 있는 것만', stocked, () => setState(() => stocked = !stocked))]), const Gap(12),
          Text('상품 ${list.length}개 · ${found!['source']} · ${found!['day']} 조회', style: s.bodySmall),
          for (final e in rates) Note('1 ${e.key} = ${won((e.value as Json)['won'] as num)} (${(e.value as Json)['day']} 환율)'),
          if (shop == 'electronic') Note('해외 배송비, 관세, 부가세는 들어 있지 않아요.'), const Gap(4)],
        for (final p in list) Go('${p['mpn'] == '' || p['mpn'] == null ? p['name'] : p['mpn']}', () => _pick(p),
          note: [if ('${p['mpn'] ?? ''}'.isNotEmpty) p['name'], if ('${p['maker'] ?? ''}'.isNotEmpty) p['maker'], if ('${p['spec'] ?? ''}'.isNotEmpty) p['spec'], if (p['stock'] != null) '재고 ${num2(p['stock'] as num)}개'].join(' · '),
          value: (p['prices'] as List).isEmpty ? '가격 없음' : _cost((p['prices'] as List).first as Json)),
        if (found != null || failed != null) Center(child: Plain('직접 적기', _byHand))]]);
  }
}

/// 가장 적게 살 때의 원화 단가. 모르면 맨 뒤로 보낸다.
num _least(Json p) {
  final first = (p['prices'] as List).firstOrNull as Json?;
  return first?['currency'] == 'KRW' ? first!['price'] as num : double.infinity;
}

String _money(Json t) => t['currency'] == 'USD' ? '\$${t['price']}' : '${t['price']} ${t['currency']}';
String _cost(Json t) => t['currency'] != 'KRW' ? _money(t) : [won(t['price'] as num), if (t['was'] != null) _money(t['was'] as Json)].join('\n');

/// 담을 수량을 고른다. 수량별 단가가 있으면 함께 보여 준다.
class _Tiers extends StatefulWidget {
  const _Tiers(this.part);
  final Json part;

  @override
  State<_Tiers> createState() => _TiersState();
}

class _TiersState extends State<_Tiers> {
  late final item = Item.found(widget.part, 1);

  @override
  Widget build(BuildContext context) {
    final p = widget.part, s = Theme.of(context).textTheme, prices = (p['prices'] as List).cast<Json>();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text('${p['name']}', style: s.titleLarge), const Gap(4), Text([p['mpn'], p['maker'], p['spec'], p['shop']].where((t) => '${t ?? ''}'.isNotEmpty).join(' · '), style: s.bodySmall), const Gap(16),
      for (final t in prices) Fact(prices.length == 1 ? '가격' : '${num2(t['qty'] as num)}개부터', _cost(t).replaceAll('\n', ' · ')),
      if (p['with_vat'] == true) Note('부가세가 든 가격이라 견적서에는 부가세를 뺀 값으로 넣어요.'),
      if (item.price == null) Note('원화 가격이 없어요. 담은 뒤 단가를 직접 적어 주세요.'),
      if ('${p['note'] ?? ''}'.isNotEmpty) Note('${p['note']}'),
      if (p['link'] != null) Go('구매 페이지 열기', () => openLink(context, '${p['link']}')), const Gap(12),
      Row(children: [
        Expanded(child: Text(item.sum == null ? '단가 확인 필요' : won(item.sum!.supply), style: s.titleLarge)),
        Count('수량', num2(item.qty), less: item.qty <= item.least ? null : () => setState(() => item.count(item.qty - item.step)), more: () => setState(() => item.count(item.qty + item.step)))]), const Gap(20),
      Main('담기', () => Navigator.pop(context, item))]);
  }
}

/// 공급자 정보. 이 기기에만 저장한다.
class Party extends StatefulWidget {
  const Party({super.key});

  @override
  State<Party> createState() => _PartyState();
}

class _PartyState extends State<Party> {
  late final at = {for (final k in partyRows.keys) k: TextEditingController(text: '${session.party[k] ?? ''}')};

  @override
  void dispose() {
    for (final c in at.values) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Screen(title: '보내는 곳', bottom: Main('저장', () {
      session.set(party: {for (final e in at.entries) e.key: e.value.text.trim()});
      Navigator.pop(context);
    }), children: [
      const Head('견적서에 적을\n공급자 정보예요', note: '한 번 적으면 다음 견적서에도 들어가요. 사업자가 아니면 등록번호는 비워 두세요.'),
      for (final k in ['name', 'owner', 'number', 'address', 'type', 'item', 'phone']) Field(partyRows[k]!, at[k]!, max: 80)]);
}

class QuotePreview extends StatefulWidget {
  const QuotePreview(this.quote, {super.key});
  final Quote quote;

  @override
  State<QuotePreview> createState() => _QuotePreviewState();
}

class _QuotePreviewState extends State<QuotePreview> {
  String? making;
  Quote get q => widget.quote;

  Future<void> _make(String what, Future<bool> Function() work) async {
    setState(() => making = what);
    try {
      if (await work() && mounted) go(context, _Saved(what));
    } on Problem catch (e) {
      if (mounted) toast(context, e.message);
    } catch (_) {
      if (mounted) toast(context, '$what 파일을 만들지 못했어요. 다시 해 주세요.');
    } finally {
      if (mounted) setState(() => making = null);
    }
  }

  Future<bool> _pdf() async {
    final bytes = await quotePdf(q, session.party);
    return mounted && await save(context, '${q.title}.pdf', bytes, 'application/pdf');
  }

  Future<bool> _bom() async {
    final bytes = await session.api.bytes('bom', {'form': q.form, 'title': q.title, 'items': [for (final i in q.items) i.bom]});
    return mounted && await save(context, '${q.title} 부품표.xlsx', bytes, 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet');
  }

  @override
  Widget build(BuildContext context) => Screen(title: '미리보기',
    bottom: Pair(Soft('부품표 엑셀', making == null ? () => _make('엑셀', _bom) : null, busy: making == '엑셀'), Main('PDF로 저장', making == null ? () => _make('PDF', _pdf) : null, busy: making == 'PDF')),
    children: [
      const Head('이대로\n저장할까요?'), if ('${session.party['name'] ?? ''}'.isEmpty) Block(warm: true, onTap: () async {
        await go<void>(context, const Party());
        if (mounted) setState(() {});
      }, children: const [Text('보내는 곳이 비어 있어요. 눌러서 적어 주세요.')]),
      Container(color: const Color(0xFFF5F5F5), padding: const EdgeInsets.all(12), child: InteractiveViewer(maxScale: 4, child: FittedBox(fit: BoxFit.fitWidth, child: _Paper(q, session.party)))), const Gap(10),
      Note('두 손가락으로 벌리면 크게 보여요. 엑셀에는 구매 링크가 함께 들어가요.')]);
}

/// pdf.dart와 같은 배치의 화면용 종이.
class _Paper extends StatelessWidget {
  const _Paper(this.q, this.party);
  final Quote q;
  final Json party;
  static const _ink = Color(0xFF303841), _shade = Color(0xFFF5F5F5);

  @override
  Widget build(BuildContext context) {
    final base = Theme.of(context).textTheme.bodySmall!.copyWith(color: _ink, fontSize: 10, height: 1.35);
    final bold = base.copyWith(fontWeight: FontWeight.w700), edge = TableBorder.all(color: _ink, width: .6);
    Widget cell(String t, [TextStyle? s, TextAlign a = TextAlign.left]) => Padding(padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 6), child: Text(t, style: s ?? base, textAlign: a));
    TableRow row(List<String> r, {bool head = false, bool sum = false}) => TableRow(decoration: head || sum ? const BoxDecoration(color: _shade) : null, children: [
      for (final (i, t) in r.indexed) cell(t, head || sum ? bold : base, head || (sum && i == 0) ? TextAlign.center : i >= 2 && i <= 5 ? TextAlign.right : TextAlign.left)]);
    return MediaQuery.withNoTextScaling(child: Container(width: 595, constraints: const BoxConstraints(minHeight: 842), color: Colors.white, padding: const EdgeInsets.all(36), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('No. ${q.number}', style: base), Center(child: Text('견   적   서', style: bold.copyWith(fontSize: 26))), const Gap(22),
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(flex: 4, child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(korean(q.day), style: base.copyWith(fontSize: 11)), const Gap(18), Text('${q.to.isEmpty ? '            ' : q.to} 귀하', style: bold.copyWith(fontSize: 15)), const Gap(18),
          Text('아래와 같이 견적합니다.', style: base.copyWith(fontSize: 11))])), const Gap(16),
        Expanded(flex: 5, child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Container(color: _shade, padding: const EdgeInsets.all(5), child: Text('공 급 자', textAlign: TextAlign.center, style: bold)),
          Table(border: edge, columnWidths: const {0: FixedColumnWidth(66)}, children: [for (final e in partyRows.entries) TableRow(children: [cell(e.value, bold),
            e.key == 'owner' ? Row(children: [Expanded(child: cell('${party[e.key] ?? ''}')), cell('(인)')]) : cell('${party[e.key] ?? ''}')])])]))]), const Gap(16),
      Table(border: edge, defaultVerticalAlignment: TableCellVerticalAlignment.middle, columnWidths: const {0: FixedColumnWidth(110)}, children: [TableRow(children: [
        cell('합계금액\n(공급가액 + 세액)', bold, TextAlign.center), Padding(padding: const EdgeInsets.all(9), child: Text('${q.spelled} (₩${num2(q.total)})', style: bold.copyWith(fontSize: 13)))])]), const Gap(10),
      Table(border: edge, defaultVerticalAlignment: TableCellVerticalAlignment.middle, columnWidths: {for (final (i, w) in widths.indexed) i: FlexColumnWidth(w)}, children: [
        row(Quote.heads, head: true), for (final r in q.rows) row(r), row(q.last, sum: true)]), const Gap(14),
      for (final (name, value) in q.terms) Padding(padding: const EdgeInsets.only(bottom: 5), child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [SizedBox(width: 60, child: Text(name, style: bold)), Expanded(child: Text(value, style: base))]))])));
  }
}

class _Saved extends StatelessWidget {
  const _Saved(this.what);
  final String what;

  @override
  Widget build(BuildContext context) => Screen(bottom: Pair(Soft('더 저장하기', () => Navigator.pop(context)), Main('홈으로', () => Navigator.popUntil(context, (r) => r.isFirst))), children: [
    const Gap(56), const Center(child: Done()), const Gap(24),
    Text('$what 파일을 만들었어요', textAlign: TextAlign.center, style: Theme.of(context).textTheme.titleLarge), const Gap(8),
    Text(kIsWeb ? '브라우저의 다운로드에서 열어 보세요.' : '고른 폴더에서 열어 보세요.', textAlign: TextAlign.center, style: Theme.of(context).textTheme.bodyMedium)]);
}
