import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:intl/intl.dart';
import '../blocs/students_bloc.dart';
import '../models/grading_models.dart';
import '../theme/app_theme.dart';
import 'widgets/page_header.dart';
import 'widgets/status_badge.dart';
import 'widgets/student_load_dialog.dart';

/// Every student in one place: search the college by LRN or name, or switch
/// the standing filter to read the irregular list with each student's progress
/// back to regular. Standing is read-only here; only the Registrar changes it.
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

  void _search() {
    context.read<StudentsBloc>().add(StudentsSearchRequested(_searchCtrl.text));
  }

  void _openStudent(StudentsState state, UserSearchResultModel student) {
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
        final irregularMode = state.type == StudentType.irregular;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            PageHeader(
              title: 'Students',
              subtitle: irregularMode
                  ? 'Progress back to regular standing. The Registrar makes the change.'
                  : 'Search by LRN or name, then build a study load for the Registrar to approve.',
              onRefresh: () =>
                  context.read<StudentsBloc>().add(StudentsStarted()),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(32, 20, 32, 16),
              child: Wrap(
                spacing: 12,
                runSpacing: 12,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  SizedBox(width: 300, child: _buildTermDropdown(state)),
                  SizedBox(width: 200, child: _buildTypeDropdown(state)),
                  if (!irregularMode)
                    SizedBox(width: 180, child: _buildStandingDropdown(state)),
                  if (irregularMode)
                    SizedBox(width: 220, child: _buildProgramFilter(state)),
                  SizedBox(
                    width: 380,
                    child: TextField(
                      key: const ValueKey('student_search_field'),
                      controller: _searchCtrl,
                      textInputAction: TextInputAction.search,
                      onChanged: irregularMode
                          ? (v) => context
                              .read<StudentsBloc>()
                              .add(StudentsQueryChanged(v))
                          : null,
                      onSubmitted: irregularMode ? null : (_) => _search(),
                      decoration: InputDecoration(
                        labelText: irregularMode
                            ? 'Narrow by name or LRN'
                            : 'LRN, name or email',
                        prefixIcon: const Icon(Icons.search_rounded),
                        isDense: true,
                        border: const OutlineInputBorder(),
                      ),
                    ),
                  ),
                  if (!irregularMode)
                    FilledButton(
                      key: const ValueKey('student_search_button'),
                      onPressed: state.isSearching ? null : _search,
                      child: const Text('Search'),
                    ),
                  if (irregularMode && !state.isLoadingIrregular)
                    Text(
                      '${state.visibleIrregular.length} student${state.visibleIrregular.length == 1 ? '' : 's'}'
                      '${state.ready.isEmpty ? '' : ' · ${state.ready.length} ready to be regular'}',
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textPrimary,
                      ),
                    ),
                ],
              ),
            ),
            if (state.errorMessage != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(32, 0, 32, 12),
                child: Text(state.errorMessage!,
                    style: const TextStyle(color: AppColors.error)),
              ),
            Expanded(
              child: irregularMode
                  ? _buildIrregular(state)
                  : _buildResults(state),
            ),
          ],
        );
      },
    );
  }

  Widget _buildTermDropdown(StudentsState state) {
    if (state.isLoadingTerms) {
      return const LinearProgressIndicator();
    }
    return DropdownButtonFormField<String>(
      key: const ValueKey('term_dropdown'),
      initialValue: state.selectedTermId,
      isExpanded: true,
      decoration: const InputDecoration(
        labelText: 'Term',
        isDense: true,
        border: OutlineInputBorder(),
      ),
      items: state.terms
          .map((t) => DropdownMenuItem(
                value: t.termId,
                child: Text(t.isActive ? '${t.label} (active)' : t.label,
                    overflow: TextOverflow.ellipsis),
              ))
          .toList(),
      onChanged: (v) {
        if (v != null) {
          context.read<StudentsBloc>().add(StudentsTermSelected(v));
        }
      },
    );
  }

  Widget _buildTypeDropdown(StudentsState state) {
    return DropdownButtonFormField<StudentType>(
      key: const ValueKey('student_type_dropdown'),
      initialValue: state.type,
      isExpanded: true,
      decoration: const InputDecoration(
        labelText: 'Student type',
        isDense: true,
        border: OutlineInputBorder(),
      ),
      items: const [
        DropdownMenuItem(value: StudentType.all, child: Text('All students')),
        DropdownMenuItem(
            value: StudentType.regular, child: Text('Regular only')),
        DropdownMenuItem(
            value: StudentType.irregular, child: Text('Irregular only')),
      ],
      onChanged: (v) {
        if (v != null) {
          context.read<StudentsBloc>().add(StudentsTypeSelected(v));
        }
      },
    );
  }

  /// Studying, Graduated or Left, as the API derives it from the dates on the
  /// record. The irregular list does not carry it, so it is offered only
  /// alongside the search.
  Widget _buildStandingDropdown(StudentsState state) {
    return DropdownButtonFormField<String?>(
      key: const ValueKey('standing_dropdown'),
      initialValue: state.standing,
      isExpanded: true,
      decoration: const InputDecoration(
        labelText: 'Standing',
        isDense: true,
        border: OutlineInputBorder(),
      ),
      items: [
        const DropdownMenuItem<String?>(
            value: null, child: Text('Any standing')),
        ...StudentStandings.all.map(
          (s) => DropdownMenuItem<String?>(value: s, child: Text(s)),
        ),
      ],
      onChanged: (v) =>
          context.read<StudentsBloc>().add(StudentsStandingSelected(v)),
    );
  }

  Widget _buildProgramFilter(StudentsState state) {
    return DropdownButtonFormField<String?>(
      key: const ValueKey('program_filter'),
      initialValue: state.irregularProgramCode,
      isExpanded: true,
      decoration: const InputDecoration(
        labelText: 'Program',
        isDense: true,
        border: OutlineInputBorder(),
      ),
      items: [
        const DropdownMenuItem<String?>(
          value: null,
          child: Text('All programs'),
        ),
        ...state.programCodes.map(
          (c) => DropdownMenuItem<String?>(value: c, child: Text(c)),
        ),
      ],
      onChanged: (v) =>
          context.read<StudentsBloc>().add(StudentsProgramFiltered(v)),
    );
  }

  // The search half of the tab.

  Widget _buildResults(StudentsState state) {
    if (state.isSearching) {
      return const Center(child: CircularProgressIndicator());
    }
    if (!state.hasSearched) {
      return const Center(
        child: Text('Type an LRN or name and press Search.',
            style: TextStyle(color: AppColors.textSecondary)),
      );
    }
    final results = state.visibleResults;
    if (results.isEmpty) {
      final hidden = state.results.length - results.length;
      final standing = state.standing;
      return Center(
        child: Text(
            hidden > 0
                ? '$hidden student(s) matched "${state.query}", but all of them are irregular.'
                : standing == null
                    ? 'No students found for "${state.query}".'
                    : 'No ${standing.toLowerCase()} students found for "${state.query}".',
            textAlign: TextAlign.center,
            style: const TextStyle(color: AppColors.textSecondary)),
      );
    }

    final canOpen = state.selectedTerm != null;
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(32, 0, 32, 32),
      itemCount: results.length,
      separatorBuilder: (_, _) => const SizedBox(height: 8),
      itemBuilder: (ctx, i) {
        final s = results[i];
        final details = <String>[
          if (s.programCode != null && s.programCode!.isNotEmpty) s.programCode!,
          if (s.yearLevel != null) 'Year ${s.yearLevel}',
          'LRN: ${(s.lrn != null && s.lrn!.isNotEmpty) ? s.lrn : 'none'}',
          s.email,
        ];
        return Card(
          margin: EdgeInsets.zero,
          child: ListTile(
            title: Row(
              children: [
                Flexible(
                  child: Text(s.fullName.isNotEmpty ? s.fullName : s.email,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                      overflow: TextOverflow.ellipsis),
                ),
                if (state.isIrregular(s)) ...[
                  const SizedBox(width: 8),
                  StatusBadge.info(label: 'Irregular'),
                ],
                // Only when they are not still studying: every row saying
                // "Studying" would be noise, while a graduate or a student who
                // left must be obvious whether or not the filter is on.
                if (s.standing != StudentStandings.studying) ...[
                  const SizedBox(width: 8),
                  s.standing == StudentStandings.graduated
                      ? StatusBadge.success(label: s.standing)
                      : StatusBadge.neutral(label: s.standing),
                ],
              ],
            ),
            subtitle: Text(details.join(' · ')),
            trailing: OutlinedButton(
              onPressed: canOpen ? () => _openStudent(state, s) : null,
              child: const Text('Open'),
            ),
            onTap: canOpen ? () => _openStudent(state, s) : null,
          ),
        );
      },
    );
  }

  // The irregular half of the tab.

  Widget _buildIrregular(StudentsState state) {
    if (state.isLoadingIrregular) {
      return const Center(child: CircularProgressIndicator());
    }

    if (state.irregularError != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            state.irregularError!,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 13, color: AppColors.error),
          ),
        ),
      );
    }

    if (state.irregular.isEmpty) {
      return const Center(
        child: Text(
          'No students are on irregular standing.',
          key: ValueKey('irregular_empty'),
          style: TextStyle(fontSize: 13, color: AppColors.textSecondary),
        ),
      );
    }

    if (state.visibleIrregular.isEmpty) {
      return const Center(
        child: Text(
          'No irregular students match this filter.',
          style: TextStyle(fontSize: 13, color: AppColors.textSecondary),
        ),
      );
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(32, 0, 32, 24),
      children: [
        if (state.ready.isNotEmpty) ...[
          _sectionLabel('Ready to be regular', state.ready.length),
          const SizedBox(height: 8),
          ...state.ready.map((s) => _irregularRow(state, s)),
          const SizedBox(height: 20),
        ],
        if (state.stillShort.isNotEmpty) ...[
          _sectionLabel('Still earning back units', state.stillShort.length),
          const SizedBox(height: 8),
          ...state.stillShort.map((s) => _irregularRow(state, s)),
        ],
      ],
    );
  }

  Widget _sectionLabel(String text, int count) {
    return Text(
      '$text ($count)',
      style: const TextStyle(
        fontSize: 13,
        fontWeight: FontWeight.w700,
        color: AppColors.textPrimary,
      ),
    );
  }

  Widget _irregularRow(StudentsState state, IrregularStudentModel s) {
    final since = s.irregularSince;
    final canOpen = state.selectedTerm != null;
    return Container(
      key: ValueKey('irregular_row_${s.userId}'),
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.border),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: canOpen ? () => _openStudent(state, s.asSearchResult()) : null,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      s.studentName,
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      [
                        if (s.programCode != null && s.programCode!.isNotEmpty)
                          s.programCode!,
                        if (s.yearLevel != null) 'Year ${s.yearLevel}',
                        if (s.lrn != null && s.lrn!.isNotEmpty) 'LRN ${s.lrn}',
                        if (since != null)
                          'Irregular since ${DateFormat('MMM d, yyyy').format(since.toLocal())}',
                      ].join(' · '),
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Text(
                s.progressLabel,
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textPrimary,
                ),
              ),
              const SizedBox(width: 12),
              if (s.readyToBeRegular)
                StatusBadge.success(label: 'Ready')
              else
                StatusBadge.neutral(label: 'In progress'),
              const SizedBox(width: 12),
              OutlinedButton(
                onPressed:
                    canOpen ? () => _openStudent(state, s.asSearchResult()) : null,
                child: const Text('Open'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
