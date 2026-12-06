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

  @override
  Future<List<StudentPaymentStatusModel>> getMyPaymentStatuses() async => payments;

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

    // ── Tapping a term to see what Accounting recorded ─────────────────────

    testWidgets('a term Accounting has recorded opens, and shows the status', (tester) async {
      repo.clearances = [term2Clearance];
      repo.payments = [
        StudentPaymentStatusModel(
          termId: 'term-2',
          termLabel: '2025-2026 (Sem 2)',
          paymentFormLabel: 'GCash',
          planLabel: 'Paid in full',
          enrollmentFeePaid: true,
          recordedAt: DateTime(2026, 8, 2),
        ),
      ];
      final bloc = ClearanceBloc(repo);

      await tester.pumpWidget(createWidgetUnderTest(bloc));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('clearance_row_term-2')));
      await tester.pumpAndSettle();

      expect(find.text('GCash'), findsOneWidget);
      expect(find.text('Paid in full'), findsOneWidget);
      expect(find.text('Settled'), findsOneWidget);
      expect(find.text('Recorded by the Accounting Office'), findsOneWidget);

      bloc.close();
    });

    testWidgets('the sheet says it is not a statement of account', (tester) async {
      // The students asked for this so they could check a zero balance. It cannot tell them
      // that, and "Paid in full" must not be left to stand in for it.
      repo.clearances = [term2Clearance];
      repo.payments = [
        StudentPaymentStatusModel(
          termId: 'term-2',
          planLabel: 'Installment',
          paymentFormLabel: 'Cash',
        ),
      ];
      final bloc = ClearanceBloc(repo);

      await tester.pumpWidget(createWidgetUnderTest(bloc));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('clearance_row_term-2')));
      await tester.pumpAndSettle();

      expect(find.textContaining('not a statement of account'), findsOneWidget);
      expect(find.textContaining('ask the Accounting Office'), findsOneWidget);

      bloc.close();
    });

    testWidgets('a term with nothing recorded does not pretend to open', (tester) async {
      // A row that opens onto "nothing recorded" teaches the student that tapping is pointless.
      repo.clearances = [term1Clearance];
      repo.payments = const [];
      final bloc = ClearanceBloc(repo);

      await tester.pumpWidget(createWidgetUnderTest(bloc));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('clearance_row_term-1')), findsNothing);
      expect(find.byIcon(Icons.chevron_right_rounded), findsNothing);

      bloc.close();
    });

    testWidgets('an empty row from the office counts as nothing recorded', (tester) async {
      // Accounting may create a row before they know anything: no form, no plan, fee not ticked.
      repo.clearances = [term2Clearance];
      repo.payments = [const StudentPaymentStatusModel(termId: 'term-2')];
      final bloc = ClearanceBloc(repo);

      await tester.pumpWidget(createWidgetUnderTest(bloc));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('clearance_row_term-2')), findsNothing);

      bloc.close();
    });

    testWidgets('a failed payment lookup still shows the clearance list', (tester) async {
      // The repository soft-fails to an empty list; the clearance rows are the point of the
      // screen and must survive Accounting being unreachable.
      repo.clearances = [term1Clearance, term2Clearance];
      repo.payments = const [];
      final bloc = ClearanceBloc(repo);

      await tester.pumpWidget(createWidgetUnderTest(bloc));
      await tester.pumpAndSettle();

      expect(find.byType(StatusBadge), findsNWidgets(2));

      bloc.close();
    });
  });
}
