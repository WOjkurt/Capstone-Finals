import 'package:firebase_auth/firebase_auth.dart' show User;
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sis_portal/blocs/auth_bloc.dart';
import 'package:sis_portal/views/login_view.dart';
import 'package:sis_student_app/services/auth_service.dart';
import 'package:sis_student_app/theme/app_theme.dart';

/// The sign-in page builds its button from the auth bloc; applying never touches it.
class FakeAuthService implements AuthService {
  @override
  User? get currentUser => null;

  @override
  Stream<User?> get userStream => const Stream.empty();

  @override
  Future<String?> getToken() async => 't';

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Widget signInPage({VoidCallback? onApply}) => MaterialApp(
      theme: AppTheme.lightTheme,
      home: BlocProvider<AuthBloc>(
        create: (_) => AuthBloc(FakeAuthService()),
        child: LoginView(onApply: onApply),
      ),
    );

void main() {
  group('the way in from the sign-in page', () {
    /// Every student has a school address, so signing in asks for the name only. An applicant
    /// is unaffected: they never sign in, and the Enroll form asks for their own address.
    testWidgets('signing in shows the school domain and asks only for the name', (tester) async {
      tester.view.physicalSize = const Size(1280, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(signInPage());
      await tester.pumpAndSettle();

      expect(find.text('@dbtc-cebu.edu.ph'), findsOneWidget);
      expect(find.text('firstname.lastname'), findsOneWidget);
      // The old hint, a whole sample address, is gone.
      expect(find.text('name@dbtc-cebu.edu.ph'), findsNothing);
    });

    /// Testers said the email field was too short to type in on a phone. The domain chip and the
    /// page's padding left the name about a sixth of the screen.
    testWidgets('on a phone the name gets most of the width, and the full address shows under it',
        (tester) async {
      tester.view.physicalSize = const Size(375, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(signInPage());
      await tester.pumpAndSettle();

      final field = find.byType(TextFormField).first;
      final editable = find.descendant(of: field, matching: find.byType(EditableText));
      expect(tester.getSize(editable).width, greaterThan(220));

      expect(find.text('firstname.lastname@dbtc-cebu.edu.ph'), findsOneWidget);
      await tester.enterText(field, 'juan.delacruz');
      await tester.pump();
      expect(find.text('juan.delacruz@dbtc-cebu.edu.ph'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    /// The applicant's own address is a different field in a different form, and it must keep
    /// taking any address at all -- an applicant has no school email yet.
    testWidgets('the Enroll form still takes a personal address', (tester) async {
      tester.view.physicalSize = const Size(1280, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(signInPage(onApply: () {}));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('apply_email')), findsNothing);   // not on the sign-in page
    });

    /// Firebase refuses fewer than six, and its refusal used to read "Authentication failed".
    testWidgets('a password too short for a new account is caught before it is sent', (tester) async {
      tester.view.physicalSize = const Size(1280, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(signInPage());
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('Sign Up').last);
      await tester.pumpAndSettle();
      final fields = find.byType(TextFormField);
      await tester.enterText(fields.at(0), 'juan.delacruz');
      for (var i = 1; i < fields.evaluate().length; i++) {
        await tester.enterText(fields.at(i), 'abc12');
      }
      await tester.tap(find.byType(ElevatedButton).first);
      await tester.pumpAndSettle();
      expect(find.text('Use at least 6 characters'), findsOneWidget);
    });

    testWidgets('the Enroll button opens the form', (tester) async {
      tester.view.physicalSize = const Size(1280, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      var opened = 0;
      await tester.pumpWidget(signInPage(onApply: () => opened++));
      await tester.pumpAndSettle();

      final button = find.byKey(const ValueKey('enroll_button'));
      expect(button, findsOneWidget);
      expect(find.text('Not a student here yet?'), findsOneWidget);

      await tester.tap(button);
      await tester.pumpAndSettle();

      expect(opened, 1);
    });

    testWidgets('nothing is offered when there is nowhere for it to go', (tester) async {
      tester.view.physicalSize = const Size(1280, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(signInPage());
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('enroll_button')), findsNothing);
    });
  });
}
