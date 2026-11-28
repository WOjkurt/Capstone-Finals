import 'package:flutter/material.dart';
import '../../injection.dart';
import '../../models/document_models.dart';
import '../../repositories/document_repository.dart';
import '../../models/grading_models.dart';
import '../../models/setup_models.dart';
import '../../repositories/enrollment_repository.dart';
import '../../models/record_models.dart';
import '../../utils/formatters.dart';
import '../../repositories/student_record_repository.dart';
import '../../theme/app_theme.dart';
import '../../utils/certificate_pdf.dart';
import '../../utils/error_handler.dart';
import '../../utils/student_record_pdf.dart';
import '../../utils/study_load_pdf.dart' show loadSchoolLogo, printPdf;
import '../../utils/transcript_pdf.dart';

String _fileName(String prefix, String name) => '${prefix}_${name.replaceAll(RegExp(r'[^A-Za-z0-9]+'), '_')}.pdf';

/// Pick one semester or one subject, then print its grade sheet.
class GradeSheetDialog extends StatefulWidget {
  final List<StudentGradeModel> grades;
  final RecordStudentInfo student;

  const GradeSheetDialog({super.key, required this.grades, required this.student});

  static Future<void> show(BuildContext context, {required List<StudentGradeModel> grades, required RecordStudentInfo student}) =>
      showDialog<void>(context: context, builder: (_) => GradeSheetDialog(grades: grades, student: student));

  @override
  State<GradeSheetDialog> createState() => _GradeSheetDialogState();
}

class _GradeSheetDialogState extends State<GradeSheetDialog> {
  bool _bySubject = false;
  String? _term;
  String? _subject;
  bool _printing = false;

  /// Terms newest first, as on the Grades tab.
  late final List<String> _terms = () {
    final sorted = [...widget.grades]..sort((a, b) {
        final year = (b.schoolYear ?? '').compareTo(a.schoolYear ?? '');
        return year != 0 ? year : (b.semester ?? 0).compareTo(a.semester ?? 0);
      });
    return sorted.map((g) => g.termLabel ?? 'Unknown term').toSet().toList();
  }();

  late final Map<String, String> _subjects = {
    for (final g in [...widget.grades]..sort((a, b) => (a.subjectCode ?? '').compareTo(b.subjectCode ?? '')))
      if (g.subjectCode != null) g.subjectCode!: '${g.subjectCode} — ${g.subjectTitle ?? ''}',
  };

  @override
  void initState() {
    super.initState();
    _term = _terms.firstOrNull;
    _subject = _subjects.keys.firstOrNull;
  }

  Future<void> _print() async {
    final picked = _bySubject
        ? widget.grades.where((g) => g.subjectCode == _subject).toList()
        : widget.grades.where((g) => (g.termLabel ?? 'Unknown term') == _term).toList();
    // A student with no subjects yet still gets a blank sheet.
    if (picked.isEmpty && widget.grades.isNotEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(_bySubject
            ? 'No records for that subject, so there is nothing to print.'
            : 'No subjects in that semester, so there is nothing to print.')),
      );
      return;
    }
    setState(() => _printing = true);
    try {
      final bytes = await buildGradeSheetPdf(
        picked,
        student: widget.student,
        scope: widget.grades.isEmpty
            ? 'No subjects on record yet'
            : _bySubject
                ? 'Subject: ${_subjects[_subject]}'
                : 'Semester: $_term',
        bySubject: _bySubject,
        logo: await loadSchoolLogo(),
      );
      await printPdf(bytes, _fileName('Grade_Sheet', widget.student.name));
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      if (mounted) {
        setState(() => _printing = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not print: $e'), backgroundColor: AppColors.error),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Print grade sheet'),
      content: SizedBox(
        width: 460,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SegmentedButton<bool>(
              key: const ValueKey('grade_sheet_mode'),
              segments: const [
                ButtonSegment(value: false, label: Text('One semester'), icon: Icon(Icons.calendar_month_outlined)),
                ButtonSegment(value: true, label: Text('One subject'), icon: Icon(Icons.menu_book_outlined)),
              ],
              selected: {_bySubject},
              onSelectionChanged: (s) => setState(() => _bySubject = s.first),
            ),
            const SizedBox(height: 16),
            if (_bySubject)
              DropdownButtonFormField<String>(
                key: const ValueKey('grade_sheet_subject'),
                initialValue: _subject,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Subject', border: OutlineInputBorder(), isDense: true),
                items: [
                  for (final e in _subjects.entries)
                    DropdownMenuItem(value: e.key, child: Text(e.value, overflow: TextOverflow.ellipsis)),
                ],
                onChanged: (v) => setState(() => _subject = v),
              )
            else
              DropdownButtonFormField<String>(
                key: const ValueKey('grade_sheet_term'),
                initialValue: _term,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Semester', border: OutlineInputBorder(), isDense: true),
                items: [for (final t in _terms) DropdownMenuItem(value: t, child: Text(t))],
                onChanged: (v) => setState(() => _term = v),
              ),
            const SizedBox(height: 8),
            Text(
              widget.grades.isEmpty
                  ? 'This student has no subjects yet, so the sheet prints blank.'
                  : _bySubject
                      ? 'Lists every time the student took this subject.'
                      : 'Lists the semester\'s subjects, with or without grades, and its GWA.',
              style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
        FilledButton.icon(
          key: const ValueKey('grade_sheet_print'),
          icon: const Icon(Icons.print_outlined, size: 18),
          label: const Text('Print'),
          onPressed: _printing ? null : _print,
        ),
      ],
    );
  }
}

/// Fill in the remarks and signatories, then print the Transcript of Records.
class TranscriptPrintDialog extends StatefulWidget {
  final String userId;
  final String studentName;

  const TranscriptPrintDialog({super.key, required this.userId, required this.studentName});

  static Future<void> show(BuildContext context, {required String userId, required String studentName}) =>
      showDialog<void>(context: context, builder: (_) => TranscriptPrintDialog(userId: userId, studentName: studentName));

  @override
  State<TranscriptPrintDialog> createState() => _TranscriptPrintDialogState();
}

class _TranscriptPrintDialogState extends State<TranscriptPrintDialog> {
  final _remarks = TextEditingController();
  final _preparedBy = TextEditingController();
  final _checkedBy = TextEditingController();
  final _registrar = TextEditingController();
  bool _printing = false;
  String? _error;

  @override
  void dispose() {
    for (final c in [_remarks, _preparedBy, _checkedBy, _registrar]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _print() async {
    setState(() {
      _printing = true;
      _error = null;
    });
    try {
      final transcript = await getIt<StudentRecordRepository>().transcript(widget.userId);
      final bytes = await buildTranscriptPdf(
        transcript,
        options: TranscriptPrintOptions(
          remarks: _remarks.text,
          preparedBy: _preparedBy.text.trim(),
          checkedBy: _checkedBy.text.trim(),
          registrar: _registrar.text.trim(),
        ),
        logo: await loadSchoolLogo(),
      );
      await printPdf(bytes, _fileName('TOR', widget.studentName));
      // The document is in the clerk's hands now, so the log is written after the print and
      // never in front of it: a logging failure must not cost somebody their transcript.
      await getIt<DocumentRepository>().recordPrinted(widget.userId, documentKind: DocumentKinds.transcriptOfRecords);
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      if (mounted) {
        setState(() {
          _printing = false;
          _error = e is ApiException ? e.message : e.toString();
        });
      }
    }
  }

  Widget _field(String key, TextEditingController c, String label, {String? hint, int maxLines = 1}) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: TextField(
          key: ValueKey(key),
          controller: c,
          maxLines: maxLines,
          decoration: InputDecoration(labelText: label, hintText: hint, border: const OutlineInputBorder(), isDense: true),
        ),
      );

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('Transcript of Records — ${widget.studentName}'),
      content: SizedBox(
        width: 480,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Padding(
              padding: EdgeInsets.only(bottom: 14),
              child: Text(
                'The transcript lists every semester and credited subject. Leave a name empty to sign by hand.',
                style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
              ),
            ),
            _field('tor_remarks', _remarks, 'Remarks', hint: 'e.g. For transfer purposes', maxLines: 2),
            _field('tor_prepared_by', _preparedBy, 'Prepared by'),
            _field('tor_checked_by', _checkedBy, 'Checked by'),
            _field('tor_registrar', _registrar, 'Registrar'),
            if (_error != null) Text(_error!, style: const TextStyle(color: AppColors.error, fontSize: 12)),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
        FilledButton.icon(
          key: const ValueKey('tor_print'),
          icon: _printing
              ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
              : const Icon(Icons.print_outlined, size: 18),
          label: const Text('Print'),
          onPressed: _printing ? null : _print,
        ),
      ],
    );
  }
}

/// Print a Certificate of Enrollment or a Certificate of Grades for one term.
class CertificateDialog extends StatefulWidget {
  final CertificateKind kind;
  final List<StudentGradeModel> grades;

  /// Who the certificate is about. Nullable because the dialog is also opened from places that
  /// only have a name, and a missing id means the print simply is not logged rather than lost.
  final String? userId;
  final String studentName;
  final String? studentId;
  final String? programCode;

  /// The student's current year level; printed only for their newest term.
  final int? yearLevel;

  /// For tests; the app reads the programs from Setup.
  final Future<List<AcademicProgramModel>> Function()? loadPrograms;

  const CertificateDialog({
    super.key,
    required this.kind,
    required this.grades,
    required this.studentName,
    this.studentId,
    this.programCode,
    this.yearLevel,
    this.loadPrograms,
    this.userId,
  });

  static Future<void> show(BuildContext context,
          {required CertificateKind kind,
          required List<StudentGradeModel> grades,
          required String studentName,
          String? studentId,
          String? programCode,
          int? yearLevel,
          String? userId}) =>
      showDialog<void>(
        context: context,
        builder: (_) => CertificateDialog(
            kind: kind, grades: grades, studentName: studentName, studentId: studentId, programCode: programCode,
            yearLevel: yearLevel, userId: userId),
      );

  @override
  State<CertificateDialog> createState() => _CertificateDialogState();
}

class _CertificateDialogState extends State<CertificateDialog> {
  late CertificateKind _kind = widget.kind;
  final _purpose = TextEditingController();
  final _registrar = TextEditingController();
  bool _listSubjects = true;
  bool _printing = false;
  String? _error;
  String? _programName;

  /// Terms the student has subjects in, newest first, as (school year, semester).
  late final List<(String, int)> _terms = () {
    final set = <(String, int)>{
      for (final g in widget.grades)
        if (g.schoolYear != null && g.semester != null && g.loadStatus != 5) (g.schoolYear!, g.semester!)
    }.toList()
      ..sort((a, b) {
        final y = b.$1.compareTo(a.$1);
        return y != 0 ? y : b.$2.compareTo(a.$2);
      });
    return set;
  }();
  late (String, int)? _term = _terms.firstOrNull;

  /// School years the student has been here, newest first. A good moral certificate speaks to a
  /// school year rather than a term, so it picks from these instead of [_terms].
  late final List<String> _schoolYears = {for (final t in _terms) t.$1}.toList();

  /// A first year who has not been graded yet has no terms at all, and is exactly the student who
  /// turns up asking for a good moral certificate. Fall back to the school year we are in rather
  /// than refusing to print one. June is taken as the start of the school year.
  static String _thisSchoolYear() {
    final now = DateTime.now();
    final start = now.month >= 6 ? now.year : now.year - 1;
    return '$start-${start + 1}';
  }

  late String _schoolYear = _schoolYears.firstOrNull ?? _thisSchoolYear();

  /// For an Honorable Dismissal: when they left, where for, and anything still against them.
  Departure? _departure;
  bool _loadingDeparture = false;

  @override
  void initState() {
    super.initState();
    if (widget.kind == CertificateKind.honorableDismissal) _loadDeparture();
    (widget.loadPrograms ?? getIt<AcademicSetupRepository>().getPrograms)().then((programs) {
      final p = programs.where((p) => p.programCode == widget.programCode).firstOrNull;
      if (p != null && mounted) setState(() => _programName = p.fullName);
    }).catchError((_) {});
  }

  @override
  void dispose() {
    _purpose.dispose();
    _registrar.dispose();
    super.dispose();
  }

  Future<void> _loadDeparture() async {
    if (widget.userId == null) return;
    setState(() => _loadingDeparture = true);
    try {
      final d = await getIt<StudentRecordRepository>().departure(widget.userId!);
      if (mounted) setState(() => _departure = d);
    } catch (_) {
      // The document can still be issued from what the Registrar types; the warnings are the
      // part that is lost, so the screen says the record could not be read rather than nothing.
    } finally {
      if (mounted) setState(() => _loadingDeparture = false);
    }
  }

  /// What the dismissal is built from, and anything the office should see before issuing it.
  /// Holds and uncleared terms are shown, never used to refuse: the Registrar knows about
  /// accountabilities the system never sees, and the decision is theirs.
  Widget _dismissalFacts() {
    if (_loadingDeparture) {
      return const Padding(padding: EdgeInsets.all(8), child: Text('Reading the record…'));
    }
    final d = _departure;
    if (d == null) {
      return const Text('Could not read this student\'s record, so holds and clearance are not shown.',
          style: TextStyle(fontSize: 12, color: AppColors.warning));
    }
    final warnings = d.warnings;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (!d.hasLeft)
          Container(
            key: const ValueKey('not_marked_left'),
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: const Color(0xFFFFFBEB),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: const Color(0xFFFDE68A)),
            ),
            child: const Text(
              'This student is not marked as having left. Mark them on their profile first, so the '
              'certificate states a leaving date and they stop being counted as a current student.',
              style: TextStyle(fontSize: 12, color: Color(0xFF92400E)),
            ),
          )
        else
          Text(
            [
              'Left ${d.leftOn == null ? '' : formatDate(d.leftOn!)}',
              if (d.reasonLabel != null) d.reasonLabel!,
              if (d.leftFor != null) 'to ${d.leftFor}',
              if (d.firstTermLabel != null && d.lastTermLabel != null)
                'attended ${d.firstTermLabel} – ${d.lastTermLabel}',
            ].where((x) => x.trim().isNotEmpty).join(' · '),
            style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
          ),
        if (warnings.isNotEmpty) ...[
          const SizedBox(height: 8),
          Container(
            key: const ValueKey('dismissal_warnings'),
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: const Color(0xFFFEF2F2),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: const Color(0xFFFCA5A5)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Still outstanding — the certificate says they are cleared:',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Color(0xFFB91C1C))),
                for (final w in warnings)
                  Text('• $w', style: const TextStyle(fontSize: 12, color: Color(0xFFB91C1C))),
                const SizedBox(height: 2),
                const Text('You can still issue it.',
                    style: TextStyle(fontSize: 11, color: Color(0xFFB91C1C))),
              ],
            ),
          ),
        ],
      ],
    );
  }

  CertificateData? get _data {
    if (_kind == CertificateKind.honorableDismissal) {
      final d = _departure;
      return CertificateData(
        kind: _kind,
        studentName: widget.studentName,
        studentId: widget.studentId,
        program: _programName ?? widget.programCode ?? 'the college',
        yearLevel: widget.yearLevel,
        schoolYear: _schoolYear,
        semester: 0,
        attendedFrom: d?.firstTermLabel,
        attendedTo: d?.lastTermLabel,
        leftOn: d?.leftOn,
        transferringTo: d?.leftFor,
        purpose: _purpose.text,
        registrar: _registrar.text,
      );
    }
    if (_kind == CertificateKind.goodMoral) {
      return CertificateData(
        kind: _kind,
        studentName: widget.studentName,
        studentId: widget.studentId,
        program: _programName ?? widget.programCode ?? 'the college',
        yearLevel: widget.yearLevel,
        schoolYear: _schoolYear,
        semester: 0, // a good moral certificate names no term
        purpose: _purpose.text,
        registrar: _registrar.text,
      );
    }
    final t = _term;
    if (t == null) return null;
    return CertificateData(
      kind: _kind,
      studentName: widget.studentName,
      studentId: widget.studentId,
      program: _programName ?? widget.programCode ?? 'the college',
      yearLevel: t == _terms.first ? widget.yearLevel : null,
      schoolYear: t.$1,
      semester: t.$2,
      subjects: widget.grades.where((g) => g.schoolYear == t.$1 && g.semester == t.$2).toList(),
      listSubjects: _listSubjects,
      purpose: _purpose.text,
      registrar: _registrar.text,
    );
  }

  Future<void> _print() async {
    final d = _data;
    if (d == null) {
      setState(() => _error = "The details for this student have not loaded yet, so there is nothing to print.");
      return;
    }
    setState(() {
      _printing = true;
      _error = null;
    });
    try {
      final bytes = await buildCertificatePdf(d, logo: await loadSchoolLogo());
      await printPdf(
          bytes,
          _fileName(
              switch (_kind) {
                CertificateKind.enrollment => 'COE',
                CertificateKind.grades => 'Certificate_of_Grades',
                CertificateKind.goodMoral => 'Certificate_of_Good_Moral_Character',
                CertificateKind.honorableDismissal => 'Honorable_Dismissal',
              },
              widget.studentName));
      if (widget.userId != null) {
        await getIt<DocumentRepository>().recordPrinted(
          widget.userId!,
          documentKind: switch (_kind) {
            CertificateKind.enrollment => DocumentKinds.certificateOfEnrollment,
            CertificateKind.grades => DocumentKinds.certificateOfGrades,
            CertificateKind.goodMoral => DocumentKinds.certificateOfGoodMoral,
            CertificateKind.honorableDismissal => DocumentKinds.honorableDismissal,
          },
          purpose: d.purpose.trim().isEmpty ? null : d.purpose.trim(),
        );
      }
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      if (mounted) {
        setState(() {
          _printing = false;
          _error = e is ApiException ? e.message : e.toString();
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = _data;
    final enrolledCount = d == null ? 0 : certificateSubjects(d).length;
    return AlertDialog(
      title: Text('Certificate — ${widget.studentName}'),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SegmentedButton<CertificateKind>(
                key: const ValueKey('certificate_kind'),
                segments: const [
                  ButtonSegment(value: CertificateKind.enrollment, label: Text('Enrollment'), icon: Icon(Icons.how_to_reg_outlined)),
                  ButtonSegment(value: CertificateKind.grades, label: Text('Grades'), icon: Icon(Icons.grading_outlined)),
                  ButtonSegment(value: CertificateKind.goodMoral, label: Text('Good moral'), icon: Icon(Icons.verified_user_outlined)),
                  ButtonSegment(value: CertificateKind.honorableDismissal, label: Text('Dismissal'), icon: Icon(Icons.logout_outlined)),
                ],
                selected: {_kind},
                onSelectionChanged: (v) {
                  setState(() => _kind = v.first);
                  if (_kind == CertificateKind.honorableDismissal && _departure == null) _loadDeparture();
                },
              ),
              const SizedBox(height: 14),
              if (_kind == CertificateKind.honorableDismissal)
                _dismissalFacts()
              else if (_kind == CertificateKind.goodMoral)
                DropdownButtonFormField<String>(
                  key: const ValueKey('certificate_school_year'),
                  initialValue: _schoolYear,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'School year', border: OutlineInputBorder(), isDense: true),
                  items: [
                    for (final y in {..._schoolYears, _schoolYear}.toList()..sort((a, b) => b.compareTo(a)))
                      DropdownMenuItem(value: y, child: Text('SY $y')),
                  ],
                  onChanged: (v) => setState(() => _schoolYear = v ?? _schoolYear),
                )
              else if (_terms.isEmpty)
                const Text('This student has no subjects on record yet.', style: TextStyle(color: AppColors.textSecondary))
              else
                DropdownButtonFormField<(String, int)>(
                  key: const ValueKey('certificate_term'),
                  initialValue: _term,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Term', border: OutlineInputBorder(), isDense: true),
                  items: [
                    for (final t in _terms) DropdownMenuItem(value: t, child: Text('${t.$1} (${semesterName(t.$2)})')),
                  ],
                  onChanged: (v) => setState(() => _term = v),
                ),
              if (_kind == CertificateKind.enrollment)
                CheckboxListTile(
                  key: const ValueKey('certificate_list_subjects'),
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  value: _listSubjects,
                  onChanged: (v) => setState(() => _listSubjects = v ?? true),
                  title: const Text('List the subjects'),
                ),
              const SizedBox(height: 10),
              TextField(
                key: const ValueKey('certificate_purpose'),
                controller: _purpose,
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(
                    labelText: 'Purpose (optional)', hintText: 'e.g. scholarship application', border: OutlineInputBorder(), isDense: true),
              ),
              const SizedBox(height: 12),
              TextField(
                key: const ValueKey('certificate_registrar'),
                controller: _registrar,
                decoration: const InputDecoration(
                    labelText: 'Registrar\'s name', hintText: 'Leave empty to write it by hand', border: OutlineInputBorder(), isDense: true),
              ),
              if (d != null) ...[
                const SizedBox(height: 14),
                Container(
                  key: const ValueKey('certificate_preview'),
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(color: const Color(0xFFF8FAFC), borderRadius: BorderRadius.circular(8), border: Border.all(color: AppColors.border)),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(certificateBody(d), style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
                      // The conduct sentence is previewed, not left to appear on the paper: the
                      // system holds no conduct record, so this is the office's own word and the
                      // person signing it should read it before it prints.
                      if (certificateConductClause(d) case final conduct?) ...[
                        const SizedBox(height: 8),
                        Text(conduct, style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
                      ],
                    ],
                  ),
                ),
                if (_kind == CertificateKind.enrollment && enrolledCount == 0)
                  const Padding(
                    padding: EdgeInsets.only(top: 8),
                    child: Text('The student has no enrolled subjects in this term.', style: TextStyle(fontSize: 12, color: AppColors.warning)),
                  ),
              ],
              if (_error != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(_error!, style: const TextStyle(color: AppColors.error, fontSize: 12))),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
        FilledButton.icon(
          key: const ValueKey('certificate_print'),
          icon: _printing
              ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
              : const Icon(Icons.print_outlined, size: 18),
          label: const Text('Print'),
          onPressed: _printing || d == null || (_kind == CertificateKind.enrollment && enrolledCount == 0) ? null : _print,
        ),
      ],
    );
  }
}
