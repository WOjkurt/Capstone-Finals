import 'dart:async';

import 'package:clock/clock.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sis_portal/blocs/auth_bloc.dart';
import 'package:sis_portal/session/last_seen.dart';
import 'package:sis_portal/session/session_client.dart';
import 'package:sis_student_app/services/auth_service.dart';
import 'package:sis_student_app/utils/error_handler.dart';

class _User implements User {
  @override
  final String email;
  @override
  final bool emailVerified;
  _User(this.email, {this.emailVerified = true});
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Credential implements UserCredential {
  @override
  final User user;
  _Credential(this.user);
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// What the browser holds is [user]; what the API answers is [me] or [fail].
class _Auth implements AuthService {
  User? user;
  Object? fail;
  Object? failEmail;
  int signOuts = 0;
  final users = StreamController<User?>.broadcast();

  /// Held answers, for two sign-ins at once.
  final waiting = <String, Completer<Map<String, dynamic>?>>{};
  bool hold = false;

  static Map<String, dynamic> me(String email) => {
        'userID': 'id-$email',
        'email': email,
        'role': 5,
        'roleName': 'Student',
        'permissions': ['own-grades'],
      };

  @override
  User? get currentUser => user;
  @override
  Stream<User?> get userStream => users.stream;
  @override
  Future<String?> getToken() async => user == null ? null : 'token-${user!.email}';
  @override
  Future<void> signOut() async {
    signOuts++;
    user = null;
  }

  @override
  Future<Map<String, dynamic>?> signInAndVerify(String email, String password) async {
    user = _User(email);
    if (hold) return (waiting[email] = Completer()).future;
    if (fail != null) throw fail!;
    return me(email);
  }

  @override
  Future<Map<String, dynamic>?> fetchCurrentUserInfo() async {
    if (fail != null) throw fail!;
    return me(user!.email!);
  }

  @override
  Future<UserCredential> signUp(String email, String password) async =>
      _Credential(user = _User(email, emailVerified: false));

  @override
  Future<void> sendEmailVerification() async {
    if (failEmail != null) throw failEmail!;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Seen implements LastSeen {
  DateTime? at;
  _Seen([this.at]);
  @override
  DateTime? read() => at;
  @override
  void write(DateTime at) => this.at = at;
}

void main() {
  late _Auth auth;
  late _Seen seen;
  late StreamController<SessionRefused> refused;
  late AuthBloc bloc;

  void start() {
    bloc = AuthBloc(auth, refused: refused.stream, lastSeen: seen);
    addTearDown(bloc.close);
  }

  setUp(() {
    auth = _Auth();
    seen = _Seen(DateTime.now());
    refused = StreamController.broadcast();
  });

  Future<AuthState> after(AuthEvent event) async {
    bloc.add(event);
    await pumpEventQueue();
    return bloc.state;
  }

  group('a refresh', () {
    test('keeps the person signed in', () async {
      auth.user = _User('ana');
      start();
      final state = await after(AuthCheckRequested());
      expect(state, isA<AuthenticatedState>().having((s) => s.email, 'email', 'ana')
          .having((s) => s.restored, 'restored', true));
    });

    test('with nobody signed in shows the sign-in page, with no message', () async {
      start();
      final state = await after(AuthCheckRequested()) as UnauthenticatedState;
      expect((state.errorMessage, state.notice), (null, null));
    });

    for (final (name, at) in [
      ('more than 15 minutes later', DateTime.now().subtract(const Duration(minutes: 16))),
      ('with no record of when', null),
    ]) {
      test('$name does not sign them back in', () async {
        auth.user = _User('ana');
        seen.at = at;
        start();
        final state = await after(AuthCheckRequested());
        expect((state as UnauthenticatedState).notice, AuthBloc.sessionExpired);
        expect(auth.user, isNull);
      });
    }

    test('while the server is down asks to try again, and trying again works', () async {
      auth
        ..user = _User('ana')
        ..fail = ApiException(statusCode: 503, message: 'down');
      start();
      expect(await after(AuthCheckRequested()), isA<AuthCheckFailedState>());
      expect(auth.user, isNotNull);

      auth.fail = null;
      expect(await after(AuthCheckRequested()), isA<AuthenticatedState>());
    });

    test('with an account switched off says so', () async {
      auth
        ..user = _User('ana')
        ..fail = ApiException(statusCode: 403, message: '{"error":"account_inactive"}');
      start();
      final state = await after(AuthCheckRequested()) as UnauthenticatedState;
      expect(state.errorMessage, contains('inactive'));
      expect(auth.user, isNull);
    });

    testWidgets('is still recognised after a long time on one page', (tester) async {
      seen.at = null;
      start();
      bloc.add(LoginRequested('ana', 'x'));
      await tester.pump(const Duration(hours: 2));
      expect(clock.now().difference(seen.at!), lessThanOrEqualTo(const Duration(seconds: 30)));
      await tester.runAsync(bloc.close);
    });
  });

  group('while signed in', () {
    setUp(() async {
      start();
      await after(LoginRequested('ana', 'x'));
      expect(bloc.state, isA<AuthenticatedState>());
    });

    test('an expired sign-in goes back to the sign-in page and says why', () async {
      refused.add(const SessionRefused('token-ana'));
      await pumpEventQueue();
      expect((bloc.state as UnauthenticatedState).notice, AuthBloc.sessionExpired);
      expect(auth.user, isNull);
    });

    test('an account switched off is signed out and told', () async {
      refused.add(const SessionRefused('token-ana', accountClosed: true));
      await pumpEventQueue();
      expect((bloc.state as UnauthenticatedState).errorMessage, contains('inactive'));
    });

    test('a late answer about somebody else signs nobody out', () async {
      refused.add(const SessionRefused('token-ben'));
      await pumpEventQueue();
      expect(bloc.state, isA<AuthenticatedState>());
      expect(auth.signOuts, 0);
    });

    test('Firebase dropping the sign-in goes back to the sign-in page', () async {
      auth.user = null;
      auth.users.add(null);
      await pumpEventQueue();
      expect((bloc.state as UnauthenticatedState).notice, AuthBloc.sessionExpired);
    });

    test('the idle sign-out gives its reason', () async {
      final state = await after(IdleTimedOut(const Duration(minutes: 15))) as UnauthenticatedState;
      expect(state.notice, 'You were signed out after 15 minutes without activity.');
      expect(state.errorMessage, isNull);
    });
  });

  test('two sign-ins at once: the second waits its turn, so two people cannot mix', () async {
    auth.hold = true;
    start();
    bloc.add(LoginRequested('ana', 'x'));
    bloc.add(LoginRequested('ben', 'x'));
    await pumpEventQueue();
    expect(auth.waiting.keys, ['ana']);

    auth.waiting['ana']!.complete(_Auth.me('ana'));
    await pumpEventQueue();
    expect((bloc.state as AuthenticatedState).email, 'ana');
    expect(auth.user!.email, 'ana');
  });

  test('an answer that arrives after signing out lets nobody in', () async {
    auth.hold = true;
    start();
    bloc.add(LoginRequested('ana', 'x'));
    await pumpEventQueue();
    await after(LogoutRequested());
    auth.waiting['ana']!.complete(_Auth.me('ana'));
    await pumpEventQueue();
    expect(bloc.state, isA<UnauthenticatedState>());
  });

  test('a sign-in that fails halfway leaves nobody signed in for the next refresh', () async {
    auth.fail = http.ClientException('Failed to fetch');
    start();
    final state = await after(LoginRequested('ana', 'x')) as UnauthenticatedState;
    expect(state.errorMessage, contains("Can't connect"));
    expect(auth.user, isNull);
  });

  test('sign-up whose email fails says the account exists and offers Resend', () async {
    auth.failEmail = FirebaseAuthException(code: 'too-many-requests');
    start();
    final state = await after(SignUpRequested('ana', 'secret1')) as EmailVerificationRequiredState;
    expect(state.emailSent, isFalse);
    expect(state.message, contains('Your account was created'));
    expect(state.message, contains('Resend'));
    expect(state.message, isNot(contains('login attempts')));

    auth.failEmail = null;
    final sent = await after(SendVerificationEmailRequested()) as EmailVerificationRequiredState;
    expect(sent.emailSent, isTrue);
  });

  group('SessionClient', () {
    Future<(List<SessionRefused>, http.Response)> ask(int status, String body) async {
      final seen = <SessionRefused>[];
      final client = SessionClient(MockClient((_) async => http.Response(body, status)), seen.add);
      final answer = await client.get(Uri.parse('https://x.test/a'), headers: {'Authorization': 'Bearer t1'});
      return (seen, answer);
    }

    test('reports a 401 with the sign-in it was about', () async {
      final (seen, _) = await ask(401, '{"error":"token_expired"}');
      expect((seen.single.token, seen.single.accountClosed), ('t1', false));
    });

    test('reports a closed account, and the page can still read the answer', () async {
      final (seen, answer) = await ask(403, '{"error":"account_inactive"}');
      expect(seen.single.accountClosed, isTrue);
      expect(answer.body, contains('account_inactive'));
    });

    test('leaves other refusals and failures to the page', () async {
      for (final (status, body) in [(403, '{"message":"Access denied."}'), (503, ''), (500, ''), (200, '[]')]) {
        final (seen, answer) = await ask(status, body);
        expect(seen, isEmpty, reason: '$status');
        expect(answer.body, body);
      }
    });
  });
}
