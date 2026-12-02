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
