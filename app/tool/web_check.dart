// 웹(자바스크립트)은 정수 계산이 달라서 calc.dart를 따로 확인한다. app/에서:
//   dart compile js -o build/web_check.js tool/web_check.dart && node build/web_check.js
import 'package:proviso/calc.dart';

void main() {
  final r = Refund(660000, 10, 10000);
  final got = '${[r.after(0), r.after(30), r.after(60), r.zeroDay]}';
  if (got != '[594000, 294000, 0, 60]') throw StateError('환불 계산이 틀렸다: $got');
  // ignore: avoid_print
  print('환불 계산 맞음 $got');
}
