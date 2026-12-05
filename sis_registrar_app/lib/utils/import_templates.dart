/// Blank files the office can fill in by hand, for when there is no export to work from.
///
/// This is a stop-gap, and it is worth being honest about why it exists. The records importer
/// was built for the registrar's own Excel files, which already have these columns. The incumbent
/// system's Student Masterlist has no export we can use yet, so until it does — or until somebody
/// confirms where its export button is — the only way to get that list in is to type it into a
/// shape the importer already understands. These templates ARE that shape: the column names below
/// are the ones `RecordsImportService` looks for, not a new format invented for this.
///
/// Two things the importer insists on, which is why the file names matter:
///
///  * **The sheet name carries the term.** It must contain "1st", "2nd" or "Summer" and a school
///    year, like `1st Sem_2026-2027`. Excel names the sheet after the file when a CSV is saved as
///    a workbook, so these files are named to produce the right sheet name by themselves.
///  * **The importer reads .xlsx, not CSV.** The file is filled in Excel and then saved again as
///    `.xlsx`. That is one extra step, and it is the price of a template nobody has to be sent.
///
/// Columns outside the ones listed are ignored rather than rejected, so the office can keep its
/// own extra columns in the same sheet.
library;

import 'dart:typed_data';

import 'csv.dart';

/// The term these templates are named for. One place, because it appears in both file names and
/// in what the dialog tells the Registrar to do.
const importTemplateTerm = '1st Sem_2026-2027';

/// The students masterlist template: who is enrolled, their program and year.
///
/// `STUDENT ID` and `COURSE/MAJOR` are the two the importer refuses to work without. `STATUS` is
/// read from any cell holding exactly "Regular" or "Irregular", which is why it needs no exact
/// column name of its own.
const studentsTemplateHeaders = [
  'STUDENT ID',
  'STUDENT NAME',
  'GENDER',
  'COURSE/MAJOR',
  'YEAR',
  'STATUS',
];

/// Two filled lines, kept in the file on purpose.
///
/// An empty template is read as "any shape will do" and comes back with the name in three columns
/// and the year written as "3rd yr". These rows show the one spelling each column takes: the name
/// surname-first with a comma, the year as a bare number, the program as a code.
const studentsTemplateExamples = [
  ['2024-00123', 'CRUZ, ANA SANTOS', 'F', 'BSIT', '3', 'Regular'],
  ['2023-00456', 'REYES, MARK DELA', 'M', 'BTVTED-FT', '4', 'Irregular'],
];

/// The grades template: one line per subject per student.
///
/// `STUDENT NO.`, `COURSE`, `SUBJECTS` and `FG` are required. `MG` is the midterm grade and may be
/// left empty — but the FG column header has to stay even when no final grades are in yet, or the
/// whole sheet is skipped.
const gradesTemplateHeaders = [
  'STUDENT NO.',
  'LAST NAME',
  'FIRST NAME',
  'MIDDLE NAME',
  'GENDER',
  'COURSE',
  'YEAR',
  'SUBJECTS',
  'UNITS',
  'MG',
  'FG',
];

const gradesTemplateExamples = [
  ['2024-00123', 'CRUZ', 'ANA', 'SANTOS', 'F', 'BSIT', '3', 'IT 311A', '3', '1.5', '1.75'],
  ['2024-00123', 'CRUZ', 'ANA', 'SANTOS', 'F', 'BSIT', '3', 'GEC 112B', '3', '2.0', '2.25'],
  // A dropped subject, so the one code that is not a number is in the file rather than in a note
  // nobody keeps: DR is dropped, NA or blank means no grade has been submitted yet.
  ['2023-00456', 'REYES', 'MARK', 'DELA', 'M', 'BTVTED-FT', '4', 'TED 413A', '3', '', 'DR'],
];

Uint8List buildStudentsTemplate() =>
    buildCsv(studentsTemplateHeaders, studentsTemplateExamples);

Uint8List buildGradesTemplate() =>
    buildCsv(gradesTemplateHeaders, gradesTemplateExamples);

/// File names chosen so that saving as .xlsx in Excel produces a sheet the importer recognises.
const studentsTemplateFileName = '$importTemplateTerm.csv';
const gradesTemplateFileName = '$importTemplateTerm grades.csv';
