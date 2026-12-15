import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'blocs/applications_bloc.dart';
import 'blocs/auth_bloc.dart';
import 'blocs/clearance_bloc.dart';
import 'blocs/dashboard_bloc.dart';
import 'blocs/link_accounts_bloc.dart';
import 'blocs/responses_bloc.dart';
import 'blocs/setup_bloc.dart';
import 'blocs/staff_bloc.dart';
import 'injection.dart';
import 'theme/app_theme.dart';
import 'views/main_layout_view.dart';

export 'views/main_layout_view.dart' show ExtraPage;

/// The Registrar's office and the Accounting Office, for somebody the portal has already signed in. This is the only way into this package;
/// the sign-in page is the portal's.
class RegistrarPortal extends StatefulWidget {
  final String email;
  final int role;
  final String roleName;
  final String userId;
  final String? fullName;
  final Set<String> permissions;

  /// Pages from another part of the portal, for an Admin.
  final List<ExtraPage> extraPages;

  /// Called when the person signs out. The portal does the signing out.
  final VoidCallback onSignOut;

  const RegistrarPortal({
    super.key,
    required this.email,
    required this.role,
    required this.roleName,
    required this.userId,
    required this.permissions,
    required this.onSignOut,
    this.fullName,
    this.extraPages = const [],
  });

  @override
  State<RegistrarPortal> createState() => _RegistrarPortalState();
}

class _RegistrarPortalState extends State<RegistrarPortal> {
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
        BlocProvider<DashboardBloc>(create: (_) => getIt<DashboardBloc>()),
        BlocProvider<ResponsesBloc>(create: (_) => getIt<ResponsesBloc>()),
        BlocProvider<ApplicationsBloc>(create: (_) => getIt<ApplicationsBloc>()),
        BlocProvider<LinkAccountsBloc>(create: (_) => getIt<LinkAccountsBloc>()),
        BlocProvider<ClearanceBloc>(create: (_) => getIt<ClearanceBloc>()),
        BlocProvider<SetupBloc>(create: (_) => getIt<SetupBloc>()),
        BlocProvider<StaffBloc>(create: (_) => getIt<StaffBloc>()),
      ],
      child: MaterialApp(
        title: 'DBTC-Cebu Portal',
        debugShowCheckedModeBanner: false,
        theme: AppTheme.lightTheme,
        home: MainLayoutView(auth: auth, extraPages: widget.extraPages),
      ),
    );
  }
}
