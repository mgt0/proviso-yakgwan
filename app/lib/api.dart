// 서버와 주고받는 곳. 주소와 오류 형식은 kkeutgap/app.py가 정한다.
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import 'calc.dart';

const _given = String.fromEnvironment('API');
String get _base => _given.isNotEmpty ? _given : kIsWeb ? Uri.base.origin : 'http://localhost:8000';

/// 화면에 그대로 보여 줄 수 있는 오류.
class Problem implements Exception {
  Problem(this.code, this.message);
  final String code, message;

  @override
  String toString() => message;
}

/// 계정과 기록을 맡는 곳. 내 컴퓨터에서는 파이썬 서버(Api), 공개한 앱에서는 Firebase(Cloud)다.
abstract interface class Account {
  String? token;
  VoidCallback? onExpired; // 로그인이 끊겼을 때
  Future<dynamic> get(String path);
  Future<dynamic> post(String path, Json body);
}

class Api implements Account {
  static const far = _given != ''; // 서버가 다른 곳에 있어 깨우는 데 시간이 걸릴 수 있다

  @override
  String? token;
  @override
  VoidCallback? onExpired;
  final _client = http.Client();

  Map<String, String> get _head => {'authorization': ?(token == null ? null : 'Bearer $token')};

  @override
  Future<dynamic> get(String path) => _json(http.Request('GET', _uri(path)));

  @override
  Future<dynamic> post(String path, Json body, {Future<void>? stop}) => _json(_post(path, body, stop));

  Future<Uint8List> bytes(String path, Json body) => _send(_post(path, body, null));

  /// 파일 하나를 올린다.
  Future<dynamic> upload(String path, String name, Uint8List file, {Map<String, String> fields = const {}, Future<void>? stop}) {
    final request = http.AbortableMultipartRequest('POST', _uri(path), abortTrigger: stop)
      ..fields.addAll(fields)
      ..files.add(http.MultipartFile.fromBytes('file', file, filename: name));
    return _json(request);
  }

  /// 사진 여러 장을 PDF 하나로 묶어 받는다.
  Future<Uint8List> join(List<(String, Uint8List)> files) => _send(http.MultipartRequest('POST', _uri('join'))
    ..files.addAll([for (final (name, file) in files) http.MultipartFile.fromBytes('file', file, filename: name)]));

  Uri _uri(String path) => Uri.parse('$_base/api/$path');

  http.BaseRequest _post(String path, Json body, Future<void>? stop) => http.AbortableRequest('POST', _uri(path), abortTrigger: stop)
    ..headers['content-type'] = 'application/json'
    ..body = jsonEncode(body);

  Future<dynamic> _json(http.BaseRequest request) async => jsonDecode(utf8.decode(await _send(request)));

  Future<Uint8List> _send(http.BaseRequest request) async {
    request.headers.addAll(_head);
    final http.Response answer;
    try {
      answer = await http.Response.fromStream(await _client.send(request));
    } on http.RequestAbortedException {
      throw Problem('STOPPED', '그만뒀어요.');
    } on http.ClientException {
      throw Problem('OFFLINE', '서버에 연결하지 못했어요. 인터넷 연결을 확인하고 다시 해 주세요.');
    }
    if (answer.statusCode < 300) return answer.bodyBytes;
    Problem problem;
    try {
      final error = (jsonDecode(utf8.decode(answer.bodyBytes)) as Json)['error'] as Json;
      problem = Problem(error['code'] as String, error['message'] as String);
    } catch (_) {
      problem = Problem('SERVER', '서버에 문제가 생겼어요. 잠시 뒤 다시 해 주세요.');
    }
    if (problem.code == 'LOGIN_REQUIRED') onExpired?.call();
    throw problem;
  }
}
