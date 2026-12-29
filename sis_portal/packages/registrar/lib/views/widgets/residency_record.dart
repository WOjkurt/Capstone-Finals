import 'package:flutter/material.dart';
import '../../injection.dart';
import '../../models/document_models.dart';
import '../../models/grading_models.dart';
import '../../models/record_models.dart';
import '../../repositories/document_repository.dart';
import '../../repositories/grading_repository.dart';
import '../../repositories/student_record_repository.dart';
import '../../theme/app_theme.dart';
import '../../utils/error_handler.dart';
import '../../utils/numbers.dart';
import '../../utils/student_record_pdf.dart';
import '../../utils/study_load_pdf.dart' show loadSchoolLogo, printPdf;
import 'record_table.dart';

/// Prints the residency record and logs it on the student's documents. One function so the
/// Residency page and the Print menu on a student's grades produce the same sheet.
Future<void> printResidencyRecord({
  required String userId,
  required String studentName,
  required List<StudentGradeModel> grades,
  required List<CreditedSubjectModel> credits,
  required RecordStudentInfo info,
}) async {
  final bytes = await buildResidencyPdf(grades, credits: credits, student: info, logo: await loadSchoolLogo());
  await printPdf(bytes, 'Residency_${studentName.replaceAll(RegExp(r'[^A-Za-z0-9]+'), '_')}.pdf');
  await getIt<DocumentRepository>().recordPrinted(userId, documentKind: DocumentKinds.residencySheet);
}

/// Groups a student's subjects by term, oldest first, as the residency record reads.
List<List<StudentGradeModel>> residencyTerms(List<StudentGradeModel> grades) {
  final sorted = [...grades]
    ..sort((a, b) {
      final year = (a.schoolYear ?? '').compareTo(b.schoolYear ?? '');
      if (year != 0) return year;
      final sem = (a.semester ?? 0).compareTo(b.semester ?? 0);
      if (sem != 0) return sem;
      return (a.subjectCode ?? '').compareTo(b.subjectCode ?? '');
    });
  final groups = <String, List<StudentGradeModel>>{};
  for (final g in sorted) {
    groups.putIfAbsent(g.termLabel ?? 'Unknown term', () => []).add(g);
  }
  return groups.values.toList();
}

/// One student's residency record on screen: where they stand, then every term they took at
/// DBTC with the year they were in and the school year, then what was credited from elsewhere.
///
/// The printout has always existed; this is the same record without printing it, because most
/// of the time the Registrar only needs to look.
class ResidencyRecord extends StatefulWidget {
  final String userId;
  final String studentName;
  final String? studentId;
  final String? lrn;
  final int? yearLevel;

  const ResidencyRecord({
    super.key,
    required this.userId,
    required this.studentName,
    this.studentId,
    this.lrn,
    this.yearLevel,
  });

  @override
  State<ResidencyRecord> createState() => _ResidencyRecordState();
}

class _ResidencyRecordState extends State<ResidencyRecord> {
  List<StudentGradeModel>? _grades;
  List<CreditedSubjectModel> _credits = const [];
  StudentEvaluation? _evaluation;
  Standing? _standing;
  String? _error;
  bool _printing = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  /// The grades are the record; the rest only fills in the summary, so each of those failing
  /// leaves its line off rather than taking the page down with it.
  Future<void> _load() async {
    setState(() {
      _grades = null;
      _error = null;
    });
    Future<T?> optional<T>(Future<T> f) async {
      try {
        return await f;
      } catch (_) {
        return null;
      }
    }

    try {
      final records = getIt<StudentRecordRepository>();
      final results = await Future.wait<Object?>([
        getIt<StudentGradeRepository>().getStudentGrades(widget.userId),
        optional(getIt<CreditedSubjectRepository>().getForStudent(widget.userId)),
        optional(records.evaluation(widget.userId)),
        optional(records.standing(widget.userId)),
      ]);
      if (!mounted) return;
      setState(() {
        _grades = results[0] as List<StudentGradeModel>;
        _credits = (results[1] as List<CreditedSubjectModel>?) ?? const [];
        _evaluation = results[2] as StudentEvaluation?;
        _standing = results[3] as Standing?;
      });
    } catch (e) {
      if (mounted) setState(() => _error = getFriendlyErrorMessage(e));
    }
  }

  RecordStudentInfo get _info => RecordStudentInfo(
        name: widget.studentName,
        lrn: widget.lrn ?? _evaluation?.lrn,
        programCode: _evaluation?.programCode,
        programName: _evaluation?.programName,
        yearLevel: widget.yearLevel ?? _evaluation?.yearLevel,
        unitsRequired: _evaluation?.totalUnits,
        unitsEarned: _evaluation?.earnedUnits,
        isRegular: _standing?.isRegular,
      );

  Future<void> _print() async {
    final grades = _grades;
    if (grades == null) return;
    setState(() => _printing = true);
    try {
      await printResidencyRecord(
        userId: widget.userId,
        studentName: widget.studentName,
        grades: grades,
        credits: _credits,
        info: _info,
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not print. ${getFriendlyErrorMessage(e)}'), backgroundColor: AppColors.error),
        );
      }
    } finally {
      if (mounted) setState(() => _printing = false);
    }
  }

  static const _columns = [
    RecordColumn('Course Code', 1.1),
    RecordColumn('Descriptive Title', 3),
    RecordColumn('Credit', .7, center: true),
    RecordColumn('Midterm', .8, center: true),
    RecordColumn('Final Grade', .8, center: true),
    RecordColumn('Remarks', 1.1),
    RecordColumn('Instructor', 1.6),
  ];

  static Color _rowColor(StudentGradeModel g) => g.loadStatus == 2 || g.loadStatus == 3
      ? RecordColors.droppedOrWithdrawn
      : g.isFailed
          ? RecordColors.failed
          : g.isPassed
              ? RecordColors.taken
              : RecordColors.inProgress;

  @override
  Widget build(BuildContext context) {
    if (_error != null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Could not load the record: $_error', style: const TextStyle(color: AppColors.error)),
          TextButton(onPressed: _load, child: const Text('Retry')),
        ],
      );
    }
    final grades = _grades;
    if (grades == null) {
      return const Padding(
        padding: EdgeInsets.all(24),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    final gwa = computeGwa(grades);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _summary(gwa),
        if (grades.isEmpty && _credits.isEmpty)
          const Padding(
            padding: EdgeInsets.only(top: 16),
            child: Text('No subjects on record for this student yet.',
                style: TextStyle(color: AppColors.textSecondary)),
          ),
        for (final term in residencyTerms(grades)) ...[
          Padding(
            padding: const EdgeInsets.only(top: 18, bottom: 6),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    // Every row of a term carries the same year; take one that knows it.
                    residencyTermTitle(term.firstWhere((g) => g.yearLevel != null, orElse: () => term.first)),
                    key: ValueKey('residency_term_${term.first.termLabel}'),
                    style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: AppColors.primary),
                  ),
                ),
                if (computeGwa(term) != null)
                  Text('GWA ${averageText(computeGwa(term)!)}',
                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
              ],
            ),
          ),
          RecordTable(
            columns: _columns,
            rows: [for (final g in term) RecordRow(gradeCells(g), color: _rowColor(g))],
            totals: gradeTotals(term),
          ),
        ],
        if (_credits.isNotEmpty) ...[
          const Padding(
            padding: EdgeInsets.only(top: 18, bottom: 6),
            child: Text('Credited from other schools and cross-enrollment',
                style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: AppColors.accentGreenDark)),
          ),
          RecordTable(
            columns: const [
              RecordColumn('Course Code', 1.1),
              RecordColumn('Descriptive Title', 3),
              RecordColumn('Credit', .7, center: true),
              RecordColumn('Grade', .7, center: true),
              RecordColumn('School', 2),
              RecordColumn('School Year', 1.1),
            ],
            rows: [
              for (final c in _credits)
                RecordRow([
                  c.subjectCode,
                  c.isCrossEnrollment ? '${c.subjectTitle} (cross-enrolled)' : c.subjectTitle,
                  c.isPartial ? '${unitsText(c.creditedUnits)} of ${unitsText(c.units)}' : unitsText(c.creditedUnits),
                  c.grade ?? '',
                  c.sourceSchool,
                  (c.isCrossEnrollment ? c.termLabel : c.schoolYear) ?? '',
                ], color: RecordColors.taken),
            ],
          ),
        ],
      ],
    );
  }

  /// The same facts the old "Residency Status Monitoring" sheet opens with.
  Widget _summary(double? gwa) {
    final info = _info;
    Widget fact(String label, String value, {Key? key}) => SizedBox(
          width: 210,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: const TextStyle(fontSize: 11.5, color: AppColors.textSecondary)),
              const SizedBox(height: 2),
              Text(value,
                  key: key,
                  style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AppColors.textPrimary)),
            ],
          ),
        );
    final program = [info.programCode, info.programName].whereType<String>().where((p) => p.isNotEmpty).join(' - ');
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(widget.studentName,
                    style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: AppColors.textPrimary)),
              ),
              OutlinedButton.icon(
                key: const ValueKey('residency_print'),
                onPressed: _printing ? null : _print,
                icon: const Icon(Icons.print_outlined, size: 18),
                label: Text(_printing ? 'Printing…' : 'Print'),
              ),
            ],
          ),
          if (program.isNotEmpty)
            Text(program, style: const TextStyle(fontSize: 12.5, color: AppColors.textSecondary)),
          const SizedBox(height: 14),
          Wrap(
            spacing: 16,
            runSpacing: 12,
            children: [
              fact('Student ID', widget.studentId?.isNotEmpty == true ? widget.studentId! : '-'),
              fact('Year', info.yearLevel != null ? 'Year ${info.yearLevel}' : '-',
                  key: const ValueKey('residency_year')),
              fact('Status', switch (info.isRegular) { true => 'Regular', false => 'Irregular', null => '-' },
                  key: const ValueKey('residency_status')),
              fact('Total units required', info.unitsRequired != null ? unitsText(info.unitsRequired!) : '-'),
              fact('Total credit earned', info.unitsEarned != null ? unitsText(info.unitsEarned!) : '-'),
              fact('GWA', gwa != null ? averageText(gwa) : '-', key: const ValueKey('residency_gwa')),
            ],
          ),
        ],
      ),
    );
  }
}
