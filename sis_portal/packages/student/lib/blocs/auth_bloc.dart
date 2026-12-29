import 'package:flutter_bloc/flutter_bloc.dart';

abstract class AuthEvent {}

/// Asks the portal to sign this person out.
class LogoutRequested extends AuthEvent {}

/// Nobody touched the page for [after], so the person has to be signed out.
class IdleTimedOut extends AuthEvent {
  final Duration after;
  IdleTimedOut(this.after);
}

abstract class AuthState {}

class AuthenticatedState extends AuthState {
  final String email;
  final int role;
  final String roleName;
  final String userId;

  /// From /api/Me; empty when the account has no name on file.
  final String? fullName;

  /// The pages this person may open, from /api/Me. The menu is built from these.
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

  /// What the menu shows: the person's name, or their email when no name is on file.
  String get displayName => (fullName?.trim().isNotEmpty ?? false) ? fullName!.trim() : email;
}

/// Who is signed in, for the pages in this package. Signing in and out belongs to the portal, which
/// builds this only once somebody is signed in and takes it away when they leave.
class AuthBloc extends Bloc<AuthEvent, AuthState> {
  AuthBloc(
    AuthenticatedState super.auth, {
    required void Function() onSignOut,
    void Function(Duration after)? onIdle,
  }) {
    on<LogoutRequested>((event, emit) => onSignOut());
    on<IdleTimedOut>((event, emit) => onIdle == null ? onSignOut() : onIdle(event.after));
  }
}
