import 'package:intl/intl.dart';

/// One way to write terms and dates everywhere in the app.

/// "2026-2027 · 2nd Year · 1st Semester", or "2026-2027 · 1st Semester" with no year level.
///
/// Written out rather than abbreviated in brackets. Students told us "1st Sem" in brackets read
/// as an aside about the school year rather than as the thing they were choosing between, and
/// the picker is exactly where they are choosing between them.
///
/// [yearLevel] is the student's year level in THAT term, not their year level now. Omitted when
/// nothing on record says what it was: a term labelled with the wrong year is worse than one
/// labelled with none, because only the first of those can be mistaken for a fact.
String formatTermLabel(String schoolYear, int? semester, {int? yearLevel}) {
  final sem = switch (semester) {
    1 => '1st Semester',
    2 => '2nd Semester',
    3 => 'Summer',
    _ => null,
  };
  final parts = [
    schoolYear,
    if (yearLevel != null) formatYearLevel(yearLevel),
    ?sem,
  ];
  return parts.join(' \u00b7 ');
}

/// "1st Year" … "4th Year", or "Year 7" for anything unexpected rather than nothing at all.
String formatYearLevel(int year) => switch (year) {
      1 => '1st Year',
      2 => '2nd Year',
      3 => '3rd Year',
      4 => '4th Year',
      _ => 'Year $year',
    };

final _date = DateFormat('MMM d, yyyy');
final _dateTime = DateFormat('MMM d, yyyy · h:mm a');

/// "Nov 4, 2026", in local time.
String formatDate(DateTime d) => _date.format(d.toLocal());

/// "Nov 4, 2026 · 9:30 AM", in local time.
String formatDateTime(DateTime d) => _dateTime.format(d.toLocal());
