// 로그인과 기록. 화면이 함께 보는 상태는 이것 하나다.
import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'api.dart';
import 'calc.dart';
import 'cloud.dart';

final session = Session();

class Session extends ChangeNotifier {
  Session([this._given]);
  final Account? _given; // 테스트에서만 넣는다
  final api = Api();
  late final Account account = _given ?? (Cloud.ready ? Cloud() : api);
  final _box = const FlutterSecureStorage();

  String? email;
  List<Json> records = [];
  bool keep = true; // 풀이 결과 저장
  Json? me; // 보장 찾기에서 고른 상황 {home, work, extras}
  Json party = {}; // 견적서의 공급자. 한 번 적으면 다음 견적서에도 쓴다
  String look = 'system'; // 화면 모드. ThemeMode의 이름
  Json health = {};

  Future<void>? _checking;

  bool get signedIn => account.token != null;
  bool get waiting => _checking != null; // 서버가 답하기를 기다리는 중
  bool get ai => health['ai'] == true;
  Json get domains => health['domains'] as Json? ?? {};
  Json get _saved => {'token': account.token, 'keep': keep, 'me': me, 'party': party, 'look': look};

  /// 앱을 켤 때 지난번 로그인과 설정을 되살린다.
  Future<void> open() async {
    account.onExpired = _forget;
    try {
      final saved = jsonDecode(await _box.read(key: 'proviso') ?? '{}') as Json;
      account.token = saved['token'] as String?;
      keep = saved['keep'] as bool? ?? true;
      me = saved['me'] as Json?;
      party = saved['party'] as Json? ?? {};
      look = const {'light', 'dark'}.contains(saved['look']) ? saved['look'] as String : 'system';
    } catch (_) {
      // 저장소가 깨졌거나 막힌 기기에서는 처음 켠 것으로 본다
    }
    unawaited(check()); // 잠든 서버를 깨우는 동안 화면을 막지 않는다
    if (signedIn) await load();
  }

  /// 서버가 할 수 있는 일(AI, 부품 검색)과 비교 분야.
  Future<void> check() => _checking ??= _check().whenComplete(() {
    _checking = null;
    notifyListeners();
  });

  Future<void> _check() async {
    await null; // 화면을 그리는 도중에 불려도 되게 한 박자 뒤에 알린다
    notifyListeners();
    for (var left = Api.far ? 18 : 0; ; left--) { // 무료 서버는 깨는 데 1분쯤 걸린다
      try {
        health = await api.get('health') as Json;
        return;
      } on Problem {
        if (left == 0) return; // 화면마다 다시 부르므로 여기서는 넘어간다
      }
      await Future<void>.delayed(const Duration(seconds: 5));
    }
  }

  Future<void> load() async {
    try {
      email = (await account.get('me') as Json)['email'] as String;
      final kept = (await account.get('records') as List).cast<Json>();
      records = [..._loose, ...kept];
    } on Problem {
      // LOGIN_REQUIRED는 onExpired가 처리한다. 연결 문제면 있던 것을 그대로 둔다
    }
    notifyListeners();
  }

  /// 로그인하기 전에 만들어 아직 계정에 없는 기록. 번호가 음수다.
  List<Json> get _loose => records.where((r) => (r['id'] as int) < 0).toList();

  /// 로그인하고, 그 전에 만든 기록을 계정으로 옮긴다. 옮기지 못한 개수를 돌려준다.
  Future<int> enter(String path, String mail, String password) async {
    account.token = (await account.post(path, {'email': mail, 'password': password}) as Json)['token'] as String;
    await _store();
    var left = 0;
    for (final r in keep ? _loose.reversed : const <Json>[]) { // 오래된 것부터 하나씩. 번호가 저장한 때라 겹치면 안 된다
      try {
        await account.post('records', {'kind': r['kind'], 'title': r['title'], 'body': r['body']});
        records = records.where((x) => x['id'] != r['id']).toList();
      } on Problem {
        left++;
      }
    }
    await load();
    return left;
  }

  Future<void> leave() async {
    try {
      await account.post('logout', {});
    } on Problem {
      // 서버에 닿지 않아도 이 기기에서는 로그아웃한다
    }
    _forget();
  }

  /// 다른 기기는 모두 로그아웃되고 이 기기만 새 토큰으로 이어진다.
  Future<void> changePassword(String old, String next) async {
    account.token = (await account.post('password', {'password': old, 'new': next}) as Json)['token'] as String;
    await _store();
  }

  Future<void> deleteAccount(String password) async {
    await account.post('delete-account', {'password': password});
    me = null;
    party = {};
    _forget();
  }

  void _forget() {
    account.token = email = null;
    records = [];
    _store();
    notifyListeners();
  }

  /// 기록을 남긴다. 로그인하지 않았으면 앱을 끌 때까지만 둔다. 저장을 껐으면 남기지 않는다.
  Future<int?> record(String kind, String title, Json body, {int? id}) async {
    if (!keep) return null;
    final name = title.length > 100 ? title.substring(0, 100) : title;
    if (!signedIn) {
      final at = id ?? -DateTime.now().millisecondsSinceEpoch;
      records = [{'id': at, 'kind': kind, 'title': name, 'body': body}, ...records.where((r) => r['id'] != at)];
      notifyListeners();
      return at;
    }
    final saved = (await account.post('records', {'id': ?(id != null && id > 0 ? id : null), 'kind': kind, 'title': name, 'body': body}) as Json)['id'] as int;
    if (id != null && id < 0) records = records.where((r) => r['id'] != id).toList(); // 계정으로 옮겨 갔다
    await load();
    return saved;
  }

  /// 남긴 기록의 내용만 바꾼다. 지운 기록이면 아무 일도 하지 않는다.
  Future<void> update(int? id, Json body) async {
    final old = records.where((r) => r['id'] == id).firstOrNull;
    if (old != null) await record(old['kind'] as String, old['title'] as String, body, id: id);
  }

  Future<void> remove(int id) async {
    if (signedIn && id > 0) await account.post('records/delete', {'id': id});
    records = records.where((r) => r['id'] != id).toList();
    notifyListeners();
  }

  void set({bool? keep, Json? me, Json? party, String? look}) {
    this.keep = keep ?? this.keep;
    this.me = me ?? this.me;
    this.party = party ?? this.party;
    this.look = look ?? this.look;
    _store();
    notifyListeners();
  }

  Future<void> _store() async {
    try {
      await _box.write(key: 'proviso', value: jsonEncode(_saved));
    } catch (_) {
      // 저장이 막힌 기기에서는 켜 둔 동안만 쓴다
    }
  }
}
