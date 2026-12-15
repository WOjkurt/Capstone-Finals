import 'package:flutter/material.dart';
import '../injection.dart';
import '../repositories/school_settings_repository.dart';
import '../theme/app_theme.dart';
import '../utils/error_handler.dart';
import '../utils/formatters.dart';
import 'widgets/page_header.dart';

/// The school's grading system: what marks may be recorded, and which of them pass.
///
/// This used to be a number written into the code in three places, so the office could neither
/// see it nor change it. The scale itself (1.0 to 5.0, in tenths, with the quarter steps) is
/// fixed because it is what the marks mean; the passing mark is the part a school decides, so
/// that is the part this page can change.
class GradingSystemView extends StatefulWidget {
  final SchoolSettingsRepository? repository;

  const GradingSystemView({super.key, this.repository});

  @override
  State<GradingSystemView> createState() => _GradingSystemViewState();
}

class _GradingSystemViewState extends State<GradingSystemView> {
  late final SchoolSettingsRepository _repo = widget.repository ?? getIt<SchoolSettingsRepository>();

  GradingSystem? _system;
  String? _error;
  bool _saving = false;

  /// The marks the passing mark may be set to. Whole and quarter steps only: nobody sets a
  /// passing mark of 2.37, and a free text box here invites a typo that re-grades the school.
  static const _choices = [1.0, 1.25, 1.5, 1.75, 2.0, 2.25, 2.5, 2.75, 3.0, 3.25, 3.5, 3.75, 4.0];

  double? _chosen;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final system = await _repo.getGradingSystem();
      if (mounted) {
        setState(() {
          _system = system;
          _chosen = system.passingGrade;
          _error = null;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = e is ApiException ? e.message : e.toString());
    }
  }

  Future<void> _save() async {
    final chosen = _chosen;
    if (chosen == null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        key: const ValueKey('confirm_passing_grade'),
        title: const Text('Change the passing mark?'),
        content: Text(
          'From now on, a final grade of ${chosen.toStringAsFixed(2)} or better will be recorded as Passed.\n\n'
          'Grades already on record keep the Passed or Failed remark they were given. Nothing is '
          're-marked, and no transcript already printed changes meaning.',
          style: const TextStyle(fontSize: 13),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton(
            key: const ValueKey('confirm_passing_grade_button'),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Change it'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    setState(() => _saving = true);
    try {
      final saved = await _repo.saveGradingSystem(passingGrade: chosen);
      if (mounted) {
        setState(() {
          _system = saved;
          _chosen = saved.passingGrade;
        });
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Grading system saved.'),
          backgroundColor: AppColors.success,
        ));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(e is ApiException ? e.message : e.toString()),
          backgroundColor: AppColors.error,
        ));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = _system;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const PageHeader(
          title: 'Grading System',
          subtitle: 'The marks this school records, and which of them pass.',
        ),
        const Divider(height: 1, color: AppColors.border),
        Expanded(
          child: s == null
              ? Center(
                  child: _error == null
                      ? const CircularProgressIndicator()
                      : Text(_error!, style: const TextStyle(color: AppColors.error)),
                )
              : ListView(
                  padding: const EdgeInsets.all(20),
                  children: [
                    _card(
                      key: const ValueKey('grading_scale_card'),
                      title: 'The scale',
                      children: [
                        _line('Marks', '${s.minGrade.toStringAsFixed(1)} to ${s.maxGrade.toStringAsFixed(1)}'),
                        _line('Steps', s.steps),
                        _line('Passing', s.passing),
                        const SizedBox(height: 6),
                        const Text(
                          'The scale is fixed: it is what the marks mean, and every grade on record was '
                          'given on it. Only the passing mark below is the school\'s to set.',
                          style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    _card(
                      key: const ValueKey('passing_grade_card'),
                      title: 'The passing mark',
                      children: [
                        Text(
                          s.isDefault
                              ? 'Using the DBTC standard of ${s.passingGrade.toStringAsFixed(1)}. Nobody has changed it.'
                              : 'Set to ${s.passingGrade.toStringAsFixed(2)}'
                                  '${s.updatedBy != null ? ' by ${s.updatedBy}' : ''}'
                                  '${s.updatedAt != null ? ' on ${formatDate(s.updatedAt!)}' : ''}.',
                          style: const TextStyle(fontSize: 13),
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            SizedBox(
                              width: 220,
                              child: DropdownButtonFormField<double>(
                                key: const ValueKey('passing_grade_field'),
                                initialValue: _choices.contains(_chosen) ? _chosen : null,
                                decoration: const InputDecoration(
                                  labelText: 'Highest mark that passes',
                                  border: OutlineInputBorder(),
                                  isDense: true,
                                ),
                                items: [
                                  for (final c in _choices)
                                    DropdownMenuItem(value: c, child: Text(c.toStringAsFixed(2))),
                                ],
                                onChanged: _saving ? null : (v) => setState(() => _chosen = v),
                              ),
                            ),
                            const SizedBox(width: 12),
                            FilledButton(
                              key: const ValueKey('save_grading_system'),
                              onPressed: _saving || _chosen == null || _chosen == s.passingGrade ? null : _save,
                              child: Text(_saving ? 'Saving…' : 'Save'),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: const Color(0xFFFFFBEB),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: const Color(0xFFFDE68A)),
                          ),
                          child: const Text(
                            'Changing this affects grades recorded from then on. Grades already on record keep '
                            'the Passed or Failed remark they were given, so nothing already printed changes '
                            'meaning — but the school will have marks judged by two different rules, and the '
                            'date above is the line between them.',
                            style: TextStyle(fontSize: 12, color: Color(0xFF92400E)),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
        ),
      ],
    );
  }

  Widget _card({required Key key, required String title, required List<Widget> children}) => Container(
        key: key,
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: AppColors.border),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
            const SizedBox(height: 10),
            ...children,
          ],
        ),
      );

  Widget _line(String label, String value) => Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(width: 90, child: Text(label, style: const TextStyle(fontSize: 13, color: AppColors.textSecondary))),
            Expanded(child: Text(value, style: const TextStyle(fontSize: 13))),
          ],
        ),
      );
}
