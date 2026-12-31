import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_web_plugins/url_strategy.dart';
import 'package:proviso/backs.dart';

/// 브라우저의 방문 기록 흉내.
class Place implements PlatformLocation {
  List<Object?> entries = [null];
  int at = 0;
  late EventListener heard;

  @override
  Object? get state => entries[at];
  @override
  void addPopStateListener(EventListener fn) => heard = fn;
  @override
  void pushState(Object? state, String title, String url) => entries = [...entries.take(++at), state];
  @override
  void go(int count) {
    at += count;
    heard(Object());
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  testWidgets('연 화면마다 한 칸씩 쌓여서 뒤로를 연달아 눌러도 한 화면씩 닫힌다', (t) async {
    final place = Place(), backs = Backs(place)..start();
    await t.pumpWidget(WidgetsApp(color: const Color(0xFFFFFFFF), navigatorObservers: [backs],
      pageRouteBuilder: <T>(s, b) => PageRouteBuilder<T>(settings: s, pageBuilder: (c, _, _) => b(c)), home: const Text('홈')));
    final nav = backs.navigator!;
    Route<void> page(String name, {bool stay = false}) => PageRouteBuilder(pageBuilder: (_, _, _) => PopScope(canPop: !stay, child: Text(name)));

    nav.push(page('약관'));
    await t.pumpAndSettle();
    nav.push(page('코치'));
    await t.pumpAndSettle();
    expect((place.at, place.entries.length), (2, 3));

    place.go(-1);
    await t.pumpAndSettle();
    expect((find.text('약관').evaluate().length, place.at), (1, 1));
    place.go(-1);
    await t.pumpAndSettle();
    expect((find.text('홈').evaluate().length, place.at), (1, 0));

    nav.push(page('약관')); // 앱 안의 뒤로 단추로 닫아도 기록이 따라 줄어든다
    await t.pumpAndSettle();
    nav.pop();
    await t.pumpAndSettle();
    expect(place.at, 0);

    nav.push(page('올리기')); // 가운데 화면을 갈아 끼우면 칸 수는 그대로
    await t.pumpAndSettle();
    nav.pushAndRemoveUntil(page('결과'), (r) => r.isFirst);
    await t.pumpAndSettle();
    expect((find.text('결과').evaluate().length, place.at), (1, 1));

    nav.push(page('읽는 중', stay: true)); // 닫지 못하게 한 화면은 칸을 도로 쌓는다
    await t.pumpAndSettle();
    place.go(-1);
    await t.pumpAndSettle();
    expect((find.text('읽는 중').evaluate().length, place.at), (1, 2));
  });
}
