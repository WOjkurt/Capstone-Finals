import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sis_student_app/blocs/auth_bloc.dart';
import 'package:sis_student_app/injection.dart';
import 'package:sis_student_app/services/auth_service.dart';
import 'package:sis_student_app/theme/app_theme.dart';
import 'package:sis_student_app/views/main_layout_view.dart';
import 'role_permissions.dart';

class FakeAuthService implements AuthService {
  @override
  Future<Map<String, String>> getAuthHeaders() async => {'Authorization': 'Bearer t'};
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Sample data with long names and titles, so tight phone layouts are really tested.
Future<http.Response> fakeApi(http.Request req) async {
  final path = req.url.path.toLowerCase();
  // Released: this file is about the menu, not about grades being withheld.
  const term = {'termID': 't1', 'schoolYear': '2026-2027', 'semester': 1, 'isActive': true,
    'areGradesReleased': true};
  Object body = <Object>[];
  if (path.endsWith('/api/academicterms/active')) {
    body = term;
  } else if (path.endsWith('/api/academicterms')) {
    body = [term, {'termID': 't0', 'schoolYear': '2025-2026', 'semester': 2, 'isActive': false,
      'areGradesReleased': true}];
  } else if (path.contains('/api/studyloads/student/')) {
    Map<String, Object?> load(String code, String title, String days, String room) => {
          'studyLoadId': code, 'classId': code, 'subjectCode': code, 'subjectTitle': title, 'units': 3, 'className': 'BTVTED 2A',
          'teacherName': 'Maria Christina Dela Cruz-Santos', 'loadStatus': 'Enrolled', 'termLabel': '2026-2027 · 1st Semester',
          'schedules': [{'scheduleID': 's$code', 'classID': code, 'daysOfWeek': days, 'startTime': '08:00:00', 'endTime': '09:30:00', 'room': room}],
        };
    body = [
      load('TED 305A', 'The Teacher and the Community, School Culture and Organizational Leadership with Focus on the Philippine TVET System', 'M/W/F', 'Shop 2'),
      load('FT 102', 'Engineering Drawing', 'T/TH', 'R101'),
    ];
  } else if (path.contains('/api/gradeclearances/')) {
    body = [
      {'clearanceID': 'c1', 'userID': 'u1', 'termID': 't1', 'termLabel': '2026-2027 · 1st Semester', 'isCleared': true, 'clearedByUserName': 'Rita Reg', 'clearedAt': '2026-10-20T02:00:00Z'},
      {'clearanceID': 'c0', 'userID': 'u1', 'termID': 't0', 'termLabel': '2025-2026 · 2nd Semester', 'isCleared': false},
    ];
  } else if (path.contains('/api/grades/student/')) {
    body = [
      {'gradeId': 'g1', 'termId': 't1', 'subjectCode': 'TED 305A', 'subjectTitle': 'The Teacher and the Community, School Culture and Organizational Leadership', 'className': 'BTVTED 2A', 'units': 3, 'midtermGrade': 1.75, 'finalGrade': 1.5, 'remarks': 1, 'remarksLabel': 'Passed', 'teacherName': 'Maria Christina Dela Cruz-Santos', 'termLabel': '2026-2027 · 1st Semester'},
      {'gradeId': 'g2', 'termId': 't1', 'subjectCode': 'FT 102', 'subjectTitle': 'Engineering Drawing', 'className': 'BTVTED 2A', 'units': 3, 'midtermGrade': 3.0, 'finalGrade': 5.0, 'remarks': 2, 'remarksLabel': 'Failed', 'termLabel': '2026-2027 · 1st Semester'},
    ];
  } else if (path.endsWith('/api/me/reenrollment')) {
    body = {
      'state': 'OnHold', 'termLabel': '2026-2027 · 2nd Semester', 'closesOn': '2026-11-28',
      'reasons': ['You are not yet cleared for 2026-2027 · 1st Semester Bachelor of Technical-Vocational Teacher Education.', 'Please see the Registrar.'],
    };
  } else if (path.endsWith('/api/userdetails/me')) {
    body = {
      'userDetailID': 'd1', 'userID': 'u1', 'firstname': 'Ana Maria Concepcion', 'lastname': 'Dela Cruz-Villanueva', 'lrn': '123456789012',
      'programID': 1, 'programCode': 'BTVTED', 'programName': 'Bachelor of Technical-Vocational Teacher Education',
      'studentType': 1, 'studentStatus': 1, 'yearLevel': 2, 'isRegular': false,
    };
  }
  return http.Response(jsonEncode(body), 200);
}

Widget buildStudentApp(AuthenticatedState auth) => MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: AppTheme.lightTheme,
      home: BlocProvider<AuthBloc>(
        create: (_) => AuthBloc(auth, onSignOut: () {}),
        child: MainLayoutView(auth: auth),
      ),
    );

AuthenticatedState studentAuth({String? fullName = 'Ana Dela Cruz'}) => AuthenticatedState(
      email: 'ana.delacruz.2026@dbtc-cebu.edu.ph', role: 5, roleName: 'Student', userId: 'u1', fullName: fullName, permissions: studentPermissions);

void main() {
  Future<void> pumpAt(WidgetTester tester, double width, {double height = 800}) async {
    await getIt.reset();
    setupLocator();
    getIt.allowReassignment = true;
    getIt.registerSingleton<AuthService>(FakeAuthService());
    tester.view.physicalSize = Size(width, height);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(buildStudentApp(studentAuth()));
    await tester.pumpAndSettle();
  }

  for (final width in [320.0, 360.0, 412.0]) {
    testWidgets('phone ($width): bottom menu, and every page fits with long names', (tester) async {
      await http.runWithClient(() async {
        await pumpAt(tester, width);
        expect(find.byType(NavigationBar), findsOneWidget);
        expect(find.byKey(const ValueKey('full_sidebar')), findsNothing);
        // Signing out lives on the Profile page, not in the chrome.
        expect(find.byKey(const ValueKey('sign_out_button')), findsNothing);
        // The app bar names the page; the page header no longer repeats it.
        expect(find.text('My Schedule'), findsOneWidget);
        for (final label in ['Grades', 'Clearance', 'Enroll', 'Profile', 'Schedule']) {
          await tester.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text(label)));
          await tester.pumpAndSettle();
          if (label == 'Grades') {
            expect(find.text('My Grades'), findsOneWidget);
          }
          if (label == 'Profile') {
            await tester.scrollUntilVisible(find.byKey(const ValueKey('change_password_button')), 200,
                scrollable: find.byType(Scrollable).last);
            expect(find.byKey(const ValueKey('change_password_button')), findsOneWidget);
            expect(find.byKey(const ValueKey('sign_out_button')), findsOneWidget);
          }
        }
      }, () => MockClient(fakeApi));
    });
  }

  testWidgets('tablet and laptop show icons only; a wide screen shows the full menu with the name', (tester) async {
    await http.runWithClient(() async {
      await pumpAt(tester, 900);
      expect(find.byKey(const ValueKey('compact_sidebar')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('nav_My Grades')));
      await tester.pumpAndSettle();
      expect(find.text('Total Subjects'), findsOneWidget);

      await pumpAt(tester, 1440, height: 900);
      expect(find.byKey(const ValueKey('full_sidebar')), findsOneWidget);
      expect(find.text('Ana Dela Cruz'), findsOneWidget);
      expect(find.text('Student Portal'), findsNothing);
    }, () => MockClient(fakeApi));
  });

  for (final width in [412.0, 1440.0]) {
    testWidgets('Profile offers Sign out ($width)', (tester) async {
      await http.runWithClient(() async {
        await pumpAt(tester, width, height: 900);

        // Go to Profile, whichever menu this width uses.
        if (width < 700) {
          await tester.tap(find.descendant(
              of: find.byType(NavigationBar), matching: find.text('Profile')));
        } else {
          await tester.tap(find.byKey(const ValueKey('nav_Profile')));
        }
        await tester.pumpAndSettle();

        final signOut = find.byKey(const ValueKey('sign_out_button'));
        await tester.scrollUntilVisible(signOut, 200,
            scrollable: find.byType(Scrollable).last);
        // scrollUntilVisible stops as soon as the widget is built, which can
        // still leave it below the viewport; this brings it fully into view.
        await tester.ensureVisible(signOut);
        await tester.pumpAndSettle();
        expect(signOut, findsOneWidget);

        await tester.tap(signOut);
        await tester.pumpAndSettle();
        expect(find.text('Log out?'), findsOneWidget);
      }, () => MockClient(fakeApi));
    });
  }

  test('the menu name falls back to the email', () {
    expect(studentAuth(fullName: ' ').displayName, 'ana.delacruz.2026@dbtc-cebu.edu.ph');
  });
}
