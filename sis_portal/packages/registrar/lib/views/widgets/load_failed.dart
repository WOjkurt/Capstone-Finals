import 'package:flutter/material.dart';
import '../../theme/app_theme.dart';

/// A list that could not be loaded: why, and a way to try again. Never shown for an empty list,
/// so "nothing here" and "could not look" stay two different screens.
class LoadFailedNote extends StatelessWidget {
  final String message;
  final VoidCallback onRetry;

  const LoadFailedNote({super.key, required this.message, required this.onRetry});

  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.error_outline_rounded, color: AppColors.error, size: 40),
              const SizedBox(height: 8),
              Text(message, textAlign: TextAlign.center, style: const TextStyle(color: AppColors.error)),
              const SizedBox(height: 12),
              ElevatedButton(
                key: const ValueKey('load_retry_button'),
                onPressed: onRetry,
                child: const Text('Retry'),
              ),
            ],
          ),
        ),
      );
}
