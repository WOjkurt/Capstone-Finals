import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sis_portal/blocs/auth_bloc.dart';
import 'package:get_it/get_it.dart';
import 'package:sis_student_app/services/auth_service.dart';
import 'package:sis_portal/views/login_view.dart';
import 'package:sis_student_app/views/widgets/password_reset.dart';

class FakeAuthService implements AuthService {
  final sent = <String>[];
  Object? failWith;

  @override
  User? get currentUser => null;

  @override
  Stream<User?> get userStream => const Stream.empty();

  @override
  Future<void> sendPasswordReset(String email) async {
    if (failWith != null) throw failWith!;
    sent.add(email);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final getIt = GetIt.instance;

void main() {
  late FakeAuthService auth;

  setUp(() async {
    await getIt.reset();
    auth = FakeAuthService();
    getIt.registerSingleton<AuthService>(auth);
  });

  tearDown(() async => getIt.reset());

  Future<void> pumpLogin(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1200, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      home: BlocProvider<AuthBloc>(create: (_) => AuthBloc(auth), child: const LoginView()),
    ));
    await tester.pumpAndSettle();
  }

  const forgot = ValueKey('forgot_password_button');
  const confirmation = 'If rita@dbtc-cebu.edu.ph has an account, a password link is on its way. Check your inbox and spam folder.';

  /// The first attempt at this looked right in the code and was unusable on screen: the domain
  /// box had an alignment and no width, so it took every pixel the field offered and there was
  /// nowhere left to type. Asserting that text goes in is not enough to catch that -- the box
  /// has to be measured.
  /// The first attempt looked right in the code and was unusable on screen: the domain box had
  /// an alignment and no width, so it took every pixel the field offered and there was nowhere
  /// left to type. Asserting that text goes in does not catch that -- the box has to be measured
  /// against what is typed beside it.
  ///
  /// The comparison is positional rather than a width ratio on purpose: widget tests lay text
  /// out in a fixed-width test font, where every glyph is as wide as the font size, so
  /// "@dbtc-cebu.edu.ph" measures about 225px here against roughly 130 on a real screen. A ratio
  /// tuned to one is wrong for the other; "the name does not run into the domain" is true in both.
  testWidgets('what is typed sits beside the domain, not underneath it', (tester) async {
    await pumpLogin(tester);
    await tester.enterText(find.byType(TextFormField).first, 'wilrose.asensi');
    await tester.pumpAndSettle();

    final field = tester.getRect(find.byType(TextFormField).first);
    final domain = tester.getRect(find.text('@dbtc-cebu.edu.ph'));
    final typed = tester.getRect(find.text('wilrose.asensi'));

    expect(find.text('wilrose.asensi'), findsOneWidget);
    expect(typed.right, lessThanOrEqualTo(domain.left),
        reason: 'the name overlaps the domain box');
    expect(domain.left - field.left, greaterThan(100),
        reason: 'only ${domain.left - field.left}px of the field is free to type in');
  });

  /// The Registrar types their name forty times a day and the domain never changes, so it is
  /// printed in the field instead. What leaves the screen is still a whole address.
  testWidgets('the school domain is shown, and only the name is typed', (tester) async {
    await pumpLogin(tester);

    expect(find.text('@dbtc-cebu.edu.ph'), findsOneWidget);

    await tester.enterText(find.byType(TextFormField).first, 'wilrose.asensi');
    await tester.tap(find.byKey(forgot));
    await tester.pumpAndSettle();

    expect(auth.sent, ['wilrose.asensi@dbtc-cebu.edu.ph']);
  });

  /// Somebody who types or pastes the whole address out of habit must not end up sending
  /// "name@dbtc-cebu.edu.ph@dbtc-cebu.edu.ph".
  testWidgets('a whole address pasted in is not given the domain twice', (tester) async {
    await pumpLogin(tester);

    await tester.enterText(find.byType(TextFormField).first, '  wilrose.asensi@dbtc-cebu.edu.ph  ');
    await tester.tap(find.byKey(forgot));
    await tester.pumpAndSettle();

    expect(auth.sent, ['wilrose.asensi@dbtc-cebu.edu.ph']);
  });

  testWidgets('Forgot password needs an email, then sends the link', (tester) async {
    await pumpLogin(tester);

    await tester.tap(find.byKey(forgot));
    await tester.pumpAndSettle();
    expect(find.textContaining('Type your school email first'), findsOneWidget);
    expect(auth.sent, isEmpty);

    await tester.enterText(find.byType(TextFormField).first, ' rita@dbtc-cebu.edu.ph ');
    await tester.tap(find.byKey(forgot));
    await tester.pumpAndSettle();
    expect(auth.sent, ['rita@dbtc-cebu.edu.ph']);
    expect(find.text(confirmation), findsOneWidget);
  });

  testWidgets('an unknown account gets the same message, so nobody can test who has one', (tester) async {
    auth.failWith = FirebaseAuthException(code: 'user-not-found');
    await pumpLogin(tester);

    await tester.enterText(find.byType(TextFormField).first, 'rita@dbtc-cebu.edu.ph');
    await tester.tap(find.byKey(forgot));
    await tester.pumpAndSettle();

    expect(find.text(confirmation), findsOneWidget);
  });

  testWidgets('a bad address and a network failure say so', (tester) async {
    await pumpLogin(tester);
    await tester.enterText(find.byType(TextFormField).first, 'rita');

    auth.failWith = FirebaseAuthException(code: 'invalid-email');
    await tester.tap(find.byKey(forgot));
    await tester.pumpAndSettle();
    expect(find.textContaining('does not look right'), findsOneWidget);

    auth.failWith = FirebaseAuthException(code: 'network-request-failed');
    await tester.tap(find.byKey(forgot));
    await tester.pumpAndSettle();
    expect(find.textContaining('Could not send the email'), findsOneWidget);
  });

  testWidgets('Change password asks first and sends only on yes', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => confirmChangePassword(context, 'rita@dbtc-cebu.edu.ph'),
            child: const Text('open'),
          ),
        ),
      ),
    ));

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(auth.sent, isEmpty);

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('confirm_change_password')));
    await tester.pumpAndSettle();
    expect(auth.sent, ['rita@dbtc-cebu.edu.ph']);
  });
}
