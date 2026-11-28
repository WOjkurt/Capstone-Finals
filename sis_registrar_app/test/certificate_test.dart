import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sis_registrar_app/models/grading_models.dart';
import 'package:sis_registrar_app/models/setup_models.dart';
import 'package:sis_registrar_app/utils/certificate_pdf.dart';
import 'package:sis_registrar_app/utils/study_load_pdf.dart' show printPdf;
import 'package:sis_registrar_app/views/widgets/record_print_dialogs.dart';

StudentGradeModel _g(String code, double units, String sy, int sem, {double? fg, int? remarks, int load = 1}) => StudentGradeModel(
    gradeId: code + sy + '$sem', subjectCode: code, subjectTitle: '$code title', units: units, finalGrade: fg, remarks: remarks,
    schoolYear: sy, semester: sem, loadStatus: load);

final _grades = [
  _g('IT 211', 3, '2026-2027', 1),
  _g('IT 212', 3, '2026-2027', 1),
  _g('NSTP 02', 3, '2026-2027', 1, load: 2),   // dropped: not counted in units
  _g('IT 111', 3, '2025-2026', 2, fg: 1.5, remarks: 1),
  _g('IT 112', 2, '2025-2026', 2, fg: 5.0, remarks: 2),
  _g('PE 102', 2, '2025-2026', 2, fg: 1.0, remarks: 1),
];

CertificateData _data(CertificateKind kind, String sy, int sem, {int? year, String purpose = ''}) => CertificateData(
      kind: kind,
      studentName: 'Juan Dela Cruz',
      studentId: '25060208',
      program: 'Bachelor of Science in Information Technology',
      yearLevel: year,
      schoolYear: sy,
      semester: sem,
      subjects: _grades.where((g) => g.schoolYear == sy && g.semester == sem).toList(),
      purpose: purpose,
      issuedOn: DateTime(2026, 11, 12),
    );

void main() {
  test('enrollment text: name, ID, year, program, term and enrolled units only', () {
    expect(
      certificateBody(_data(CertificateKind.enrollment, '2026-2027', 1, year: 2)),
      'This is to certify that JUAN DELA CRUZ, Student ID 25060208, is officially enrolled as a second year student of '
      'Bachelor of Science in Information Technology in the First Semester of School Year 2026-2027, carrying 6 units '
      'in the subjects listed below.',
    );
  });

  test('grades text has no year level for an older term; closing has the purpose and the date', () {
    final d = _data(CertificateKind.grades, '2025-2026', 2, purpose: 'Scholarship application.');
    expect(certificateBody(d),
        'This is to certify that JUAN DELA CRUZ, Student ID 25060208, a student of Bachelor of Science in Information Technology, '
        'obtained the following final grades in the Second Semester of School Year 2025-2026.');
    expect(certificateClosing(d),
        'This certification is issued upon the request of the above-named student for Scholarship application. '
        'Issued this 12th day of November 2026 at Don Bosco Technical College - Cebu, Cebu City, Philippines.');
    expect(issuedDay(DateTime(2026, 3, 1)), '1st day of March 2026');
    expect(issuedDay(DateTime(2026, 3, 13)), '13th day of March 2026');
    expect(issuedDay(DateTime(2026, 3, 22)), '22nd day of March 2026');
  });

  test('both certificates build a PDF', () async {
    for (final d in [_data(CertificateKind.enrollment, '2026-2027', 1, year: 2), _data(CertificateKind.grades, '2025-2026', 2)]) {
      final bytes = await buildCertificatePdf(d, compress: false);
      expect(String.fromCharCodes(bytes.take(5)), '%PDF-');
    }
  });

  testWidgets('dialog: newest term first with the year level; older term without; prints the chosen certificate', (tester) async {
    tester.view.physicalSize = const Size(1200, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.resetPhysicalSize());
    final printed = <String>[];
    final original = printPdf;
    printPdf = (Uint8List bytes, String name) async => printed.add(name);
    addTearDown(() => printPdf = original);

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: CertificateDialog(
          kind: CertificateKind.enrollment,
          grades: _grades,
          studentName: 'Juan Dela Cruz',
          studentId: '25060208',
          programCode: 'BSIT',
          yearLevel: 2,
          loadPrograms: () async => const [
            AcademicProgramModel(programId: 1, programCode: 'BSIT', programName: 'Bachelor of Science in Information Technology')
          ],
        ),
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.textContaining('a second year student of Bachelor of Science in Information Technology in the First Semester'),
        findsOneWidget);
    expect(find.textContaining('carrying 6 units'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('certificate_kind')).last);
    await tester.tap(find.text('Grades'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('certificate_term')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('2025-2026 (Second Semester)').last);
    await tester.pumpAndSettle();
    expect(find.textContaining('a student of Bachelor of Science'), findsOneWidget);   // older term: no year level

    await tester.tap(find.byKey(const ValueKey('certificate_print')));
    await tester.pumpAndSettle();
    expect(printed, ['Certificate_of_Grades_Juan_Dela_Cruz.pdf']);
  });

  // ── Certificate of Good Moral Character ──────────────────────────────────
  //
  // Follows the format the Registrar supplied: a bonafide-student line naming the school year,
  // the conduct sentence, and "issued upon the request of the interested party". It carries no
  // subject table and names no semester, because conduct is not a thing one term at a time.

  test('good moral text: bonafide student, the school year, and no term', () {
    final text = certificateBody(_data(CertificateKind.goodMoral, '2026-2027', 1, year: 2));
    expect(
      text,
      'This is to certify that JUAN DELA CRUZ, Student ID 25060208, is a bonafide second year student of '
      'Bachelor of Science in Information Technology in this school, SY 2026-2027.',
    );
    expect(text, isNot(contains('Semester')));
    expect(text, isNot(contains('units')));
    expect(text, isNot(contains('bonafide a ')));   // asWhat brings its own article

    // A student with no year level on record still reads properly.
    expect(certificateBody(_data(CertificateKind.goodMoral, '2026-2027', 1)),
        contains('is a bonafide student of Bachelor of Science in Information Technology in this school'));
  });

  test('the conduct sentence appears only on a good moral certificate', () {
    expect(
      certificateConductClause(_data(CertificateKind.goodMoral, '2026-2027', 1, year: 2)),
      'This further certifies that he/she is of good moral character, having not been subjected to any '
      'disciplinary action while a student in this school.',
    );
    expect(certificateConductClause(_data(CertificateKind.enrollment, '2026-2027', 1)), isNull);
    expect(certificateConductClause(_data(CertificateKind.grades, '2026-2027', 1)), isNull);
  });

  test('good moral closing: the interested party, and a legal purpose when none is given', () {
    expect(
      certificateClosing(_data(CertificateKind.goodMoral, '2026-2027', 1)),
      'Issued upon the request of the interested party for whatever legal purpose it may serve him/her. '
      'Given this 12th day of November 2026 at Don Bosco Technical College - Cebu, Cebu City, Philippines.',
    );
    expect(
      certificateClosing(_data(CertificateKind.goodMoral, '2026-2027', 1, purpose: 'employment')),
      startsWith('Issued upon the request of the interested party for employment.'),
    );
  });

  test('good moral carries no subject table', () async {
    final d = _data(CertificateKind.goodMoral, '2026-2027', 1, year: 2);
    expect(d.listsSubjects, isFalse);
    expect(d.title, 'CERTIFICATE OF GOOD MORAL CHARACTER');
    final bytes = await buildCertificatePdf(d, compress: false);
    expect(String.fromCharCodes(bytes.take(5)), '%PDF-');
  });

  testWidgets('dialog: good moral picks a school year, not a term, and prints', (tester) async {
    tester.view.physicalSize = const Size(1200, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.resetPhysicalSize());
    final printed = <String>[];
    final original = printPdf;
    printPdf = (Uint8List bytes, String name) async => printed.add(name);
    addTearDown(() => printPdf = original);

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: CertificateDialog(
          kind: CertificateKind.goodMoral,
          grades: _grades,
          studentName: 'Juan Dela Cruz',
          studentId: '25060208',
          programCode: 'BSIT',
          yearLevel: 2,
          loadPrograms: () async => const [
            AcademicProgramModel(programId: 1, programCode: 'BSIT', programName: 'Bachelor of Science in Information Technology')
          ],
        ),
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('certificate_school_year')), findsOneWidget);
    expect(find.byKey(const ValueKey('certificate_term')), findsNothing);
    expect(find.textContaining('is a bonafide'), findsOneWidget);
    expect(find.textContaining('having not been subjected'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('certificate_print')));
    await tester.pumpAndSettle();
    expect(printed, ['Certificate_of_Good_Moral_Character_Juan_Dela_Cruz.pdf']);
  });

  /// A first year with nothing on record is exactly who turns up asking for one, and the old
  /// dialog would have had no term to offer and printed nothing at all.
  testWidgets('dialog: a student with no subjects can still be given a good moral certificate', (tester) async {
    tester.view.physicalSize = const Size(1200, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.resetPhysicalSize());
    final printed = <String>[];
    final original = printPdf;
    printPdf = (Uint8List bytes, String name) async => printed.add(name);
    addTearDown(() => printPdf = original);

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: CertificateDialog(
          kind: CertificateKind.goodMoral,
          grades: const [],
          studentName: 'Juan Dela Cruz',
          programCode: 'BSIT',
          yearLevel: 1,
          loadPrograms: () async => const [
            AcademicProgramModel(programId: 1, programCode: 'BSIT', programName: 'Bachelor of Science in Information Technology')
          ],
        ),
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('This student has no subjects on record yet.'), findsNothing);
    expect(find.textContaining('is a bonafide'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('certificate_print')));
    await tester.pumpAndSettle();
    expect(printed, hasLength(1));
  });

  // ── Honorable Dismissal ──────────────────────────────────────────────────
  //
  // The document a student needs to LEAVE: addressed to the school receiving them, saying how
  // long they were here and that this school has no further claim on them. "Honorable" is the
  // substance of it -- the departure is not a dismissal for cause.

  CertificateData dismissal({String? to = 'University of San Carlos', String purpose = ''}) => CertificateData(
        kind: CertificateKind.honorableDismissal,
        studentName: 'Juan Dela Cruz',
        studentId: '25060208',
        program: 'Bachelor of Science in Information Technology',
        yearLevel: 2,
        schoolYear: '2026-2027',
        semester: 1,
        attendedFrom: '2025-2026 (1st Sem)',
        attendedTo: '2026-2027 (1st Sem)',
        leftOn: DateTime(2026, 10, 15),
        transferringTo: to,
        purpose: purpose,
        issuedOn: DateTime(2026, 11, 12),
      );

  test('dismissal text: the span attended and the day it takes effect', () {
    expect(
      certificateBody(dismissal()),
      'This is to certify that JUAN DELA CRUZ, Student ID 25060208, was a bonafide second year '
      'student of Bachelor of Science in Information Technology of this school from 2025-2026 (1st Sem) '
      'to 2026-2027 (1st Sem), and is hereby granted HONORABLE DISMISSAL effective October 15, 2026.',
    );
    // The article trap that the good moral certificate already fell into once.
    expect(certificateBody(dismissal()), isNot(contains('bonafide a ')));
  });

  test('dismissal says they left in good standing, and where they are going', () {
    final clause = certificateConductClause(dismissal())!;
    expect(clause, contains('left this school in good standing'));
    expect(clause, contains('no pending disciplinary case'));
    expect(clause, contains('cleared of all accountabilities'));
    expect(clause, contains('transferring to University of San Carlos'));
  });

  test('with no receiving school named, the clause simply stops', () {
    final clause = certificateConductClause(dismissal(to: null))!;
    expect(clause, contains('cleared of all accountabilities with the school.'));
    expect(clause, isNot(contains('transferring to')));
  });

  test('dismissal is issued for transfer purposes unless another purpose is given', () {
    expect(certificateClosing(dismissal()), startsWith('Issued upon the request of the above-named student for transfer purposes.'));
    expect(certificateClosing(dismissal(purpose: 'employment')),
        startsWith('Issued upon the request of the above-named student for employment.'));
  });

  test('dismissal carries no subject table and builds a PDF', () async {
    final d = dismissal();
    expect(d.listsSubjects, isFalse);
    expect(d.title, 'HONORABLE DISMISSAL');
    final bytes = await buildCertificatePdf(d, compress: false);
    expect(String.fromCharCodes(bytes.take(5)), '%PDF-');
  });
}
