// 색, 글자, 움직임의 기준 [D-20261231-16].
import 'package:material_ui/material_ui.dart';

class Tone {
  const Tone({required this.page, required this.soft, required this.raised, required this.ink, required this.onInk,
    required this.dim, required this.line, required this.accent, required this.warn, required this.warnSoft,
    required this.marker, required this.ok, required this.bad});

  final Color page, soft, raised, ink, onInk, dim, line, accent, warn, warnSoft, marker, ok, bad;

  static const light = Tone(
    page: Color(0xFFFFFFFF), soft: Color(0xFFF5F5F5), raised: Color(0xFFFFFFFF), ink: Color(0xFF303841),
    onInk: Color(0xFFFFFFFF), dim: Color(0xFF5D6670), line: Color(0xFFE6E8EA), accent: Color(0xFFFF5722),
    warn: Color(0xFFB83A0F), warnSoft: Color(0xFFFFF0EB), marker: Color(0xFFFFD2C4), ok: Color(0xFF2A6E72), bad: Color(0xFFD22030));
  static const dark = Tone(
    page: Color(0xFF1B2025), soft: Color(0xFF272E35), raised: Color(0xFF3A434C), ink: Color(0xFFF5F5F5),
    onInk: Color(0xFF1B2025), dim: Color(0xFFAEB6BE), line: Color(0xFF3A434C), accent: Color(0xFFFF8A65),
    warn: Color(0xFFFF9E80), warnSoft: Color(0xFF3B2A25), marker: Color(0xFF6B3626), ok: Color(0xFF7CC5C9), bad: Color(0xFFFF8A8F));

  static Tone of(BuildContext c) => Theme.of(c).brightness == Brightness.dark ? dark : light;
}

const curve = Cubic(0.2, 0.8, 0.2, 1);

/// 기기에서 움직임을 끄면 0으로 만든다.
Duration ms(BuildContext c, int n) => Duration(milliseconds: MediaQuery.disableAnimationsOf(c) ? 0 : n);

ThemeData themeOf(Brightness b) {
  final t = b == Brightness.dark ? Tone.dark : Tone.light;
  TextStyle s(double size, FontWeight w, double height, [Color? c]) =>
      TextStyle(fontFamily: 'Pretendard', fontSize: size, fontWeight: w, height: height, color: c ?? t.ink, letterSpacing: size * -.02);
  final line = OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none);
  return ThemeData(
    brightness: b, fontFamily: 'Pretendard', scaffoldBackgroundColor: t.page,
    colorScheme: ColorScheme.fromSeed(seedColor: t.ink, brightness: b, primary: t.ink, onPrimary: t.onInk, surface: t.page, onSurface: t.ink, error: t.bad),
    splashFactory: NoSplash.splashFactory, highlightColor: Colors.transparent,
    textTheme: TextTheme(
      displaySmall: s(38, FontWeight.w700, 1.2), headlineSmall: s(26, FontWeight.w700, 1.35), titleLarge: s(20, FontWeight.w700, 1.4),
      titleMedium: s(17, FontWeight.w600, 1.45), titleSmall: s(15, FontWeight.w600, 1.4), bodyLarge: s(16, FontWeight.w400, 1.6),
      bodyMedium: s(15, FontWeight.w400, 1.55), bodySmall: s(14, FontWeight.w400, 1.5, t.dim), labelLarge: s(17, FontWeight.w600, 1.2)),
    sliderTheme: const SliderThemeData(padding: EdgeInsets.symmetric(vertical: 14)),
    textSelectionTheme: TextSelectionThemeData(cursorColor: t.accent, selectionColor: t.marker, selectionHandleColor: t.accent),
    inputDecorationTheme: InputDecorationTheme(filled: true, fillColor: t.soft, border: line, enabledBorder: line,
      focusedBorder: line.copyWith(borderSide: BorderSide(color: t.ink, width: 1.5)),
      errorBorder: line.copyWith(borderSide: BorderSide(color: t.bad, width: 1.5)),
      focusedErrorBorder: line.copyWith(borderSide: BorderSide(color: t.bad, width: 1.5)),
      hintStyle: s(16, FontWeight.w400, 1.4, t.dim), errorStyle: s(14, FontWeight.w400, 1.4, t.bad), errorMaxLines: 3,
      contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 17)),
    pageTransitionsTheme: PageTransitionsTheme(builders: {for (final p in TargetPlatform.values) p: const Push()}),
  );
}

/// 앞으로 갈 때 새 화면은 오른쪽에서 들어오고, 있던 화면은 조금 밀리며 옅어진다.
class Push extends PageTransitionsBuilder {
  const Push();

  @override
  Widget buildTransitions<T>(PageRoute<T> route, BuildContext context, Animation<double> animation, Animation<double> secondaryAnimation, Widget child) {
    if (MediaQuery.disableAnimationsOf(context)) return child;
    final enter = CurvedAnimation(parent: animation, curve: curve, reverseCurve: curve.flipped);
    final leave = CurvedAnimation(parent: secondaryAnimation, curve: curve, reverseCurve: curve.flipped);
    return SlideTransition(
      position: Tween(begin: Offset.zero, end: const Offset(-.24, 0)).animate(leave),
      child: FadeTransition(
        opacity: Tween(begin: 1.0, end: .5).animate(leave),
        child: SlideTransition(position: Tween(begin: const Offset(1, 0), end: Offset.zero).animate(enter), child: child)),
    );
  }
}
