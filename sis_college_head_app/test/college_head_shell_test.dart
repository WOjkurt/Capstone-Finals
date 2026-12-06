import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sis_college_head_app/blocs/auth_bloc.dart';
import 'package:sis_college_head_app/blocs/faculty_bloc.dart';
import 'package:sis_college_head_app/blocs/pending_loads_bloc.dart';
import 'package:sis_college_head_app/blocs/students_bloc.dart';
import 'package:sis_college_head_app/repositories/class_repository.dart';
import 'package:sis_college_head_app/repositories/setup_repository.dart';
import 'package:sis_college_head_app/repositories/student_repository.dart';
import 'package:sis_college_head_app/repositories/teacher_repository.dart';
import 'package:sis_college_head_app/views/main_layout_view.dart';
import 'test_helpers.dart';

class TestAuthBloc extends Bloc<AuthEvent, AuthState> implements AuthBloc {
  final List<AuthEvent> recordedEvents = [];
  TestAuthBloc(super.initialState) {
    on<AuthEvent>((event, emit) {
      recordedEvents.add(event);
    });
  }
}

void main() {
  group('Role gate', () {
    test('allows Admin (1) and College Head (6)', () {
      expect(isAllowedRole(1), isTrue);
      expect(isAllowedRole(6), isTrue);
    });

    test('rejects Registrar, Teacher, Program Head, Student and unknown roles', () {
      for (final role in [0, 2, 3, 4, 5, 7]) {
        expect(isAllowedRole(role), isFalse, reason: 'role $role');
      }
    });
  });

  group('MainLayoutView', () {
    late TestAuthBloc authBloc;
    late StudentsBloc studentsBloc;
    late FacultyBloc facultyBloc;
    late PendingLoadsBloc pendingLoadsBloc;

    setUp(() {
      final client = MockClient((req) async => http.Response('[]', 200));
      studentsBloc = StudentsBloc(
        StudentRepository(MockAuthService(), client),
        AcademicSetupRepository(MockAuthService(), client),
      );
      facultyBloc = FacultyBloc(
        TeacherRepository(MockAuthService(), client),
        ClassRepository(MockAuthService(), client),
        AcademicSetupRepository(MockAuthService(), client),
      );
      pendingLoadsBloc = PendingLoadsBloc(
        ClassRepository(MockAuthService(), client),
        AcademicSetupRepository(MockAuthService(), client),
      );
      authBloc = TestAuthBloc(
        AuthenticatedState(
          email: 'test.collegehead@dbtc-cebu.edu.ph',
          role: 6,
          roleName: 'College Head',
          userId: 'test-uid-6',
          fullName: 'Carla Head',
        ),
      );
    });

    tearDown(() {
      authBloc.close();
      studentsBloc.close();
      facultyBloc.close();
      pendingLoadsBloc.close();
    });

    Widget buildSubject() {
      return MaterialApp(
        home: MultiBlocProvider(
          providers: [
            BlocProvider<AuthBloc>.value(value: authBloc),
            BlocProvider<StudentsBloc>.value(value: studentsBloc),
            BlocProvider<FacultyBloc>.value(value: facultyBloc),
            BlocProvider<PendingLoadsBloc>.value(value: pendingLoadsBloc),
          ],
          child: MainLayoutView(auth: authBloc.state as AuthenticatedState),
        ),
      );
    }

    void setDesktopSize(WidgetTester tester) {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());
    }

    testWidgets('shows one Students tab, separate staff and assignment tabs, then Profile',
        (tester) async {
      setDesktopSize(tester);
      await tester.pumpWidget(buildSubject());
      await tester.pumpAndSettle();

      expect(MainLayoutView.buildNavItems().map((i) => i['title']),
          ['Students', 'Pending loads', 'Teaching staff', 'Assign teachers', 'Profile']);
      expect(find.text('Irregular students'), findsNothing);
      expect(find.text('Setup'), findsNothing);
    });

    testWidgets('the menu shows who is signed in, with no account buttons, and only icons on a '
        'laptop-size screen', (tester) async {
      setDesktopSize(tester);
      await tester.pumpWidget(buildSubject());
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('full_sidebar')), findsOneWidget);
      expect(find.text('Carla Head'), findsOneWidget);
      // Password and sign-out live on the Profile page now.
      expect(find.byKey(const ValueKey('change_password_button')), findsNothing);
      expect(find.byKey(const ValueKey('sign_out_button')), findsNothing);

      tester.view.physicalSize = const Size(1200, 800);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('compact_sidebar')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('nav_Teaching staff')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('page_refresh_button')), findsOneWidget);
    });

    test('the menu name falls back to the email', () {
      expect(AuthenticatedState(email: 'a@x.com', role: 6, roleName: 'College Head', userId: 'u').displayName, 'a@x.com');
    });

    testWidgets('Assign teachers opens the class list, with no line of help under the title',
        (tester) async {
      setDesktopSize(tester);
      await tester.pumpWidget(buildSubject());
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('nav_Assign teachers')));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('class_search_field')), findsOneWidget);
      expect(find.textContaining('Assign teachers to minor subjects'), findsNothing);
    });

    testWidgets('Profile shows the account, and signing out asks first then dispatches '
        'LogoutRequested', (tester) async {
      setDesktopSize(tester);
      await tester.pumpWidget(buildSubject());
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('nav_Profile')));
      await tester.pumpAndSettle();
      expect(find.text('test.collegehead@dbtc-cebu.edu.ph'), findsOneWidget);
      expect(find.byKey(const ValueKey('change_password_button')), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('sign_out_button')));
      await tester.pumpAndSettle();
      expect(
        find.text("You'll need to sign in again to access the College Head portal."),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const ValueKey('confirm_sign_out')));
      await tester.pumpAndSettle();
      expect(authBloc.recordedEvents.whereType<LogoutRequested>(), hasLength(1));
    });
  });
}
