import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:sis_student_app/blocs/clearance_bloc.dart';
import 'package:sis_student_app/models/class_models.dart';
import 'package:sis_student_app/models/grading_models.dart';
import 'package:sis_student_app/models/payment_models.dart';
import 'package:sis_student_app/models/setup_models.dart';
import 'package:sis_student_app/models/student_models.dart';
import 'package:sis_student_app/repositories/student_repository.dart';
import 'package:sis_student_app/views/clearance_status_view.dart';
import 'package:sis_student_app/views/widgets/status_badge.dart';

class MockStudentRepository implements StudentRepository {
  /// Nothing withheld, so these tests see the ordinary "no grades yet" wording.
  @override
  Future<String?> getGradeVisibilityMessage() async => null;

  List<GradeClearanceModel> clearances = [];
  bool shouldThrow = false;

  @override
  Future<List<GradeClearanceModel>> getGradeClearances(String userId) async {
    if (shouldThrow) throw Exception('Failed to load clearances');
    return clearances;
  }

  @override
  Future<AcademicTermModel?> getActiveTerm() async => null;

  Map<String, int> termYearLevels = const {};
  List<StudentPaymentStatusModel> payments = const [];

  @override
  Future<Map<String, int>> getTermYearLevels() async => termYearLevels;

  bool paymentsShouldThrow = false;

  @override
  Future<List<StudentPaymentStatusModel>> getMyPaymentStatuses() async {
    if (paymentsShouldThrow) throw Exception('payment lookup failed');
    return payments;
  }

  @override
  Future<List<AcademicTermModel>> getAllTerms() async => [];

  @override
  Future<List<GradeModel>> getGrades(String userId, [String? termId]) async => [];

  @override
  Future<List<StudentScheduleItemModel>> getMySchedule(
      String userId, String termId) async => [];

  @override
  Future<StudentProfileModel> getMyProfile() async =>
      throw UnimplementedError();
}

void main() {
  final term1Clearance = GradeClearanceModel(
    clearanceId: 'c-1',
    userId: 'user-1',
    termId: 'term-1',
    termLabel: '2025-2026 (Sem 1)',
    isCleared: false,
    clearedByUserName: null,
    clearedAt: null,
  );

  final term2Clearance = GradeClearanceModel(
    clearanceId: 'c-2',
    userId: 'user-1',
    termId: 'term-2',
    termLabel: '2025-2026 (Sem 2)',
    isCleared: true,
    clearedByUserName: 'Registrar Officer',
    clearedAt: DateTime(2026, 9, 15, 10, 30),
  );

  group('ClearanceBloc tests', () {
    late MockStudentRepository repo;
    late ClearanceBloc bloc;

    setUp(() {
      repo = MockStudentRepository();
      bloc = ClearanceBloc(repo);
    });

    tearDown(() {
      bloc.close();
    });

    test('initial state is ClearanceInitial', () {
      expect(bloc.state, isA<ClearanceInitial>());
    });

    test('LoadClearancesEvent loads clearances and orders most recent first', () async {
      // Backend supplies ascending (older first: term 1 then term 2)
      repo.clearances = [term1Clearance, term2Clearance];

      bloc.add(LoadClearancesEvent(userId: 'user-1'));

      await expectLater(
        bloc.stream,
        emitsInOrder([
          isA<ClearanceLoading>(),
          predicate<ClearanceLoaded>((state) {
            return state.clearances.length == 2 &&
                state.clearances.first.termId == 'term-2' && // reversed: most recent first
                state.clearances.last.termId == 'term-1' &&
                state.totalTerms == 2 &&
                state.clearedCount == 1 &&
                state.withheldCount == 1;
          }),
        ]),
      );
    });

    test('emits ClearanceError when repository throws', () async {
      repo.shouldThrow = true;
      bloc.add(LoadClearancesEvent(userId: 'user-1'));

      await expectLater(
        bloc.stream,
        emitsInOrder([
          isA<ClearanceLoading>(),
          isA<ClearanceError>(),
        ]),
      );
    });
  });

  group('ClearanceStatusView Widget tests', () {
    late MockStudentRepository repo;

    setUp(() {
      repo = MockStudentRepository();
    });

    Widget createWidgetUnderTest(ClearanceBloc bloc) {
      return MaterialApp(
        home: BlocProvider<ClearanceBloc>.value(
          value: bloc,
          child: const ClearanceStatusView(userId: 'user-1'),
        ),
      );
    }

    testWidgets('renders empty state when student has no clearance records', (tester) async {
      repo.clearances = [];
      final bloc = ClearanceBloc(repo);

      await tester.pumpWidget(createWidgetUnderTest(bloc));
      await tester.pump();
      await tester.pumpAndSettle();

      expect(find.text('Clearance Status'), findsOneWidget);
      expect(find.text('No clearance records found'), findsOneWidget);

      bloc.close();
    });

    testWidgets('renders one row per term with a status badge', (tester) async {
      repo.clearances = [term1Clearance, term2Clearance];
      final bloc = ClearanceBloc(repo);

      await tester.pumpWidget(createWidgetUnderTest(bloc));
      await tester.pump();
      await tester.pumpAndSettle();

      // One badge per term, no summary strip
      expect(find.byType(StatusBadge), findsNWidgets(2));
      expect(find.text('Total Terms'), findsNothing);
      expect(find.text('Cleared'), findsOneWidget);
      expect(find.text('Withheld'), findsOneWidget);

      // Term 2 row (most recent first, cleared)
      expect(find.text('2025-2026 (Sem 2)'), findsOneWidget);
      expect(find.textContaining('Cleared by Registrar Officer'), findsOneWidget);

      // Term 1 row (withheld)
      expect(find.text('2025-2026 (Sem 1)'), findsOneWidget);
      expect(find.text('Settle requirements with the Registrar'), findsOneWidget);

      // Newest term is listed first
      final term2Y = tester.getTopLeft(find.text('2025-2026 (Sem 2)')).dy;
      final term1Y = tester.getTopLeft(find.text('2025-2026 (Sem 1)')).dy;
      expect(term2Y, lessThan(term1Y));

      bloc.close();
    });

    // ── The payment statement ─────────────────────────────────────

    testWidgets('shows the office\'s columns, in the office\'s wording', (tester) async {
      // The same five columns as the printed slip, so the screen and the paper agree.
      tester.view.physicalSize = const Size(1400, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      repo.clearances = [term2Clearance];
      repo.payments = [
        StudentPaymentStatusModel(
          termId: 'term-2',
          termLabel: '2025-2026 (Sem 2)',
          paymentFormLabel: 'GCash',
          planLabel: 'Paid in full',
          enrollmentFeePaid: true,
          recordedByName: 'Cora Cashier',
          recordedAt: DateTime(2026, 8, 2),
        ),
      ];
      final bloc = ClearanceBloc(repo);

      await tester.pumpWidget(createWidgetUnderTest(bloc));
      await tester.pumpAndSettle();

      expect(find.text('Term'), findsOneWidget);
      expect(find.text('Status'), findsOneWidget);
      expect(find.text('Form of payment'), findsOneWidget);
      expect(find.text('Enrollment fee'), findsOneWidget);
      expect(find.text('Recorded by'), findsOneWidget);

      expect(find.text('Paid in full'), findsOneWidget);
      expect(find.text('GCash'), findsOneWidget);
      expect(find.text('Paid'), findsOneWidget);
      expect(find.text('Cora Cashier'), findsOneWidget);

      bloc.close();
    });

    testWidgets('a term with nothing recorded is still listed', (tester) async {
      // What the office's own statement does. A term left out would read as one nobody has
      // looked at, when it is one somebody looked at and recorded nothing for.
      tester.view.physicalSize = const Size(1400, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      repo.clearances = [term1Clearance];
      repo.payments = [
        const StudentPaymentStatusModel(
          termId: 'term-1',
          termLabel: '2026-2027 (1st Sem)',
        ),
      ];
      final bloc = ClearanceBloc(repo);

      await tester.pumpWidget(createWidgetUnderTest(bloc));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('payment_row_term-1')), findsOneWidget);
      expect(find.text('2026-2027 (1st Sem)'), findsOneWidget);
      expect(find.text('Not recorded'), findsNWidgets(2));
      expect(find.text('Not paid'), findsOneWidget);

      bloc.close();
    });

    testWidgets('it says it is not a receipt and carries no amounts', (tester) async {
      // Verbatim from the printed statement. Students asked for this so they could check a zero
      // balance; it cannot tell them that, and must not look as though it can.
      repo.clearances = [term2Clearance];
      repo.payments = [
        const StudentPaymentStatusModel(termId: 'term-2', planLabel: 'Installment'),
      ];
      final bloc = ClearanceBloc(repo);

      await tester.pumpWidget(createWidgetUnderTest(bloc));
      await tester.pumpAndSettle();

      expect(find.textContaining('It is not a receipt and shows no amounts'),
          findsOneWidget);
      expect(find.textContaining('for balances, see the Accounting Office'),
          findsOneWidget);

      bloc.close();
    });

    testWidgets("the office's note for a term is shown under the table", (tester) async {
      repo.clearances = [term2Clearance];
      repo.payments = [
        const StudentPaymentStatusModel(
          termId: 'term-2',
          termLabel: '2025-2026 (Sem 2)',
          note: 'Second installment due in January',
        ),
      ];
      final bloc = ClearanceBloc(repo);

      await tester.pumpWidget(createWidgetUnderTest(bloc));
      await tester.pumpAndSettle();

      expect(
        find.textContaining('Second installment due in January'),
        findsOneWidget,
      );

      bloc.close();
    });

    testWidgets('on a phone each term is a labelled block, not five columns', (tester) async {
      // UAT-035 asked for this to be readable on a phone, and five columns are not.
      tester.view.physicalSize = const Size(375, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      repo.clearances = [term2Clearance];
      repo.payments = [
        const StudentPaymentStatusModel(
          termId: 'term-2',
          termLabel: '2025-2026 (Sem 2)',
          paymentFormLabel: 'Cash',
          planLabel: 'Installment',
        ),
      ];
      final bloc = ClearanceBloc(repo);

      await tester.pumpWidget(createWidgetUnderTest(bloc));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.byKey(const ValueKey('payment_row_term-2')), findsOneWidget);
      expect(find.text('Installment'), findsOneWidget);
      expect(find.text('Cash'), findsOneWidget);

      bloc.close();
    });

    testWidgets('says so when the office has recorded nothing', (tester) async {
      // The section used to vanish here, which testers read as the screen not having changed.
      repo.clearances = [term1Clearance, term2Clearance];
      repo.payments = const [];
      final bloc = ClearanceBloc(repo);

      await tester.pumpWidget(createWidgetUnderTest(bloc));
      await tester.pumpAndSettle();

      expect(find.text('Payment Status'), findsOneWidget);
      expect(find.byKey(const ValueKey('payment_empty')), findsOneWidget);
      expect(find.textContaining('has not recorded a payment status'), findsOneWidget);
      expect(find.byType(StatusBadge), findsNWidgets(2));

      bloc.close();
    });

    testWidgets('a failed payment lookup says so, and the clearance list still shows', (tester) async {
      repo.clearances = [term1Clearance, term2Clearance];
      repo.paymentsShouldThrow = true;
      final bloc = ClearanceBloc(repo);

      await tester.pumpWidget(createWidgetUnderTest(bloc));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('payment_failed')), findsOneWidget);
      expect(find.textContaining('could not be loaded'), findsOneWidget);
      expect(find.textContaining('has not recorded'), findsNothing);
      expect(find.byType(StatusBadge), findsNWidgets(2));

      bloc.close();
    });
  });
}
