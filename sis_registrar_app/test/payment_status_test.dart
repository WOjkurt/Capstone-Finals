import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sis_registrar_app/injection.dart';
import 'package:sis_registrar_app/models/grading_models.dart';
import 'package:sis_registrar_app/models/hold_models.dart';
import 'package:sis_registrar_app/models/payment_models.dart';
import 'package:sis_registrar_app/repositories/accounting_repository.dart';
import 'package:sis_registrar_app/repositories/hold_repository.dart';
import 'package:sis_registrar_app/repositories/payment_repository.dart';
import 'package:sis_registrar_app/views/accounting_view.dart';
import 'package:sis_registrar_app/views/main_layout_view.dart';

class FakeAccountingRepository implements AccountingRepository {
  @override
  Future<List<UserSearchResultModel>> searchStudents(String query) async => const [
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

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class FakeHoldRepository implements HoldRepository {
  List<EnrollmentHold> holds = const [];

  @override
  Future<List<EnrollmentHold>> forStudent(String userId) async => List.of(holds);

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

  @override
  Future<List<PaymentStatus>> forStudent(String userId) async => List.of(stored);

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

Future<void> pumpAccounting(WidgetTester tester) async {
  await getIt.reset();
  getIt.allowReassignment = true;
  getIt.registerSingleton<AccountingRepository>(FakeAccountingRepository());
  getIt.registerSingleton<HoldRepository>(holds);
  getIt.registerSingleton<PaymentRepository>(payments);

  tester.view.physicalSize = const Size(1600, 2000);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);

  await tester.pumpWidget(const MaterialApp(home: Scaffold(body: AccountingView())));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Dela Cruz, Juan'));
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
      final items = MainLayoutView.buildNavItems(role: 7, roleName: 'Accounting');
      expect(items, hasLength(1));
      expect(items.single['title'], 'Student accounts');
    });

    test('the Registrar can reach it too, so there is one record and not a copy', () {
      final titles = MainLayoutView.buildNavItems(role: 2, roleName: 'Registrar')
          .map((i) => i['title'])
          .toList();
      expect(titles, contains('Student accounts'));
      expect(titles, contains('Enrollment'));
    });
  });
}
