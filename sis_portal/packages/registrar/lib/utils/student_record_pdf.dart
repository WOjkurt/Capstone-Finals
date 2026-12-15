import 'package:flutter/services.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../models/grading_models.dart';
import '../models/class_models.dart';
import '../models/record_models.dart';
import 'study_load_pdf.dart' show pdfSafe;
import 'numbers.dart';

/// Who the printout is about, shown under the title.
class RecordStudentInfo {
  final String name;
  final String? lrn;
  final String? programCode;
  final String? programName;
  final int? yearLevel;

  /// Units the curriculum asks for, and units earned so far. Both null when the evaluation has
  /// not been loaded, in which case the residency sheet simply leaves the summary out rather
  /// than printing a zero that reads like a fact.
  final double? unitsRequired;
  final double? unitsEarned;

  /// Regular or irregular, when the standing has been loaded; left off the sheet otherwise.
  final bool? isRegular;

  const RecordStudentInfo({
    required this.name,
    this.lrn,
    this.programCode,
    this.programName,
    this.yearLevel,
    this.unitsRequired,
    this.unitsEarned,
    this.isRegular,
  });
}

String _num(double v) => unitsText(v);

String _hours(double v) => unitsText(v);

String _date(DateTime d) {
  const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  return '${months[d.month - 1]} ${d.day}, ${d.year}';
}

/// "FIRST YEAR FIRST SEMESTER", "FIRST YEAR SUMMER", as on the printed curriculum.
String curriculumSectionTitle(int year, int semester) {
  const years = {1: 'FIRST', 2: 'SECOND', 3: 'THIRD', 4: 'FOURTH', 5: 'FIFTH'};
  const sems = {1: 'FIRST SEMESTER', 2: 'SECOND SEMESTER', 3: 'SUMMER'};
  return '${years[year] ?? 'YEAR $year'} YEAR ${sems[semester] ?? 'SEMESTER $semester'}';
}

String _ordinal(int n) => switch (n % 100) {
      11 || 12 || 13 => '${n}th',
      _ => switch (n % 10) { 1 => '${n}st', 2 => '${n}nd', 3 => '${n}rd', _ => '${n}th' },
    };

/// The heading over one term of the residency record: the year the student was in, the
/// semester, and the school year, e.g. "1st Year - 1st Semester - SY 2020-2021". The year is
/// left out when the server could not tell it, rather than guessed from where they are now.
String residencyTermTitle(StudentGradeModel g) {
  final sem = switch (g.semester) { 1 => '1st Semester', 2 => '2nd Semester', 3 => 'Summer', _ => null };
  final parts = [
    if (g.yearLevel != null) '${_ordinal(g.yearLevel!)} Year',
    ?sem,
    if (g.schoolYear?.isNotEmpty == true) 'SY ${g.schoolYear}',
  ];
  return parts.isEmpty ? (g.termLabel ?? 'Unknown term') : parts.join(' - ');
}

String evaluationRemark(String status) => switch (status) {
      'Passed' => 'Passed',
      'Credited' => 'Credited',
      'CrossEnrolled' => 'Cross-enrolled',
      'PartiallyCredited' => 'Partly credited',
      'InProgress' => 'In progress',
      'Failed' => 'Failed',
      'Dropped' => 'Dropped',
      'Withdrawn' => 'Withdrawn',
      _ => 'Not yet taken',
    };

/// The columns and cells below are shared by the screens and the printouts, so they always match.
const evaluationHeaders = ['Course Code', 'Descriptive Title', 'Lecture Hours', 'Lab Hours', 'Credit', 'Pre-requisite', 'Co-requisite', 'Grade', 'Remarks', 'Term Taken'];

List<String> evaluationCells(EvaluationSubject s) => [
      s.subjectCode,
      s.subjectTitle,
      _hours(s.lecHours),
      _hours(s.labHours),
      _num(s.units),
      s.prerequisites ?? 'None',
      s.corequisites ?? '',
      const {'Credited', 'CrossEnrolled', 'PartiallyCredited'}.contains(s.status)
          ? (s.creditedGrade ?? '')
          : gradeOrDash(s.finalGrade, dash: ''),
      s.status == 'PartiallyCredited'
          ? 'Partly credited (${_num(s.creditedUnits ?? 0)} of ${_num(s.units)})'
          : evaluationRemark(s.status),
      switch (s.status) {
        'Credited' || 'PartiallyCredited' => 'Credited${s.creditedFrom != null ? ' - ${s.creditedFrom}' : ''}',
        'CrossEnrolled' => '${s.termLabel ?? ''} at ${s.creditedFrom ?? ''}',
        _ => s.termLabel ?? '',
      },
    ];

List<String> evaluationTotals(List<EvaluationSubject> subjects) {
  double sum(double Function(EvaluationSubject) f) => subjects.fold(0, (t, s) => t + f(s));
  return ['', '', _hours(sum((s) => s.lecHours)), _hours(sum((s) => s.labHours)), _num(sum((s) => s.units)), '', '', '', '', ''];
}

const gradeHeaders = ['Course Code', 'Descriptive Title', 'Credit', 'Midterm', 'Final Grade', 'Remarks', 'Instructor'];

String gradeRemark(StudentGradeModel g) => switch (g.loadStatus) {
      2 => 'Dropped',
      3 => 'Withdrawn',
      _ => g.isPassed ? 'Passed' : g.isFailed ? 'Failed' : 'No grade yet',
    };

List<String> gradeCells(StudentGradeModel g) => [
      g.subjectCode ?? '',
      g.subjectTitle ?? '',
      g.units != null ? _num(g.units!) : '',
      gradeOrDash(g.midtermGrade, dash: ''),
      gradeOrDash(g.finalGrade, dash: ''),
      gradeRemark(g),
      g.teacherName ?? '',
    ];

/// Credits count enrolled subjects only; dropped and withdrawn ones earn none.
List<String> gradeTotals(List<StudentGradeModel> rows) => [
      '',
      'GWA',
      _num(rows.where((g) => g.loadStatus == null || g.loadStatus == 1).fold(0.0, (s, g) => s + (g.units ?? 0))),
      '',
      gradeOrDash(computeGwa(rows)),
      '',
      '',
    ];

/// Printed row shades (they survive a black-and-white printer): taken stays white.
PdfColor? _evaluationFill(EvaluationSubject s) => switch (s.status) {
      'Passed' || 'Credited' || 'CrossEnrolled' => null,
      'Failed' || 'Dropped' || 'Withdrawn' => PdfColors.grey300,
      _ => PdfColors.grey100,
    };

PdfColor? _gradeFill(StudentGradeModel g) =>
    g.loadStatus == 2 || g.loadStatus == 3 || g.isFailed ? PdfColors.grey300 : (g.isPassed ? null : PdfColors.grey100);

final _cell = const pw.TextStyle(fontSize: 7);
final _bold = pw.TextStyle(fontSize: 7, fontWeight: pw.FontWeight.bold);
final _label = pw.TextStyle(fontSize: 8, color: PdfColors.grey700);

/// One bordered table: a header row, the rows, then a bold totals row.
pw.Widget _table({
  required List<String> headers,
  required List<List<String>> rows,
  List<String>? totals,
  required Map<int, pw.TableColumnWidth> widths,
  Set<int> centered = const {},
  List<PdfColor?>? fills,
}) {
  pw.Widget cell(String text, int col, pw.TextStyle style) => pw.Padding(
        padding: const pw.EdgeInsets.symmetric(horizontal: 3, vertical: 2),
        child: pw.Text(pdfSafe(text), style: style, textAlign: centered.contains(col) ? pw.TextAlign.center : pw.TextAlign.left),
      );
  return pw.Table(
    border: pw.TableBorder.all(width: 0.5, color: PdfColors.grey600),
    columnWidths: widths,
    defaultVerticalAlignment: pw.TableCellVerticalAlignment.middle,
    children: [
      pw.TableRow(
        decoration: const pw.BoxDecoration(color: PdfColors.grey200),
        children: [
          for (var i = 0; i < headers.length; i++)
            pw.Padding(
              padding: const pw.EdgeInsets.all(2),
              child: pw.Text(headers[i], style: _bold, textAlign: pw.TextAlign.center),
            ),
        ],
      ),
      for (final (n, r) in rows.indexed)
        pw.TableRow(
          decoration: fills?[n] == null ? null : pw.BoxDecoration(color: fills![n]),
          children: [for (var i = 0; i < r.length; i++) cell(r[i], i, _cell)],
        ),
      if (totals != null) pw.TableRow(children: [for (var i = 0; i < totals.length; i++) cell(totals[i], i, _bold)]),
    ],
  );
}

pw.Widget _sectionTitle(String text) => pw.Padding(
      padding: const pw.EdgeInsets.only(top: 10, bottom: 3),
      child: pw.Center(child: pw.Text(pdfSafe(text), style: pw.TextStyle(fontSize: 8, fontWeight: pw.FontWeight.bold))),
    );

pw.Widget _header(String title, RecordStudentInfo s, Uint8List? logo) {
  pw.Widget info(String l, String v) => pw.Padding(
        padding: const pw.EdgeInsets.only(bottom: 2),
        child: pw.Row(children: [
          pw.SizedBox(width: 55, child: pw.Text(l, style: _label)),
          pw.Expanded(child: pw.Text(pdfSafe(v), style: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold))),
        ]),
      );
  return pw.Column(
    crossAxisAlignment: pw.CrossAxisAlignment.stretch,
    children: [
      pw.Row(children: [
        if (logo != null)
          pw.Container(width: 40, height: 40, margin: const pw.EdgeInsets.only(right: 8), child: pw.Image(pw.MemoryImage(logo))),
        pw.Expanded(
          child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
            pw.Text('DON BOSCO TECHNICAL COLLEGE - CEBU', style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold)),
            pw.Text('Office of the Registrar', style: _label),
          ]),
        ),
      ]),
      pw.SizedBox(height: 6),
      pw.Center(child: pw.Text(title, style: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold))),
      pw.SizedBox(height: 8),
      pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
        pw.Expanded(child: pw.Column(children: [
          info('Name', s.name),
          info('LRN', s.lrn?.isNotEmpty == true ? s.lrn! : '-'),
        ])),
        pw.SizedBox(width: 16),
        pw.Expanded(child: pw.Column(children: [
          info('Program', [s.programCode, s.programName].whereType<String>().where((p) => p.isNotEmpty).join(' - ').ifEmpty('-')),
          info('Year level', s.yearLevel != null ? 'Year ${s.yearLevel}' : '-'),
        ])),
      ]),
    ],
  );
}

pw.Widget _signatures(List<String> roles) => pw.Padding(
      padding: const pw.EdgeInsets.only(top: 36),
      child: pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceAround,
        children: [
          for (final r in roles)
            pw.Column(children: [
              pw.Container(width: 150, height: 0.5, color: PdfColors.black),
              pw.SizedBox(height: 3),
              pw.Text(r, style: _label),
            ]),
        ],
      ),
    );

Future<Uint8List> _save(String title, RecordStudentInfo s, Uint8List? logo, List<pw.Widget> body, bool compress, DateTime printedAt) {
  final doc = pw.Document(compress: compress, title: '$title - ${pdfSafe(s.name)}');
  doc.addPage(pw.MultiPage(
    pageFormat: PdfPageFormat.letter,
    margin: const pw.EdgeInsets.all(28),
    header: (ctx) => ctx.pageNumber == 1 ? _header(title, s, logo) : pw.SizedBox(),
    footer: (ctx) => pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [
      pw.Text('Printed ${_date(printedAt)}', style: const pw.TextStyle(fontSize: 7)),
      pw.Text('Page ${ctx.pageNumber} of ${ctx.pagesCount}', style: const pw.TextStyle(fontSize: 7)),
    ]),
    build: (ctx) => body,
  ));
  return doc.save();
}

/// The curriculum checklist, one table per year and semester, laid out like DBTC's printed curriculum.
Future<Uint8List> buildEvaluationPdf(
  StudentEvaluation e, {
  required RecordStudentInfo student,
  Uint8List? logo,
  bool compress = true,
  DateTime? printedAt,
}) {
  final groups = <(int, int), List<EvaluationSubject>>{};
  for (final s in e.subjects) {
    groups.putIfAbsent((s.yearLevel, s.semester), () => []).add(s);
  }
  final body = <pw.Widget>[];
  for (final g in groups.entries) {
    final subjects = g.value;
    body.add(pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.stretch,
      children: [
        _sectionTitle(curriculumSectionTitle(g.key.$1, g.key.$2)),
        _table(
          headers: evaluationHeaders,
          rows: [for (final s in subjects) evaluationCells(s)],
          totals: evaluationTotals(subjects),
          fills: [for (final s in subjects) _evaluationFill(s)],
          widths: const {
            0: pw.FixedColumnWidth(44),
            1: pw.FlexColumnWidth(3),
            2: pw.FixedColumnWidth(30),
            3: pw.FixedColumnWidth(26),
            4: pw.FixedColumnWidth(26),
            5: pw.FlexColumnWidth(1.3),
            6: pw.FlexColumnWidth(1),
            7: pw.FixedColumnWidth(28),
            8: pw.FixedColumnWidth(56),
            9: pw.FlexColumnWidth(1.4),
          },
          centered: const {2, 3, 4, 7},
        ),
      ],
    ));
  }
  body.add(pw.Padding(
    padding: const pw.EdgeInsets.only(top: 12),
    child: pw.Row(mainAxisAlignment: pw.MainAxisAlignment.end, children: [
      pw.Text(
        'Units earned: ${_num(e.earnedUnits)} of ${_num(e.totalUnits)}    In progress: ${_num(e.inProgressUnits)}    Units left: ${_num(e.remainingUnits)}',
        style: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold),
      ),
    ]),
  ));
  body.add(pw.Padding(
    padding: const pw.EdgeInsets.only(top: 4),
    child: pw.Text('White: taken.  Light gray: in progress or not yet taken.  Dark gray: failed, dropped or withdrawn.', style: _label),
  ));
  body.add(_signatures(['Evaluated by', 'Registrar']));
  return _save('STUDENT EVALUATION', student, logo, body, compress, printedAt ?? DateTime.now());
}

/// Every grade the student earned at DBTC, one table per semester taken, with the semester GWA,
/// then subjects credited from other schools and the overall GWA.
Future<Uint8List> buildResidencyPdf(
  List<StudentGradeModel> grades, {
  required RecordStudentInfo student,
  List<CreditedSubjectModel> credits = const [],
  Uint8List? logo,
  bool compress = true,
  DateTime? printedAt,
}) {
  final rows = [...grades]
    ..sort((a, b) {
      final year = (a.schoolYear ?? '').compareTo(b.schoolYear ?? '');
      if (year != 0) return year;
      final sem = (a.semester ?? 0).compareTo(b.semester ?? 0);
      if (sem != 0) return sem;
      return (a.subjectCode ?? '').compareTo(b.subjectCode ?? '');
    });
  final terms = <String, List<StudentGradeModel>>{};
  for (final g in rows) {
    terms.putIfAbsent(g.termLabel ?? 'Unknown term', () => []).add(g);
  }

  const widths = {
    0: pw.FixedColumnWidth(50),
    1: pw.FlexColumnWidth(3),
    2: pw.FixedColumnWidth(34),
    3: pw.FixedColumnWidth(40),
    4: pw.FixedColumnWidth(40),
    5: pw.FixedColumnWidth(48),
    6: pw.FlexColumnWidth(1.4),
  };
  final body = <pw.Widget>[];
  for (final t in terms.entries) {
    // Every row of a term carries the same year; take one that knows it.
    final heading = t.value.firstWhere((g) => g.yearLevel != null, orElse: () => t.value.first);
    body.add(pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.stretch, children: [
      _sectionTitle(residencyTermTitle(heading).toUpperCase()),
      _table(
        headers: gradeHeaders,
        rows: [for (final g in t.value) gradeCells(g)],
        totals: gradeTotals(t.value),
        fills: [for (final g in t.value) _gradeFill(g)],
        widths: widths,
        centered: const {2, 3, 4},
      ),
    ]));
  }
  if (credits.isNotEmpty) {
    body.add(pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.stretch, children: [
      _sectionTitle('CREDITED FROM OTHER SCHOOLS AND CROSS-ENROLLMENT'),
      _table(
        headers: ['Course Code', 'Descriptive Title', 'Credit', 'Grade', 'School', 'School Year'],
        rows: [
          for (final c in credits)
            [
              c.subjectCode,
              c.isCrossEnrollment ? '${c.subjectTitle} (cross-enrolled)' : c.subjectTitle,
              c.isPartial ? '${_num(c.creditedUnits)} of ${_num(c.units)}' : _num(c.creditedUnits),
              c.grade ?? '',
              c.sourceSchool,
              (c.isCrossEnrollment ? c.termLabel : c.schoolYear) ?? '',
            ],
        ],
        totals: ['', '', _num(credits.fold(0.0, (s, c) => s + c.creditedUnits)), '', '', ''],
        widths: const {
          0: pw.FixedColumnWidth(50),
          1: pw.FlexColumnWidth(3),
          2: pw.FixedColumnWidth(34),
          3: pw.FixedColumnWidth(34),
          4: pw.FlexColumnWidth(2),
          5: pw.FixedColumnWidth(50),
        },
        centered: const {2, 3},
      ),
    ]));
  }
  final overall = computeGwa(rows);

  // The standing summary the Registrar reads first: what the course asks for, what has been
  // earned, the average, and whether the student is regular. It goes at the top because that is
  // the question the sheet is usually pulled to answer; the subject tables are the evidence.
  final parts = residencySummaryParts(student, overall);
  if (student.unitsRequired != null || student.unitsEarned != null || student.isRegular != null) {
    body.insert(
      0,
      pw.Container(
        margin: const pw.EdgeInsets.only(bottom: 10),
        padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        decoration: pw.BoxDecoration(border: pw.Border.all(color: PdfColors.grey500, width: .5)),
        child: pw.Wrap(spacing: 18, runSpacing: 4, children: [
          for (final part in parts)
            pw.Text(part, style: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold)),
        ]),
      ),
    );
  }

  body.add(pw.Padding(
    padding: const pw.EdgeInsets.only(top: 12),
    child: pw.Row(mainAxisAlignment: pw.MainAxisAlignment.end, children: [
      pw.Text(
        overall == null ? 'No final grades yet' : 'Overall GWA: ${averageText(overall)}  (NSTP and PE not included)',
        style: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold),
      ),
    ]),
  ));
  if (rows.isEmpty && credits.isEmpty) {
    body.insert(0, pw.Padding(padding: const pw.EdgeInsets.only(top: 12), child: pw.Text('No subjects on record yet.', style: _label)));
  }
  body.add(_signatures(['Prepared by', 'Registrar']));
  return _save('STUDENT RESIDENCY RECORD', student, logo, body, compress, printedAt ?? DateTime.now());
}

extension on String {
  String ifEmpty(String other) => isEmpty ? other : this;
}

/// What the standing summary says, as a list of parts, so the decision of what to include can
/// be read without rendering a PDF. Anything unknown is left out: a zero would read as a fact.
List<String> residencySummaryParts(RecordStudentInfo student, double? gwa) => [
      if (student.isRegular != null) 'Status: ${student.isRegular! ? 'Regular' : 'Irregular'}',
      if (student.unitsRequired != null) 'Units required: ${_num(student.unitsRequired!)}',
      if (student.unitsEarned != null) 'Credit earned: ${_num(student.unitsEarned!)}',
      if (gwa != null) 'GWA: ${averageText(gwa)}',
    ];

/// A grade sheet for one semester or one subject. [scope] is printed under the student's details,
/// e.g. "Semester: 2025-2026 (1st Sem)" or "Subject: IT 101 - Introduction to Computing".
/// A one-semester sheet ends with that semester's GWA; a one-subject sheet lists every attempt with its term.
Future<Uint8List> buildGradeSheetPdf(
  List<StudentGradeModel> grades, {
  required RecordStudentInfo student,
  required String scope,
  bool bySubject = false,
  Uint8List? logo,
  bool compress = true,
  DateTime? printedAt,
}) {
  final rows = [...grades]..sort((a, b) {
      final year = (a.schoolYear ?? '').compareTo(b.schoolYear ?? '');
      if (year != 0) return year;
      final sem = (a.semester ?? 0).compareTo(b.semester ?? 0);
      if (sem != 0) return sem;
      return (a.subjectCode ?? '').compareTo(b.subjectCode ?? '');
    });
  final body = <pw.Widget>[
    pw.Padding(
      padding: const pw.EdgeInsets.only(top: 10, bottom: 4),
      child: pw.Text(pdfSafe(scope), style: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold)),
    ),
    _table(
      headers: [if (bySubject) 'Term', ...gradeHeaders],
      rows: [
        for (final g in rows) [if (bySubject) g.termLabel ?? '', ...gradeCells(g)],
      ],
      totals: bySubject ? null : gradeTotals(rows),
      fills: [for (final g in rows) _gradeFill(g)],
      widths: {
        if (bySubject) 0: const pw.FixedColumnWidth(84),
        (bySubject ? 1 : 0): const pw.FixedColumnWidth(50),
        (bySubject ? 2 : 1): const pw.FlexColumnWidth(3),
        (bySubject ? 3 : 2): const pw.FixedColumnWidth(34),
        (bySubject ? 4 : 3): const pw.FixedColumnWidth(40),
        (bySubject ? 5 : 4): const pw.FixedColumnWidth(40),
        (bySubject ? 6 : 5): const pw.FixedColumnWidth(48),
        (bySubject ? 7 : 6): const pw.FlexColumnWidth(1.4),
      },
      centered: bySubject ? const {3, 4, 5} : const {2, 3, 4},
    ),
    if (!bySubject)
      pw.Padding(
        padding: const pw.EdgeInsets.only(top: 4),
        child: pw.Text('GWA leaves out NSTP, PE and dropped or withdrawn subjects.', style: _label),
      ),
    _signatures(['Prepared by', 'Registrar']),
  ];
  return _save('GRADE SHEET', student, logo, body, compress, printedAt ?? DateTime.now());
}

/// The Adding/Dropping form for one term: every subject added, dropped, withdrawn or re-enrolled
/// after enrollment, with the date and reason, and lines for the student and Registrar to sign.
Future<Uint8List> buildAddDropPdf(
  List<StudyLoadChangeModel> changes, {
  required RecordStudentInfo student,
  required String termLabel,
  Uint8List? logo,
  bool compress = true,
  DateTime? printedAt,
}) {
  String day(DateTime? d) => d == null ? '' : _date(d);
  final body = <pw.Widget>[
    pw.Padding(
      padding: const pw.EdgeInsets.only(top: 10, bottom: 4),
      child: pw.Text(pdfSafe('Term: $termLabel'), style: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold)),
    ),
    _table(
      headers: ['Action', 'Course Code', 'Descriptive Title', 'Section', 'Units', 'Date', 'Reason'],
      rows: [
        for (final c in changes)
          [c.kind, c.subjectCode, c.subjectTitle, c.className, _num(c.units), day(c.changedAt), c.reason ?? ''],
      ],
      widths: const {
        0: pw.FixedColumnWidth(52),
        1: pw.FixedColumnWidth(50),
        2: pw.FlexColumnWidth(2.4),
        3: pw.FixedColumnWidth(48),
        4: pw.FixedColumnWidth(30),
        5: pw.FixedColumnWidth(58),
        6: pw.FlexColumnWidth(2),
      },
      centered: const {4},
    ),
    _signatures(['Student', 'Registrar']),
  ];
  return _save('ADDING / DROPPING FORM', student, logo, body, compress, printedAt ?? DateTime.now());
}
