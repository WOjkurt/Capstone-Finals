import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../models/enrollment_models.dart';
import 'study_load_pdf.dart' show pdfSafe, printPdf, loadSchoolLogo;

/// The Enrollment list, as narrowed on screen, for printing.
///
/// The heading states what the list was narrowed to and counts how many of the rows are
/// confirmed. A printed enrollment list is the thing that gets carried into a meeting and read
/// a week later, and one that does not say "2nd semester 2026-2027, confirmed only" is read as
/// the whole term by whoever picks it up.
Future<Uint8List> buildEnrollmentListPdf({
  required List<EnrollmentApplicationModel> rows,
  required Map<int, String> programLabels,
  required Map<String, String> termLabels,
  required String scopeNote,
  Uint8List? logo,
  bool compress = true,
}) async {
  final doc = pw.Document(compress: compress, title: 'Enrollment list');
  final confirmed = rows.where((r) => r.status == 5).length;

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

  String day(DateTime? d) => d == null
      ? '-'
      : '${d.toLocal().year}-${d.toLocal().month.toString().padLeft(2, '0')}'
          '-${d.toLocal().day.toString().padLeft(2, '0')}';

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
              child: pw.Text('ENROLLMENT LIST',
                  style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold)),
            ),
            pw.SizedBox(height: 3),
            pw.Center(
              child: pw.Text(
                pdfSafe('${rows.length} record${rows.length == 1 ? '' : 's'}, '
                    '$confirmed confirmed - $scopeNote'),
                style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey700),
              ),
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
        cell('Student', bold: true, flex: 5),
        cell('Program', bold: true, flex: 2),
        cell('Term', bold: true, flex: 4),
        cell('Status', bold: true, flex: 2),
        cell('Yr', bold: true, flex: 1),
        cell('Type', bold: true, flex: 2),
        cell('Paid', bold: true, flex: 2),
        cell('Confirmed', bold: true, flex: 2),
      ]),
      for (final r in rows)
        row([
          cell(r.form?.fullName ?? '-', flex: 5),
          cell(programLabels[r.programId] ?? '-', flex: 2),
          cell(termLabels[r.termId] ?? '-', flex: 4),
          cell(r.statusLabel, flex: 2),
          cell((r.form?.yearLevel != null && r.form!.yearLevel > 0)
              ? r.form!.yearLevel.toString()
              : '-', flex: 1),
          cell(r.isReturning ? 'Old' : 'New', flex: 2),
          // Blank, not "Paid", for a row with no account: there is nobody for Accounting to
          // hold yet, so the sheet makes no claim either way.
          cell(r.studentUserId == null ? '-' : (r.hasUnpaidBalance ? 'Not paid' : 'Paid'), flex: 2),
          cell(day(r.confirmedAt), flex: 2),
        ]),
    ],
  ));

  return doc.save();
}

/// Builds the enrollment list and sends it to the printer.
Future<void> printEnrollmentList({
  required List<EnrollmentApplicationModel> rows,
  required Map<int, String> programLabels,
  required Map<String, String> termLabels,
  required String scopeNote,
}) async {
  final bytes = await buildEnrollmentListPdf(
    rows: rows,
    programLabels: programLabels,
    termLabels: termLabels,
    scopeNote: scopeNote,
    logo: await loadSchoolLogo(),
  );
  await printPdf(bytes, 'enrollment-list');
}
