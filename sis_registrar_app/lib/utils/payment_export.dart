import '../models/payment_models.dart';

/// The columns of the Accounting Office's term export, and how one row is filled.
///
/// Here rather than inside the screen so the shaping can be tested directly: what a cell says
/// when NOTHING has been recorded is the part of this report that matters, and it is the part a
/// widget test would never look closely at.
const termPaymentCsvHeaders = [
  'Student',
  'Student no.',
  'LRN',
  'Program',
  'Year level',
  'Settled',
  'Form of payment',
  'Enrollment fee paid',
  'Recorded by',
  'Recorded at',
  'Note',
];

/// One line of the export.
///
/// A student with nothing recorded gets the word "None" under Settled and empty cells after it,
/// never a blank row: a blank reads as missing data, and this is a statement that the office has
/// nothing on file. That distinction is the whole point of the report.
List<Object?> termPaymentCsvRow(TermPaymentRow r) => [
      r.studentName,
      r.studentId ?? '',
      r.lrn ?? '',
      r.programCode ?? '',
      r.yearLevel?.toString() ?? '',
      r.hasRecord ? r.status!.planLabel : 'None',
      r.hasRecord ? r.status!.paymentFormLabel : '',
      r.hasRecord ? (r.status!.enrollmentFeePaid ? 'Yes' : 'No') : '',
      r.hasRecord ? (r.status!.recordedByName ?? '') : '',
      r.hasRecord ? (r.status!.recordedAt?.toIso8601String() ?? '') : '',
      r.hasRecord ? (r.status!.note ?? '') : '',
    ];
