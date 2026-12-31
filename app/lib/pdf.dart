// 대표 견적서 양식으로 A4 PDF를 만든다 [D-20261231-22].
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter/foundation.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import 'calc.dart';
import 'quote.dart';

/// 견적서 글꼴에 없는 기호를 모양이 같은 글자로 바꾼다.
const _same = {'\u03a9': '\u2126', '\u03bc': '\u00b5', '\u2300': '\u00d8', '\u2205': '\u00d8'};
pw.Text _text(String s, {pw.TextStyle? style, pw.TextAlign? textAlign}) => pw.Text(_same.entries.fold(s, (a, e) => a.replaceAll(e.key, e.value)), style: style, textAlign: textAlign);

const widths = [2.5, 2.7, .9, 1.3, 1.5, 1.2, 1.2];

Future<Uint8List> quotePdf(Quote q, Json party) async {
  Future<pw.Font> font(String n) async => pw.Font.ttf(await rootBundle.load('assets/fonts/Pretendard-$n.ttf'));
  final doc = pw.Document(title: q.title, theme: pw.ThemeData.withFont(base: await font('Regular'), bold: await font('Bold')));
  final edge = pw.TableBorder.all(color: PdfColor.fromHex('#303841'), width: .6);
  final shade = pw.BoxDecoration(color: PdfColor.fromHex('#F5F5F5'));
  pw.Widget cell(String t, {bool bold = false, pw.TextAlign align = pw.TextAlign.left}) => pw.Padding(
    padding: const pw.EdgeInsets.symmetric(horizontal: 5, vertical: 6), child: _text(t, textAlign: align, style: pw.TextStyle(fontSize: 9, fontWeight: bold ? pw.FontWeight.bold : null)));
  pw.TableRow row(List<String> r, {bool head = false, bool bold = false}) => pw.TableRow(repeat: head, verticalAlignment: pw.TableCellVerticalAlignment.middle, decoration: head || bold ? shade : null, children: [
    for (final (i, t) in r.indexed) cell(t, bold: head || bold, align: head || (bold && i == 0) ? pw.TextAlign.center : i >= 2 && i <= 5 ? pw.TextAlign.right : pw.TextAlign.left)]);

  doc.addPage(pw.MultiPage(
    pageFormat: PdfPageFormat.a4, margin: const pw.EdgeInsets.all(36),
    footer: (c) => pw.Align(alignment: pw.Alignment.centerRight, child: _text('${c.pageNumber} / ${c.pagesCount}', style: const pw.TextStyle(fontSize: 8))),
    build: (_) => [
      _text('No. ${q.number}', style: const pw.TextStyle(fontSize: 9)),
      pw.Center(child: _text('견   적   서', style: pw.TextStyle(fontSize: 26, fontWeight: pw.FontWeight.bold))), pw.SizedBox(height: 22),
      pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
        pw.Expanded(flex: 4, child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
          _text(korean(q.day), style: const pw.TextStyle(fontSize: 11)), pw.SizedBox(height: 18),
          _text('${q.to.isEmpty ? '            ' : q.to} 귀하', style: pw.TextStyle(fontSize: 15, fontWeight: pw.FontWeight.bold)), pw.SizedBox(height: 18),
          _text('아래와 같이 견적합니다.', style: const pw.TextStyle(fontSize: 11))])), pw.SizedBox(width: 16),
        pw.Expanded(flex: 5, child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.stretch, children: [
          pw.Container(padding: const pw.EdgeInsets.all(5), decoration: shade, child: _text('공 급 자', textAlign: pw.TextAlign.center, style: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold))),
          pw.Table(border: edge, columnWidths: const {0: pw.FixedColumnWidth(66), 1: pw.FlexColumnWidth()}, children: [
            for (final e in partyRows.entries) pw.TableRow(children: [cell(e.value, bold: true),
              e.key == 'owner' ? pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [pw.Expanded(child: cell('${party[e.key] ?? ''}')), cell('(인)')]) : cell('${party[e.key] ?? ''}')])])]))]),
      pw.SizedBox(height: 16),
      pw.Table(border: edge, columnWidths: const {0: pw.FixedColumnWidth(110), 1: pw.FlexColumnWidth()}, children: [pw.TableRow(verticalAlignment: pw.TableCellVerticalAlignment.middle, children: [
        cell('합계금액\n(공급가액 + 세액)', bold: true, align: pw.TextAlign.center),
        pw.Padding(padding: const pw.EdgeInsets.all(9), child: _text('${q.spelled} (₩${num2(q.total)})', style: pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold)))])]),
      pw.SizedBox(height: 10),
      pw.Table(border: edge, columnWidths: {for (final (i, w) in widths.indexed) i: pw.FlexColumnWidth(w)}, children: [
        row(Quote.heads, head: true), for (final r in q.rows) row(r), row(q.last, bold: true)]),
      pw.SizedBox(height: 14),
      for (final (name, value) in q.terms) pw.Padding(padding: const pw.EdgeInsets.only(bottom: 5), child: pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
        pw.SizedBox(width: 60, child: _text(name, style: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold))), pw.Expanded(child: _text(value, style: const pw.TextStyle(fontSize: 9)))]))]));
  return doc.save();
}
