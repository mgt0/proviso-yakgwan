import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:proviso/api.dart';
import 'package:proviso/cloud.dart';

String pass(String uid) => 'x.${base64Url.encode(utf8.encode(jsonEncode({'user_id': uid, 'email': 'a@example.com'}))).replaceAll('=', '')}.x';

/// Firebase 흉내. 기록은 [rows]에 둔다.
class Fake {
  final rows = <String, Map<String, dynamic>>{};
  final asked = <String>[];
  String? fail; // 다음 인증 요청이 돌려줄 오류

  http.Response _ok(Object body) => http.Response(jsonEncode(body), 200, headers: {'content-type': 'application/json; charset=utf-8'});
  http.Response _no(int status, Map<String, dynamic> error) => http.Response(jsonEncode({'error': error}), status);

  Future<http.Response> call(http.Request r) async {
    asked.add('${r.method} ${r.url.path.split('/').last}');
    if (r.url.host != 'firestore.googleapis.com' && fail != null) return _no(400, {'message': fail});
    if (r.url.host == 'securetoken.googleapis.com') return _ok({'id_token': pass('u1'), 'refresh_token': 'r', 'expires_in': '3600'});
    if (r.url.host == 'identitytoolkit.googleapis.com') return _ok({'idToken': pass('u1'), 'refreshToken': 'r', 'expiresIn': '3600'});
    expect(r.headers['authorization'], 'Bearer ${pass('u1')}');
    if (r.url.path.endsWith(':commit')) {
      for (final w in (jsonDecode(r.body) as Map)['writes'] as List) {
        rows.remove(((w as Map)['delete'] as String).split('/').last);
      }
      return _ok({});
    }
    expect(r.url.path, contains('/users/u1/records'));
    if (r.method == 'GET') { // 두 쪽으로 나눠 준다
      final all = rows.entries.toList(), from = int.parse(r.url.queryParameters['pageToken'] ?? '0');
      return _ok({
        'documents': [for (final e in all.skip(from).take(100)) {'name': 'a/b/${e.key}', 'fields': e.value}],
        if (from + 100 < all.length) 'nextPageToken': '${from + 100}',
      });
    }
    final id = r.url.pathSegments.last;
    if (r.url.queryParameters['currentDocument.exists'] != '${rows.containsKey(id)}') return _no(404, {'status': 'NOT_FOUND'});
    rows[id] = ((jsonDecode(r.body) as Map)['fields'] as Map).cast();
    return _ok({});
  }
}

Matcher problem(String code) => throwsA(isA<Problem>().having((p) => p.code, 'code', code));

void main() {
  late Fake fake;
  late Cloud cloud;
  setUp(() {
    fake = Fake();
    cloud = Cloud(MockClient(fake.call))..token = 'r';
  });
  Map<String, dynamic> record([int? id]) => {'id': ?id, 'kind': 'terms', 'title': '약관', 'body': {'가': 1}};

  test('저장한 기록이 그대로 돌아오고 고치고 지울 수 있다', () async {
    final id = (await cloud.post('records', record()))['id'] as int;
    expect(((await cloud.get('records')) as List).single, containsPair('body', {'가': 1}));
    expect((await cloud.post('records', {...record(id), 'title': '새 이름'}))['id'], id);
    expect((((await cloud.get('records')) as List).single as Map)['title'], '새 이름');
    await cloud.post('records/delete', {'id': id});
    expect(await cloud.get('records'), isEmpty);
    await expectLater(cloud.post('records', record(id)), problem('RECORD_GONE'));
    expect(fake.asked.where((a) => a == 'POST token'), hasLength(1)); // 표는 한 번만 받는다
  });

  test('200개를 다 세고 그다음은 막는다', () async {
    for (var i = 0; i < 200; i++) {
      fake.rows['$i'] = {'kind': {'stringValue': 'terms'}, 'title': {'stringValue': 't'}, 'body': {'stringValue': '{}'}, 'saved': {'doubleValue': i}};
    }
    expect((((await cloud.get('records')) as List).first as Map)['id'], 199);
    await expectLater(cloud.post('records', record()), problem('RECORDS_FULL'));
  });

  test('계정을 지우면 기록을 먼저 지운다', () async {
    await cloud.post('records', record());
    await cloud.post('delete-account', {'password': '12345678'});
    expect(fake.rows, isEmpty);
    expect(fake.asked.last, 'POST accounts:delete');
  });

  test('Firebase 오류를 앱의 오류로 바꾸고, 표가 끊기면 로그인을 푼다', () async {
    var out = 0;
    cloud.onExpired = () => out++;
    fake.fail = 'INVALID_LOGIN_CREDENTIALS';
    await expectLater(cloud.post('login', {'email': 'a@example.com', 'password': 'x'}), problem('LOGIN_WRONG'));
    fake.fail = 'TOO_MANY_ATTEMPTS_TRY_LATER : later';
    await expectLater(cloud.post('login', {'email': 'a@example.com', 'password': 'x'}), problem('LOGIN_LOCKED'));
    expect(out, 0);
    fake.fail = 'TOKEN_EXPIRED';
    await expectLater(cloud.get('records'), problem('LOGIN_REQUIRED'));
    expect(out, 1);
  });
}
