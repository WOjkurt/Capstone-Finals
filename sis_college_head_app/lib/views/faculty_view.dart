import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../blocs/faculty_bloc.dart';
import '../models/class_models.dart';
import '../theme/app_theme.dart';
import 'widgets/assign_teacher_dialog.dart';
import 'widgets/class_schedule_dialog.dart';
import 'widgets/page_header.dart';
import 'widgets/status_badge.dart';

class FacultyView extends StatefulWidget {
  const FacultyView({super.key});

  @override
  State<FacultyView> createState() => _FacultyViewState();
}

class _FacultyViewState extends State<FacultyView> {
  final _searchCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    context.read<FacultyBloc>().add(FacultyStarted());
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  void _openAssign(ClassModel classItem) {
    final bloc = context.read<FacultyBloc>();
    showDialog(
      context: context,
      builder: (ctx) => AssignTeacherDialog(
        classItem: classItem,
        onAssign: (teacherUserId) => bloc.add(FacultyAssignRequested(
          classId: classItem.classId,
          teacherUserId: teacherUserId,
        )),
      ),
    );
  }

  Future<void> _openSchedule(ClassModel classItem) async {
    final bloc = context.read<FacultyBloc>();
    final changed = await ClassScheduleDialog.show(context, classItem);
    if (changed == true) bloc.add(FacultyRefreshRequested());
  }

  Widget _scheduleButton(FacultyState state, ClassModel c) {
    return TextButton.icon(
      onPressed: state.isAssigning ? null : () => _openSchedule(c),
      icon: const Icon(Icons.schedule_rounded, size: 16),
      label: const Text('Schedule'),
    );
  }

  @override
  Widget build(BuildContext context) {
    return BlocConsumer<FacultyBloc, FacultyState>(
      listenWhen: (prev, curr) =>
          curr.successMessage != null && curr.successMessage != prev.successMessage,
      listener: (context, state) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(state.successMessage!), backgroundColor: AppColors.success),
        );
      },
      builder: (context, state) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            PageHeader(
              title: 'Faculty',
              subtitle:
                  'Assign teachers to minor subjects, and to majors as a backup, across all programs.',
              onRefresh: () => context.read<FacultyBloc>().add(FacultyRefreshRequested()),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(32, 20, 32, 16),
              child: Wrap(
                spacing: 12,
                runSpacing: 12,
                children: [
                  SizedBox(width: 300, child: _buildTermDropdown(state)),
                  SizedBox(width: 220, child: _buildProgramDropdown(state)),
                  SizedBox(width: 180, child: _buildSubjectKindDropdown(state)),
                  SizedBox(width: 220, child: _buildAssignmentDropdown(state)),
                  SizedBox(width: 300, child: _buildSearchField(state)),
                ],
              ),
            ),
            if (state.isAssigning) const LinearProgressIndicator(),
            if (state.errorMessage != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(32, 0, 32, 12),
                child: Text(state.errorMessage!,
                    style: const TextStyle(color: AppColors.error)),
              ),
            Expanded(
              child: state.isLoading
                  ? const Center(child: CircularProgressIndicator())
                  : _buildContent(state),
            ),
          ],
        );
      },
    );
  }

  Widget _buildTermDropdown(FacultyState state) {
    return DropdownButtonFormField<String>(
      key: ValueKey('faculty_term_${state.selectedTermId}'),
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
        if (v != null) context.read<FacultyBloc>().add(FacultyTermSelected(v));
      },
    );
  }

  Widget _buildProgramDropdown(FacultyState state) {
    return DropdownButtonFormField<int?>(
      key: const ValueKey('faculty_program_dropdown'),
      initialValue: state.selectedProgramId,
      isExpanded: true,
      decoration: const InputDecoration(
        labelText: 'Program',
        isDense: true,
        border: OutlineInputBorder(),
      ),
      items: [
        const DropdownMenuItem<int?>(value: null, child: Text('All programs')),
        ...state.programs.map((p) => DropdownMenuItem<int?>(
              value: p.programId,
              child: Text(p.programCode, overflow: TextOverflow.ellipsis),
            )),
      ],
      onChanged: (v) =>
          context.read<FacultyBloc>().add(FacultyProgramSelected(v)),
    );
  }

  Widget _buildSearchField(FacultyState state) {
    return TextField(
      key: const ValueKey('faculty_search_field'),
      controller: _searchCtrl,
      onChanged: (v) => context.read<FacultyBloc>().add(FacultySearchChanged(v)),
      decoration: InputDecoration(
        labelText: 'Teacher, subject or section',
        prefixIcon: const Icon(Icons.search_rounded),
        isDense: true,
        border: const OutlineInputBorder(),
        suffixIcon: state.hasQuery
            ? IconButton(
                key: const ValueKey('faculty_search_clear'),
                tooltip: 'Clear',
                icon: const Icon(Icons.close_rounded, size: 18),
                onPressed: () {
                  _searchCtrl.clear();
                  context.read<FacultyBloc>().add(FacultySearchChanged(''));
                },
              )
            : null,
      ),
    );
  }

  Widget _buildSubjectKindDropdown(FacultyState state) {
    return DropdownButtonFormField<FacultySubjectKind>(
      key: const ValueKey('faculty_subject_kind_dropdown'),
      initialValue: state.subjectKind,
      isExpanded: true,
      decoration: const InputDecoration(
        labelText: 'Subject',
        isDense: true,
        border: OutlineInputBorder(),
      ),
      items: const [
        DropdownMenuItem(
            value: FacultySubjectKind.all, child: Text('All subjects')),
        DropdownMenuItem(
            value: FacultySubjectKind.minor, child: Text('Minors only')),
        DropdownMenuItem(
            value: FacultySubjectKind.major, child: Text('Majors only')),
      ],
      onChanged: (v) {
        if (v != null) {
          context.read<FacultyBloc>().add(FacultySubjectKindSelected(v));
        }
      },
    );
  }

  Widget _buildAssignmentDropdown(FacultyState state) {
    return DropdownButtonFormField<FacultyAssignment>(
      key: const ValueKey('faculty_assignment_dropdown'),
      initialValue: state.assignment,
      isExpanded: true,
      decoration: const InputDecoration(
        labelText: 'Teacher',
        isDense: true,
        border: OutlineInputBorder(),
      ),
      items: const [
        DropdownMenuItem(
            value: FacultyAssignment.all, child: Text('All classes')),
        DropdownMenuItem(
            value: FacultyAssignment.unassigned,
            child: Text('Without a teacher')),
        DropdownMenuItem(
            value: FacultyAssignment.assigned, child: Text('With a teacher')),
      ],
      onChanged: (v) {
        if (v != null) {
          context.read<FacultyBloc>().add(FacultyAssignmentSelected(v));
        }
      },
    );
  }

  Widget _buildContent(FacultyState state) {
    final unassigned = state.unassignedClasses;
    final faculty = state.faculty;

    return ListView(
      padding: const EdgeInsets.fromLTRB(32, 0, 32, 32),
      children: [
        if (state.showsUnassigned) ...[
        _sectionTitle('Classes without a teacher (${unassigned.length})'),
        if (unassigned.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Text(
                state.hasQuery
                    ? 'No class without a teacher matches "${state.query.trim()}".'
                    : 'Every class in this view has a teacher.',
                style: const TextStyle(color: AppColors.textSecondary)),
          )
        else
          ...unassigned.map((c) => Card(
                margin: const EdgeInsets.only(bottom: 8),
                child: ListTile(
                  title: _classTitle(c),
                  subtitle: Text(
                      '${c.className} · ${state.programCodeFor(c.programId)} · ${c.scheduleSummary}'),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _scheduleButton(state, c),
                      const SizedBox(width: 8),
                      FilledButton(
                        onPressed: state.isAssigning ? null : () => _openAssign(c),
                        child: const Text('Assign teacher'),
                      ),
                    ],
                  ),
                ),
              )),
        const SizedBox(height: 24),
        ],
        if (state.showsFaculty) ...[
        _sectionTitle('Teachers (${faculty.length})'),
        if (faculty.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Text(
                state.hasQuery
                    ? 'No teacher matches "${state.query.trim()}".'
                    : 'No teachers found.',
                style: const TextStyle(color: AppColors.textSecondary)),
          )
        else
          ...faculty.map((f) => Card(
                margin: const EdgeInsets.only(bottom: 8),
                child: ExpansionTile(
                  title: Text(
                      f.teacher.fullName.isNotEmpty ? f.teacher.fullName : f.teacher.email,
                      style: const TextStyle(fontWeight: FontWeight.w600)),
                  subtitle: Text(
                      '${state.programCodeFor(f.teacher.programId)} · ${f.classes.length} class(es) this term'),
                  children: f.classes.isEmpty
                      ? const [
                          ListTile(
                            dense: true,
                            title: Text('No classes this term.',
                                style: TextStyle(color: AppColors.textSecondary)),
                          ),
                        ]
                      : f.classes
                          .map((c) => ListTile(
                                dense: true,
                                title: _classTitle(c),
                                subtitle: Text(
                                    '${c.className} · ${state.programCodeFor(c.programId)} · ${c.scheduleSummary}'),
                                trailing: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    _scheduleButton(state, c),
                                    const SizedBox(width: 8),
                                    OutlinedButton(
                                      onPressed: state.isAssigning
                                          ? null
                                          : () => _openAssign(c),
                                      child: const Text('Change'),
                                    ),
                                  ],
                                ),
                              ))
                          .toList(),
                ),
              )),
        ],
      ],
    );
  }

  Widget _sectionTitle(String text) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(text,
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
    );
  }

  Widget _classTitle(ClassModel c) {
    return Row(
      children: [
        Flexible(
          child: Text('${c.subjectCode ?? ''} - ${c.titleWithCurriculum()}',
              style: const TextStyle(fontWeight: FontWeight.w600),
              overflow: TextOverflow.ellipsis),
        ),
        const SizedBox(width: 8),
        c.isMinor
            ? StatusBadge.info(label: 'Minor')
            : StatusBadge.neutral(label: 'Major'),
      ],
    );
  }
}
