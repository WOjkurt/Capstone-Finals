import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sis_registrar_app/injection.dart';
import 'package:sis_registrar_app/models/grading_models.dart';
import 'package:sis_registrar_app/models/hold_models.dart';
import 'package:sis_registrar_app/models/payment_models.dart';
import 'package:sis_registrar_app/repositories/accounting_repository.dart';
import 'package:sis_registrar_app/repositories/hold_repository.dart';
import 'package:sis_registrar_app/repositories/payment_repository.dart';
import 'package:sis_registrar_app/utils/error_handler.dart';
import 'package:sis_registrar_app/views/accounting_view.dart';
import 'package:sis_registrar_app/views/main_layout_view.dart';
import 'role_permissions.dart';

class FakeAccountingRepository implements AccountingRepository {
  /// Every query the screen actually sent, so a test can tell one debounced search from four.
  final queries = <String>[];
  bool returnEmpty = false;

  @override
  Future<List<UserSearchResultModel>> searchStudents(String query) async {
    queries.add(query);
    if (returnEmpty) return const [];
    return const [
      UserSearchResultModel(
        userId: 's1',
        firstname: 'Juan',
        lastname: 'Dela Cruz',
        email: 'juan@dbtc-cebu.edu.ph',
        role: 5,
        programCode: 'BSIT',
        yearLevel: 2,
        studentId: '25060208',
        hasSignedIn: true,
      ),
    ];
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class FakeHoldRepository implements HoldRepository {
  List<EnrollmentHold> holds = const [];

  /// When set, answers in place of [holds], so a test can make one student slow or failing.
  Future<List<EnrollmentHold>> Function(String userId)? answer;
  final added = <String>[];

  @override
  Future<List<EnrollmentHold>> forStudent(String userId) async =>
      answer != null ? answer!(userId) : List.of(holds);

  @override
  Future<EnrollmentHold> add(String userId, {required String reason, String? note}) async {
    added.add(userId);
    final hold = EnrollmentHold(holdId: 'h-$userId', reason: reason, reasonLabel: 'Unpaid balance', isOpen: true);
    holds = [...holds, hold];
    return hold;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class FakePaymentRepository implements PaymentRepository {
  List<PaymentStatus> stored = const [];
  final saves = <Map<String, dynamic>>[];

  @override
  Future<List<PaymentTerm>> terms() async => const [
        PaymentTerm(termId: 't2', schoolYear: '2026-2027', semester: 2, isActive: false),
        PaymentTerm(termId: 't1', schoolYear: '2026-2027', semester: 1, isActive: true),
      ];

  /// When set, answers in place of [stored], per student.
  Future<List<PaymentStatus>> Function(String userId)? answer;

  @override
  Future<List<PaymentStatus>> forStudent(String userId) async =>
      answer != null ? answer!(userId) : List.of(stored);

  /// The New enrollees list. Juan is on it, so the screen opens with somebody to choose.
  TermEnrollees enrolleesResult = const TermEnrollees(enrollees: [
    TermEnrollee(
      applicationId: 'a1',
      userId: 's1',
      firstname: 'Juan',
      lastname: 'Dela Cruz',
      studentId: '25060208',
      programCode: 'BSIT',
      yearLevel: 2,
      isReturning: true,
      stageLabel: 'Waiting for the fee',
    ),
  ]);
  final enrolleeTerms = <String>[];

  /// When set, answers the New enrollees list in place of [enrolleesResult].
  Future<TermEnrollees> Function(String termId)? enrolleesAnswer;

  @override
  Future<TermEnrollees> enrollees(String termId) async {
    enrolleeTerms.add(termId);
    if (enrolleesAnswer != null) return enrolleesAnswer!(termId);
    return enrolleesResult;
  }

  final applicationFees = <(String, bool)>[];
  Object? refuseApplicationFee;

  @override
  Future<void> saveApplicationFee(String applicationId, {required bool paid}) async {
    if (refuseApplicationFee != null) throw refuseApplicationFee!;
    applicationFees.add((applicationId, paid));
  }

  @override
  Future<PaymentStatus> save(
    String userId, {
    required String termId,
    String? paymentForm,
    String? plan,
    required bool enrollmentFeePaid,
    String? note,
  }) async {
    saves.add({
      'userId': userId,
      'termId': termId,
      'paymentForm': paymentForm,
      'plan': plan,
      'enrollmentFeePaid': enrollmentFeePaid,
      'note': note,
    });
    final saved = PaymentStatus(
      paymentStatusId: 'p1',
      userId: userId,
      termId: termId,
      termLabel: termId == 't1' ? '2026-2027 (1st Sem)' : '2026-2027 (2nd Sem)',
      paymentForm: paymentForm,
      paymentFormLabel: PaymentForms.label(paymentForm),
      plan: plan,
      planLabel: PaymentPlans.label(plan),
      enrollmentFeePaid: enrollmentFeePaid,
      note: note,
      recordedByName: 'Ana Cashier',
    );
    stored = [saved];
    return saved;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

late FakePaymentRepository payments;
late FakeHoldRepository holds;
late FakeAccountingRepository accounting;

Future<void> _mount(WidgetTester tester, int role) async {
  await getIt.reset();
  getIt.allowReassignment = true;
  getIt.registerSingleton<AccountingRepository>(accounting);
  getIt.registerSingleton<HoldRepository>(holds);
  getIt.registerSingleton<PaymentRepository>(payments);

  tester.view.physicalSize = const Size(1600, 2000);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);

  await tester.pumpWidget(MaterialApp(home: Scaffold(body: AccountingView(role: role))));
  await tester.pumpAndSettle();
}

Future<void> pumpAccounting(WidgetTester tester, {int role = 7}) async {
  await _mount(tester, role);
  await tester.tap(find.text('Dela Cruz, Juan'));
  await tester.pumpAndSettle();
}

/// The screen as it opens, with nothing found and nobody selected -- both empty states at once.
Future<void> pumpAccountingEmpty(WidgetTester tester, {int role = 7}) async {
  accounting.returnEmpty = true;
  await _mount(tester, role);
}

/// The whole-student-body search lives on the second tab since the New enrollees list (13 Dec).
Future<void> showAllStudents(WidgetTester tester) async {
  await tester.tap(find.text('All students'));
  await tester.pumpAndSettle();
}

Future<void> choose(WidgetTester tester, String key, String label) async {
  await tester.ensureVisible(find.byKey(ValueKey(key)));
  await tester.tap(find.byKey(ValueKey(key)));
  await tester.pumpAndSettle();
  await tester.tap(find.text(label).last);
  await tester.pumpAndSettle();
}

void main() {
  setUp(() {
    payments = FakePaymentRepository();
    holds = FakeHoldRepository();
    accounting = FakeAccountingRepository();
  });

  testWidgets('the form asks what was settled and never an amount', (tester) async {
    await pumpAccounting(tester);

    expect(find.byKey(const ValueKey('payment_term')), findsOneWidget);
    expect(find.byKey(const ValueKey('payment_form')), findsOneWidget);
    expect(find.byKey(const ValueKey('payment_plan')), findsOneWidget);
    expect(find.byKey(const ValueKey('enrollment_fee_paid')), findsOneWidget);

    // The whole design in one assertion: no box asks for money.
    for (final word in ['Amount', 'Balance', 'Total', '₱']) {
      expect(find.textContaining(word), findsNothing, reason: '"$word" has no place on this screen');
    }
  });

  testWidgets('the current term is chosen to begin with', (tester) async {
    await pumpAccounting(tester);
    await tester.tap(find.byKey(const ValueKey('save_payment')));
    await tester.pumpAndSettle();

    // t1 is the active term, even though t2 sorts first.
    expect(payments.saves.single['termId'], 't1');
  });

  testWidgets('Accounting ticks what is settled and it is sent', (tester) async {
    await pumpAccounting(tester);

    await choose(tester, 'payment_form', 'GCash');
    await choose(tester, 'payment_plan', 'Paid in full');
    await tester.ensureVisible(find.byKey(const ValueKey('enrollment_fee_paid')));
    await tester.tap(find.byKey(const ValueKey('enrollment_fee_paid')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('save_payment')));
    await tester.pumpAndSettle();

    final sent = payments.saves.single;
    expect(sent['paymentForm'], PaymentForms.gcash);
    expect(sent['plan'], PaymentPlans.fullSemester);
    expect(sent['enrollmentFeePaid'], true);
    expect(sent.containsKey('amount'), isFalse);
  });

  /// The natural assumption is that recording payment releases the student. It does not, and the
  /// screen has to say so rather than let the clerk walk away believing it.
  testWidgets('saving while a hold is open says the hold is still there', (tester) async {
    holds.holds = const [
      EnrollmentHold(
        holdId: 'h1',
        reason: EnrollmentHoldReasons.unpaidBalance,
        reasonLabel: 'Unpaid balance',
        isOpen: true,
      ),
    ];
    await pumpAccounting(tester);

    await choose(tester, 'payment_plan', 'Paid in full');
    await tester.tap(find.byKey(const ValueKey('save_payment')));
    await tester.pumpAndSettle();

    expect(find.textContaining('hold is still in place'), findsOneWidget);
    // And it really is: nothing was asked of the hold repository.
    expect(holds.holds.single.isOpen, isTrue);
  });

  testWidgets('what is already recorded shows when the student is opened', (tester) async {
    payments.stored = const [
      PaymentStatus(
        paymentStatusId: 'p1',
        userId: 's1',
        termId: 't1',
        termLabel: '2026-2027 (1st Sem)',
        paymentForm: PaymentForms.cheque,
        paymentFormLabel: 'Cheque',
        plan: PaymentPlans.installment,
        planLabel: 'Installment',
        enrollmentFeePaid: true,
        note: 'Second instalment due January',
        recordedByName: 'Ana Cashier',
      ),
    ];
    await pumpAccounting(tester);

    expect(find.text('Cheque'), findsWidgets);
    expect(find.text('Installment'), findsWidgets);
    expect(find.text('Second instalment due January'), findsOneWidget);
    expect(find.textContaining('Recorded by Ana Cashier'), findsOneWidget);
    expect(find.text('Update'), findsOneWidget);
  });

  /// Switching term must show THAT term's record, not whatever was last on screen.
  testWidgets('changing term does not carry the other term answers over', (tester) async {
    payments.stored = const [
      PaymentStatus(
        paymentStatusId: 'p1',
        userId: 's1',
        termId: 't1',
        termLabel: '2026-2027 (1st Sem)',
        paymentForm: PaymentForms.cheque,
        paymentFormLabel: 'Cheque',
        plan: PaymentPlans.installment,
        planLabel: 'Installment',
        enrollmentFeePaid: true,
        recordedByName: 'Ana Cashier',
      ),
    ];
    await pumpAccounting(tester);
    expect(find.text('Update'), findsOneWidget);

    await choose(tester, 'payment_term', '2026-2027 (2nd Sem)');

    // Nothing recorded for the second semester, so the form is empty and offers to record.
    expect(find.text('Record payment'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('save_payment')));
    await tester.pumpAndSettle();

    final sent = payments.saves.single;
    expect(sent['termId'], 't2');
    expect(sent['paymentForm'], isNull);
    expect(sent['plan'], isNull);
    expect(sent['enrollmentFeePaid'], false);
  });

  testWidgets('nothing to print until something is recorded', (tester) async {
    await pumpAccounting(tester);
    expect(find.byKey(const ValueKey('print_payment_slip')), findsNothing);

    await choose(tester, 'payment_plan', 'Paid in full');
    await tester.tap(find.byKey(const ValueKey('save_payment')));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('print_payment_slip')), findsOneWidget);
  });

  group('who gets the screen', () {
    test('Accounting sees it and nothing else', () {
      final items = MainLayoutView.buildNavItems(accountingPermissions);
      expect(items, hasLength(1));
      expect(items.single['title'], 'Student accounts');
    });

    test('the Registrar can reach it too, so there is one record and not a copy', () {
      final titles = MainLayoutView.buildNavItems(registrarPermissions)
          .map((i) => i['title'])
          .toList();
      expect(titles, contains('Student accounts'));
      expect(titles, contains('Enrollment'));
    });
  });

  group('the screen matches the rest of the system', () {
    testWidgets('before searching, the panel says what to do instead of sitting empty', (tester) async {
      await pumpAccountingEmpty(tester);
      await showAllStudents(tester);

      expect(find.textContaining('Search for a student'), findsOneWidget);
      expect(find.textContaining('Choose a student'), findsOneWidget);
    });

    testWidgets('typing searches on its own, after the house 300ms wait', (tester) async {
      await pumpAccountingEmpty(tester);
      await showAllStudents(tester);

      await tester.enterText(find.byType(TextField).first, 'dela');
      await tester.pump(const Duration(milliseconds: 100));
      // Still inside the debounce: nothing has been asked for beyond the initial empty search.
      expect(accounting.queries.length, 1);

      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      expect(accounting.queries.last, 'dela');
    });

    testWidgets('a burst of typing sends one search, for the final text', (tester) async {
      await pumpAccountingEmpty(tester);
      await showAllStudents(tester);

      for (final q in ['d', 'de', 'del', 'dela']) {
        await tester.enterText(find.byType(TextField).first, q);
        await tester.pump(const Duration(milliseconds: 60));
      }
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();

      expect(accounting.queries.length, 2, reason: 'the initial load, then one for the burst');
      expect(accounting.queries.last, 'dela');
    });

    testWidgets('the export menu offers the spreadsheet and the printable list', (tester) async {
      await pumpAccounting(tester);

      await tester.tap(find.byKey(const ValueKey('open_export_menu')));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('export_term_csv')), findsOneWidget);
      expect(find.byKey(const ValueKey('print_term_report')), findsOneWidget);
    });
  });

  group('the Registrar reads and records nothing', () {
    testWidgets('no save button, and the form cannot be typed into', (tester) async {
      await pumpAccounting(tester, role: 2);

      expect(find.byKey(const ValueKey('save_payment')), findsNothing);
      expect(find.byKey(const ValueKey('read_only_notice')), findsOneWidget);

      // A disabled dropdown is one whose onChanged is null -- that is what stops a reader
      // filling in a form the API would then refuse.
      final form = tester.widget<DropdownButtonFormField<String>>(
          find.byKey(const ValueKey('payment_form')));
      expect(form.onChanged, isNull);
      final plan = tester.widget<DropdownButtonFormField<String>>(
          find.byKey(const ValueKey('payment_plan')));
      expect(plan.onChanged, isNull);
      final fee = tester.widget<CheckboxListTile>(
          find.byKey(const ValueKey('enrollment_fee_paid')));
      expect(fee.onChanged, isNull);
    });

    testWidgets('but still sees what Accounting entered, and who entered it', (tester) async {
      payments.stored = const [
        PaymentStatus(
          paymentStatusId: 'p1',
          userId: 's1',
          termId: 't1',
          termLabel: '2026-2027 (1st Sem)',
          paymentForm: PaymentForms.cash,
          paymentFormLabel: 'Cash',
          plan: PaymentPlans.fullSemester,
          planLabel: 'Full semester',
          enrollmentFeePaid: true,
          recordedByName: 'Ana Cashier',
        ),
      ];
      await pumpAccounting(tester, role: 2);

      // The record itself is the whole reason the Registrar opens this screen.
      expect(find.textContaining('Recorded by Ana Cashier'), findsOneWidget);
      expect(find.byKey(const ValueKey('print_payment_slip')), findsOneWidget);
      expect(find.byKey(const ValueKey('save_payment')), findsNothing);
    });

    testWidgets('Accounting keeps the save button', (tester) async {
      await pumpAccounting(tester, role: 7);

      expect(find.byKey(const ValueKey('save_payment')), findsOneWidget);
      expect(find.byKey(const ValueKey('read_only_notice')), findsNothing);
    });

    testWidgets('an Admin reads only as well, having no fallback here', (tester) async {
      await pumpAccounting(tester, role: 1);

      expect(find.byKey(const ValueKey('save_payment')), findsNothing);
      expect(find.byKey(const ValueKey('read_only_notice')), findsOneWidget);
    });
  });

  group('New enrollees (13 Dec)', () {
    TermEnrollee enrollee(String id, String last,
            {String program = 'BSIT', int year = 1, bool returning = false, bool paid = false}) =>
        TermEnrollee(
          applicationId: 'a-$id',
          userId: id,
          firstname: 'Test',
          lastname: last,
          programCode: program,
          yearLevel: year,
          isReturning: returning,
          enrollmentFeePaid: paid,
          stageLabel: paid ? 'Ready for the Registrar to confirm' : 'Waiting for the fee',
        );

    void seed() {
      payments.enrolleesResult = TermEnrollees(enrollees: [
        enrollee('e1', 'Abella', program: 'BSIT', year: 1),
        enrollee('e2', 'Bautista', program: 'BSME', year: 1, paid: true),
        enrollee('e3', 'Cortes', program: 'BSIT', year: 3, returning: true),
      ]);
    }

    testWidgets('the screen opens on this term\'s enrollees, not the whole school', (tester) async {
      seed();
      await _mount(tester, 7);

      expect(payments.enrolleeTerms, ['t1'], reason: 'the active term, loaded once');
      expect(find.text('Abella, Test'), findsOneWidget);
      expect(find.text('Bautista, Test'), findsOneWidget);
      expect(find.text('Cortes, Test'), findsOneWidget);
      expect(find.text('3 shown · 2 not paid'), findsOneWidget);
    });

    const newcomer = TermEnrollee(
        applicationId: 'a-new', firstname: 'Ana', lastname: 'Newcomer', programCode: 'BSIT', stageLabel: 'Waiting for the fee');

    testWidgets('a new applicant with no account can have the enrollment fee ticked, and only that', (tester) async {
      payments.enrolleesResult = const TermEnrollees(enrollees: [newcomer]);
      await _mount(tester, 7);

      await tester.tap(find.text('Newcomer, Ana'));
      await tester.pumpAndSettle();
      expect(find.text('Ana Newcomer'), findsOneWidget);
      expect(find.byKey(const ValueKey('payment_form')), findsNothing);
      expect(find.text('Place unpaid balance hold'), findsNothing);

      await tester.tap(find.byKey(const ValueKey('applicant_fee_paid')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('save_applicant_fee')));
      await tester.pumpAndSettle();

      expect(payments.applicationFees, [('a-new', true)]);
      expect(payments.enrolleeTerms.length, 2, reason: 'the list reloads, so the row turns Paid');
    });

    testWidgets('the Registrar reads an applicant\'s fee and cannot change it', (tester) async {
      payments.enrolleesResult = const TermEnrollees(enrollees: [newcomer]);
      await _mount(tester, 2);
      await tester.tap(find.text('Newcomer, Ana'));
      await tester.pumpAndSettle();

      expect(tester.widget<CheckboxListTile>(find.byKey(const ValueKey('applicant_fee_paid'))).onChanged, isNull);
      expect(find.byKey(const ValueKey('save_applicant_fee')), findsNothing);
    });

    testWidgets('filtering by fee shows only the ones still to pay', (tester) async {
      seed();
      await _mount(tester, 7);

      await choose(tester, 'enrollees_fee', 'Not paid');

      expect(find.text('Abella, Test'), findsOneWidget);
      expect(find.text('Cortes, Test'), findsOneWidget);
      expect(find.text('Bautista, Test'), findsNothing);
    });

    testWidgets('program, year and new-or-returning narrow it too', (tester) async {
      seed();
      await _mount(tester, 7);

      await choose(tester, 'enrollees_program', 'BSIT');
      expect(find.text('Bautista, Test'), findsNothing);

      await choose(tester, 'enrollees_type', 'Returning');
      expect(find.text('Abella, Test'), findsNothing);
      expect(find.text('Cortes, Test'), findsOneWidget);

      await choose(tester, 'enrollees_year', 'Year 1');
      expect(find.text('No enrollees match these filters.'), findsOneWidget);
    });

    testWidgets('the search box narrows by name', (tester) async {
      seed();
      await _mount(tester, 7);

      await tester.enterText(find.byKey(const ValueKey('enrollees_search')), 'cort');
      await tester.pumpAndSettle();

      expect(find.text('Cortes, Test'), findsOneWidget);
      expect(find.text('Abella, Test'), findsNothing);
    });

    testWidgets('choosing an enrollee opens their payment form', (tester) async {
      seed();
      await _mount(tester, 7);

      await tester.tap(find.text('Abella, Test'));
      await tester.pumpAndSettle();

      expect(find.text('Test Abella'), findsOneWidget);
      expect(find.byKey(const ValueKey('payment_term')), findsOneWidget);
    });

    testWidgets('ticking the fee reloads the list, so the row turns Paid', (tester) async {
      await pumpAccounting(tester);
      expect(payments.enrolleeTerms.length, 1);

      await tester.ensureVisible(find.byKey(const ValueKey('enrollment_fee_paid')));
      await tester.tap(find.byKey(const ValueKey('enrollment_fee_paid')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('save_payment')));
      await tester.pumpAndSettle();

      expect(payments.enrolleeTerms.length, 2);
    });

    /// The filters sit two to a row in a panel as narrow as 260px; a laptop must not overflow.
    for (final width in [1024.0, 1280.0]) {
      testWidgets('the list and its filters fit a ${width.toInt()}px laptop', (tester) async {
        seed();
        await getIt.reset();
        getIt.allowReassignment = true;
        getIt.registerSingleton<AccountingRepository>(accounting);
        getIt.registerSingleton<HoldRepository>(holds);
        getIt.registerSingleton<PaymentRepository>(payments);
        tester.view.physicalSize = Size(width - 240, 680); // minus the side menu
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        await tester.pumpWidget(MaterialApp(home: Scaffold(body: AccountingView(role: 7))));
        await tester.pumpAndSettle();
        await choose(tester, 'enrollees_fee', 'Not paid');

        expect(tester.takeException(), isNull);
        expect(find.text('Abella, Test'), findsOneWidget);
      });
    }

    testWidgets('changing term loads that term\'s enrollees', (tester) async {
      seed();
      await _mount(tester, 7);

      await choose(tester, 'enrollees_term', '2026-2027 (2nd Sem)');

      expect(payments.enrolleeTerms.last, 't2');
    });
  });

  group('batch 3: one student never shows or saves another\'s data', () {
    const juan = TermEnrollee(
        applicationId: 'a1', userId: 's1', firstname: 'Juan', lastname: 'Dela Cruz', stageLabel: 'Waiting for the fee');
    const maria = TermEnrollee(
        applicationId: 'a2', userId: 's2', firstname: 'Maria', lastname: 'Santos', stageLabel: 'Waiting for the fee');
    const unpaidHold = EnrollmentHold(
        holdId: 'h1', reason: EnrollmentHoldReasons.unpaidBalance, reasonLabel: 'Unpaid balance', isOpen: true);
    PaymentStatus paid(String userId) => PaymentStatus(
          paymentStatusId: 'p-$userId',
          userId: userId,
          termId: 't1',
          termLabel: '2026-2027 (1st Sem)',
          paymentForm: PaymentForms.cheque,
          paymentFormLabel: 'Cheque',
          plan: PaymentPlans.fullSemester,
          planLabel: 'Paid in full',
          enrollmentFeePaid: true,
          note: 'Juan paid',
          recordedByName: 'Ana Cashier',
        );

    setUp(() {
      payments.enrolleesResult = const TermEnrollees(enrollees: [juan, maria]);
    });

    // A4: Juan's slow answer used to land under Maria's name, and Save wrote it to Maria.
    testWidgets('a slow answer for the first student never lands on the second', (tester) async {
      final slowHolds = Completer<List<EnrollmentHold>>();
      final slowPayments = Completer<List<PaymentStatus>>();
      holds.answer = (id) => id == 's1' ? slowHolds.future : Future.value(const []);
      payments.answer = (id) => id == 's1' ? slowPayments.future : Future.value(const []);
      await _mount(tester, 7);

      await tester.tap(find.text('Dela Cruz, Juan'));
      await tester.pump();
      await tester.tap(find.text('Santos, Maria'));
      await tester.pumpAndSettle();

      slowHolds.complete(const [unpaidHold]);
      slowPayments.complete([paid('s1')]);
      await tester.pumpAndSettle();

      expect(find.text('Maria Santos'), findsOneWidget);
      expect(tester.widget<Text>(find.byKey(const ValueKey('hold_state'))).data, 'Cleared');
      expect(find.text('Clear hold'), findsNothing);

      await tester.ensureVisible(find.byKey(const ValueKey('save_payment')));
      await tester.tap(find.byKey(const ValueKey('save_payment')));
      await tester.pumpAndSettle();
      final sent = payments.saves.single;
      expect(sent['userId'], 's2');
      expect(sent['paymentForm'], isNull);
      expect(sent['enrollmentFeePaid'], false);
      expect(sent['note'], isNull);
    });

    // J1: a failed load used to say "Cleared" and keep the previous student's values, Save on.
    testWidgets('a record that fails to load shows the failure and offers no form', (tester) async {
      holds.answer = (id) =>
          id == 's1' ? Future.value(const [unpaidHold]) : Future.error(ApiException(statusCode: 500, message: 'boom'));
      payments.answer = (id) => Future.value(id == 's1' ? [paid('s1')] : const []);
      await _mount(tester, 7);
      await tester.tap(find.text('Dela Cruz, Juan'));
      await tester.pumpAndSettle();
      expect(find.text('On hold \u2014 unpaid balance'), findsOneWidget);

      await tester.tap(find.text('Santos, Maria'));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('student_load_error')), findsOneWidget);
      expect(find.byKey(const ValueKey('hold_state')), findsNothing);
      expect(find.byKey(const ValueKey('save_payment')), findsNothing);

      holds.answer = (id) => Future.value(const []);
      await tester.tap(find.byKey(const ValueKey('retry_student')));
      await tester.pumpAndSettle();
      expect(tester.widget<Text>(find.byKey(const ValueKey('hold_state'))).data, 'Cleared');
    });

    // Q1: another office's hold blocks enrollment, so the page must not promise they can enrol.
    testWidgets('another open hold is shown, and the student is not called cleared', (tester) async {
      holds.holds = const [
        EnrollmentHold(
            holdId: 'h2', reason: EnrollmentHoldReasons.other, reasonLabel: 'Other', note: 'Missing Form 137', isOpen: true),
      ];
      await pumpAccounting(tester);

      expect(tester.widget<Text>(find.byKey(const ValueKey('hold_state'))).data, 'No unpaid balance hold');
      expect(find.textContaining('Missing Form 137'), findsOneWidget);
      expect(find.textContaining('They can enrol'), findsNothing);
      expect(find.text('Place unpaid balance hold'), findsOneWidget);
    });

    // Q2: placing a hold used to reload the student and wipe what was typed.
    testWidgets('placing a hold keeps payment details typed but not saved', (tester) async {
      await pumpAccounting(tester);
      await tester.enterText(find.widgetWithText(TextField, 'Note (optional)'), 'TYPED NOT SAVED');
      await tester.tap(find.text('Place unpaid balance hold'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Place hold'));
      await tester.pumpAndSettle();

      expect(holds.added, ['s1']);
      expect(find.text('On hold \u2014 unpaid balance'), findsOneWidget);
      expect(find.text('TYPED NOT SAVED'), findsOneWidget);
    });

    testWidgets('changing term with unsaved details asks first', (tester) async {
      await pumpAccounting(tester);
      await tester.enterText(find.widgetWithText(TextField, 'Note (optional)'), 'TYPED NOT SAVED');

      await choose(tester, 'payment_term', '2026-2027 (2nd Sem)');
      expect(find.text('Discard changes?'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('keep_editing')));
      await tester.pumpAndSettle();
      expect(find.text('TYPED NOT SAVED'), findsOneWidget);
      expect(payments.enrolleeTerms.last, 't1');

      await choose(tester, 'payment_term', '2026-2027 (2nd Sem)');
      await tester.tap(find.byKey(const ValueKey('discard_changes')));
      await tester.pumpAndSettle();
      expect(find.text('TYPED NOT SAVED'), findsNothing);
      expect(payments.enrolleeTerms.last, 't2');
    });

    // J3: the old term's students stayed listed under the new term while it loaded.
    testWidgets('a new term empties the list while it loads', (tester) async {
      final slow = Completer<TermEnrollees>();
      payments.enrolleesAnswer = (t) => t == 't1' ? Future.value(const TermEnrollees(enrollees: [juan])) : slow.future;
      await _mount(tester, 7);
      expect(find.text('Dela Cruz, Juan'), findsOneWidget);

      await choose(tester, 'enrollees_term', '2026-2027 (2nd Sem)');
      expect(find.text('Dela Cruz, Juan'), findsNothing);
      expect(find.text('Loading...'), findsOneWidget);

      slow.complete(const TermEnrollees(enrollees: [maria]));
      await tester.pumpAndSettle();
      expect(find.text('Santos, Maria'), findsOneWidget);
    });

    // J2: the server said "refresh the list", and there was no way to.
    testWidgets('the list has a Refresh, and a refused applicant fee reloads it', (tester) async {
      const applicant = TermEnrollee(applicationId: 'a9', firstname: 'New', lastname: 'Applicant');
      payments.enrolleesResult = const TermEnrollees(enrollees: [applicant]);
      await _mount(tester, 7);
      final before = payments.enrolleeTerms.length;

      await tester.tap(find.byKey(const ValueKey('refresh_enrollees')));
      await tester.pumpAndSettle();
      expect(payments.enrolleeTerms.length, before + 1);

      await tester.tap(find.text('Applicant, New'));
      await tester.pumpAndSettle();
      // Meanwhile the applicant got an account: the server refuses, and the list moves them.
      payments.refuseApplicationFee =
          ApiException(statusCode: 400, message: 'This applicant has a student account now.');
      payments.enrolleesResult = const TermEnrollees(enrollees: [
        TermEnrollee(applicationId: 'a9', userId: 's9', firstname: 'New', lastname: 'Applicant'),
      ]);
      await tester.tap(find.byKey(const ValueKey('applicant_fee_paid')));
      await tester.tap(find.byKey(const ValueKey('save_applicant_fee')));
      await tester.pumpAndSettle();

      expect(payments.enrolleeTerms.length, before + 2);
      expect(find.byKey(const ValueKey('save_applicant_fee')), findsNothing);
      expect(find.text('Choose a student to see what they have settled.'), findsOneWidget);
    });
  });
}
