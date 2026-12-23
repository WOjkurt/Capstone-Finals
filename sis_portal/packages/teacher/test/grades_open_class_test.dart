// A6 (batch 3): "Enter grades" from My Classes could open a different class, and afterwards the
// term filter stopped working: every term change jumped back to all terms to look for it.
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sis_teacher_app/blocs/auth_bloc.dart';
import 'package:sis_teacher_app/blocs/grades_bloc.dart';
import 'package:sis_teacher_app/injection.dart';
import 'package:sis_teacher_app/models/class_models.dart';
import 'package:sis_teacher_app/models/grading_models.dart';
import 'package:sis_teacher_app/models/setup_models.dart';
import 'package:sis_teacher_app/repositories/class_repository.dart';
import 'package:sis_teacher_app/repositories/grades_repository.dart';
import 'package:sis_teacher_app/views/grades_view.dart';

const _a = ClassModel(classId: 'cls-a', subjectId: 's1', subjectCode: 'IT 101', termId: 't1', className: 'BSIT 1A');
const _b = ClassModel(classId: 'cls-b', subjectId: 's2', subjectCode: 'IT 202', termId: 't0', className: 'BSIT 2B');

class _FakeClasses implements ClassRepository {
  final classCalls = <String?>[];
  final rosterCalls = <String>[];

  @override
  Future<List<AcademicTermModel>> getTerms() async => const [
        AcademicTermModel(termId: 't1', schoolYear: '2026-2027', semester: 1, isActive: true),
        AcademicTermModel(termId: 't0', schoolYear: '2025-2026', semester: 2),
      ];

  @override
  Future<List<ClassModel>> getMyClasses({required String teacherUserId, String? termId}) async {
    classCalls.add(termId);
    return switch (termId) { 't1' => [_a], 't0' => [_b], _ => [_a, _b] };
  }

  @override
  Future<List<ClassRosterItemModel>> getClassRoster(String classId) async {
    rosterCalls.add(classId);
    return const [];
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeGrades implements GradesRepository {
  @override
  Future<List<GradeModel>> getClassGrades(String classId) async => const [];
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late _FakeClasses classes;

  Future<Future<void> Function(String?)> mount(WidgetTester tester, {String? first}) async {
    late StateSetter setOuter;
    String? wanted = first;
    final auth = AuthenticatedState(
        email: 'ben@dbtc-cebu.edu.ph', role: 3, roleName: 'Teacher', userId: 'u1', permissions: const {});
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: BlocProvider(
          create: (_) => GradesBloc(classes, _FakeGrades()),
          child: StatefulBuilder(builder: (context, set) {
            setOuter = set;
            return GradesView(auth: auth, initialClassId: wanted);
          }),
        ),
      ),
    ));
    return (id) async {
      setOuter(() => wanted = id);
      await tester.pumpAndSettle();
    };
  }

  setUp(() async {
    await getIt.reset();
    classes = _FakeClasses();
    getIt.registerSingleton<ClassRepository>(classes);
  });

  testWidgets('a class from another term, asked for after the page opened, is opened', (tester) async {
    tester.view.physicalSize = const Size(1600, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final open = await mount(tester);
    await tester.pumpAndSettle();
    expect(classes.rosterCalls.last, 'cls-a');

    await open('cls-b');
    expect(classes.rosterCalls.last, 'cls-b');
    expect(find.textContaining('IT 202 — BSIT 2B'), findsOneWidget);
  });

  testWidgets('after opening it, choosing a term stays on that term', (tester) async {
    tester.view.physicalSize = const Size(1600, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await mount(tester, first: 'cls-b');
    await tester.pumpAndSettle();
    expect(classes.rosterCalls.last, 'cls-b');

    await tester.tap(find.byKey(const ValueKey('term_dropdown')));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('2026-2027 (1st Sem)').last);
    await tester.pumpAndSettle();

    expect(classes.classCalls.last, 't1');
    expect(classes.rosterCalls.last, 'cls-a');
    expect(find.textContaining('IT 202'), findsNothing);
  });
}
