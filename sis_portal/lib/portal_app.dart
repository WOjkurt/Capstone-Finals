import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:get_it/get_it.dart';
import 'package:sis_student_app/services/auth_service.dart';
import 'package:sis_student_app/theme/app_theme.dart';

import 'blocs/auth_bloc.dart';
import 'session/session_client.dart';
import 'views/area_view.dart';
import 'views/login_view.dart';
import 'views/verify_email_view.dart';

/// The one way into the system: everybody signs in here, and what they see next comes from the
/// permissions their role holds.
class PortalApp extends StatelessWidget {
  /// Requests the API refused because of the sign-in itself.
  final Stream<SessionRefused>? refused;

  const PortalApp({super.key, this.refused});

  @override
  Widget build(BuildContext context) => BlocProvider<AuthBloc>(
        create: (_) =>
            AuthBloc(GetIt.instance<AuthService>(), refused: refused)..add(AuthCheckRequested()),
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
            onIdle: (after) => context.read<AuthBloc>().add(IdleTimedOut(after)),
          );
        }
        if (state is AuthInitial) return const PortalLoading();
        if (state is AuthCheckFailedState) {
          return CheckFailed(
            message: state.message,
            onRetry: () => context.read<AuthBloc>().add(AuthCheckRequested()),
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
