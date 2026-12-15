import 'dart:async';
import 'package:flutter/material.dart';
import '../injection.dart';
import '../models/grading_models.dart';
import '../models/hold_models.dart';
import '../models/payment_models.dart';
import '../repositories/accounting_repository.dart';
import '../repositories/hold_repository.dart';
import '../repositories/payment_repository.dart';
import '../theme/app_theme.dart';
import '../utils/error_handler.dart';
import '../utils/csv.dart';
import '../utils/file_download.dart';
import '../utils/payment_export.dart';
import '../utils/payment_pdf.dart';
import 'widgets/page_header.dart';

/// The Accounting Office's one screen: find a student, record what they have settled for a term,
/// and set or clear the hold that blocks them.
///
/// It opens on **New enrollees**: the students enrolling for the chosen term, with whether their
/// enrollment fee is ticked, filtered by program, year, new or returning, and paid or not. Since
/// the Registrar cannot Confirm an enrollment until that tick is in, this is the office's queue.
/// "All students" is the old search over the whole student body, for anyone else.
///
/// Deliberately not a payment ledger. NO AMOUNT is recorded here. The figures live in the
/// Accounting Office's own books and are maintained there; duplicating them would mean two
/// answers to the same question, and the stale one would be the one blocking a student who had
/// already paid. What this records is what was SETTLED -- the form of payment, whether the term
/// is covered in full or by installment, and whether the enrollment fee is in -- each with a
/// note, a name and a time.
///
/// Recording a payment never clears the hold. The two are separate buttons on purpose: a hold
/// may stand for something other than this term's balance, and nobody should be released into
/// enrollment as a side effect of ticking a box.
///
/// The Registrar reaches the same screen and sees exactly what Accounting entered, but **reads
/// only**: the office that collects the money is the office that says what was settled, so the
/// form is disabled for every role but Accounting. The API and the row-level security policy
/// refuse a write from anyone else regardless; this stops it being offered, because a form that
/// accepts input and then fails on save is worse than one that was never editable.
class AccountingView extends StatefulWidget {
  /// The signed-in role. Only 7 (Accounting) may record; everyone else reads.
  final int role;

  const AccountingView({super.key, required this.role});

  @override
  State<AccountingView> createState() => _AccountingViewState();
}

class _AccountingViewState extends State<AccountingView> {
  final _searchController = TextEditingController();
  final _accounting = getIt<AccountingRepository>();
  final _holds = getIt<HoldRepository>();
  final _payments = getIt<PaymentRepository>();

  List<UserSearchResultModel> _results = const [];
  UserSearchResultModel? _selected;

  /// A new applicant with no account yet, when that is who was chosen. Only the enrollment fee can
  /// be recorded for them; everything else on this screen belongs to a student account.
  TermEnrollee? _applicant;
  List<EnrollmentHold> _studentHolds = const [];
  List<PaymentStatus> _studentPayments = const [];
  List<PaymentTerm> _terms = const [];
  bool _searching = false;
  bool _loadingHolds = false;
  bool _saving = false;
  String? _error;

  /// Whether this user may record anything. One getter, so no control can disagree with another.
  bool get _canRecord => widget.role == 7;

  /// Which list the left panel shows: this term's enrollees (the default) or every student.
  bool _showEnrollees = true;
  TermEnrollees? _enrollees;
  bool _loadingEnrollees = false;
  String? _enrolleesError;
  int _enrolleesSeq = 0;
  final _enrolleeSearchController = TextEditingController();

  /// The list's filters. Applied on screen: one term's enrollees are a few hundred at most.
  String? _filterProgram;
  int? _filterYear;
  String _filterType = 'all'; // all | new | returning
  String _filterFee = 'all'; // all | unpaid | paid

  /// What the form on screen currently says, before it is saved.
  String? _termId;
  String? _form;
  String? _plan;
  bool _feePaid = false;
  final _noteController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _search('');
    _loadTerms();
  }

  Future<void> _loadTerms() async {
    try {
      final terms = await _payments.terms();
      if (!mounted) return;
      setState(() {
        _terms = terms;
        // The active term is what the office is working on today.
        _termId ??= terms.where((t) => t.isActive).firstOrNull?.termId ??
            (terms.isNotEmpty ? terms.first.termId : null);
      });
      _loadEnrollees();
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _error = e.message);
    }
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _searchController.dispose();
    _enrolleeSearchController.dispose();
    _noteController.dispose();
    super.dispose();
  }

  /// The payment already recorded for the term showing in the picker, if any.
  PaymentStatus? get _currentPayment {
    for (final p in _studentPayments) {
      if (p.termId == _termId) return p;
    }
    return null;
  }

  EnrollmentHold? get _openUnpaidHold {
    for (final h in _studentHolds) {
      if (h.isOpen && h.reason == EnrollmentHoldReasons.unpaidBalance) return h;
    }
    return null;
  }

  /// Loads the term's enrollees. Each load remembers the number it started with, so switching
  /// term twice quickly cannot leave the first term's list on screen.
  Future<void> _loadEnrollees() async {
    final termId = _termId;
    if (termId == null) return;
    final mine = ++_enrolleesSeq;
    setState(() {
      _loadingEnrollees = true;
      _enrolleesError = null;
    });
    try {
      final result = await _payments.enrollees(termId);
      if (!mounted || mine != _enrolleesSeq) return;
      setState(() {
        _enrollees = result;
        // A program or year that is not in this term's list would hide everybody.
        if (_filterProgram != null && !result.enrollees.any((e) => e.programCode == _filterProgram)) {
          _filterProgram = null;
        }
        if (_filterYear != null && !result.enrollees.any((e) => e.yearLevel == _filterYear)) {
          _filterYear = null;
        }
      });
    } on ApiException catch (e) {
      if (!mounted || mine != _enrolleesSeq) return;
      setState(() => _enrolleesError = e.message);
    } catch (e, st) {
      // Anything else -- a dropped connection, an older API that does not know this route --
      // must still leave the screen usable, with "All students" one tap away.
      if (!mounted || mine != _enrolleesSeq) return;
      setState(() => _enrolleesError = 'Could not load the new enrollees. ${getFriendlyErrorMessage(e, st)}');
    } finally {
      if (mounted && mine == _enrolleesSeq) {
        setState(() => _loadingEnrollees = false);
      }
    }
  }

  /// The enrollees that pass every filter and the search box.
  List<TermEnrollee> get _visibleEnrollees {
    final q = _enrolleeSearchController.text.trim().toLowerCase();
    return (_enrollees?.enrollees ?? const <TermEnrollee>[]).where((e) {
      if (_filterProgram != null && e.programCode != _filterProgram) return false;
      if (_filterYear != null && e.yearLevel != _filterYear) return false;
      if (_filterType == 'new' && e.isReturning) return false;
      if (_filterType == 'returning' && !e.isReturning) return false;
      if (_filterFee == 'paid' && !e.enrollmentFeePaid) return false;
      if (_filterFee == 'unpaid' && e.enrollmentFeePaid) return false;
      if (q.isNotEmpty &&
          !'${e.firstname} ${e.lastname}'.toLowerCase().contains(q) &&
          !'${e.lastname}, ${e.firstname}'.toLowerCase().contains(q) &&
          !(e.studentId ?? '').toLowerCase().contains(q)) {
        return false;
      }
      return true;
    }).toList();
  }

  /// Opens an enrollee in the detail panel, on the term the list is showing.
  void _selectEnrollee(TermEnrollee e) {
    final userId = e.userId;
    if (userId == null) {
      setState(() {
        _selected = null;
        _applicant = e;
        _feePaid = e.enrollmentFeePaid;
        _error = null;
      });
      return;
    }
    _select(UserSearchResultModel(
      userId: userId,
      firstname: e.firstname,
      lastname: e.lastname,
      email: '',
      role: 5,
      programId: e.programId,
      programCode: e.programCode,
      yearLevel: e.yearLevel,
      studentId: e.studentId,
    ));
  }

  /// Typing searches, as it does everywhere else in this app -- the field used to need an
  /// arrow button pressed, which is the only search box in the system that did.
  ///
  /// Debounced by 300ms, the same wait the Students page uses, and each search remembers the
  /// number it started with so a slow reply cannot overwrite a newer one.
  Timer? _searchDebounce;
  int _searchSeq = 0;

  void _searchTyped(String query) {
    setState(() {});
    _searchDebounce?.cancel();
    _searchDebounce = Timer(const Duration(milliseconds: 300), () => _search(query));
  }

  Future<void> _search(String query) async {
    final mine = ++_searchSeq;
    setState(() {
      _searching = true;
      _error = null;
    });
    try {
      final results = await _accounting.searchStudents(query);
      if (!mounted || mine != _searchSeq) return;
      setState(() => _results = results);
    } on ApiException catch (e) {
      if (!mounted || mine != _searchSeq) return;
      setState(() => _error = e.message);
    } finally {
      if (mounted && mine == _searchSeq) setState(() => _searching = false);
    }
  }

  Future<void> _select(UserSearchResultModel student) async {
    setState(() {
      _selected = student;
      _applicant = null;
      _studentHolds = const [];
      _studentPayments = const [];
      _loadingHolds = true;
      _error = null;
    });
    try {
      final holds = await _holds.forStudent(student.userId);
      final payments = await _payments.forStudent(student.userId);
      if (!mounted) return;
      setState(() {
        _studentHolds = holds;
        _studentPayments = payments;
      });
      _fillFormFromRecord();
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _loadingHolds = false);
    }
  }

  /// Both directions ask for a note, because six weeks later "why was this student blocked?"
  /// is a question somebody will actually have to answer.
  Future<String?> _askForNote({required String title, required String hint, required String confirmLabel}) async {
    final controller = TextEditingController();
    final note = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLength: 500,
          decoration: InputDecoration(hintText: hint, border: const OutlineInputBorder()),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          FilledButton(
            onPressed: () => Navigator.pop(context, controller.text.trim()),
            child: Text(confirmLabel),
          ),
        ],
      ),
    );
    controller.dispose();
    return note;
  }

  Future<void> _placeHold() async {
    final student = _selected;
    if (student == null) return;
    final note = await _askForNote(
      title: 'Hold ${student.firstname} ${student.lastname}',
      hint: 'e.g. 2 installments outstanding',
      confirmLabel: 'Place hold',
    );
    if (note == null) return;

    try {
      await _holds.add(student.userId, reason: EnrollmentHoldReasons.unpaidBalance, note: note.isEmpty ? null : note);
      await _select(student);
      _toast('Hold placed. The student cannot re-enrol or see this term\'s grades until it is lifted.');
    } on ApiException catch (e) {
      _toast(e.message, isError: true);
    }
  }

  Future<void> _liftHold() async {
    final student = _selected;
    final hold = _openUnpaidHold;
    if (student == null || hold == null) return;
    final note = await _askForNote(
      title: 'Clear ${student.firstname} ${student.lastname}',
      hint: 'e.g. paid in full, OR #12345',
      confirmLabel: 'Clear hold',
    );
    if (note == null) return;

    try {
      await _holds.remove(hold.holdId, note: note.isEmpty ? null : note);
      await _select(student);
      _toast('Cleared. The student can re-enrol and see this term\'s grades again.');
    } on ApiException catch (e) {
      _toast(e.message, isError: true);
    }
  }

  /// Shows what is already recorded for the chosen term, or an empty form when nothing is.
  void _fillFormFromRecord() {
    final existing = _currentPayment;
    setState(() {
      _form = existing?.paymentForm;
      _plan = existing?.plan;
      _feePaid = existing?.enrollmentFeePaid ?? false;
      _noteController.text = existing?.note ?? '';
    });
  }

  Future<void> _savePayment() async {
    final student = _selected;
    final termId = _termId;
    if (student == null || termId == null) return;

    setState(() => _saving = true);
    try {
      await _payments.save(
        student.userId,
        termId: termId,
        paymentForm: _form,
        plan: _plan,
        enrollmentFeePaid: _feePaid,
        note: _noteController.text.trim().isEmpty ? null : _noteController.text.trim(),
      );
      final payments = await _payments.forStudent(student.userId);
      if (!mounted) return;
      setState(() => _studentPayments = payments);
      // The fee tick shows on the list, so the list must hear about it.
      _loadEnrollees();
      _toast(
        _openUnpaidHold != null
            // Said plainly, because the natural assumption is that paying releases them.
            ? 'Saved. The hold is still in place — clear it separately when they are settled.'
            : 'Saved.',
      );
    } on ApiException catch (e) {
      _toast(e.message, isError: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _saveApplicantFee(TermEnrollee applicant) async {
    setState(() => _saving = true);
    try {
      await _payments.saveApplicationFee(applicant.applicationId, paid: _feePaid);
      _loadEnrollees();
      _toast('Saved.');
    } on ApiException catch (e) {
      _toast(e.message, isError: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _print() async {
    final student = _selected;
    if (student == null) return;
    try {
      await printPaymentSlip(PaymentSlipData(
        studentName: '${student.firstname} ${student.lastname}',
        studentNumber: student.studentId,
        programCode: student.programCode,
        yearLevel: student.yearLevel,
        terms: _studentPayments,
        hasOpenHold: _openUnpaidHold != null,
      ));
    } catch (e) {
      _toast('Could not print. $e', isError: true);
    }
  }

  /// The term the report covers. Defaults to whatever the form is on, so the office exports
  /// the term it is already looking at rather than picking one twice.
  bool _exporting = false;

  PaymentTerm? get _reportTerm {
    if (_terms.isEmpty) return null;
    final id = _termId;
    if (id == null) return _terms.first;
    for (final t in _terms) {
      if (t.termId == id) return t;
    }
    return _terms.first;
  }

  /// Loads the whole term, not the student on screen: this is the office's list, and the
  /// students with NOTHING recorded are the ones it exists to show.
  Future<List<TermPaymentRow>?> _loadReport(PaymentTerm term) async {
    try {
      final rows = await _payments.termReport(term.termId);
      if (rows.isEmpty) {
        _toast('No students to report for ${term.label}.');
        return null;
      }
      return rows;
    } catch (e) {
      _toast('Could not build the report. ${getFriendlyErrorMessage(e, StackTrace.current)}',
          isError: true);
      return null;
    }
  }

  Future<void> _exportCsv() async {
    final term = _reportTerm;
    if (term == null) return;
    setState(() => _exporting = true);
    try {
      final rows = await _loadReport(term);
      if (rows == null) return;
      final stem = term.label.replaceAll(RegExp(r'[^A-Za-z0-9]+'), '_');
      downloadFile(
        buildCsv(termPaymentCsvHeaders, rows.map(termPaymentCsvRow).toList()),
        'payment-status_$stem.csv',
        'text/csv',
      );
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  Future<void> _printReport() async {
    final term = _reportTerm;
    if (term == null) return;
    setState(() => _exporting = true);
    try {
      final rows = await _loadReport(term);
      if (rows == null) return;
      await printTermPaymentReport(termLabel: term.label, rows: rows);
    } catch (e) {
      _toast('Could not print the report. $e', isError: true);
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  void _toast(String message, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(message),
      backgroundColor: isError ? AppColors.error : AppColors.success,
      behavior: SnackBarBehavior.floating,
    ));
  }

  /// The house panel: white, softly raised, one for the list and one for the detail. Same
  /// shape as the Students page, because this screen does the same job on the same data.
  static BoxDecoration get _panel => BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.border),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.02),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      );

  /// An empty panel says what to do next, in the system's own shape: a muted icon, then one
  /// line. A bare sentence floating in white space is what this screen used to show.
  static Widget _emptyState(IconData icon, String message) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 44, color: AppColors.textMuted),
              const SizedBox(height: 12),
              Text(
                message,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 14, color: AppColors.textSecondary),
              ),
            ],
          ),
        ),
      );

  static const _sectionTitle = TextStyle(
    fontSize: 16,
    fontWeight: FontWeight.w700,
    color: AppColors.textPrimary,
  );

  @override
  Widget build(BuildContext context) {
    return Container(
      color: AppColors.scaffoldBg,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PageHeader(
            title: 'Student accounts',
            subtitle:
                'Record what a student has settled, and place or clear an unpaid balance hold.',
            // The whole term, not the student on screen. One menu rather than two buttons, the
            // same idiom the Students page uses, so neither header can outgrow its width.
            action: MenuAnchor(
              builder: (context, menu, _) => OutlinedButton(
                key: const ValueKey('open_export_menu'),
                onPressed: _exporting || _terms.isEmpty
                    ? null
                    : () => menu.isOpen ? menu.close() : menu.open(),
                child: _exporting
                    ? const SizedBox(
                        width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Text('Export'),
              ),
              menuChildren: [
                MenuItemButton(
                  key: const ValueKey('export_term_csv'),
                  leadingIcon: const Icon(Icons.table_view_outlined, size: 18),
                  onPressed: _exportCsv,
                  child: const Text('Spreadsheet (CSV)'),
                ),
                MenuItemButton(
                  key: const ValueKey('print_term_report'),
                  leadingIcon: const Icon(Icons.print_outlined, size: 18),
                  onPressed: _printReport,
                  child: const Text('Printable list (PDF)'),
                ),
              ],
            ),
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  // The New enrollees filters need a little more room than a bare search box.
                  final listWidth = constraints.maxWidth < 900
                      ? (constraints.maxWidth * 0.38).clamp(260.0, 340.0)
                      : 360.0;
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SizedBox(width: listWidth, child: _listPanel()),
                      const SizedBox(width: 24),
                      Expanded(
                        child: Container(
                          decoration: _panel,
                          clipBehavior: Clip.antiAlias,
                          child: _detailPanel(),
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// The left panel: a switch between this term's enrollees and the whole student body.
  Widget _listPanel() {
    return Container(
      decoration: _panel,
      // The list runs to the panel's edge, so without this it paints over the rounded corners.
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 18, 18, 0),
            child: SegmentedButton<bool>(
              key: const ValueKey('accounting_list_switch'),
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(value: true, label: Text('New enrollees')),
                ButtonSegment(value: false, label: Text('All students')),
              ],
              selected: {_showEnrollees},
              onSelectionChanged: (v) => setState(() => _showEnrollees = v.first),
            ),
          ),
          Expanded(child: _showEnrollees ? _enrolleesPanel() : _searchPanel()),
        ],
      ),
    );
  }

  static InputDecoration _filterDecoration(String label) => InputDecoration(
        labelText: label,
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        border: const OutlineInputBorder(),
      );

  Widget _enrolleesPanel() {
    final all = _enrollees?.enrollees ?? const <TermEnrollee>[];
    final visible = _visibleEnrollees;
    final programs = {for (final e in all) if (e.programCode != null) e.programCode!}.toList()..sort();
    final years = {for (final e in all) if (e.yearLevel != null) e.yearLevel!}.toList()..sort();
    final unpaid = visible.where((e) => !e.enrollmentFeePaid).length;
    const small = TextStyle(fontSize: 13, color: AppColors.textPrimary);

    // The filters and the list scroll as one. On a 768px laptop the filters alone take most of
    // the panel, and a fixed header would leave the list a sliver -- or overflow it.
    return CustomScrollView(
      slivers: [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                DropdownButtonFormField<String>(
                  key: const ValueKey('enrollees_term'),
                  initialValue: _termId,
                  isExpanded: true,
                  decoration: _filterDecoration('Term'),
                  style: small,
                  items: [
                    for (final t in _terms)
                      DropdownMenuItem(
                          value: t.termId, child: Text(t.isActive ? '${t.label}  ·  current' : t.label)),
                  ],
                  onChanged: (v) {
                    setState(() {
                      _termId = v;
                      _applicant = null; // an application belongs to one term
                    });
                    _fillFormFromRecord();
                    _loadEnrollees();
                  },
                ),
                const SizedBox(height: 10),
                TextField(
                  key: const ValueKey('enrollees_search'),
                  controller: _enrolleeSearchController,
                  onChanged: (_) => setState(() {}),
                  style: small,
                  decoration: InputDecoration(
                    hintText: 'Name or student number...',
                    hintStyle: TextStyle(color: Colors.grey.shade400, fontSize: 13),
                    prefixIcon: const Icon(Icons.search, size: 20, color: Color(0xFF64748B)),
                    isDense: true,
                    filled: true,
                    fillColor: const Color(0xFFF8FAFC),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                      borderSide: const BorderSide(color: Color(0xFFCBD5E1)),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                      borderSide: const BorderSide(color: Color(0xFFCBD5E1)),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                Row(children: [
                  Expanded(
                    child: DropdownButtonFormField<String?>(
                      key: const ValueKey('enrollees_program'),
                      initialValue: _filterProgram,
                      isExpanded: true,
                      decoration: _filterDecoration('Program'),
                      style: small,
                      items: [
                        const DropdownMenuItem<String?>(value: null, child: Text('All')),
                        for (final p in programs) DropdownMenuItem<String?>(value: p, child: Text(p)),
                      ],
                      onChanged: (v) => setState(() => _filterProgram = v),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: DropdownButtonFormField<int?>(
                      key: const ValueKey('enrollees_year'),
                      initialValue: _filterYear,
                      isExpanded: true,
                      decoration: _filterDecoration('Year'),
                      style: small,
                      items: [
                        const DropdownMenuItem<int?>(value: null, child: Text('All')),
                        for (final y in years) DropdownMenuItem<int?>(value: y, child: Text('Year $y')),
                      ],
                      onChanged: (v) => setState(() => _filterYear = v),
                    ),
                  ),
                ]),
                const SizedBox(height: 10),
                Row(children: [
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      key: const ValueKey('enrollees_type'),
                      initialValue: _filterType,
                      isExpanded: true,
                      decoration: _filterDecoration('Student'),
                      style: small,
                      items: const [
                        DropdownMenuItem(value: 'all', child: Text('All')),
                        DropdownMenuItem(value: 'new', child: Text('New')),
                        DropdownMenuItem(value: 'returning', child: Text('Returning')),
                      ],
                      onChanged: (v) => setState(() => _filterType = v ?? 'all'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      key: const ValueKey('enrollees_fee'),
                      initialValue: _filterFee,
                      isExpanded: true,
                      decoration: _filterDecoration('Enrollment fee'),
                      style: small,
                      items: const [
                        DropdownMenuItem(value: 'all', child: Text('All')),
                        DropdownMenuItem(value: 'unpaid', child: Text('Not paid')),
                        DropdownMenuItem(value: 'paid', child: Text('Paid')),
                      ],
                      onChanged: (v) => setState(() => _filterFee = v ?? 'all'),
                    ),
                  ),
                ]),
                if (_enrolleesError != null) ...[
                  const SizedBox(height: 8),
                  Text(_enrolleesError!, style: const TextStyle(fontSize: 12, color: AppColors.error)),
                ],
                if (_enrollees != null) ...[
                  const SizedBox(height: 10),
                  Text(
                    '${visible.length} shown · $unpaid not paid',
                    key: const ValueKey('enrollees_count'),
                    style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
                  ),
                ],
              ],
            ),
          ),
        ),
        const SliverToBoxAdapter(child: Divider(height: 1, color: AppColors.border)),
        ..._enrolleesList(visible),
      ],
    );
  }

  List<Widget> _enrolleesList(List<TermEnrollee> visible) {
    if (visible.isEmpty) {
      final none = (_enrollees?.enrollees ?? const []).isEmpty;
      return [
        SliverFillRemaining(
          hasScrollBody: false,
          child: _emptyState(
            Icons.how_to_reg_outlined,
            _loadingEnrollees && _enrollees == null
                ? 'Loading...'
                : none
                    ? 'Nobody is enrolling for this term yet.'
                    : 'No enrollees match these filters.',
          ),
        ),
      ];
    }
    return [
      SliverList.separated(
        itemCount: visible.length,
        separatorBuilder: (ctx, i) => const Divider(height: 1, color: AppColors.borderSubtle),
        itemBuilder: (context, i) {
          final e = visible[i];
          final selected =
              e.userId == null ? _applicant?.applicationId == e.applicationId : _selected?.userId == e.userId;
          return ListTile(
            key: ValueKey('enrollee_${e.userId ?? e.applicationId}'),
            selected: selected,
            selectedTileColor: AppColors.primaryLight,
            title: Text(
              '${e.lastname}, ${e.firstname}',
              style: TextStyle(
                fontSize: 14,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                color: AppColors.textPrimary,
              ),
            ),
            subtitle: Text(
              [
                [
                  if (e.studentId != null && e.studentId!.isNotEmpty) e.studentId!,
                  if (e.programCode != null) e.programCode!,
                  if (e.yearLevel != null) 'Year ${e.yearLevel}',
                  e.isReturning ? 'Returning' : 'New',
                ].join(' · '),
                e.stageLabel,
              ].where((l) => l.isNotEmpty).join('\n'),
              style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
            ),
            trailing: _feeChip(e.enrollmentFeePaid),
            onTap: () => _selectEnrollee(e),
          );
        },
      ),
    ];
  }

  /// Paid or not, in the same green and amber as the hold card.
  static Widget _feeChip(bool paid) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: paid ? AppColors.accentGreenLight : AppColors.accentAmberLight,
          borderRadius: BorderRadius.circular(999),
        ),
        child: Text(
          paid ? 'Paid' : 'Not paid',
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w600,
            color: paid ? AppColors.accentGreenDark : const Color(0xFFB45309),
          ),
        ),
      );

  /// The whole student body, fifty at a time. Sits inside [_listPanel], which draws the panel.
  Widget _searchPanel() {
    return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  controller: _searchController,
                  onSubmitted: (q) {
                    _searchDebounce?.cancel();
                    _search(q);
                  },
                  onChanged: _searchTyped,
                  decoration: InputDecoration(
                    hintText: 'Name or student number...',
                    hintStyle: TextStyle(color: Colors.grey.shade400, fontSize: 13),
                    prefixIcon:
                        const Icon(Icons.search, size: 20, color: Color(0xFF64748B)),
                    suffixIcon: _searching
                        ? const Center(
                            child: SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(
                                  strokeWidth: 2, color: Color(0xFF64748B)),
                            ),
                          )
                        : (_searchController.text.isNotEmpty
                            ? IconButton(
                                key: const ValueKey('clear_student_search'),
                                icon: const Icon(Icons.clear, size: 18),
                                onPressed: () {
                                  _searchController.clear();
                                  _searchDebounce?.cancel();
                                  _search('');
                                },
                              )
                            : null),
                    filled: true,
                    fillColor: const Color(0xFFF8FAFC),
                    contentPadding:
                        const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                      borderSide: const BorderSide(color: Color(0xFFCBD5E1)),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                      borderSide: const BorderSide(color: Color(0xFFCBD5E1)),
                    ),
                  ),
                ),
                if (_error != null) ...[
                  const SizedBox(height: 8),
                  Text(_error!,
                      style: const TextStyle(fontSize: 12, color: AppColors.error)),
                ],
                if (_results.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Text(
                    // The API returns at most 50. Saying "50 found" made the rest invisible.
                    _results.length >= 50
                        ? 'Showing the first 50. Type a name or student number to narrow it.'
                        : '${_results.length} found',
                    style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
                  ),
                ],
              ],
            ),
          ),
          const Divider(height: 1, color: AppColors.border),
          Expanded(child: _resultsList()),
        ],
    );
  }

  Widget _resultsList() {
    if (_results.isEmpty) {
      return _emptyState(
        Icons.search_outlined,
        _searching
            ? 'Searching...'
            : _searchController.text.trim().isEmpty
                ? 'Search for a student by name or student number.'
                : 'No students found matching "${_searchController.text.trim()}".',
      );
    }
    return ListView.separated(
      padding: EdgeInsets.zero,
      itemCount: _results.length,
      separatorBuilder: (ctx, i) => const Divider(height: 1, color: AppColors.borderSubtle),
      itemBuilder: (context, i) {
        final s = _results[i];
        final selected = _selected?.userId == s.userId;
        return ListTile(
          selected: selected,
          selectedTileColor: AppColors.primaryLight,
          title: Text(
            '${s.lastname}, ${s.firstname}',
            style: TextStyle(
              fontSize: 14,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              color: AppColors.textPrimary,
            ),
          ),
          subtitle: Text(
            [
              if (s.studentId != null && s.studentId!.isNotEmpty) s.studentId!,
              if (s.programCode != null) s.programCode!,
              if (s.yearLevel != null) 'Year ${s.yearLevel}',
            ].join(' \u00b7 '),
            style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
          ),
          onTap: () => _select(s),
        );
      },
    );
  }

  /// A new applicant: who they are, and the one thing that can be recorded before they have an account.
  Widget _applicantPanel(TermEnrollee applicant) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('${applicant.firstname} ${applicant.lastname}',
              style: const TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textPrimary,
                  letterSpacing: -0.3)),
          const SizedBox(height: 4),
          Text([if (applicant.programCode != null) applicant.programCode!, 'New applicant'].join(' · '),
              style: const TextStyle(fontSize: 13, color: AppColors.textSecondary)),
          const SizedBox(height: 12),
          CheckboxListTile(
            key: const ValueKey('applicant_fee_paid'),
            value: _feePaid,
            onChanged: _canRecord ? (v) => setState(() => _feePaid = v ?? false) : null,
            title: const Text('Enrollment fee paid'),
            controlAffinity: ListTileControlAffinity.leading,
            contentPadding: EdgeInsets.zero,
            dense: true,
          ),
          if (_canRecord) ...[
            const SizedBox(height: 8),
            FilledButton.icon(
              key: const ValueKey('save_applicant_fee'),
              onPressed: _saving ? null : () => _saveApplicantFee(applicant),
              icon: _saving
                  ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.save_outlined),
              label: const Text('Save'),
            ),
          ],
        ],
      ),
    );
  }

  Widget _detailPanel() {
    final applicant = _applicant;
    if (applicant != null) return _applicantPanel(applicant);
    final student = _selected;
    if (student == null) {
      return _emptyState(
        Icons.account_balance_wallet_outlined,
        'Choose a student to see what they have settled.',
      );
    }
    if (_loadingHolds) {
      return const Center(child: CircularProgressIndicator(color: AppColors.primary));
    }

    final hold = _openUnpaidHold;
    final held = hold != null;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('${student.firstname} ${student.lastname}',
              style: const TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textPrimary,
                  letterSpacing: -0.3)),
          const SizedBox(height: 4),
          Text([
            if (student.studentId != null && student.studentId!.isNotEmpty) student.studentId!,
            if (student.programCode != null) student.programCode!,
            if (student.yearLevel != null) 'Year ${student.yearLevel}',
          ].join(' · '),
              style: const TextStyle(fontSize: 13, color: AppColors.textSecondary)),
          const SizedBox(height: 20),

          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: held ? AppColors.accentAmberLight : AppColors.accentGreenLight,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                  color: held ? AppColors.accentAmber : AppColors.accentGreenDark, width: 0.5),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(children: [
                  Icon(held ? Icons.pause_circle_filled : Icons.check_circle,
                      color: held ? AppColors.accentAmber : AppColors.accentGreenDark),
                  const SizedBox(width: 8),
                  Text(held ? 'On hold \u2014 unpaid balance' : 'Cleared',
                      style: TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 15,
                          color: held ? const Color(0xFFB45309) : AppColors.accentGreenDark)),
                ]),
                if (held) ...[
                  const SizedBox(height: 8),
                  if (hold.note != null)
                    Text(hold.note!,
                        style: const TextStyle(fontSize: 13, color: AppColors.textPrimary)),
                  if (hold.addedByName != null)
                    Text('Placed by ${hold.addedByName}',
                        style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
                ],
              ],
            ),
          ),
          const SizedBox(height: 16),

          Text(
            held
                ? 'While this hold is open the student cannot enrol for next term, and this term\'s grades are hidden from them.'
                : 'This student has no unpaid balance hold. They can enrol and see their grades as normal.',
            style: const TextStyle(fontSize: 13, color: AppColors.textSecondary),
          ),
          const SizedBox(height: 20),

          held
              ? FilledButton.icon(
                  onPressed: _liftHold,
                  icon: const Icon(Icons.check),
                  label: const Text('Clear hold'),
                  style: FilledButton.styleFrom(backgroundColor: AppColors.accentGreenDark),
                )
              : FilledButton.icon(
                  onPressed: _placeHold,
                  icon: const Icon(Icons.pause),
                  label: const Text('Place unpaid balance hold'),
                ),

          const SizedBox(height: 32),
          _paymentCard(),

          if (_studentHolds.where((h) => !h.isOpen).isNotEmpty) ...[
            const SizedBox(height: 32),
            const Text('History', style: TextStyle(fontWeight: FontWeight.w600)),
            const SizedBox(height: 8),
            for (final h in _studentHolds.where((h) => !h.isOpen))
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(
                  '${h.reasonLabel} — cleared${h.removedByName != null ? ' by ${h.removedByName}' : ''}'
                  '${h.removalNote != null ? ' (${h.removalNote})' : ''}',
                  style: const TextStyle(fontSize: 13, color: AppColors.sidebarTextMuted),
                ),
              ),
          ],
        ],
      ),
    );
  }

  /// What has been settled for one term. No amount is asked for, because none is stored.
  Widget _paymentCard() {
    final recorded = _currentPayment;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        border: Border.all(color: AppColors.border),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            const Expanded(
              child: Text('Payment status', style: _sectionTitle),
            ),
            if (_studentPayments.isNotEmpty)
              TextButton.icon(
                key: const ValueKey('print_payment_slip'),
                onPressed: _print,
                icon: const Icon(Icons.print_outlined, size: 18),
                label: const Text('Print'),
              ),
          ]),
          const SizedBox(height: 4),
          const Text(
            'What has been settled. This office records no amounts — those stay in your own books.',
            style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
          ),
          const SizedBox(height: 16),

          DropdownButtonFormField<String>(
            key: const ValueKey('payment_term'),
            initialValue: _termId,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Term', border: OutlineInputBorder()),
            items: [
              for (final t in _terms)
                DropdownMenuItem(value: t.termId, child: Text(t.isActive ? '${t.label}  ·  current' : t.label)),
            ],
            onChanged: (v) {
              setState(() => _termId = v);
              // Switching term must show THAT term's record, not the last one typed.
              _fillFormFromRecord();
              _loadEnrollees();
            },
          ),
          const SizedBox(height: 12),

          DropdownButtonFormField<String>(
            key: const ValueKey('payment_form'),
            initialValue: _form,
            isExpanded: true,
            decoration: const InputDecoration(
              labelText: 'Form of payment',
              border: OutlineInputBorder(),
              hintText: 'Not recorded',
            ),
            items: [
              for (final f in PaymentForms.all)
                DropdownMenuItem(value: f, child: Text(PaymentForms.label(f))),
            ],
            onChanged: _canRecord ? (v) => setState(() => _form = v) : null,
          ),
          const SizedBox(height: 12),

          DropdownButtonFormField<String>(
            key: const ValueKey('payment_plan'),
            initialValue: _plan,
            isExpanded: true,
            decoration: const InputDecoration(
              labelText: 'For this term',
              border: OutlineInputBorder(),
              hintText: 'Not recorded',
            ),
            items: [
              for (final p in PaymentPlans.all)
                DropdownMenuItem(value: p, child: Text(PaymentPlans.label(p))),
            ],
            onChanged: _canRecord ? (v) => setState(() => _plan = v) : null,
          ),
          const SizedBox(height: 4),

          CheckboxListTile(
            key: const ValueKey('enrollment_fee_paid'),
            value: _feePaid,
            onChanged: _canRecord ? (v) => setState(() => _feePaid = v ?? false) : null,
            title: const Text('Enrollment fee paid'),
            controlAffinity: ListTileControlAffinity.leading,
            contentPadding: EdgeInsets.zero,
            dense: true,
          ),

          TextField(
            controller: _noteController,
            readOnly: !_canRecord,
            maxLength: 500,
            decoration: const InputDecoration(
              labelText: 'Note (optional)',
              hintText: 'e.g. second instalment due January',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 8),

          if (!_canRecord)
            const Padding(
              key: ValueKey('read_only_notice'),
              padding: EdgeInsets.only(top: 4),
              child: Text(
                'Only the Accounting Office records payments. This is what they entered.',
                style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
              ),
            ),
          // Only the button goes away for a reader. Who recorded it, and whether it was
          // corrected since, is exactly what the Registrar comes to this screen to see.
          Row(children: [
            if (_canRecord) ...[
              FilledButton.icon(
                key: const ValueKey('save_payment'),
                onPressed: _saving || _termId == null ? null : _savePayment,
                icon: _saving
                    ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.save_outlined),
                label: Text(recorded == null ? 'Record payment' : 'Update'),
              ),
              const SizedBox(width: 12),
            ],
            if (recorded != null)
              Expanded(
                child: Text(
                  'Recorded by ${recorded.recordedByName ?? 'staff'}'
                  '${recorded.updatedAt != null ? ', corrected since' : ''}.',
                  style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
                ),
              ),
          ]),

          if (_studentPayments.length > 1) ...[
            const SizedBox(height: 20),
            const Text('Other terms', style: TextStyle(fontWeight: FontWeight.w600)),
            const SizedBox(height: 6),
            for (final p in _studentPayments)
              if (p.termId != _termId)
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Text(
                    '${p.termLabel ?? '—'} — ${p.planLabel}, ${p.paymentFormLabel}'
                    '${p.enrollmentFeePaid ? ', enrollment fee paid' : ''}',
                    style: const TextStyle(fontSize: 13, color: AppColors.sidebarTextMuted),
                  ),
                ),
          ],
        ],
      ),
    );
  }
}
