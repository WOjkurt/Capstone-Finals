import 'package:flutter/material.dart';

import '../../models/records_import_models.dart';
import '../../theme/app_theme.dart';

/// The body of an import window: [children] scroll, and [error] stays below them, right above the
/// buttons. A refusal used to be drawn above the summary, scrolled out of view, so Import looked
/// as if it did nothing.
class ImportWindowBody extends StatelessWidget {
  final double width;
  final List<Widget> children;
  final String? error;
  final Key? errorKey;

  const ImportWindowBody({super.key, required this.width, required this.children, this.error, this.errorKey});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: width,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Flexible(
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: children,
              ),
            ),
          ),
          if (error != null)
            Container(
              margin: const EdgeInsets.only(top: 12),
              padding: const EdgeInsets.all(12),
              constraints: const BoxConstraints(maxHeight: 120),
              decoration: BoxDecoration(
                color: AppColors.error.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: AppColors.error),
              ),
              child: SingleChildScrollView(
                child: Text(error!, key: errorKey, style: const TextStyle(color: AppColors.error)),
              ),
            ),
        ],
      ),
    );
  }
}

/// Every skipped row and its reason. The server lists the first [serverLimit].
class SkippedRows extends StatelessWidget {
  static const serverLimit = 200;

  final String title;
  final List<RecordsImportProblem> problems;

  const SkippedRows({super.key, required this.title, required this.problems});

  @override
  Widget build(BuildContext context) {
    Widget line(String text, {FontWeight? weight}) => Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text(text, style: TextStyle(fontSize: 13, color: AppColors.error, fontWeight: weight)),
        );
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          line(title, weight: FontWeight.w700),
          for (final p in problems) line('• ${p.label}'),
          if (problems.length >= serverLimit) line('Only the first $serverLimit are listed.'),
        ],
      ),
    );
  }
}
