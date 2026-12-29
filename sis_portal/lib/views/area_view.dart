import 'package:flutter/material.dart';
import 'package:sis_college_head_app/portal.dart' deferred as college_head;
import 'package:sis_registrar_app/portal.dart' deferred as registrar;
import 'package:sis_student_app/portal.dart' deferred as student;
import 'package:sis_student_app/theme/app_theme.dart';
import 'package:sis_teacher_app/portal.dart' deferred as teacher;

import '../blocs/auth_bloc.dart';
import '../utils/reload_stub.dart' if (dart.library.js_interop) '../utils/reload_web.dart';

/// The signed-in person's part of the portal. Which part follows their role; which pages they see
/// inside it follows their permissions.
///
/// The parts are downloaded on demand, so a student's phone never fetches the Registrar's pages.
class AreaView extends StatelessWidget {
  final AuthenticatedState auth;
  final VoidCallback onSignOut;

  /// Nobody touched the page for this long, so the person must be signed out.
  final void Function(Duration after) onIdle;

  const AreaView({super.key, required this.auth, required this.onSignOut, required this.onIdle});

  static const _teacher = 3, _programHead = 4, _student = 5, _collegeHead = 6;

  /// Loads every part at once. Widget tests run on a fake clock, where a download that started in
  /// one test never finishes in the next.
  @visibleForTesting
  static Future<void> loadAll() => Future.wait([
        registrar.loadLibrary(),
        college_head.loadLibrary(),
        teacher.loadLibrary(),
        student.loadLibrary(),
      ]);

  @override
  Widget build(BuildContext context) => switch (auth.role) {
        _student => _Loaded(load: student.loadLibrary, builder: _studentArea),
        _teacher || _programHead => _Loaded(load: teacher.loadLibrary, builder: _teacherArea),
        _collegeHead => _Loaded(load: college_head.loadLibrary, builder: _collegeHeadArea),
        _ => _Loaded(load: registrar.loadLibrary, builder: _registrarArea),
      };

  Widget _studentArea() => student.StudentPortal(
        email: auth.email,
        role: auth.role,
        roleName: auth.roleName,
        userId: auth.userId,
        fullName: auth.fullName,
        permissions: auth.permissions,
        restored: auth.restored,
        onSignOut: onSignOut,
        onIdle: onIdle,
      );

  Widget _teacherArea() => teacher.TeacherPortal(
        email: auth.email,
        role: auth.role,
        roleName: auth.roleName,
        userId: auth.userId,
        fullName: auth.fullName,
        permissions: auth.permissions,
        onSignOut: onSignOut,
      );

  Widget _collegeHeadArea() => college_head.CollegeHeadPortal(
        email: auth.email,
        role: auth.role,
        roleName: auth.roleName,
        userId: auth.userId,
        fullName: auth.fullName,
        permissions: auth.permissions,
        onSignOut: onSignOut,
      );

  Widget _registrarArea() => registrar.RegistrarPortal(
        email: auth.email,
        role: auth.role,
        roleName: auth.roleName,
        userId: auth.userId,
        fullName: auth.fullName,
        permissions: auth.permissions,
        onSignOut: onSignOut,
      );
}

/// The public enrollment form, which is part of the student pages.
class PublicApplicationView extends StatelessWidget {
  final VoidCallback onBackToSignIn;

  const PublicApplicationView({super.key, required this.onBackToSignIn});

  @override
  Widget build(BuildContext context) => _Loaded(
        load: student.loadLibrary,
        builder: () => student.PublicApplication(onBackToSignIn: onBackToSignIn),
      );
}

/// Shows [builder] once its part of the portal has been downloaded.
class _Loaded extends StatefulWidget {
  final Future<void> Function() load;
  final Widget Function() builder;

  const _Loaded({required this.load, required this.builder});

  @override
  State<_Loaded> createState() => _LoadedState();
}

class _LoadedState extends State<_Loaded> {
  late final Future<void> _loading = widget.load();

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<void>(
      future: _loading,
      builder: (context, snapshot) {
        if (snapshot.hasError) return const _Frame(child: LoadFailed());
        if (snapshot.connectionState != ConnectionState.done) {
          return const PortalLoading();
        }
        return widget.builder();
      },
    );
  }
}

/// A part that would not download: the connection dropped, or this tab was open while the portal
/// was updated and is asking for a file that is gone. Loading the page again settles both.
class LoadFailed extends StatelessWidget {
  const LoadFailed({super.key});

  @override
  Widget build(BuildContext context) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text('This page could not be loaded. Please refresh.', textAlign: TextAlign.center),
          const SizedBox(height: 16),
          FilledButton(
            key: const ValueKey('reload_button'),
            onPressed: reloadPage,
            child: const Text('Refresh'),
          ),
        ],
      );
}

/// Shown while the portal finds out who is signed in, and while their pages download.
class PortalLoading extends StatelessWidget {
  const PortalLoading({super.key});

  @override
  Widget build(BuildContext context) =>
      const _Frame(child: CircularProgressIndicator(color: AppColors.primary));
}

/// Somebody is signed in, but the API could not be reached to say who. Signing out stays possible,
/// for a shared computer.
class CheckFailed extends StatelessWidget {
  final String message;
  final VoidCallback onRetry;
  final VoidCallback onSignOut;

  const CheckFailed({super.key, required this.message, required this.onRetry, required this.onSignOut});

  @override
  Widget build(BuildContext context) => _Frame(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(message, textAlign: TextAlign.center),
            const SizedBox(height: 16),
            FilledButton(
              key: const ValueKey('check_retry_button'),
              onPressed: onRetry,
              child: const Text('Try again'),
            ),
            const SizedBox(height: 8),
            TextButton(
              key: const ValueKey('check_sign_out_button'),
              onPressed: onSignOut,
              child: const Text('Sign out'),
            ),
          ],
        ),
      );
}

class _Frame extends StatelessWidget {
  final Widget child;

  const _Frame({required this.child});

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'DBTC-Cebu Portal',
        debugShowCheckedModeBanner: false,
        theme: AppTheme.lightTheme,
        home: Scaffold(body: Center(child: Padding(padding: const EdgeInsets.all(24), child: child))),
      );
}
