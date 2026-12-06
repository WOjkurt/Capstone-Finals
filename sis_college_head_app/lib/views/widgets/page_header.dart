import 'package:flutter/material.dart';
import '../../theme/app_theme.dart';
import 'ui.dart';

/// Top of every page: the title that matches the menu label, an optional main action, and an
/// optional small refresh button. No line of help under the title: staff read it once, and
/// after that it was only something to scroll past.
class PageHeader extends StatelessWidget {
  final String title;
  final Widget? action;

  /// Shows a small refresh icon button. Refreshing is a minor action, so it never
  /// competes with the page's main (blue) button.
  final VoidCallback? onRefresh;

  /// Shows a back arrow before the title, for pages opened on top of another page.
  final VoidCallback? onBack;

  const PageHeader({
    super.key,
    required this.title,
    this.action,
    this.onRefresh,
    this.onBack,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 72,
      padding: const EdgeInsets.symmetric(horizontal: Space.page),
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(bottom: BorderSide(color: AppColors.border)),
      ),
      child: Row(
        children: [
          if (onBack != null) ...[
            IconButton(
              key: const ValueKey('page_back_button'),
              tooltip: 'Back',
              onPressed: onBack,
              icon: const Icon(Icons.arrow_back_rounded),
            ),
            const SizedBox(width: Space.sm),
          ],
          Expanded(child: Text(title, style: AppText.pageTitle)),
          if (onRefresh != null) ...[
            const SizedBox(width: Space.lg),
            IconButton(
              key: const ValueKey('page_refresh_button'),
              tooltip: 'Refresh',
              onPressed: onRefresh,
              icon: const Icon(Icons.refresh_rounded),
              color: const Color(0xFF475569),
              style: IconButton.styleFrom(
                side: const BorderSide(color: AppColors.border),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
              ),
            ),
          ],
          if (action != null) ...[
            const SizedBox(width: Space.md),
            action!,
          ],
        ],
      ),
    );
  }
}
