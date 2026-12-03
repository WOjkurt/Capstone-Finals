import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:sis_registrar_app/models/grading_models.dart';
import 'package:sis_registrar_app/models/payment_models.dart';
import 'package:sis_registrar_app/utils/csv.dart';
import 'package:sis_registrar_app/utils/payment_export.dart';
import 'package:sis_registrar_app/utils/student_export.dart';
import 'package:sis_registrar_app/utils/payment_pdf.dart';
import 'package:sis_registrar_app/utils/students_pdf.dart';

TermPaymentRow _row({
  required String name,
  PaymentStatus? status,
  String? studentId = 'ID-1',
  String? programCode = 'BSIT',
  int? yearLevel = 2,
}) =>
    TermPaymentRow(
      userId: 'u-$name',
      studentName: name,
      studentId: studentId,
      programCode: programCode,
      yearLevel: yearLevel,
      status: status,
    );

PaymentStatus _status({String? note, bool feePaid = true}) => PaymentStatus(
      paymentStatusId: 'p1',
      userId: 'u-1',
      termId: 't1',
      termLabel: '2026-2027 (1st Sem)',
      paymentForm: PaymentForms.cash,
      paymentFormLabel: 'Cash',
      plan: PaymentPlans.fullSemester,
      planLabel: 'Full semester',
      enrollmentFeePaid: feePaid,
      note: note,
      recordedByName: 'Ana Cashier',
    );

UserSearchResultModel _student({
  String lastname = 'Santos',
  String standing = 'Studying',
  String? lrn,
}) =>
    UserSearchResultModel(
      userId: 'u1',
      firstname: 'Ana',
      lastname: lastname,
      email: 'ana@dbtc-cebu.edu.ph',
      role: 5,
      programCode: 'BSIT',
      yearLevel: 2,
      studentId: '25060208',
      lrn: lrn,
      standing: standing,
    );

void main() {
  group('TermPaymentRow parsing', () {
    test('a student with nothing recorded comes back with a null status', () {
      final row = TermPaymentRow.fromJson({
        'userID': 'u1',
        'studentName': 'Cruz, Juan',
        'status': null,
      });
      expect(row.hasRecord, isFalse);
      expect(row.status, isNull);
    });

    test('a recorded row carries the status through', () {
      final row = TermPaymentRow.fromJson({
        'userID': 'u1',
        'studentName': 'Cruz, Juan',
        'programCode': 'BSME',
        'yearLevel': 3,
        'status': {
          'paymentStatusID': 'p1',
          'userID': 'u1',
          'termID': 't1',
          'planLabel': 'Installment',
          'paymentFormLabel': 'Cheque',
          'enrollmentFeePaid': true,
          'recordedByName': 'Ana Cashier',
        },
      });
      expect(row.hasRecord, isTrue);
      expect(row.status!.planLabel, 'Installment');
      expect(row.programCode, 'BSME');
      expect(row.yearLevel, 3);
    });
  });

  group('CSV safety on exported data', () {
    test('a note that starts like a formula is defused, not dropped', () {
      // A note is free text an office person typed, and the office opens every export in Excel.
      final csv = utf8.decode(buildCsv(
        const ['Student', 'Note'],
        [
          ['Cruz, Juan', '=WEBSERVICE("http://x")'],
        ],
      ));
      expect(csv, contains("'=WEBSERVICE"));
      expect(csv.contains('\n=WEBSERVICE'), isFalse);
    });

    test('a name with a comma stays one cell', () {
      final csv = utf8.decode(buildCsv(const ['Student'], [
        ['Cruz, Juan'],
      ]));
      expect(csv, contains('"Cruz, Juan"'));
    });

    test('the file starts with a BOM so Excel shows Pena correctly', () {
      final bytes = buildCsv(const ['Student'], [
        ['Peña'],
      ]);
      expect(bytes.sublist(0, 3), [0xEF, 0xBB, 0xBF]);
    });
  });

  group('what the term export says about a student with nothing recorded', () {
    test('Settled reads None, and the rest is empty rather than wrong', () {
      final row = termPaymentCsvRow(_row(name: 'Cruz, Juan'));
      final settled = row[termPaymentCsvHeaders.indexOf('Settled')];
      expect(settled, 'None');
      expect(row[termPaymentCsvHeaders.indexOf('Form of payment')], '');
      expect(row[termPaymentCsvHeaders.indexOf('Enrollment fee paid')], '');
      expect(row[termPaymentCsvHeaders.indexOf('Recorded by')], '');
    });

    test('a recorded student says what was settled, by whom', () {
      final row = termPaymentCsvRow(_row(name: 'Abad, Ana', status: _status(note: 'January')));
      expect(row[termPaymentCsvHeaders.indexOf('Settled')], 'Full semester');
      expect(row[termPaymentCsvHeaders.indexOf('Form of payment')], 'Cash');
      expect(row[termPaymentCsvHeaders.indexOf('Enrollment fee paid')], 'Yes');
      expect(row[termPaymentCsvHeaders.indexOf('Recorded by')], 'Ana Cashier');
      expect(row[termPaymentCsvHeaders.indexOf('Note')], 'January');
    });

    test('an unpaid enrollment fee says No, which is not the same as blank', () {
      final row = termPaymentCsvRow(_row(name: 'Partial', status: _status(feePaid: false)));
      expect(row[termPaymentCsvHeaders.indexOf('Enrollment fee paid')], 'No');
    });

    test('every row has one cell per column', () {
      for (final r in [_row(name: 'A'), _row(name: 'B', status: _status())]) {
        expect(termPaymentCsvRow(r).length, termPaymentCsvHeaders.length);
      }
    });
  });

  group('what the student export says', () {
    test('surname first, and standing is carried', () {
      final row = studentCsvRow(_student(lastname: 'Dela Cruz', standing: 'Graduated'));
      expect(row[studentCsvHeaders.indexOf('Student')], 'Dela Cruz, Ana');
      expect(row[studentCsvHeaders.indexOf('Standing')], 'Graduated');
      expect(row[studentCsvHeaders.indexOf('Student no.')], '25060208');
    });

    test('a missing LRN is an empty cell, not the word null', () {
      final row = studentCsvRow(_student(lrn: null));
      expect(row[studentCsvHeaders.indexOf('LRN')], '');
    });

    test('every row has one cell per column', () {
      expect(studentCsvRow(_student()).length, studentCsvHeaders.length);
    });
  });

  group('the PDFs build', () {
    // Asserting on text inside a PDF is not worth it -- the glyphs are font-subset encoded, so
    // a passing match would be luck. What is worth checking is that these produce a real
    // document, that more rows make a bigger one, and that the empty case does not throw.
    test('the term report produces a document that grows with the rows', () async {
      final small = await buildTermPaymentReportPdf(
        termLabel: '2026-2027 (1st Sem)',
        rows: [_row(name: 'One', status: _status())],
        compress: false,
      );
      final big = await buildTermPaymentReportPdf(
        termLabel: '2026-2027 (1st Sem)',
        rows: [for (var i = 0; i < 60; i++) _row(name: 'Student $i')],
        compress: false,
      );

      expect(latin1.decode(small.sublist(0, 8)), startsWith('%PDF'));
      expect(big.lengthInBytes, greaterThan(small.lengthInBytes));
    });

    test('an empty term does not throw', () async {
      final bytes = await buildTermPaymentReportPdf(
        termLabel: '2026-2027 (2nd Sem)', rows: const [], compress: false);
      expect(bytes.lengthInBytes, greaterThan(500));
    });

    test('the student list produces a document, empty or not', () async {
      final none = await buildStudentListPdf(
          students: const [], scopeNote: 'everyone', compress: false);
      final some = await buildStudentListPdf(
          students: [for (var i = 0; i < 40; i++) _student(lastname: 'S$i')],
          scopeNote: 'BSIT, year 2',
          compress: false);

      expect(latin1.decode(none.sublist(0, 8)), startsWith('%PDF'));
      expect(some.lengthInBytes, greaterThan(none.lengthInBytes));
    });
  });
}
