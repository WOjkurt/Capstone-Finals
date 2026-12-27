import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:sis_student_app/blocs/grades_bloc.dart';
import 'package:sis_student_app/models/class_models.dart';
import 'package:sis_student_app/models/grading_models.dart';
import 'package:sis_student_app/models/payment_models.dart';
import 'package:sis_student_app/models/setup_models.dart';
import 'package:sis_student_app/models/student_models.dart';
import 'package:sis_student_app/repositories/student_repository.dart';
import 'package:sis_student_app/views/grades_view.dart';
import 'package:sis_student_app/views/widgets/status_badge.dart';

class MockStudentRepository implements StudentRepository {
  /// Nothing withheld, so these tests see the ordinary "no grades yet" wording.
  @override
  Future<String?> getGradeVisibilityMessage() async => null;

  List<AcademicTermModel> terms = [];
  AcademicTermModel? activeTerm;
  List<GradeClearanceModel> clearances = [];
  Map<String, List<GradeModel>> gradesByTerm = {};
  bool shouldThrow = false;
  String? lastRequestedTermId;

  @override
  Future<AcademicTermModel?> getActiveTerm() async {
    if (shouldThrow) throw Exception('Failed to load active term');
    return activeTerm;
  }

  Map<String, int> termYearLevels = const {};

  @override
  Future<Map<String, int>> getTermYearLevels() async => termYearLevels;

  @override
  Future<List<StudentPaymentStatusModel>> getMyPaymentStatuses() async => const [];

  @override
  Future<List<AcademicTermModel>> getAllTerms() async {
    if (shouldThrow) throw Exception('Failed to load terms');
    return terms;
  }

  @override
  Future<List<GradeClearanceModel>> getGradeClearances(String userId) async {
    if (shouldThrow) throw Exception('Failed to load clearances');
    return clearances;
  }

  @override
  Future<List<GradeModel>> getGrades(String userId, [String? termId]) async {
    if (shouldThrow) throw Exception('Failed to load grades');
    lastRequestedTermId = termId;
    // No term means the whole record, which is what the screen asks for now: it has to see
    // which terms hold marks before it can open on one of them.
    if (termId == null) {
      return [for (final entry in gradesByTerm.entries) ...entry.value];
    }
    return gradesByTerm[termId] ?? [];
  }

  @override
  Future<List<StudentScheduleItemModel>> getMySchedule(
      String userId, String termId) async {
    return [];
  }

  @override
  Future<StudentProfileModel> getMyProfile() async =>
      throw UnimplementedError();
}

void main() {
  test('passed and failed follow the school\'s passing mark, not 3.0', () {
    GradeModel grade(double? finalGrade, int? remarks) =>
        GradeModel(gradeId: 'g', studyLoadId: 's', finalGrade: finalGrade, remarks: remarks);
    final state = GradesLoaded(
      terms: const [], selectedTerm: null, activeTerm: null, clearances: const [],
      grades: [
        grade(2.75, 2), // the school passes 2.5 and better
        grade(3.25, 1), // or it passes 3.25
        grade(2.0, null),
        grade(null, null),
      ],
    );
    expect(state.passedCount, 2);
    expect(state.failedCount, 1);
    // The badge's colour follows the same rule.
    expect(state.grades.map((g) => g.verdict), [2, 1, 1, null]);
  });

  // Released, because these tests are about what a student sees once results are out.
  // The withheld case has its own tests below.
  final term1 = const AcademicTermModel(
    termId: 'term-1',
    schoolYear: '2025-2026',
    semester: 1,
    isActive: false,
    areGradesReleased: true,
  );

  final term2 = const AcademicTermModel(
    termId: 'term-2',
    schoolYear: '2025-2026',
    semester: 2,
    isActive: true,
    areGradesReleased: true,
  );

  const withheldTerm = AcademicTermModel(
    termId: 'term-2',
    schoolYear: '2025-2026',
    semester: 2,
    isActive: true,
  );

  group('GradesBloc tests', () {
    late MockStudentRepository repo;
    late GradesBloc bloc;

    setUp(() {
      repo = MockStudentRepository();
      repo.terms = [term1, term2];
      repo.activeTerm = term2;
      repo.clearances = [
        const GradeClearanceModel(
          clearanceId: 'c-1',
          userId: 'user-1',
          termId: 'term-1',
          isCleared: false,
        ),
        const GradeClearanceModel(
          clearanceId: 'c-2',
          userId: 'user-1',
          termId: 'term-2',
          isCleared: true,
        ),
      ];
      repo.gradesByTerm['term-2'] = [
        const GradeModel(
          termId: 'term-2',
          gradeId: 'g-1',
          studyLoadId: 'sl-1',
          midtermGrade: 1.75,
          finalGrade: 2.00,
          remarks: 1,
          remarksLabel: 'Passed',
          subjectCode: 'IT 311',
          subjectTitle: 'Systems Integration',
          className: 'BSIT-3A',
        ),
        const GradeModel(
          termId: 'term-2',
          gradeId: 'g-2',
          studyLoadId: 'sl-2',
          midtermGrade: 2.25,
          finalGrade: null,
          remarks: null,
          remarksLabel: null,
          subjectCode: 'IT 312',
          subjectTitle: 'Mobile Dev',
          className: 'BSIT-3A',
        ),
      ];

      bloc = GradesBloc(repo);
    });

    tearDown(() {
      bloc.close();
    });

    test('initial state is GradesInitial', () {
      expect(bloc.state, isA<GradesInitial>());
    });

    test('terms carry the year level the student was in', () async {
      // The other half of the feedback about term labels: My Grades and My Schedule read the
      // same year levels from the same endpoint, so one term cannot read differently on each.
      repo.termYearLevels = const {'term-1': 2, 'term-2': 3};

      bloc.add(LoadGradesEvent(userId: 'user-1'));

      await expectLater(
        bloc.stream,
        emitsInOrder([
          isA<GradesLoading>(),
          predicate<GradesLoaded>((state) {
            final t1 = state.terms.firstWhere((t) => t.termId == 'term-1');
            final t2 = state.terms.firstWhere((t) => t.termId == 'term-2');
            return t1.label.contains('2nd Year') &&
                t2.label.contains('3rd Year') &&
                state.activeTerm!.label.contains('3rd Year');
          }),
        ]),
      );
    });

    test('a term with no year level on record keeps its plain label', () async {
      repo.termYearLevels = const {};

      bloc.add(LoadGradesEvent(userId: 'user-1'));

      await expectLater(
        bloc.stream,
        emitsInOrder([
          isA<GradesLoading>(),
          predicate<GradesLoaded>(
              (state) => state.terms.every((t) => !t.label.contains('Year'))),
        ]),
      );
    });

    test('LoadGradesEvent loads active term by default and fetches grades', () async {
      bloc.add(LoadGradesEvent(userId: 'user-1'));

      await expectLater(
        bloc.stream,
        emitsInOrder([
          isA<GradesLoading>(),
          predicate<GradesLoaded>((state) {
            return state.terms.length == 2 &&
                state.selectedTerm?.termId == 'term-2' &&
                state.activeTerm?.termId == 'term-2' &&
                !state.isClearanceWithheld &&
                state.grades.length == 2 &&
                state.totalSubjects == 2 &&
                state.passedCount == 1 &&
                state.pendingFinalCount == 1;
          }),
        ]),
      );
    });

    test('SelectTermEvent switches term from the record already loaded', () async {
      bloc.add(LoadGradesEvent(userId: 'user-1'));
      await bloc.stream.firstWhere((s) => s is GradesLoaded);

      bloc.add(SelectTermEvent(term: term1, userId: 'user-1'));

      // One emission, and no loading state: the whole record came down on load, so moving
      // between terms is a filter rather than a round trip.
      await expectLater(
        bloc.stream,
        emitsInOrder([
          predicate<GradesLoaded>((state) =>
              state.selectedTerm?.termId == 'term-1' &&
              state.isTermGradesLoading == false &&
              state.isClearanceWithheld == true &&
              state.grades.isEmpty),
        ]),
      );
    });

    test('isClearanceWithheld evaluates correctly for absent, false, and true clearances', () {
      final loadedWithheldFalse = GradesLoaded(
        terms: [term1],
        selectedTerm: term1,
        activeTerm: null,
        clearances: [
          const GradeClearanceModel(
            clearanceId: 'c-1',
            userId: 'u-1',
            termId: 'term-1',
            isCleared: false,
          ),
        ],
        grades: [],
      );
      expect(loadedWithheldFalse.isClearanceWithheld, isTrue);

      final loadedNoRecord = GradesLoaded(
        terms: [term1],
        selectedTerm: term1,
        activeTerm: null,
        clearances: [],
        grades: [],
      );
      // No record is NOT withheld. It means nobody has been asked to decide, which is the
      // normal state of the term a student is currently in -- and treating it as withheld told
      // every student their grades were held pending a clearance that did not exist.
      expect(loadedNoRecord.isClearanceWithheld, isFalse);

      final loadedCleared = GradesLoaded(
        terms: [term2],
        selectedTerm: term2,
        activeTerm: null,
        clearances: [
          const GradeClearanceModel(
            clearanceId: 'c-2',
            userId: 'u-1',
            termId: 'term-2',
            isCleared: true,
          ),
        ],
        grades: [],
      );
      expect(loadedCleared.isClearanceWithheld, isFalse);
    });

    test('emits GradesError on exception', () async {
      repo.shouldThrow = true;
      bloc.add(LoadGradesEvent(userId: 'user-1'));

      await expectLater(
        bloc.stream,
        emitsInOrder([
          isA<GradesLoading>(),
          isA<GradesError>(),
        ]),
      );
    });
  });

  group('GradesView Widget tests', () {
    late MockStudentRepository repo;

    setUp(() {
      repo = MockStudentRepository();
      repo.terms = [term1, term2];
      repo.activeTerm = term2;
    });

    Widget createWidgetUnderTest(GradesBloc bloc) {
      return MaterialApp(
        home: BlocProvider<GradesBloc>.value(
          value: bloc,
          child: const GradesView(userId: 'user-1'),
        ),
      );
    }

    testWidgets('a term whose results are not out says so, and asks nothing of the student',
        (tester) async {
      repo.terms = [withheldTerm];
      repo.activeTerm = withheldTerm;
      repo.clearances = [
        const GradeClearanceModel(
          clearanceId: 'c-2', userId: 'user-1', termId: 'term-2', isCleared: true),
      ];
      repo.gradesByTerm['term-2'] = [];

      await tester.pumpWidget(createWidgetUnderTest(GradesBloc(repo)));
      await tester.pump();
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('grades_not_released')), findsOneWidget);
      expect(find.textContaining('have not been released yet'), findsOneWidget);
      // Nobody can hurry this along, so it must not send them to an office.
      expect(find.textContaining('nothing you need to do'), findsOneWidget);
      expect(find.textContaining('Registrar releases them'), findsOneWidget);
    });

    testWidgets('an unreleased term is not mistaken for a clearance problem', (tester) async {
      repo.terms = [withheldTerm];
      repo.activeTerm = withheldTerm;
      repo.clearances = [
        const GradeClearanceModel(
          clearanceId: 'c-2', userId: 'user-1', termId: 'term-2', isCleared: true),
      ];
      repo.gradesByTerm['term-2'] = [];

      await tester.pumpWidget(createWidgetUnderTest(GradesBloc(repo)));
      await tester.pump();
      await tester.pumpAndSettle();

      expect(find.text('Grades Withheld Pending Clearance'), findsNothing);
    });

    testWidgets('a grade the Registrar corrected says so, with the date', (tester) async {
      repo.clearances = [
        const GradeClearanceModel(
          clearanceId: 'c-2', userId: 'user-1', termId: 'term-2', isCleared: true),
      ];
      repo.gradesByTerm['term-2'] = [
        GradeModel(
          termId: 'term-2',
          gradeId: 'g-1',
          studyLoadId: 'sl-1',
          midtermGrade: 1.75,
          finalGrade: 2.00,
          remarks: 1,
          remarksLabel: 'Passed',
          subjectCode: 'IT 311',
          subjectTitle: 'Systems Integration',
          className: 'BSIT-3A',
          modifiedAt: DateTime.utc(2026, 11, 20, 2),
        ),
      ];
      await tester.pumpWidget(createWidgetUnderTest(GradesBloc(repo)));
      await tester.pump();
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('grade_changed_g-1')), findsOneWidget);
      expect(find.textContaining('Corrected by the Registrar'), findsOneWidget);
      expect(find.textContaining('Nov 20, 2026'), findsOneWidget);
    });

    testWidgets('a grade nobody changed says nothing about corrections', (tester) async {
      repo.clearances = [
        const GradeClearanceModel(
          clearanceId: 'c-2', userId: 'user-1', termId: 'term-2', isCleared: true),
      ];
      repo.gradesByTerm['term-2'] = [
        const GradeModel(
          termId: 'term-2',
          gradeId: 'g-1',
          studyLoadId: 'sl-1',
          midtermGrade: 1.75,
          finalGrade: 2.00,
          remarks: 1,
          remarksLabel: 'Passed',
          subjectCode: 'IT 311',
          subjectTitle: 'Systems Integration',
          className: 'BSIT-3A',
        ),
      ];

      await tester.pumpWidget(createWidgetUnderTest(GradesBloc(repo)));
      await tester.pump();
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('grade_changed_g-1')), findsNothing);
      expect(find.textContaining('Corrected by the Registrar'), findsNothing);
    });

    testWidgets('shows clearance withheld banner when term is not cleared', (tester) async {
      repo.clearances = [
        const GradeClearanceModel(
          clearanceId: 'c-1',
          userId: 'user-1',
          termId: 'term-2',
          isCleared: false,
        ),
      ];
      repo.gradesByTerm['term-2'] = [];

      final bloc = GradesBloc(repo);
      await tester.pumpWidget(createWidgetUnderTest(bloc));
      await tester.pump(); // Start loading
      await tester.pumpAndSettle(); // Loaded

      expect(find.text('My Grades'), findsOneWidget);
      expect(find.text('Grades Withheld Pending Clearance'), findsOneWidget);
      expect(find.textContaining('Requirements for Clearance'), findsOneWidget);

      bloc.close();
    });

    testWidgets('shows empty state when cleared but no grades submitted yet', (tester) async {
      repo.clearances = [
        const GradeClearanceModel(
          clearanceId: 'c-1',
          userId: 'user-1',
          termId: 'term-2',
          isCleared: true,
        ),
      ];
      repo.gradesByTerm['term-2'] = [];

      final bloc = GradesBloc(repo);
      await tester.pumpWidget(createWidgetUnderTest(bloc));
      await tester.pump();
      await tester.pumpAndSettle();

      expect(find.text('No Grades Submitted Yet'), findsOneWidget);
      expect(find.textContaining('No grades have been submitted yet'), findsOneWidget);

      bloc.close();
    });

    testWidgets('shows grade cards and summary count bar when grades are present', (tester) async {
      repo.clearances = [
        const GradeClearanceModel(
          clearanceId: 'c-1',
          userId: 'user-1',
          termId: 'term-2',
          isCleared: true,
        ),
      ];
      repo.gradesByTerm['term-2'] = [
        const GradeModel(
          termId: 'term-2',
          gradeId: 'g-1',
          studyLoadId: 'sl-1',
          midtermGrade: 1.75,
          finalGrade: 2.00,
          remarks: 1,
          remarksLabel: 'Passed',
          subjectCode: 'IT 311',
          subjectTitle: 'Systems Integration and Architecture',
          className: 'BSIT-3A',
          teacherName: 'Prof. Rizal',
        ),
        const GradeModel(
          termId: 'term-2',
          gradeId: 'g-2',
          studyLoadId: 'sl-2',
          midtermGrade: 2.25,
          finalGrade: null, // Midterm only!
          remarks: null,
          remarksLabel: null,
          subjectCode: 'IT 312',
          subjectTitle: 'Mobile App Development',
          className: 'BSIT-3A',
          teacherName: 'Prof. Luna',
        ),
      ];

      final bloc = GradesBloc(repo);
      await tester.pumpWidget(createWidgetUnderTest(bloc));
      await tester.pump();
      await tester.pumpAndSettle();

      // Summary Bar counts
      expect(find.text('Total Subjects'), findsOneWidget);
      expect(find.text('2'), findsWidgets); // count chip
      expect(find.text('Passed'), findsWidgets);
      expect(find.text('Pending Final'), findsOneWidget);

      // Table rows (desktop width → DataTable)
      expect(find.byType(DataTable), findsOneWidget);
      expect(find.text('IT 311'), findsOneWidget);
      expect(find.text('Systems Integration and Architecture'), findsOneWidget);
      expect(find.text('1.75'), findsOneWidget);
      expect(find.text('2.0'), findsOneWidget);
      expect(find.textContaining('Prof. Rizal'), findsOneWidget);

      // Midterm-only row
      expect(find.text('IT 312'), findsOneWidget);
      expect(find.text('Mobile App Development'), findsOneWidget);
      expect(find.text('2.25'), findsOneWidget);
      expect(find.text('—'), findsWidgets); // Final grade displays "—" and Remarks displays "—"
      expect(find.textContaining('Prof. Luna'), findsOneWidget);

      bloc.close();
    });

    testWidgets('uses compact rows instead of a table on phones', (tester) async {
      tester.view.physicalSize = const Size(390, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      repo.clearances = [
        const GradeClearanceModel(
          clearanceId: 'c-2',
          userId: 'user-1',
          termId: 'term-2',
          isCleared: true,
        ),
      ];
      repo.gradesByTerm['term-2'] = [
        const GradeModel(
          termId: 'term-2',
          gradeId: 'g-1',
          studyLoadId: 'sl-1',
          midtermGrade: 1.75,
          finalGrade: 2.00,
          remarks: 1,
          remarksLabel: 'Passed',
          subjectCode: 'IT 311',
          subjectTitle: 'Systems Integration and Architecture',
          className: 'BSIT-3A',
          teacherName: 'Prof. Rizal',
          units: 3,
        ),
      ];

      final bloc = GradesBloc(repo);
      await tester.pumpWidget(createWidgetUnderTest(bloc));
      await tester.pump();
      await tester.pumpAndSettle();

      expect(find.byType(DataTable), findsNothing);
      expect(find.textContaining('IT 311 ·'), findsOneWidget);
      expect(find.textContaining('Mid 1.75'), findsOneWidget);
      expect(find.textContaining('Final 2.0'), findsOneWidget);
      // The remark is plain text on phones, not a coloured badge.
      expect(find.byType(StatusBadge), findsNothing);
      expect(find.text('Passed'), findsWidgets);

      bloc.close();
    });
  });

  group('GradeModel', () {
    test('parses units from JSON', () {
      final grade = GradeModel.fromJson(const {
        'gradeId': 'g-1',
        'studyLoadId': 'sl-1',
        'subjectCode': 'IT 311',
        'units': 3,
      });

      expect(grade.units, 3.0);
    });

    test('leaves units null when the API omits it', () {
      final grade = GradeModel.fromJson(const {
        'gradeId': 'g-1',
        'studyLoadId': 'sl-1',
      });

      expect(grade.units, isNull);
    });
  });
}
