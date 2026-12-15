import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../../blocs/faculty_bloc.dart';
import '../../models/class_models.dart';
import '../../theme/app_theme.dart';
import 'assign_teacher_dialog.dart';
import 'class_schedule_dialog.dart';
import 'status_badge.dart';
import 'ui.dart';

/// Opens the assign-teacher dialog for [classItem]; the choice goes to the [FacultyBloc].
void openAssignTeacher(BuildContext context, ClassModel classItem) {
  final bloc = context.read<FacultyBloc>();
  showDialog(
    context: context,
    builder: (_) => AssignTeacherDialog(
      classItem: classItem,
      onAssign: (teacherUserId) => bloc.add(FacultyAssignRequested(
        classId: classItem.classId,
        teacherUserId: teacherUserId,
      )),
    ),
  );
}

Future<void> openClassSchedule(BuildContext context, ClassModel classItem) async {
  final bloc = context.read<FacultyBloc>();
  final changed = await ClassScheduleDialog.show(context, classItem);
  if (changed == true) bloc.add(FacultyRefreshRequested());
}

/// One class, as both faculty tabs show it: subject, Minor/Major, section, program, schedule,
/// who teaches it, and the Schedule and Assign/Change buttons.
class ClassTile extends StatelessWidget {
  final ClassModel classItem;
  final String programCode;
  final bool busy;

  /// Inside a teacher's card the teacher is already named, so the line saying who teaches
  /// it is left out.
  final bool showTeacher;

  const ClassTile({
    super.key,
    required this.classItem,
    required this.programCode,
    required this.busy,
    this.showTeacher = true,
  });

  @override
  Widget build(BuildContext context) {
    final c = classItem;
    final hasTeacher = c.userId != null && c.userId!.isNotEmpty;
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Flexible(
                    child: Text(
                      '${c.subjectCode ?? ''}  ${c.titleWithCurriculum()}',
                      style: AppText.rowTitle,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(width: Space.sm),
                  c.isMinor
                      ? StatusBadge.info(label: 'Minor')
                      : StatusBadge.neutral(label: 'Major'),
                ],
              ),
              const SizedBox(height: Space.xs),
              Text(
                detailsLine([c.className, programCode, c.scheduleSummary]),
                style: AppText.meta,
                overflow: TextOverflow.ellipsis,
              ),
              if (showTeacher) ...[
                const SizedBox(height: Space.xs),
                Text(
                  hasTeacher ? (c.teacherName ?? 'Assigned') : 'No teacher yet',
                  style: hasTeacher
                      ? AppText.metaStrong
                      : AppText.metaStrong.copyWith(color: AppColors.error),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(width: Space.md),
        TextButton.icon(
          onPressed: busy ? null : () => openClassSchedule(context, c),
          icon: const Icon(Icons.schedule_rounded, size: 18),
          label: const Text('Schedule'),
        ),
        const SizedBox(width: Space.sm),
        SizedBox(
          width: 140,
          child: hasTeacher
              ? OutlinedButton(
                  onPressed: busy ? null : () => openAssignTeacher(context, c),
                  child: const Text('Change'),
                )
              : FilledButton(
                  onPressed: busy ? null : () => openAssignTeacher(context, c),
                  child: const Text('Assign teacher'),
                ),
        ),
      ],
    );
  }
}
