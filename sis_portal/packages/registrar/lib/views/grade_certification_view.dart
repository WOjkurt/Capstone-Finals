import 'package:flutter/material.dart';
import '../injection.dart';
import '../models/grading_models.dart';
import '../repositories/grading_repository.dart';
import '../theme/app_theme.dart';
import 'widgets/page_header.dart';
import 'widgets/student_grades_dialog.dart';
import 'widgets/student_search_box.dart';

/// Certifying a student's grades: find the student, then print.
///
/// A certificate is about one person, so this heading used to hand the Registrar over to the
/// Students page and leave them there -- which reads as the menu item not working. It has its own
/// search now, and ends where the job ends: the certificate open for that student.
class GradeCertificationView extends StatefulWidget {
  final UserSearchRepository? repository;

  const GradeCertificationView({super.key, this.repository});

  @override
  State<GradeCertificationView> createState() => _GradeCertificationViewState();
}

class _GradeCertificationViewState extends State<GradeCertificationView> {
  late final UserSearchRepository _repo = widget.repository ?? getIt<UserSearchRepository>();

  /// Opens that student's grades, where the Print menu carries every certificate.
  void _open(UserSearchResultModel s) =>
      StudentGradesDialog.show(context, userId: s.userId, studentName: s.fullName);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.scaffoldBg,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const PageHeader(
            title: 'Grade Certification',
            subtitle: 'Find a student, then print their Certificate of Grades from the Print menu.',
          ),
          const Divider(height: 1, color: AppColors.border),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.all(24),
              children: [
                StudentSearchBox(
                  repository: _repo,
                  keyPrefix: 'certification',
                  actionLabel: 'Open & print',
                  actionIcon: Icons.workspace_premium_outlined,
                  actionKey: (id) => ValueKey('certify_student_$id'),
                  onPick: _open,
                ),
                const SizedBox(height: 12),
                const Text(
                  'The Print menu on a student carries the Certificate of Grades, the Certificate of '
                  'Enrollment, the Transcript of Records and the rest. Each one records itself in that '
                  'student\'s document log when it is printed.',
                  style: TextStyle(fontSize: 12, color: AppColors.textMuted),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
