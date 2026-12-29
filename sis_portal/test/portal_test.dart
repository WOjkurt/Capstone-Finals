import 'dart:io';

import 'package:firebase_auth/firebase_auth.dart' show User;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sis_college_head_app/injection.dart' as college_head;
import 'package:sis_college_head_app/services/auth_service.dart' as college_head;
import 'package:sis_portal/portal_app.dart';
import 'package:sis_portal/views/area_view.dart';
import 'package:sis_registrar_app/injection.dart' as registrar;
import 'package:sis_registrar_app/services/auth_service.dart' as registrar;
import 'package:sis_student_app/injection.dart' as student;
import 'package:sis_student_app/services/auth_service.dart';
import 'package:sis_teacher_app/injection.dart' as teacher;
import 'package:sis_teacher_app/services/auth_service.dart' as teacher;

/// Signs in whoever [next] says. The other packages only ask theirs for request headers.
class FakeAuth implements AuthService {
  Map<String, dynamic>? next;
  bool unverified = false;
  int signOuts = 0;

  @override
  User? get currentUser => null;

  @override
  Stream<User?> get userStream => const Stream.empty();

  @override
  Future<String?> getToken() async => 't';

  @override
  Future<Map<String, dynamic>?> signInAndVerify(String email, String password) async {
    if (unverified) throw EmailNotVerifiedException(email);
    return next;
  }

  @override
  Future<void> signOut() async => signOuts++;

  @override
  Future<Map<String, String>> getAuthHeaders() async => {'Authorization': 'Bearer t'};

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _RegistrarAuth implements registrar.AuthService {
  @override
  Future<Map<String, String>> getAuthHeaders() async => {'Authorization': 'Bearer t'};
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _CollegeHeadAuth implements college_head.AuthService {
  @override
  Future<Map<String, String>> getAuthHeaders() async => {'Authorization': 'Bearer t'};
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _TeacherAuth implements teacher.AuthService {
  @override
  Future<Map<String, String>> getAuthHeaders() async => {'Authorization': 'Bearer t'};
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// What /api/Me answers for each role, as in Api/Auth/Permissions.cs.
const _registrar = [
  'dashboard', 'enrollment', 'students', 'pending-loads', 'grades', 'reports', 'accounts', 'setup',
];
const _roles = <int, (String, List<String>)>{
  1: ('Admin', [..._registrar, 'staff']),
  2: ('Registrar', _registrar),
  3: ('Teacher', ['my-classes', 'grade-entry']),
  4: ('Program Head', ['my-classes', 'grade-entry', 'program-overview', 'program-faculty']),
  5: ('Student', ['own-schedule', 'own-grades', 'own-clearance', 'own-enrollment']),
  6: ('College Head', ['students', 'pending-loads', 'teaching-staff', 'assign-teachers']),
  7: ('Accounting', ['accounts']),
};

Map<String, dynamic> me(int role) => {
      'userID': 'u$role',
      'email': 'person$role@dbtc-cebu.edu.ph',
      'fullName': 'Person $role',
      'role': role,
      'roleName': _roles[role]!.$1,
      'permissions': _roles[role]!.$2,
    };

const _registrarMenu = [
  'Dashboard', 'Enrollment', 'Students', 'Pending loads', 'Grades', 'Reports', 'Student accounts', 'Setup',
];

void main() {
  final getIt = GetIt.instance;
  late FakeAuth auth;

  setUpAll(AreaView.loadAll);

  setUp(() async {
    await getIt.reset();
    registrar.setupLocator();
    college_head.setupLocator();
    teacher.setupLocator();
    student.setupLocator();
    getIt.allowReassignment = true;
    auth = FakeAuth();
    getIt.registerSingleton<AuthService>(auth);
    getIt.registerSingleton<registrar.AuthService>(_RegistrarAuth());
    getIt.registerSingleton<college_head.AuthService>(_CollegeHeadAuth());
    getIt.registerSingleton<teacher.AuthService>(_TeacherAuth());
  });

  Future<void> open(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1440, 1400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const PortalApp());
    await tester.pumpAndSettle();
  }

  /// Lets the part of the portal that was asked for arrive, which happens in real time.
  Future<void> settle(WidgetTester tester) async {
    await tester.pump();
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pumpAndSettle();
  }

  Future<void> signIn(WidgetTester tester, int role) async {
    auth.next = me(role);
    await tester.enterText(find.byType(TextFormField).first, 'person$role');
    await tester.enterText(find.byType(TextFormField).last, 'Password123!');
    await tester.tap(find.text('Sign In to Portal'));
    await settle(tester);
  }

  List<String> menu(WidgetTester tester) => tester
      .widgetList(find.byWidgetPredicate((w) {
        final key = w.key;
        return key is ValueKey<String> && key.value.startsWith('nav_') && !key.value.endsWith('_chevron');
      }))
      .map((w) => (w.key as ValueKey<String>).value.substring(4))
      .toList();

  /// Every request answers an empty list, except the student's profile, which the Profile page needs
  /// before it offers Sign out. These tests are about who sees which pages.
  Future<void> offline(Future<void> Function() body) => http.runWithClient(
      body,
      () => MockClient((req) async => http.Response(
          req.url.path.toLowerCase().endsWith('/userdetails/me')
              ? '{"userDetailID": "d1", "userID": "u5", "firstname": "Ana", "lastname": "Cruz"}'
              : '[]',
          200)));

  const expected = <int, List<String>>{
    1: [..._registrarMenu, 'Staff Management', 'Profile'],
    2: [..._registrarMenu, 'Profile'],
    3: ['My Classes', 'Grades', 'Profile'],
    4: ['My Classes', 'Grades', 'Program Overview', 'Faculty', 'Profile'],
    5: ['My Schedule', 'My Grades', 'Clearance Status', 'Enrollment', 'Profile'],
    6: ['Students', 'Pending loads', 'Teaching staff', 'Assign teachers', 'Profile'],
    7: ['Student accounts', 'Profile'],
  };

  for (final MapEntry(key: role, value: pages) in expected.entries) {
    testWidgets('${_roles[role]!.$1} signs in on the one page and sees only their own pages', (tester) async {
      await offline(() async {
        await open(tester);
        expect(find.text('School Information System'), findsOneWidget);
        await signIn(tester, role);

        expect(menu(tester), pages);
      });
    });
  }

  testWidgets('signing out returns to the sign-in page, and the next person gets their own menu', (tester) async {
    await offline(() async {
      await open(tester);
      // Back and forth between areas, and the same area twice, on one tab.
      for (final role in [3, 5, 3]) {
        await signIn(tester, role);
        expect(menu(tester), expected[role]);

        await tester.tap(find.byKey(const ValueKey('nav_Profile')));
        await tester.pumpAndSettle();
        if (role == 5) {
          await tester.scrollUntilVisible(find.byKey(const ValueKey('sign_out_button')), 200,
              scrollable: find.byType(Scrollable).last);
        }
        await tester.tap(find.byKey(const ValueKey('sign_out_button')));
        await tester.pumpAndSettle();
        await tester.tap(find.text(role == 5 ? 'Log out' : 'Sign out').last);
        await tester.pumpAndSettle();

        expect(find.text('Sign In to Portal'), findsOneWidget);
        expect(menu(tester), isEmpty);
      }
      expect(auth.signOuts, 3);
    });
  });

  testWidgets('a role with no permissions is signed out and told', (tester) async {
    await offline(() async {
      await open(tester);
      auth.next = {...me(2), 'role': 9, 'roleName': 'Unknown', 'permissions': <String>[]};
      await tester.enterText(find.byType(TextFormField).first, 'x');
      await tester.enterText(find.byType(TextFormField).last, 'Password123!');
      await tester.tap(find.text('Sign In to Portal'));
      await tester.pumpAndSettle();

      expect(find.textContaining('has no access to the portal'), findsOneWidget);
      expect(auth.signOuts, 1);
    });
  });

  testWidgets('an unverified email is asked to verify, not let in', (tester) async {
    await offline(() async {
      await open(tester);
      auth.unverified = true;
      await signIn(tester, 5);

      expect(find.text('Check your school email'), findsOneWidget);
      expect(menu(tester), isEmpty);
    });
  });

  testWidgets('the public form opens without signing in, and leads back', (tester) async {
    await http.runWithClient(() async {
      await open(tester);
      await tester.tap(find.byKey(const ValueKey('enroll_button')));
      await settle(tester);
      expect(find.byKey(const ValueKey('apply_back_button')), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('apply_back_button')));
      await tester.pumpAndSettle();
      expect(find.text('Sign In to Portal'), findsOneWidget);
    }, () => MockClient((_) async => http.Response('{"isOpen": false}', 200)));
  });

  test('the portal carries the address lists of the enrollment forms', () async {
    final data = await rootBundle.load('packages/sis_student_app/assets/data/ph_addresses.json');
    expect(data.lengthInBytes, greaterThan(500000));
  });

  testWidgets('a part that will not download offers a refresh', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: LoadFailed())));
    expect(find.byKey(const ValueKey('reload_button')), findsOneWidget);
  });

  /// The address is compiled into each package. One left behind would fail for one role only.
  test('every area talks to the same API', () {
    final addresses = {
      for (final p in ['registrar', 'college_head', 'teacher', 'student'])
        File('packages/$p/lib/config/api_config.dart').readAsStringSync().trim(),
    };
    expect(addresses, hasLength(1));
  });
}
