import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../blocs/faculty_bloc.dart';
import '../theme/app_theme.dart';
import 'widgets/class_tile.dart';
import 'widgets/page_header.dart';
import 'widgets/status_badge.dart';
import 'widgets/ui.dart';

/// The teachers and Program Heads, each with the classes they hold this term.
class TeachingStaffView extends StatefulWidget {
  const TeachingStaffView({super.key});

  @override
  State<TeachingStaffView> createState() => _TeachingStaffViewState();
}

class _TeachingStaffViewState extends State<TeachingStaffView> {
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

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<FacultyBloc, FacultyState>(
      builder: (context, state) {
        final bloc = context.read<FacultyBloc>();
        final staff = state.staff;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            PageHeader(
              title: 'Teaching staff',
              onRefresh: () => bloc.add(FacultyStarted()),
            ),
            FilterBar(children: [
              TermPicker(
                terms: state.terms,
                selectedTermId: state.selectedTermId,
                onChanged: (id) => bloc.add(FacultyTermSelected(id)),
              ),
              SearchBox(
                key: const ValueKey('faculty_search_field'),
                controller: _searchCtrl,
                hint: 'Name, email or subject taught',
                onChanged: (v) => bloc.add(StaffFiltered(query: v)),
              ),
              FilterDropdown<int?>(
                key: const ValueKey('faculty_program_dropdown'),
                label: 'Program',
                width: 160,
                value: state.staffProgramId,
                options: [
                  (null, 'All programs'),
                  for (final p in state.programs) (p.programId, p.programCode),
                ],
                onChanged: (v) =>
                    bloc.add(StaffFiltered(programId: v, clearProgram: v == null)),
              ),
              FilterDropdown<StaffRole>(
                key: const ValueKey('staff_role_filter'),
                label: 'Role',
                width: 160,
                value: state.staffRole,
                options: const [
                  (StaffRole.all, 'All roles'),
                  (StaffRole.teacher, 'Teachers'),
                  (StaffRole.programHead, 'Program Heads'),
                ],
                onChanged: (v) => bloc.add(StaffFiltered(role: v)),
              ),
              FilterDropdown<StaffLoad>(
                key: const ValueKey('staff_load_filter'),
                label: 'This term',
                width: 170,
                value: state.staffLoad,
                options: const [
                  (StaffLoad.all, 'Everyone'),
                  (StaffLoad.teaching, 'Teaching'),
                  (StaffLoad.free, 'No classes'),
                ],
                onChanged: (v) => bloc.add(StaffFiltered(load: v)),
              ),
              if (!state.isLoading)
                CountLabel('${staff.length} ${staff.length == 1 ? 'person' : 'people'}'),
            ]),
            if (state.isAssigning) const LinearProgressIndicator(),
            if (state.errorMessage != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(Space.page, 0, Space.page, Space.md),
                child: Text(state.errorMessage!,
                    style: AppText.meta.copyWith(color: AppColors.error)),
              ),
            Expanded(child: _list(state, staff)),
          ],
        );
      },
    );
  }

  Widget _list(FacultyState state, List<FacultyMember> staff) {
    if (state.isLoading) return const Center(child: CircularProgressIndicator());
    // Nothing to show because it could not be loaded; the reason is above.
    if (state.errorMessage != null && state.teachers.isEmpty) return const SizedBox.shrink();
    if (staff.isEmpty) {
      return EmptyState(
        icon: Icons.groups_outlined,
        message: state.teachers.isEmpty
            ? 'No teachers found.'
            : 'No one matches these filters.',
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(Space.page, 0, Space.page, Space.xl),
      itemCount: staff.length,
      separatorBuilder: (_, _) => const SizedBox(height: Space.sm),
      itemBuilder: (_, i) => _member(state, staff[i]),
    );
  }

  Widget _member(FacultyState state, FacultyMember m) {
    final t = m.teacher;
    final count = m.classes.length;
    return AppCard(
      key: ValueKey('staff_row_${t.userId}'),
      padding: EdgeInsets.zero,
      child: Theme(
        // ExpansionTile draws its own dividers when open; the card's border is enough.
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          tilePadding: const EdgeInsets.symmetric(horizontal: Space.lg, vertical: Space.xs),
          childrenPadding: const EdgeInsets.fromLTRB(Space.lg, 0, Space.lg, Space.md),
          title: Row(
            children: [
              Flexible(
                child: Text(
                  t.fullName.isNotEmpty ? t.fullName : t.email,
                  style: AppText.rowTitle,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (t.role == 4) ...[
                const SizedBox(width: Space.sm),
                StatusBadge.info(label: 'Program Head'),
              ],
            ],
          ),
          subtitle: Padding(
            padding: const EdgeInsets.only(top: Space.xs),
            child: Text(
              detailsLine([state.programCodeFor(t.programId), t.email]),
              style: AppText.meta,
            ),
          ),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              count == 0
                  ? StatusBadge.neutral(label: 'No classes')
                  : StatusBadge.success(label: '$count class${count == 1 ? '' : 'es'}'),
              const SizedBox(width: Space.sm),
              const Icon(Icons.expand_more_rounded, color: AppColors.textSecondary),
            ],
          ),
          children: [
            if (m.classes.isEmpty)
              const Align(
                alignment: Alignment.centerLeft,
                child: Text('No classes this term.', style: AppText.meta),
              )
            else
              for (var i = 0; i < m.classes.length; i++) ...[
                if (i > 0) const Divider(height: Space.lg, color: AppColors.borderSubtle),
                ClassTile(
                  classItem: m.classes[i],
                  programCode: state.programCodeFor(m.classes[i].programId),
                  busy: state.isAssigning,
                  showTeacher: false,
                ),
              ],
          ],
        ),
      ),
    );
  }
}
