import 'package:flutter/material.dart';
import '../../injection.dart';
import '../../models/enrollment_models.dart';
import '../../models/setup_models.dart';
import '../../repositories/enrollment_repository.dart';
import '../../theme/app_theme.dart';
import '../../utils/error_handler.dart';
import '../../utils/formatters.dart';
import 'status_badge.dart';

/// Every term this student enrolled for, newest first.
///
/// The Enrollment page answers "who is enrolling this term"; this answers the other question the
/// counter gets asked -- "has this one been with us before, and what happened each time". Same
/// rows, read down a student instead of across a term: when they applied, when the Registrar
/// confirmed it, and when a term was withdrawn and why.
///
/// A student can legitimately have nothing here. The 258 students brought in from the office's
/// Excel files never sent a form through this system, so their history starts at their grades,
/// not at an application. The empty state says that rather than leaving a blank panel that reads
/// like a fault.
class StudentEnrollmentsTab extends StatefulWidget {
  final String userId;

  /// Opens the Study load tab on a term, so a row can lead to what they actually carried that
  /// term. Null leaves the rows read-only.
  final void Function(String termId)? onOpenStudyLoad;

  const StudentEnrollmentsTab({super.key, required this.userId, this.onOpenStudyLoad});

  @override
  State<StudentEnrollmentsTab> createState() => _StudentEnrollmentsTabState();
}

class _StudentEnrollmentsTabState extends State<StudentEnrollmentsTab> {
  List<EnrollmentApplicationModel>? _rows;
  Map<String, AcademicTermModel> _terms = const {};
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _rows = null;
      _error = null;
    });
    try {
      // The terms are only for naming a row ("1st Semester, 2026-2027"). They are fetched beside
      // the history rather than before it so one slow call does not hold up the other, and a
      // term list that fails still leaves readable rows -- see _termLabel.
      final results = await Future.wait([
        getIt<EnrollmentRepository>().getApplications(null, studentUserId: widget.userId),
        getIt<AcademicSetupRepository>().getTerms().catchError((_) => <AcademicTermModel>[]),
      ]);
      if (!mounted) return;
      setState(() {
        _rows = results[0] as List<EnrollmentApplicationModel>;
        _terms = {for (final t in results[1] as List<AcademicTermModel>) t.termId: t};
      });
    } catch (e, st) {
      if (mounted) setState(() => _error = getFriendlyErrorMessage(e, st));
    }
  }

  String _termLabel(String termId) => _terms[termId]?.label ?? 'Term not found';

  @override
  Widget build(BuildContext context) {
    if (_error != null) {
      return _Centered(
        icon: Icons.error_outline_rounded,
        color: AppColors.error,
        title: 'Could not load this student\'s enrollments.',
        body: _error!,
        action: TextButton.icon(
          onPressed: _load,
          icon: const Icon(Icons.refresh_rounded, size: 18),
          label: const Text('Try again'),
        ),
      );
    }

    if (_rows == null) {
      return const Center(child: Padding(padding: EdgeInsets.all(40), child: CircularProgressIndicator()));
    }

    final rows = _rows!;
    if (rows.isEmpty) {
      return const _Centered(
        icon: Icons.history_toggle_off_rounded,
        color: AppColors.textMuted,
        title: 'No enrollment forms on file.',
        body: 'Nothing was sent through this system for this student. Students whose records '
            'came from the office\'s Excel files start at their grades, not at a form, so this '
            'is normal for anyone enrolled before the system was in use.',
      );
    }

    final confirmed = rows.where((r) => r.status == 5).length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                rows.length == 1 ? '1 enrollment on file' : '${rows.length} enrollments on file',
                style: const TextStyle(
                  fontFamily: AppTheme.fontFamily,
                  fontWeight: FontWeight.w700,
                  fontSize: 14,
                  color: AppColors.textPrimary,
                ),
              ),
            ),
            Text(
              confirmed == 1 ? '1 confirmed' : '$confirmed confirmed',
              style: const TextStyle(
                fontFamily: AppTheme.fontFamily,
                fontSize: 12,
                color: AppColors.textSecondary,
              ),
            ),
            const SizedBox(width: 8),
            IconButton(
              tooltip: 'Refresh',
              onPressed: _load,
              icon: const Icon(Icons.refresh_rounded, size: 18, color: AppColors.textSecondary),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Expanded(
          child: ListView.separated(
            itemCount: rows.length,
            separatorBuilder: (_, _) => const SizedBox(height: 10),
            itemBuilder: (context, i) => _EnrollmentCard(
              row: rows[i],
              termLabel: _termLabel(rows[i].termId),
              onOpenStudyLoad: widget.onOpenStudyLoad,
            ),
          ),
        ),
      ],
    );
  }
}

/// One term, as the office reads it: what it was, where it got to, and the dates that matter.
class _EnrollmentCard extends StatelessWidget {
  final EnrollmentApplicationModel row;
  final String termLabel;
  final void Function(String termId)? onOpenStudyLoad;

  const _EnrollmentCard({required this.row, required this.termLabel, this.onOpenStudyLoad});

  @override
  Widget build(BuildContext context) {
    final yearLevel = row.form?.yearLevel;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.cardBg,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(
                  termLabel,
                  style: const TextStyle(
                    fontFamily: AppTheme.fontFamily,
                    fontWeight: FontWeight.w700,
                    fontSize: 14,
                    color: AppColors.textPrimary,
                  ),
                ),
              ),
              StatusBadge.forEnrollmentStatus(row.status),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 18,
            runSpacing: 6,
            children: [
              _fact('Student type', row.isReturning ? 'Old student' : 'New student'),
              if (yearLevel != null) _fact('Year level', _ordinalYear(yearLevel)),
              _fact('Form received', formatDate(row.createdAt)),
              if (row.confirmedAt != null) _fact('Date confirmed', formatDate(row.confirmedAt!)),
              // "Date withdrawn", not "Withdrawn": the badge above already says what the row
              // is, and a label repeating it reads as a second, different fact.
              if (row.withdrawnAt != null) _fact('Date withdrawn', formatDate(row.withdrawnAt!)),
            ],
          ),
          if (row.withdrawnReason != null && row.withdrawnReason!.trim().isNotEmpty) ...[
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: AppColors.borderSubtle,
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                'Reason: ${row.withdrawnReason!.trim()}',
                style: const TextStyle(
                  fontFamily: AppTheme.fontFamily,
                  fontSize: 12,
                  color: AppColors.textSecondary,
                ),
              ),
            ),
          ],
          if (onOpenStudyLoad != null) ...[
            const SizedBox(height: 6),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () => onOpenStudyLoad!(row.termId),
                icon: const Icon(Icons.library_books_outlined, size: 16),
                label: const Text('Study load for this term'),
                style: TextButton.styleFrom(
                  foregroundColor: AppColors.primary,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  textStyle: const TextStyle(
                    fontFamily: AppTheme.fontFamily,
                    fontWeight: FontWeight.w600,
                    fontSize: 12,
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  static String _ordinalYear(int year) => switch (year) {
        1 => '1st Year',
        2 => '2nd Year',
        3 => '3rd Year',
        _ => '${year}th Year',
      };

  Widget _fact(String label, String value) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label,
            style: const TextStyle(
              fontFamily: AppTheme.fontFamily,
              fontSize: 11,
              color: AppColors.textMuted,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            value,
            style: const TextStyle(
              fontFamily: AppTheme.fontFamily,
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: AppColors.textPrimary,
            ),
          ),
        ],
      );
}

class _Centered extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String title;
  final String body;
  final Widget? action;

  const _Centered({
    required this.icon,
    required this.color,
    required this.title,
    required this.body,
    this.action,
  });

  @override
  Widget build(BuildContext context) => Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 40, color: color),
              const SizedBox(height: 12),
              Text(
                title,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontFamily: AppTheme.fontFamily,
                  fontWeight: FontWeight.w700,
                  fontSize: 14,
                  color: AppColors.textPrimary,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                body,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontFamily: AppTheme.fontFamily,
                  fontSize: 12.5,
                  height: 1.45,
                  color: AppColors.textSecondary,
                ),
              ),
              if (action != null) ...[const SizedBox(height: 10), action!],
            ],
          ),
        ),
      );
}
