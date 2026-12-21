/// Every Teacher and Program Head page fits a laptop screen: no sideways scrolling and no overflow
/// stripes, at 1280, 1366 and 1920 wide, with long names and subject titles. Measured in Inter, the
/// app's font -- the test font draws every letter as a full square and would measure twice as wide.
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sis_teacher_app/blocs/auth_bloc.dart';
import 'package:sis_teacher_app/injection.dart';
import 'package:sis_teacher_app/services/auth_service.dart';

import 'menu_test.dart' show FakeAuthService, buildTeacherApp;
import 'role_permissions.dart';

Future<void> _loadInter() async {
  final loader = FontLoader('Inter');
  for (final w in ['Regular', 'Medium', 'SemiBold', 'Bold']) {
    loader.addFont(Future.value(ByteData.view(File('assets/fonts/Inter-$w.ttf').readAsBytesSync().buffer)));
  }
  await loader.load();
}

// Long on purpose: the real data has titles and names this long.
const _students = [
  'Dela Cruz-Villanueva, Maria Angelica Francesca',
  'Reyes, Mark Anthony',
  'Lapingcao, Juan Miguel Christopher',
  'Lim, Grace',
  'Tan, Rico',
];

Future<http.Response> _api(http.Request req) async {
  final path = req.url.path.toLowerCase();
  Object body = <Object>[];
  if (path.endsWith('/api/academicterms')) {
    body = [
      {'termID': 't1', 'schoolYear': '2026-2027', 'semester': 1, 'isActive': true},
      {'termID': 't0', 'schoolYear': '2025-2026', 'semester': 2, 'isActive': false},
    ];
  } else if (path.endsWith('/api/academicterms/active')) {
    body = {'termID': 't1', 'schoolYear': '2026-2027', 'semester': 1, 'isActive': true};
  } else if (path.endsWith('/api/userdetails')) {
    body = req.url.queryParameters['role'] == '3'
        ? [
            {'userID': 't1', 'firstname': 'Ben', 'lastname': 'Teach', 'email': 'ben.teach@dbtc-cebu.edu.ph', 'role': 3, 'roleName': 'Teacher', 'programID': 1, 'programCode': 'BTVTED-MT'},
            {'userID': 't2', 'firstname': 'Maria Amor Esperanza', 'lastname': 'Tolentino-Villareal', 'email': 'mariaamoresperanza.tolentinovillareal@dbtc-cebu.edu.ph', 'role': 3, 'roleName': 'Teacher', 'programID': 1, 'programCode': 'BTVTED-MT'},
          ]
        : <Object>[];
  } else if (path.contains('/api/studyloads/class/')) {
    body = [
      for (final (i, n) in _students.indexed)
        {'studyLoadID': 'sl$i', 'studentUserID': 'u$i', 'studentName': n, 'subjectCode': 'IT 101A', 'subjectTitle': 'Introduction to Human Computer Interactions and Design', 'className': 'BTVTED-MT 1A', 'loadStatus': 'Enrolled'},
    ];
  } else if (path.contains('/api/grades/student/')) {
    body = [
      {'gradeID': 'h1', 'studyLoadID': 'sl1', 'subjectCode': 'IT 311A', 'subjectTitle': 'Systems Integration and Architecture with Laboratory', 'units': 3, 'termLabel': '2026-2027 (1st Sem)', 'midtermGrade': 1.75, 'finalGrade': 1.5, 'remarksLabel': 'Passed'},
      {'gradeID': 'h2', 'studyLoadID': 'sl2', 'subjectCode': 'GEC 102', 'subjectTitle': 'Understanding the Self', 'units': 3, 'termLabel': '2025-2026 (2nd Sem)', 'midtermGrade': 3.5, 'finalGrade': 4.0, 'remarksLabel': 'Failed'},
    ];
  } else if (path.contains('/api/grades/class/')) {
    body = [
      for (final (i, n) in _students.indexed)
        {'gradeID': 'g$i', 'studyLoadID': 'sl$i', 'studentName': n, 'midtermGrade': 1.75 + i * 0.5, if (i < 3) 'finalGrade': 2.0 + i},
    ];
  } else if (path.endsWith('/api/subjects')) {
    body = [
      {'subjectID': 's1', 'subjectCode': 'IT 101A', 'subjectTitle': 'Introduction to Human Computer Interactions and Design', 'lecUnits': 2, 'labUnits': 1, 'lecHours': 2, 'labHours': 3, 'programID': 1, 'yearLevel': 1, 'defaultSemester': 1},
      {'subjectID': 's2', 'subjectCode': 'CHEM 01A', 'subjectTitle': 'Chemistry for Engineers, Lecture and Laboratory', 'lecUnits': 3, 'labUnits': 1, 'lecHours': 3, 'labHours': 3, 'programID': 1, 'yearLevel': 1, 'defaultSemester': 1},
    ];
  } else if (path.endsWith('/api/classes')) {
    Map<String, Object?> cls(String id, String subj, String code, String title, String section, String? teacher, List<Map<String, String>> sched) => {
          'classID': id, 'subjectID': subj, 'subjectCode': code, 'subjectTitle': title, 'termID': 't1', 'termSchoolYear': '2026-2027', 'termSemester': 1,
          'className': section, 'enrolledCount': 38, 'userID': teacher == null ? null : 't1', 'teacherName': teacher, 'programCode': 'BTVTED-MT', 'units': 3,
          'schedules': [for (final (j, s) in sched.indexed) {'scheduleID': '$id-$j', 'classID': id, ...s}],
        };
    body = [
      cls('c1', 's1', 'IT 101A', 'Introduction to Human Computer Interactions and Design', 'BTVTED-MT 1A', 'Tolentino-Villareal, Maria Amor Esperanza', [
        {'daysOfWeek': 'M/W/F', 'startTime': '07:30:00', 'endTime': '09:00:00', 'room': 'Computer Laboratory 2'},
        {'daysOfWeek': 'TTH', 'startTime': '13:00:00', 'endTime': '16:00:00', 'room': 'Chem Lab 2'},
      ]),
      cls('c2', 's2', 'CHEM 01A', 'Chemistry for Engineers, Lecture and Laboratory', 'BTVTED-MT 1B', null, []),
      cls('c3', 's1', 'IT 101A', 'Introduction to Human Computer Interactions and Design', 'BTVTED-MT 1C', 'Ben Teach', [
        {'daysOfWeek': 'S', 'startTime': '08:00:00', 'endTime': '12:00:00', 'room': 'Field'},
      ]),
    ];
  }
  return http.Response(jsonEncode(body), 200);
}

void main() {
  setUpAll(_loadInter);

  for (final width in [1280.0, 1366.0, 1920.0]) {
    for (final head in [false, true]) {
      final who = head ? 'Program Head' : 'Teacher';
      testWidgets('$who pages fit a ${width.toInt()}px screen', (tester) async {
        final problems = <String>[];
        final previous = FlutterError.onError;
        FlutterError.onError = (d) => problems.add(d.exceptionAsString().split('\n').first);
        addTearDown(() => FlutterError.onError = previous);

        void check(String where) {
          for (final s in tester.stateList<ScrollableState>(find.byType(Scrollable))) {
            if (s.position.axis == Axis.horizontal && s.position.maxScrollExtent > 0) {
              problems.add('$where scrolls sideways by ${s.position.maxScrollExtent.toStringAsFixed(0)}px');
            }
          }
          final e = tester.takeException();
          if (e != null) problems.add('$where: $e');
          final found = List.of(problems);
          problems.clear();
          expect(found, isEmpty, reason: where);
        }

        await http.runWithClient(() async {
          await getIt.reset();
          setupLocator();
          getIt.allowReassignment = true;
          getIt.registerSingleton<AuthService>(FakeAuthService());
          tester.view.physicalSize = Size(width, 768);
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.reset);

          final auth = AuthenticatedState(
            email: 'mariaamoresperanza.tolentinovillareal@dbtc-cebu.edu.ph',
            role: head ? 4 : 3,
            roleName: who,
            userId: 't1',
            permissions: head ? programHeadPermissions : teacherPermissions,
            fullName: 'Maria Amor Esperanza Tolentino-Villareal',
          );
          await tester.pumpWidget(buildTeacherApp(auth));
          await tester.pumpAndSettle();
          expect(find.textContaining('Introduction to Human Computer'), findsWidgets, reason: 'My Classes shows the classes');
          check('My Classes');

          for (final p in ['Grades', if (head) 'Program Overview', if (head) 'Faculty', 'Profile']) {
            await tester.tap(find.byKey(ValueKey('nav_$p')));
            await tester.pumpAndSettle();
            if (p == 'Grades') expect(find.text(_students.first), findsWidgets, reason: 'the grade sheet shows the students');
            if (p == 'Faculty') expect(find.textContaining('Tolentino-Villareal'), findsWidgets, reason: 'Faculty lists the teachers');
            check(p);
          }

          if (head) {
            await tester.tap(find.byKey(const ValueKey('nav_Program Overview')));
            await tester.pumpAndSettle();
            await tester.tap(find.text('IT 101A').first);
            await tester.pumpAndSettle();
            check('Class detail');
            await tester.tap(find.text(_students.first).first);
            await tester.pumpAndSettle();
            check('Student grade history');
          }
        }, () => MockClient(_api));
      });
    }
  }
}
