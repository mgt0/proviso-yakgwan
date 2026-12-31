// 시작, 로그인, 회원가입.
import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../session.dart';
import '../ui.dart';
import 'settings.dart';

class Start extends StatelessWidget {
  const Start({super.key, required this.skip});
  final VoidCallback skip;

  @override
  Widget build(BuildContext context) {
    final s = Theme.of(context).textTheme;
    return Scaffold(body: SafeArea(child: Padding(padding: const EdgeInsets.fromLTRB(20, 20, 20, 16), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Expanded(child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Rise(0, child: Transform.translate(offset: const Offset(-13.75, 0), child: const Mark(size: 88))), const Gap(16),
        Rise(1, child: Text('Proviso', style: s.displaySmall!.copyWith(fontSize: 48, fontWeight: FontWeight.w600, letterSpacing: -1.7))), const Gap(12),
        Rise(2, child: Text('사인하기 전에\n끝까지 읽어 드려요', style: s.titleLarge!.copyWith(fontWeight: FontWeight.w600)))])),
      Rise(3, child: Main('로그인', () => go(context, const Enter()))), const Gap(10),
      Rise(4, child: Soft('회원가입', () => go(context, const Enter(fresh: true)))), const Gap(6),
      Rise(5, child: Center(child: Plain('로그인 없이 써 보기', skip)))]))));
  }
}

/// 로그인과 회원가입. fresh면 회원가입이다.
class Enter extends StatefulWidget {
  const Enter({super.key, this.fresh = false});
  final bool fresh;

  @override
  State<Enter> createState() => _EnterState();
}

class _EnterState extends State<Enter> with Busy {
  final mail = TextEditingController(), password = TextEditingController();
  String? mailError, passwordError;
  bool agreed = false, shown = false;
  int wrong = 0;

  @override
  void dispose() {
    mail.dispose();
    password.dispose();
    super.dispose();
  }

  void _send() {
    setState(() {
      mailError = mail.text.contains('@') ? null : '이메일 주소를 적어 주세요';
      passwordError = password.text.isEmpty ? '비밀번호를 적어 주세요' : widget.fresh && password.text.length < 8 ? '8자 이상으로 적어 주세요' : null;
      if (mailError != null || passwordError != null) wrong++;
    });
    if (mailError != null || passwordError != null) return;
    run(() async {
      final left = await session.enter(widget.fresh ? 'signup' : 'login', mail.text.trim(), password.text);
      if (!mounted) return;
      if (left > 0) toast(context, '기록 $left개를 계정에 옮기지 못했어요. 앱을 끄면 사라져요');
      Navigator.popUntil(context, (r) => r.isFirst);
    }, failed: (Problem e) => setState(() {
      wrong++;
      final aboutMail = {'EMAIL_TAKEN', 'EMAIL_BAD'}.contains(e.code);
      mailError = aboutMail ? e.message : null;
      passwordError = aboutMail ? null : e.message;
    }));
  }

  @override
  Widget build(BuildContext context) => Screen(
    bottom: Main(widget.fresh ? '가입하기' : '로그인', !widget.fresh || agreed ? _send : null, busy: busy),
    children: [
      Head(widget.fresh ? '이메일로\n가입하기' : '다시 오셨네요'),
      Shake(wrong, child: AutofillGroup(child: Column(children: [
        Field('이메일', mail, error: mailError, max: 254, fill: const [AutofillHints.email]),
        Field('비밀번호', password, error: passwordError, hidden: !shown, hint: widget.fresh ? '8자 이상' : null, onDone: !widget.fresh || agreed ? _send : null,
          fill: [widget.fresh ? AutofillHints.newPassword : AutofillHints.password])]))),
      Align(alignment: Alignment.centerRight, child: Plain(shown ? '비밀번호 가리기' : '비밀번호 보기', () => setState(() => shown = !shown))),
      if (widget.fresh) Agree('개인정보 안내에 동의해요', agreed, (v) => setState(() => agreed = v), more: () => go(context, const Privacy())),
      if (!widget.fresh) ...[
        Center(child: Plain('처음이면 가입하기', () => swap(context, const Enter(fresh: true)))),
        Center(child: Plain('비밀번호를 잊었어요', () => panel<void>(context, (p) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('비밀번호를 다시 만들 수 없어요', style: Theme.of(p).textTheme.titleLarge), const Gap(8),
          Note('메일로 비밀번호를 바꾸는 기능은 아직 없어요. 다른 이메일로 새로 가입하거나, 로그인 없이 쓸 수 있어요.', big: true), const Gap(24),
          Main('확인', () => Navigator.pop(p))]))))],
    ]);
}
