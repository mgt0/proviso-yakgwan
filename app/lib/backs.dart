// 휴대폰과 브라우저의 뒤로 가기를 화면과 맞춘다.
import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_web_plugins/url_strategy.dart';

/// 화면을 하나 열 때마다 방문 기록도 한 칸 쌓는다.
///
/// Flutter 웹은 기록을 한 칸만 두고 뒤로 때마다 다시 채운다. Chrome은 누름 없이 채운 칸을 건너뛰어서
/// 뒤로를 연달아 두 번 누르면 앱이 닫힌다. 그래서 Flutter의 것을 끄고 이것을 쓴다.
class Backs extends NavigatorObserver {
  Backs([PlatformLocation? place]) : _place = place ?? BrowserPlatformLocation();

  final PlatformLocation _place;
  int _have = 0, _pages = 0, _steps = 0; // 쌓인 기록, 홈 위에 열린 화면, 한 화면 안에서 넘긴 단계
  bool _waiting = false;

  /// 앱을 켤 때 한 번. 웹이 아니면 부르지 않는다.
  void start() {
    setUrlStrategy(null);
    final left = _entry; // 새로 고침 앞에 쌓였던 칸
    _place.addPopStateListener((_) => unawaited(_moved()));
    if (left > 0) _place.go(-left);
  }

  /// 한 화면 안에서 앞으로 넘긴 단계 수.
  set steps(int n) {
    _steps = n;
    _match();
  }

  int get _entry => switch (_place.state) { final num n => n.toInt(), _ => 0 };

  Future<void> _moved() async {
    final now = _entry;
    if (now > _have) return _place.go(_have - now); // 앞으로 가기로 닫은 화면을 되살리지 않는다
    final back = _have - now;
    _have = now;
    for (var i = 0; i < back; i++) {
      await navigator?.maybePop();
    }
    if (back > 0) _match(); // 닫히지 않은 화면이 있으면 그 칸을 도로 쌓는다
  }

  void _match() {
    if (_waiting) return;
    _waiting = true;
    scheduleMicrotask(() {
      _waiting = false;
      final want = _pages + _steps, more = want - _have;
      for (var i = 1; i <= more; i++) {
        _place.pushState(_have + i, '', '');
      }
      _have = want;
      if (more < 0) _place.go(more);
    });
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (previousRoute == null) return;
    _pages++;
    _match();
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) => _closed();

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) => _closed();

  void _closed() {
    _pages--;
    _match();
  }
}

final backs = Backs();
