// 견적서의 데이터와 계산. 화면과 PDF가 같은 값을 쓴다.
import 'dart:math';

import 'calc.dart';

const forms = {'electronic': '전자 부품', 'mechanical': '기구·제작', 'goods': '물품 구매'};

/// 공급자 칸의 순서. 대표 견적서 양식의 오른쪽 표와 같다 [D-20261231-22].
const partyRows = {'number': '등록번호', 'name': '상호(이름)', 'owner': '대표자', 'address': '주소', 'type': '업태', 'item': '종목', 'phone': '전화'};

class Item {
  Item([Json? j]) : text = {for (final k in keys) k: '${j?[k] ?? ''}'}, qty = j?['qty'] as int? ?? 1, price = j?['price'] as num?,
    tiers = ((j?['tiers'] ?? const []) as List).cast<Json>(), least = j?['least'] as int? ?? 1, step = j?['step'] as int? ?? 1;

  /// 찾은 부품을 담는다. 원화가 아닌 값은 단가로 쓰지 않는다.
  factory Item.found(Json p, int qty) {
    final krw = [for (final t in (p['prices'] as List).cast<Json>()) if (t['currency'] == 'KRW')
      {'qty': t['qty'], 'price': p['with_vat'] == true ? withoutVat(t['price'] as num) : t['price']}];
    return Item({for (final k in ['name', 'mpn', 'maker', 'spec', 'shop', 'link']) k: p[k], 'tiers': krw, 'least': p['least'], 'step': p['step']})..count(qty);
  }

  static const keys = ['ref', 'name', 'mpn', 'maker', 'spec', 'material', 'process', 'unit', 'shop', 'note', 'link'];
  final Map<String, String> text;
  final List<Json> tiers; // 수량별 단가 {qty, price}, 부가세 뺀 원화
  final int least, step;
  int qty;
  num? price; // 부가세를 뺀 단가. 모르면 null이고 0원으로 치지 않는다

  String get name => text['name']!.isEmpty ? text['mpn']! : text['name']!;
  String get spec => [text['spec'], text['mpn'] == name ? '' : text['mpn'], text['material'], text['process']].where((t) => t!.isNotEmpty).join(' · ');
  ({int supply, int tax})? get sum => line(qty, price);

  /// 수량을 바꾸면 그 수량의 단가로 맞춘다.
  void count(int n) {
    final up = max(0, n - least);
    qty = (least + (up / step).ceil() * step).clamp(1, 10000000);
    final fit = tiers.where((t) => (t['qty'] as int) <= qty);
    if (fit.isNotEmpty) price = fit.reduce((a, b) => (a['qty'] as int) >= (b['qty'] as int) ? a : b)['price'] as num;
  }

  Json get bom => {...text, 'qty': qty, 'price': price};
  Json get json => {...bom, 'tiers': tiers, 'least': least, 'step': step};
}

class Quote {
  Quote(this.form, {List<Item>? items}) : items = items ?? [], day = today(), number = '${iso(today()).replaceAll('-', '')}-${two(DateTime.now().hour)}${two(DateTime.now().minute)}';

  Quote.from(Json j) : form = j['form'] as String, number = j['number'] as String, day = DateTime.parse(j['day'] as String),
    items = [for (final i in j['items'] as List) Item(i as Json)], to = j['to'] as String, valid = j['valid'] as int, due = j['due'] as String, pay = j['pay'] as String,
    note = j['note'] as String, sample = j['sample'] == true;

  /// 처음 보는 사람을 위한 예시. 값은 지어낸 것이다.
  factory Quote.sample() => Quote('electronic', items: [
    Item({'ref': 'U1', 'name': 'Wi-Fi 모듈', 'mpn': 'ESP32-WROOM-32E-N4', 'maker': 'Espressif', 'qty': 10, 'price': 4800, 'tiers': [{'qty': 1, 'price': 5200}, {'qty': 10, 'price': 4800}, {'qty': 100, 'price': 4300}]}),
    Item({'ref': 'U2', 'name': '모터 드라이버', 'mpn': 'TB6612FNG', 'maker': 'Toshiba', 'qty': 10, 'price': 3200}),
    Item({'ref': 'R1-R10', 'name': '칩 저항 10kΩ', 'mpn': 'RC0603FR-0710KL', 'maker': 'YAGEO', 'qty': 100, 'price': 15})])
    ..sample = true..to = '서울로봇고등학교';

  final String form;
  String number, to = '', due = '', pay = '', note = '';
  DateTime day;
  int valid = 14;
  final List<Item> items;
  bool sample = false;

  int get supply => items.fold(0, (n, i) => n + (i.sum?.supply ?? 0));
  int get tax => items.fold(0, (n, i) => n + (i.sum?.tax ?? 0));
  int get total => supply + tax;
  int get unknown => items.where((i) => i.price == null).length;
  String get title => to.isNotEmpty ? '$to 견적서' : items.isEmpty ? '${forms[form]} 견적서' : '${items.first.name}${items.length > 1 ? ' 외 ${items.length - 1}건' : ''}';
  String get until => korean(DateTime(day.year, day.month, day.day + valid));
  String get spelled => '일금 ${hangul(total)}원정';

  static const heads = ['품명', '규격', '수량', '단가', '공급가액', '세액', '비고'];
  List<List<String>> get rows => [for (final i in items) [
    i.name, i.spec, '${num2(i.qty)}${i.text['unit']}', i.price == null ? '확인 필요' : num2(i.price!),
    i.sum == null ? '' : num2(i.sum!.supply), i.sum == null ? '' : num2(i.sum!.tax), i.text['note']!]];
  List<String> get last => ['계', '', '', '', num2(supply), num2(tax), ''];
  List<(String, String)> get terms => [
    ('유효기간', '$until까지 (견적일부터 $valid일)'), if (due.isNotEmpty) ('납기', due), if (pay.isNotEmpty) ('결제조건', pay), if (note.isNotEmpty) ('비고', note),
    if (unknown > 0) ('안내', '단가를 모르는 품목 $unknown개는 합계에 넣지 않았습니다.'), if (sample) ('안내', '예시로 만든 견적서입니다. 가격은 실제 값이 아닙니다.')];

  Json get json => {'form': form, 'number': number, 'day': iso(day), 'to': to, 'valid': valid, 'due': due, 'pay': pay, 'note': note, 'sample': sample, 'items': [for (final i in items) i.json]};
}
