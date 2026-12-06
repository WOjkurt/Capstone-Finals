import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sis_college_head_app/blocs/students_bloc.dart';
import 'package:sis_college_head_app/injection.dart';
import 'package:sis_college_head_app/models/grading_models.dart';
import 'package:sis_college_head_app/repositories/class_repository.dart';
import 'package:sis_college_head_app/repositories/setup_repository.dart';
import 'package:sis_college_head_app/repositories/student_repository.dart';
import 'package:sis_college_head_app/views/students_view.dart';
import 'package:sis_college_head_app/views/widgets/student_load_dialog.dart';
import 'test_helpers.dart';

const _student = UserSearchResultModel(
  userId: 'usr-1',
  firstname: 'Ada',
  lastname: 'Lovelace',
  email: 'ada@dbtc-cebu.edu.ph',
  programCode: 'BSIT',
  yearLevel: 2,
  role: 5,
  lrn: '123456789012',
);

final _termsJson = [
  {'termID': 'term-old', 'schoolYear': '2025-2026', 'semester': 2, 'isActive': false},
  {'termID': 'term-active', 'schoolYear': '2026-2027', 'semester': 1, 'isActive': true},
  {'termID': 'term-next', 'schoolYear': '2026-2027', 'semester': 2, 'isActive': false},
];

final _studentJson = {
  'userID': 'usr-1',
  'firstname': 'Ada',
  'lastname': 'Lovelace',
  'email': 'ada@dbtc-cebu.edu.ph',
  'programCode': 'BSIT',
  'yearLevel': 2,
  'lrn': '123456789012',
  'hasLrn': true,
};

Map<String, dynamic> _load(String code, String status, {bool forced = false}) => {
      'studyLoadId': 'sl-$code',
      'subjectCode': code,
      'subjectTitle': '$code title',
      'className': 'BSIT 2A',
      'teacherName': 'J. Teacher',
      'loadStatus': status,
      'termLabel': '2026-2027 (1st Sem)',
      'isForced': forced,
    };

Map<String, dynamic> _proposedItem() => {
      'subjectId': 'subj-1',
      'subjectCode': 'IT211',
      'subjectTitle': 'Data Structures',
      'classId': 'cls-1',
      'className': 'BSIT 2A',
      'matchType': 'auto',
      'category': 'regular',
      'subjectYearLevel': 2,
      'units': 3.0,
      'prerequisiteStatus': 'met',
      'prerequisiteMessages': <dynamic>[],
      'alreadyPassed': false,
      'alreadyEnrolledThisTerm': false,
      'standingStatus': 'not_required',
      'corequisites': <dynamic>[],
      'options': <dynamic>[],
    };

Map<String, Object?> _irregularJson(
  String name, {
  String userId = 'u-1',
  String program = 'BSIT',
  double backUnits = 3,
  bool ready = false,
  String? since,
  String? lrn,
}) =>
    {
      'userId': userId,
      'studentName': name,
      'programCode': program,
      'yearLevel': 2,
      'lrn': lrn,
      'backMajorUnitsPassed': backUnits,
      'readyToBeRegular': ready,
      'irregularSince': since,
    };

Future<void> _registerRepos(http.Client client) async {
  await getIt.reset();
  getIt.registerSingleton<ClassRepository>(
      ClassRepository(MockAuthService(), client));
  getIt.registerSingleton<AcademicSetupRepository>(
      AcademicSetupRepository(MockAuthService(), client));
  getIt.registerSingleton<StudentRepository>(
      StudentRepository(MockAuthService(), client));
}

Map<String, Object?> _studentRow(String id, String first, String last,
        {String program = 'BSIT', int year = 2, String? lrn, String? studentId,
        String standing = 'Studying'}) =>
    {
      'userID': id,
      'firstname': first,
      'lastname': last,
      'email': '${first.toLowerCase()}@dbtc-cebu.edu.ph',
      'programCode': program,
      'yearLevel': year,
      'lrn': lrn,
      'studentID': studentId,
      'standing': standing,
    };

/// A college of four: Ada (regular), Ana (irregular, ready), Ben (irregular, BSME) and Grace
/// (graduated).
MockClient _college({
  void Function(Map<String, String> query)? onSearch,
  void Function(Uri url)? onLoads,
  bool irregularFails = false,
  bool studentsFail = false,
}) {
  return MockClient((req) async {
    switch (req.url.path) {
      case '/api/AcademicTerms':
        return http.Response(jsonEncode(_termsJson), 200);
      case '/api/students/search':
        onSearch?.call(req.url.queryParameters);
        if (studentsFail) return http.Response('{"message":"down"}', 500);
        return http.Response(
            jsonEncode([
              _studentRow('usr-1', 'Ada', 'Lovelace', lrn: '123456789012'),
              _studentRow('u-ana', 'Ana', 'Cruz', year: 3, studentId: '23017834'),
              _studentRow('u-ben', 'Ben', 'Santos', program: 'BSME', year: 1),
              _studentRow('u-grad', 'Grace', 'Hopper', standing: 'Graduated'),
            ]),
            200);
      case '/api/student-records/irregular':
        if (irregularFails) return http.Response('{"message":"down"}', 500);
        return http.Response(
            jsonEncode([
              _irregularJson('Ana Cruz', userId: 'u-ana', backUnits: 6, ready: true),
              _irregularJson('Ben Santos', userId: 'u-ben', program: 'BSME'),
            ]),
            200);
      case '/api/studyloads/student/usr-1':
        onLoads?.call(req.url);
        return http.Response(jsonEncode([_load('IT211', 'Enrolled')]), 200);
    }
    return http.Response('[]', 200);
  });
}

void _setDesktopSize(WidgetTester tester) {
  tester.view.physicalSize = const Size(1440, 900);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(() => tester.view.resetPhysicalSize());
}

void main() {
  group('StudentRepository', () {
    test('searchStudents calls GET /api/students/search with q', () async {
      Uri? captured;
      final client = MockClient((req) async {
        captured = req.url;
        return http.Response(jsonEncode([_studentJson]), 200);
      });

      final results = await StudentRepository(MockAuthService(), client)
          .searchStudents(' 123456789012 ');

      expect(captured!.path, '/api/students/search');
      expect(captured!.queryParameters['q'], '123456789012');
      expect(results.single.fullName, 'Ada Lovelace');
      expect(results.single.lrn, '123456789012');
    });

    test('getAllStudents asks for the whole college in one call', () async {
      Uri? captured;
      final client = MockClient((req) async {
        captured = req.url;
        return http.Response(jsonEncode([{..._studentJson, 'studentID': '23017834'}]), 200);
      });

      final all = await StudentRepository(MockAuthService(), client).getAllStudents();

      expect(captured!.path, '/api/students/search');
      expect(captured!.queryParameters, {'limit': '2000'});
      expect(all.single.studentId, '23017834');
    });
  });

  group('StudentsBloc', () {
    StudentsBloc buildBloc(http.Client client) => StudentsBloc(
          StudentRepository(MockAuthService(), client),
          AcademicSetupRepository(MockAuthService(), client),
        );

    Future<StudentsBloc> started(http.Client client) async {
      final bloc = buildBloc(client);
      addTearDown(bloc.close);
      bloc.add(StudentsStarted());
      await bloc.stream.firstWhere((s) => !s.isLoading);
      return bloc;
    }

    test('loads the terms newest first, on the active one, and every student in one call',
        () async {
      final searches = <Map<String, String>>[];
      final bloc = await started(_college(onSearch: searches.add));

      expect(bloc.state.terms.map((t) => t.termId), ['term-next', 'term-active', 'term-old']);
      expect(bloc.state.selectedTermId, 'term-active');
      expect(searches, [
        {'limit': '2000'}
      ]);
      expect(bloc.state.students.length, 4);
    });

    test('refreshing keeps the chosen term while it still exists', () async {
      final bloc = await started(_college());
      bloc.add(StudentsTermSelected('term-old'));
      await bloc.stream.firstWhere((s) => s.selectedTermId == 'term-old');

      bloc.add(StudentsStarted());
      await bloc.stream.firstWhere((s) => !s.isLoading);

      expect(bloc.state.selectedTermId, 'term-old');
    });

    test('opens on students still studying, by surname', () async {
      final bloc = await started(_college());

      expect(bloc.state.standing, StudentStandings.studying);
      expect(bloc.state.visible.map((s) => s.lastname), ['Cruz', 'Lovelace', 'Santos']);
    });

    test('irregular students are part of the one list, with their progress', () async {
      final bloc = await started(_college());

      expect(bloc.state.irregularFor('u-ana')!.readyToBeRegular, isTrue);
      expect(bloc.state.irregularFor('u-ben')!.progressLabel, '3/6 units');
      expect(bloc.state.irregularFor('usr-1'), isNull);
    });

    test('the type filter picks regular, irregular, or ready to be regular', () async {
      final bloc = await started(_college());

      Future<List<String>> pick(StudentType t) async {
        bloc.add(StudentsTypeSelected(t));
        await bloc.stream.firstWhere((s) => s.type == t);
        return bloc.state.visible.map((s) => s.userId).toList();
      }

      expect(await pick(StudentType.regular), ['usr-1']);
      expect(await pick(StudentType.irregular), ['u-ana', 'u-ben']);
      expect(await pick(StudentType.ready), ['u-ana']);
    });

    test('program, year and standing narrow on screen, with no further API call', () async {
      final searches = <Map<String, String>>[];
      final bloc = await started(_college(onSearch: searches.add));

      bloc.add(StudentsProgramFiltered('BSME'));
      await bloc.stream.firstWhere((s) => s.programCode == 'BSME');
      expect(bloc.state.visible.map((s) => s.userId), ['u-ben']);

      bloc.add(StudentsProgramFiltered(null));
      bloc.add(StudentsYearFiltered(3));
      await bloc.stream.firstWhere((s) => s.yearLevel == 3 && s.programCode == null);
      expect(bloc.state.visible.map((s) => s.userId), ['u-ana']);

      bloc.add(StudentsYearFiltered(null));
      bloc.add(StudentsStandingSelected(StudentStandings.graduated));
      await bloc.stream.firstWhere((s) => s.standing == StudentStandings.graduated);
      expect(bloc.state.visible.map((s) => s.userId), ['u-grad']);

      bloc.add(StudentsStandingSelected(null));
      await bloc.stream.firstWhere((s) => s.standing == null);
      expect(bloc.state.visible.length, 4);
      expect(searches.length, 1);
    });

    test('the search matches name, student number, LRN or email', () async {
      final bloc = await started(_college());

      Future<List<String>> search(String q) async {
        bloc.add(StudentsQueryChanged(q));
        await bloc.stream.firstWhere((s) => s.query == q);
        return bloc.state.visible.map((s) => s.userId).toList();
      }

      expect(await search('love'), ['usr-1']);
      expect(await search('23017834'), ['u-ana']);
      expect(await search('1234567890'), ['usr-1']);
      expect(await search('ben@'), ['u-ben']);
      expect(await search('nobody'), isEmpty);
    });

    test('offers the programs and years present', () async {
      final bloc = await started(_college());

      expect(bloc.state.programCodes, ['BSIT', 'BSME']);
      expect(bloc.state.yearLevels, [1, 2, 3]);
    });

    test('a failed irregular load still lists everyone, and says no one is marked', () async {
      final bloc = await started(_college(irregularFails: true));

      expect(bloc.state.students.length, 4);
      expect(bloc.state.irregular, isEmpty);
      expect(bloc.state.irregularError, isNotNull);
    });

    test('a failed student load is reported', () async {
      final bloc = await started(_college(studentsFail: true));

      expect(bloc.state.students, isEmpty);
      expect(bloc.state.errorMessage, isNotNull);
      expect(bloc.state.terms, isNotEmpty);
    });
  });

  group('IrregularStudentModel', () {
    test('parses the standing fields', () {
      final m = IrregularStudentModel.fromJson(_irregularJson('Cruz, Ana',
          backUnits: 6, ready: true, since: '2025-08-01T00:00:00Z'));

      expect(m.studentName, 'Cruz, Ana');
      expect(m.backMajorUnitsPassed, 6);
      expect(m.readyToBeRegular, isTrue);
      expect(m.irregularSince, isNotNull);
      expect(m.progressLabel, '6/6 units');
    });

    test('defaults missing fields rather than throwing', () {
      final m = IrregularStudentModel.fromJson(const {'userId': 'u1'});

      expect(m.studentName, 'Unknown Student');
      expect(m.backMajorUnitsPassed, 0);
      expect(m.readyToBeRegular, isFalse);
      expect(m.irregularSince, isNull);
    });

    test('drops a trailing .0 from the progress label', () {
      expect(
          IrregularStudentModel.fromJson(_irregularJson('A', backUnits: 4.5))
              .progressLabel,
          '4.5/6 units');
      expect(
          IrregularStudentModel.fromJson(_irregularJson('A', backUnits: 3))
              .progressLabel,
          '3/6 units');
    });

    test('becomes a search result so one row can open the study load', () {
      final m = IrregularStudentModel.fromJson(
          _irregularJson('Ada Lovelace', userId: 'usr-1', lrn: '123'));
      final r = m.asSearchResult();

      expect(r.userId, 'usr-1');
      expect(r.fullName, 'Ada Lovelace');
      expect(r.programCode, 'BSIT');
      expect(r.hasLrn, isTrue);
    });
  });

  group('StudentsView', () {
    Future<void> pumpView(WidgetTester tester, http.Client client) async {
      _setDesktopSize(tester);
      await _registerRepos(client);
      final bloc = StudentsBloc(getIt<StudentRepository>(), getIt<AcademicSetupRepository>());
      addTearDown(bloc.close);
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: BlocProvider<StudentsBloc>.value(value: bloc, child: const StudentsView()),
        ),
      ));
      await tester.pumpAndSettle();
    }

    testWidgets('lists every student at once, irregular ones marked with their progress',
        (tester) async {
      await pumpView(tester, _college());

      expect(find.text('3 students'), findsOneWidget);
      expect(find.text('Ada Lovelace'), findsOneWidget);
      expect(find.text('Ready to be regular'), findsWidgets);
      expect(find.text('Irregular · 3/6 units'), findsOneWidget);
      // One list: no separate search button and no second roster.
      expect(find.text('Search'), findsNothing);
    });

    testWidgets('typing narrows the list as you go', (tester) async {
      await pumpView(tester, _college());

      await tester.enterText(find.byKey(const ValueKey('student_search_field')), 'santos');
      await tester.pumpAndSettle();

      expect(find.text('1 student'), findsOneWidget);
      expect(find.text('Ben Santos'), findsOneWidget);
      expect(find.text('Ada Lovelace'), findsNothing);
    });

    testWidgets('the type filter shows only irregular students', (tester) async {
      await pumpView(tester, _college());

      await tester.tap(find.byKey(const ValueKey('student_type_dropdown')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Irregular').last);
      await tester.pumpAndSettle();

      expect(find.text('2 students'), findsOneWidget);
      expect(find.text('Ada Lovelace'), findsNothing);
    });

    testWidgets('a graduate is badged once the standing filter lets them in', (tester) async {
      await pumpView(tester, _college());
      expect(find.text('Grace Hopper'), findsNothing);

      await tester.tap(find.byKey(const ValueKey('standing_dropdown')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Any standing').last);
      await tester.pumpAndSettle();

      expect(find.text('Grace Hopper'), findsOneWidget);
      expect(find.text('Graduated'), findsOneWidget);
    });

    testWidgets('Open shows the student load for the chosen term', (tester) async {
      String? loadsTermId;
      await pumpView(
        tester,
        _college(onLoads: (url) => loadsTermId = url.queryParameters['termId']),
      );

      await tester.tap(find.descendant(
        of: find.byKey(const ValueKey('student_row_usr-1')),
        matching: find.text('Open'),
      ));
      await tester.pumpAndSettle();

      expect(loadsTermId, 'term-active');
      expect(find.text('IT211 - IT211 title'), findsOneWidget);
    });

    testWidgets('the term picker says which term it is on', (tester) async {
      await pumpView(tester, _college());

      expect(find.byKey(const ValueKey('term_picker')), findsOneWidget);
      expect(find.textContaining('2026-2027'), findsWidgets);
    });
  });

  group('StudentLoadDialog', () {
    Future<void> pumpDialog(WidgetTester tester) async {
      await tester.pumpWidget(const MaterialApp(
        home: Scaffold(
          body: StudentLoadDialog(
            student: _student,
            termId: 'term-active',
            termLabel: '2026-2027 — 1st Sem',
          ),
        ),
      ));
      await tester.pumpAndSettle();
    }

    testWidgets('shows loads with statuses and a waiting-for-Registrar notice', (tester) async {
      _setDesktopSize(tester);
      await _registerRepos(MockClient((req) async {
        if (req.url.path == '/api/studyloads/student/usr-1') {
          return http.Response(jsonEncode([
            _load('IT211', 'Enrolled'),
            _load('IT212', 'Pending', forced: true),
            _load('IT213', 'Rejected'),
          ]), 200);
        }
        return http.Response('[]', 200);
      }));

      await pumpDialog(tester);

      expect(find.text('1 subject(s) waiting for Registrar approval.'), findsOneWidget);
      expect(find.text('Pending'), findsOneWidget);
      expect(find.text('Rejected'), findsOneWidget);
      expect(find.textContaining('Forced'), findsOneWidget);
      // View only: no Registrar actions here.
      expect(find.text('Finalize'), findsNothing);
      expect(find.text('Reject'), findsNothing);
      expect(find.text('Drop'), findsNothing);
    });

    testWidgets('shows a hint when the student has no subjects this term', (tester) async {
      _setDesktopSize(tester);
      await _registerRepos(MockClient((req) async => http.Response('[]', 200)));

      await pumpDialog(tester);

      expect(find.textContaining('No subjects for this term yet.'), findsOneWidget);
    });

    testWidgets('Build study load opens the builder without Enroll now, saves as Pending, then refreshes',
        (tester) async {
      _setDesktopSize(tester);
      bool? capturedAsPending;
      var loadFetches = 0;
      await _registerRepos(MockClient((req) async {
        switch (req.url.path) {
          case '/api/studyloads/student/usr-1':
            loadFetches++;
            return http.Response(
                jsonEncode(capturedAsPending == null
                    ? []
                    : [_load('IT211', 'Pending')]),
                200);
          case '/api/AcademicTerms':
            return http.Response(jsonEncode(_termsJson), 200);
          case '/api/studyloads/proposed-block':
            return http.Response(jsonEncode([_proposedItem()]), 200);
          case '/api/studyloads/enroll-batch':
            capturedAsPending =
                (jsonDecode(req.body) as Map<String, dynamic>)['asPending'] as bool?;
            return http.Response(jsonEncode([
              {'classId': 'cls-1', 'enrolled': true, 'studyLoadId': 'sl-1', 'reasons': []}
            ]), 200);
        }
        return http.Response('[]', 200);
      }));

      await pumpDialog(tester);
      expect(loadFetches, 1);

      await tester.tap(find.byKey(const ValueKey('build_study_load_button')));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('save_as_pending_button')), findsOneWidget);
      expect(find.byKey(const ValueKey('enroll_now_button')), findsNothing);

      await tester.tap(find.byKey(const ValueKey('save_as_pending_button')));
      await tester.pumpAndSettle();

      expect(capturedAsPending, isTrue);
      expect(loadFetches, 2);
      expect(find.text('1 subject(s) waiting for Registrar approval.'), findsOneWidget);
    });
  });
}
