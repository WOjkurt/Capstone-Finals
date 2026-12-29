import 'dart:async';

import 'package:clock/clock.dart';
import 'package:firebase_auth/firebase_auth.dart' show FirebaseAuthException, User;
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:sis_student_app/services/auth_service.dart';
import 'package:sis_student_app/utils/error_handler.dart';

import '../session/last_seen.dart';
import '../session/session_client.dart';

// Events
abstract class AuthEvent {}

/// Asks whether the browser still holds a sign-in. Sent once when the page opens.
class AuthCheckRequested extends AuthEvent {}

class LoginRequested extends AuthEvent {
  final String email;
  final String password;
  LoginRequested(this.email, this.password);
}

class SignUpRequested extends AuthEvent {
  final String email;
  final String password;
  SignUpRequested(this.email, this.password);
}

class SendVerificationEmailRequested extends AuthEvent {}

class CheckEmailVerifiedRequested extends AuthEvent {}

class LogoutRequested extends AuthEvent {}

/// Nobody touched the page for [after], so the person was signed out.
class IdleTimedOut extends AuthEvent {
  final Duration after;
  IdleTimedOut(this.after);
}

/// The API refused the sign-in that a page is using.
class _SessionRefusedEvent extends AuthEvent {
  final SessionRefused refused;
  _SessionRefusedEvent(this.refused);
}

/// Firebase dropped the sign-in by itself, for example after a password change elsewhere.
class _SignInDropped extends AuthEvent {}

// States
abstract class AuthState {}

/// The page has just opened, and whether somebody is signed in is not known yet.
class AuthInitial extends AuthState {}

/// The browser holds a sign-in, but the API could not be asked about it.
class AuthCheckFailedState extends AuthState {
  final String message;
  AuthCheckFailedState(this.message);
}

class AuthLoading extends AuthState {}

class AuthenticatedState extends AuthState {
  final String email;
  final int role;
  final String roleName;
  final String userId;

  /// From /api/Me; empty when the account has no name on file.
  final String? fullName;

  /// The pages this person's role may open. The API decides; see Api/Auth/Permissions.cs.
  final Set<String> permissions;

  /// True when the browser brought back an earlier sign-in (a reload, or a tab the browser had
  /// unloaded), false when the student has just typed their password.
  final bool restored;

  AuthenticatedState({
    required this.email,
    required this.role,
    required this.roleName,
    required this.userId,
    required this.permissions,
    this.fullName,
    this.restored = false,
  });
}

class AccessDeniedState extends AuthState {
  final String message;
  final String email;
  AccessDeniedState(this.message, this.email);
}

class EmailVerificationRequiredState extends AuthState {
  final String email;
  final String? message;

  /// False when the account was made but its verification email could not be sent.
  final bool emailSent;

  /// "I verified my email" was pressed and is being looked up.
  final bool checking;

  /// The email is verified, but the account could not be opened: [message] says why.
  final bool verified;

  EmailVerificationRequiredState({
    required this.email,
    this.message,
    this.emailSent = true,
    this.checking = false,
    this.verified = false,
  });
}

class UnauthenticatedState extends AuthState {
  final String? errorMessage;

  /// Why the person was signed out, when it was not their own doing. Not a mistake of theirs, so
  /// it is not shown as an error.
  final String? notice;

  UnauthenticatedState({this.errorMessage, this.notice});
}

// Bloc
class AuthBloc extends Bloc<AuthEvent, AuthState> {
  final AuthService _authService;
  final LastSeen _lastSeen;
  StreamSubscription<SessionRefused>? _refusedSub;
  StreamSubscription<User?>? _userSub;
  Timer? _seenTimer;

  static const sessionExpired = 'Your session has expired. Please sign in again.';

  /// A sign-in found in the browser is only used again within this long of the tab's last sign of
  /// life. A refresh takes seconds; a tab reopened after closing it does not get back in.
  static const restoreWithin = Duration(minutes: 15);
  static const _seenEvery = Duration(seconds: 30);

  /// One sign-in step runs at a time. Two at once could show one person's name over the other's
  /// records. Signing out does not wait: it starts a new turn, and whatever was running is ignored.
  bool _busy = false;
  int _turn = 0;

  AuthBloc(this._authService, {Stream<SessionRefused>? refused, LastSeen? lastSeen})
      : _lastSeen = lastSeen ?? TabLastSeen(),
        super(AuthInitial()) {
    on<AuthCheckRequested>((event, emit) => _step(emit, _check));
    on<LoginRequested>((event, emit) => _step(emit, (say) => _logIn(event, say)));
    on<SignUpRequested>((event, emit) => _step(emit, (say) => _signUp(event, say)));
    on<SendVerificationEmailRequested>((event, emit) => _step(emit, _sendVerificationEmail));
    on<CheckEmailVerifiedRequested>((event, emit) => _step(emit, _checkEmailVerified));
    on<LogoutRequested>((event, emit) => _end(emit, UnauthenticatedState()));
    on<IdleTimedOut>((event, emit) => _end(
        emit,
        UnauthenticatedState(
            notice: 'You were signed out after ${event.after.inMinutes} minutes without activity.')));
    on<_SessionRefusedEvent>(_onSessionRefused);
    on<_SignInDropped>((event, emit) async {
      if (state is AuthenticatedState) await _end(emit, UnauthenticatedState(notice: sessionExpired));
    });

    _refusedSub = refused?.listen((r) {
      if (state is AuthenticatedState) add(_SessionRefusedEvent(r));
    });
    _userSub = _authService.userStream.listen((user) {
      if (user == null && state is AuthenticatedState && _authService.currentUser == null) {
        add(_SignInDropped());
      }
    });
  }

  @override
  void onChange(Change<AuthState> change) {
    super.onChange(change);
    final next = change.nextState;
    _seenTimer?.cancel();
    if (next is AuthenticatedState || next is EmailVerificationRequiredState) {
      _lastSeen.write(clock.now());
      _seenTimer = Timer.periodic(_seenEvery, (_) => _lastSeen.write(clock.now()));
    }
  }

  @override
  Future<void> close() {
    _seenTimer?.cancel();
    _refusedSub?.cancel();
    _userSub?.cancel();
    return super.close();
  }

  Future<void> _step(
      Emitter<AuthState> emit, Future<void> Function(void Function(AuthState) say) work) async {
    if (_busy) return;
    _busy = true;
    final turn = _turn;
    try {
      await work((next) {
        if (turn == _turn) emit(next);
      });
    } finally {
      if (turn == _turn) _busy = false;
    }
  }

  /// Signs out and shows [last]. The pages go at once; the browser's sign-in goes right after.
  Future<void> _end(Emitter<AuthState> emit, UnauthenticatedState last) async {
    final turn = ++_turn;
    _busy = true;
    emit(AuthLoading());
    await _forget();
    if (turn != _turn) return;
    _busy = false;
    emit(last);
  }

  /// Drops the sign-in the browser holds, so that a refresh cannot bring it back.
  Future<void> _forget() async {
    try {
      await _authService.signOut();
    } catch (_) {}
  }

  Future<void> _onSessionRefused(_SessionRefusedEvent event, Emitter<AuthState> emit) async {
    String? token;
    try {
      token = await _authService.getToken();
    } catch (_) {}
    // Not the sign-in in use now: an old answer meant for somebody who has already left, or a
    // token Firebase has replaced since.
    if (state is! AuthenticatedState || token != event.refused.token) return;
    await _end(
        emit,
        event.refused.accountClosed
            ? UnauthenticatedState(
                errorMessage: 'This account is inactive. Please contact the school administrator.')
            : UnauthenticatedState(notice: sessionExpired));
  }

  /// Lets somebody in who holds at least one permission. A role with none has nothing to open here.
  Future<void> _enter(
    Map<String, dynamic> userInfo, {
    required String fallbackEmail,
    required void Function(AuthState) say,
    bool restored = false,
  }) async {
    final roleName = userInfo['roleName'] as String? ?? 'User';
    final email = userInfo['email'] as String? ?? fallbackEmail;
    final permissions = {...(userInfo['permissions'] as List? ?? const []).cast<String>()};

    if (permissions.isEmpty) {
      await _forget();
      say(AccessDeniedState(
          'Your account role ($roleName) has no access to the portal. Please contact the school administrator.',
          email));
      return;
    }

    say(AuthenticatedState(
      email: email,
      role: userInfo['role'] as int? ?? 0,
      roleName: roleName,
      userId: (userInfo['userId'] ?? userInfo['userID']) as String? ?? '',
      fullName: userInfo['fullName'] as String?,
      permissions: permissions,
      restored: restored,
    ));
  }

  static bool _isUnverified(Object e) =>
      e is EmailNotVerifiedException ||
      (e is ApiException && e.statusCode == 403 && e.message.contains('email_not_verified'));

  static const _verifyFirst = 'Please verify your email address, then sign in again.';

  Future<void> _check(void Function(AuthState) say) async {
    say(AuthInitial());
    final user = _authService.currentUser;
    if (user == null) {
      say(UnauthenticatedState());
      return;
    }

    final seen = _lastSeen.read();
    if (seen == null || clock.now().difference(seen) > restoreWithin) {
      await _forget();
      say(UnauthenticatedState(notice: sessionExpired));
      return;
    }

    if (!user.emailVerified) {
      say(EmailVerificationRequiredState(email: user.email ?? '', message: _verifyFirst));
      return;
    }

    try {
      final userInfo = await _authService.fetchCurrentUserInfo();
      if (userInfo == null) {
        say(UnauthenticatedState());
        return;
      }
      await _enter(userInfo, fallbackEmail: user.email ?? '', restored: true, say: say);
    } catch (e, st) {
      if (_isUnverified(e)) {
        say(EmailVerificationRequiredState(email: user.email ?? '', message: _verifyFirst));
        return;
      }
      final message = getFriendlyErrorMessage(e, st);
      if (e is ApiException && e.statusCode == 403) {
        await _forget();
        say(UnauthenticatedState(errorMessage: message));
      } else if ((e is ApiException && e.statusCode == 401) ||
          (e is FirebaseAuthException && e.code != 'network-request-failed')) {
        await _forget();
        say(UnauthenticatedState(notice: sessionExpired));
      } else {
        // No connection, or the server is down: they are still signed in, so offer to try again.
        say(AuthCheckFailedState(message));
      }
    }
  }

  Future<void> _logIn(LoginRequested event, void Function(AuthState) say) async {
    say(AuthLoading());
    try {
      final userInfo =
          await _authService.signInAndVerify(event.email.trim(), event.password);
      if (userInfo == null) {
        await _forget();
        say(UnauthenticatedState(errorMessage: 'Invalid credentials or failed to fetch account.'));
        return;
      }

      await _enter(userInfo, fallbackEmail: event.email, say: say);
    } catch (e, st) {
      if (_isUnverified(e)) {
        say(EmailVerificationRequiredState(
          email: e is EmailNotVerifiedException ? e.email : event.email.trim(),
          message: _verifyFirst,
        ));
        return;
      }
      // The password may have been right and only the next step failed. The page says they are not
      // signed in, so a refresh by the next person must not sign them in.
      await _forget();
      say(UnauthenticatedState(errorMessage: getFriendlyErrorMessage(e, st)));
    }
  }

  Future<void> _signUp(SignUpRequested event, void Function(AuthState) say) async {
    say(AuthLoading());
    final String email;
    try {
      final cred = await _authService.signUp(event.email.trim(), event.password);
      email = cred.user?.email ?? event.email.trim();
    } catch (e, st) {
      say(UnauthenticatedState(errorMessage: getFriendlyErrorMessage(e, st)));
      return;
    }

    try {
      await _authService.sendEmailVerification();
      say(EmailVerificationRequiredState(
        email: email,
        message: 'A verification link has been sent to your email. Please verify your email before continuing.',
      ));
    } catch (e, st) {
      say(EmailVerificationRequiredState(
        email: email,
        emailSent: false,
        message: 'Your account was created, but the verification email was not sent. ${_sendProblem(e, st)}',
      ));
    }
  }

  /// Firebase's "too many requests" is about emails here, not about sign-ins.
  static String _sendProblem(Object e, StackTrace st) =>
      e is FirebaseAuthException && e.code == 'too-many-requests'
          ? 'Please wait a few minutes, then press Resend.'
          : '${getFriendlyErrorMessage(e, st)} Then press Resend.';

  Future<void> _sendVerificationEmail(void Function(AuthState) say) async {
    final email = _authService.currentUser?.email ?? '';
    final before = state;
    try {
      await _authService.sendEmailVerification();
      say(EmailVerificationRequiredState(
        email: email,
        message: 'A fresh verification email has been sent to $email.',
      ));
    } catch (e, st) {
      say(EmailVerificationRequiredState(
        email: email,
        emailSent: before is! EmailVerificationRequiredState || before.emailSent,
        message: 'The email was not sent. ${_sendProblem(e, st)}',
      ));
    }
  }

  Future<void> _checkEmailVerified(void Function(AuthState) say) async {
    final email = _authService.currentUser?.email ?? '';
    final before = state;
    final sent = before is! EmailVerificationRequiredState || before.emailSent;
    var verified = before is EmailVerificationRequiredState && before.verified;
    // The same page, checking, and not AuthLoading: that is the sign-in page's, and going through it
    // started the wait before the next Resend over again.
    say(EmailVerificationRequiredState(email: email, emailSent: sent, checking: true, verified: verified));
    try {
      verified = await _authService.reloadUserAndCheckVerified();
      if (!verified) {
        say(EmailVerificationRequiredState(
          email: email,
          emailSent: sent,
          message: 'Email not verified yet. Please check your inbox and click the verification link.',
        ));
        return;
      }

      final userInfo = await _authService.fetchCurrentUserInfo();
      if (userInfo == null) {
        say(UnauthenticatedState(errorMessage: 'Failed to fetch account after verification.'));
        return;
      }

      await _enter(userInfo, fallbackEmail: email, say: say);
    } catch (e, st) {
      say(EmailVerificationRequiredState(
        email: email,
        emailSent: sent,
        verified: verified && !_isUnverified(e),
        message: _isUnverified(e) ? _verifyFirst : getFriendlyErrorMessage(e, st),
      ));
    }
  }
}
