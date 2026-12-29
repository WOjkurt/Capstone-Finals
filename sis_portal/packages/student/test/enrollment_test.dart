import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sis_student_app/models/reenrollment_models.dart';
import 'package:sis_student_app/repositories/reenrollment_repository.dart';
import 'package:sis_student_app/services/auth_service.dart';
import 'package:sis_student_app/theme/app_theme.dart';
import 'package:sis_student_app/views/enrollment_view.dart';
import 'package:sis_student_app/views/widgets/enrollment_fields.dart';
import 'package:sis_student_app/views/widgets/idle_sign_out.dart';

import 'enrollment_helpers.dart';

class FakeAuthService implements AuthService {
  @override
  Future<Map<String, String>> getAuthHeaders() async => {'Authorization': 'Bearer t'};
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Map<String, dynamic> readyStatus() => {
      'state': 'Ready',
      'reasons': <String>[],
      'termId': 't2',
      'termLabel': '2026-2027 · 2nd Semester',
      'opensOn': '2026-11-17',
      'closesOn': '2026-11-28',
      'programCode': 'BSIT',
      'programName': 'BS Information Technology',
      'currentYearLevel': 2,
      'yearLevelChoices': [2, 3],
      'lockedFields': ['FirstName', 'MiddleName', 'LastName', 'Suffix', 'DateOfBirth', 'PlaceOfBirth', 'Sex', 'LRN'],
      'filledFromTerm': '2026-2027 · 1st Semester',
      'form': {
        'firstName': 'Juan', 'middleName': 'Santos', 'lastName': 'Dela Cruz', 'suffix': 'N/A',
        'dateOfBirth': '2006-03-14', 'placeOfBirth': 'Cebu City', 'sex': 'Male', 'civilStatus': 'Single',
        'nationality': 'Filipino', 'religion': 'Roman Catholic', 'mobileNumber': '09171111111',
        'barangay': 'Pardo', 'cityMunicipality': 'Cebu City', 'cityOfMunicipality': 'Cebu City',
        'province': 'Cebu', 'zipCode': '6000', 'lrn': '123456789012', 'yearLevel': 2,
        'lastSchoolAttended': 'Abellana NHS', 'schoolAddress': 'Cebu City', 'previousCollege': 'N/A',
        'previousCourse': 'N/A', 'yearGraduated': '2025-03-01',
      },
      'contacts': [
        {'firstName': 'Pedro', 'lastName': 'Dela Cruz', 'relationType': 1, 'contactNo': '09170000001'},
        {'firstName': 'Maria', 'lastName': 'Dela Cruz', 'relationType': 2, 'contactNo': '09170000002'},
      ],
    };

void main() {
  test('locked field names match the form keys', () {
    final s = ReenrollmentStatus.fromJson({'state': 'Ready', 'lockedFields': ['FirstName', 'LRN', 'PreviousStudentID']});
    expect(s.lockedFields, {'firstName', 'lrn', 'previousStudentID'});
  });

  late List<http.Request> requests;
  late List<Map<String, dynamic>> answers;

  Future<void> pump(WidgetTester tester, List<Map<String, dynamic>> statuses, {double width = 1280}) async {
    requests = [];
    answers = List.of(statuses);
    tester.view.physicalSize = Size(width, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await http.runWithClient(() async {
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.lightTheme,
        home: EnrollmentView(repository: ReenrollmentRepository(FakeAuthService())),
      ));
      await tester.pumpAndSettle();
    }, () => MockClient((req) async {
          requests.add(req);
          if (req.method == 'POST') {
            return http.Response(jsonEncode({'message': 'Your enrollment for 2026-2027 · 2nd Semester was sent to the Registrar.'}), 200);
          }
          final next = answers.length > 1 ? answers.removeAt(0) : answers.first;
          return http.Response(jsonEncode(next), 200);
        }));
  }

  Future<void> act(WidgetTester tester, Future<void> Function() action) async {
    await http.runWithClient(() async {
      await action();
      await tester.pumpAndSettle();
    }, () => MockClient((req) async {
          requests.add(req);
          if (req.method == 'POST') {
            return http.Response(jsonEncode({'message': 'Your enrollment for 2026-2027 · 2nd Semester was sent to the Registrar.'}), 200);
          }
          final next = answers.length > 1 ? answers.removeAt(0) : answers.first;
          return http.Response(jsonEncode(next), 200);
        }));
  }

  testWidgets('closed', (tester) async {
    await pump(tester, [{'state': 'Closed'}]);
    expect(find.byKey(const ValueKey('enrollment_closed')), findsOneWidget);
  });

  testWidgets('on hold shows the reasons', (tester) async {
    await pump(tester, [
      {
        'state': 'OnHold', 'termLabel': '2026-2027 · 2nd Semester', 'closesOn': '2026-11-28',
        'reasons': ['You are not yet cleared for 2026-2027 · 1st Semester.', 'You have a hold: Unpaid balance.', 'Please see the Registrar.'],
      }
    ]);
    expect(find.byKey(const ValueKey('enrollment_on_hold')), findsOneWidget);
    expect(find.text('You have a hold: Unpaid balance.'), findsOneWidget);
    expect(find.textContaining('closes on Nov 28, 2026'), findsOneWidget);
    expect(find.byKey(const ValueKey('start_enrollment_button')), findsNothing);
  });

  testWidgets('submitted shows where it is', (tester) async {
    await pump(tester, [
      {'state': 'Submitted', 'termLabel': '2026-2027 · 2nd Semester', 'submittedAt': '2026-11-20T07:00:00Z', 'applicationStatus': 'Pending'}
    ]);
    expect(find.text('Waiting for the Registrar'), findsOneWidget);
    expect(find.textContaining('Sent on Nov 20, 2026'), findsOneWidget);
  });

  testWidgets('E5: a confirmed enrollment reads Enrolled, not Waiting for the Registrar', (tester) async {
    await pump(tester, [
      {'state': 'Submitted', 'termLabel': '2026-2027 · 2nd Semester', 'submittedAt': '2026-11-20T07:00:00Z', 'applicationStatus': 'Confirmed'}
    ]);
    expect(find.text('Enrolled'), findsOneWidget);
    expect(find.text('Waiting for the Registrar'), findsNothing);
  });

  testWidgets('R8: after a rejection the open banner says it was not accepted, and why', (tester) async {
    await pump(tester, [
      {...readyStatus(), 'lastOutcome': 'Rejected', 'lastOutcomeReason': 'Wrong year level', 'lastOutcomeAt': '2026-11-21T02:00:00Z'}
    ]);
    expect(find.byKey(const ValueKey('enrollment_open_banner')), findsOneWidget);
    expect(find.text('The enrollment you sent was not accepted on Nov 21, 2026: Wrong year level. Correct it and send it again.'),
        findsOneWidget);
  });

  testWidgets('A10: after a withdrawal the student is told, and can enroll again', (tester) async {
    await pump(tester, [
      {...readyStatus(), 'lastOutcome': 'Withdrawn', 'lastOutcomeReason': 'Family emergency'}
    ]);
    expect(find.text('Your enrollment was withdrawn: Family emergency. You can enroll again.'), findsOneWidget);
    expect(find.byKey(const ValueKey('start_enrollment_button')), findsOneWidget);
  });

  Finder stepTitle(String text) =>
      find.byWidgetPredicate((w) => w is Text && w.key == const ValueKey('step_title') && w.data == text);

  Future<void> next(WidgetTester tester) async {
    await tester.tap(find.byKey(const ValueKey('next_button')));
    await settleStep(tester);
  }

  testWidgets('five steps: locked fields, checks per step, the review and sending', (tester) async {
    final status = readyStatus();
    await pump(tester, [
      status,
      {'state': 'Submitted', 'termLabel': '2026-2027 · 2nd Semester', 'submittedAt': '2026-11-20T07:00:00Z', 'applicationStatus': 'Pending'},
    ]);
    expect(find.text('Enrollment for 2026-2027 · 2nd Semester is open'), findsOneWidget);
    expect(find.textContaining('until Nov 28, 2026'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('start_enrollment_button')));
    await tester.pumpAndSettle();

    // Step 1: name and LRN are shown but cannot be typed in.
    expect(stepTitle('Step 1 of 5 · Personal information'), findsOneWidget);
    expect(find.byKey(const ValueKey('back_button')), findsNothing);
    expect(find.descendant(of: find.byKey(const ValueKey('f:firstName')), matching: find.text('Juan')), findsOneWidget);
    expect(find.descendant(of: find.byKey(const ValueKey('f:firstName')), matching: find.byType(EditableText)), findsNothing);
    expect(find.descendant(of: find.byKey(const ValueKey('f:lrn')), matching: find.byType(EditableText)), findsNothing);
    expect(find.text('Mar 14, 2006'), findsOneWidget);
    await next(tester);

    // Step 2: a bad mobile number stops Next on this step.
    expect(stepTitle('Step 2 of 5 · Contact and address'), findsOneWidget);
    expect(find.byKey(const ValueKey('f:provBarangay')), findsNothing); // folded away until asked for
    await tester.enterText(find.byKey(const ValueKey('f:mobileNumber')), '0918');
    await next(tester);
    expect(find.text('11 digits starting with 09, e.g. 09171234567'), findsOneWidget);
    expect(stepTitle('Step 2 of 5 · Contact and address'), findsOneWidget);
    expect(find.byKey(const ValueKey('step_error')), findsOneWidget);

    await tester.enterText(find.byKey(const ValueKey('f:mobileNumber')), '09189999999');
    await pickFrom(tester, 'f:cityMunicipality', 'Talisay City');
    await pickFrom(tester, 'f:barangay', 'Tabunoc');
    await tester.tap(find.byKey(const ValueKey('add_provincial_address')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('f:provBarangay')), findsOneWidget);
    await next(tester);

    // Step 3: one card per parent; Edit opens the fields.
    expect(stepTitle('Step 3 of 5 · Parents and guardian'), findsOneWidget);
    expect(find.byKey(const ValueKey('contact_card_1')), findsOneWidget);
    expect(find.byKey(const ValueKey('c1:contactNo')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('edit_contact_1')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('c1:contactNo')), '09170000099');
    await tester.pumpAndSettle();
    expect(find.textContaining('changed'), findsWidgets);
    await next(tester);

    expect(stepTitle('Step 4 of 5 · Schooling and family'), findsOneWidget);
    await next(tester);

    // Step 5: the review lists the changes; a change jumps back to its step.
    expect(stepTitle('Step 5 of 5 · Review and send'), findsOneWidget);
    for (final label in ['Mobile number', 'City / municipality', 'Father']) {
      expect(find.byKey(ValueKey('change_$label')), findsOneWidget);
    }
    expect(tester.widget<FilledButton>(find.byKey(const ValueKey('send_enrollment_button'))).onPressed, isNull);

    await tester.tap(find.byKey(const ValueKey('change_Father')));
    await settleStep(tester);
    expect(stepTitle('Step 3 of 5 · Parents and guardian'), findsOneWidget);
    await next(tester);
    await next(tester);

    await tester.tap(find.byKey(const ValueKey('confirm_checkbox')));
    await tester.pumpAndSettle();
    await act(tester, () => tester.tap(find.byKey(const ValueKey('send_enrollment_button'))));

    final post = requests.singleWhere((r) => r.method == 'POST');
    final body = jsonDecode(post.body) as Map<String, dynamic>;
    expect(body['termId'], 't2');
    expect(body['yearLevel'], 2);
    expect(body['confirmed'], true);
    expect(body['form']['mobileNumber'], '09189999999');
    expect(body['form']['cityMunicipality'], 'Talisay City');
    expect((body['form'] as Map).containsKey('cityOfMunicipality'), isFalse);
    expect(body['form']['firstName'], 'Juan');
    expect((body['contacts'] as List).first['contactNo'], '09170000099');
    expect(body.keys, isNot(contains('userId')));

    expect(find.byKey(const ValueKey('enrollment_submitted')), findsOneWidget);
  });

  testWidgets('a mistake in a folded parent card opens it on Next', (tester) async {
    final status = readyStatus();
    (status['contacts'] as List).first['contactNo'] = '0917';
    await pump(tester, [status]);
    await tester.tap(find.byKey(const ValueKey('start_enrollment_button')));
    await tester.pumpAndSettle();
    await next(tester);
    await next(tester);
    expect(find.byKey(const ValueKey('c1:contactNo')), findsNothing);
    await next(tester);
    expect(stepTitle('Step 3 of 5 · Parents and guardian'), findsOneWidget);
    expect(find.byKey(const ValueKey('c1:contactNo')), findsOneWidget);
    expect(find.text('Mobile like 09171234567 or landline like 0322531234'), findsOneWidget);
  });

  testWidgets('a provincial address on file is shown without asking', (tester) async {
    final status = readyStatus();
    (status['form'] as Map)['provBarangay'] = 'Poblacion';
    await pump(tester, [status]);
    await tester.tap(find.byKey(const ValueKey('start_enrollment_button')));
    await tester.pumpAndSettle();
    await next(tester);
    expect(find.byKey(const ValueKey('f:provBarangay')), findsOneWidget);
    expect(find.byKey(const ValueKey('add_provincial_address')), findsNothing);
  });

  testWidgets('cancel with changes asks first, then goes back to the start', (tester) async {
    await pump(tester, [readyStatus()]);
    await tester.tap(find.byKey(const ValueKey('start_enrollment_button')));
    await tester.pumpAndSettle();
    await pickTyped(tester, 'f:religion', 'Christian');
    await tester.pumpAndSettle();
    // The reload after leaving belongs to the Cancel tap, so both run with the fake API.
    await act(tester, () async {
      await tester.tap(find.byKey(const ValueKey('cancel_enrollment_button')));
      await tester.pumpAndSettle();
      expect(find.text('Leave without sending?'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('confirm_leave_button')));
    });
    expect(find.byKey(const ValueKey('enrollment_open_banner')), findsOneWidget);
    expect(requests.where((r) => r.method == 'POST'), isEmpty);
  });

  for (final width in [320.0, 412.0]) {
    testWidgets('phone ($width): every step fits', (tester) async {
      await pump(tester, [readyStatus()], width: width);
      await tester.tap(find.byKey(const ValueKey('start_enrollment_button')));
      await tester.pumpAndSettle();
      // Locked fields are one short card on a phone, not a box each.
      expect(find.byKey(const ValueKey('locked_card')), findsOneWidget);
      expect(find.byKey(const ValueKey('f:firstName')), findsNothing);
      expect(find.descendant(of: find.byKey(const ValueKey('locked:dateOfBirth')), matching: find.text('Mar 14, 2006')), findsOneWidget);
      for (var i = 0; i < 4; i++) {
        if (i == 2) {
          await tester.tap(find.byKey(const ValueKey('edit_contact_1')));
          await tester.pumpAndSettle();
        }
        await next(tester);
      }
      expect(stepTitle('Step 5 of 5 · Review and send'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('laptop keeps the locked fields as boxes in the grid', (tester) async {
    await pump(tester, [readyStatus()]);
    await tester.tap(find.byKey(const ValueKey('start_enrollment_button')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('locked_card')), findsNothing);
    expect(find.byKey(const ValueKey('f:firstName')), findsOneWidget);
  });

  testWidgets('idle sign-out after the time with no activity; a tap starts the wait again', (tester) async {
    var signedOut = 0;
    await tester.pumpWidget(MaterialApp(
      home: IdleSignOut(
        timeout: const Duration(seconds: 10),
        checkEvery: const Duration(seconds: 1),
        onTimeout: () => signedOut++,
        child: const Scaffold(body: SizedBox.expand()),
      ),
    ));
    await tester.pump(const Duration(seconds: 8));
    await tester.tapAt(const Offset(50, 50));
    await tester.pump(const Duration(seconds: 8));
    expect(signedOut, 0);
    await tester.pump(const Duration(seconds: 3));
    expect(signedOut, 1);
  });

  /// A student the office holds no parent or guardian for must be able to supply one.
  ///
  /// Every one of the 279 imported students is in this position: the spreadsheets the records
  /// came from had no parent columns at all. The form used to draw a card only for a contact it
  /// already had, so for them it drew none and said "No parent or guardian on file. Please tell
  /// the Registrar." -- a dead end on the only screen that could have collected it, and the
  /// system has no emergency contact for anybody as a result.
  Map<String, dynamic> firstFormStatus() {
    final status = readyStatus();
    status['contacts'] = <Map<String, dynamic>>[];
    status['isFirstForm'] = true;
    status['filledFromTerm'] = null;
    return status;
  }

  Future<void> toContacts(WidgetTester tester) async {
    await tester.tap(find.byKey(const ValueKey('start_enrollment_button')));
    await tester.pumpAndSettle();
    await next(tester);
    await next(tester);
    expect(stepTitle('Step 3 of 5 · Parents and guardian'), findsOneWidget);
  }

  testWidgets('with no parent on file every relation still gets a card to fill', (tester) async {
    await pump(tester, [firstFormStatus()]);
    await toContacts(tester);

    for (final type in [1, 2, 3]) {
      expect(find.byKey(ValueKey('contact_card_$type')), findsOneWidget);
      expect(find.byKey(ValueKey('edit_contact_$type')), findsOneWidget);
    }
    expect(find.text('Not given'), findsNWidgets(3));
    expect(find.text('Add'), findsNWidgets(3));
    expect(find.textContaining('Please tell the Registrar'), findsNothing);
    expect(find.textContaining('You can continue without this'), findsOneWidget);
  });

  testWidgets('a student who gives nobody to contact may still go on', (tester) async {
    // Asked for, not demanded (Kurt, 2026-12-05). The office has no contacts for any imported
    // student and this form is the only way any arrive, so a student stopped at this step
    // costs more than one who skips it.
    await pump(tester, [firstFormStatus()]);
    await toContacts(tester);

    await next(tester);

    expect(stepTitle('Step 3 of 5 · Parents and guardian'), findsNothing);
    expect(find.textContaining('at least one parent or guardian'), findsNothing);
  });

  testWidgets('an empty card asks for nothing until it is typed in', (tester) async {
    await pump(tester, [firstFormStatus()]);
    await toContacts(tester);

    // Opening a card the student does not intend to fill must not demand a name.
    await tester.tap(find.byKey(const ValueKey('edit_contact_3')));
    await tester.pumpAndSettle();
    expect(find.textContaining('is required'), findsNothing);

    // One character in, the name and number are required.
    await tester.enterText(find.byKey(const ValueKey('c3:occupation')), 'Teacher');
    await tester.pumpAndSettle();
    await next(tester);
    expect(stepTitle('Step 3 of 5 · Parents and guardian'), findsOneWidget);
    expect(find.text('Last name is required'), findsOneWidget);
    expect(find.text('Contact number is required'), findsOneWidget);
  });

  testWidgets('only the parents actually given are sent', (tester) async {
    await pump(tester, [
      firstFormStatus(),
      {'state': 'Submitted', 'termLabel': '2026-2027 · 2nd Semester', 'submittedAt': '2026-11-20T07:00:00Z', 'applicationStatus': 'Pending'},
    ]);
    await toContacts(tester);

    await tester.tap(find.byKey(const ValueKey('edit_contact_2')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('c2:firstName')), 'Maria');
    await tester.enterText(find.byKey(const ValueKey('c2:lastName')), 'Dela Cruz');
    await tester.enterText(find.byKey(const ValueKey('c2:contactNo')), '09170000002');
    await tester.pumpAndSettle();

    await next(tester);
    expect(stepTitle('Step 4 of 5 · Schooling and family'), findsOneWidget);
    await next(tester);
    await tester.tap(find.byKey(const ValueKey('confirm_checkbox')));
    await tester.pumpAndSettle();
    await act(tester, () => tester.tap(find.byKey(const ValueKey('send_enrollment_button'))));

    final post = requests.singleWhere((r) => r.method == 'POST');
    final contacts = (jsonDecode(post.body) as Map<String, dynamic>)['contacts'] as List;

    // The father and guardian cards were left blank: the API rejects a contact with no name.
    expect(contacts, hasLength(1));
    expect(contacts.single['relationType'], 2);
    expect(contacts.single['firstName'], 'Maria');
    expect(contacts.single['contactNo'], '09170000002');
  });

  // R2 (batch 3): typing another person over a guardian on file sent the new person with the old
  // one's birthday, Messenger, relationship and "lives with", none of which this page shows.
  testWidgets('a guardian typed over with another person loses the old one\'s hidden details', (tester) async {
    final status = readyStatus();
    (status['contacts'] as List).add({
      'firstName': 'Rosa', 'lastName': 'Reyes', 'relationType': 3, 'contactNo': '09170000003',
      'dateOfBirth': '1970-05-05', 'facebookAccount': 'rosa.reyes', 'guardianRelationshipDescription': 'Aunt',
      'livingWithGuardian': true,
    });
    // The father keeps his details: only his number changes.
    (status['contacts'] as List).first['dateOfBirth'] = '1968-01-01';
    await pump(tester, [
      status,
      {'state': 'Submitted', 'termLabel': '2026-2027 · 2nd Semester', 'submittedAt': '2026-11-20T07:00:00Z', 'applicationStatus': 'Pending'},
    ]);
    await toContacts(tester);

    for (final type in [1, 3]) {
      if (find.byKey(ValueKey('c$type:firstName')).evaluate().isEmpty) {
        await tester.tap(find.byKey(ValueKey('edit_contact_$type')));
        await tester.pumpAndSettle();
      }
    }
    await tester.enterText(find.byKey(const ValueKey('c3:firstName')), 'Pedro');
    await tester.enterText(find.byKey(const ValueKey('c3:lastName')), 'Santos');
    await tester.enterText(find.byKey(const ValueKey('c1:contactNo')), '09170000011');
    await tester.pumpAndSettle();

    await next(tester);
    await next(tester);
    await tester.tap(find.byKey(const ValueKey('confirm_checkbox')));
    await tester.pumpAndSettle();
    await act(tester, () => tester.tap(find.byKey(const ValueKey('send_enrollment_button'))));

    final post = requests.singleWhere((r) => r.method == 'POST');
    final contacts = {
      for (final c in (jsonDecode(post.body) as Map<String, dynamic>)['contacts'] as List)
        (c as Map<String, dynamic>)['relationType']: c,
    };
    final guardian = contacts[3]!;
    expect(guardian['firstName'], 'Pedro');
    expect(guardian['contactNo'], '09170000003');
    for (final key in ['dateOfBirth', 'facebookAccount', 'guardianRelationshipDescription', 'livingWithGuardian']) {
      expect(guardian.containsKey(key), isFalse, reason: key);
    }
    expect(contacts[1]!['dateOfBirth'], '1968-01-01');
    expect(contacts[1]!['contactNo'], '09170000011');
  });

  /// Kurt, 2026-12-11: family status was a box to type in, and parents had no middle name.
  testWidgets('a parent\'s middle name and the family status from a list are sent', (tester) async {
    await pump(tester, [
      firstFormStatus(),
      {'state': 'Submitted', 'termLabel': '2026-2027 · 2nd Semester', 'submittedAt': '2026-11-20T07:00:00Z', 'applicationStatus': 'Pending'},
    ]);
    await toContacts(tester);

    await tester.tap(find.byKey(const ValueKey('edit_contact_2')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('c2:firstName')), 'Maria');
    await tester.enterText(find.byKey(const ValueKey('c2:middleName')), 'Santos');
    await tester.enterText(find.byKey(const ValueKey('c2:lastName')), 'Dela Cruz');
    await tester.enterText(find.byKey(const ValueKey('c2:contactNo')), '09170000002');
    await tester.pumpAndSettle();
    expect(find.text('Maria Santos Dela Cruz'), findsOneWidget, reason: 'the card shows the full name');

    await next(tester);
    final status = find.byKey(const ValueKey('f:familyStatus'));
    expect(find.descendant(of: status, matching: find.byType(TextField)), findsNothing, reason: 'a list, not a box to type in');
    await tester.ensureVisible(status);
    await tester.tap(status);
    await tester.pumpAndSettle();
    for (final choice in familyStatusChoices) {
      expect(find.text(choice), findsWidgets, reason: choice);
    }
    await tester.tap(find.text('Mother is living abroad').last);
    await tester.pumpAndSettle();

    await next(tester);
    await tester.tap(find.byKey(const ValueKey('confirm_checkbox')));
    await tester.pumpAndSettle();
    await act(tester, () => tester.tap(find.byKey(const ValueKey('send_enrollment_button'))));

    final body = jsonDecode(requests.singleWhere((r) => r.method == 'POST').body) as Map<String, dynamic>;
    expect((body['contacts'] as List).single['middleName'], 'Santos');
    expect(body['form']['familyStatus'], 'Mother is living abroad');
  });

  testWidgets('a family status typed in before the list existed is kept, not lost', (tester) async {
    final status = firstFormStatus();
    (status['form'] as Map<String, dynamic>)['familyStatus'] = 'Living with grandparents';
    await pump(tester, [status]);
    await toContacts(tester);
    await next(tester);
    expect(find.descendant(of: find.byKey(const ValueKey('f:familyStatus')), matching: find.text('Living with grandparents')),
        findsOneWidget);
  });

  testWidgets('phone (320): the longest family status fits', (tester) async {
    final status = firstFormStatus();
    (status['form'] as Map<String, dynamic>)['familyStatus'] = 'Both parents are present / living together';
    await pump(tester, [status], width: 320);
    await toContacts(tester);
    await next(tester);
    expect(find.text('Both parents are present / living together'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  /// Schooling before DBTC was never drawn on this screen at all.
  ///
  /// Every one of those fields is in LockedFields, so for a returning student they are the
  /// Registrar's and only displayed. A student with no form on file has none of them on record,
  /// nothing locks -- and with no card there was no way to supply them, so they would have
  /// stayed empty forever. The API refusing an empty LastSchoolAttended on top of that made the
  /// first form impossible to send: "The LastSchoolAttended field is required", over a box that
  /// was not on the screen.
  testWidgets('a first form can give the schooling the office has none of', (tester) async {
    final status = firstFormStatus();
    for (final key in ['lastSchoolAttended', 'schoolAddress', 'previousCollege', 'previousCourse']) {
      (status['form'] as Map)[key] = '';
    }
    status['lockedFields'] = ['FirstName', 'LastName'];
    await pump(tester, [
      status,
      {'state': 'Submitted', 'termLabel': '2026-2027 · 2nd Semester', 'submittedAt': '2026-11-20T07:00:00Z', 'applicationStatus': 'Pending'},
    ]);
    await toContacts(tester);

    await tester.tap(find.byKey(const ValueKey('edit_contact_2')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('c2:firstName')), 'Maria');
    await tester.enterText(find.byKey(const ValueKey('c2:lastName')), 'Dela Cruz');
    await tester.enterText(find.byKey(const ValueKey('c2:contactNo')), '09170000002');
    await tester.pumpAndSettle();
    await next(tester);

    expect(stepTitle('Step 4 of 5 · Schooling and family'), findsOneWidget);
    expect(find.textContaining('We have none of this on file'), findsOneWidget);

    await tester.enterText(find.byKey(const ValueKey('s:lastSchoolAttended')), 'Abellana NHS');
    await tester.enterText(find.byKey(const ValueKey('s:schoolAddress')), 'Cebu City');
    await tester.pumpAndSettle();

    await next(tester);
    await tester.tap(find.byKey(const ValueKey('confirm_checkbox')));
    await tester.pumpAndSettle();
    await act(tester, () => tester.tap(find.byKey(const ValueKey('send_enrollment_button'))));

    final form = (jsonDecode(requests.singleWhere((r) => r.method == 'POST').body)
        as Map<String, dynamic>)['form'] as Map<String, dynamic>;
    expect(form['lastSchoolAttended'], 'Abellana NHS');
    expect(form['schoolAddress'], 'Cebu City');
    // Never went to college: empty is a real answer and the API accepts it.
    expect(form['previousCollege'], '');
  });

  /// "Year of last school attended" is a school year, not a day.
  ///
  /// The column behind it is a date, so the generic calendar picker showed "1/27/2026" for a
  /// question nobody answers with a day. The office's own spreadsheet holds a bare year ("2022")
  /// which the importer stores as the 1st of January, so the day never carried meaning. A school
  /// year is stored as 1 January of the year it CLOSES -- the year that names it.
  group('school year', () {
    test('a stored date reads as the school year it closes', () {
      expect(schoolYearLabel('2026-01-01'), '2025-2026');
      expect(schoolYearLabel('2022-01-01'), '2021-2022');
      // What the importer wrote for a bare year in the spreadsheet.
      expect(schoolYearLabel('2022'), '2021-2022');
      expect(schoolYearLabel(''), '');
    });

    test('a chosen school year stores the 1st of January it closes', () {
      expect(schoolYearValue('2025-2026'), '2026-01-01');
      expect(schoolYearValue('2021-2022'), '2022-01-01');
      expect(schoolYearValue(''), '');
    });

    test('the round trip keeps the year', () {
      for (final label in schoolYearChoices(2026).take(10)) {
        expect(schoolYearLabel(schoolYearValue(label)), label);
      }
    });

    test('the choices run from next year backwards', () {
      final choices = schoolYearChoices(2026);
      expect(choices.first, '2026-2027');
      expect(choices, contains('2025-2026'));
      expect(choices.length, 62);
    });
  });

  group('signed out in the middle of the form', () {
    Future<void> openAs(WidgetTester tester, String userId, Map<String, dynamic> status) async {
      tester.view.physicalSize = const Size(1280, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await http.runWithClient(() async {
        await tester.pumpWidget(MaterialApp(
          theme: AppTheme.lightTheme,
          home: EnrollmentView(
              key: ValueKey(userId), userId: userId, repository: ReenrollmentRepository(FakeAuthService())),
        ));
        await tester.pumpAndSettle();
      }, () => MockClient((_) async => http.Response(jsonEncode(status), 200)));
    }

    Future<void> typeAndLeave(WidgetTester tester) async {
      await openAs(tester, 'nobody yet', readyStatus()); // forgets the test before this one
      await openAs(tester, 'juan', readyStatus());
      await tester.tap(find.byKey(const ValueKey('start_enrollment_button')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('next_button')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('f:mobileNumber')), '09189999999');
      await tester.pumpAndSettle();
      await tester.pumpWidget(const MaterialApp(home: SizedBox()));
    }

    testWidgets('the same student gets their answers back', (tester) async {
      await typeAndLeave(tester);
      await openAs(tester, 'juan', readyStatus());
      expect(find.text('09189999999'), findsOneWidget);
    });

    testWidgets('somebody else does not, and neither does the student after them', (tester) async {
      await typeAndLeave(tester);
      await openAs(tester, 'maria', readyStatus());
      expect(find.byKey(const ValueKey('start_enrollment_button')), findsOneWidget);
      expect(find.text('09189999999'), findsNothing);
      await openAs(tester, 'juan', readyStatus());
      expect(find.byKey(const ValueKey('start_enrollment_button')), findsOneWidget);
    });

    testWidgets('answers for another term are not used', (tester) async {
      await typeAndLeave(tester);
      await openAs(tester, 'juan', {...readyStatus(), 'termId': 't3'});
      expect(find.byKey(const ValueKey('start_enrollment_button')), findsOneWidget);
    });
  });
}
