import '../models/setup_models.dart';

/// Which term and program the Process window starts on, and how it checks an answer.

final _schoolYear = RegExp(r'(\d{4})\D+(\d{4})');

/// The term an applicant's form is for, or null when it cannot be told and has to be chosen.
///
/// The form says the school year only. Of that year's terms, the one open for enrollment is
/// taken, then the active one, then the only one there is. A year with no term gives null
/// rather than some other year's term.
AcademicTermModel? termForAnswer(List<AcademicTermModel> terms, String? academicYear) {
  final year = _schoolYear.firstMatch(academicYear ?? '');
  final candidates = year == null
      ? terms
      : terms.where((t) {
          final own = _schoolYear.firstMatch(t.schoolYear);
          return own?.group(1) == year.group(1) && own?.group(2) == year.group(2);
        }).toList();
  final open = candidates.where((t) => t.isEnrollmentOpen).toList();
  if (open.length == 1) return open.single;
  final active = (open.isEmpty ? candidates : open).where((t) => t.isActive).toList();
  if (active.length == 1) return active.single;
  return candidates.length == 1 ? candidates.single : null;
}

/// The program an applicant asked for, by code or name, or null when it is not one of ours or
/// more than one matches.
AcademicProgramModel? programForAnswer(List<AcademicProgramModel> programs, String? stated) {
  final wanted = (stated ?? '').trim().toLowerCase();
  if (wanted.isEmpty) return programs.length == 1 ? programs.single : null;
  final matches = programs
      .where((p) =>
          p.programCode.trim().toLowerCase() == wanted ||
          p.programName.trim().toLowerCase() == wanted ||
          p.fullName.trim().toLowerCase() == wanted)
      .toList();
  return matches.length == 1 ? matches.single : null;
}

/// The choice [answer] stands for: the matching option whatever its capitals, else the answer as
/// written, or null when nothing was answered.
String? choiceForAnswer(List<String> options, String? answer) {
  final given = (answer ?? '').trim();
  if (given.isEmpty) return null;
  for (final o in options) {
    if (o.toLowerCase() == given.toLowerCase()) return o;
  }
  return given;
}

/// [options], plus [choice] when it is not one of them, so a dropdown can show it.
List<String> withChoice(List<String> options, String? choice) =>
    choice == null || options.contains(choice) ? options : [...options, choice];

/// Empty, or 12 digits. Spaces and dashes are fine, as on the server.
String? lrnError(String? value) {
  final digits = (value ?? '').replaceAll(RegExp(r'[\s-]'), '');
  return digits.isEmpty || RegExp(r'^\d{12}$').hasMatch(digits) ? null : 'LRN must be 12 digits';
}

/// Empty, or a whole number.
String? wholeNumberError(String? value) {
  final text = (value ?? '').trim();
  return text.isEmpty || RegExp(r'^\d{1,3}$').hasMatch(text) ? null : 'Numbers only';
}
