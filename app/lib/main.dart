import 'package:flutter/foundation.dart';
import 'package:flutter/semantics.dart';
import 'package:material_ui/material_ui.dart';

import 'backs.dart';
import 'screens/home.dart';
import 'screens/start.dart';
import 'session.dart';
import 'ui.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  if (kIsWeb) SemanticsBinding.instance.ensureSemantics(); // 웹에서도 화면 읽기 도구가 바로 읽게 한다
  if (kIsWeb) backs.start();
  runApp(const Proviso());
}

class Proviso extends StatelessWidget {
  const Proviso({super.key});

  @override
  Widget build(BuildContext context) => ListenableBuilder(listenable: session, builder: (_, _) => MaterialApp(
    title: 'Proviso', debugShowCheckedModeBanner: false, navigatorObservers: [backs],
    theme: themeOf(Brightness.light), darkTheme: themeOf(Brightness.dark), themeMode: ThemeMode.values.byName(session.look),
    builder: (c, child) => ColoredBox(color: Tone.of(c).soft, child: Center( // 넓은 화면에서도 휴대폰 배치 그대로
      child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 480), child: child))),
    home: const Gate()));
}

/// 지난번 로그인을 되살린 뒤 홈이나 시작 화면으로 보낸다.
class Gate extends StatefulWidget {
  const Gate({super.key});

  @override
  State<Gate> createState() => _GateState();
}

class _GateState extends State<Gate> {
  late final Future<void> _open = session.open();
  bool guest = false;

  @override
  Widget build(BuildContext context) => FutureBuilder(future: _open, builder: (_, done) => ListenableBuilder(
    listenable: session,
    builder: (c, _) => done.connectionState != ConnectionState.done
      ? const Scaffold(body: Center(child: Mark(size: 64)))
      : AnimatedSwitcher(duration: ms(c, 300), child: session.signedIn || guest
        ? Home(key: const ValueKey('home'), leave: () => setState(() => guest = false))
        : Start(key: const ValueKey('start'), skip: () => setState(() => guest = true)))));
}
