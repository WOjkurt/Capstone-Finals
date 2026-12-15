import 'package:flutter/material.dart';
import '../../injection.dart';
import '../../models/class_models.dart';
import '../../models/grading_models.dart';
import '../../repositories/class_repository.dart';
import '../../theme/app_theme.dart';
import '../../utils/error_handler.dart';
import '../../utils/study_load_pdf.dart';
import 'status_badge.dart';
import 'study_load_builder_dialog.dart';

/// View-only study load for one student and term. The College Head can
/// build a new load from here, which is always saved as Pending; only the
/// Registrar can finalize, reject or change a load. For an enrolled subject
/// the College Head can advise a drop or withdrawal, which the Registrar
/// then applies or dismisses.
class StudentLoadDialog extends StatefulWidget {
  final UserSearchResultModel student;
  final String termId;
  final String termLabel;

  const StudentLoadDialog({
    super.key,
    required this.student,
    required this.termId,
    required this.termLabel,
  });

  static Future<void> show(
    BuildContext context, {
    required UserSearchResultModel student,
    required String termId,
    required String termLabel,
  }) {
    return showDialog<void>(
      context: context,
      builder: (ctx) => StudentLoadDialog(
        student: student,
        termId: termId,
        termLabel: termLabel,
      ),
    );
  }

  @override
  State<StudentLoadDialog> createState() => _StudentLoadDialogState();
}

class _StudentLoadDialogState extends State<StudentLoadDialog> {
  List<ClassRosterItemModel> _loads = [];
  Map<String, LoadAdviceModel> _advice = const {};
  String? _advising;
  bool _isLoading = true;
  String? _error;
  bool _isPrinting = false;

  @override
  void initState() {
    super.initState();
    _fetchLoads();
  }

  Future<void> _fetchLoads() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });
    try {
      final repo = getIt<ClassRepository>();
      final loads = await repo.getStudentStudyLoads(widget.student.userId, widget.termId);
      // Advice is extra: if it cannot be read, the load still shows.
      List<LoadAdviceModel> advice = const [];
      if (loads.any((l) => l.isEnrolled)) {
        try {
          advice = await repo.getAdvice(widget.student.userId, widget.termId);
        } catch (_) {}
      }
      if (mounted) {
        setState(() {
          _loads = loads;
          _advice = {for (final a in advice) a.studyLoadId: a};
          _isLoading = false;
        });
      }
    } catch (e, st) {
      if (mounted) {
        setState(() {
          _error = getFriendlyErrorMessage(e, st);
          _isLoading = false;
        });
      }
    }
  }

  /// Advise the Registrar to drop (2) or withdraw (3) an enrolled subject, with a reason.
  Future<void> _advise(ClassRosterItemModel load, int status) async {
    final word = status == 2 ? 'drop' : 'withdraw';
    final reason = await showDialog<String>(
      context: context,
      builder: (_) => _AdviceReasonDialog(title: 'Advise $word: ${load.subjectCode}'),
    );
    if (reason == null || !mounted) return;
    await _run(load.studyLoadId, () => getIt<ClassRepository>().advise(load.studyLoadId, status, reason));
  }

  Future<void> _takeBack(LoadAdviceModel advice) =>
      _run(advice.studyLoadId, () => getIt<ClassRepository>().dismissAdvice(advice.changeId));

  Future<void> _run(String loadId, Future<void> Function() call) async {
    setState(() => _advising = loadId);
    try {
      await call();
      await _fetchLoads();
    } catch (e, st) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(getFriendlyErrorMessage(e, st)),
          backgroundColor: AppColors.error,
        ));
      }
    } finally {
      if (mounted) setState(() => _advising = null);
    }
  }

  /// The right-hand side of an enrolled subject: its advice if there is some, else the menu.
  Widget _trailing(ClassRosterItemModel load) {
    final badge = StatusBadge.forLoadStatus(load.loadStatus);
    if (!load.isEnrolled) return badge;
    if (_advising == load.studyLoadId) {
      return const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2));
    }
    final advice = _advice[load.studyLoadId];
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (advice != null)
          Tooltip(
            message: advice.reason ?? '',
            child: Container(
              key: ValueKey('advice_chip_${load.studyLoadId}'),
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: AppColors.accentAmberLight,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(advice.kind, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
            ),
          )
        else
          badge,
        PopupMenuButton<String>(
          key: ValueKey('advise_menu_${load.studyLoadId}'),
          tooltip: 'Advise',
          icon: const Icon(Icons.more_vert, size: 18),
          onSelected: (v) {
            if (v == 'drop') _advise(load, 2);
            if (v == 'withdraw') _advise(load, 3);
            if (v == 'takeback' && advice != null) _takeBack(advice);
          },
          itemBuilder: (_) => [
            const PopupMenuItem(value: 'drop', child: Text('Advise drop')),
            const PopupMenuItem(value: 'withdraw', child: Text('Advise withdraw')),
            if (advice != null) const PopupMenuItem(value: 'takeback', child: Text('Take back advice')),
          ],
        ),
      ],
    );
  }

  Future<void> _openBuilder() async {
    await StudyLoadBuilderDialog.show(
      context,
      student: widget.student,
      initialTermId: widget.termId,
      initialTermLabel: widget.termLabel,
      // Always Pending in this app, even when an Admin is signed in.
      isCollegeHead: true,
    );
    // Refresh even on partial saves, which close without returning true.
    if (mounted) {
      _fetchLoads();
    }
  }

  /// Prints the Official Enrollment Sheet: three copies (College Head, Registrar, student),
  /// Enrolled subjects only, so it can be printed once the Registrar has finalized the load.
  Future<void> _printOes() async {
    setState(() => _isPrinting = true);
    try {
      final s = widget.student;
      final data = StudyLoadPrintData(
        studentName: s.fullName,
        lrn: s.lrn,
        programCode: s.programCode,
        yearLevel: s.yearLevel,
        termLabel: widget.termLabel,
        loads: _loads,
      );
      final bytes = await buildStudyLoadPdf(data, logo: await loadSchoolLogo());
      final safeName = s.fullName.replaceAll(RegExp(r'[^A-Za-z0-9]+'), '_');
      await printPdf(bytes, 'Enrollment_Sheet_$safeName.pdf');
    } catch (e, st) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text('Could not print: ${getFriendlyErrorMessage(e, st)}'),
          backgroundColor: AppColors.error,
        ));
      }
    } finally {
      if (mounted) setState(() => _isPrinting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.student;
    final details = <String>[
      if (s.programCode != null && s.programCode!.isNotEmpty) s.programCode!,
      if (s.yearLevel != null) 'Year ${s.yearLevel}',
      'LRN: ${(s.lrn != null && s.lrn!.isNotEmpty) ? s.lrn : 'none'}',
    ];
    final pendingCount = _loads.where((l) => l.isPending).length;

    return AlertDialog(
      title: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(s.fullName.isNotEmpty ? s.fullName : s.email,
              style: const TextStyle(fontWeight: FontWeight.w700)),
          const SizedBox(height: 4),
          Text(
            '${details.join(' · ')}\nStudy load for ${widget.termLabel}',
            style: const TextStyle(
                fontSize: 13, color: AppColors.textSecondary, height: 1.4),
          ),
        ],
      ),
      content: SizedBox(
        width: 640,
        child: _buildBody(pendingCount),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Close'),
        ),
        OutlinedButton.icon(
          key: const ValueKey('print_oes_button'),
          onPressed: (_isLoading || _isPrinting || !_loads.any((l) => l.isEnrolled))
              ? null
              : _printOes,
          icon: _isPrinting
              ? const SizedBox(
                  width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2))
              : const Icon(Icons.print_outlined, size: 18),
          label: const Text('Print Enrollment Sheet'),
        ),
        FilledButton.icon(
          key: const ValueKey('build_study_load_button'),
          onPressed: _isLoading ? null : _openBuilder,
          icon: const Icon(Icons.playlist_add_rounded, size: 18),
          label: const Text('Build study load'),
        ),
      ],
    );
  }

  Widget _buildBody(int pendingCount) {
    if (_isLoading) {
      return const SizedBox(
        height: 120,
        child: Center(child: CircularProgressIndicator()),
      );
    }
    if (_error != null) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(_error!, style: const TextStyle(color: AppColors.error)),
          const SizedBox(height: 8),
          TextButton(onPressed: _fetchLoads, child: const Text('Try again')),
        ],
      );
    }
    if (_loads.isEmpty) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 24),
        child: Text(
          'No subjects for this term yet. Use "Build study load" to propose some.',
          style: TextStyle(color: AppColors.textSecondary),
        ),
      );
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (pendingCount > 0)
          Container(
            margin: const EdgeInsets.only(bottom: 12),
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: AppColors.accentAmberLight,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              '$pendingCount subject(s) waiting for Registrar approval.',
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
            ),
          ),
        Flexible(
          child: ListView.separated(
            shrinkWrap: true,
            itemCount: _loads.length,
            separatorBuilder: (_, _) => const Divider(height: 1),
            itemBuilder: (ctx, i) {
              final load = _loads[i];
              return ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: Text('${load.subjectCode} - ${load.subjectTitle}',
                    style: const TextStyle(fontWeight: FontWeight.w600)),
                subtitle: Text([
                  load.className,
                  if (load.teacherName != null && load.teacherName!.isNotEmpty)
                    load.teacherName!,
                  if (load.isForced) 'Forced',
                ].join(' · ')),
                trailing: _trailing(load),
              );
            },
          ),
        ),
      ],
    );
  }
}


/// Asks the College Head why. Owns its text controller so it outlives the closing animation.
class _AdviceReasonDialog extends StatefulWidget {
  final String title;
  const _AdviceReasonDialog({required this.title});

  @override
  State<_AdviceReasonDialog> createState() => _AdviceReasonDialogState();
}

class _AdviceReasonDialogState extends State<_AdviceReasonDialog> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: SizedBox(
        width: 420,
        child: TextField(
          key: const ValueKey('advice_reason_field'),
          controller: _controller,
          autofocus: true,
          maxLines: 3,
          decoration: const InputDecoration(labelText: 'Reason', border: OutlineInputBorder()),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
        FilledButton(
          key: const ValueKey('advice_send_button'),
          onPressed: () {
            if (_controller.text.trim().isEmpty) return;
            Navigator.of(context).pop(_controller.text.trim());
          },
          child: const Text('Send to Registrar'),
        ),
      ],
    );
  }
}
