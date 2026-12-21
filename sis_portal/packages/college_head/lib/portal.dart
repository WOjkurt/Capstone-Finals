import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'blocs/auth_bloc.dart';
import 'blocs/faculty_bloc.dart';
import 'blocs/pending_loads_bloc.dart';
import 'blocs/students_bloc.dart';
import 'injection.dart';
import 'theme/app_theme.dart';
import 'views/main_layout_view.dart';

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
