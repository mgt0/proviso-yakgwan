// 파일 올리기 → 개인정보 가리기 → 읽기. 약관과 비교가 함께 쓴다.
import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../calc.dart';
import '../session.dart';
import '../ui.dart';
import 'settings.dart';

/// 올린 문서 하나. 원본 바이트는 메모리에만 있고 앱을 닫으면 사라진다.
class Doc {
  Doc(this.name, this.bytes, Json file)
    : pages = (file['pages'] as List).cast<Json>(),
      masks = [for (final p in file['pages'] as List) for (final m in p['masks'] as List)
        Cover(p['page'] as int, m['type'] as String, box: (m['box'] as List?)?.map((n) => (n as num).toDouble()).toList(), cell: m['cell'] as String?)];

  /// 파일 없이 직접 적는 업체.
  Doc.hand(this.name, this.values) : bytes = Uint8List(0), pages = [], masks = [];

  /// 미리 만들어 둔 예시.
  factory Doc.sample(Json file) => Doc(file['file_name'] as String, Uint8List(0), file)
    ..values = file['values'] as Json?
    ..warnings = ((file['warnings'] ?? const []) as List).cast<String>();

  final String name;
  final Uint8List bytes;
  final List<Json> pages;
  final List<Cover> masks;
  Json? values;
  List<String> warnings = [];
  late final Map<int, Uint8List> _images = {};

  Uint8List? image(Json page) => page['image'] == null ? null
      : _images.putIfAbsent(page['page'] as int, () => UriData.parse(page['image'] as String).contentAsBytes());

  /// 서버에 보내는 가린 자리.
  String get sent => jsonEncode([for (final m in masks) if (m.on) {'page': m.page, 'box': ?m.box, 'cell': ?m.cell}]);
}

/// 가린 자리 하나. box는 (왼쪽, 아래, 오른쪽, 위)이고 원점은 쪽의 왼쪽 아래.
class Cover {
  Cover(this.page, this.type, {this.box, this.cell, this.mine = false});
  final int page;
  final String type;
  final List<double>? box;
  final String? cell;
  final bool mine;
  bool on = true;
}

typedef Reader = Future<Widget> Function(List<Doc> docs, Future<void> stop);

/* 올리기 */

class Upload extends StatefulWidget {
  const Upload({super.key, required this.title, required this.hint, required this.reading, required this.read, this.many = false, this.sample, this.byHand});
  final String title, hint, reading;
  final Reader read;
  final bool many;
  final VoidCallback? sample, byHand;

  @override
  State<Upload> createState() => _UploadState();
}

class _UploadState extends State<Upload> with Busy {
  static const types = ['pdf', 'png', 'jpg', 'jpeg', 'xlsx'];
  final docs = <Doc>[];
  bool agreed = false;

  @override
  void initState() {
    super.initState();
    if (!session.ai) session.check(); // 서버가 늦게 켜졌을 수 있다
  }

  Future<void> _pick(FileType type) => run(() async {
    final photos = type == FileType.image;
    final files = widget.many || photos
      ? await FilePicker.pickFiles(type: type, allowedExtensions: photos ? null : types)
      : [?await FilePicker.pickFile(type: type, allowedExtensions: types)];
    final limits = session.health['limits'] as Json? ?? const {};
    final most = widget.many ? limits['files'] as int? ?? 5 : 1, mb = limits['mb'] as int? ?? 10;
    if (!widget.many && files.isNotEmpty) docs.clear();
    Future<Uint8List> open(PlatformFile f) async {
      final bytes = await f.readAsBytes();
      if (bytes.length > mb * 1024 * 1024) throw Problem('FILE_TOO_LARGE', '${f.name}: ${mb}MB보다 작은 파일을 골라 주세요.');
      return bytes;
    }
    if (!widget.many && files.length > 1) { // 여러 장으로 찍은 문서 하나
      final pages = limits['pages'] as int? ?? 10;
      if (files.length > pages) throw Problem('FILES', '사진은 $pages장까지 묶을 수 있어요.');
      await _add('사진 ${files.length}장.pdf', await session.api.join([for (final f in files) (f.name, await open(f))]));
      return;
    }
    for (final f in files) {
      if (docs.length >= most) throw Problem('FILES', '파일은 $most개까지 올릴 수 있어요.');
      await _add(f.name, await open(f));
    }
  });

  Future<void> _add(String name, Uint8List bytes) async {
    docs.add(Doc(name, bytes, await session.api.upload('prepare', name, bytes) as Json));
    if (mounted) setState(() {});
  }

  /// 앱이나 누리집에 글로만 있는 약관.
  Future<void> _paste() async {
    final text = await panel<String>(context, (_) => const _Paste());
    if (text == null || text.trim().isEmpty) return;
    await run(() async {
      final most = (session.health['limits'] as Json?)?['files'] as int? ?? 5;
      if (!widget.many) docs.clear();
      if (docs.length >= most) throw Problem('FILES', '파일은 $most개까지 올릴 수 있어요.');
      await _add('붙여 넣은 글.txt', utf8.encode(text));
    });
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(listenable: session, builder: (context, _) {
    final s = Theme.of(context).textTheme;
    if (!session.ai) {
      return Screen(bottom: widget.sample == null ? null : Main('예시로 먼저 보기', widget.sample), children: [
        if (session.waiting) const Head('서버를 깨우는\n중이에요', note: '한동안 아무도 쓰지 않으면 서버가 쉬어요. 1분쯤 걸리고, 준비되면 화면이 바뀌어요.')
        else const Head('지금은 문서를\n읽을 수 없어요', note: 'AI가 연결되어 있지 않아요. 올린 파일은 보내지 않았어요.'),
        Block(padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8), children: [
          if (!session.waiting) Go('다시 확인하기', () async {
            await session.check();
            if (context.mounted && !session.ai) toast(context, '아직 연결되지 않았어요');
          }),
          if (widget.byHand != null) Go('값을 직접 적기', widget.byHand, note: '문서를 보면서 금액만 옮겨 적어요'),
          Go('연결 상태 보기', () => go(context, const Links()), note: '무엇이 연결됐고 무엇이 빠졌는지 보여 드려요')])]);
    }
    return Screen(
      bottom: Main('개인정보 가리기', docs.isEmpty || !agreed || busy ? null : () => go(context, Hide(docs, widget.reading, widget.read))),
      children: [
        Head(widget.title, note: widget.hint),
        Pair(Soft('사진 고르기', busy ? null : () => _pick(FileType.image), icon: Icons.photo_camera_outlined),
          Soft('파일 고르기', busy ? null : () => _pick(FileType.custom), icon: Icons.upload_file_outlined)), const Gap(10),
        Soft('글 붙여 넣기', busy ? null : _paste, icon: Icons.content_paste_rounded), const Gap(10),
        Text('${widget.many ? '' : '사진은 여러 장을 한 번에 고를 수 있어요\n'}PDF, 사진, 엑셀 · ${(session.health['limits'] as Json?)?['mb'] ?? 10}MB까지', textAlign: TextAlign.center, style: s.bodySmall), const Gap(16),
        AnimatedSize(duration: ms(context, 240), curve: curve, alignment: Alignment.topCenter, child: Column(children: [
          for (final d in docs) Go(d.name, null, key: ObjectKey(d), note: '${d.pages.length}쪽',
            tail: IconButton(tooltip: '${d.name} 빼기', icon: Icon(Icons.close_rounded, size: 20, color: Tone.of(context).dim), onPressed: () => setState(() => docs.remove(d)))),
          if (busy) const Padding(padding: EdgeInsets.all(20), child: _Bar('파일을 여는 중이에요'))])),
        const Gap(8),
        Agree('만 18세 이상이고, 개인정보를 가린 문서를 Google의 Gemini에 보내 읽는 데 동의해요. Google이 제품을 개선하는 데 쓰고 담당자가 읽을 수 있어요.',
          agreed, (v) => setState(() => agreed = v), more: () => go(context, const Privacy())),
        if (widget.sample != null) Center(child: Plain('예시로 먼저 보기', widget.sample)),
        if (widget.byHand != null) Center(child: Plain('값을 직접 적기', widget.byHand))]);
  });
}

class _Paste extends StatefulWidget {
  const _Paste();

  @override
  State<_Paste> createState() => _PasteState();
}

class _PasteState extends State<_Paste> {
  final at = TextEditingController();

  @override
  void dispose() {
    at.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
    Text('글을 붙여 넣어 주세요', style: Theme.of(context).textTheme.titleLarge), const Gap(8),
    Note('넣은 뒤에도 이름과 연락처를 가릴 수 있어요.', big: true), const Gap(16),
    Field('', at, hint: '약관 내용', lines: 8, max: 60000, auto: true), const Gap(6),
    Pair(Soft('취소', () => Navigator.pop(context)), Main('넣기', () => Navigator.pop(context, at.text)))]);
}

/// 기다리는 동안 흐르는 줄.
class _Bar extends StatelessWidget {
  const _Bar(this.label);
  final String label;

  @override
  Widget build(BuildContext context) => ClipRRect(borderRadius: BorderRadius.circular(3), child: LinearProgressIndicator(
    minHeight: 6, value: MediaQuery.disableAnimationsOf(context) ? .5 : null, semanticsLabel: label, color: Tone.of(context).accent, backgroundColor: Tone.of(context).soft));
}

/* 가리기 */

class Hide extends StatefulWidget {
  const Hide(this.docs, this.reading, this.read, {super.key});
  final List<Doc> docs;
  final String reading;
  final Reader read;

  @override
  State<Hide> createState() => _HideState();
}

class _HideState extends State<Hide> {
  static const _leastHeight = .016, _leastDrag = .008; // 긴 변의 비율. 글자 윤곽이 남지 않을 만큼 / 이보다 짧게 끌면 누른 것
  final view = TransformationController();
  final seen = <(Doc, int)>{};
  int at = 0;
  bool paint = false;
  Offset? from, to;

  late final all = [for (final d in widget.docs) for (final p in d.pages) (d, p)];
  Doc get doc => all[at].$1;
  Json get page => all[at].$2;
  Size get size => Size((page['width'] as num).toDouble(), (page['height'] as num).toDouble());

  @override
  void dispose() {
    view.dispose();
    super.dispose();
  }

  void _turn(int to) => setState(() {
    at = to.clamp(0, all.length - 1);
    view.value = Matrix4.identity();
  });

  void _paint(Size area) {
    final a = from, b = to;
    setState(() => from = to = null);
    if (a == null || b == null || max((a.dx - b.dx).abs() / area.width, (a.dy - b.dy).abs() / area.height) < _leastDrag) return;
    setState(() => doc.masks.add(Cover(page['page'] as int, '직접 가림', box: _box(a, b, area), mine: true)));
  }

  List<double> _box(Offset a, Offset b, Size area) {
    final k = size.width / area.width, least = _leastHeight * size.longestSide / k;
    var r = Rect.fromPoints(a, b);
    r = Rect.fromCenter(center: r.center, width: max(r.width, least), height: max(r.height, least)).intersect(Offset.zero & area);
    return [r.left * k, size.height - r.bottom * k, r.right * k, size.height - r.top * k];
  }

  void _send() {
    final docs = widget.docs;
    go(context, Reading(widget.reading, docs, widget.read));
  }

  @override
  Widget build(BuildContext context) {
    seen.add((doc, page['page'] as int));
    final s = Theme.of(context).textTheme;
    final here = doc.masks.where((m) => m.page == page['page']).toList();
    final left = all.length - seen.length, on = widget.docs.fold(0, (n, d) => n + d.masks.where((m) => m.on).length);
    final mine = here.where((m) => m.mine).lastOrNull;
    final picture = page['image'] != null;
    return Screen(title: all.length > 1 ? '${at + 1} / ${all.length}쪽' : doc.name,
      action: Plain('가린 곳 $on', () => panel<void>(context, (_) => _Covers(widget.docs, () => setState(() {})))),
      body: Padding(padding: const EdgeInsets.symmetric(horizontal: 20), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('가릴 곳이 더 있나요?', style: s.titleLarge), const Gap(2),
        Text(picture && page['has_text'] != true ? '사진은 자동으로 찾지 못해요. 이름과 연락처를 직접 칠해 주세요.'
          : picture ? '칠하기를 켜고 가릴 곳을 손가락으로 문질러 주세요.' : page['title'] == null ? '더 가릴 글이 있으면 눌러 주세요.' : '더 가릴 칸이 있으면 표에서 눌러 주세요.', style: s.bodySmall), const Gap(12),
        Expanded(child: ClipRRect(borderRadius: BorderRadius.circular(20), child: ColoredBox(color: Tone.of(context).soft, child: picture
          ? Center(child: Padding(padding: const EdgeInsets.all(12), child: AspectRatio(aspectRatio: size.aspectRatio, child: ClipRect(child: LayoutBuilder(builder: (_, box) {
              final area = box.biggest;
              return InteractiveViewer(transformationController: view, maxScale: 4, panEnabled: !paint, scaleEnabled: !paint, child: GestureDetector(
                onPanStart: paint ? (e) => setState(() => from = to = e.localPosition) : null,
                onPanUpdate: paint ? (e) => setState(() => to = e.localPosition) : null,
                onPanEnd: paint ? (_) => _paint(area) : null,
                child: Sheet(doc, page, [...here.where((m) => m.on).map((m) => m.box!), if (from != null) _box(from!, to!, area)])));
            })))))
          : SheetTable(page, {for (final m in here) if (m.on) m.cell!}, (cell) => setState(() {
              final old = here.where((m) => m.cell == cell).firstOrNull;
              if (old == null) {
                doc.masks.add(Cover(page['page'] as int, '직접 가림', cell: cell, mine: true));
              } else if (old.mine) {
                doc.masks.remove(old);
              } else {
                old.on = !old.on;
              }
            }))))), const Gap(10),
        Row(children: [
          if (picture) ...[
            Expanded(child: Semantics(toggled: paint, child: Soft(paint ? '칠하는 중' : '칠하기', () => setState(() => paint = !paint), icon: paint ? Icons.edit_rounded : Icons.edit_outlined))), const Gap(8),
            _tool('되돌리기', Icons.undo_rounded, mine == null ? null : () => setState(() => doc.masks.remove(mine))),
            _tool(view.value.getMaxScaleOnAxis() > 1.1 ? '원래 크기' : '확대', Icons.zoom_in_rounded, () => setState(() =>
              view.value = view.value.getMaxScaleOnAxis() > 1.1 ? Matrix4.identity() : Matrix4.diagonal3Values(2, 2, 1)))]
          else const Spacer(),
          if (all.length > 1) ...[
            _tool('이전 쪽', Icons.chevron_left_rounded, at == 0 ? null : () => _turn(at - 1)),
            _tool('다음 쪽', Icons.chevron_right_rounded, at == all.length - 1 ? null : () => _turn(at + 1))]])])),
      bottom: left == 0 ? Main('이대로 보내기', _send) : Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Main('다음 쪽 보기', () => _turn(all.indexWhere((e) => !seen.contains((e.$1, e.$2['page'] as int))))),
        Center(child: Plain('안 본 $left쪽도 이대로 보내기', _send))]));
  }

  Widget _tool(String name, IconData icon, VoidCallback? onTap) =>
      IconButton(tooltip: name, onPressed: onTap, icon: Icon(icon, size: 24), color: Tone.of(context).ink, constraints: const BoxConstraints(minWidth: 48, minHeight: 48));
}

class _Covers extends StatefulWidget {
  const _Covers(this.docs, this.changed);
  final List<Doc> docs;
  final VoidCallback changed;

  @override
  State<_Covers> createState() => _CoversState();
}

class _CoversState extends State<_Covers> {
  void _flip(Doc d, Cover m) {
    setState(() => m.mine ? d.masks.remove(m) : m.on = !m.on);
    widget.changed();
  }

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
    Text('가린 곳', style: Theme.of(context).textTheme.titleLarge), const Gap(8),
    if (widget.docs.every((d) => d.masks.isEmpty)) Note('아직 가린 곳이 없어요.', big: true),
    for (final d in widget.docs) for (final m in d.masks) MergeSemantics(child: Go(m.type, () => _flip(d, m),
      note: '${widget.docs.length > 1 ? '${d.name} · ' : ''}${m.cell == null ? '${m.page}쪽' : '${m.cell} 칸'}',
      tail: m.mine ? Text('지우기', style: Theme.of(context).textTheme.titleSmall) : Switch(value: m.on, activeTrackColor: Tone.of(context).ink, onChanged: (_) => _flip(d, m)))),
    const Gap(12), Main('확인', () => Navigator.pop(context))]);
}

/// 문서 한 쪽의 그림. covers는 검게 가리고, mark는 형광펜으로 표시한다.
class Sheet extends StatelessWidget {
  const Sheet(this.doc, this.page, this.covers, {super.key, this.mark});
  final Doc doc;
  final Json page;
  final List<List<double>> covers;
  final List<double>? mark;

  @override
  Widget build(BuildContext context) => Stack(fit: StackFit.expand, children: [
    Image.memory(doc.image(page)!, fit: BoxFit.fill, gaplessPlayback: true, semanticLabel: '${doc.name} ${page['page']}쪽'),
    TweenAnimationBuilder<double>(key: ValueKey(mark), tween: Tween(begin: 0, end: 1), duration: ms(context, 600), curve: Curves.easeInOutCubic,
      builder: (_, v, _) => CustomPaint(painter: _Boxes((page['width'] as num).toDouble(), (page['height'] as num).toDouble(), covers, mark, v)))]);
}

class _Boxes extends CustomPainter {
  _Boxes(this.width, this.height, this.covers, this.mark, this.part);
  final double width, height, part;
  final List<List<double>> covers;
  final List<double>? mark;

  @override
  void paint(Canvas canvas, Size size) {
    Rect at(List<double> b) => Rect.fromLTRB(b[0] / width * size.width, (1 - b[3] / height) * size.height, b[2] / width * size.width, (1 - b[1] / height) * size.height);
    for (final b in covers) {
      canvas.drawRRect(RRect.fromRectAndRadius(at(b), const Radius.circular(2)), Paint()..color = const Color(0xFF303841));
    }
    if (mark != null) {
      final r = at(mark!).inflate(3);
      canvas.drawRect(Rect.fromLTWH(r.left, r.top, r.width * part, r.height), Paint()..color = const Color(0x73FF8A65)..blendMode = BlendMode.multiply);
    }
  }

  @override
  bool shouldRepaint(_Boxes old) => true;
}

/// 열릴 때 이 자리가 보이게 스크롤한다.
class _Here extends StatefulWidget {
  const _Here({required this.child});
  final Widget child;

  @override
  State<_Here> createState() => _HereState();
}

class _HereState extends State<_Here> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) Scrollable.ensureVisible(context, alignment: .3);
    });
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// 엑셀 한 장이나 붙여 넣은 글. 칸을 누르면 onTap이 불린다.
class SheetTable extends StatelessWidget {
  const SheetTable(this.page, this.covers, this.onTap, {super.key, this.mark});
  final Json page;
  final Set<String> covers;
  final ValueChanged<String>? onTap;
  final String? mark;

  @override
  Widget build(BuildContext context) {
    final t = Tone.of(context), s = Theme.of(context).textTheme.bodyMedium!;
    Widget cell(Json c, {required bool plain}) {
      final off = covers.contains(c['cell']), here = mark != null && mark == c['cell'];
      final box = Semantics(button: onTap != null, toggled: off, child: InkWell(onTap: onTap == null ? null : () => onTap!(c['cell'] as String), child: Container(
        constraints: plain ? null : const BoxConstraints(minHeight: 44, minWidth: 64, maxWidth: 220), alignment: plain ? null : Alignment.centerLeft, margin: plain ? EdgeInsets.zero : const EdgeInsets.all(1.5),
        padding: plain ? const EdgeInsets.symmetric(vertical: 5) : const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        color: off ? const Color(0xFF303841) : here ? t.marker : plain ? null : t.raised,
        child: Text(off ? ' 가림 ' : '${c['text']}', style: off ? s.copyWith(color: Colors.white) : s))));
      return here ? _Here(child: box) : box;
    }
    final rows = page['rows'] as List;
    if (page['title'] == null) { // 붙여 넣은 글은 시트 이름이 없다
      return SingleChildScrollView(padding: const EdgeInsets.all(20), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        for (final row in rows) Wrap(children: [for (final c in row as List) cell(c as Json, plain: true)])]));
    }
    return SingleChildScrollView(padding: const EdgeInsets.all(12), child: SingleChildScrollView(scrollDirection: Axis.horizontal, child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Label('${page['title'] ?? ''}'),
      for (final row in rows) Row(children: [for (final c in row as List) cell(c as Json, plain: false)])])));
  }
}

/* 읽는 중 */

class Reading extends StatefulWidget {
  const Reading(this.title, this.docs, this.read, {super.key});
  final String title;
  final List<Doc> docs;
  final Reader read;

  @override
  State<Reading> createState() => _ReadingState();
}

class _ReadingState extends State<Reading> {
  var _stop = Completer<void>();
  Problem? failed;

  @override
  void initState() {
    super.initState();
    _run();
  }

  @override
  void dispose() {
    if (!_stop.isCompleted) _stop.complete();
    super.dispose();
  }

  Future<void> _run() async {
    if (_stop.isCompleted) _stop = Completer<void>();
    setState(() => failed = null);
    try {
      final next = await widget.read(widget.docs, _stop.future);
      if (mounted) homeThen(context, next);
    } on Problem catch (e) {
      if (mounted && e.code != 'STOPPED') setState(() => failed = e);
    }
  }

  Future<void> _leave() async {
    if (failed == null && !await sure(context, '그만둘까요?', '지금까지 읽은 내용은 남지 않아요. 가린 곳은 그대로 있어요.', '그만두기', no: '계속 읽기')) return;
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) => PopScope(canPop: false, onPopInvokedWithResult: (done, _) => done ? null : _leave(), child: Screen(
    back: _leave,
    bottom: failed == null ? Soft('그만두기', _leave) : Pair(Soft('돌아가기', _leave), Main('다시 읽기', _run)),
    children: failed == null ? [
      Head(widget.title, note: '문장을 옮겨 적은 뒤 원문에 정말 있는지 다시 찾아요.'), const _Bar('읽는 중'), const Gap(24),
      for (final d in widget.docs) Fact(d.name, '${d.pages.length}쪽')]
    : [Head('문서를 읽지 못했어요', note: failed!.message)]));
}

/// 결과 화면에서 원문을 본다.
class Source extends StatelessWidget {
  const Source(this.doc, this.place, {super.key, this.quote, this.note});
  final Doc doc;
  final Json place; // {page, box|cell}
  final String? quote, note;

  @override
  Widget build(BuildContext context) {
    final page = doc.pages.firstWhere((p) => p['page'] == place['page'], orElse: () => doc.pages.first);
    final hidden = doc.masks.where((m) => m.on && m.page == page['page']);
    final box = (place['box'] as List?)?.map((n) => (n as num).toDouble()).toList();
    return Screen(title: '${page['page']}쪽', body: Padding(padding: const EdgeInsets.fromLTRB(20, 0, 20, 20), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (note != null) Text(note!, style: Theme.of(context).textTheme.titleMedium),
      if (quote != null) Padding(padding: const EdgeInsets.only(top: 4, bottom: 14), child: Text(quote!, style: Theme.of(context).textTheme.bodySmall)),
      Expanded(child: ClipRRect(borderRadius: BorderRadius.circular(20), child: ColoredBox(color: Tone.of(context).soft, child: page['image'] != null
        ? InteractiveViewer(maxScale: 5, child: Center(child: Padding(padding: const EdgeInsets.all(12), child: AspectRatio(
            aspectRatio: (page['width'] as num) / (page['height'] as num), child: Sheet(doc, page, [for (final m in hidden) m.box!], mark: box)))))
        : SheetTable(page, {for (final m in hidden) m.cell!}, null, mark: place['cell'] as String?))))])));
  }
}
