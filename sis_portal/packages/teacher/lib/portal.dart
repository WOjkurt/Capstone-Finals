import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'blocs/auth_bloc.dart';
import 'blocs/classes_bloc.dart';
import 'blocs/faculty_bloc.dart';
import 'blocs/grades_bloc.dart';
import 'blocs/program_overview_bloc.dart';
import 'injection.dart';
import 'theme/app_theme.dart';
import 'views/main_layout_view.dart';

/// Teachers and Program Heads, for somebody the portal has already signed in. This is the only way into this package;
/// the sign-in page is the portal's.
class TeacherPortal extends StatefulWidget {
  final String email;
  final int role;
  final String roleName;
  final String userId;
  final String? fullName;
  final Set<String> permissions;

  /// Called when the person signs out. The portal does the signing out.
  final VoidCallback onSignOut;

  const TeacherPortal({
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
  State<TeacherPortal> createState() => _TeacherPortalState();
}

class _TeacherPortalState extends State<TeacherPortal> {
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
        BlocProvider<ClassesBloc>(create: (_) => getIt<ClassesBloc>()),
        BlocProvider<GradesBloc>(create: (_) => getIt<GradesBloc>()),
        BlocProvider<ProgramOverviewBloc>(create: (_) => getIt<ProgramOverviewBloc>()),
        BlocProvider<FacultyBloc>(create: (_) => getIt<FacultyBloc>()),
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
