import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../models/payment_models.dart';
import 'study_load_pdf.dart' show pdfSafe, printPdf, loadSchoolLogo;

/// What the Accounting Office can hand a student or keep for the file.
///
/// It states what was SETTLED and carries no figures, because the system holds none. A slip with
/// a peso amount on it would be quoted back at the office, and the office's own books are the
/// only thing that can answer for one. This says what was recorded, by whom and when -- which is
/// exactly what a student arguing "but I already paid" needs, and nothing that can be disputed.
class PaymentSlipData {
  final String studentName;
  final String? studentNumber;
  final String? programCode;
  final int? yearLevel;
  final List<PaymentStatus> terms;
  final bool hasOpenHold;
  final DateTime printedAt;

  PaymentSlipData({
    required this.studentName,
    this.studentNumber,
    this.programCode,
    this.yearLevel,
    required this.terms,
    this.hasOpenHold = false,
    DateTime? printedAt,
  }) : printedAt = printedAt ?? DateTime.now();
}

const _label = pw.TextStyle(fontSize: 8, color: PdfColors.grey700);

String _date(DateTime d) {
  const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  return '${months[d.month - 1]} ${d.day}, ${d.year}';
}

pw.Widget _info(String l, String v) => pw.Padding(
      padding: const pw.EdgeInsets.only(bottom: 2),
      child: pw.Row(children: [
        pw.SizedBox(width: 62, child: pw.Text(l, style: _label)),
        pw.Expanded(
          child: pw.Text(pdfSafe(v), style: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold)),
        ),
      ]),
    );

pw.Widget _cell(String text, {bool bold = false}) => pw.Padding(
      padding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 5),
      child: pw.Text(pdfSafe(text),
          style: pw.TextStyle(fontSize: 9, fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal)),
    );

Future<Uint8List> buildPaymentSlipPdf(PaymentSlipData d, {Uint8List? logo, bool compress = true}) async {
  final doc = pw.Document(compress: compress, title: 'Payment status - ${pdfSafe(d.studentName)}');

  doc.addPage(pw.MultiPage(
    pageFormat: PdfPageFormat.letter,
    margin: const pw.EdgeInsets.all(28),
    header: (ctx) => ctx.pageNumber != 1
        ? pw.SizedBox()
        : pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.stretch, children: [
            pw.Row(children: [
              if (logo != null)
                pw.Container(
                  width: 40,
                  height: 40,
                  margin: const pw.EdgeInsets.only(right: 8),
                  child: pw.Image(pw.MemoryImage(logo)),
                ),
              pw.Expanded(
                child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
                  pw.Text('DON BOSCO TECHNICAL COLLEGE - CEBU',
                      style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold)),
                  pw.Text('Accounting Office', style: _label),
                ]),
              ),
            ]),
            pw.SizedBox(height: 6),
            pw.Center(
              child: pw.Text('STATEMENT OF PAYMENT STATUS',
                  style: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold)),
            ),
            pw.SizedBox(height: 8),
            pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
              pw.Expanded(child: pw.Column(children: [
                _info('Name', d.studentName),
                _info('Student no.', d.studentNumber?.isNotEmpty == true ? d.studentNumber! : '-'),
              ])),
              pw.SizedBox(width: 16),
              pw.Expanded(child: pw.Column(children: [
                _info('Program', d.programCode?.isNotEmpty == true ? d.programCode! : '-'),
                _info('Year level', d.yearLevel != null ? 'Year ${d.yearLevel}' : '-'),
              ])),
            ]),
            pw.SizedBox(height: 10),
          ]),
    footer: (ctx) => pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [
      pw.Text('Printed ${_date(d.printedAt)}', style: const pw.TextStyle(fontSize: 7)),
      pw.Text('Page ${ctx.pageNumber} of ${ctx.pagesCount}', style: const pw.TextStyle(fontSize: 7)),
    ]),
    build: (ctx) => [
      if (d.terms.isEmpty)
        pw.Padding(
          padding: const pw.EdgeInsets.symmetric(vertical: 20),
          child: pw.Text('The Accounting Office has recorded nothing for this student.',
              style: const pw.TextStyle(fontSize: 10)),
        )
      else
        pw.Table(
          border: pw.TableBorder.all(color: PdfColors.grey400, width: 0.5),
          columnWidths: {
            0: const pw.FlexColumnWidth(2.2),
            1: const pw.FlexColumnWidth(1.8),
            2: const pw.FlexColumnWidth(2.2),
            3: const pw.FlexColumnWidth(1.6),
            4: const pw.FlexColumnWidth(2.2),
          },
          children: [
            pw.TableRow(
              decoration: const pw.BoxDecoration(color: PdfColors.grey300),
              children: [
                _cell('Term', bold: true),
                _cell('Status', bold: true),
                _cell('Form of payment', bold: true),
                _cell('Enrollment fee', bold: true),
                _cell('Recorded by', bold: true),
              ],
            ),
            for (final t in d.terms)
              pw.TableRow(children: [
                _cell(t.termLabel ?? '-'),
                _cell(t.planLabel),
                _cell(t.paymentFormLabel),
                _cell(t.enrollmentFeePaid ? 'Paid' : 'Not paid'),
                _cell(t.recordedByName ?? '-'),
              ]),
          ],
        ),
      for (final t in d.terms)
        if (t.note?.isNotEmpty == true)
          pw.Padding(
            padding: const pw.EdgeInsets.only(top: 8),
            child: pw.Text('${pdfSafe(t.termLabel ?? '')}: ${pdfSafe(t.note!)}',
                style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey800)),
          ),
      if (d.hasOpenHold)
        pw.Container(
          margin: const pw.EdgeInsets.only(top: 14),
          padding: const pw.EdgeInsets.all(8),
          decoration: pw.BoxDecoration(border: pw.Border.all(color: PdfColors.grey600, width: 0.5)),
          child: pw.Text(
            'This student currently has an unpaid balance hold. They cannot enrol online or see '
            'this term\'s grades until the Accounting Office clears it.',
            style: const pw.TextStyle(fontSize: 9),
          ),
        ),
      // No total, and no amount anywhere: this office does not keep figures, and a slip that
      // looked like a receipt would be treated as one.
      pw.Padding(
        padding: const pw.EdgeInsets.only(top: 14),
        child: pw.Text(
          'This statement records what has been settled. It is not a receipt and shows no amounts; '
          'for balances, see the Accounting Office.',
          style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey700),
        ),
      ),
      pw.Padding(
        padding: const pw.EdgeInsets.only(top: 40),
        child: pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceAround, children: [
          for (final role in ['Accounting Office', 'Registrar'])
            pw.Column(children: [
              pw.Container(width: 150, height: 0.5, color: PdfColors.black),
              pw.SizedBox(height: 3),
              pw.Text(role, style: _label),
            ]),
        ]),
      ),
    ],
  ));

  return doc.save();
}

/// Builds the slip and opens the print dialog.
Future<void> printPaymentSlip(PaymentSlipData d) async {
  final bytes = await buildPaymentSlipPdf(d, logo: await loadSchoolLogo());
  await printPdf(bytes, 'payment-status-${pdfSafe(d.studentName).replaceAll(' ', '-')}');
}

/// The office's term list: every student and what they have settled, for printing.
///
/// Like the slip, it carries no figures. Unlike the slip, it is landscape and tabular, because
/// its job is to be read down a column -- the office looks for the blanks.
///
/// Students with nothing recorded are printed too, with a dash in every column and the word
/// "None" under Settled. A report of only the students who paid cannot answer the question the
/// office opens it to ask.
Future<Uint8List> buildTermPaymentReportPdf({
  required String termLabel,
  required List<TermPaymentRow> rows,
  String? scopeNote,
  Uint8List? logo,
  bool compress = true,
}) async {
  final doc = pw.Document(compress: compress, title: 'Payment status - ${pdfSafe(termLabel)}');

  final recorded = rows.where((r) => r.hasRecord).length;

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
                  pw.Text('Accounting Office', style: _label),
                ]),
              ),
            ]),
            pw.SizedBox(height: 5),
            pw.Center(
              child: pw.Text('PAYMENT STATUS - ${pdfSafe(termLabel).toUpperCase()}',
                  style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold)),
            ),
            pw.SizedBox(height: 3),
            pw.Center(
              child: pw.Text(
                  '${rows.length} student${rows.length == 1 ? '' : 's'}'
                  ' - $recorded recorded, ${rows.length - recorded} with nothing recorded'
                  '${scopeNote != null && scopeNote.isNotEmpty ? ' - ${pdfSafe(scopeNote)}' : ''}',
                  style: _label),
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
        cell('Student no.', bold: true),
        cell('Program', bold: true, flex: 1),
        cell('Yr', bold: true, flex: 1),
        cell('Settled', bold: true, flex: 3),
        cell('Form', bold: true, flex: 2),
        cell('Fee', bold: true, flex: 1),
        cell('Recorded by', bold: true, flex: 3),
        cell('Note', bold: true, flex: 4),
      ]),
      for (final r in rows)
        row([
          cell(r.studentName, flex: 4),
          cell(r.studentId?.isNotEmpty == true ? r.studentId! : '-'),
          cell(r.programCode?.isNotEmpty == true ? r.programCode! : '-', flex: 1),
          cell(r.yearLevel?.toString() ?? '-', flex: 1),
          cell(r.hasRecord ? r.status!.planLabel : 'None', bold: !r.hasRecord, flex: 3),
          cell(r.hasRecord ? r.status!.paymentFormLabel : '-', flex: 2),
          cell(r.hasRecord ? (r.status!.enrollmentFeePaid ? 'Yes' : 'No') : '-', flex: 1),
          cell(r.hasRecord ? (r.status!.recordedByName ?? '-') : '-', flex: 3),
          cell(r.hasRecord ? (r.status!.note ?? '') : '', flex: 4),
        ]),
    ],
  ));

  return doc.save();
}

/// Builds the term report and sends it to the printer.
Future<void> printTermPaymentReport({
  required String termLabel,
  required List<TermPaymentRow> rows,
  String? scopeNote,
}) async {
  final bytes = await buildTermPaymentReportPdf(
    termLabel: termLabel,
    rows: rows,
    scopeNote: scopeNote,
    logo: await loadSchoolLogo(),
  );
  await printPdf(bytes, 'payment-status-${pdfSafe(termLabel).replaceAll(' ', '-')}');
}
