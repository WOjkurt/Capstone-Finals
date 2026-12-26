import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sis_registrar_app/blocs/applications_bloc.dart';
import 'package:sis_registrar_app/blocs/auth_bloc.dart';
import 'package:sis_registrar_app/blocs/clearance_bloc.dart';
import 'package:sis_registrar_app/blocs/dashboard_bloc.dart';
import 'package:sis_registrar_app/blocs/link_accounts_bloc.dart';
import 'package:sis_registrar_app/blocs/responses_bloc.dart';
import 'package:sis_registrar_app/blocs/setup_bloc.dart';
import 'package:sis_registrar_app/blocs/staff_bloc.dart';
import 'package:sis_registrar_app/injection.dart';
import 'package:sis_registrar_app/services/auth_service.dart';
import 'package:sis_registrar_app/views/clearance_view.dart';
import 'package:sis_registrar_app/views/main_layout_view.dart';
import 'package:sis_registrar_app/views/profile_view.dart';
import 'role_permissions.dart';

class FakeAuthService implements AuthService {
  @override
  Future<Map<String, String>> getAuthHeaders() async => {
    'Authorization': 'Bearer t',
  };
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final _registrar = AuthenticatedState(
  email: 'r@x.com', role: 2, roleName: 'Registrar', userId: 'r1', permissions: registrarPermissions);

final _requests = <String>[];

/// How long the fake server takes to answer a student search.
var _searchDelay = Duration.zero;

Future<http.Response> _api(http.Request req) async {
  final path = req.url.path;
  _requests.add('$path?${req.url.query}');
  Object body = <Object>[];
  if (path.endsWith('/api/AcademicTerms')) {
    body = [
      {
        'termID': 't1',
        'schoolYear': '2026-2027',
        'semester': 1,
        'isActive': true,
      },
      {
        'termID': 't0',
        'schoolYear': '2025-2026',
        'semester': 2,
        'isActive': false,
      },
    ];
  }
  if (path.contains('/api/reports/grade-sheets')) {
    // One verified and one not, so the "Not verified only" filter has something to hide.
    body = [
      {
        'classId': 'c1', 'className': 'BSIT 1A', 'subjectCode': 'IT 101', 'subjectTitle': 'Intro',
        'units': 3, 'termLabel': '2026-2027 (1st Sem)', 'teacherName': 'T. Cruz',
        'verifiedAt': '2026-11-20T00:00:00Z', 'verifiedByName': 'Rita Reg',
        'students': [], 'passed': 10, 'failed': 0, 'noFinalYet': 0,
      },
      {
        'classId': 'c2', 'className': 'BSIT 1B', 'subjectCode': 'IT 102', 'subjectTitle': 'Next',
        'units': 3, 'termLabel': '2026-2027 (1st Sem)', 'teacherName': 'T. Lim',
        'students': [], 'passed': 8, 'failed': 1, 'noFinalYet': 2,
      },
    ];
  }
  if (path.endsWith('/api/school-settings/grading-system')) {
    body = {
      'minGrade': 1.0,
      'maxGrade': 5.0,
      'passingGrade': 3.0,
      'isDefault': true,
      'steps': 'Grades must be from 1.0 to 5.0 in steps of 0.1 (1.25, 1.75 and so on are also allowed).',
      'passing': '1.0 to 3.0 passes; above 3.0 fails.',
    };
  }
  if (path.endsWith('/api/activity-log'))
    body = {'items': [], 'page': 1, 'pageSize': 50, 'totalCount': 0};
  if (path.endsWith('/api/students/search')) {
    if (_searchDelay > Duration.zero) await Future<void>.delayed(_searchDelay);
    body = [
      {
        'userId': 'u1',
        'firstname': 'Ana',
        'lastname': 'Cruz',
        'email': 'ana@x.com',
        'role': 5,
      },
    ];
  }
  if (path.contains('/api/studyloads/pending-summary')) {
    body = [
      {'userId': 'u9', 'fullName': 'Pat', 'pendingCount': 2, 'pendingUnits': 6},
    ];
  }
  return http.Response(jsonEncode(body), 200);
}

/// Opens the Grades group in the sidebar.
///
/// It starts closed (2026-12-05): seven headings unfolded under one item pushed the rest of the
/// menu down the sidebar on every sign-in. Anything reaching a heading under Grades has to open
/// it first, which is what somebody using the app now does too.
Future<void> _openGrades(WidgetTester tester) async {
  await tester.tap(find.byKey(const ValueKey('nav_Grades')));
  await tester.pumpAndSettle();
}

Future<ClearanceBloc> _pumpApp(WidgetTester tester, {double width = 1440}) async {
  await getIt.reset();
  setupLocator();
  getIt.allowReassignment = true;
  getIt.registerSingleton<AuthService>(FakeAuthService());
  // The menu picks its layout from the window size, so set the window, not just the surface.
  tester.view.physicalSize = Size(width, 900);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);

  final clearance = getIt<ClearanceBloc>();
  await tester.pumpWidget(
    MultiBlocProvider(
      providers: [
        BlocProvider<AuthBloc>(create: (_) => AuthBloc(_registrar, onSignOut: () {})),
        BlocProvider<DashboardBloc>(create: (_) => getIt<DashboardBloc>()),
        BlocProvider<ResponsesBloc>(create: (_) => getIt<ResponsesBloc>()),
        BlocProvider<ApplicationsBloc>(
          create: (_) => getIt<ApplicationsBloc>(),
        ),
        BlocProvider<LinkAccountsBloc>(
          create: (_) => getIt<LinkAccountsBloc>(),
        ),
        BlocProvider<ClearanceBloc>.value(value: clearance),
        BlocProvider<SetupBloc>(create: (_) => getIt<SetupBloc>()),
        BlocProvider<StaffBloc>(create: (_) => getIt<StaffBloc>()),
      ],
      child: MaterialApp(
        home: MainLayoutView(
          auth: _registrar,
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return clearance;
}

void main() {
  setUp(() {
    _requests.clear();
    _searchDelay = Duration.zero;
  });

  testWidgets('the menu: pages, the Grades group and its headings, badges only; Ctrl+K jumps to the Students search',
      (tester) async {
    await http.runWithClient(() async {
      final clearance = await _pumpApp(tester);

      final items = MainLayoutView.buildNavItems(registrarPermissions);
      final titles = items.map((i) => i['title']).toList();

      // Grades is a heading now, not a page: the work the office does with grades used to be
      // spread across three places and is gathered under it, in the order the Registrar knows
      // from the old system.
      expect(titles, [
        'Dashboard', 'Enrollment', 'Students', 'Pending loads',
        'Grades',
        'Grading System', 'Grade Sheets', 'Grade Sheets Final Report', 'Grade Releasing',
        'Grade Certification', 'Residency', 'Grade Sheets Verification', 'Grade Modification',
        // The Registrar reads what Accounting entered on the same screen Accounting uses,
        // so there is one record rather than a copy that drifts.
        'Reports', 'Student accounts', 'Setup',
      ]);
      expect(items.firstWhere((i) => i['title'] == 'Grades')['group'], isTrue);
      expect(items.where((i) => i['child'] == true).length, 8);

      // The group starts closed, so its eight headings are not on screen until it is opened.
      // That is the point of a group: the sidebar is not eight items longer on every sign-in.
      final children = items.where((i) => i['child'] == true).map((i) => i['title']).toSet();
      for (final t in titles.where((t) => !children.contains(t))) {
        expect(find.byKey(ValueKey('nav_$t')), findsOneWidget, reason: t);
      }
      for (final t in children) {
        expect(find.byKey(ValueKey('nav_$t')), findsNothing, reason: '$t before the group is opened');
      }

      await _openGrades(tester);
      for (final t in titles) {
        expect(find.byKey(ValueKey('nav_$t')), findsOneWidget, reason: t);
      }
      // Still no search box or term picker in the menu.
      final menu = find.byKey(const ValueKey('full_sidebar'));
      expect(find.descendant(of: menu, matching: find.byType(TextField)), findsNothing);
      expect(find.descendant(of: menu, matching: find.byType(DropdownButtonFormField<String>)), findsNothing);
      expect(find.text('STUDENTS'), findsNothing);
      expect(find.byKey(const ValueKey('nav_badge_Pending loads')), findsOneWidget);

      // Ctrl+K opens Students with the cursor in its search box.
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
      expect(find.text('Find a student'), findsOneWidget);
      final search = find.descendant(of: find.byType(ClearanceView), matching: find.byType(TextField)).first;
      expect(tester.widget<TextField>(search).focusNode!.hasFocus, isTrue);

      await tester.enterText(search, 'ana');
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect((clearance.state as ClearanceStateData).searchResults.single.fullName, 'Ana Cruz');
    }, () => MockClient(_api));
  });

  testWidgets(
    'one term for the whole app: changing it on one page reloads Pending loads and Reports',
    (tester) async {
      await http.runWithClient(() async {
        await _pumpApp(tester);
        await _openGrades(tester);
        expect(
          _requests.any(
            (r) =>
                r.contains('/api/studyloads/pending-summary') &&
                r.contains('termId=t1'),
          ),
          isTrue,
        );
        expect(
          _requests.any(
            (r) =>
                r.contains('/api/reports/enrollment-summary') &&
                r.contains('termId=t1'),
          ),
          isTrue,
        );

        _requests.clear();
        await tester.tap(find.byType(DropdownButtonFormField<String>).first);
        await tester.pumpAndSettle();
        await tester.tap(find.text('2025-2026 (2nd Sem)').last);
        await tester.pumpAndSettle();

        expect(
          _requests.any(
            (r) =>
                r.contains('/api/studyloads/pending-summary') &&
                r.contains('termId=t0'),
          ),
          isTrue,
        );
        expect(
          _requests.any(
            (r) =>
                r.contains('/api/reports/enrollment-summary') &&
                r.contains('termId=t0'),
          ),
          isTrue,
        );
      }, () => MockClient(_api));
    },
  );

  /// Kurt, 2026-12-11: clicking the profile at the foot of the menu did nothing. The Profile
  /// page sits past the end of the menu list, and the tap went through code that looks the
  /// index up in that list, so it threw instead of opening the page.
  for (final width in [1440.0, 1100.0]) {
    testWidgets('the profile at the foot of the menu opens the Profile page (${width.toInt()}px)', (tester) async {
      await http.runWithClient(() async {
        await _pumpApp(tester, width: width);
        expect(find.byType(ProfileView, skipOffstage: true), findsNothing);

        await tester.tap(find.byKey(const ValueKey('nav_Profile')));
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.byKey(const ValueKey('profile_display_name')), findsOneWidget);
      }, () => MockClient(_api));
    });
  }

  testWidgets('the Grades heading opens and closes its group, and a heading is not a page', (tester) async {
    await http.runWithClient(() async {
      await _pumpApp(tester);
      await _openGrades(tester);

      // _openGrades above has just opened it; it starts closed.
      expect(find.byKey(const ValueKey('nav_Grade Sheets')), findsOneWidget);
      expect(find.byKey(const ValueKey('nav_Grading System')), findsOneWidget);

      // Tapping the heading closes the group. It navigates nowhere: there is no Grades page
      // any more, only the headings under it.
      await tester.tap(find.byKey(const ValueKey('nav_Grades')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('nav_Grade Sheets')), findsNothing);
      expect(find.byKey(const ValueKey('nav_Grades')), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('nav_Grades')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('nav_Grade Sheets')), findsOneWidget);
    }, () => MockClient(_api));
  });

  testWidgets('Grade Sheets Verification opens the sheets still to be checked; Grade Sheets opens the term',
      (tester) async {
    await http.runWithClient(() async {
      await _pumpApp(tester);
      await _openGrades(tester);

      await tester.tap(find.byKey(const ValueKey('nav_Grade Sheets Verification')));
      await tester.pumpAndSettle();
      final filtered = tester.widget<FilterChip>(find.byKey(const ValueKey('unverified_only_chip')));
      expect(filtered.selected, isTrue);

      // The same screen from the other heading shows the whole term.
      await tester.tap(find.byKey(const ValueKey('nav_Grade Sheets')));
      await tester.pumpAndSettle();
      final all = tester.widget<FilterChip>(find.byKey(const ValueKey('unverified_only_chip')));
      expect(all.selected, isFalse);
    }, () => MockClient(_api));
  });

  /// Clicking a heading goes through _onSelectTab, not _openPage. Both have to apply the same
  /// link behaviour or every heading quietly opens the same default view -- which is exactly
  /// what happened when the group was first wired.
  testWidgets('Grade Modification opens the Corrections tab, not the sheets', (tester) async {
    await http.runWithClient(() async {
      await _pumpApp(tester);
      await _openGrades(tester);

      await tester.tap(find.byKey(const ValueKey('nav_Grade Modification')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('grades_student_search')), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('nav_Grade Sheets')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('unverified_only_chip')), findsOneWidget);
    }, () => MockClient(_api));
  });

  /// Arriving from two headings and seeing a page that calls itself "Grades" both times is how
  /// the Registrar loses track of which job they are on. The screen is shared on purpose; the
  /// name is not.
  testWidgets('each Grades heading names the job it opened', (tester) async {
    await http.runWithClient(() async {
      await _pumpApp(tester);
      await _openGrades(tester);

      await tester.tap(find.byKey(const ValueKey('nav_Grade Sheets Verification')));
      await tester.pumpAndSettle();
      expect(find.text('Grade Sheets Verification'), findsWidgets);
      expect(find.textContaining('still waiting to be checked'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('nav_Grade Releasing')));
      await tester.pumpAndSettle();
      expect(find.text('Grade Releasing'), findsWidgets);
      expect(find.textContaining('out to students'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('nav_Grade Sheets')));
      await tester.pumpAndSettle();
      expect(find.textContaining('Every class of the term'), findsOneWidget);
    }, () => MockClient(_api));
  });

  /// It used to hand the Registrar to the Students page and leave them there, which reads as the
  /// menu item being broken.
  testWidgets('Grade Certification is its own page with a search, not a detour to Students', (tester) async {
    await http.runWithClient(() async {
      await _pumpApp(tester);
      await _openGrades(tester);

      await tester.tap(find.byKey(const ValueKey('nav_Grade Certification')));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('certification_search')), findsOneWidget);
      expect(find.text('Grade Certification'), findsWidgets);
      // Not the Students page.
      expect(find.text('Find a student'), findsNothing);
    }, () => MockClient(_api));
  });

  testWidgets('the Grades heading carries a chevron that turns as it opens and shuts', (tester) async {
    await http.runWithClient(() async {
      await _pumpApp(tester);
      await _openGrades(tester);

      final chevron = find.byKey(const ValueKey('nav_grades_chevron'));
      expect(chevron, findsOneWidget);
      expect(tester.widget<AnimatedRotation>(chevron).turns, 0.25);   // open: pointing down

      await tester.tap(find.byKey(const ValueKey('nav_Grades')));
      await tester.pumpAndSettle();
      expect(tester.widget<AnimatedRotation>(chevron).turns, 0);      // shut: pointing right
    }, () => MockClient(_api));
  });

  testWidgets('Grading System is a page of its own, showing the scale and the passing mark', (tester) async {
    await http.runWithClient(() async {
      await _pumpApp(tester);
      await _openGrades(tester);

      await tester.tap(find.byKey(const ValueKey('nav_Grading System')));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('grading_scale_card')), findsOneWidget);
      expect(find.byKey(const ValueKey('passing_grade_card')), findsOneWidget);
    }, () => MockClient(_api));
  });

  testWidgets('laptop width shows an icons-only menu with dots for waiting items', (tester) async {
    await http.runWithClient(() async {
      await _pumpApp(tester, width: 1200);

      expect(find.byKey(const ValueKey('compact_sidebar')), findsOneWidget);
      expect(find.byKey(const ValueKey('nav_dot_Pending loads')), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('nav_Students')));
      await tester.pumpAndSettle();
      expect(find.text('Find a student'), findsOneWidget);
    }, () => MockClient(_api));
  });

  testWidgets('Enrollment is one list, not three tabs; dashboard links still open it', (tester) async {
    await http.runWithClient(() async {
      await _pumpApp(tester);

      await tester.tap(find.byKey(const ValueKey('nav_Enrollment')));
      await tester.pumpAndSettle();
      // The three numbered tabs are gone: a student is one row moving through stages, and
      // checking three places to answer one question is what this replaced.
      expect(find.byKey(const ValueKey('enrollment_tabs')), findsNothing);
      expect(find.byKey(const ValueKey('toggle_enrollment_filters')), findsOneWidget);

      // The dashboard still links here by the old stage names.
      await tester.tap(find.byKey(const ValueKey('nav_Dashboard')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('New Responses'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('toggle_enrollment_filters')), findsOneWidget);

      // Dashboard "See all" (recent activity) opens Reports on its Activity log tab.
      await tester.tap(find.byKey(const ValueKey('nav_Dashboard')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('See all'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('activity_action_dropdown')), findsOneWidget);
    }, () => MockClient(_api));
  });

  test('the menu shows the name, or the email when no name is on file', () {
    expect(AuthenticatedState(email: 'r@x.com', role: 2, roleName: 'Registrar', userId: 'r1', permissions: {}, fullName: 'Rita Reg').displayName,
        'Rita Reg');
    expect(AuthenticatedState(email: 'r@x.com', role: 2, roleName: 'Registrar', userId: 'r1', permissions: {}).displayName, 'r@x.com');
    expect(AuthenticatedState(email: 'r@x.com', role: 2, roleName: 'Registrar', userId: 'r1', permissions: {}, fullName: '  ').displayName,
        'r@x.com');
  });

  testWidgets('typing is never cut off: a slow, out-of-date reply cannot rewrite the box', (tester) async {
    await http.runWithClient(() async {
      await _pumpApp(tester);
      await tester.tap(find.byKey(const ValueKey('nav_Students')));
      await tester.pumpAndSettle();
      // Each search takes longer than the gap between keystrokes, so replies land
      // after the person has already typed more.
      _searchDelay = const Duration(milliseconds: 600);

      final search = find
          .descendant(of: find.byType(ClearanceView), matching: find.byType(TextField))
          .first;
      final field = tester.widget<TextField>(search).controller!;

      // Every value the box ever holds, in order.
      final seen = <String>[];
      field.addListener(() => seen.add(field.text));

      for (final typed in ['a', 'an', 'ana']) {
        await tester.enterText(search, typed);
        await tester.pump(const Duration(milliseconds: 400));
      }
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();

      // The box only ever grows as the letters are typed. It used to snap back to an
      // older query when a slow reply arrived, which ate whatever had been typed since.
      var longest = '';
      for (final value in seen) {
        expect(value.length, greaterThanOrEqualTo(longest.length),
            reason: 'the box went backwards from "$longest" to "$value": $seen');
        longest = value;
      }
      expect(field.text, 'ana');
    }, () => MockClient(_api));
  });

  testWidgets('a burst of typing sends one search, for the final text', (tester) async {
    await http.runWithClient(() async {
      await _pumpApp(tester);
      await tester.tap(find.byKey(const ValueKey('nav_Students')));
      await tester.pumpAndSettle();
      _requests.clear();

      final search = find
          .descendant(of: find.byType(ClearanceView), matching: find.byType(TextField))
          .first;

      // Typing faster than the debounce: only the last one should reach the server.
      for (final typed in ['a', 'an', 'ana']) {
        await tester.enterText(search, typed);
        await tester.pump(const Duration(milliseconds: 80));
      }
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();

      final searches = _requests.where((r) => r.contains('/api/students/search')).toList();
      expect(searches, hasLength(1));
      expect(searches.single, contains('ana'));
    }, () => MockClient(_api));
  });

  testWidgets('each dashboard card opens Enrollment on the rows it counted', (tester) async {
    await http.runWithClient(() async {
      await _pumpApp(tester);
      Future<String> openCard(String title) async {
        await tester.tap(find.byKey(const ValueKey('nav_Dashboard')));
        await tester.pumpAndSettle();
        _requests.clear();
        await tester.tap(find.text(title).last);
        await tester.pumpAndSettle();
        expect(find.widgetWithText(ChoiceChip, 'Rejected'), findsOneWidget, reason: '$title opens Enrollment');
        return _requests.lastWhere((r) => r.startsWith('/api/EnrollmentApplications?'));
      }

      expect(await openCard('Need a Login'), '/api/EnrollmentApplications?status=approved');
      // Whatever was looked at last, the next card starts on its own.
      await tester.tap(find.widgetWithText(ChoiceChip, 'Withdrawn'));
      await tester.pumpAndSettle();
      expect(await openCard('Applications'), '/api/EnrollmentApplications?status=pending');
      expect(await openCard('New Responses'), '/api/EnrollmentApplications?');
    }, () => MockClient(_api));
  });
}
