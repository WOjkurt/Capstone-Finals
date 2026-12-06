import 'package:flutter/material.dart';
import '../injection.dart';
import '../models/grading_models.dart';
import '../repositories/grading_repository.dart';
import '../theme/app_theme.dart';
import 'widgets/page_header.dart';
import 'widgets/residency_record.dart';
import 'widgets/student_search_box.dart';

/// Residency: find a student and read their record on screen, term by term, with the year they
/// were in and the school year of each. It used to exist only as a printout from the Print menu
/// on a student's grades, so looking something up meant printing it.
class ResidencyView extends StatefulWidget {
  final UserSearchRepository? repository;

  const ResidencyView({super.key, this.repository});

  @override
  State<ResidencyView> createState() => _ResidencyViewState();
}

class _ResidencyViewState extends State<ResidencyView> {
  late final UserSearchRepository _repo = widget.repository ?? getIt<UserSearchRepository>();
  UserSearchResultModel? _student;

  @override
  Widget build(BuildContext context) {
    final s = _student;
    return Scaffold(
      backgroundColor: AppColors.scaffoldBg,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const PageHeader(
            title: 'Residency',
            subtitle: 'Every term a student took at DBTC, with their year and the school year, units earned and GWA.',
          ),
          const Divider(height: 1, color: AppColors.border),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.all(24),
              children: [
                StudentSearchBox(
                  repository: _repo,
                  keyPrefix: 'residency',
                  actionLabel: 'View record',
                  actionIcon: Icons.history_edu_outlined,
                  actionKey: (id) => ValueKey('residency_open_$id'),
                  selectedUserId: s?.userId,
                  onPick: (picked) => setState(() => _student = picked),
                ),
                if (s != null) ...[
                  const SizedBox(height: 20),
                  ResidencyRecord(
                    // A new student is a new record, not the old one reloaded in place.
                    key: ValueKey('residency_record_${s.userId}'),
                    userId: s.userId,
                    studentName: s.fullName,
                    studentId: s.studentId,
                    lrn: s.lrn,
                    yearLevel: s.yearLevel,
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
