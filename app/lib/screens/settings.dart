// 설정, 개인정보 안내, 계정 지우기.
import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../calc.dart';
import '../cloud.dart';
import '../session.dart';
import '../ui.dart';
import 'cover.dart';
import 'start.dart';

class Settings extends StatelessWidget {
  const Settings({super.key, required this.leave});
  final VoidCallback leave;

  @override
  Widget build(BuildContext context) => ListView(padding: const EdgeInsets.fromLTRB(20, 16, 20, 24), children: [
    const Align(alignment: Alignment.centerLeft, child: Brand()), const Gap(16), const Head('설정'),
    const Label('계정'),
    _group([
      if (session.signedIn) Go('이메일', null, value: session.email ?? '확인하지 못했어요', inset: 20, light: true)
      else Go('로그인', () => go(context, const Enter()), value: '기록을 계정에 남겨요', inset: 20, light: true),
      Go('내 상황', () => go(context, const Situation()), value: session.me == null ? '아직 안 골랐어요' : situationText(session.me!), inset: 20, light: true),
      if (session.signedIn) Go('비밀번호 바꾸기', () => panel<void>(context, (_) => const _Change()), inset: 20, light: true),
      if (session.signedIn) Go('로그아웃', () async {
        if (await sure(context, '로그아웃할까요?', '기록은 계정에 남아 있어요. 다시 로그인하면 볼 수 있어요.', '로그아웃')) await session.leave();
      }, inset: 20, light: true)
      else Go('처음 화면으로', leave, inset: 20, light: true),
    ]),
    const Gap(12), const Label('기록과 개인정보'),
    _group([
      MergeSemantics(child: Go('풀이 결과 저장', () => session.set(keep: !session.keep), note: '올린 파일은 저장하지 않아요', inset: 20, light: true,
        tail: Switch(value: session.keep, onChanged: (v) => session.set(keep: v), activeTrackColor: Tone.of(context).ink))),
      Go('AI로 보내는 정보', () => go(context, const Privacy()), inset: 20, light: true),
      if (session.signedIn) Go('계정과 기록 지우기', () => panel<void>(context, (_) => const _Erase()), inset: 20, light: true),
    ]),
    const Gap(12), const Label('앱'),
    _group([
      Go('화면 모드', () => panel<void>(context, (_) => const _Look()), value: _looks[session.look], inset: 20, light: true),
      Go('연결 상태', () => go(context, const Links()), value: session.ai ? 'AI 연결됨' : session.waiting ? '확인하는 중' : 'AI 연결 필요', inset: 20, light: true),
      Go('이용 안내', () => go(context, const Guide()), inset: 20, light: true),
      const Go('버전', null, value: '1.0.0', inset: 20, light: true),
      Go('오픈소스 라이선스', () => showLicensePage(context: context, applicationName: 'Proviso', applicationVersion: '1.0.0'), inset: 20, light: true)]),
  ]);

  Widget _group(List<Widget> rows) => Block(padding: const EdgeInsets.symmetric(vertical: 8), children: rows);
}

const _looks = {'system': '기기 설정대로', 'light': '밝게', 'dark': '어둡게'};

class _Look extends StatelessWidget {
  const _Look();

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
    Text('화면 모드', style: Theme.of(context).textTheme.titleLarge), const Gap(12),
    for (final e in _looks.entries) Pick(e.value, session.look == e.key, () {
      session.set(look: e.key);
      Navigator.pop(context);
    })]);
}

class _Change extends StatefulWidget {
  const _Change();

  @override
  State<_Change> createState() => _ChangeState();
}

class _ChangeState extends State<_Change> with Busy {
  final old = TextEditingController(), next = TextEditingController();
  String? oldError, nextError;

  @override
  void dispose() {
    old.dispose();
    next.dispose();
    super.dispose();
  }

  void _send() {
    setState(() {
      oldError = old.text.isEmpty ? '지금 비밀번호를 적어 주세요' : null;
      nextError = next.text.length < 8 ? '8자 이상으로 적어 주세요' : null;
    });
    if (oldError != null || nextError != null) return;
    run(() async {
      await session.changePassword(old.text, next.text);
      if (!mounted) return;
      toast(context, '비밀번호를 바꿨어요');
      Navigator.pop(context);
    }, failed: (Problem e) => setState(() => oldError = e.message));
  }

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
    Text('비밀번호 바꾸기', style: Theme.of(context).textTheme.titleLarge), const Gap(8),
    Note('바꾸면 다른 기기에서는 모두 로그아웃돼요.', big: true), const Gap(20),
    Field('지금 비밀번호', old, hidden: true, error: oldError), Field('새 비밀번호', next, hidden: true, hint: '8자 이상', error: nextError, onDone: _send), const Gap(6),
    Pair(Soft('취소', () => Navigator.pop(context)), Main('바꾸기', _send, busy: busy))]);
}

class _Erase extends StatefulWidget {
  const _Erase();

  @override
  State<_Erase> createState() => _EraseState();
}

class _EraseState extends State<_Erase> with Busy {
  final password = TextEditingController();
  String? error;

  @override
  void dispose() {
    password.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
    Text('모두 지울까요?', style: Theme.of(context).textTheme.titleLarge), const Gap(8),
    Note('계정, 풀이 결과, 견적서를 모두 지워요. 되돌릴 수 없어요.', big: true), const Gap(20),
    Field('비밀번호', password, hidden: true, error: error), const Gap(6),
    Pair(Soft('취소', () => Navigator.pop(context)), Main('지우기', () => run(() async {
      await session.deleteAccount(password.text);
      if (context.mounted) Navigator.popUntil(context, (r) => r.isFirst);
    }, failed: (e) => setState(() => error = e.message)), busy: busy))]);
}

/// 동의 문구의 내용은 kkeutgap/pipeline/extract.py의 보내는 곳과 함께 바뀐다(links.json).
class Privacy extends StatelessWidget {
  const Privacy({super.key});

  @override
  Widget build(BuildContext context) => Screen(title: '개인정보 안내', children: [
    const Head('AI에는\n가린 문서만 보내요'),
    for (final (name, text) in [
      ('보내는 것', '이름·연락처·주소를 가린 문서와 코치에게 적은 질문이에요. 자동으로 가리지 못한 곳은 보내기 전에 직접 칠할 수 있어요.'),
      ('받는 곳', 'Google의 Gemini예요. 무료로 쓰는 동안에는 Google이 보낸 내용과 답을 제품을 개선하는 데 쓰고 담당자가 읽을 수 있어요. 처리하는 나라는 정해져 있지 않아요.'),
      ('프로비소에 남는 것', '이메일, 풀이 결과, 내가 쓴 견적서와 고른 상황이에요. 올린 파일은 읽은 뒤 바로 버려요.${Cloud.ready ? ' 로그인 정보는 Google Firebase의 미국 서버에, 기록은 서울 서버에 저장해요.' : ''}'),
      ('지우는 방법', '기록은 하나씩 지울 수 있고, 설정에서 계정과 기록을 한꺼번에 지울 수 있어요.'),
    ]) Block(children: [Label(name), Text(text, style: Theme.of(context).textTheme.bodyLarge)]),
  ]);
}

/// 바깥 서비스가 지금 답하는지 서버가 한 번씩 불러 본 결과.
class Links extends StatefulWidget {
  const Links({super.key});

  @override
  State<Links> createState() => _LinksState();
}

class _LinksState extends State<Links> {
  static const _keys = {'Gemini': 'https://aistudio.google.com/apikey', 'Mouser': 'https://www.mouser.com/api-hub/', '11번가': 'https://openapi.11st.co.kr/'};
  static const _states = {'on': '연결됨', 'off': '키 필요', 'bad': '답 없음'};
  List<Json>? got;
  String? failed;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => got = failed = null);
    try {
      final list = (await session.api.post('links', {}) as List).cast<Json>();
      if (mounted) setState(() => got = list);
      session.check();
    } on Problem catch (e) {
      if (mounted) setState(() => failed = e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final list = got ?? const <Json>[], lost = [for (final l in list) if (l['state'] != 'on' && _keys[l['name']] != null) l], s = Theme.of(context).textTheme;
    return Screen(title: '연결 상태', bottom: Soft('다시 확인하기', got == null && failed == null ? null : _load), children: [
      Head(failed != null ? '확인하지 못했어요' : got == null ? '하나씩 불러 보고\n있어요' : lost.isEmpty ? '모두 연결됐어요' : '${lost.map((l) => l['name']).join(', ')}\n키를 확인해 주세요', note: failed),
      for (final l in list) Go('${l['name']}', null, note: '${l['use']}', value: _states[l['state']]),
      if (lost.isNotEmpty) ...[const Gap(20), Block(children: [
        const Label('서버에 키 넣기'),
        Text('1. 서버 컴퓨터에서 .\\start.cmd keys를 실행해요.\n2. 묻는 키를 붙여 넣어요. 없는 키는 그냥 넘겨요.\n3. 서버가 다시 켜지면 여기서 확인해요.', style: s.bodyLarge), const Gap(8),
        Note('키는 서버에만 있고 앱에는 오지 않아요.'),
        for (final l in lost) Go('${l['name']} 키 받기', () => openLink(context, _keys[l['name']]!))])]]);
  }
}

class Guide extends StatelessWidget {
  const Guide({super.key});

  @override
  Widget build(BuildContext context) => Screen(title: '이용 안내', children: [
    const Head('이렇게 써요'),
    for (final (name, text) in const [
      ('약관 풀이', '사진, PDF, 엑셀이나 붙여 넣은 글을 읽어 돈과 기한이 걸린 조항부터 보여 드려요. 풀이마다 원문 문장이 붙어 있어요.'),
      ('필요한 보장', '사는 곳과 하는 일로 먼저 볼 보장 종류를 추리고, 보험 증권에 이미 있는지 맞춰 봐요. 보험 상품은 추천하지 않아요.'),
      ('AI 코치', '올린 약관 안에서만 답해요. 약관에 없으면 모른다고 하고, 법에 어긋나는지는 판단하지 않아요.'),
      ('견적서', 'LCSC와 Mouser의 전자 부품, 11번가의 물품을 찾아 담고 PDF와 엑셀로 내보내요. 가격은 찾은 때의 값이라 주문 전에 다시 확인하세요.'),
      ('비용 비교', '업체 견적, 가전 구독, 스드메, 장기렌트를 끝까지 내는 돈으로 비교해요. 문서에 없는 금액은 0원으로 치지 않아요.'),
    ]) Block(children: [Label(name), Text(text, style: Theme.of(context).textTheme.bodyLarge)]),
  ]);
}
