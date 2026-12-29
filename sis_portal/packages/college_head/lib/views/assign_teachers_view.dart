import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../blocs/faculty_bloc.dart';
import '../models/class_models.dart';
import '../theme/app_theme.dart';
import 'widgets/class_tile.dart';
import 'widgets/page_header.dart';
import 'widgets/ui.dart';

/// Every class in the term, to give each one a teacher. Classes still without one come first.
class AssignTeachersView extends StatefulWidget {
  const AssignTeachersView({super.key});

  @override
  State<AssignTeachersView> createState() => _AssignTeachersViewState();
}

class _AssignTeachersViewState extends State<AssignTeachersView> {
  final _searchCtrl = TextEditingController();

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<FacultyBloc, FacultyState>(
      builder: (context, state) {
        final bloc = context.read<FacultyBloc>();
        final classes = state.visibleClasses;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            PageHeader(
              title: 'Assign teachers',
              onRefresh: () => bloc.add(FacultyRefreshRequested()),
            ),
            FilterBar(children: [
              TermPicker(
                terms: state.terms,
                selectedTermId: state.selectedTermId,
                onChanged: (id) => bloc.add(FacultyTermSelected(id)),
              ),
              SearchBox(
                key: const ValueKey('class_search_field'),
                controller: _searchCtrl,
                hint: 'Subject, section or teacher',
                onChanged: (v) => bloc.add(ClassesFiltered(query: v)),
              ),
              FilterDropdown<int?>(
                key: const ValueKey('class_program_filter'),
                label: 'Program',
                width: 160,
                value: state.classProgramId,
                options: [
                  (null, 'All programs'),
                  for (final p in state.programs) (p.programId, p.programCode),
                ],
                onChanged: (v) =>
                    bloc.add(ClassesFiltered(programId: v, clearProgram: v == null)),
              ),
              FilterDropdown<FacultySubjectKind>(
                key: const ValueKey('faculty_subject_kind_dropdown'),
                label: 'Subject',
                width: 150,
                value: state.subjectKind,
                options: const [
                  (FacultySubjectKind.all, 'All subjects'),
                  (FacultySubjectKind.minor, 'Minors'),
                  (FacultySubjectKind.major, 'Majors'),
                ],
                onChanged: (v) => bloc.add(ClassesFiltered(subjectKind: v)),
              ),
              FilterDropdown<FacultyAssignment>(
                key: const ValueKey('faculty_assignment_dropdown'),
                label: 'Teacher',
                width: 180,
                value: state.assignment,
                options: const [
                  (FacultyAssignment.all, 'All classes'),
                  (FacultyAssignment.unassigned, 'Without a teacher'),
                  (FacultyAssignment.assigned, 'With a teacher'),
                ],
                onChanged: (v) => bloc.add(ClassesFiltered(assignment: v)),
              ),
              if (!state.isLoading)
                CountLabel('${classes.length} class${classes.length == 1 ? '' : 'es'}'
                    ' · ${state.unassignedCount} without a teacher'),
            ]),
            if (state.isAssigning) const LinearProgressIndicator(),
            if (state.errorMessage != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(Space.page, 0, Space.page, Space.md),
                child: Text(state.errorMessage!,
                    style: AppText.meta.copyWith(color: AppColors.error)),
              ),
            Expanded(child: _list(state, classes)),
          ],
        );
      },
    );
  }

  Widget _list(FacultyState state, List<ClassModel> classes) {
    if (state.isLoading) return const Center(child: CircularProgressIndicator());
    // Nothing to show because it could not be loaded; the reason is above.
    if (state.errorMessage != null && state.classes.isEmpty) return const SizedBox.shrink();
    if (classes.isEmpty) {
      return EmptyState(
        icon: Icons.class_outlined,
        message: state.classes.isEmpty
            ? 'No classes in this term.'
            : 'No classes match these filters.',
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(Space.page, 0, Space.page, Space.xl),
      itemCount: classes.length,
      separatorBuilder: (_, _) => const SizedBox(height: Space.sm),
      itemBuilder: (_, i) {
        final c = classes[i];
        return AppCard(
          key: ValueKey('class_row_${c.classId}'),
          child: ClassTile(
            classItem: c,
            programCode: state.programCodeFor(c.programId),
            busy: state.isAssigning,
          ),
        );
      },
    );
  }
}
