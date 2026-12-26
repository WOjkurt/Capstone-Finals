import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sis_registrar_app/blocs/applications_bloc.dart';
import 'package:sis_registrar_app/blocs/dashboard_bloc.dart';
import 'package:sis_registrar_app/blocs/link_accounts_bloc.dart';
import 'package:sis_registrar_app/blocs/responses_bloc.dart';
import 'package:sis_registrar_app/models/enrollment_models.dart';
import 'package:sis_registrar_app/models/setup_models.dart';
import 'package:sis_registrar_app/repositories/enrollment_repository.dart';
import 'package:sis_registrar_app/utils/error_handler.dart';
import 'package:sis_registrar_app/utils/enrollment_export.dart';
import 'package:sis_registrar_app/utils/formatters.dart';
import 'package:sis_registrar_app/utils/process_response.dart';
import 'package:sis_registrar_app/views/applications_view.dart';
import 'package:sis_registrar_app/views/enrollment_view.dart';

/// The Enrollment page and its Process window together, on the real blocs and a made-up server.
const _anaId = 'aaaaaaaa-1111-4222-8333-444455556666';
const _benId = 'bbbbbbbb-1111-4222-8333-444455556666';

Map<String, dynamic> _answers(String first) => {
      'firstName': first,
      'lastName': 'Cruz',
      'dateOfBirth': '2005-03-14',
      'placeOfBirth': 'Cebu City',
      'sex': 'Female',
      'civilStatus': 'Single',
      'nationality': 'Filipino',
      'mobileNumber': '09171234567',
      'barangay': 'Pardo',
      'cityMunicipality': 'Cebu City',
      'province': 'Cebu',
      'zipCode': '6000',
      'lastSchoolAttended': 'Abellana NHS',
      'schoolAddress': 'Cebu City',
      'yearGraduated': '2024-01-01',
      'studentType': 1,
      'incomingCourse': 'BSIT',
      'academicYear': '2026-2027',
    };

class _Repo implements EnrollmentRepository {
  final form = _answers('Ana');
  List<Map<String, dynamic>> contacts = [];

  /// Set to hold the server's answer back until it completes.
  Completer<void>? answer;
  Object? refuse;
  bool listFails = false;
  Map<String, dynamic>? created;
  List<EnrollmentApplicationModel> apps = [];
  final loads = <String?>[];

  @override
  Future<List<EnrollmentResponseModel>> getUnprocessedResponses() async {
    if (listFails) throw ApiException(statusCode: 500, message: 'Server error');
    return [
      for (final (id, email, data) in [
        (_anaId, 'ana@example.com', {'form': form, 'contacts': contacts}),
        (_benId, 'ben@example.com', {'form': _answers('Ben'), 'contacts': const []}),
      ])
        if (created?['responseId'] != id)
          EnrollmentResponseModel.fromJson({
            'responseID': id,
            'timestamp': '2026-12-20T02:00:00Z',
            'emailAddress': email,
            'isProcessed': false,
            'data': data,
          }),
    ];
  }

  @override
  Future<void> createApplication({
    required String responseId,
    required int programId,
    required String termId,
    required EnrollmentFormModel form,
    required List<ContactModel> contacts,
  }) async {
    await answer?.future;
    if (refuse != null) throw refuse!;
    created = {
      'responseId': responseId,
      'program': programId,
      'term': termId,
      'form': form.toJson(),
      'contacts': [for (final c in contacts) c.toJson()],
    };
  }

  @override
  dynamic noSuchMethod(Invocation i) {
    if (i.memberName == #getApplications) {
      loads.add(i.positionalArguments.first as String?);
      return Future.value(apps);
    }
    if (i.memberName == #getApplicationById) {
      return Future.value(apps.firstWhere((a) => a.applicationId == i.positionalArguments.first));
    }
    if (i.memberName == #getApprovedApplications) return Future.value(<EnrollmentApplicationModel>[]);
    return super.noSuchMethod(i);
  }
}

class _Setup implements AcademicSetupRepository {
  @override
  Future<List<AcademicProgramModel>> getPrograms() async => const [
        AcademicProgramModel(programId: 1, programCode: 'BSCS', programName: 'Computer Science'),
        AcademicProgramModel(programId: 2, programCode: 'BSIT', programName: 'Information Technology'),
      ];

  @override
  Future<List<AcademicTermModel>> getTerms() async => const [
        AcademicTermModel(termId: 'old', schoolYear: '2024-2025', semester: 2),
        AcademicTermModel(termId: 'first', schoolYear: '2026-2027', semester: 1),
        AcademicTermModel(termId: 'open', schoolYear: '2026-2027', semester: 2, isActive: true, isEnrollmentOpen: true),
      ];

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

EnrollmentApplicationModel _app(String id, {int status = 1, String first = 'Cara', String? email, bool paid = false}) =>
    EnrollmentApplicationModel(
      applicationId: id,
      responseId: 'cccccccc-1',
      programId: 2,
      termId: 'open',
      status: status,
      studentUserId: status >= 4 ? 'u-$id' : null,
      createdAt: DateTime(2026, 12, 1),
      confirmedAt: status == 5 ? DateTime(2026, 12, 10) : null,
      schoolEmail: email,
      enrollmentFeePaid: paid,
      form: EnrollmentFormModel.fromJson(_answers(first)),
    );

void main() {
  setUpAll(() async {
    // The test font is twice as wide as the app's own, so widths are only true in Inter.
    final inter = FontLoader('Inter');
    for (final w in ['Regular', 'Medium', 'SemiBold', 'Bold']) {
      inter.addFont(Future.value(ByteData.view(File('assets/fonts/Inter-$w.ttf').readAsBytesSync().buffer)));
    }
    await inter.load();
  });

  Future<void> open(WidgetTester t, _Repo repo,
      {Size size = const Size(1600, 1400), EnrollmentLink? link, bool process = false}) async {
    t.view.physicalSize = size;
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(
      theme: ThemeData(fontFamily: 'Inter'),
      home: MultiBlocProvider(
        providers: [
          BlocProvider(create: (_) => ResponsesBloc(repo, _Setup())),
          BlocProvider(create: (_) => ApplicationsBloc(repo, _Setup())),
          BlocProvider(create: (_) => LinkAccountsBloc(repo, _Setup())),
          BlocProvider(create: (_) => DashboardBloc(repo)),
        ],
        child: EnrollmentView(link: link),
      ),
    ));
    await t.pumpAndSettle();
    if (!process) return;
    await t.tap(find.byKey(const ValueKey('process_$_anaId')));
    await t.pumpAndSettle();
  }

  Future<void> create(WidgetTester t) async {
    await t.tap(find.text('Create Application'));
    await t.pumpAndSettle();
  }

  /// Lets a message shown over a window run out, so its timer does not outlive the test.
  Future<void> clearMessage(WidgetTester t) => t.pumpAndSettle(const Duration(seconds: 21));

  final window = find.text('Process Enrollment Response');

  Finder field(String label) => find.widgetWithText(TextFormField, label, skipOffstage: false).first;

  // ── A8: the window waits for the server ───────────────────────────────────

  testWidgets('a refusal keeps the window, what was typed, and the new responses', (t) async {
    final repo = _Repo()..refuse = ApiException(statusCode: 400, message: 'This LRN belongs to another student.');
    await open(t, repo, process: true);
    await t.enterText(field('Incoming Course (Applicant Stated)'), 'typed by hand');
    await create(t);

    expect(window, findsOneWidget);
    expect(find.text('This LRN belongs to another student.'), findsOneWidget);
    expect(find.text('typed by hand'), findsOneWidget);
    expect(find.text('ben@example.com'), findsOneWidget, reason: 'the list behind still shows the others');

    repo.refuse = null;
    await create(t);
    expect(window, findsNothing);
    expect(repo.created!['form']['incomingCourse'], 'typed by hand');
    await clearMessage(t);
  });

  testWidgets('while the server is answering, the window cannot be closed or sent twice', (t) async {
    final repo = _Repo()..answer = Completer<void>();
    await open(t, repo, process: true);
    await create(t);

    expect(find.text('Creating…'), findsOneWidget);
    await t.tap(find.text('Cancel'), warnIfMissed: false);
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pumpAndSettle();
    expect(window, findsOneWidget);

    repo.answer!.complete();
    await t.pumpAndSettle();
    expect(window, findsNothing);
  });

  testWidgets('an application that was made is not called refused because the list could not reload', (t) async {
    final repo = _Repo();
    await open(t, repo, process: true);
    repo.listFails = true;
    await create(t);

    expect(window, findsNothing);
    expect(find.text('ana@example.com'), findsNothing);
    expect(find.text('ben@example.com'), findsOneWidget);
  });

  // ── H4: what happens after ────────────────────────────────────────────────

  testWidgets('after Process it says so, and the Pending row is there', (t) async {
    final repo = _Repo();
    await open(t, repo, process: true);
    final before = repo.loads.length;
    repo.apps = [_app('new', first: 'Ana')];
    await create(t);

    expect(find.text('Application created. It is now Pending.'), findsOneWidget);
    expect(repo.loads.length, greaterThan(before));
    expect(find.byKey(const ValueKey('approve_new')), findsOneWidget);
    expect(find.byKey(const ValueKey('process_$_anaId')), findsNothing);
  });

  // ── A9: the term and program applied for ──────────────────────────────────

  testWidgets('the window starts on the term applied for, not the first in the list', (t) async {
    final repo = _Repo();
    await open(t, repo, process: true);
    await create(t);
    expect((repo.created!['term'], repo.created!['program']), ('open', 2));
  });

  testWidgets('a course that is not ours has to be chosen', (t) async {
    final repo = _Repo()..form['incomingCourse'] = 'Marine Biology';
    await open(t, repo, process: true);
    await create(t);

    expect(repo.created, isNull);
    expect(find.text('Choose a program'), findsOneWidget);
    await clearMessage(t);
  });

  test('the term is found by school year, and never taken from another year', () {
    AcademicTermModel term(String id, String year, {bool active = false, bool open = false}) =>
        AcademicTermModel(termId: id, schoolYear: year, semester: 1, isActive: active, isEnrollmentOpen: open);
    final terms = [
      term('next', '2027-2028'),
      term('a', '2026-2027'),
      term('b', '2026-2027', active: true),
      term('c', '2026-2027', open: true),
    ];

    expect(termForAnswer(terms, '2026-2027')?.termId, 'c');
    expect(termForAnswer(terms, 'SY 2026 – 2027')?.termId, 'c');
    expect(termForAnswer(terms.take(3).toList(), '2026-2027')?.termId, 'b');
    expect(termForAnswer(terms.take(2).toList(), '2026-2027')?.termId, 'a');
    expect(termForAnswer(terms, '2025-2026'), isNull);
    expect(termForAnswer(terms, '')?.termId, 'c');
    expect(termForAnswer([terms[0], terms[1]], null), isNull);
  });

  test('a program is found by code or name, but not when two share the code', () {
    const it = AcademicProgramModel(programId: 1, programCode: 'BSIT', programName: 'Information Technology');
    const a = AcademicProgramModel(programId: 2, programCode: 'BTVTED', programName: 'Teacher', major: 'Automotive');
    const b = AcademicProgramModel(programId: 3, programCode: 'BTVTED', programName: 'Teacher', major: 'Electronics');

    expect(programForAnswer([it, a, b], ' bsit ')?.programId, 1);
    expect(programForAnswer([it, a, b], 'information technology')?.programId, 1);
    expect(programForAnswer([it, a, b], 'Teacher, Major in Electronics')?.programId, 3);
    expect(programForAnswer([it, a, b], 'BTVTED'), isNull);
    expect(programForAnswer([it, a, b], 'BSN'), isNull);
  });

  // ── E4: nothing the applicant wrote is dropped ────────────────────────────

  testWidgets('answers outside the lists are kept as written', (t) async {
    final repo = _Repo();
    repo.form.addAll({
      'civilStatus': 'Separated',
      'birthOrder': '2nd',
      'bloodType': 'O positive',
      'familyStatus': 'Lives with aunt',
      'gender': 'Woman',
    });
    await open(t, repo, process: true);
    await create(t);

    final form = repo.created!['form'] as Map;
    expect(
      [form['civilStatus'], form['birthOrder'], form['bloodType'], form['familyStatus'], form['gender']],
      ['Separated', '2nd', 'O positive', 'Lives with aunt', 'Woman'],
    );
  });

  testWidgets('a mother with no first name is asked for, not left out', (t) async {
    final repo = _Repo()
      ..contacts = [
        {'relationType': 2, 'firstName': '', 'lastName': 'Reyes', 'contactNo': '09170000002', 'occupation': 'Nurse'},
      ];
    await open(t, repo, process: true);
    await create(t);

    // Sent from the first tab; the window opens the tab the missing name is on.
    expect(repo.created, isNull);
    expect(find.text('Mother Details'), findsOneWidget);
    expect(find.text('Required'), findsOneWidget);

    await t.enterText(find.widgetWithText(TextFormField, 'First Name').at(1), 'Maria');
    await create(t);
    final mother = (repo.created!['contacts'] as List).single as Map;
    expect((mother['firstName'], mother['lastName'], mother['relationType']), ('Maria', 'Reyes', 2));
    await clearMessage(t);
  });

  testWidgets('an LRN that is not 12 digits stops the window and says so', (t) async {
    final repo = _Repo()..form['lrn'] = '12345';
    await open(t, repo, process: true);
    await create(t);

    expect(repo.created, isNull);
    expect(find.text('LRN must be 12 digits'), findsOneWidget);
    await t.enterText(field('LRN (Learner Reference No.)'), '1234-5678-9012');
    await create(t);
    expect(repo.created, isNotNull);
    await clearMessage(t);
  });

  test('an age is a whole number or nothing', () {
    expect([wholeNumberError(''), wholeNumberError(' 18 ')], [null, null]);
    expect([wholeNumberError('18 years'), wholeNumberError('1.5')], ['Numbers only', 'Numbers only']);
  });

  // ── H3: finding a new response ────────────────────────────────────────────

  testWidgets('a new response is found by email, reference and name', (t) async {
    await open(t, _Repo());
    for (final query in ['ANA@example', 'aaaaaaaa', 'Ana Cruz']) {
      await t.enterText(find.byType(TextField).first, query);
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('process_$_anaId')), findsOneWidget, reason: query);
      expect(find.byKey(const ValueKey('process_$_benId')), findsNothing, reason: query);
    }
    await t.enterText(find.byType(TextField).first, 'nobody');
    await t.pumpAndSettle();
    expect(find.text('No applications found matching "nobody"'), findsOneWidget);
  });

  testWidgets('new responses are part of All, not of a status or a filter', (t) async {
    final repo = _Repo()..apps = [_app('r', status: 3)];
    await open(t, repo);
    expect(find.byKey(const ValueKey('process_$_anaId')), findsOneWidget);

    await t.tap(find.widgetWithText(ChoiceChip, 'Rejected'));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('process_$_anaId')), findsNothing);
    expect(find.byKey(const ValueKey('review_button_r')), findsOneWidget);
  });

  // ── H6, H9, H10: what can be read and reached ─────────────────────────────

  testWidgets('at 1280 a long email covers nothing and the row menu can be clicked', (t) async {
    final repo = _Repo()
      ..apps = [
        _app('long', status: 5, first: 'Maria Concepcion Guadalupe Villanueva-Santibañez',
            email: 'mariaconcepcionguadalupe.villanuevasantibanez@dbtc-cebu.edu.ph'),
      ];
    // 1280 less the side menu.
    await open(t, repo, size: const Size(1032, 720));
    expect(t.takeException(), isNull);

    final menu = find.byKey(const ValueKey('more_long'));
    expect(t.getRect(menu).right, lessThan(1032 - 32));
    expect(t.getRect(find.text('Not paid')).right, lessThan(t.getRect(find.text('Dec 10, 2026')).left));
    await t.tap(menu);
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('withdraw_long')), findsOneWidget);
  });

  testWidgets('a very long name leaves the Review window its buttons', (t) async {
    final repo = _Repo()
      ..apps = [
        _app('long', status: 3, first: 'Maria Concepcion Guadalupe Villanueva-Santibañez Dela Peña-Montemayor y Fernandez de Cordoba',
            email: 'mariaconcepcionguadalupe.villanuevasantibanez.delapenamontemayor@dbtc-cebu.edu.ph'),
      ];
    await open(t, repo, size: const Size(1032, 720));
    await t.tap(find.byKey(const ValueKey('review_button_long')));
    await t.pumpAndSettle();

    expect(t.takeException(), isNull);
    final close = find.widgetWithIcon(IconButton, Icons.close);
    expect(t.getRect(close).right, lessThan((1032 + 800) / 2));
    expect(find.text('Mar 14, 2005'), findsOneWidget);
    await t.tap(close);
    await t.pumpAndSettle();
    expect(close, findsNothing);
  });

  testWidgets('a new response has no Confirmed date; the day it came sits by the reference', (t) async {
    await open(t, _Repo());
    final date = t.getRect(find.text('Dec 20, 2026').first);
    expect(date.right, lessThan(t.getRect(find.text('Program')).left));
  });

  test('dates kept as text read like the others', () {
    expect((formatDateText('2006-03-14'), formatDateText(null), formatDateText('unknown')),
        ('Mar 14, 2006', '—', 'unknown'));
    expect((formatYearText('2026-01-01'), formatYearText('2024'), formatYearText('')), ('2026', '2024', '—'));
  });

  // ── H7: the dashboard's cards ─────────────────────────────────────────────

  testWidgets('a card opens its own status with nothing left from the last search', (t) async {
    final repo = _Repo()..apps = [_app('p')];
    final link = EnrollmentLink();
    addTearDown(link.dispose);
    await open(t, repo, link: link);
    await t.tap(find.widgetWithText(ChoiceChip, 'Rejected'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField).first, 'someone else');

    link.open('pending');
    await t.pumpAndSettle();
    expect(repo.loads.last, 'pending');
    expect(find.text('someone else'), findsNothing);
    expect(find.byKey(const ValueKey('approve_p')), findsOneWidget);

    link.open(null);
    await t.pumpAndSettle();
    expect(repo.loads.last, isNull);
    expect(find.byKey(const ValueKey('process_$_anaId')), findsOneWidget);
  });

  // ── E3: Paid means the enrollment fee everywhere ──────────────────────────

  test('the export says what the Paid column says', () {
    String paid(EnrollmentApplicationModel a) =>
        enrollmentCsvRow(a, programLabel: 'BSIT', termLabel: 'T')[enrollmentCsvHeaders.indexOf('Paid')].toString();
    // A new applicant has no account yet and may well have paid.
    expect([paid(_app('a', paid: true)), paid(_app('b')), paid(_app('c', status: 4))], ['Paid', 'Not paid', 'Not paid']);
    expect(enrollmentScopeNote(filters: const EnrollmentListFilters(enrollmentFeePaid: false)), 'not paid');
  });
}
