import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:proviso/api.dart';
import 'package:proviso/calc.dart';
import 'package:proviso/session.dart';

class Fake implements Account {
  final rows = <Json>[];
  String? refuse; // 이 제목의 기록은 받지 않는다

  @override
  String? token;
  @override
  VoidCallback? onExpired;
  @override
  Future<dynamic> get(String path) async => path == 'me' ? {'email': 'a@example.com'} : [...rows.reversed];
  @override
  Future<dynamic> post(String path, Json body) async {
    if (path != 'records') return {'token': 't'};
    if (body['title'] == refuse) throw Problem('RECORDS_FULL', '가득 찼어요');
    rows.add({...body, 'id': rows.length + 1});
    return {'id': rows.length};
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Fake fake;
  late Session session;
  setUp(() {
    fake = Fake()..rows.add({'id': 1, 'kind': 'terms', 'title': '전에 남긴 것', 'body': <String, dynamic>{}});
    session = Session(fake)..records = [for (final (id, title) in [(-2, '둘'), (-1, '하나')]) {'id': id, 'kind': 'terms', 'title': title, 'body': <String, dynamic>{}}];
  });
  List<Object?> titles() => [for (final r in session.records) r['title']];

  test('로그인하면 그 전에 만든 기록도 계정에 남는다', () async {
    expect(await session.enter('login', 'a@example.com', '12345678'), 0);
    expect(titles(), ['둘', '하나', '전에 남긴 것']);
    expect(session.records.every((r) => (r['id'] as int) > 0), isTrue);
  });

  test('옮기지 못한 기록은 화면에 그대로 있고 몇 개인지 알린다', () async {
    fake.refuse = '하나';
    expect(await session.enter('login', 'a@example.com', '12345678'), 1);
    expect(titles(), ['하나', '둘', '전에 남긴 것']);
    await session.load();
    expect(titles(), ['하나', '둘', '전에 남긴 것']);
  });

  test('저장을 꺼 두었으면 계정으로 보내지 않는다', () async {
    session.keep = false;
    await session.enter('login', 'a@example.com', '12345678');
    expect(fake.rows, hasLength(1));
  });
}
