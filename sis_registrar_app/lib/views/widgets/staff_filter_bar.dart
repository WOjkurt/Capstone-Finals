import 'package:flutter/material.dart';
import '../../models/setup_models.dart';
import '../../models/staff_model.dart';

/// What the Staff Management list is narrowed to: role, whether the account is active, which
/// academic program, and regular or part-time.
///
/// `null` means "Any" for every field, which is also the starting state. Nothing is hidden by
/// default -- disabled accounts have always shown in this list, and quietly dropping them the
/// day filters arrive would look like accounts had been deleted.
class StaffFilters {
  final int? role;
  final bool? isActive;
  final int? programId;
  final bool? isRegular;

  const StaffFilters({this.role, this.isActive, this.programId, this.isRegular});

  int get count => [role, isActive, programId, isRegular].where((f) => f != null).length;

  bool get isEmpty => count == 0;

  /// Each field needs its own `clear` flag: passing `null` cannot mean "set this back to Any"
  /// when `null` is also "leave it alone".
  StaffFilters copyWith({
    int? role,
    bool? isActive,
    int? programId,
    bool? isRegular,
    bool clearRole = false,
    bool clearIsActive = false,
    bool clearProgramId = false,
    bool clearIsRegular = false,
  }) =>
      StaffFilters(
        role: clearRole ? null : (role ?? this.role),
        isActive: clearIsActive ? null : (isActive ?? this.isActive),
        programId: clearProgramId ? null : (programId ?? this.programId),
        isRegular: clearIsRegular ? null : (isRegular ?? this.isRegular),
      );

  /// Whether one staff row survives these filters. Program is only asked of roles that have
  /// one -- a Registrar, College Head or Accounting account has no program, so filtering by
  /// program is what excludes them, not a null-vs-value accident.
  bool matches(StaffModel s) {
    if (role != null && s.role != role) return false;
    if (isActive != null && s.isActive != isActive) return false;
    if (isRegular != null && s.isRegular != isRegular) return false;
    if (programId != null && s.programId != programId) return false;
    return true;
  }
}

/// The filter row above the staff list. Collapsed until opened, like the Enrollment list's own
/// filters, and the count beside "Filters" is there so a narrowed list can never be mistaken
/// for the whole list.
class StaffFilterBar extends StatefulWidget {
  final StaffFilters filters;
  final List<AcademicProgramModel> programs;
  final ValueChanged<StaffFilters> onChanged;

  const StaffFilterBar({
    super.key,
    required this.filters,
    required this.programs,
    required this.onChanged,
  });

  @override
  State<StaffFilterBar> createState() => _StaffFilterBarState();
}

class _StaffFilterBarState extends State<StaffFilterBar> {
  bool _open = false;

  static const _labelStyle =
      TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Color(0xFF64748B));

  static const _dense = InputDecoration(
    isDense: true,
    contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 10),
    border: OutlineInputBorder(),
  );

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
        style: const TextStyle(fontSize: 13, color: Color(0xFF0F172A)),
        items: [
          const DropdownMenuItem(value: null, child: Text('Any', style: TextStyle(fontSize: 13))),
          ...items,
        ],
        onChanged: onChanged,
      );

  @override
  Widget build(BuildContext context) {
    final f = widget.filters;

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
              InkWell(
                key: const ValueKey('staff_filters_toggle'),
                onTap: () => setState(() => _open = !_open),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    children: [
                      Icon(_open ? Icons.expand_less : Icons.tune, size: 18,
                          color: const Color(0xFF475569)),
                      const SizedBox(width: 6),
                      const Text('Filters',
                          style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: Color(0xFF334155))),
                      if (f.count > 0) ...[
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                          decoration: BoxDecoration(
                            color: const Color(0xFFDBEAFE),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text('${f.count}',
                              style: const TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: Color(0xFF1E40AF))),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              const Spacer(),
              if (f.count > 0)
                TextButton.icon(
                  key: const ValueKey('staff_filters_clear'),
                  onPressed: () => widget.onChanged(const StaffFilters()),
                  icon: const Icon(Icons.close, size: 15),
                  label: const Text('Clear filters', style: TextStyle(fontSize: 12)),
                ),
            ],
          ),
          if (_open) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                _field(
                  'Role',
                  _dropdown<int>(
                    'staff_filter_role',
                    f.role,
                    const [
                      DropdownMenuItem(value: 1, child: Text('Admin', style: TextStyle(fontSize: 13))),
                      DropdownMenuItem(value: 2, child: Text('Registrar', style: TextStyle(fontSize: 13))),
                      DropdownMenuItem(value: 3, child: Text('Teacher', style: TextStyle(fontSize: 13))),
                      DropdownMenuItem(value: 4, child: Text('Program Head', style: TextStyle(fontSize: 13))),
                      DropdownMenuItem(value: 6, child: Text('College Head', style: TextStyle(fontSize: 13))),
                      DropdownMenuItem(value: 7, child: Text('Accounting', style: TextStyle(fontSize: 13))),
                    ],
                    (v) => widget.onChanged(
                        v == null ? f.copyWith(clearRole: true) : f.copyWith(role: v)),
                  ),
                ),
                _field(
                  'Account',
                  _dropdown<bool>(
                    'staff_filter_active',
                    f.isActive,
                    const [
                      DropdownMenuItem(value: true, child: Text('Active', style: TextStyle(fontSize: 13))),
                      DropdownMenuItem(value: false, child: Text('Disabled', style: TextStyle(fontSize: 13))),
                    ],
                    (v) => widget.onChanged(
                        v == null ? f.copyWith(clearIsActive: true) : f.copyWith(isActive: v)),
                  ),
                ),
                _field(
                  'Program',
                  _dropdown<int>(
                    'staff_filter_program',
                    f.programId,
                    widget.programs
                        .map((p) => DropdownMenuItem(
                              value: p.programId,
                              child: Text(p.programCode, style: const TextStyle(fontSize: 13)),
                            ))
                        .toList(),
                    (v) => widget.onChanged(
                        v == null ? f.copyWith(clearProgramId: true) : f.copyWith(programId: v)),
                  ),
                ),
                _field(
                  'Employment',
                  _dropdown<bool>(
                    'staff_filter_regular',
                    f.isRegular,
                    const [
                      DropdownMenuItem(value: true, child: Text('Regular', style: TextStyle(fontSize: 13))),
                      DropdownMenuItem(value: false, child: Text('Part-time', style: TextStyle(fontSize: 13))),
                    ],
                    (v) => widget.onChanged(
                        v == null ? f.copyWith(clearIsRegular: true) : f.copyWith(isRegular: v)),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            const Padding(
              padding: EdgeInsets.only(top: 2),
              child: Text(
                'Filtering by program shows only Teachers and Program Heads — no other role has one.',
                style: TextStyle(fontSize: 11, color: Color(0xFF94A3B8)),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
