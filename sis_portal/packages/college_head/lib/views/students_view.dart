import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../blocs/students_bloc.dart';
import '../models/grading_models.dart';
import '../theme/app_theme.dart';
import 'widgets/page_header.dart';
import 'widgets/status_badge.dart';
import 'widgets/student_load_dialog.dart';
import 'widgets/ui.dart';

/// Every student in the college in one list. Irregular students are part of it, marked with
/// their progress back to regular, rather than a second list behind a mode switch. Standing is
/// read-only here; only the Registrar changes it.
class StudentsView extends StatefulWidget {
  const StudentsView({super.key});

  @override
  State<StudentsView> createState() => _StudentsViewState();
}

class _StudentsViewState extends State<StudentsView> {
  final _searchCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    context.read<StudentsBloc>().add(StudentsStarted());
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  void _open(StudentsState state, UserSearchResultModel student) {
    final term = state.selectedTerm;
    if (term == null) return;
    StudentLoadDialog.show(
      context,
      student: student,
      termId: term.termId,
      termLabel: term.label,
    );
  }

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<StudentsBloc, StudentsState>(
      builder: (context, state) {
        final bloc = context.read<StudentsBloc>();
        final visible = state.visible;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            PageHeader(
              title: 'Students',
              onRefresh: () => bloc.add(StudentsStarted()),
            ),
            FilterBar(children: [
              TermPicker(
                terms: state.terms,
                selectedTermId: state.selectedTermId,
                onChanged: (id) => bloc.add(StudentsTermSelected(id)),
              ),
              SearchBox(
                key: const ValueKey('student_search_field'),
                controller: _searchCtrl,
                hint: 'Name, student no., LRN or email',
                onChanged: (v) => bloc.add(StudentsQueryChanged(v)),
              ),
              FilterDropdown<String?>(
                key: const ValueKey('program_filter'),
                label: 'Program',
                width: 160,
                value: state.programCode,
                options: [
                  (null, 'All programs'),
                  for (final c in state.programCodes) (c, c),
                ],
                onChanged: (v) => bloc.add(StudentsProgramFiltered(v)),
              ),
              FilterDropdown<int?>(
                key: const ValueKey('year_filter'),
                label: 'Year',
                width: 130,
                value: state.yearLevel,
                options: [
                  (null, 'All years'),
                  for (final y in state.yearLevels) (y, 'Year $y'),
                ],
                onChanged: (v) => bloc.add(StudentsYearFiltered(v)),
              ),
              FilterDropdown<StudentType>(
                key: const ValueKey('student_type_dropdown'),
                label: 'Type',
                width: 190,
                value: state.type,
                options: const [
                  (StudentType.all, 'All students'),
                  (StudentType.regular, 'Regular'),
                  (StudentType.irregular, 'Irregular'),
                  (StudentType.ready, 'Ready to be regular'),
                ],
                onChanged: (v) => bloc.add(StudentsTypeSelected(v)),
              ),
              FilterDropdown<String?>(
                key: const ValueKey('standing_dropdown'),
                label: 'Standing',
                width: 150,
                value: state.standing,
                options: [
                  (null, 'Any standing'),
                  for (final s in StudentStandings.all) (s, s),
                ],
                onChanged: (v) => bloc.add(StudentsStandingSelected(v)),
              ),
              if (!state.isLoading)
                CountLabel('${visible.length} student${visible.length == 1 ? '' : 's'}'),
            ]),
            if (state.irregularError != null)
              _notice('Irregular standing could not be loaded, so no one is marked irregular. '
                  '${state.irregularError}'),
            // Open needs a term, so the grey buttons are explained.
            if (!state.isLoading && state.terms.isEmpty && state.errorMessage != null && state.students.isNotEmpty)
              _notice('The terms could not be loaded, so study loads cannot be opened. ${state.errorMessage}'),
            Expanded(child: _buildList(state, visible)),
          ],
        );
      },
    );
  }

  Widget _notice(String text) => Padding(
        padding: const EdgeInsets.fromLTRB(Space.page, 0, Space.page, Space.md),
        child: Text(text, style: AppText.meta.copyWith(color: AppColors.error)),
      );

  Widget _buildList(StudentsState state, List<UserSearchResultModel> visible) {
    if (state.isLoading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (state.errorMessage != null && state.students.isEmpty) {
      return EmptyState(
        icon: Icons.error_outline_rounded,
        message: state.errorMessage!,
        color: AppColors.error,
      );
    }
    if (visible.isEmpty) {
      return EmptyState(
        icon: Icons.person_search_rounded,
        message: state.students.isEmpty
            ? 'No students yet.'
            : 'No students match these filters.',
      );
    }
    final canOpen = state.selectedTerm != null;
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(Space.page, 0, Space.page, Space.xl),
      itemCount: visible.length,
      separatorBuilder: (_, _) => const SizedBox(height: Space.sm),
      itemBuilder: (_, i) => _row(state, visible[i], canOpen),
    );
  }

  Widget _row(StudentsState state, UserSearchResultModel s, bool canOpen) {
    final irr = state.irregularFor(s.userId);
    void open() => _open(state, s);
    return AppCard(
      key: ValueKey('student_row_${s.userId}'),
      onTap: canOpen ? open : null,
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  s.fullName.isNotEmpty ? s.fullName : s.email,
                  style: AppText.rowTitle,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: Space.xs),
                Text(
                  detailsLine([
                    s.studentId,
                    s.programCode,
                    if (s.yearLevel != null) 'Year ${s.yearLevel}',
                    (s.lrn != null && s.lrn!.isNotEmpty) ? 'LRN ${s.lrn}' : 'No LRN',
                  ]),
                  style: AppText.meta,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          const SizedBox(width: Space.md),
          // Badges, in a fixed order: standing only when it is not Studying, then irregular.
          if (s.standing != StudentStandings.studying) ...[
            s.standing == StudentStandings.graduated
                ? StatusBadge.success(label: s.standing)
                : StatusBadge.neutral(label: s.standing),
            const SizedBox(width: Space.sm),
          ],
          if (irr != null) ...[
            irr.readyToBeRegular
                ? StatusBadge.success(label: 'Ready to be regular')
                : StatusBadge.info(label: 'Irregular · ${irr.progressLabel}'),
            const SizedBox(width: Space.md),
          ],
          OutlinedButton(
            onPressed: canOpen ? open : null,
            child: const Text('Open'),
          ),
        ],
      ),
    );
  }
}
