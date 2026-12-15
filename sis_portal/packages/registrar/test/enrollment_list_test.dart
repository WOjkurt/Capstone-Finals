import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sis_registrar_app/blocs/applications_bloc.dart';
import 'package:sis_registrar_app/models/enrollment_models.dart';
import 'package:sis_registrar_app/models/setup_models.dart';
import 'package:sis_registrar_app/utils/file_download.dart';
import 'package:sis_registrar_app/views/applications_view.dart';

/// Records the events the screen sends, so what a click asks for can be read back.
class _Bloc extends Bloc<ApplicationsEvent, ApplicationsState> implements ApplicationsBloc {
  final List<ApplicationsEvent> seen = [];
  _Bloc(super.initialState) {
    on<ApplicationsEvent>((e, emit) => seen.add(e));
  }
}

EnrollmentApplicationModel row({
  String id = 'a1',
  int status = 4,
  String? studentUserId = 's1',
  bool unpaid = false,
  bool feePaid = true,
  String? unpaidFeeReason,
  DateTime? confirmedAt,
  String lastName = 'Cruz',
}) =>
    EnrollmentApplicationModel(
      applicationId: id,
      responseId: 'r1',
      programId: 1,
      termId: 't2',
      status: status,
      studentUserId: studentUserId,
      createdAt: DateTime(2026, 11, 20),
      hasUnpaidBalance: unpaid,
      enrollmentFeePaid: feePaid,
      unpaidFeeReason: unpaidFeeReason,
      confirmedAt: confirmedAt,
      form: EnrollmentFormModel(
        firstName: 'Ana', middleName: 'Santos', lastName: lastName, suffix: '', dateOfBirth: '2006-03-14',
        placeOfBirth: 'Cebu City', sex: 'Female', civilStatus: 'Single', nationality: 'Filipino',
        mobileNumber: '09189999999', barangay: 'Inayawan', cityMunicipality: 'Cebu City', province: 'Cebu',
        zipCode: '6000', lastSchoolAttended: 'Abellana NHS', schoolAddress: 'Cebu', programTrackStrand: 'STEM',
        yearGraduated: '2025-03-01', previousCollege: '', previousCourse: '', yearLevel: 3,
      ),
    );

void main() {
  late _Bloc bloc;

  Future<void> pump(
    WidgetTester tester,
    List<EnrollmentApplicationModel> rows, {
    EnrollmentListFilters filters = const EnrollmentListFilters(),
    List<EnrollmentResponseModel> responses = const [],
    void Function(EnrollmentResponseModel)? onProcessResponse,
    void Function(String, String)? onCreateLogin,
    void Function(String, String)? onOpenStudent,
  }) async {
    tester.view.physicalSize = const Size(2600, 1400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    bloc = _Bloc(ApplicationsLoaded(
      applications: rows,
      filters: filters,
      programs: const [
        AcademicProgramModel(programId: 1, programCode: 'BSIT', programName: 'Information Technology'),
        AcademicProgramModel(programId: 2, programCode: 'BSME', programName: 'Mechanical Engineering'),
      ],
      terms: const [
        AcademicTermModel(termId: 't2', schoolYear: '2026-2027', semester: 2),
        AcademicTermModel(termId: 't1', schoolYear: '2025-2026', semester: 1),
      ],
    ));
    addTearDown(bloc.close);
    await tester.pumpWidget(
      MaterialApp(
        home: BlocProvider<ApplicationsBloc>.value(
          value: bloc,
          child: ApplicationsView(
            pendingResponses: responses,
            onProcessResponse: onProcessResponse,
            onCreateLogin: onCreateLogin,
            onOpenStudent: onOpenStudent,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  // ── The reference an applicant is emailed ─────────────────────────────────

  testWidgets('a new response shows the reference the applicant was emailed', (tester) async {
    await pump(tester, const [], responses: [
      EnrollmentResponseModel(
        responseId: '7bc95cd0-1111-2222-3333-444444444444',
        timestamp: DateTime(2026, 12, 11),
        emailAddress: 'ana@example.com',
        isProcessed: false,
      ),
    ]);
    expect(find.text('7BC95CD0'), findsOneWidget);
  });

  testWidgets('quoting the reference finds the application after it was processed', (tester) async {
    final quoted = EnrollmentApplicationModel(
      applicationId: 'a9',
      responseId: '7bc95cd0-1111-2222-3333-444444444444',
      programId: 1,
      termId: 't2',
      status: 2,
      createdAt: DateTime(2026, 12, 11),
      form: row().form,
    );
    await pump(tester, [row(id: 'a1', lastName: 'Reyes'), quoted]);
    expect(find.text('Ana Santos Reyes'), findsOneWidget);
    expect(find.text('Ana Santos Cruz'), findsOneWidget);

    await tester.enterText(find.widgetWithText(TextField, 'Search name, program, status or reference'), '7bc95cd0');
    await tester.pumpAndSettle();

    expect(find.text('Ana Santos Reyes'), findsNothing);
    expect(find.text('Ana Santos Cruz'), findsOneWidget);
  });

  // ── The list the office prints and hands over ─────────────────────────────

  testWidgets('Export sends the rows on screen, with their filters named on the sheet',
      (tester) async {
    final downloads = <(String, String)>[];
    final original = downloadFile;
    downloadFile = (bytes, name, type) =>
        downloads.add((name, String.fromCharCodes(bytes)));
    addTearDown(() => downloadFile = original);

    await pump(
      tester,
      [
        row(id: 'a1', status: 5, confirmedAt: DateTime(2026, 11, 25), lastName: 'Cruz'),
        row(id: 'a2', status: 6, lastName: 'Reyes'),
      ],
      filters: const EnrollmentListFilters(schoolYear: '2026-2027', semester: 2),
    );

    await tester.tap(find.byKey(const ValueKey('open_enrollment_export_menu')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('export_enrollment_csv')));
    await tester.pumpAndSettle();

    expect(downloads, hasLength(1));
    final (name, csv) = downloads.single;
    expect(name, 'enrollment-list.csv');
    expect(csv, contains('Student,Program,Term,Status'));
    expect(csv, contains('Ana Santos Cruz'));
    expect(csv, contains('Ana Santos Reyes'));
    // Dates go out sortable, not in the page's reading format.
    expect(csv, contains('2026-11-25'));
    // The term is named, not left as an id nobody can look up.
    expect(csv, contains('BSIT'));
  });

  testWidgets('Export sends what the search box left, not the whole list', (tester) async {
    final downloads = <String>[];
    final original = downloadFile;
    downloadFile = (bytes, name, type) => downloads.add(String.fromCharCodes(bytes));
    addTearDown(() => downloadFile = original);

    await pump(tester, [
      row(id: 'a1', lastName: 'Cruz'),
      row(id: 'a2', lastName: 'Reyes'),
    ]);

    await tester.enterText(find.widgetWithText(TextField, 'Search name, program, status or reference'), 'reyes');
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('open_enrollment_export_menu')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('export_enrollment_csv')));
    await tester.pumpAndSettle();

    expect(downloads.single, contains('Reyes'));
    expect(downloads.single, isNot(contains('Cruz')));
  });

  testWidgets('an empty list says so instead of downloading an empty sheet', (tester) async {
    final downloads = <String>[];
    final original = downloadFile;
    downloadFile = (bytes, name, type) => downloads.add(name);
    addTearDown(() => downloadFile = original);

    await pump(tester, [row(id: 'a1', lastName: 'Cruz')]);
    await tester.enterText(
        find.widgetWithText(TextField, 'Search name, program, status or reference'), 'nobody');
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('open_enrollment_export_menu')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('export_enrollment_csv')));
    await tester.pumpAndSettle();

    expect(downloads, isEmpty);
    expect(find.text('Nothing to export. The list is empty.'), findsOneWidget);
  });

  // ── From a row to the student behind it ───────────────────────────────────

  testWidgets('a name with an account opens that student\'s record', (tester) async {
    final opened = <String>[];
    await pump(
      tester,
      [row(id: 'a1', studentUserId: 's1', lastName: 'Cruz')],
      onOpenStudent: (userId, name) => opened.add('$userId|$name'),
    );

    await tester.tap(find.byKey(const ValueKey('open_student_s1')));
    await tester.pumpAndSettle();

    // The SURNAME, not the full name. The student search matches the query against the first
    // name or the last name, each on its own, so a whole name matches nobody -- which is how
    // this reported that an account it had just linked to could not be found.
    expect(opened, ['s1|Cruz']);
  });

  testWidgets('a form with no login yet is not a record to open', (tester) async {
    await pump(
      tester,
      [row(id: 'a1', status: 1, studentUserId: null, lastName: 'Newcomer')],
      onOpenStudent: (_, _) {},
    );

    // The name is still there to read; it is simply not a link, because there is no student
    // record behind it until the login is created.
    expect(find.textContaining('Newcomer'), findsOneWidget);
    expect(find.byKey(const ValueKey('open_student_null')), findsNothing);
  });

  testWidgets('without a way to navigate, the names are plain text', (tester) async {
    await pump(tester, [row(id: 'a1', studentUserId: 's1')]);

    expect(find.byKey(const ValueKey('open_student_s1')), findsNothing);
    expect(find.textContaining('Cruz'), findsWidgets);
  });

  // ── Paid, which is a hold and not an amount ───────────────────────────────

  /// Kurt, 2026-12-11: everyone used to read "Paid" until Accounting put a hold on them. Paid is
  /// now Accounting's tick on the term's enrollment fee, so saying nothing is not saying paid.
  testWidgets('Paid reads Accounting\'s enrollment fee tick, for an applicant with no account too',
      (tester) async {
    await pump(tester, [
      row(id: 'a1', feePaid: true, lastName: 'Settled'),
      row(id: 'a2', feePaid: false, lastName: 'Owing'),
      row(id: 'a3', status: 1, studentUserId: null, feePaid: false, lastName: 'Newcomer'),
    ]);

    expect(find.text('Paid'), findsWidgets);
    expect(find.text('Not paid'), findsNWidgets(2));
  });

  testWidgets('Date Confirmed shows only once it is confirmed', (tester) async {
    await pump(tester, [
      row(id: 'a1', status: 5, confirmedAt: DateTime(2026, 11, 25), lastName: 'Done'),
      row(id: 'a2', lastName: 'NotYet'),
    ]);

    expect(find.text('Confirmed'), findsWidgets);   // the status badge
    expect(find.textContaining('25'), findsWidgets); // the date cell
  });

  // ── The two new actions ───────────────────────────────────────────────────

  testWidgets('Confirm asks first, then sends the event', (tester) async {
    await pump(tester, [row(id: 'a1')]);

    await tester.tap(find.byKey(const ValueKey('confirm_a1')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('confirm_enrollment_dialog')), findsOneWidget);
    // Nothing is sent until she says so.
    expect(bloc.seen.whereType<ConfirmEnrollmentEvent>(), isEmpty);

    await tester.tap(find.byKey(const ValueKey('confirm_enrollment_submit')));
    await tester.pumpAndSettle();
    expect(bloc.seen.whereType<ConfirmEnrollmentEvent>().single.applicationId, 'a1');
  });

  testWidgets('an unpaid balance warns but does not take the button away', (tester) async {
    await pump(tester, [row(id: 'a1', unpaid: true)]);

    await tester.tap(find.byKey(const ValueKey('confirm_a1')));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('confirm_unpaid_warning')), findsOneWidget);
    expect(find.textContaining('may not be lifted yet'), findsOneWidget);
    // Still hers to decide.
    expect(
        tester.widget<ElevatedButton>(find.byKey(const ValueKey('confirm_enrollment_submit'))).onPressed,
        isNotNull);
  });

  testWidgets('without the enrollment fee, Confirm waits for a reason and sends it', (tester) async {
    await pump(tester, [row(id: 'a1', feePaid: false)]);

    expect(find.byTooltip('Accounting has not recorded the enrollment fee'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('confirm_a1')));
    await tester.pumpAndSettle();

    final submit = find.byKey(const ValueKey('confirm_enrollment_submit'));
    final reason = find.byKey(const ValueKey('unpaid_fee_reason_field'));
    expect(tester.widget<ElevatedButton>(submit).onPressed, isNull);
    await tester.enterText(reason, '   ');
    await tester.pump();
    expect(tester.widget<ElevatedButton>(submit).onPressed, isNull);

    await tester.enterText(reason, ' Full scholar ');
    await tester.pump();
    await tester.tap(submit);
    await tester.pumpAndSettle();
    final sent = bloc.seen.whereType<ConfirmEnrollmentEvent>().single;
    expect((sent.applicationId, sent.unpaidFeeReason), ('a1', 'Full scholar'));
  });

  testWidgets('Approve asks for the same reason, because approving opens the login', (tester) async {
    await pump(tester, [row(id: 'a1', status: 1, studentUserId: null, feePaid: false)]);

    await tester.tap(find.byKey(const ValueKey('approve_a1')));
    await tester.pumpAndSettle();
    final submit = find.byKey(const ValueKey('approve_submit'));
    expect(tester.widget<ElevatedButton>(submit).onPressed, isNull);

    await tester.enterText(find.byKey(const ValueKey('unpaid_fee_reason_field')), ' Full scholar ');
    await tester.pump();
    await tester.tap(submit);
    await tester.pumpAndSettle();
    final sent = bloc.seen.whereType<ApproveApplicationEvent>().single;
    expect((sent.applicationId, sent.unpaidFeeReason), ('a1', 'Full scholar'));
  });

  testWidgets('a paid applicant is approved, and a reason given once is not asked for again', (tester) async {
    await pump(tester, [
      row(id: 'a1', status: 1, studentUserId: null),
      row(id: 'a2', feePaid: false, unpaidFeeReason: 'Full scholar', lastName: 'Scholar'),
    ]);

    for (final button in ['approve_a1', 'confirm_a2']) {
      await tester.tap(find.byKey(ValueKey(button)));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('unpaid_fee_reason_field')), findsNothing, reason: button);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
    }
  });

  testWidgets('a paid student gets no warning', (tester) async {
    await pump(tester, [row(id: 'a1', unpaid: false)]);

    await tester.tap(find.byKey(const ValueKey('confirm_a1')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('confirm_unpaid_warning')), findsNothing);
    expect(find.byKey(const ValueKey('unpaid_fee_reason_field')), findsNothing);
  });

  testWidgets('Withdraw says it is one term, not the school, and passes the reason', (tester) async {
    await pump(tester, [row(id: 'a1', status: 5, confirmedAt: DateTime(2026, 11, 25))]);

    // Withdraw lives behind the row's overflow: it cannot be undone, so it is a click further
    // off than the step the row is actually asking for.
    await tester.tap(find.byKey(const ValueKey('more_a1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('withdraw_a1')));
    await tester.pumpAndSettle();
    expect(find.textContaining('not a student leaving the school'), findsOneWidget);

    await tester.enterText(find.byKey(const ValueKey('withdraw_reason_field')), '  Transferred  ');
    await tester.tap(find.byKey(const ValueKey('withdraw_enrollment_submit')));
    await tester.pumpAndSettle();

    final sent = bloc.seen.whereType<WithdrawEnrollmentEvent>().single;
    expect((sent.applicationId, sent.reason), ('a1', 'Transferred'));
  });

  testWidgets('the buttons follow what the row can actually do', (tester) async {
    await pump(tester, [
      row(id: 'pending', status: 1),
      row(id: 'active', status: 4),
      row(id: 'confirmed', status: 5),
      row(id: 'withdrawn', status: 6),
      row(id: 'rejected', status: 3),
    ]);

    // The row's next step is its button. Only a student who exists and is not yet confirmed
    // can be confirmed, and only a pending application can be approved.
    expect(find.byKey(const ValueKey('confirm_active')), findsOneWidget);
    expect(find.byKey(const ValueKey('approve_pending')), findsOneWidget);
    for (final id in ['pending', 'confirmed', 'withdrawn', 'rejected']) {
      expect(find.byKey(ValueKey('confirm_$id')), findsNothing, reason: '$id should not offer Confirm');
    }

    // A confirmed enrollment prints its Official Enrollment Sheet; nothing else has one yet.
    expect(find.byKey(const ValueKey('print_sheet_confirmed')), findsOneWidget);
    for (final id in ['pending', 'active', 'withdrawn', 'rejected']) {
      expect(find.byKey(ValueKey('print_sheet_$id')), findsNothing, reason: '$id has no sheet to print');
    }

    // Everything else is behind the row's overflow, so it has to be opened to be seen. A
    // rejected application was never an enrollment, and a withdrawn one is already undone.
    Future<void> openMore(String id) async {
      await tester.tap(find.byKey(ValueKey('more_$id')));
      await tester.pumpAndSettle();
    }

    for (final id in ['active', 'confirmed']) {
      await openMore(id);
      expect(find.byKey(ValueKey('withdraw_$id')), findsOneWidget, reason: '$id should offer Withdraw');
      // Only a confirmed enrollment has a confirmation email to send again.
      expect(find.byKey(ValueKey('resend_email_$id')), id == 'confirmed' ? findsOneWidget : findsNothing);
      await tester.tapAt(const Offset(5, 5)); // close the menu
      await tester.pumpAndSettle();
    }

    // Nothing is left to do to these two, so they have no overflow at all.
    for (final id in ['rejected', 'withdrawn']) {
      expect(find.byKey(ValueKey('more_$id')), findsNothing, reason: '$id should offer nothing more');
    }
  });

  // ── The filter bar ────────────────────────────────────────────────────────

  testWidgets('filters start collapsed and open on request', (tester) async {
    await pump(tester, [row()]);

    expect(find.byKey(const ValueKey('filter_school_year')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('toggle_enrollment_filters')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('filter_school_year')), findsOneWidget);
    expect(find.byKey(const ValueKey('filter_paid')), findsOneWidget);
    expect(find.textContaining('keeps no money figures'), findsOneWidget);
  });

  testWidgets('choosing a filter reloads with it, and keeps the status chip', (tester) async {
    await pump(tester, [row()], filters: const EnrollmentListFilters());

    await tester.tap(find.byKey(const ValueKey('toggle_enrollment_filters')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('filter_paid')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Not paid').last);
    await tester.pumpAndSettle();

    final load = bloc.seen.whereType<LoadApplications>().last;
    expect(load.filters.hasUnpaidBalance, isTrue);
  });

  testWidgets('a narrowed list says so, and can be cleared in one click', (tester) async {
    await pump(tester, [row()],
        filters: const EnrollmentListFilters(hasUnpaidBalance: true, semester: 2, schoolYear: '2026-2027'));

    // Three filters on: the count is there so a narrowed list cannot pass for the whole list.
    expect(find.text('Filters (3)'), findsOneWidget);
    expect(find.byKey(const ValueKey('enrollment_filters_note')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('clear_enrollment_filters')));
    await tester.pumpAndSettle();
    expect(bloc.seen.whereType<LoadApplications>().last.filters.isEmpty, isTrue);
  });

  testWidgets('changing the status chip keeps the other filters', (tester) async {
    await pump(tester, [row()], filters: const EnrollmentListFilters(programId: 2));

    await tester.tap(find.text('Confirmed').first);
    await tester.pumpAndSettle();

    final load = bloc.seen.whereType<LoadApplications>().last;
    expect((load.statusFilter, load.filters.programId), ('confirmed', 2));
  });

  // ── The three tabs, now one list ──────────────────────────────────────────

  testWidgets('an unprocessed form response is a row in the same list', (tester) async {
    EnrollmentResponseModel? processed;
    await pump(
      tester,
      [row(id: 'a1')],
      responses: [
        EnrollmentResponseModel(
          responseId: 'r9',
          timestamp: DateTime(2026, 11, 28),
          emailAddress: 'newcomer@example.com',
          isProcessed: false,
        )
      ],
      onProcessResponse: (r) => processed = r,
    );

    expect(find.text('newcomer@example.com'), findsOneWidget);
    // It has no program, term or year level yet -- those are chosen while processing it --
    // so the cells are dashes rather than invented values.
    expect(find.text('New response'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('process_r9')));
    await tester.pumpAndSettle();
    expect(processed?.responseId, 'r9');
  });

  testWidgets('a page holding only responses does not claim to be empty', (tester) async {
    await pump(
      tester,
      const [],
      responses: [
        EnrollmentResponseModel(
          responseId: 'r9',
          timestamp: DateTime(2026, 11, 28),
          emailAddress: 'only@example.com',
          isProcessed: false,
        )
      ],
      onProcessResponse: (_) {},
    );

    expect(find.text('No Applications Found'), findsNothing);
    expect(find.text('only@example.com'), findsOneWidget);
  });

  testWidgets('Create login is a row action on an approved application', (tester) async {
    final created = <(String, String)>[];
    await pump(
      tester,
      [row(id: 'a1', status: 2)],
      onCreateLogin: (id, email) => created.add((id, email)),
    );

    await tester.tap(find.byKey(const ValueKey('create_login_a1')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('create_login_dialog')), findsOneWidget);

    await tester.enterText(
        find.byKey(const ValueKey('create_login_email_field')), ' ana.cruz@dbtc-cebu.edu.ph ');
    await tester.tap(find.byKey(const ValueKey('create_login_submit')));
    await tester.pumpAndSettle();

    expect(created.single, ('a1', 'ana.cruz@dbtc-cebu.edu.ph'));
  });

  testWidgets('Create login refuses an empty email instead of creating a nameless account',
      (tester) async {
    final created = <(String, String)>[];
    await pump(tester, [row(id: 'a1', status: 2)], onCreateLogin: (id, e) => created.add((id, e)));

    await tester.tap(find.byKey(const ValueKey('create_login_a1')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('create_login_email_field')), '   ');
    await tester.tap(find.byKey(const ValueKey('create_login_submit')));
    await tester.pumpAndSettle();

    expect(created, isEmpty);
    expect(find.byKey(const ValueKey('create_login_dialog')), findsOneWidget);  // stays open
  });

  testWidgets('Create login only appears where a login is actually the next step', (tester) async {
    await pump(
      tester,
      [row(id: 'pending', status: 1), row(id: 'approved', status: 2), row(id: 'active', status: 4)],
      onCreateLogin: (_, __) {},
    );

    expect(find.byKey(const ValueKey('create_login_approved')), findsOneWidget);
    expect(find.byKey(const ValueKey('create_login_pending')), findsNothing);
    expect(find.byKey(const ValueKey('create_login_active')), findsNothing);
  });

  // ── The filters object itself ─────────────────────────────────────────────

  test('clearing a filter is not the same as leaving it alone', () {
    const f = EnrollmentListFilters(semester: 2, programId: 1);

    // copyWith(null) keeps, because null is also a real "not chosen" value.
    expect(f.copyWith().semester, 2);
    expect(f.copyWith(semester: null).semester, 2);
    // Clearing needs to say so.
    expect(f.copyWith(clearSemester: true).semester, isNull);
    expect(f.copyWith(clearSemester: true).programId, 1);

    expect(const EnrollmentListFilters().isEmpty, isTrue);
    expect(const EnrollmentListFilters(search: '   ').isEmpty, isTrue);
    expect(f.count, 2);
  });
}
