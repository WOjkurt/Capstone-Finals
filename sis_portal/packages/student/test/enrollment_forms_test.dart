import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sis_student_app/injection.dart';
import 'package:sis_student_app/repositories/public_enrollment_repository.dart';
import 'package:sis_student_app/repositories/reenrollment_repository.dart';
import 'package:sis_student_app/services/auth_service.dart';
import 'package:sis_student_app/theme/app_theme.dart';
import 'package:sis_student_app/utils/person_name.dart';
import 'package:sis_student_app/utils/ph_addresses.dart';
import 'package:sis_student_app/views/apply_view.dart';
import 'package:sis_student_app/views/enrollment_view.dart';
import 'package:sis_student_app/views/widgets/enrollment_fields.dart';

import 'apply_test.dart' as apply;
import 'enrollment_helpers.dart';
import 'enrollment_test.dart' as reenroll;
import 'menu_test.dart' as menu;

/// The two enrollment forms: the fixes of 29 December 2026 (batch 7).
void main() {
  late List<http.Request> requests;
  late FutureOr<http.Response> Function(http.Request) answer;

  /// Runs a whole test against a pretend server.
  void formTest(String name, Future<void> Function(WidgetTester tester) body) => testWidgets(name, (tester) async {
        requests = [];
        await http.runWithClient(() => body(tester), () => MockClient((req) async {
              requests.add(req);
              return await answer(req);
            }));
      });

  http.Response json(Object body, [int status = 200]) =>
      http.Response(jsonEncode(body), status, headers: {'content-type': 'application/json; charset=utf-8'});

  Iterable<http.Request> posts() => requests.where((r) => r.method == 'POST');
  Map<String, dynamic> sent() => jsonDecode(posts().single.body) as Map<String, dynamic>;

  Future<void> showPage(WidgetTester tester, Widget page, {Size size = const Size(1000, 3000)}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(theme: AppTheme.lightTheme, home: page));
    await tester.pumpAndSettle();
  }

  var leftForm = 0;
  Future<void> openApply(WidgetTester tester, {Size size = const Size(1000, 3000), bool start = true}) async {
    leftForm = 0;
    await showPage(tester, ApplyView(repository: PublicEnrollmentRepository(), onBackToSignIn: () => leftForm++), size: size);
    if (start) await tapField(tester, 'start_application_button');
  }

  Future<void> openReenroll(WidgetTester tester, {Size size = const Size(1000, 3000), bool start = true}) async {
    await showPage(tester, EnrollmentView(repository: ReenrollmentRepository(reenroll.FakeAuthService())), size: size);
    if (start) await tapField(tester, 'start_enrollment_button');
  }

  String step(WidgetTester tester) => tester.widget<Text>(find.byKey(const ValueKey('step_title'))).data!;

  Future<void> press(WidgetTester tester, String key) async {
    await tester.tap(find.byKey(ValueKey(key)));
    await settleStep(tester);
  }

  Future<void> next(WidgetTester tester) => press(tester, 'next_button');

  Future<void> write(WidgetTester tester, String key, String value) async {
    await tester.ensureVisible(find.byKey(ValueKey(key)));
    await tester.enterText(find.byKey(ValueKey(key)), value);
    await tester.pumpAndSettle();
  }

  Future<void> choose(WidgetTester tester, String key, String value) async {
    await tapField(tester, key);
    await tester.tap(find.text(value).last);
    await tester.pumpAndSettle();
  }

  Future<void> fillPersonal(WidgetTester tester) async {
    await write(tester, 'apply:lastName', 'Dela Cruz');
    await write(tester, 'apply:firstName', 'Juan');
    await typeDate(tester, 'apply:dateOfBirth', '03/14/2006');
    await choose(tester, 'apply:sex', 'Male');
    await choose(tester, 'apply:civilStatus', 'Single');
  }

  /// Everything the public form insists on, ending on the review.
  Future<void> fillApply(WidgetTester tester) async {
    await pickFrom(tester, 'apply_course_picker', 'BSIT — BS Information Technology');
    await next(tester);
    await fillPersonal(tester);
    await next(tester);
    await write(tester, 'apply_email', 'applicant@example.com');
    await write(tester, 'apply:mobileNumber', '09171234567');
    await pickFrom(tester, 'apply:province', 'Cebu');
    await pickFrom(tester, 'apply:cityMunicipality', 'Mandaue City');
    await pickFrom(tester, 'apply:barangay', 'Tipolo');
    await next(tester);
    await next(tester);
    await write(tester, 'apply:lastSchoolAttended', 'Abellana NHS');
    await choose(tester, 'apply:yearGraduated', '2025-2026');
    await next(tester);
    expect(step(tester), 'Step 6 of 6 · Review and send');
  }

  Future<void> sendApply(WidgetTester tester) async {
    await tapField(tester, 'confirm_checkbox');
    await tapField(tester, 'apply_submit_button');
  }

  http.Response applyServer(http.Request req) => json(req.method == 'POST' ? apply.receipt() : apply.openStatus());

  setUp(() => answer = applyServer);

  group('the address lists', () {
    late PhAddresses places;
    setUp(() async {
      TestWidgetsFlutterBinding.ensureInitialized();
      places = await PhAddresses.load();
    });

    test('Cebu City is under Cebu, with its barangays and ZIP code', () {
      expect(places.provinces, containsAll(['Cebu', 'Bohol', 'Metro Manila', 'Negros Oriental']));
      expect(places.cities('Cebu'), containsAll(['Cebu City', 'Mandaue City', 'Lapu-Lapu City', 'Talisay City', 'Bantayan']));
      expect(places.barangays('Cebu', 'Cebu City'), hasLength(80));
      expect(places.barangays('Cebu', 'Cebu City'), containsAll(['Guadalupe', 'Lahug', 'Tisa']));
      expect(places.zipCode('Cebu', 'Cebu City'), '6000');
      expect(places.zipCode('Cebu', 'Mandaue City'), '6014');
    });

    test('an answer from before the lists still finds its place, whatever the spelling', () {
      expect(places.zipCode('CEBU', 'City of Mandaue'), '6014');
      expect(places.barangays('cebu province', 'cebu city'), hasLength(80));
      expect(places.cities('Atlantis'), isEmpty);
      expect(places.barangays('Cebu', 'Atlantis'), isEmpty);
      expect(places.zipCode('Metro Manila', 'Makati City'), isNull, reason: 'it has many');
    });

    test('every city has barangays, and every ZIP code is 4 digits', () {
      for (final p in places.provinces) {
        for (final c in places.cities(p)) {
          expect(places.barangays(p, c), isNotEmpty, reason: '$c, $p');
          expect(places.zipCode(p, c) ?? '0000', matches(r'^\d{4}$'), reason: '$c, $p');
        }
      }
    });

    test('two spellings of one answer', () {
      expect(sameAnswer('Sto. Niño', 'SANTO NINO'), isTrue);
      expect(sameAnswer('Roman Catholic', 'roman catholic'), isTrue);
      expect(sameAnswer('Cebu', 'Bohol'), isFalse);
      expect(sameAnswer('中', '文'), isFalse);
    });
  });

  test('names, LRN and birthday follow the server\'s rules', () {
    for (final ok in ['Juan', 'José Niño', 'Dela Cruz-Santos', "O'Brien", 'Reyes Jr.', 'N/A', '']) {
      expect(nameError(ok), isNull, reason: ok);
    }
    for (final bad in ['Juan2', 'Ana \u{1F600}', 'Мария', 'a@b']) {
      expect(nameError(bad), isNotNull, reason: bad);
    }
    expect(lrnError('1234-5678-9012'), isNull);
    expect(lrnError('1234'), 'LRN must be 12 digits');
    final year = DateTime.now().year;
    expect(birthdayError('${year - 18}-01-01'), isNull);
    expect(birthdayError('${year - 3}-01-01'), isNotNull);
  });

  group('choosing the address', () {
    Future<void> toAddress(WidgetTester tester) async {
      await openApply(tester);
      await pickFrom(tester, 'apply_course_picker', 'BSIT — BS Information Technology');
      await next(tester);
      await fillPersonal(tester);
      await next(tester);
    }

    formTest('the city waits for the province, and fills in the ZIP code', (tester) async {
      await toAddress(tester);
      expect(shownIn('apply:cityMunicipality', 'Choose the province first'), findsOneWidget);
      expect(shownIn('apply:barangay', 'Choose the city first'), findsOneWidget);
      await tapField(tester, 'apply:cityMunicipality');
      expect(find.byKey(const ValueKey('picker_search')), findsNothing);

      await pickFrom(tester, 'apply:province', 'Cebu');
      await pickFrom(tester, 'apply:cityMunicipality', 'Lapu-Lapu City', search: 'lapulapu');
      expect(shownIn('apply:zipCode', '6015'), findsOneWidget);

      // Still the student's to correct.
      await write(tester, 'apply:zipCode', '6016');
      await pickFrom(tester, 'apply:barangay', 'Pusok');
      expect(shownIn('apply:zipCode', '6016'), findsOneWidget);
    });

    formTest('another province empties the city, the barangay and the ZIP code', (tester) async {
      await toAddress(tester);
      await pickFrom(tester, 'apply:province', 'Cebu');
      await pickFrom(tester, 'apply:cityMunicipality', 'Cebu City');
      await pickFrom(tester, 'apply:barangay', 'Lahug');

      await pickFrom(tester, 'apply:cityMunicipality', 'Mandaue City');
      expect(shownIn('apply:barangay', 'Tap to choose'), findsOneWidget);
      expect(shownIn('apply:zipCode', '6014'), findsOneWidget);

      await pickFrom(tester, 'apply:province', 'Bohol');
      expect(shownIn('apply:cityMunicipality', 'Tap to choose'), findsOneWidget);
      expect(shownIn('apply:barangay', 'Choose the city first'), findsOneWidget);
      expect(shownIn('apply:zipCode', '6014'), findsNothing);
    });

    formTest('a place that is not in the list can be typed', (tester) async {
      await toAddress(tester);
      await pickTyped(tester, 'apply:province', 'California');
      await pickTyped(tester, 'apply:cityMunicipality', 'San Diego');
      await pickTyped(tester, 'apply:barangay', 'None');
      expect(shownIn('apply:province', 'California'), findsOneWidget);
      expect(shownIn('apply:barangay', 'None'), findsOneWidget);
    });

    formTest('the provincial address can be the same, and follows the current one', (tester) async {
      await openApply(tester);
      await fillApply(tester);
      await press(tester, 'apply_review_step_2');
      await tapField(tester, 'same_address_checkbox');
      expect(find.byKey(const ValueKey('apply:provBarangay')), findsNothing);
      await write(tester, 'apply:houseStreet', '12 Rizal St.');
      await pickFrom(tester, 'apply:barangay', 'Banilad');
      for (var i = 0; i < 3; i++) {
        await next(tester);
      }
      await sendApply(tester);

      final form = sent()['form'] as Map<String, dynamic>;
      expect([for (final k in provincialFromCurrent.keys) form[k]],
          ['12 Rizal St.', 'Banilad', 'Mandaue City', 'Cebu', '6014']);
    });

    formTest('unticked again, nothing is left behind', (tester) async {
      await openApply(tester);
      await fillApply(tester);
      await press(tester, 'apply_review_step_2');
      await tapField(tester, 'same_address_checkbox');
      await tapField(tester, 'same_address_checkbox');
      expect(find.byKey(const ValueKey('apply_add_provincial_address')), findsOneWidget);
      for (var i = 0; i < 3; i++) {
        await next(tester);
      }
      await sendApply(tester);
      expect((sent()['form'] as Map).keys, isNot(contains('provProvince')));
    });
  });

  group('lists on re-enrollment', () {
    formTest('an answer on file that is no choice is kept, and shown as it was written', (tester) async {
      final status = reenroll.readyStatus();
      (status['form'] as Map).addAll(<String, Object>{
        'civilStatus': 'SINGLE', 'religion': 'Aglipay', 'province': 'CEBU', 'birthOrder': '2nd', 'numberOfSiblings': 25,
        'bloodType': 'A-',
      });
      answer = (_) => json(status);
      await openReenroll(tester);
      expect(shownIn('f:civilStatus', 'SINGLE'), findsWidgets);
      expect(shownIn('f:religion', 'Aglipay'), findsOneWidget);
      expect(shownIn('f:bloodType', 'A-'), findsWidgets);
      await next(tester);
      // The barangays are found from "CEBU" all the same.
      await tapField(tester, 'f:barangay');
      expect(find.byKey(const ValueKey('pick:Pardo')), findsOneWidget, reason: 'what is on file is a choice');
      expect(find.byKey(const ValueKey('pick:Adlaon')), findsOneWidget);
      await tester.tap(find.byTooltip('Close'));
      await tester.pumpAndSettle();
      await next(tester);
      await next(tester);
      expect(shownIn('f:birthOrder', '2nd'), findsWidgets);
      expect(shownIn('f:numberOfSiblings', '25'), findsWidgets);
      await next(tester);
      expect(find.textContaining('Nothing. Your information is the same'), findsOneWidget);
    });

    formTest('nationality starts on Filipino when none is on file, and is not a change', (tester) async {
      final status = reenroll.readyStatus();
      (status['form'] as Map)['nationality'] = '';
      answer = (_) => json(status);
      await openReenroll(tester);
      expect(shownIn('f:nationality', 'Filipino'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('cancel_enrollment_button')));
      await tester.pumpAndSettle();
      expect(find.text('Leave without sending?'), findsNothing);
    });

    formTest('the number of siblings is sent as a number', (tester) async {
      answer = (_) => json(reenroll.readyStatus());
      await openReenroll(tester);
      for (var i = 0; i < 3; i++) {
        await next(tester);
      }
      await choose(tester, 'f:numberOfSiblings', '3');
      await next(tester);
      await tapField(tester, 'confirm_checkbox');
      await tapField(tester, 'send_enrollment_button');
      expect((sent()['form'] as Map)['numberOfSiblings'], 3);
    });

    formTest('the same address, unticked, gives back the one on file', (tester) async {
      final status = reenroll.readyStatus();
      (status['form'] as Map).addAll(<String, Object>{'provProvince': 'Bohol', 'provCityMunicipality': 'Tagbilaran City'});
      answer = (_) => json(status);
      await openReenroll(tester);
      await next(tester);
      await tapField(tester, 'same_address_checkbox');
      expect(find.byKey(const ValueKey('f:provProvince')), findsNothing);
      await tapField(tester, 'same_address_checkbox');
      expect(shownIn('f:provProvince', 'Bohol'), findsOneWidget);
      expect(shownIn('f:provCityMunicipality', 'Tagbilaran City'), findsOneWidget);
    });
  });

  group('moving between the steps', () {
    formTest('R1: going back takes the tick away, so a double click on Next does not send', (tester) async {
      await openApply(tester);
      await fillApply(tester);
      await tapField(tester, 'confirm_checkbox');
      await press(tester, 'back_button');
      final button = tester.getCenter(find.byKey(const ValueKey('next_button')));
      await tester.tapAt(button);
      await tester.pump(const Duration(milliseconds: 120));
      await tester.tapAt(button);
      await settleStep(tester);

      expect(step(tester), 'Step 6 of 6 · Review and send');
      expect(tester.widget<CheckboxListTile>(find.byKey(const ValueKey('confirm_checkbox'))).value, isFalse);
      expect(posts(), isEmpty);
    });

    formTest('R3: a double click on Next goes one step, not two', (tester) async {
      answer = (_) => json(reenroll.readyStatus());
      await openReenroll(tester);
      await next(tester);
      final button = tester.getCenter(find.byKey(const ValueKey('next_button')));
      for (var i = 0; i < 3; i++) {
        await tester.tapAt(button);
        await tester.pump(const Duration(milliseconds: 100));
      }
      await settleStep(tester);
      expect(step(tester), 'Step 3 of 5 · Parents and guardian');
      await next(tester);
      expect(step(tester), 'Step 4 of 5 · Schooling and family');
    });

    formTest('R3: two clicks before the screen has changed count as one', (tester) async {
      answer = (_) => json(reenroll.readyStatus());
      await openReenroll(tester);
      await tester.tap(find.byKey(const ValueKey('next_button')));
      await tester.tap(find.byKey(const ValueKey('next_button')));
      await settleStep(tester);
      expect(step(tester), 'Step 2 of 5 · Contact and address');
    });

    formTest('R9: two fast clicks on Send send once', (tester) async {
      await openApply(tester);
      await fillApply(tester);
      await tapField(tester, 'confirm_checkbox');
      await tester.tap(find.byKey(const ValueKey('apply_submit_button')));
      await tester.tap(find.byKey(const ValueKey('apply_submit_button')));
      await tester.pumpAndSettle();
      expect(posts(), hasLength(1));
    });

    formTest('M5: Next brings the first mistake on screen, and the red goes once it is corrected', (tester) async {
      await openApply(tester, size: const Size(390, 700));
      await pickFrom(tester, 'apply_course_picker', 'BSIT — BS Information Technology');
      await next(tester);
      // At the bottom of the step, far from the empty name at the top.
      await tester.ensureVisible(find.byKey(const ValueKey('apply:facebookName')));
      await tester.pumpAndSettle();
      await next(tester);

      bool onScreen(String key) {
        final box = tester.getRect(find.byKey(ValueKey(key)));
        return box.top >= 0 && box.bottom <= 700;
      }

      expect(find.text('Last name is required'), findsOneWidget);
      expect(onScreen('apply:lastName'), isTrue);

      await write(tester, 'apply:lastName', 'Dela Cruz');
      expect(find.text('Last name is required'), findsNothing);
      expect(find.byKey(const ValueKey('step_error')), findsOneWidget, reason: 'others are still wrong');
      await write(tester, 'apply:firstName', 'Juan');
      await typeDate(tester, 'apply:dateOfBirth', '03/14/2006');
      await choose(tester, 'apply:sex', 'Male');
      await choose(tester, 'apply:civilStatus', 'Single');
      expect(find.textContaining('is required'), findsNothing);
      expect(find.byKey(const ValueKey('step_error')), findsNothing);
    });
  });

  group('M2: the phone\'s Back button', () {
    Future<void> pressBack(WidgetTester tester) async {
      await tester.binding.handlePopRoute();
      await settleStep(tester);
    }

    formTest('goes back a step, asks on the first one, and only then leaves', (tester) async {
      await openApply(tester);
      await pickFrom(tester, 'apply_course_picker', 'BSIT — BS Information Technology');
      await next(tester);
      await pressBack(tester);
      expect(step(tester), 'Step 1 of 6 · Course');

      await pressBack(tester);
      expect(find.text('Leave without sending?'), findsOneWidget);
      await tester.tap(find.text('Keep editing'));
      await tester.pumpAndSettle();
      expect(step(tester), 'Step 1 of 6 · Course');

      await pressBack(tester);
      await tester.tap(find.byKey(const ValueKey('confirm_leave_button')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('apply_open_banner')), findsOneWidget);
      expect(leftForm, 0);
      await pressBack(tester);
      expect(leftForm, 1, reason: 'back to the sign-in page, not out of the portal');
    });

    formTest('closes a window that is open before anything else', (tester) async {
      await openApply(tester);
      await tapField(tester, 'apply_course_picker');
      await pressBack(tester);
      expect(find.byKey(const ValueKey('picker_search')), findsNothing);
      expect(step(tester), 'Step 1 of 6 · Course');
    });

    formTest('works on re-enrollment too', (tester) async {
      answer = (_) => json(reenroll.readyStatus());
      await openReenroll(tester);
      await next(tester);
      await pressBack(tester);
      expect(step(tester), 'Step 1 of 5 · Personal information');
    });
  });

  group('what the server says', () {
    formTest('M6: a refusal stays above the buttons until it is sent again', (tester) async {
      var closed = true;
      answer = (req) => req.method == 'POST' && closed ? json({'message': 'Barangay is required.'}, 400) : applyServer(req);
      await openApply(tester);
      await fillApply(tester);
      await sendApply(tester);
      await tester.pump(const Duration(seconds: 30));

      expect(find.descendant(of: find.byKey(const ValueKey('step_error')), matching: find.text('Barangay is required.')),
          findsOneWidget);
      expect(find.byType(SnackBar), findsNothing);
      closed = false;
      await tapField(tester, 'apply_submit_button');
      expect(find.byKey(const ValueKey('apply_submitted')), findsOneWidget);
    });

    Future<void> toReview(WidgetTester tester) async {
      await openReenroll(tester);
      for (var i = 0; i < 4; i++) {
        await next(tester);
      }
      await tapField(tester, 'confirm_checkbox');
    }

    formTest('R6: sent, but the answer was lost: the page shows it as sent', (tester) async {
      var saved = false;
      answer = (req) {
        if (req.method == 'POST') {
          saved = true;
          throw http.ClientException('connection closed');
        }
        return json(saved
            ? {'state': 'Submitted', 'termLabel': '2026-2027 · 2nd Semester', 'applicationStatus': 'Pending'}
            : reenroll.readyStatus());
      };
      await toReview(tester);
      await tapField(tester, 'send_enrollment_button');

      expect(find.byKey(const ValueKey('enrollment_submitted')), findsOneWidget);
      expect(find.byKey(const ValueKey('step_error')), findsNothing);
    });

    formTest('R9: two fast clicks on Send send a re-enrollment once', (tester) async {
      answer = (req) => json(req.method == 'POST' || posts().isNotEmpty
          ? {'state': 'Submitted', 'message': 'Sent.', 'termLabel': '2026-2027 · 2nd Semester', 'applicationStatus': 'Pending'}
          : reenroll.readyStatus());
      await toReview(tester);
      await tester.tap(find.byKey(const ValueKey('send_enrollment_button')));
      await tester.tap(find.byKey(const ValueKey('send_enrollment_button')));
      await tester.pumpAndSettle();
      expect(posts(), hasLength(1));
      expect(find.byKey(const ValueKey('enrollment_submitted')), findsOneWidget);
    });

    formTest('M6: a re-enrollment that is refused says why, and keeps the answers', (tester) async {
      answer = (req) => req.method == 'POST' ? json({'message': 'You have a hold.'}, 400) : json(reenroll.readyStatus());
      await toReview(tester);
      await tapField(tester, 'send_enrollment_button');
      await tester.pump(const Duration(seconds: 30));
      expect(find.text('You have a hold.'), findsOneWidget);
      expect(step(tester), 'Step 5 of 5 · Review and send');
      expect(tester.widget<FilledButton>(find.byKey(const ValueKey('send_enrollment_button'))).onPressed, isNotNull);
    });

    formTest('R5: closed, and the one sent was turned down: it says so', (tester) async {
      answer = (_) => json({
            'state': 'Closed', 'termLabel': '2026-2027 · 2nd Semester', 'lastOutcome': 'Rejected',
            'lastOutcomeReason': 'Wrong year level', 'lastOutcomeAt': '2026-11-21T02:00:00Z',
          });
      await openReenroll(tester, start: false);
      expect(find.text('The enrollment you sent for 2026-2027 · 2nd Semester was not accepted on Nov 21, 2026: '
          'Wrong year level. Please see the Registrar.'), findsOneWidget);
    });
  });

  group('dates and choices', () {
    formTest('R4: no birthday is filled in, and OK does not save one', (tester) async {
      await openApply(tester);
      await pickFrom(tester, 'apply_course_picker', 'BSIT — BS Information Technology');
      await next(tester);
      await tapField(tester, 'apply:dateOfBirth');
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(find.byType(DatePickerDialog), findsOneWidget, reason: 'nothing to save');
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(shownIn('apply:dateOfBirth', 'Tap to choose'), findsOneWidget);
    });

    formTest('R4: the review shows the birthday', (tester) async {
      await openApply(tester);
      await fillApply(tester);
      expect(find.text('Juan Dela Cruz · Born Mar 14, 2006'), findsOneWidget);
    });

    formTest('R9: a date and a choice that are not required can be taken back', (tester) async {
      await openApply(tester);
      await pickFrom(tester, 'apply_course_picker', 'BSIT — BS Information Technology');
      await next(tester);
      await fillPersonal(tester);
      await choose(tester, 'apply:bloodType', 'O+');
      await pickFrom(tester, 'apply:religion', 'Islam');
      expect(find.byKey(const ValueKey('apply:clear:dateOfBirth')), findsNothing, reason: 'required');
      expect(find.byKey(const ValueKey('apply:clear:sex')), findsNothing, reason: 'required');
      await tapField(tester, 'apply:clear:bloodType');
      await tapField(tester, 'apply:clear:religion');
      expect(shownIn('apply:bloodType', 'O+').hitTestable(), findsNothing);
      expect(shownIn('apply:religion', 'Tap to choose'), findsOneWidget);
      await next(tester);

      await write(tester, 'apply_email', 'applicant@example.com');
      await write(tester, 'apply:mobileNumber', '09171234567');
      await pickFrom(tester, 'apply:province', 'Cebu');
      await pickFrom(tester, 'apply:cityMunicipality', 'Cebu City');
      await pickFrom(tester, 'apply:barangay', 'Lahug');
      await next(tester);
      await tapField(tester, 'apply_edit_contact_1');
      await typeDate(tester, 'apply_c1:dateOfBirth', '04/02/1980');
      expect(shownIn('apply_c1:dateOfBirth', 'Apr 2, 1980'), findsOneWidget);
      await tapField(tester, 'apply_c1:clear:dateOfBirth');
      expect(shownIn('apply_c1:dateOfBirth', 'Tap to choose'), findsOneWidget);
      // And with nothing left in it, the card asks for nothing.
      await next(tester);
      expect(step(tester), 'Step 5 of 6 · Schooling and family');
    });
  });

  group('what the page refuses, like the server', () {
    formTest('E1: a parent started but not finished', (tester) async {
      await openApply(tester);
      await fillApply(tester);
      await press(tester, 'apply_review_step_3');
      await tapField(tester, 'apply_edit_contact_1');
      await write(tester, 'apply_c1:firstName', 'Pedro');
      await next(tester);
      expect(step(tester), 'Step 4 of 6 · Parents and guardian');
      expect(find.text('Last name is required'), findsOneWidget);
      expect(find.text('Mobile number is required'), findsOneWidget);
    });

    formTest('E1: digits in a name, a short LRN and an answer that is too long', (tester) async {
      await openApply(tester);
      await pickFrom(tester, 'apply_course_picker', 'BSIT — BS Information Technology');
      await next(tester);
      await fillPersonal(tester);
      await write(tester, 'apply:firstName', 'Juan2');
      await write(tester, 'apply:lrn', '1234');
      await write(tester, 'apply:placeOfBirth', 'a' * 201);
      await next(tester);
      expect(step(tester), 'Step 2 of 6 · Personal information');
      expect(find.textContaining('Letters only'), findsOneWidget);
      expect(find.text('LRN must be 12 digits'), findsOneWidget);
      expect(find.text('Too long. Use 200 characters or fewer'), findsOneWidget);
    });
  });

  group('small and turning screens', () {
    formTest('M3: courses that differ only in their major can be told apart, and are not cut', (tester) async {
      const long = 'Bachelor of Technical-Vocational Teacher Education, Major in';
      answer = (_) => json({
            ...apply.openStatus(),
            'programs': [
              {'programId': 1, 'programCode': 'BTVTED-AT', 'programName': '$long Automotive Technology'},
              {'programId': 2, 'programCode': 'BTVTED-MT', 'programName': '$long Mechanical Technology'},
            ],
          });
      await openApply(tester, size: const Size(360, 800));
      await tapField(tester, 'apply_course_picker');
      for (final major in ['Automotive', 'Mechanical']) {
        final name = find.textContaining('$major Technology');
        expect(tester.getSize(name).height, greaterThan(30), reason: 'on more than one line');
        expect(tester.renderObject<RenderParagraph>(name).didExceedMaxLines, isFalse);
      }
      await tester.tap(find.textContaining('Mechanical Technology'));
      await tester.pumpAndSettle();
      expect(shownIn('apply_course_picker', 'BTVTED-MT — $long Mechanical Technology'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    formTest('M11: on its side with the keyboard up, the form can be used and keeps what is typed', (tester) async {
      await openApply(tester, size: const Size(740, 360));
      await pickFrom(tester, 'apply_course_picker', 'BSIT — BS Information Technology');
      await tapField(tester, 'next_button');
      await settleStep(tester);
      await write(tester, 'apply:lastName', 'Dela');
      final typing = tester.state<EditableTextState>(
          find.descendant(of: find.byKey(const ValueKey('apply:lastName')), matching: find.byType(EditableText)));
      expect(typing.widget.focusNode.hasFocus, isTrue);

      // The keyboard opens: 200 of the 360 pixels.
      tester.view.viewInsets = const FakeViewPadding(bottom: 200);
      addTearDown(tester.view.resetViewInsets);
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(tester.getSize(find.byKey(const ValueKey('step_body'))).height, 160, reason: 'all of it is for the form');
      expect(typing.mounted && typing.widget.focusNode.hasFocus, isTrue, reason: 'the keyboard must not close again');
      expect(find.text('Dela'), findsOneWidget);
      // The buttons are at the end of the form.
      await tapField(tester, 'next_button');
      await settleStep(tester);
      expect(find.text('First name is required'), findsOneWidget);
    });

    formTest('M11: the list window fits there too', (tester) async {
      await openApply(tester, size: const Size(740, 360));
      await tapField(tester, 'apply_course_picker');
      tester.view.viewInsets = const FakeViewPadding(bottom: 200);
      addTearDown(tester.view.resetViewInsets);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.byKey(const ValueKey('pick:BSIT — BS Information Technology')).hitTestable(), findsOneWidget);
    });

    formTest('M1: turning the phone keeps the form open, with its answers and its step', (tester) async {
      answer = (req) => req.url.path.toLowerCase().endsWith('/api/me/reenrollment')
          ? json(reenroll.readyStatus())
          : menu.fakeApi(req);
      await getIt.reset();
      setupLocator();
      getIt.allowReassignment = true;
      getIt.registerSingleton<AuthService>(menu.FakeAuthService());
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(menu.buildStudentApp(menu.studentAuth()));
      await tester.pumpAndSettle();
      await tester.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text('Enroll')));
      await tester.pumpAndSettle();
      await tapField(tester, 'start_enrollment_button');
      await next(tester);
      await write(tester, 'f:mobileNumber', '09189999999');
      final asked = requests.length;

      tester.view.physicalSize = const Size(844, 390);
      await tester.pumpAndSettle();
      expect(find.byType(NavigationBar), findsNothing);
      expect(step(tester), 'Step 2 of 5 · Contact and address');
      expect(find.text('09189999999'), findsOneWidget);

      tester.view.physicalSize = const Size(390, 844);
      await tester.pumpAndSettle();
      expect(find.text('09189999999'), findsOneWidget);
      expect(requests, hasLength(asked), reason: 'no page was loaded again');

      // Back belongs to the page that is showing, not to the form waiting behind it.
      await tester.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text('Schedule')));
      await tester.pumpAndSettle();
      final left = <String>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        left.add(call.method);
        return null;
      });
      addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(left, contains('SystemNavigator.pop'));
      await tester.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text('Enroll')));
      await settleStep(tester);
      expect(step(tester), 'Step 2 of 5 · Contact and address');
      await tester.pumpWidget(const SizedBox());
    });
  });
}
