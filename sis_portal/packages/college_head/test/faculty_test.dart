import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sis_college_head_app/blocs/faculty_bloc.dart';
import 'package:sis_college_head_app/injection.dart';
import 'package:sis_college_head_app/models/class_models.dart';
import 'package:sis_college_head_app/repositories/class_repository.dart';
import 'package:sis_college_head_app/repositories/setup_repository.dart';
import 'package:sis_college_head_app/repositories/teacher_repository.dart';
import 'package:sis_college_head_app/views/assign_teachers_view.dart';
import 'package:sis_college_head_app/views/teaching_staff_view.dart';
import 'package:sis_college_head_app/views/widgets/assign_teacher_dialog.dart';
import 'test_helpers.dart';

final _termsJson = [
  {'termID': 'term-active', 'schoolYear': '2026-2027', 'semester': 1, 'isActive': true},
  {'termID': 'term-next', 'schoolYear': '2026-2027', 'semester': 2, 'isActive': false},
];

final _programsJson = [
  {'programID': 1, 'programCode': 'BSIT', 'programName': 'Information Technology'},
  {'programID': 2, 'programCode': 'BSME', 'programName': 'Mechanical Engineering'},
];

Map<String, dynamic> _teacher(String id, String first, String last, int? programId) => {
      'userID': id,
      'firstname': first,
      'lastname': last,
      'email': '$first@dbtc-cebu.edu.ph'.toLowerCase(),
      'programID': programId,
      'role': 3,
    };

final _teachersJson = [
  _teacher('t-it', 'Ian', 'Itteacher', 1),
  _teacher('t-me', 'Mae', 'Meteacher', 2),
  _teacher('t-be', 'Ben', 'Basiced', null),
];

Map<String, dynamic> _class(String id, String code, int programId,
        {bool isMinor = false, String? teacherId, String? teacherName}) =>
    {
      'classID': id,
      'subjectID': 'subj-$id',
      'subjectCode': code,
      'subjectTitle': '$code title',
      'userID': teacherId,
      'teacherName': teacherName,
      'termID': 'term-active',
      'className': programId == 1 ? 'BSIT 1A' : 'BSME 1A',
      'isMinor': isMinor,
      'programID': programId,
      'schedules': <dynamic>[],
    };

List<Map<String, dynamic>> _classesJson() => [
      _class('c1', 'IT 101A', 1),
      _class('c2', 'THEO 101A', 1, isMinor: true),
      _class('c3', 'GEC 101A', 2, isMinor: true, teacherId: 't-be', teacherName: 'Ben Basiced'),
      _class('c4', 'ME 101A', 2, teacherId: 't-me', teacherName: 'Mae Meteacher'),
    ];

/// Fake API for the Faculty tab. [onPatch] sees each PATCH body.
MockClient _api({
  List<Map<String, dynamic>> Function()? classes,
  http.Response Function(http.Request req)? onPatch,
  void Function(Uri url)? onClassesGet,
}) {
  return MockClient((req) async {
    final path = req.url.path;
    if (path == '/api/AcademicTerms') return http.Response(jsonEncode(_termsJson), 200);
    if (path == '/api/AcademicPrograms') return http.Response(jsonEncode(_programsJson), 200);
    if (path == '/api/UserDetails') return http.Response(jsonEncode(_teachersJson), 200);
    if (path == '/api/Classes' && req.method == 'GET') {
      onClassesGet?.call(req.url);
      return http.Response(jsonEncode((classes ?? _classesJson)()), 200);
    }
    if (req.method == 'PATCH' && onPatch != null) return onPatch(req);
    return http.Response('[]', 200);
  });
}

FacultyBloc _bloc(http.Client client) => FacultyBloc(
      TeacherRepository(MockAuthService(), client),
      ClassRepository(MockAuthService(), client),
      AcademicSetupRepository(MockAuthService(), client),
    );

Future<void> _started(FacultyBloc bloc) async {
  bloc.add(FacultyStarted());
  await bloc.stream.firstWhere((s) => !s.isLoading && s.terms.isNotEmpty);
}

void main() {
  group('Repositories', () {
    test('searchTeachers asks for Teachers (3) and Program Heads (4), merged and sorted', () async {
      final queries = <Map<String, String>>[];
      final client = MockClient((req) async {
        queries.add(req.url.queryParameters);
        if (req.url.queryParameters['role'] == '4') {
          return http.Response(jsonEncode([
            {..._teacher('ph-it', 'Paula', 'Aquino', 1), 'role': 4},
          ]), 200);
        }
        return http.Response(jsonEncode(_teachersJson), 200);
      });

      final list = await TeacherRepository(MockAuthService(), client).searchTeachers(' ben ');

      expect(queries.toSet().length, 2);
      expect(queries.map((q) => q['role']).toSet(), {'3', '4'});
      expect(queries.every((q) => q['search'] == 'ben'), isTrue);
      expect(list.map((t) => t.userId), ['ph-it', 't-be', 't-it', 't-me']);
      expect(list.firstWhere((t) => t.userId == 't-be').programId, isNull);
      // Stamped with the role asked for, which the staff list's Role filter reads.
      expect(list.firstWhere((t) => t.userId == 'ph-it').role, 4);
      expect(list.firstWhere((t) => t.userId == 't-be').role, 3);
    });

    test('assignTeacher sends PATCH /api/classes/{id}/teacher with userID', () async {
      http.Request? captured;
      final client = MockClient((req) async {
        captured = req;
        return http.Response('{}', 200);
      });

      await ClassRepository(MockAuthService(), client).assignTeacher('c2', 't-be');

      expect(captured!.method, 'PATCH');
      expect(captured!.url.path, '/api/classes/c2/teacher');
      expect(jsonDecode(captured!.body), {'userID': 't-be'});
    });

    test('ClassModel parses isMinor and programId', () {
      final c = ClassModel.fromJson(_class('c2', 'THEO 101A', 1, isMinor: true));
      expect(c.isMinor, isTrue);
      expect(c.programId, 1);
      expect(ClassModel.fromJson({'classID': 'x', 'subjectID': 'y', 'termID': 'z', 'className': 'n'}).isMinor, isFalse);
    });
  });

  group('FacultyBloc', () {
    test('starts on the active term and loads its classes', () async {
      Uri? classesUrl;
      final bloc = _bloc(_api(onClassesGet: (u) => classesUrl = u));
      addTearDown(bloc.close);

      await _started(bloc);

      expect(bloc.state.selectedTermId, 'term-active');
      expect(classesUrl!.queryParameters['termId'], 'term-active');
      expect(bloc.state.programs.length, 2);
      expect(bloc.state.teachers.length, 3);
    });

    group('Assign teachers', () {
      test('lists classes without a teacher first, minors before majors', () async {
        final bloc = _bloc(_api());
        addTearDown(bloc.close);
        await _started(bloc);

        expect(bloc.state.visibleClasses.map((c) => c.subjectCode),
            ['THEO 101A', 'IT 101A', 'GEC 101A', 'ME 101A']);
        expect(bloc.state.unassignedCount, 2);
      });

      test('filters by program, subject kind and whether a teacher is assigned', () async {
        final bloc = _bloc(_api());
        addTearDown(bloc.close);
        await _started(bloc);

        bloc.add(ClassesFiltered(programId: 2));
        await bloc.stream.firstWhere((s) => s.classProgramId == 2);
        expect(bloc.state.visibleClasses.map((c) => c.classId), ['c3', 'c4']);

        bloc.add(ClassesFiltered(subjectKind: FacultySubjectKind.minor));
        await bloc.stream.firstWhere((s) => s.subjectKind == FacultySubjectKind.minor);
        expect(bloc.state.visibleClasses.map((c) => c.classId), ['c3']);

        bloc.add(ClassesFiltered(
            clearProgram: true, subjectKind: FacultySubjectKind.all,
            assignment: FacultyAssignment.unassigned));
        await bloc.stream.firstWhere((s) => s.assignment == FacultyAssignment.unassigned);
        expect(bloc.state.visibleClasses.map((c) => c.classId), ['c2', 'c1']);
      });

      test('the search matches subject, section or teacher', () async {
        final bloc = _bloc(_api());
        addTearDown(bloc.close);
        await _started(bloc);

        bloc.add(ClassesFiltered(query: 'mae'));
        await bloc.stream.firstWhere((s) => s.classQuery == 'mae');
        expect(bloc.state.visibleClasses.map((c) => c.classId), ['c4']);

        bloc.add(ClassesFiltered(query: 'theo'));
        await bloc.stream.firstWhere((s) => s.classQuery == 'theo');
        expect(bloc.state.visibleClasses.map((c) => c.classId), ['c2']);
      });
    });

    group('Teaching staff', () {
      test('lists everyone with their classes, by surname', () async {
        final bloc = _bloc(_api());
        addTearDown(bloc.close);
        await _started(bloc);

        final staff = bloc.state.staff;
        expect(staff.map((m) => m.teacher.userId), ['t-be', 't-it', 't-me']);
        expect(staff.firstWhere((m) => m.teacher.userId == 't-be').classes.single.classId, 'c3');
        expect(staff.firstWhere((m) => m.teacher.userId == 't-it').classes, isEmpty);
      });

      test('filters by program, by load this term, and by role', () async {
        final bloc = _bloc(_api());
        addTearDown(bloc.close);
        await _started(bloc);

        bloc.add(StaffFiltered(programId: 1));
        await bloc.stream.firstWhere((s) => s.staffProgramId == 1);
        expect(bloc.state.staff.map((m) => m.teacher.userId), ['t-it']);

        bloc.add(StaffFiltered(clearProgram: true, load: StaffLoad.free));
        await bloc.stream.firstWhere((s) => s.staffLoad == StaffLoad.free);
        expect(bloc.state.staff.map((m) => m.teacher.userId), ['t-it']);

        bloc.add(StaffFiltered(load: StaffLoad.teaching));
        await bloc.stream.firstWhere((s) => s.staffLoad == StaffLoad.teaching);
        expect(bloc.state.staff.map((m) => m.teacher.userId), ['t-be', 't-me']);

        bloc.add(StaffFiltered(load: StaffLoad.all, role: StaffRole.programHead));
        await bloc.stream.firstWhere((s) => s.staffRole == StaffRole.programHead);
        expect(bloc.state.staff, isEmpty);
      });

      test('the search finds a teacher by name or by a subject they teach', () async {
        final bloc = _bloc(_api());
        addTearDown(bloc.close);
        await _started(bloc);

        bloc.add(StaffFiltered(query: 'ian'));
        await bloc.stream.firstWhere((s) => s.staffQuery == 'ian');
        expect(bloc.state.staff.map((m) => m.teacher.userId), ['t-it']);

        bloc.add(StaffFiltered(query: 'GEC'));
        await bloc.stream.firstWhere((s) => s.staffQuery == 'GEC');
        expect(bloc.state.staff.map((m) => m.teacher.userId), ['t-be']);
      });

      test('the two tabs keep their own filters', () async {
        final bloc = _bloc(_api());
        addTearDown(bloc.close);
        await _started(bloc);

        bloc.add(StaffFiltered(query: 'nobody'));
        await bloc.stream.firstWhere((s) => s.staffQuery == 'nobody');

        expect(bloc.state.staff, isEmpty);
        expect(bloc.state.visibleClasses.length, 4);
      });
    });

    test('assigning reloads the classes and shows a success message', () async {
      var assigned = false;
      final bloc = _bloc(_api(
        classes: () => assigned
            ? [_class('c2', 'THEO 101A', 1, isMinor: true, teacherId: 't-be', teacherName: 'Ben Basiced')]
            : [_class('c2', 'THEO 101A', 1, isMinor: true)],
        onPatch: (req) {
          assigned = true;
          return http.Response('{}', 200);
        },
      ));
      addTearDown(bloc.close);
      await _started(bloc);
      expect(bloc.state.unassignedCount, 1);

      bloc.add(FacultyAssignRequested(classId: 'c2', teacherUserId: 't-be'));
      await bloc.stream.firstWhere((s) => s.successMessage != null);

      expect(bloc.state.unassignedCount, 0);
      expect(bloc.state.staff.firstWhere((m) => m.teacher.userId == 't-be').classes.single.classId, 'c2');
      expect(bloc.state.successMessage, 'Teacher assigned.');
    });

    test('a refused assignment shows the server message', () async {
      final bloc = _bloc(_api(
        onPatch: (req) => http.Response(
            jsonEncode({'message': 'Assigned user must have the Teacher role.'}), 400),
      ));
      addTearDown(bloc.close);
      await _started(bloc);

      bloc.add(FacultyAssignRequested(classId: 'c2', teacherUserId: 'x'));
      await bloc.stream.firstWhere((s) => s.errorMessage != null);

      expect(bloc.state.errorMessage, contains('Teacher role'));
      expect(bloc.state.isAssigning, isFalse);
    });
  });

  group('Faculty pages', () {
    Future<FacultyBloc> pump(WidgetTester tester, http.Client client, Widget page) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());
      await getIt.reset();
      getIt.registerSingleton<TeacherRepository>(TeacherRepository(MockAuthService(), client));
      final bloc = _bloc(client);
      addTearDown(bloc.close);
      bloc.add(FacultyStarted());
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(body: BlocProvider<FacultyBloc>.value(value: bloc, child: page)),
      ));
      await tester.pumpAndSettle();
      return bloc;
    }

    testWidgets('Assign teachers: assigns a no-program teacher to a minor class',
        (tester) async {
      Map<String, dynamic>? patchBody;
      String? patchPath;
      final client = _api(onPatch: (req) {
        patchPath = req.url.path;
        patchBody = jsonDecode(req.body) as Map<String, dynamic>;
        return http.Response('{}', 200);
      });
      await pump(tester, client, const AssignTeachersView());

      expect(find.text('4 classes · 2 without a teacher'), findsOneWidget);
      expect(find.text('No teacher yet'), findsNWidgets(2));

      // THEO 101A is listed first: no teacher, and a minor.
      await tester.tap(find.text('Assign teacher').first);
      await tester.pumpAndSettle();
      final dialog = find.byType(AssignTeacherDialog);
      await tester.tap(find.descendant(of: dialog, matching: find.text('Ben Basiced')));
      await tester.pumpAndSettle();
      await tester.tap(find.descendant(of: dialog, matching: find.text('Assign')));
      await tester.pumpAndSettle();

      expect(patchPath, '/api/classes/c2/teacher');
      expect(patchBody, {'userID': 't-be'});
    });

    testWidgets('Assign teachers: the teacher filter narrows to classes without one',
        (tester) async {
      await pump(tester, _api(), const AssignTeachersView());

      await tester.tap(find.byKey(const ValueKey('faculty_assignment_dropdown')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Without a teacher').last);
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('class_row_c1')), findsOneWidget);
      expect(find.byKey(const ValueKey('class_row_c2')), findsOneWidget);
      expect(find.byKey(const ValueKey('class_row_c4')), findsNothing);
    });

    testWidgets('Teaching staff: typing narrows the list and opening a teacher shows their classes',
        (tester) async {
      await pump(tester, _api(), const TeachingStaffView());

      expect(find.text('3 people'), findsOneWidget);
      await tester.enterText(find.byKey(const ValueKey('faculty_search_field')), 'Mae');
      await tester.pumpAndSettle();
      expect(find.text('1 person'), findsOneWidget);

      await tester.tap(find.text('Mae Meteacher'));
      await tester.pumpAndSettle();
      expect(find.textContaining('ME 101A'), findsOneWidget);
      expect(find.text('Change'), findsOneWidget);
    });
  });
}
