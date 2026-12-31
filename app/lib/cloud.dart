// 공개한 앱의 계정과 기록. Firebase 인증과 Firestore를 REST로 직접 부른다. 남의 기록은 firestore.rules가 막는다.
// 주소와 응답 모양은 kkeutgap/app.py의 계정 주소와 같아 session.dart는 어느 쪽인지 모른다.
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import 'api.dart';
import 'calc.dart';

class Cloud implements Account {
  Cloud([http.Client? client]) : _client = client ?? http.Client();

  static const _key = String.fromEnvironment('FIREBASE_KEY'), _project = String.fromEnvironment('FIREBASE_PROJECT');
  static const ready = _key != '' && _project != '';
  static const _maxRecords = 200, _maxBody = 256 * 1024; // _maxBody는 firestore.rules와 같다
  static const _root = 'projects/$_project/databases/(default)/documents';

  final http.Client _client;

  /// Firebase의 새로 고침 표. 이 기기에만 두고 파이썬 서버에는 보내지 않는다.
  @override
  String? token;
  @override
  VoidCallback? onExpired;

  String? _pass, _passOf; // 한 시간짜리 표와, 그것을 만든 token
  DateTime _until = DateTime(0);
  int _kept = 0; // 마지막으로 본 기록 수

  @override
  Future<dynamic> get(String path) async => switch (path) {
    'me' => {'email': _claims(await _ticket())['email']},
    'records' => await _records(),
    _ => throw ArgumentError(path),
  };

  @override
  Future<dynamic> post(String path, Json body) async {
    switch (path) {
      case 'signup' || 'login':
        return _keep(await _auth(path == 'signup' ? 'signUp' : 'signInWithPassword', _who(body['email'], body['password'])));
      case 'logout':
        _pass = null;
      case 'password':
        final pass = await _again(body['password']);
        return _keep(await _auth('update', {'idToken': pass, 'password': body['new'], 'returnSecureToken': true}));
      case 'delete-account':
        final pass = await _again(body['password']);
        await _erase([for (final r in await _records()) r['id'] as int]); // 기록을 먼저 지워야 주인 없는 기록이 남지 않는다
        await _auth('delete', {'idToken': pass});
        _pass = null;
      case 'records':
        return {'id': await _save(body)};
      case 'records/delete':
        await _erase([body['id'] as int]);
      default:
        throw ArgumentError(path);
    }
    return const <String, dynamic>{};
  }

  // 로그인

  Json _who(Object? email, Object? password) => {'email': email, 'password': password, 'returnSecureToken': true};

  Future<Json> _auth(String what, Json body) => _send('POST', Uri.https('identitytoolkit.googleapis.com', '/v1/accounts:$what', {'key': _key}), body: body);

  Json _keep(Json got) {
    _pass = got['idToken'] as String;
    _passOf = got['refreshToken'] as String;
    _until = DateTime.now().add(Duration(seconds: int.parse('${got['expiresIn']}') - 60));
    return {'token': _passOf};
  }

  /// 지금 비밀번호가 맞는지 다시 묻는다. 비밀번호를 바꾸거나 계정을 지우기 전에 쓴다.
  Future<String> _again(Object? password) async =>
      (await _auth('signInWithPassword', _who(_claims(await _ticket())['email'], password)))['idToken'] as String;

  Future<String> _ticket() async {
    if (_pass != null && _passOf == token && DateTime.now().isBefore(_until)) return _pass!;
    final from = token;
    final got = await _send('POST', Uri.https('securetoken.googleapis.com', '/v1/token', {'key': _key}), body: {'grant_type': 'refresh_token', 'refresh_token': from});
    _keep({'idToken': got['id_token'], 'refreshToken': from, 'expiresIn': got['expires_in']});
    return got['id_token'] as String;
  }

  Json _claims(String pass) => jsonDecode(utf8.decode(base64Url.decode(base64Url.normalize(pass.split('.')[1])))) as Json;

  // 기록

  Future<(String, String)> _place() async {
    final pass = await _ticket();
    return (pass, '$_root/users/${_claims(pass)['user_id']}/records');
  }

  Uri _store(String path, [Map<String, String>? query]) => Uri.https('firestore.googleapis.com', '/v1/$path', query);

  Future<List<Json>> _records() async {
    final (pass, place) = await _place();
    final out = <Json>[];
    String? next;
    do {
      final got = await _send('GET', _store(place, {'pageSize': '100', 'pageToken': ?next}), pass: pass);
      for (final d in (got['documents'] as List? ?? const []).cast<Json>()) {
        final f = d['fields'] as Json;
        out.add({
          'id': int.parse((d['name'] as String).split('/').last),
          'kind': (f['kind'] as Json)['stringValue'],
          'title': (f['title'] as Json)['stringValue'],
          'body': jsonDecode((f['body'] as Json)['stringValue'] as String),
          'saved': (f['saved'] as Json)['doubleValue'],
        });
      }
      next = got['nextPageToken'] as String?;
    } while (next != null);
    out.sort((a, b) => (b['saved'] as num).compareTo(a['saved'] as num));
    _kept = out.length;
    return out;
  }

  Future<int> _save(Json record) async {
    final old = record['id'] as int?, now = DateTime.now().millisecondsSinceEpoch, text = jsonEncode(record['body']);
    if (old == null && _kept >= _maxRecords) throw Problem('RECORDS_FULL', '기록은 $_maxRecords개까지 남길 수 있습니다. 안 쓰는 기록을 지워 주세요.');
    if (text.length > _maxBody) throw Problem('BAD_REQUEST', '내용이 너무 길어 기록에 남기지 못했습니다.');
    final (pass, place) = await _place();
    await _send('PATCH', _store('$place/${old ?? now}', {'currentDocument.exists': '${old != null}'}), pass: pass, body: {'fields': {
      'kind': {'stringValue': record['kind']},
      'title': {'stringValue': record['title']},
      'body': {'stringValue': text},
      'saved': {'doubleValue': now / 1000},
    }});
    return old ?? now;
  }

  /// 한 번에 모두 지운다. 중간에 끊겨 일부만 남는 일이 없다.
  Future<void> _erase(List<int> ids) async {
    if (ids.isEmpty) return;
    final (pass, place) = await _place();
    await _send('POST', _store('$_root:commit'), pass: pass, body: {'writes': [for (final id in ids) {'delete': '$place/$id'}]});
  }

  // 보내기

  static const _codes = {
    'EMAIL_EXISTS': 'EMAIL_TAKEN', 'INVALID_EMAIL': 'EMAIL_BAD',
    'INVALID_LOGIN_CREDENTIALS': 'LOGIN_WRONG', 'EMAIL_NOT_FOUND': 'LOGIN_WRONG', 'INVALID_PASSWORD': 'LOGIN_WRONG', 'USER_DISABLED': 'LOGIN_WRONG',
    'TOO_MANY_ATTEMPTS_TRY_LATER': 'LOGIN_LOCKED',
    'TOKEN_EXPIRED': 'LOGIN_REQUIRED', 'INVALID_REFRESH_TOKEN': 'LOGIN_REQUIRED', 'INVALID_ID_TOKEN': 'LOGIN_REQUIRED', 'USER_NOT_FOUND': 'LOGIN_REQUIRED',
    'UNAUTHENTICATED': 'LOGIN_REQUIRED', 'NOT_FOUND': 'RECORD_GONE', 'RESOURCE_EXHAUSTED': 'FULL',
  };
  static const _texts = { // kkeutgap/app.py의 ERRORS와 같은 글. 잠긴 시간은 Firebase가 정해 적지 않는다
    'EMAIL_TAKEN': '이미 가입한 이메일입니다. 로그인해 주세요.',
    'EMAIL_BAD': '이메일 주소를 다시 확인해 주세요.',
    'LOGIN_WRONG': '이메일이나 비밀번호가 맞지 않습니다.',
    'LOGIN_LOCKED': '여러 번 틀려 잠시 막았습니다. 나중에 다시 시도해 주세요.',
    'LOGIN_REQUIRED': '로그인이 풀렸습니다. 다시 로그인해 주세요.',
    'RECORD_GONE': '지워진 기록입니다.',
    'FULL': '오늘 저장할 수 있는 양을 다 썼습니다. 내일 다시 시도해 주세요.',
  };

  Future<Json> _send(String method, Uri url, {String? pass, Json? body}) async {
    final request = http.Request(method, url);
    if (pass != null) request.headers['authorization'] = 'Bearer $pass';
    if (body != null) {
      request.headers['content-type'] = 'application/json';
      request.body = jsonEncode(body);
    }
    final http.Response answer;
    try {
      answer = await http.Response.fromStream(await _client.send(request));
    } on http.ClientException {
      throw Problem('OFFLINE', '서버에 연결하지 못했어요. 인터넷 연결을 확인하고 다시 해 주세요.');
    }
    Json got;
    try {
      got = jsonDecode(utf8.decode(answer.bodyBytes)) as Json;
    } catch (_) {
      got = const {};
    }
    if (answer.statusCode < 300) return got;
    final error = got['error'] as Json? ?? const {}; // 인증은 message에 "코드 : 설명", Firestore는 status에 코드를 적는다
    final code = _codes['${error['message']}'.split(' ').first] ?? _codes[error['status']] ?? 'SERVER';
    if (code == 'LOGIN_REQUIRED') onExpired?.call();
    throw Problem(code, _texts[code] ?? '서버에 문제가 생겼어요. 잠시 뒤 다시 해 주세요.');
  }
}
