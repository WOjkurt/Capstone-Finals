import 'package:flutter/material.dart';
import '../../models/enrollment_models.dart';
import '../../models/setup_models.dart';
import '../../theme/app_theme.dart';

/// The filters above the Enrollment list: school year, semester, grade level, student type,
/// department, paid or not, and the dates a record was confirmed between.
///
/// It starts collapsed. The office opens this page to work through today's enrollments far more
/// often than to hunt for one record, so seven dropdowns across the top would be in the way most
/// of the time. The count beside "Filters" is there so a narrowed list can never be mistaken for
/// the whole list -- that mistake looks exactly like missing records.
class EnrollmentFilterBar extends StatefulWidget {
  final EnrollmentListFilters filters;
  final List<AcademicProgramModel> programs;
  final List<AcademicTermModel> terms;
  final ValueChanged<EnrollmentListFilters> onChanged;

  /// Sits at the right-hand end of the Filters row. The search box goes here: the collapsed row
  /// is a single button with the width of the page beside it, and a band of its own for one
  /// field is a band the office scrolls past.
  final Widget? trailing;

  const EnrollmentFilterBar({
    super.key,
    required this.filters,
    required this.programs,
    required this.terms,
    required this.onChanged,
    this.trailing,
  });

  @override
  State<EnrollmentFilterBar> createState() => _EnrollmentFilterBarState();
}

class _EnrollmentFilterBarState extends State<EnrollmentFilterBar> {
  bool _open = false;

  static const _labelStyle = TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Color(0xFF64748B));

  /// School years the office actually has terms for, newest first, so she cannot pick a year
  /// with nothing in it.
  List<String> get _schoolYears {
    final years = widget.terms.map((t) => t.schoolYear).toSet().toList();
    years.sort((a, b) => b.compareTo(a));
    return years;
  }

  Widget _field(String label, Widget child) => SizedBox(
        width: 190,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label.toUpperCase(), style: _labelStyle),
            const SizedBox(height: 4),
            child,
          ],
        ),
      );

  InputDecoration get _dense => const InputDecoration(
        isDense: true,
        contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 10),
        border: OutlineInputBorder(),
      );

  Widget _dropdown<T>(String key, T? value, List<DropdownMenuItem<T>> items, ValueChanged<T?> onChanged) =>
      DropdownButtonFormField<T>(
        key: ValueKey(key),
        initialValue: value,
        isExpanded: true,
        decoration: _dense,
        style: const TextStyle(fontSize: 13, color: Color(0xFF0F172A)),
        items: [
          const DropdownMenuItem(value: null, child: Text('Any', style: TextStyle(fontSize: 13))),
          ...items,
        ],
        onChanged: onChanged,
      );

  Future<void> _pickDate(bool from) async {
    final current = from ? widget.filters.confirmedFrom : widget.filters.confirmedTo;
    final picked = await showDatePicker(
      context: context,
      initialDate: current ?? DateTime.now(),
      firstDate: DateTime(2020),
      lastDate: DateTime(DateTime.now().year + 2),
    );
    if (picked == null) return;
    widget.onChanged(from
        ? widget.filters.copyWith(confirmedFrom: picked)
        : widget.filters.copyWith(confirmedTo: picked));
  }

  static String _dayText(DateTime? d) =>
      d == null ? 'Any' : '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';

  Widget _dateField(String label, bool from) {
    final value = from ? widget.filters.confirmedFrom : widget.filters.confirmedTo;
    return _field(
      label,
      OutlinedButton(
        key: ValueKey(from ? 'confirmed_from_button' : 'confirmed_to_button'),
        onPressed: () => _pickDate(from),
        style: OutlinedButton.styleFrom(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 14),
          alignment: Alignment.centerLeft,
          side: const BorderSide(color: Color(0xFFCBD5E1)),
          foregroundColor: value == null ? const Color(0xFF64748B) : const Color(0xFF0F172A),
        ),
        child: Row(
          children: [
            const Icon(Icons.event_outlined, size: 16),
            const SizedBox(width: 8),
            Expanded(child: Text(_dayText(value), style: const TextStyle(fontSize: 13))),
            if (value != null)
              InkWell(
                key: ValueKey(from ? 'clear_confirmed_from' : 'clear_confirmed_to'),
                onTap: () => widget.onChanged(from
                    ? widget.filters.copyWith(clearConfirmedFrom: true)
                    : widget.filters.copyWith(clearConfirmedTo: true)),
                child: const Icon(Icons.close, size: 14),
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final f = widget.filters;
    final count = f.count;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 10),
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(bottom: BorderSide(color: Color(0xFFE2E8F0))),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              TextButton.icon(
                key: const ValueKey('toggle_enrollment_filters'),
                onPressed: () => setState(() => _open = !_open),
                icon: Icon(_open ? Icons.expand_less : Icons.tune, size: 18),
                label: Text(count == 0 ? 'Filters' : 'Filters ($count)'),
              ),
              if (count > 0) ...[
                const SizedBox(width: 8),
                TextButton(
                  key: const ValueKey('clear_enrollment_filters'),
                  onPressed: () => widget.onChanged(const EnrollmentListFilters()),
                  child: const Text('Clear filters'),
                ),
                const SizedBox(width: 8),
                // Said plainly, because a narrowed list that looks whole reads as lost records.
                const Text(
                  'Showing a filtered list.',
                  key: ValueKey('enrollment_filters_note'),
                  style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
                ),
              ],
              // Takes the rest of the row and scrolls inside it, so a narrow window moves the
              // chips rather than pushing "Clear filters" off the edge.
              if (widget.trailing != null) ...[
                const SizedBox(width: 12),
                Expanded(child: widget.trailing!),
              ],
            ],
          ),
          if (_open) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                _field(
                  'School year',
                  _dropdown<String>(
                    'filter_school_year',
                    f.schoolYear,
                    [for (final y in _schoolYears) DropdownMenuItem(value: y, child: Text(y, style: const TextStyle(fontSize: 13)))],
                    (v) => widget.onChanged(
                        v == null ? f.copyWith(clearSchoolYear: true) : f.copyWith(schoolYear: v)),
                  ),
                ),
                _field(
                  'Semester',
                  _dropdown<int>(
                    'filter_semester',
                    f.semester,
                    const [
                      DropdownMenuItem(value: 1, child: Text('First', style: TextStyle(fontSize: 13))),
                      DropdownMenuItem(value: 2, child: Text('Second', style: TextStyle(fontSize: 13))),
                      DropdownMenuItem(value: 3, child: Text('Summer', style: TextStyle(fontSize: 13))),
                    ],
                    (v) => widget.onChanged(v == null ? f.copyWith(clearSemester: true) : f.copyWith(semester: v)),
                  ),
                ),
                _field(
                  'Year level',
                  _dropdown<int>(
                    'filter_year_level',
                    f.yearLevel,
                    [
                      for (var y = 1; y <= 4; y++)
                        DropdownMenuItem(value: y, child: Text('Year $y', style: const TextStyle(fontSize: 13)))
                    ],
                    (v) => widget.onChanged(v == null ? f.copyWith(clearYearLevel: true) : f.copyWith(yearLevel: v)),
                  ),
                ),
                _field(
                  'Student type',
                  _dropdown<bool>(
                    'filter_student_type',
                    f.isReturning,
                    const [
                      DropdownMenuItem(value: false, child: Text('New student', style: TextStyle(fontSize: 13))),
                      DropdownMenuItem(value: true, child: Text('Old student', style: TextStyle(fontSize: 13))),
                    ],
                    (v) => widget.onChanged(v == null ? f.copyWith(clearIsReturning: true) : f.copyWith(isReturning: v)),
                  ),
                ),
                _field(
                  'Course',
                  _dropdown<int>(
                    'filter_program',
                    f.programId,
                    [
                      for (final p in widget.programs)
                        DropdownMenuItem(value: p.programId, child: Text(p.programCode, style: const TextStyle(fontSize: 13)))
                    ],
                    (v) => widget.onChanged(v == null ? f.copyWith(clearProgram: true) : f.copyWith(programId: v)),
                  ),
                ),
                _field(
                  'Paid',
                  _dropdown<bool>(
                    'filter_paid',
                    f.hasUnpaidBalance,
                    const [
                      DropdownMenuItem(value: false, child: Text('Paid', style: TextStyle(fontSize: 13))),
                      DropdownMenuItem(value: true, child: Text('Not paid', style: TextStyle(fontSize: 13))),
                    ],
                    (v) => widget.onChanged(v == null ? f.copyWith(clearUnpaid: true) : f.copyWith(hasUnpaidBalance: v)),
                  ),
                ),
                _dateField('Confirmed from', true),
                _dateField('Confirmed to', false),
              ],
            ),
            const SizedBox(height: 6),
            const Text(
              'Paid comes from the Accounting office\'s hold, not from an amount: this system '
              'keeps no money figures.',
              style: TextStyle(fontSize: 11, color: AppColors.textMuted),
            ),
          ],
        ],
      ),
    );
  }
}
