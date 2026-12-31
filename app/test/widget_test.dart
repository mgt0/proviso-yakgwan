import 'package:flutter_test/flutter_test.dart';
import 'package:proviso/calc.dart';
import 'package:proviso/quote.dart';
import 'package:proviso/shops.dart';

void main() {
  test('견적서 합계는 줄마다 세액을 버리고 더한다', () {
    final q = Quote.sample();
    expect((q.supply, q.tax, q.total), (81500, 8150, 89650));
    expect(q.spelled, '일금 팔만구천육백오십원정');
    q.items.add(Item({'name': '모르는 값'}));
    expect((q.total, q.unknown), (89650, 1));
  });
  test('수량이 바뀌면 그 수량의 단가를 쓴다', () {
    final i = Quote.sample().items.first;
    expect((i..count(9)).price, 5200);
    expect((i..count(100)).price, 4300);
  });
  test('기록에서 다시 열어도 값이 같다', () {
    final q = Quote.sample();
    expect(Quote.from(q.json).json, q.json);
  });
  test('환불금은 0원 아래로 내려가지 않는다', () {
    final r = Refund(660000, 10, 10000);
    expect((r.after(0), r.after(30), r.after(60), r.zeroDay), (594000, 294000, 0, 60));
  });
  test('위약금을 모르면 환불금을 계산하지 않는다', () {
    Map<String, dynamic> facts(num? penalty) => {'fee': {'value': 660000}, 'daily': {'value': 10000}, 'penalty': penalty == null ? null : {'value': penalty}};
    expect(Refund.of(facts(null)), isNull);
    expect(Refund.of(facts(0))!.after(0), 660000);
  });
  test('쇼핑몰 주소는 https이고 찾는 말이 그대로 들어간다', () {
    for (final url in [for (final s in shops.values) ...s.values]) {
      expect(url, startsWith('https://'));
      if (takesWord(url)) expect(Uri.parse(shopLink(url, ' 모터 & 바퀴 ')).queryParameters.values.last, '모터 & 바퀴');
    }
  });
  test('숫자가 아닌 값은 0으로 치지 않는다', () {
    expect((typed(''), typed('1,200원'), typed('12,00')!.isNaN), (null, 1200, true));
  });
}
