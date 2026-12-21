import 'package:flutter/material.dart';
import '../blocs/auth_bloc.dart';
import '../theme/app_theme.dart';
import 'widgets/page_header.dart';
import 'widgets/password_reset.dart';
import 'widgets/sign_out.dart';

/// Who is signed in, and the account actions -- the same layout as the College Head's
/// Profile page, so changing a password or signing out is in the same place in both.
class ProfileView extends StatelessWidget {
  final AuthenticatedState auth;

  const ProfileView({super.key, required this.auth});

  String get _initials {
    final words = auth.displayName
        .split(RegExp(r'[\s@.]+'))
        .where((w) => w.isNotEmpty)
        .toList();
    if (words.isEmpty) return 'T';
    if (words.length == 1) return words.first[0].toUpperCase();
    return '${words.first[0]}${words[1][0]}'.toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const PageHeader(title: 'Profile'),
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            // One centred column, so the page is balanced on a wide screen rather than leaving
            // the right half empty.
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 720),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _identityCard(),
                    const SizedBox(height: 12),
                    _accountCard(context),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _card({required Widget child}) => Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: AppColors.border),
        ),
        child: child,
      );

  ButtonStyle _button(Color color, Color border) => OutlinedButton.styleFrom(
        foregroundColor: color,
        minimumSize: const Size(0, 40),
        side: BorderSide(color: border),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      );

  Widget _identityCard() {
    return _card(
      child: Row(
        children: [
          Container(
            width: 64,
            height: 64,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: AppColors.primary,
              borderRadius: BorderRadius.circular(18),
            ),
            child: Text(
              _initials,
              style: const TextStyle(
                fontSize: 26,
                fontWeight: FontWeight.w800,
                color: Colors.white,
                letterSpacing: 1,
              ),
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  auth.displayName,
                  style: const TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary,
                  ),
                ),
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.primaryLight,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    auth.roleName,
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: AppColors.primaryDark,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _accountCard(BuildContext context) {
    return _card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'ACCOUNT',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: AppColors.textMuted,
              letterSpacing: 1,
            ),
          ),
          const SizedBox(height: 12),
          _detail('Email', auth.email),
          const Divider(height: 1, color: AppColors.borderSubtle),
          _detail('Role', auth.roleName),
          const SizedBox(height: 12),
          // Two buttons of equal width, filling the card edge to edge.
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  key: const ValueKey('change_password_button'),
                  icon: const Icon(Icons.lock_reset_rounded, size: 18),
                  label: const Text('Change password'),
                  style: _button(AppColors.primary, const Color(0xFFCBD5E1)),
                  onPressed: () => confirmChangePassword(context, auth.email),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: OutlinedButton.icon(
                  key: const ValueKey('sign_out_button'),
                  icon: const Icon(Icons.logout_rounded, size: 18),
                  label: const Text('Sign out'),
                  style: _button(const Color(0xFF991B1B), const Color(0xFF991B1B).withValues(alpha: 0.4)),
                  onPressed: () => confirmSignOut(context),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _detail(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        children: [
          SizedBox(width: 130, child: Text(label, style: const TextStyle(fontSize: 13, color: AppColors.textSecondary))),
          Expanded(
            child: Text(
              value,
              textAlign: TextAlign.right,
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.textPrimary),
            ),
          ),
        ],
      ),
    );
  }
}
