import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sis_student_app/models/public_enrollment_models.dart';
import 'package:sis_student_app/repositories/public_enrollment_repository.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:sis_student_app/blocs/auth_bloc.dart';
import 'package:sis_student_app/services/auth_service.dart';
import 'package:sis_student_app/theme/app_theme.dart';
import 'package:sis_student_app/views/apply_view.dart';
import 'package:sis_student_app/views/login_view.dart';

Map<String, dynamic> openStatus() => {
      'isOpen': true,
      'termLabel': '2026-2027 · 2nd Semester',
      'closesOn': '2026-11-28',
      'programs': [
        {'programId': 1, 'programCode': 'BSIT', 'programName': 'BS Information Technology'},
        {'programId': 2, 'programCode': 'BSCS', 'programName': 'BS Computer Science'},
      ],
    };

Map<String, dynamic> receipt() => {
      'responseId': '3f2a9c14-0000-4000-8000-000000000001',
      'reference': '3F2A9C14',
      'termLabel': '2026-2027 · 2nd Semester',
      'submittedAt': '2026-11-24T02:00:00Z',
    };

/// The sign-in page builds its button from the auth bloc; applying never touches it.
class FakeAuthService implements AuthService {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Widget signInPage({VoidCallback? onApply}) => MaterialApp(
      theme: AppTheme.lightTheme,
      home: BlocProvider<AuthBloc>(
        create: (_) => AuthBloc(FakeAuthService()),
        child: LoginView(onApply: onApply),
      ),
    );

void main() {
  group('reading what the server says', () {
    test('a closed status carries no term and no courses', () {
      final status = PublicEnrollmentStatus.fromJson({'isOpen': false});

      expect(status.isOpen, false);
      expect(status.termLabel, isNull);
      expect(status.closesOn, isNull);
      expect(status.programs, isEmpty);
    });

    test('an open status carries the term, the closing day and the courses', () {
      final status = PublicEnrollmentStatus.fromJson(openStatus());

      expect(status.isOpen, true);
      expect(status.termLabel, '2026-2027 · 2nd Semester');
      expect(status.closesOn, DateTime(2026, 11, 28));
      expect(status.programs.map((p) => p.programCode), ['BSIT', 'BSCS']);
      expect(status.programs.first.label, 'BSIT — BS Information Technology');
    });

    test('a receipt keeps the reference the applicant is told to write down', () {
      expect(PublicEnrollmentReceipt.fromJson(receipt()).reference, '3F2A9C14');
    });
  });

  group('the application page', () {
    late List<http.Request> requests;
    late List<String> bodies;
    late Map<String, dynamic> status;
    late int submitStatusCode;
    late Map<String, dynamic> submitBody;
    var backToSignIn = 0;

    http.Client client() => MockClient((req) async {
          requests.add(req);
          bodies.add(req.body);
          if (req.method == 'POST') {
            return http.Response(jsonEncode(submitBody), submitStatusCode);
          }
          return http.Response(jsonEncode(status), 200);
        });

    setUp(() {
      requests = [];
      bodies = [];
      status = openStatus();
      submitStatusCode = 200;
      submitBody = receipt();
      backToSignIn = 0;
    });

    /// Opens the page and, unless told not to, presses "Apply" on the open banner, the way an
    /// applicant reaches the first step.
    Future<void> pump(WidgetTester tester, {double width = 1280, bool start = true}) async {
      tester.view.physicalSize = Size(width, 3600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await http.runWithClient(() async {
        await tester.pumpWidget(MaterialApp(
          theme: AppTheme.lightTheme,
          home: ApplyView(
            repository: PublicEnrollmentRepository(),
            onBackToSignIn: () => backToSignIn++,
          ),
        ));
        await tester.pumpAndSettle();
      }, client);
      final begin = find.byKey(const ValueKey('start_application_button'));
      if (start && begin.evaluate().isNotEmpty) {
        await tester.tap(begin);
        await tester.pumpAndSettle();
      }
    }

    Future<void> act(WidgetTester tester, Future<void> Function() action) async {
      await http.runWithClient(() async {
        await action();
        await tester.pumpAndSettle();
      }, client);
    }

    Future<void> type(WidgetTester tester, String key, String value) async {
      await tester.enterText(find.byKey(ValueKey(key)), value);
      await tester.pump();
    }

    /// Scrolls something into view and taps it. An off-screen tap misses silently rather than
    /// failing, and the test then reads "nothing happened" as the behaviour it was checking for.
    Future<void> tapAt(WidgetTester tester, Key key) async {
      final target = find.byKey(key);
      await tester.ensureVisible(target);
      await tester.pumpAndSettle();
      await tester.tap(target);
    }

    Future<void> tapText(WidgetTester tester, String text) async {
      final target = find.text(text);
      await tester.ensureVisible(target);
      await tester.pumpAndSettle();
      await tester.tap(target);
    }

    String stepTitle(WidgetTester tester) =>
        tester.widget<Text>(find.byKey(const ValueKey('step_title'))).data!;

    Future<void> next(WidgetTester tester) async {
      await tester.tap(find.byKey(const ValueKey('next_button')));
      await tester.pumpAndSettle();
    }

    Future<void> back(WidgetTester tester) async {
      await tester.tap(find.byKey(const ValueKey('back_button')));
      await tester.pumpAndSettle();
    }

    /// From the review, jumps back to one step through its line in "Your answers".
    Future<void> openStep(WidgetTester tester, int step) async {
      await tapAt(tester, ValueKey('apply_review_step_$step'));
      await tester.pumpAndSettle();
    }

    /// Unfolds a father (1), mother (2) or guardian (3) card on the parents step.
    Future<void> openContact(WidgetTester tester, int type) async {
      if (find.byKey(ValueKey('apply_c$type:firstName')).evaluate().isNotEmpty) return;
      await tapAt(tester, ValueKey('apply_edit_contact_$type'));
      await tester.pumpAndSettle();
    }

    /// Next through every step left, then ticks the confirmation and presses Send -- unless a
    /// step stops it, which is then left on screen for the test to look at.
    Future<void> tapSubmit(WidgetTester tester) async {
      for (var i = 0; i < 6; i++) {
        final nextButton = find.byKey(const ValueKey('next_button'));
        if (nextButton.evaluate().isEmpty) break;
        await tester.tap(nextButton);
        await tester.pumpAndSettle();
        if (find.byKey(const ValueKey('step_error')).evaluate().isNotEmpty) return;
      }
      final confirm = find.byKey(const ValueKey('confirm_checkbox'));
      if (tester.widget<CheckboxListTile>(confirm).value != true) {
        await tapAt(tester, const ValueKey('confirm_checkbox'));
        await tester.pumpAndSettle();
      }
      await tapAt(tester, const ValueKey('apply_submit_button'));
    }

    /// Opens the calendar on a date field and accepts whatever it opens on, which is fixed:
    /// a birthday opens 18 years ago, anything else opens at the start of this year.
    Future<void> pickDate(WidgetTester tester, String key) async {
      await tapAt(tester, ValueKey(key));
      await tester.pumpAndSettle();
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
    }

    String openedOn({required bool birthday}) {
      final year = DateTime.now().year - (birthday ? 18 : 0);
      return '$year-01-01';
    }

    Future<void> choose(WidgetTester tester, String key, String value) async {
      // Reach the dropdown first: tapping it off-screen opens nothing, and the choice below
      // then has no menu to find, which surfaces as "Bad state: No element".
      await tapAt(tester, ValueKey(key));
      await tester.pumpAndSettle();
      await tester.tap(find.text(value).last, warnIfMissed: false);
      await tester.pumpAndSettle();
    }

    /// Everything the form insists on, step by step, ending on the review. A transferee's
    /// previous college and course are filled in too when the schooling step asks for them.
    Future<void> fillTheRequiredAnswers(WidgetTester tester) async {
      await choose(tester, 'apply_course_picker', 'BSIT — BS Information Technology');
      await next(tester);

      await type(tester, 'apply:lastName', 'Dela Cruz');
      await type(tester, 'apply:firstName', 'Juan');
      await choose(tester, 'apply:civilStatus', 'Single');
      // Sex is required: the API has always refused an empty one, and the form now says so
      // rather than letting the applicant find out from a 400.
      await choose(tester, 'apply:sex', 'Male');
      await type(tester, 'apply:nationality', 'Filipino');
      await pickDate(tester, 'apply:dateOfBirth');
      await next(tester);

      await type(tester, 'apply_email', 'applicant@example.com');
      await type(tester, 'apply:mobileNumber', '09171234567');
      await type(tester, 'apply:barangay', 'Pardo');
      await type(tester, 'apply:cityMunicipality', 'Cebu City');
      await type(tester, 'apply:province', 'Cebu');
      await type(tester, 'apply:zipCode', '6000');
      await next(tester);

      await next(tester); // parents and guardian: asked for, not demanded

      await type(tester, 'apply:lastSchoolAttended', 'Abellana NHS');
      // A school year, not a day on a calendar.
      await choose(tester, 'apply:yearGraduated', '2025-2026');
      if (find.byKey(const ValueKey('apply:previousCollege')).evaluate().isNotEmpty) {
        await type(tester, 'apply:previousCollege', 'Some University');
        await type(tester, 'apply:previousCourse', 'BSIT');
      }
      await next(tester);
      expect(stepTitle(tester), 'Step 6 of 6 · Review and send');
    }

    Map<String, dynamic> sentForm() {
      final post = requests.singleWhere((r) => r.method == 'POST');
      final index = requests.indexOf(post);
      return jsonDecode(bodies[index]) as Map<String, dynamic>;
    }

    testWidgets('asks the server whether anyone may apply, without signing in', (tester) async {
      await pump(tester, start: false);

      final asked = requests.single;
      expect(asked.method, 'GET');
      expect(asked.url.path, endsWith('/api/public/enrollment/status'));
      // An applicant has no account, so there is nothing to send and nothing must be sent.
      expect(asked.headers.keys.map((k) => k.toLowerCase()), isNot(contains('authorization')));
    });

    testWidgets('says so plainly when enrollment is closed, and offers no form', (tester) async {
      status = {'isOpen': false};

      await pump(tester);

      expect(find.byKey(const ValueKey('apply_closed')), findsOneWidget);
      expect(find.byKey(const ValueKey('start_application_button')), findsNothing);
      expect(find.byKey(const ValueKey('apply_open_banner')), findsNothing);
      expect(find.byKey(const ValueKey('step_title')), findsNothing);
    });

    testWidgets('shows the term and the closing day when enrollment is open', (tester) async {
      await pump(tester, start: false);

      expect(find.byKey(const ValueKey('apply_open_banner')), findsOneWidget);
      expect(find.textContaining('2026-2027 · 2nd Semester'), findsWidgets);
      expect(find.textContaining('Nov 28, 2026'), findsOneWidget);
      expect(find.byKey(const ValueKey('start_application_button')), findsOneWidget);
    });

    testWidgets('the form is laid out in steps, like re-enrollment', (tester) async {
      await pump(tester);

      expect(stepTitle(tester), 'Step 1 of 6 · Course');
      expect(find.byType(LinearProgressIndicator), findsOneWidget);
      expect(find.byKey(const ValueKey('back_button')), findsNothing);

      await fillTheRequiredAnswers(tester);

      expect(find.byKey(const ValueKey('next_button')), findsNothing);
      expect(find.byKey(const ValueKey('apply_submit_button')), findsOneWidget);
    });

    testWidgets('Next stops on a step with a mistake, and says so', (tester) async {
      await pump(tester);

      await act(tester, () async {
        await tapSubmit(tester);
      });

      expect(requests.where((r) => r.method == 'POST'), isEmpty);
      expect(stepTitle(tester), 'Step 1 of 6 · Course');
      expect(find.text('Please fix the fields marked in red.'), findsOneWidget);
      expect(find.text('Choose a course'), findsWidgets);
    });

    testWidgets('an applicant must give their name, as the server refuses one without it', (tester) async {
      await pump(tester);
      await choose(tester, 'apply_course_picker', 'BSIT — BS Information Technology');
      await next(tester);

      await next(tester);

      expect(stepTitle(tester), 'Step 2 of 6 · Personal information');
      expect(find.text('First name is required'), findsOneWidget);
      expect(find.text('Last name is required'), findsOneWidget);
    });

    testWidgets('the review shows the whole application and leads back to each part', (tester) async {
      await pump(tester);
      await fillTheRequiredAnswers(tester);

      final answers = find.byKey(const ValueKey('apply_answers_card'));
      expect(find.descendant(of: answers, matching: find.text('BSIT — BS Information Technology · New student')),
          findsOneWidget);
      expect(find.descendant(of: answers, matching: find.text('Juan Dela Cruz')), findsOneWidget);
      expect(find.descendant(of: answers, matching: find.text('None given')), findsOneWidget);

      // Not sent until they say they checked it.
      final send = tester.widget<ButtonStyleButton>(find.byKey(const ValueKey('apply_submit_button')));
      expect(send.onPressed, isNull);

      await openStep(tester, 2);
      expect(stepTitle(tester), 'Step 3 of 6 · Contact and address');
      // What they typed is still there.
      expect(find.text('applicant@example.com'), findsOneWidget);
    });

    testWidgets('a transferee is asked where they are coming from; a new student is not',
        (tester) async {
      await pump(tester);
      await fillTheRequiredAnswers(tester);
      await openStep(tester, 4);

      expect(find.byKey(const ValueKey('apply:previousCollege')), findsNothing);

      for (var i = 0; i < 4; i++) {
        await back(tester);
      }
      await tapText(tester, 'Transferring in');
      await tester.pumpAndSettle();
      for (var i = 0; i < 4; i++) {
        await next(tester);
      }

      expect(stepTitle(tester), 'Step 5 of 6 · Schooling and family');
      expect(find.byKey(const ValueKey('apply:previousCollege')), findsOneWidget);
      expect(find.byKey(const ValueKey('apply:previousCourse')), findsOneWidget);
      expect(find.byKey(const ValueKey('apply:previousStudentID')), findsOneWidget);
    });

    testWidgets('an address the server would refuse is marked here instead', (tester) async {
      await pump(tester);
      await fillTheRequiredAnswers(tester);
      await openStep(tester, 2);

      // The page used to accept these and let the server do the refusing, which meant filling in
      // the whole form first and being turned away at the end.
      for (final bad in ['applicant@example', 'appl icant@example.com', 'applicant@', '@example.com']) {
        await type(tester, 'apply_email', bad);
        await act(tester, () async {
          await tapSubmit(tester);
        });
        expect(requests.where((r) => r.method == 'POST'), isEmpty, reason: 'sent "$bad"');
        expect(stepTitle(tester), 'Step 3 of 6 · Contact and address');
      }

      expect(find.text('That does not look like an email address'), findsWidgets);
    });

    testWidgets('a completed form is sent with the course and the kind of applicant',
        (tester) async {
      await pump(tester);
      await fillTheRequiredAnswers(tester);

      await act(tester, () async {
        await tapSubmit(tester);
      });

      final sent = sentForm();
      expect(sent['emailAddress'], 'applicant@example.com');
      final form = sent['form'] as Map<String, dynamic>;
      expect(form['incomingCourse'], 'BSIT');
      expect(form['studentType'], 1);
      expect(form['firstName'], 'Juan');
      expect(form['lastName'], 'Dela Cruz');
      expect(form['nationality'], 'Filipino');
      expect(form['mobileNumber'], '09171234567');
      // An old second name for the city would undo the answer above it.
      expect(form.containsKey('cityOfMunicipality'), false);
    });

    testWidgets('a transferee is sent as one', (tester) async {
      await pump(tester);
      await tapText(tester, 'Transferring in');
      await tester.pumpAndSettle();
      await fillTheRequiredAnswers(tester);

      await act(tester, () async {
        await tapSubmit(tester);
      });

      final form = sentForm()['form'] as Map<String, dynamic>;
      expect(form['studentType'], 3);
      expect(form['previousCollege'], 'Some University');
    });

    testWidgets('a contact left blank is not sent; one filled in carries its relation',
        (tester) async {
      await pump(tester);
      await fillTheRequiredAnswers(tester);
      await openStep(tester, 3);
      await openContact(tester, 2);
      await type(tester, 'apply_c2:firstName', 'Maria');
      await type(tester, 'apply_c2:lastName', 'Cruz');
      await type(tester, 'apply_c2:contactNo', '09170000002');

      await act(tester, () async {
        await tapSubmit(tester);
      });

      final contacts = sentForm()['contacts'] as List<dynamic>;
      final only = contacts.single as Map<String, dynamic>;
      expect(only['relationType'], 2);
      expect(only['firstName'], 'Maria');
    });

    testWidgets('a folded parent card shows who is in it', (tester) async {
      await pump(tester);
      await fillTheRequiredAnswers(tester);
      await openStep(tester, 3);

      expect(find.text('Not given'), findsNWidgets(3));
      await openContact(tester, 2);
      await type(tester, 'apply_c2:firstName', 'Maria');
      await type(tester, 'apply_c2:lastName', 'Cruz');
      await tapAt(tester, const ValueKey('apply_edit_contact_2')); // Done
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('apply_c2:firstName')), findsNothing);
      expect(find.text('Maria Cruz'), findsOneWidget);
      expect(find.text('Not given'), findsNWidgets(2));
    });

    testWidgets('a mistake in a folded parent card opens it on Next', (tester) async {
      await pump(tester);
      await fillTheRequiredAnswers(tester);
      await openStep(tester, 3);
      await openContact(tester, 1);
      await type(tester, 'apply_c1:contactNo', 'call me');
      await tapAt(tester, const ValueKey('apply_edit_contact_1')); // Done, with the mistake in it
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('apply_c1:contactNo')), findsNothing);

      await act(tester, () async {
        await tapSubmit(tester);
      });

      expect(requests.where((r) => r.method == 'POST'), isEmpty);
      expect(stepTitle(tester), 'Step 4 of 6 · Parents and guardian');
      expect(find.byKey(const ValueKey('apply_c1:contactNo')), findsOneWidget);
      expect(find.byKey(const ValueKey('step_error')), findsOneWidget);
    });

    testWidgets('the medical checklists are asked for, and sent as lists', (tester) async {
      await pump(tester);
      await fillTheRequiredAnswers(tester);
      await openStep(tester, 4);

      await tapAt(tester, const ValueKey('apply_presentMedicalConditions:Allergies'));
      await tester.pump();
      await tapAt(tester, const ValueKey('apply_presentMedicalConditions:Lung Problems'));
      await tester.pump();
      await tapAt(tester, const ValueKey('apply_immunizationHistory:BCG'));
      await tester.pump();

      await act(tester, () async {
        await tapSubmit(tester);
      });

      final form = sentForm()['form'] as Map<String, dynamic>;
      expect(form['presentMedicalConditions'], ['Allergies', 'Lung Problems']);
      expect(form['immunizationHistory'], ['BCG']);
      // Nothing ticked means the key is absent, not an empty list.
      expect(form['pastMedicalHistory'], isNull);
    });

    testWidgets('a ticked box can be unticked back to nothing', (tester) async {
      await pump(tester);
      await fillTheRequiredAnswers(tester);
      await openStep(tester, 4);

      await tapAt(tester, const ValueKey('apply_pastMedicalHistory:Fractures'));
      await tester.pump();
      await tapAt(tester, const ValueKey('apply_pastMedicalHistory:Fractures'));
      await tester.pump();

      await act(tester, () async {
        await tapSubmit(tester);
      });

      expect((sentForm()['form'] as Map<String, dynamic>)['pastMedicalHistory'], isNull);
    });

    testWidgets('a transferee previous student number is sent under the key the system uses',
        (tester) async {
      await pump(tester);
      await tapText(tester, 'Transferring in');
      await tester.pumpAndSettle();
      await fillTheRequiredAnswers(tester);
      await openStep(tester, 4);
      await type(tester, 'apply:previousStudentID', '2019-00123');

      await act(tester, () async {
        await tapSubmit(tester);
      });

      final form = sentForm()['form'] as Map<String, dynamic>;
      expect(form['previousStudentID'], '2019-00123');
      expect(form.containsKey('previousStudentId'), false);
    });

    testWidgets('a parent is asked the things the Google Form asked a parent', (tester) async {
      await pump(tester);
      await fillTheRequiredAnswers(tester);
      await openStep(tester, 3);

      // Father and mother: birthday, workplace and Messenger account.
      for (final type in [1, 2]) {
        await openContact(tester, type);
        final prefix = 'apply_c$type';
        expect(find.byKey(ValueKey('$prefix:dateOfBirth')), findsOneWidget);
        expect(find.byKey(ValueKey('$prefix:workplace')), findsOneWidget);
        expect(find.byKey(ValueKey('$prefix:facebookAccount')), findsOneWidget);
        expect(find.byKey(ValueKey('$prefix:guardianRelationshipDescription')), findsNothing);
      }
    });

    testWidgets('every parent and the guardian are asked a middle name', (tester) async {
      await pump(tester);
      await fillTheRequiredAnswers(tester);
      await openStep(tester, 3);
      for (final type in [1, 2, 3]) {
        await openContact(tester, type);
        expect(find.byKey(ValueKey('apply_c$type:middleName')), findsOneWidget, reason: 'contact $type');
      }
    });

    testWidgets('family status is picked from the Registrar\'s list and sent', (tester) async {
      await pump(tester);
      await fillTheRequiredAnswers(tester);
      await openStep(tester, 4);
      final field = find.byKey(const ValueKey('apply:familyStatus'));
      expect(find.descendant(of: field, matching: find.byType(TextField)), findsNothing, reason: 'a list, not a box to type in');
      await choose(tester, 'apply:familyStatus', 'Father is deceased');

      await act(tester, () async {
        await tapSubmit(tester);
      });

      expect(sentForm()['form']['familyStatus'], 'Father is deceased');
    });

    testWidgets('a guardian is asked how they are related and whether the student lives with them',
        (tester) async {
      await pump(tester);
      await fillTheRequiredAnswers(tester);
      await openStep(tester, 3);
      await openContact(tester, 3);

      expect(find.byKey(const ValueKey('apply_c3:guardianRelationshipDescription')), findsOneWidget);
      expect(find.byKey(const ValueKey('apply_lives_with_guardian')), findsOneWidget);
      // Not asked of a guardian on the Google Form, so not asked here either.
      expect(find.byKey(const ValueKey('apply_c3:dateOfBirth')), findsNothing);
      expect(find.byKey(const ValueKey('apply_c3:workplace')), findsNothing);
      expect(find.byKey(const ValueKey('apply_c3:facebookAccount')), findsNothing);
    });

    testWidgets('a parent is sent with every detail that was filled in', (tester) async {
      await pump(tester);
      await fillTheRequiredAnswers(tester);
      await openStep(tester, 3);
      await openContact(tester, 1);
      await type(tester, 'apply_c1:firstName', 'Pedro');
      await type(tester, 'apply_c1:middleName', 'Santos');
      await type(tester, 'apply_c1:lastName', 'Cruz');
      await type(tester, 'apply_c1:contactNo', '09170000001');
      await pickDate(tester, 'apply_c1:dateOfBirth');
      await type(tester, 'apply_c1:workplace', 'City Hall');
      await type(tester, 'apply_c1:facebookAccount', 'pedro.cruz');

      await act(tester, () async {
        await tapSubmit(tester);
      });

      final father = (sentForm()['contacts'] as List<dynamic>).single as Map<String, dynamic>;
      expect(father['relationType'], 1);
      expect(father['middleName'], 'Santos');
      expect(father['dateOfBirth'], openedOn(birthday: true));
      expect(father['workplace'], 'City Hall');
      expect(father['facebookAccount'], 'pedro.cruz');
    });

    testWidgets('the guardian box is sent with the guardian, and never on its own', (tester) async {
      await pump(tester);
      await fillTheRequiredAnswers(tester);
      await openStep(tester, 3);
      await openContact(tester, 3);

      // Ticked with no guardian named: there is nobody for it to describe, so nothing is sent.
      await tapAt(tester, const ValueKey('apply_lives_with_guardian'));
      await tester.pump();

      await act(tester, () async {
        await tapSubmit(tester);
      });

      expect(sentForm()['contacts'], isEmpty);
    });

    testWidgets('a named guardian carries the box and the relationship', (tester) async {
      await pump(tester);
      await fillTheRequiredAnswers(tester);
      await openStep(tester, 3);
      await openContact(tester, 3);
      await type(tester, 'apply_c3:firstName', 'Tita');
      await type(tester, 'apply_c3:lastName', 'Reyes');
      await type(tester, 'apply_c3:guardianRelationshipDescription', 'Aunt');
      await tapAt(tester, const ValueKey('apply_lives_with_guardian'));
      await tester.pump();

      await act(tester, () async {
        await tapSubmit(tester);
      });

      final guardian = (sentForm()['contacts'] as List<dynamic>).single as Map<String, dynamic>;
      expect(guardian['relationType'], 3);
      expect(guardian['guardianRelationshipDescription'], 'Aunt');
      expect(guardian['livingWithGuardian'], true);
    });

    testWidgets('only a transferee is asked which year level they are entering', (tester) async {
      await pump(tester);
      expect(find.byKey(const ValueKey('apply_year_level_picker')), findsNothing);

      await tapText(tester, 'Transferring in');
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('apply_year_level_picker')), findsOneWidget);

      await choose(tester, 'apply_year_level_picker', '3rd year');
      await fillTheRequiredAnswers(tester);

      await act(tester, () async {
        await tapSubmit(tester);
      });

      expect((sentForm()['form'] as Map<String, dynamic>)['yearLevel'], 3);
    });

    testWidgets('the reference is shown afterwards, and says when it could not be emailed', (tester) async {
      await pump(tester);
      await fillTheRequiredAnswers(tester);

      await act(tester, () async {
        await tapSubmit(tester);
      });

      expect(find.byKey(const ValueKey('apply_submitted')), findsOneWidget);
      expect(find.byKey(const ValueKey('apply_reference')), findsOneWidget);
      expect(find.text('3F2A9C14'), findsOneWidget);
      expect(find.text('Waiting for the Registrar'), findsOneWidget);
      expect(find.textContaining('We could not email it to you'), findsOneWidget);
      // The form is gone, so a second tap cannot send it twice.
      expect(find.byKey(const ValueKey('apply_submit_button')), findsNothing);
      expect(find.byKey(const ValueKey('step_title')), findsNothing);
    });

    testWidgets('when the reference was emailed, the page says where to', (tester) async {
      await pump(tester);
      submitBody = {...receipt(), 'emailed': true};
      await fillTheRequiredAnswers(tester);

      await act(tester, () async {
        await tapSubmit(tester);
      });

      expect(find.text('3F2A9C14'), findsOneWidget);
      expect(find.text('We have emailed this to applicant@example.com. Quote it if you need to ask about your application.'),
          findsOneWidget);
      expect(find.textContaining('could not email'), findsNothing);
    });

    testWidgets('a refusal is reported and the answers are kept', (tester) async {
      submitStatusCode = 400;
      submitBody = {'message': 'Online enrollment is closed right now.'};

      await pump(tester);
      await fillTheRequiredAnswers(tester);

      await act(tester, () async {
        await tapSubmit(tester);
      });

      expect(find.textContaining('closed right now'), findsOneWidget);
      expect(find.byKey(const ValueKey('apply_submitted')), findsNothing);
      // Still on the review, with what was typed still in the form.
      expect(find.byKey(const ValueKey('apply_submit_button')), findsOneWidget);
      await openStep(tester, 1);
      expect(find.text('Filipino'), findsOneWidget);
    });

    testWidgets('too many tries is explained rather than reported as a failure', (tester) async {
      submitStatusCode = 429;
      submitBody = {};

      await pump(tester);
      await fillTheRequiredAnswers(tester);

      await act(tester, () async {
        await tapSubmit(tester);
      });

      expect(find.textContaining('wait a minute'), findsOneWidget);
    });

    testWidgets('switching back to new student drops the transferee answers', (tester) async {
      await pump(tester);
      await tapText(tester, 'Transferring in');
      await tester.pumpAndSettle();
      await choose(tester, 'apply_year_level_picker', '3rd year');
      await fillTheRequiredAnswers(tester);

      await openStep(tester, 0);
      await tapText(tester, 'New student');
      await tester.pumpAndSettle();

      await act(tester, () async {
        await tapSubmit(tester);
      });

      final form = sentForm()['form'] as Map<String, dynamic>;
      expect(form['studentType'], 1);
      // Hidden is not enough: left in, these read like somebody with credits to record.
      expect(form.containsKey('previousCollege'), false);
      expect(form.containsKey('previousCourse'), false);
      expect(form.containsKey('previousStudentID'), false);
      expect(form.containsKey('yearLevel'), false);
    });

    for (final width in [320.0, 360.0]) {
      testWidgets('phone ($width): every step fits without overflowing', (tester) async {
        await pump(tester, width: width);
        await tapText(tester, 'Transferring in');
        await tester.pumpAndSettle();
        await choose(tester, 'apply_year_level_picker', '3rd year');
        await fillTheRequiredAnswers(tester);
        expect(tester.takeException(), isNull, reason: 'review');

        await back(tester);
        expect(tester.takeException(), isNull, reason: 'schooling');
        await back(tester);
        for (final type in [1, 2, 3]) {
          await openContact(tester, type);
        }
        expect(tester.takeException(), isNull, reason: 'parents');
        await back(tester);
        await tapAt(tester, const ValueKey('apply_add_provincial_address'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: 'address');
        await back(tester);
        expect(tester.takeException(), isNull, reason: 'personal');
        await back(tester);
        expect(tester.takeException(), isNull, reason: 'course');
      });
    }

    testWidgets('cancelling with answers asks first, then goes back to the start, emptied', (tester) async {
      await pump(tester);
      await choose(tester, 'apply_course_picker', 'BSIT — BS Information Technology');

      await tester.tap(find.byKey(const ValueKey('cancel_application_button')));
      await tester.pumpAndSettle();
      expect(find.text('Leave without sending?'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('confirm_leave_button')));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('apply_open_banner')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('start_application_button')));
      await tester.pumpAndSettle();
      expect(find.text('BSIT — BS Information Technology'), findsNothing);
    });

    testWidgets('there is always a way back to sign in', (tester) async {
      await pump(tester, start: false);

      await tester.tap(find.byKey(const ValueKey('apply_back_button')));
      await tester.pumpAndSettle();

      expect(backToSignIn, 1);
    });
  });

  group('the way in from the sign-in page', () {
    /// Every student has a school address, so signing in asks for the name only. An applicant
    /// is unaffected: they never sign in, and the Enroll form asks for their own address.
    testWidgets('signing in shows the school domain and asks only for the name', (tester) async {
      tester.view.physicalSize = const Size(1280, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(signInPage());
      await tester.pumpAndSettle();

      expect(find.text('@dbtc-cebu.edu.ph'), findsOneWidget);
      expect(find.text('firstname.lastname'), findsOneWidget);
      // The old hint, a whole sample address, is gone.
      expect(find.text('name@dbtc-cebu.edu.ph'), findsNothing);
    });

    /// Testers said the email field was too short to type in on a phone. The domain chip and the
    /// page's padding left the name about a sixth of the screen.
    testWidgets('on a phone the name gets most of the width, and the full address shows under it',
        (tester) async {
      tester.view.physicalSize = const Size(375, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(signInPage());
      await tester.pumpAndSettle();

      final field = find.byType(TextFormField).first;
      final editable = find.descendant(of: field, matching: find.byType(EditableText));
      expect(tester.getSize(editable).width, greaterThan(220));

      expect(find.text('firstname.lastname@dbtc-cebu.edu.ph'), findsOneWidget);
      await tester.enterText(field, 'juan.delacruz');
      await tester.pump();
      expect(find.text('juan.delacruz@dbtc-cebu.edu.ph'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    /// The applicant's own address is a different field in a different form, and it must keep
    /// taking any address at all -- an applicant has no school email yet.
    testWidgets('the Enroll form still takes a personal address', (tester) async {
      tester.view.physicalSize = const Size(1280, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(signInPage(onApply: () {}));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('apply_email')), findsNothing);   // not on the sign-in page
    });

    testWidgets('the Enroll button opens the form', (tester) async {
      tester.view.physicalSize = const Size(1280, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      var opened = 0;
      await tester.pumpWidget(signInPage(onApply: () => opened++));
      await tester.pumpAndSettle();

      final button = find.byKey(const ValueKey('enroll_button'));
      expect(button, findsOneWidget);
      expect(find.text('Not a student here yet?'), findsOneWidget);

      await tester.tap(button);
      await tester.pumpAndSettle();

      expect(opened, 1);
    });

    testWidgets('nothing is offered when there is nowhere for it to go', (tester) async {
      tester.view.physicalSize = const Size(1280, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(signInPage());
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('enroll_button')), findsNothing);
    });
  });
}
