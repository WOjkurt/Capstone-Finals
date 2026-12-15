import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'blocs/auth_bloc.dart';
import 'blocs/faculty_bloc.dart';
import 'blocs/pending_loads_bloc.dart';
import 'blocs/students_bloc.dart';
import 'injection.dart';
import 'theme/app_theme.dart';
import 'views/assign_teachers_view.dart';
import 'views/main_layout_view.dart';
import 'views/teaching_staff_view.dart';

/// The College Head, for somebody the portal has already signed in. This is the only way into this package;
/// the sign-in page is the portal's.
class CollegeHeadPortal extends StatefulWidget {
  final String email;
  final int role;
  final String roleName;
  final String userId;
  final String? fullName;
  final Set<String> permissions;

  /// Called when the person signs out. The portal does the signing out.
  final VoidCallback onSignOut;

  const CollegeHeadPortal({
    super.key,
    required this.email,
    required this.role,
    required this.roleName,
    required this.userId,
    required this.permissions,
    required this.onSignOut,
    this.fullName,
  });

  @override
  State<CollegeHeadPortal> createState() => _CollegeHeadPortalState();
}

class _CollegeHeadPortalState extends State<CollegeHeadPortal> {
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
    );
  }

  @override
  Widget build(BuildContext context) {
    return MultiBlocProvider(
      providers: [
        BlocProvider<AuthBloc>(create: (_) => AuthBloc(auth, onSignOut: widget.onSignOut)),
        BlocProvider<StudentsBloc>(create: (_) => getIt<StudentsBloc>()),
        BlocProvider<FacultyBloc>(create: (_) => getIt<FacultyBloc>()),
        BlocProvider<PendingLoadsBloc>(create: (_) => getIt<PendingLoadsBloc>()),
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

/// The teacher pages on their own, for an Admin, whose menu is the Registrar's. Both pages work on
/// one list of teachers and classes, so whatever shows them sits inside this.
class TeacherPagesScope extends StatefulWidget {
  final Widget child;

  const TeacherPagesScope({super.key, required this.child});

  @override
  State<TeacherPagesScope> createState() => _TeacherPagesScopeState();
}

class _TeacherPagesScopeState extends State<TeacherPagesScope> {
  @override
  void initState() {
    super.initState();
    setupLocator();
  }

  @override
  Widget build(BuildContext context) =>
      BlocProvider<FacultyBloc>(create: (_) => getIt<FacultyBloc>(), child: widget.child);
}

/// Teaching staff, outside the College Head's own menu. It also says when a teacher was assigned,
/// for both pages: saying it on each would show it twice.
class TeachingStaffPage extends StatelessWidget {
  const TeachingStaffPage({super.key});

  @override
  Widget build(BuildContext context) =>
      FacultyMessages(child: Theme(data: AppTheme.lightTheme, child: const TeachingStaffView()));
}

/// Assign teachers, outside the College Head's own menu.
class AssignTeachersPage extends StatelessWidget {
  const AssignTeachersPage({super.key});

  @override
  Widget build(BuildContext context) => Theme(data: AppTheme.lightTheme, child: const AssignTeachersView());
}
