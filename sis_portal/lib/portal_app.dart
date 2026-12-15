import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:get_it/get_it.dart';
import 'package:sis_student_app/services/auth_service.dart';
import 'package:sis_student_app/theme/app_theme.dart';

import 'blocs/auth_bloc.dart';
import 'views/area_view.dart';
import 'views/login_view.dart';
import 'views/verify_email_view.dart';

/// The one way into the system: everybody signs in here, and what they see next comes from the
/// permissions their role holds.
class PortalApp extends StatelessWidget {
  const PortalApp({super.key});

  @override
  Widget build(BuildContext context) => BlocProvider<AuthBloc>(
        create: (_) => AuthBloc(GetIt.instance<AuthService>()),
        child: const _Gate(),
      );
}

class _Gate extends StatefulWidget {
  const _Gate();

  @override
  State<_Gate> createState() => _GateState();
}

class _GateState extends State<_Gate> {
  /// Applying happens in front of the gate, not behind it: an applicant has no account.
  bool _applying = false;

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<AuthBloc, AuthState>(
      builder: (context, state) {
        // Each area brings its own MaterialApp, with its own theme and dialogs.
        if (state is AuthenticatedState) {
          return AreaView(
            auth: state,
            onSignOut: () => context.read<AuthBloc>().add(LogoutRequested()),
          );
        }
        return MaterialApp(
          title: 'DBTC-Cebu Portal',
          debugShowCheckedModeBanner: false,
          theme: AppTheme.lightTheme,
          home: state is EmailVerificationRequiredState
              ? VerifyEmailView(state: state)
              : _applying
                  ? PublicApplicationView(onBackToSignIn: () => setState(() => _applying = false))
                  : LoginView(onApply: () => setState(() => _applying = true)),
        );
      },
    );
  }
}
