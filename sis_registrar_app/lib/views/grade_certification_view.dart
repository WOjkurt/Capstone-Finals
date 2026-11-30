import 'package:flutter/material.dart';
import '../injection.dart';
import '../models/grading_models.dart';
import '../repositories/grading_repository.dart';
import '../theme/app_theme.dart';
import '../utils/error_handler.dart';
import 'widgets/page_header.dart';
import 'widgets/student_grades_dialog.dart';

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
  final _search = TextEditingController();

  List<UserSearchResultModel> _results = const [];
  String? _error;
  bool _searching = false;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _runSearch() async {
    final q = _search.text.trim();
    if (q.isEmpty) {
      setState(() {
        _results = const [];
        _error = null;
      });
      return;
    }
    setState(() {
      _searching = true;
      _error = null;
    });
    try {
      final found = await _repo.search(query: q, role: 5);
      if (!mounted) return;
      setState(() => _results = found);
    } catch (e) {
      if (mounted) setState(() => _error = e is ApiException ? e.message : e.toString());
    } finally {
      if (mounted) setState(() => _searching = false);
    }
  }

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
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: AppColors.border),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              key: const ValueKey('certification_search'),
                              controller: _search,
                              autofocus: true,
                              textInputAction: TextInputAction.search,
                              onSubmitted: (_) => _runSearch(),
                              decoration: const InputDecoration(
                                isDense: true,
                                prefixIcon: Icon(Icons.search_rounded, size: 20),
                                hintText: 'Student name, student ID or email',
                                border: OutlineInputBorder(),
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          FilledButton(
                            key: const ValueKey('certification_search_button'),
                            onPressed: _searching ? null : _runSearch,
                            child: const Text('Search'),
                          ),
                        ],
                      ),
                      if (_searching) ...[
                        const SizedBox(height: 16),
                        const Center(
                          child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)),
                        ),
                      ],
                      if (_error != null) ...[
                        const SizedBox(height: 12),
                        Text(_error!, style: const TextStyle(color: AppColors.error)),
                      ],
                      if (!_searching && _results.isEmpty && _search.text.trim().isNotEmpty) ...[
                        const SizedBox(height: 12),
                        const Text('No student matched that.',
                            style: TextStyle(color: AppColors.textSecondary)),
                      ],
                      for (final s in _results) ...[
                        const Divider(height: 20, color: AppColors.borderSubtle),
                        Row(
                          key: ValueKey('certification_result_${s.userId}'),
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(s.fullName,
                                      style: const TextStyle(
                                          fontWeight: FontWeight.w600, color: AppColors.textPrimary)),
                                  Text(
                                    [
                                      if (s.studentId?.isNotEmpty == true) s.studentId!,
                                      if (s.programCode?.isNotEmpty == true) s.programCode!,
                                      if (s.yearLevel != null) 'Year ${s.yearLevel}',
                                    ].join(' · '),
                                    style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
                                  ),
                                ],
                              ),
                            ),
                            OutlinedButton.icon(
                              key: ValueKey('certify_student_${s.userId}'),
                              onPressed: () => _open(s),
                              icon: const Icon(Icons.workspace_premium_outlined, size: 18),
                              label: const Text('Open & print'),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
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
