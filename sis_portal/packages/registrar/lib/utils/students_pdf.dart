import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../models/grading_models.dart';
import 'study_load_pdf.dart' show pdfSafe, printPdf, loadSchoolLogo;

/// The Registrar's student list, as filtered on screen, for printing.
///
/// The heading states what the list was narrowed to. A printed page outlives the screen it came
/// from, and a list of 40 students with no note of "2nd year, BSIT, still studying" is a list
/// nobody can trust a week later -- or worse, one somebody reads as the whole school.
Future<Uint8List> buildStudentListPdf({
  required List<UserSearchResultModel> students,
  required String scopeNote,
  Uint8List? logo,
  bool compress = true,
}) async {
  final doc = pw.Document(compress: compress, title: 'Students');

  pw.Widget cell(String text, {bool bold = false, int flex = 2}) => pw.Expanded(
        flex: flex,
        child: pw.Padding(
          padding: const pw.EdgeInsets.symmetric(vertical: 3, horizontal: 2),
          child: pw.Text(pdfSafe(text),
              style: pw.TextStyle(
                  fontSize: 8,
                  fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal)),
        ),
      );

  pw.Widget row(List<pw.Widget> cells, {bool header = false}) => pw.Container(
        decoration: pw.BoxDecoration(
          color: header ? PdfColors.grey300 : null,
          border: const pw.Border(bottom: pw.BorderSide(width: 0.3, color: PdfColors.grey500)),
        ),
        child: pw.Row(children: cells),
      );

  doc.addPage(pw.MultiPage(
    pageFormat: PdfPageFormat.letter.landscape,
    margin: const pw.EdgeInsets.all(24),
    header: (ctx) => ctx.pageNumber != 1
        ? pw.SizedBox()
        : pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.stretch, children: [
            pw.Row(children: [
              if (logo != null)
                pw.Container(
                  width: 36,
                  height: 36,
                  margin: const pw.EdgeInsets.only(right: 8),
                  child: pw.Image(pw.MemoryImage(logo)),
                ),
              pw.Expanded(
                child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
                  pw.Text('DON BOSCO TECHNICAL COLLEGE - CEBU',
                      style: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold)),
                  pw.Text('Office of the Registrar',
                      style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey700)),
                ]),
              ),
            ]),
            pw.SizedBox(height: 5),
            pw.Center(
              child: pw.Text('STUDENT LIST',
                  style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold)),
            ),
            pw.SizedBox(height: 3),
            pw.Center(
              child: _scopeLine(
                  '${students.length} student${students.length == 1 ? '' : 's'} - ${pdfSafe(scopeNote)}'),
            ),
            pw.SizedBox(height: 8),
          ]),
    footer: (ctx) => pw.Align(
      alignment: pw.Alignment.centerRight,
      child: pw.Text('Page ${ctx.pageNumber} of ${ctx.pagesCount}',
          style: const pw.TextStyle(fontSize: 7, color: PdfColors.grey700)),
    ),
    build: (ctx) => [
      row(header: true, [
        cell('Student', bold: true, flex: 4),
        cell('Student no.', bold: true, flex: 2),
        cell('LRN', bold: true, flex: 3),
        cell('Program', bold: true, flex: 2),
        cell('Yr', bold: true, flex: 1),
        cell('Standing', bold: true, flex: 2),
        cell('Email', bold: true, flex: 5),
      ]),
      for (final s in students)
        row([
          cell('${s.lastname}, ${s.firstname}'.trim(), flex: 4),
          cell(s.studentId?.isNotEmpty == true ? s.studentId! : '-', flex: 2),
          cell(s.lrn?.isNotEmpty == true ? s.lrn! : '-', flex: 3),
          cell(s.programCode?.isNotEmpty == true ? s.programCode! : '-', flex: 2),
          cell(s.yearLevel?.toString() ?? '-', flex: 1),
          cell(s.standing, flex: 2),
          cell(s.email, flex: 5),
        ]),
    ],
  ));

  return doc.save();
}

/// Keeps the scope line's style in one place.
pw.Widget _scopeLine(String text) =>
    pw.Text(text, style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey700));

/// Builds the student list and sends it to the printer.
Future<void> printStudentList({
  required List<UserSearchResultModel> students,
  required String scopeNote,
}) async {
  final bytes = await buildStudentListPdf(
    students: students,
    scopeNote: scopeNote,
    logo: await loadSchoolLogo(),
  );
  await printPdf(bytes, 'students');
}
