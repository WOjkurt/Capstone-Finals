import '../models/enrollment_models.dart';

/// The columns of the Enrollment list export, and how one row is filled.
///
/// These are the columns the office already reads on screen, in the same order, so a printed
/// sheet and the page it came from can be checked against each other line by line. The one
/// addition is Withdrawn reason: on screen it lives behind the row's detail, and a list of
/// withdrawals that does not say why is the list she would have to look every row up from.
///
/// There are no amounts here, and there is no payment scheme. This system records whether
/// Accounting is holding a student, not what they owe -- so the column says Paid or Not paid,
/// which is the whole of what it knows.
const enrollmentCsvHeaders = [
  'Student',
  'Program',
  'Term',
  'Status',
  'Year level',
  'Student type',
  'Paid',
  'Form received',
  'Date confirmed',
  'Date withdrawn',
  'Withdrawn reason',
  'School email',
  'Application ID',
];

/// One line of the export. Dates are written as plain `YYYY-MM-DD` rather than in the page's
/// format, because a spreadsheet sorts those correctly and "25 Nov 2026" it sorts alphabetically.
List<Object?> enrollmentCsvRow(
  EnrollmentApplicationModel app, {
  required String programLabel,
  required String termLabel,
}) {
  String day(DateTime? d) => d == null
      ? ''
      : '${d.toLocal().year.toString().padLeft(4, '0')}-'
          '${d.toLocal().month.toString().padLeft(2, '0')}-'
          '${d.toLocal().day.toString().padLeft(2, '0')}';

  final yearLevel = app.form?.yearLevel;

  return [
    app.form?.fullName ?? '',
    programLabel,
    termLabel,
    app.statusLabel,
    (yearLevel != null && yearLevel > 0) ? yearLevel.toString() : '',
    app.isReturning ? 'Old student' : 'New student',
    // A row with no account has nobody for Accounting to hold, so it is left blank rather than
    // called paid -- the same rule the screen follows.
    app.studentUserId == null ? '' : (app.hasUnpaidBalance ? 'Not paid' : 'Paid'),
    day(app.createdAt),
    day(app.confirmedAt),
    day(app.withdrawnAt),
    app.withdrawnReason ?? '',
    app.schoolEmail ?? '',
    app.applicationId,
  ];
}

/// What the list was narrowed to, in words, for the heading of the printable sheet and for the
/// office to read later.
///
/// "Everyone enrolling" when nothing is set, so a printed list never leaves its own scope to be
/// guessed at: a filtered page and the whole term look identical once they are on paper.
String enrollmentScopeNote({
  required EnrollmentListFilters filters,
  String? statusFilter,
  String searchQuery = '',
  String? programLabel,
}) {
  final parts = <String>[];
  if (statusFilter != null && statusFilter.isNotEmpty) parts.add(statusFilter.toLowerCase());
  if (filters.schoolYear != null) parts.add(filters.schoolYear!);
  if (filters.semester != null) {
    parts.add(switch (filters.semester!) {
      1 => '1st semester',
      2 => '2nd semester',
      3 => 'summer',
      _ => 'semester ${filters.semester}',
    });
  }
  if (filters.programId != null) parts.add(programLabel ?? 'one program');
  if (filters.yearLevel != null) parts.add('year ${filters.yearLevel}');
  if (filters.isReturning != null) {
    parts.add(filters.isReturning! ? 'old students' : 'new students');
  }
  if (filters.hasUnpaidBalance != null) {
    parts.add(filters.hasUnpaidBalance! ? 'not paid' : 'paid');
  }
  if (filters.confirmedFrom != null || filters.confirmedTo != null) {
    String day(DateTime? d) => d == null
        ? ''
        : '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
    if (filters.confirmedFrom != null && filters.confirmedTo != null) {
      parts.add('confirmed ${day(filters.confirmedFrom)} to ${day(filters.confirmedTo)}');
    } else if (filters.confirmedFrom != null) {
      parts.add('confirmed from ${day(filters.confirmedFrom)}');
    } else {
      parts.add('confirmed to ${day(filters.confirmedTo)}');
    }
  }
  if (searchQuery.trim().isNotEmpty) parts.add('matching "${searchQuery.trim()}"');

  return parts.isEmpty ? 'everyone enrolling' : parts.join(', ');
}
