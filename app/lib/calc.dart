// 돈과 날짜 계산. 화면을 모른다.
import 'dart:math';

typedef Json = Map<String, dynamic>;

/// 1234567.5 → "1,234,567.5". 소수는 두 자리까지.
String num2(num n) {
  final cut = n.abs().toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '').split('.');
  final whole = cut[0].replaceAllMapped(RegExp(r'\B(?=(\d{3})+$)'), (_) => ',');
  return '${n < 0 && n.abs() >= .005 ? '−' : ''}$whole${cut.length > 1 ? '.${cut[1]}' : ''}';
}

String won(num n) => '${num2(n)}원';

/// 사람이 친 숫자. 빈칸은 null, 숫자가 아니면 NaN.
num? typed(String text) {
  final t = text.trim().replaceFirst(RegExp(r'(원|개월|km|%|개)$', caseSensitive: false), '').trim();
  if (t.isEmpty) return null;
  if (!RegExp(r'^(\d+|\d{1,3}(,\d{3})+)(\.\d+)?$').hasMatch(t)) return double.nan;
  return num.parse(t.replaceAll(',', ''));
}

/// 89650 → "팔만구천육백오십". 견적서의 한글 금액.
String hangul(int n) {
  if (n == 0) return '영';
  const digit = ['', '일', '이', '삼', '사', '오', '육', '칠', '팔', '구'];
  const small = ['', '십', '백', '천'], big = ['', '만', '억', '조'];
  final out = StringBuffer();
  final text = '$n';
  for (var i = 0; i < text.length; i++) {
    final left = text.length - 1 - i, d = int.parse(text[i]);
    if (d > 0) out.write(digit[d] + small[left % 4]);
    if (left % 4 == 0 && n ~/ _pow10(left) % 10000 > 0) out.write(big[left ~/ 4]);
  }
  return out.toString();
}

int _pow10(int e) => int.parse('1${'0' * e}');

/// 견적서 한 줄: 공급가액은 원 단위 반올림, 세액은 10%에서 원 아래를 버린다.
({int supply, int tax})? line(num qty, num? price) {
  if (price == null) return null;
  final supply = (qty * price + 1e-6).round();
  return (supply: supply, tax: supply ~/ 10);
}

/// 부가세가 든 값에서 공급가만.
num withoutVat(num price) => (price / 1.1 * 100).round() / 100;

/// 중도 해지 환불. fee에서 위약금과 이용한 날의 값을 뺀다.
class Refund {
  Refund(this.fee, this.percent, this.daily);

  /// 약관에서 세 값을 모두 찾았을 때만 만든다. 위약금을 모르는데 0%로 치면 돌려받을 돈이 부풀려진다.
  static Refund? of(Json facts) {
    num? value(String key) => (facts[key] as Map?)?['value'] as num?;
    final fee = value('fee'), daily = value('daily'), penalty = value('penalty');
    if (fee == null || daily == null || penalty == null || fee <= 0 || daily <= 0) return null;
    return Refund(fee, penalty, daily);
  }

  final num fee, percent, daily;

  int get penalty => (fee * percent / 100).round();
  // 웹에서는 1 << 50이 0이라 위쪽 한계를 두지 않는다
  int after(int days) => max(0, (fee - penalty - daily * days).round());

  /// 돌려받을 돈이 처음 0원이 되는 날.
  int get zeroDay => max(0, ((fee - penalty) / daily).ceil());
}

String two(int n) => n.toString().padLeft(2, '0');
String iso(DateTime d) => '${d.year}-${two(d.month)}-${two(d.day)}';
String korean(DateTime d) => '${d.year}년 ${d.month}월 ${d.day}일';
DateTime today() => dayOf(DateTime.now());
DateTime dayOf(DateTime d) => DateTime(d.year, d.month, d.day);

/// 두 날 사이의 날 수. 서머타임에 흔들리지 않게 UTC로 센다.
int daysTo(DateTime from, DateTime to) =>
    DateTime.utc(to.year, to.month, to.day).difference(DateTime.utc(from.year, from.month, from.day)).inDays;

/// 캘린더 파일. 하루짜리 일정에 미리 알림을 단다.
String calendar({required String title, required String note, required DateTime day, required int before}) {
  String plain(DateTime d) => iso(d).replaceAll('-', '');
  String safe(String t) => t.replaceAllMapped(RegExp(r'[\\;,]'), (m) => '\\${m[0]}').replaceAll(RegExp(r'\r?\n'), '\\n');
  final now = DateTime.now().toUtc();
  return [
    'BEGIN:VCALENDAR', 'VERSION:2.0', 'PRODID:-//Proviso//KO', 'BEGIN:VEVENT',
    'UID:${now.microsecondsSinceEpoch}@proviso',
    'DTSTAMP:${plain(now)}T${two(now.hour)}${two(now.minute)}${two(now.second)}Z',
    'DTSTART;VALUE=DATE:${plain(day)}',
    'DTEND;VALUE=DATE:${plain(DateTime(day.year, day.month, day.day + 1))}',
    'SUMMARY:${safe(title)}', 'DESCRIPTION:${safe(note)}',
    'BEGIN:VALARM', 'ACTION:DISPLAY', 'DESCRIPTION:${safe(title)}', 'TRIGGER:-P${before}D', 'END:VALARM',
    'END:VEVENT', 'END:VCALENDAR', '',
  ].join('\r\n');
}
