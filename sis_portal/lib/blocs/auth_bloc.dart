import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:sis_student_app/services/auth_service.dart';
import 'package:sis_student_app/utils/error_handler.dart';

// Events
abstract class AuthEvent {}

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

// States
abstract class AuthState {}

class AuthInitial extends AuthState {}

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
  EmailVerificationRequiredState({required this.email, this.message});
}

class UnauthenticatedState extends AuthState {
  final String? errorMessage;
  UnauthenticatedState({this.errorMessage});
}

// Bloc
class AuthBloc extends Bloc<AuthEvent, AuthState> {
  final AuthService _authService;

  AuthBloc(this._authService) : super(AuthInitial()) {
    on<AuthCheckRequested>(_onAuthCheckRequested);
    on<LoginRequested>(_onLoginRequested);
    on<SignUpRequested>(_onSignUpRequested);
    on<SendVerificationEmailRequested>(_onSendVerificationEmailRequested);
    on<CheckEmailVerifiedRequested>(_onCheckEmailVerifiedRequested);
    on<LogoutRequested>(_onLogoutRequested);
  }

  /// Lets somebody in who holds at least one permission. A role with none has nothing to open here.
  Future<void> _enter(
    Map<String, dynamic> userInfo, {
    required String fallbackEmail,
    required Emitter<AuthState> emit,
    bool restored = false,
  }) async {
    final roleName = userInfo['roleName'] as String? ?? 'User';
    final email = userInfo['email'] as String? ?? fallbackEmail;
    final permissions = {...(userInfo['permissions'] as List? ?? const []).cast<String>()};

    if (permissions.isEmpty) {
      await _authService.signOut();
      emit(AccessDeniedState(
          'Your account role ($roleName) has no access to the portal. Please contact the school administrator.',
          email));
      return;
    }

    emit(AuthenticatedState(
      email: email,
      role: userInfo['role'] as int? ?? 0,
      roleName: roleName,
      userId: (userInfo['userId'] ?? userInfo['userID']) as String? ?? '',
      fullName: userInfo['fullName'] as String?,
      permissions: permissions,
      restored: restored,
    ));
  }

  Future<void> _onAuthCheckRequested(
      AuthCheckRequested event, Emitter<AuthState> emit) async {
    emit(AuthLoading());
    try {
      final user = _authService.currentUser;
      if (user != null && !user.emailVerified) {
        emit(EmailVerificationRequiredState(
          email: user.email ?? '',
          message: 'Please verify your email address, then sign in again.',
        ));
        return;
      }

      final userInfo = await _authService.fetchCurrentUserInfo();
      if (userInfo == null) {
        emit(UnauthenticatedState());
        return;
      }

      await _enter(userInfo, fallbackEmail: '', restored: true, emit: emit);
    } catch (e, st) {
      if (e is ApiException && e.statusCode == 403 && e.message.contains('email_not_verified')) {
        emit(EmailVerificationRequiredState(
          email: _authService.currentUser?.email ?? '',
          message: 'Please verify your email address, then sign in again.',
        ));
        return;
      }
      final msg = getFriendlyErrorMessage(e, st);
      emit(UnauthenticatedState(errorMessage: msg));
    }
  }

  Future<void> _onLoginRequested(
      LoginRequested event, Emitter<AuthState> emit) async {
    emit(AuthLoading());
    try {
      final userInfo =
          await _authService.signInAndVerify(event.email.trim(), event.password);
      if (userInfo == null) {
        emit(UnauthenticatedState(errorMessage: 'Invalid credentials or failed to fetch account.'));
        return;
      }

      await _enter(userInfo, fallbackEmail: event.email, emit: emit);
    } on EmailNotVerifiedException catch (e) {
      emit(EmailVerificationRequiredState(
        email: e.email,
        message: 'Please verify your email address, then sign in again.',
      ));
    } catch (e, st) {
      if (e is ApiException && e.statusCode == 403 && e.message.contains('email_not_verified')) {
        emit(EmailVerificationRequiredState(
          email: event.email.trim(),
          message: 'Please verify your email address, then sign in again.',
        ));
        return;
      }
      final msg = getFriendlyErrorMessage(e, st);
      emit(UnauthenticatedState(errorMessage: msg));
    }
  }

  Future<void> _onSignUpRequested(
      SignUpRequested event, Emitter<AuthState> emit) async {
    emit(AuthLoading());
    try {
      final cred = await _authService.signUp(event.email.trim(), event.password);
      emit(EmailVerificationRequiredState(
        email: cred.user?.email ?? event.email.trim(),
        message: 'A verification link has been sent to your email. Please verify your email before continuing.',
      ));
    } catch (e, st) {
      final msg = getFriendlyErrorMessage(e, st);
      emit(UnauthenticatedState(errorMessage: msg));
    }
  }

  Future<void> _onSendVerificationEmailRequested(
      SendVerificationEmailRequested event, Emitter<AuthState> emit) async {
    final email = _authService.currentUser?.email ?? '';
    try {
      await _authService.sendEmailVerification();
      emit(EmailVerificationRequiredState(
        email: email,
        message: 'A fresh verification email has been sent to $email.',
      ));
    } catch (e, st) {
      final msg = getFriendlyErrorMessage(e, st);
      emit(EmailVerificationRequiredState(
        email: email,
        message: msg,
      ));
    }
  }

  Future<void> _onCheckEmailVerifiedRequested(
      CheckEmailVerifiedRequested event, Emitter<AuthState> emit) async {
    final email = _authService.currentUser?.email ?? '';
    emit(AuthLoading());
    try {
      final verified = await _authService.reloadUserAndCheckVerified();
      if (!verified) {
        emit(EmailVerificationRequiredState(
          email: email,
          message: 'Email not verified yet. Please check your inbox and click the verification link.',
        ));
        return;
      }

      final userInfo = await _authService.fetchCurrentUserInfo();
      if (userInfo == null) {
        emit(UnauthenticatedState(errorMessage: 'Failed to fetch account after verification.'));
        return;
      }

      await _enter(userInfo, fallbackEmail: email, emit: emit);
    } catch (e, st) {
      if (e is ApiException && e.statusCode == 403 && e.message.contains('email_not_verified')) {
        emit(EmailVerificationRequiredState(
          email: email,
          message: 'Please verify your email address, then sign in again.',
        ));
        return;
      }
      final msg = getFriendlyErrorMessage(e, st);
      emit(EmailVerificationRequiredState(
        email: email,
        message: msg,
      ));
    }
  }

  Future<void> _onLogoutRequested(
      LogoutRequested event, Emitter<AuthState> emit) async {
    emit(AuthLoading());
    await _authService.signOut();
    emit(UnauthenticatedState());
  }
}
