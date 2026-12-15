import 'package:flutter/material.dart';
import '../../models/setup_models.dart';

/// The filters above the Students list: program, year level and standing.
///
/// Narrow on purpose -- it lives in the search panel beside the results, not across the page
/// like the Enrollment list's filter bar, so the fields stack instead of sitting in a row.
///
/// Every one of these is sent to the API rather than applied to the rows already on screen.
/// The search returns at most 20 students, so narrowing what the browser holds would answer
/// "no students" while matches sat beyond the cap -- a filtered list that reads as the whole
/// list, which is the mistake these filters are supposed to prevent, not cause.
class StudentFilterBar extends StatefulWidget {
  final int? programId;
  final int? yearLevel;
  final String? standing;
  final List<AcademicProgramModel> programs;

  /// Called with the new value, or null for "Any".
  final ValueChanged<int?> onProgramChanged;
  final ValueChanged<int?> onYearLevelChanged;
  final ValueChanged<String?> onStandingChanged;
  final VoidCallback onClearAll;

  const StudentFilterBar({
    super.key,
    required this.programId,
    required this.yearLevel,
    required this.standing,
    required this.programs,
    required this.onProgramChanged,
    required this.onYearLevelChanged,
    required this.onStandingChanged,
    required this.onClearAll,
  });

  /// The vocabulary the API accepts. Derived there from the graduated and left dates, never
  /// from `StudentStatus`, which is an untyped int with no written meanings.
  static const standings = ['Studying', 'Graduated', 'Left'];

  @override
  State<StudentFilterBar> createState() => _StudentFilterBarState();
}

class _StudentFilterBarState extends State<StudentFilterBar> {
  bool _open = false;

  int get _count => [widget.programId, widget.yearLevel, widget.standing]
      .where((f) => f != null)
      .length;

  static const _labelStyle =
      TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: Color(0xFF64748B));

  static const _dense = InputDecoration(
    isDense: true,
    contentPadding: EdgeInsets.symmetric(horizontal: 8, vertical: 8),
    border: OutlineInputBorder(),
  );

  Widget _row(String label, Widget child) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label.toUpperCase(), style: _labelStyle),
            const SizedBox(height: 3),
            child,
          ],
        ),
      );

  Widget _dropdown<T>(
    String key,
    T? value,
    List<DropdownMenuItem<T>> items,
    ValueChanged<T?> onChanged,
  ) =>
      DropdownButtonFormField<T>(
        key: ValueKey(key),
        initialValue: value,
        isExpanded: true,
        decoration: _dense,
        style: const TextStyle(fontSize: 12, color: Color(0xFF0F172A)),
        items: [
          const DropdownMenuItem(value: null, child: Text('Any', style: TextStyle(fontSize: 12))),
          ...items,
        ],
        onChanged: onChanged,
      );

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            InkWell(
              key: const ValueKey('student_filters_toggle'),
              onTap: () => setState(() => _open = !_open),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  children: [
                    Icon(_open ? Icons.expand_less : Icons.tune,
                        size: 16, color: const Color(0xFF475569)),
                    const SizedBox(width: 5),
                    const Text('Filters',
                        style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF334155))),
                    if (_count > 0) ...[
                      const SizedBox(width: 5),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                        decoration: BoxDecoration(
                          color: const Color(0xFFDBEAFE),
                          borderRadius: BorderRadius.circular(9),
                        ),
                        child: Text('$_count',
                            style: const TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w700,
                                color: Color(0xFF1E40AF))),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            const Spacer(),
            if (_count > 0)
              TextButton(
                key: const ValueKey('student_filters_clear'),
                onPressed: widget.onClearAll,
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  minimumSize: const Size(0, 30),
                ),
                child: const Text('Clear', style: TextStyle(fontSize: 11)),
              ),
          ],
        ),
        if (_open) ...[
          const SizedBox(height: 6),
          _row(
            'Program',
            _dropdown<int>(
              'student_filter_program',
              widget.programId,
              widget.programs
                  .map((p) => DropdownMenuItem(
                        value: p.programId,
                        child: Text(p.programCode, style: const TextStyle(fontSize: 12)),
                      ))
                  .toList(),
              widget.onProgramChanged,
            ),
          ),
          _row(
            'Year level',
            _dropdown<int>(
              'student_filter_year',
              widget.yearLevel,
              const [
                DropdownMenuItem(value: 1, child: Text('1st year', style: TextStyle(fontSize: 12))),
                DropdownMenuItem(value: 2, child: Text('2nd year', style: TextStyle(fontSize: 12))),
                DropdownMenuItem(value: 3, child: Text('3rd year', style: TextStyle(fontSize: 12))),
                DropdownMenuItem(value: 4, child: Text('4th year', style: TextStyle(fontSize: 12))),
              ],
              widget.onYearLevelChanged,
            ),
          ),
          _row(
            'Standing',
            _dropdown<String>(
              'student_filter_standing',
              widget.standing,
              StudentFilterBar.standings
                  .map((s) => DropdownMenuItem(
                        value: s,
                        child: Text(s, style: const TextStyle(fontSize: 12)),
                      ))
                  .toList(),
              widget.onStandingChanged,
            ),
          ),
          const Padding(
            padding: EdgeInsets.only(bottom: 4),
            child: Text(
              'A student with no year level on file is not in any year.',
              style: TextStyle(fontSize: 10, color: Color(0xFF94A3B8)),
            ),
          ),
        ],
      ],
    );
  }
}
