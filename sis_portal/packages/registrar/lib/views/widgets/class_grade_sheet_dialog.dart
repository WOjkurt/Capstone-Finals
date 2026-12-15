import 'package:flutter/material.dart';

import '../../models/report_models.dart';
import '../../theme/app_theme.dart';
import 'table_style.dart';

/// One class's grade sheet, read before it is verified.
///
/// Verifying is a second pair of eyes on somebody's encoding, so the eyes need the marks in
/// front of them. The sheet arrives with the Grade sheets list already, so this asks the server
/// for nothing. Returns true when the Registrar pressed Verify here.
class ClassGradeSheetDialog extends StatelessWidget {
  final GradeSheet sheet;

  const ClassGradeSheetDialog({super.key, required this.sheet});

  static Future<bool> show(BuildContext context, GradeSheet sheet) async =>
      await showDialog<bool>(context: context, builder: (_) => ClassGradeSheetDialog(sheet: sheet)) ?? false;

  static String _mark(double? g) =>
      g == null ? '—' : g.toStringAsFixed(g * 10 == (g * 10).roundToDouble() ? 1 : 2);

  @override
  Widget build(BuildContext context) {
    final s = sheet;
    final rows = [...s.students]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    final canVerify = !s.isVerified && !s.encodedByCaller;
    final teacher = s.teacherName?.isNotEmpty == true ? s.teacherName! : 'No teacher';

    return Dialog(
      key: ValueKey('grade_sheet_dialog_${s.classId}'),
      insetPadding: const EdgeInsets.all(24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 820, maxHeight: 720),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 20, 12, 8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${s.subjectCode} — ${s.subjectTitle}',
                          style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: AppColors.textPrimary),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '${s.className} · $teacher · ${s.termLabel}',
                          style: const TextStyle(fontSize: 13, color: AppColors.textSecondary),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '${rows.length} students · ${s.passed} passed · ${s.failed} failed · ${s.noFinalYet} no final yet',
                          style: const TextStyle(fontSize: 13, color: AppColors.textSecondary),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close',
                    icon: const Icon(Icons.close_rounded),
                    onPressed: () => Navigator.of(context).pop(false),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Flexible(
              child: rows.isEmpty
                  ? const Padding(
                      padding: EdgeInsets.all(32),
                      child: Text(
                        'No students are enrolled in this class.',
                        key: ValueKey('grade_sheet_empty'),
                        textAlign: TextAlign.center,
                        style: TextStyle(color: AppColors.textMuted),
                      ),
                    )
                  : SingleChildScrollView(
                      child: FittedTable(
                        minWidth: 560,
                        builder: (context) => DataTable(
                          horizontalMargin: TableStyle.horizontalMargin,
                          columnSpacing: TableStyle.columnSpacing,
                          headingRowColor: WidgetStateProperty.all(AppColors.borderSubtle),
                          columns: const [
                            DataColumn(label: Text('#'), numeric: true),
                            DataColumn(label: Text('Student ID')),
                            DataColumn(columnWidth: IntrinsicColumnWidth(flex: 1), label: Text('Name')),
                            DataColumn(label: Text('Midterm'), numeric: true),
                            DataColumn(label: Text('Final'), numeric: true),
                            DataColumn(label: Text('Remarks')),
                          ],
                          rows: [
                            for (var i = 0; i < rows.length; i++)
                              DataRow(cells: [
                                DataCell(Text('${i + 1}')),
                                DataCell(Text(rows[i].studentId ?? '—')),
                                DataCell(Text(rows[i].name)),
                                DataCell(Text(_mark(rows[i].midtermGrade))),
                                DataCell(Text(_mark(rows[i].finalGrade),
                                    style: const TextStyle(fontWeight: FontWeight.w600))),
                                DataCell(Text(
                                  rows[i].finalGrade == null ? 'No final yet' : rows[i].remarksLabel,
                                  style: TextStyle(
                                    color: switch (rows[i].remarks) {
                                      1 => AppColors.accentGreenDark,
                                      2 => AppColors.error,
                                      _ => AppColors.warning,
                                    },
                                  ),
                                )),
                              ]),
                          ],
                        ),
                      ),
                    ),
            ),
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 12, 24, 16),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  if (s.encodedByCaller && !s.isVerified)
                    const Expanded(
                      child: Text(
                        'You entered or corrected these marks, so somebody else has to verify this sheet.',
                        style: TextStyle(fontSize: 12, color: AppColors.textMuted),
                      ),
                    ),
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(false),
                    child: const Text('Close'),
                  ),
                  if (canVerify) ...[
                    const SizedBox(width: 8),
                    ElevatedButton.icon(
                      key: ValueKey('grade_sheet_dialog_verify_${s.classId}'),
                      onPressed: () => Navigator.of(context).pop(true),
                      icon: const Icon(Icons.check_rounded, size: 16),
                      label: const Text('Verify'),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
