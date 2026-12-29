import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'blocs/auth_bloc.dart';
import 'injection.dart';
import 'theme/app_theme.dart';
import 'repositories/public_enrollment_repository.dart';
import 'views/apply_view.dart';
import 'views/main_layout_view.dart';

/// A student's own pages, for somebody the portal has already signed in. This is the only way into this package;
/// the sign-in page is the portal's.
class StudentPortal extends StatefulWidget {
  final String email;
  final int role;
  final String roleName;
  final String userId;
  final String? fullName;
  final Set<String> permissions;

  /// The sign-in was brought back by the browser. See [AuthenticatedState.restored].
  final bool restored;

  /// Called when the person signs out. The portal does the signing out.
  final VoidCallback onSignOut;

  /// Called instead when nobody has touched the page for this long.
  final void Function(Duration after)? onIdle;

  const StudentPortal({
    super.key,
    required this.email,
    required this.role,
    required this.roleName,
    required this.userId,
    required this.permissions,
    required this.onSignOut,
    this.fullName,
    this.restored = false,
    this.onIdle,
  });

  @override
  State<StudentPortal> createState() => _StudentPortalState();
}

class _StudentPortalState extends State<StudentPortal> {
  late final AuthenticatedState auth;

  @override
  void initState() {
    super.initState();
    setupLocator();
    auth = AuthenticatedState(
      email: widget.email,
      role: widget.role,
      roleName: widget.roleName,
      userId: widget.userId,
      fullName: widget.fullName,
      permissions: widget.permissions,
      restored: widget.restored,
    );
  }

  @override
  Widget build(BuildContext context) {
    return MultiBlocProvider(
      providers: [
        BlocProvider<AuthBloc>(create: (_) => AuthBloc(auth, onSignOut: widget.onSignOut, onIdle: widget.onIdle)),
      ],
      child: MaterialApp(
        title: 'DBTC-Cebu Portal',
        debugShowCheckedModeBanner: false,
        theme: AppTheme.lightTheme,
        home: MainLayoutView(auth: auth),
      ),
    );
  }
}

/// The public enrollment form. It sits in front of the sign-in page, not behind it: an applicant has
/// no account, so there is no signed-in state for the form to live in.
class PublicApplication extends StatefulWidget {
  final VoidCallback onBackToSignIn;

  const PublicApplication({super.key, required this.onBackToSignIn});

  @override
  State<PublicApplication> createState() => _PublicApplicationState();
}

class _PublicApplicationState extends State<PublicApplication> {
  @override
  void initState() {
    super.initState();
    setupLocator();
  }

  @override
  Widget build(BuildContext context) => ApplyView(
        repository: getIt<PublicEnrollmentRepository>(),
        onBackToSignIn: widget.onBackToSignIn,
      );
}
