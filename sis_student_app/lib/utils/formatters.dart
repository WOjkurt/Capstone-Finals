import 'package:intl/intl.dart';

/// One way to write terms and dates everywhere in the app.

/// "2026-2027 (1st Sem)" — the same wording the server uses on reports, printouts and the activity log.
/// "2026-2027 · 1st Semester".
///
/// Written out rather than abbreviated in brackets. Students told us "1st Sem" in brackets read
/// as an aside about the school year rather than as the thing they were choosing between, and
/// the picker is exactly where they are choosing between them.
String formatTermLabel(String schoolYear, int? semester) {
  final sem = switch (semester) {
    1 => '1st Semester',
    2 => '2nd Semester',
    3 => 'Summer',
    _ => null,
  };
  return sem == null ? schoolYear : '$schoolYear \u00b7 $sem';
}

final _date = DateFormat('MMM d, yyyy');
final _dateTime = DateFormat('MMM d, yyyy · h:mm a');

/// "Nov 4, 2026", in local time.
String formatDate(DateTime d) => _date.format(d.toLocal());

/// "Nov 4, 2026 · 9:30 AM", in local time.
String formatDateTime(DateTime d) => _dateTime.format(d.toLocal());
