import '../models/grading_models.dart';

/// The columns of the Registrar's student export, and how one row is filled.
const studentCsvHeaders = [
  'Student',
  'Student no.',
  'LRN',
  'Program',
  'Year level',
  'Standing',
  'Email',
];

/// One line of the export. Surname first, because that is how every list the office keeps is
/// sorted and read.
List<Object?> studentCsvRow(UserSearchResultModel s) => [
      '${s.lastname}, ${s.firstname}'.trim(),
      s.studentId ?? '',
      s.lrn ?? '',
      s.programCode ?? '',
      s.yearLevel?.toString() ?? '',
      s.standing,
      s.email,
    ];
