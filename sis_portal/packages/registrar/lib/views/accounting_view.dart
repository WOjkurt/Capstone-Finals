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

  /// Why the chosen student's record could not be loaded. While it is set the panel shows this
  /// and a Retry, never a "Cleared" card or a form: an empty answer must not read as "no hold".
  String? _detailError;

  /// Each student load remembers the number it started with, so a slow answer for the student
  /// clicked first cannot land under the name of the student clicked second.
  int _selectSeq = 0;

  /// Bumped when a term change is cancelled, so the pickers go back to the term still in use.
  int _termPickerGen = 0;

  /// Whether this user may record anything. One getter, so no control can disagree with another.
  bool get _canRecord => widget.role == 7;

  /// Which list the left panel shows: this term's enrollees (the default) or every student.
  bool _showEnrollees = true;
  TermEnrollees? _enrollees;

  /// The term [_enrollees] belongs to. A load for another term empties the list first, so the
  /// old term's students are never shown under the new term's name.
  String? _enrolleesTermId;
  bool _loadingEnrollees = false;
  String? _enrolleesError;

  /// Without the terms there is no list to ask for, so this is shown in its place.
  String? _termsError;
  bool _loadingTerms = false;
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
    setState(() {
      _loadingTerms = true;
      _termsError = null;
    });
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
    } catch (e, st) {
      if (!mounted) return;
      setState(() => _termsError = getFriendlyErrorMessage(e, st));
    } finally {
      if (mounted) setState(() => _loadingTerms = false);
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

  /// Open holds placed for anything but an unpaid balance, such as a missing document. This
  /// office does not clear them, but the student cannot enrol while any hold is open, so the
  /// panel must not call them cleared.
  List<EnrollmentHold> get _otherOpenHolds => _studentHolds
      .where((h) => h.isOpen && h.reason != EnrollmentHoldReasons.unpaidBalance)
      .toList();

  /// Whether the payment form holds changes that were not saved.
  bool get _formDirty {
    if (!_canRecord || _selected == null || _loadingHolds || _detailError != null) return false;
    final r = _currentPayment;
    return _form != r?.paymentForm ||
        _plan != r?.plan ||
        _feePaid != (r?.enrollmentFeePaid ?? false) ||
        _noteController.text.trim() != (r?.note ?? '').trim();
  }

  /// Asks before anything replaces payment details that were typed but not saved.
  Future<bool> _okToDiscard() async {
    if (!_formDirty) return true;
    final student = _selected!;
    final discard = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Discard changes?'),
        content: Text(
            'The payment details for ${student.firstname} ${student.lastname} have not been saved.'),
        actions: [
          TextButton(
            key: const ValueKey('keep_editing'),
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Keep editing'),
          ),
          FilledButton(
            key: const ValueKey('discard_changes'),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Discard'),
          ),
        ],
      ),
    );
    return discard == true;
  }

  /// Either term picker. The form then shows THAT term's record, so unsaved details are asked
  /// about first; cancelling puts both pickers back on the term still in use.
  Future<void> _changeTerm(String? termId) async {
    if (termId == null || termId == _termId) return;
    if (!await _okToDiscard()) {
      if (mounted) setState(() => _termPickerGen++);
      return;
    }
    if (!mounted) return;
    setState(() {
      _termId = termId;
      _applicant = null; // an application belongs to one term
    });
    _fillFormFromRecord();
    _loadEnrollees();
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
      if (_enrolleesTermId != termId) _enrollees = null;
    });
    try {
      final result = await _payments.enrollees(termId);
      if (!mounted || mine != _enrolleesSeq) return;
      setState(() {
        _enrollees = result;
        _enrolleesTermId = termId;
        // An applicant who has an account by now is listed as a student; the fee goes there.
        final applicant = _applicant;
        if (applicant != null &&
            !result.enrollees.any((e) => e.userId == null && e.applicationId == applicant.applicationId)) {
          _applicant = null;
        }
        // A program or year that is not in this term's list would hide everybody.
        if (_filterProgram != null && !result.enrollees.any((e) => e.programCode == _filterProgram)) {
          _filterProgram = null;
        }
        if (_filterYear != null && !result.enrollees.any((e) => e.yearLevel == _filterYear)) {
          _filterYear = null;
        }
      });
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
  Future<void> _selectEnrollee(TermEnrollee e) async {
    if (!await _okToDiscard() || !mounted) return;
    final userId = e.userId;
    if (userId == null) {
      setState(() {
        _selectSeq++; // a student still loading must not land on this applicant's panel
        _selected = null;
        _loadingHolds = false;
        _detailError = null;
        _applicant = e;
        _feePaid = e.enrollmentFeePaid;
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
    } catch (e, st) {
      if (!mounted || mine != _searchSeq) return;
      setState(() {
        _results = const []; // whoever the last search found is not an answer to this one
        _error = getFriendlyErrorMessage(e, st);
      });
    } finally {
      if (mounted && mine == _searchSeq) setState(() => _searching = false);
    }
  }

  /// A student from the "All students" list.
  Future<void> _selectResult(UserSearchResultModel student) async {
    if (!await _okToDiscard() || !mounted) return;
    await _select(student);
  }

  /// Opens a student. Everything shown for the last student is emptied first, the form too:
  /// until this student's record has arrived there is nothing of theirs to show or save, and a
  /// slow or failed answer must never leave the previous student's hold or payment on screen
  /// under this student's name.
  Future<void> _select(UserSearchResultModel student) async {
    final mine = ++_selectSeq;
    setState(() {
      _selected = student;
      _applicant = null;
      _studentHolds = const [];
      _studentPayments = const [];
      _loadingHolds = true;
      _detailError = null;
      _form = null;
      _plan = null;
      _feePaid = false;
      _noteController.text = '';
    });
    try {
      final holds = await _holds.forStudent(student.userId);
      final payments = await _payments.forStudent(student.userId);
      if (!mounted || mine != _selectSeq) return;
      setState(() {
        _studentHolds = holds;
        _studentPayments = payments;
      });
      _fillFormFromRecord();
    } catch (e, st) {
      if (!mounted || mine != _selectSeq) return;
      setState(() => _detailError =
          'Could not load ${student.firstname} ${student.lastname}\'s record. ${getFriendlyErrorMessage(e, st)}');
    } finally {
      if (mounted && mine == _selectSeq) setState(() => _loadingHolds = false);
    }
  }

  /// Reloads only the holds of the student on screen, after placing or clearing one, so payment
  /// details typed but not saved stay where they are. Skipped if another student was opened
  /// meanwhile.
  Future<void> _reloadHolds(UserSearchResultModel student) async {
    final mine = _selectSeq;
    final holds = await _holds.forStudent(student.userId);
    if (!mounted || mine != _selectSeq || _selected?.userId != student.userId) return;
    setState(() => _studentHolds = holds);
  }

  /// Both directions ask for a note, because six weeks later "why was this student blocked?"
  /// is a question somebody will actually have to answer.
  Future<String?> _askForNote({required String title, required String hint, required String confirmLabel}) =>
      showDialog<String>(
        context: context,
        builder: (context) => _NoteDialog(title: title, hint: hint, confirmLabel: confirmLabel),
      );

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
    } catch (e, st) {
      _toast(getFriendlyErrorMessage(e, st), isError: true);
      return;
    }
    _toast('Hold placed. The student cannot re-enrol or see this term\'s grades until it is lifted.');
    await _reloadAfterHoldChange(student);
  }

  Future<void> _reloadAfterHoldChange(UserSearchResultModel student) async {
    try {
      await _reloadHolds(student);
    } catch (e, st) {
      _toast('Saved, but the page could not be refreshed. ${getFriendlyErrorMessage(e, st)}', isError: true);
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
    } catch (e, st) {
      _toast(getFriendlyErrorMessage(e, st), isError: true);
      return;
    }
    await _reloadAfterHoldChange(student);
    if (!mounted) return;
    _toast(_selected?.userId == student.userId && _otherOpenHolds.isNotEmpty
        // Any open hold blocks enrollment, so "they can re-enrol" would be untrue here.
        ? 'Unpaid balance hold cleared. Another hold is still open, so they cannot enrol yet.'
        : 'Cleared. The student can re-enrol and see this term\'s grades again.');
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

    // Only a record that finished loading may be saved: an empty form from a failed or slow
    // load would overwrite what is really recorded.
    if (_loadingHolds || _detailError != null) return;
    final mine = _selectSeq;
    final held = _openUnpaidHold != null;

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
      // The fee tick shows on the list, so the list must hear about it.
      _loadEnrollees();
      _toast(
        held
            // Said plainly, because the natural assumption is that paying releases them.
            ? 'Saved. The hold is still in place — clear it separately when they are settled.'
            : 'Saved.',
      );
      final payments = await _payments.forStudent(student.userId);
      // Another student opened meanwhile keeps their own record on screen.
      if (!mounted || mine != _selectSeq) return;
      setState(() => _studentPayments = payments);
    } catch (e, st) {
      _toast(getFriendlyErrorMessage(e, st), isError: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _saveApplicantFee(TermEnrollee applicant) async {
    setState(() => _saving = true);
    try {
      await _payments.saveApplicationFee(applicant.applicationId, paid: _feePaid);
      _toast('Saved.');
    } catch (e, st) {
      _toast(getFriendlyErrorMessage(e, st), isError: true);
    } finally {
      if (mounted) setState(() => _saving = false);
      // Saved or refused, the list is reloaded: a refusal usually means the applicant has an
      // account by now, and the reload moves them to it.
      if (mounted) _loadEnrollees();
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
      _toast('Could not print. ${getFriendlyErrorMessage(e)}', isError: true);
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
      _toast('Could not print the report. ${getFriendlyErrorMessage(e)}', isError: true);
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
                KeyedSubtree(
                  key: ValueKey('enrollees_term_gen_$_termPickerGen'),
                  child: DropdownButtonFormField<String>(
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
                    onChanged: _changeTerm,
                  ),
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
                if (_termsError ?? _enrolleesError case final error?) ...[
                  const SizedBox(height: 8),
                  Text(error, style: const TextStyle(fontSize: 12, color: AppColors.error)),
                ],
                const SizedBox(height: 4),
                Row(children: [
                  Expanded(
                    child: _enrollees == null
                        ? const SizedBox.shrink()
                        : Text(
                            '${visible.length} shown · $unpaid not paid',
                            key: const ValueKey('enrollees_count'),
                            style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
                          ),
                  ),
                  IconButton(
                    key: const ValueKey('refresh_enrollees'),
                    tooltip: 'Refresh',
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.refresh, size: 18),
                    onPressed: _loadingEnrollees || _loadingTerms
                        ? null
                        : _termId == null
                        ? _loadTerms
                        : _loadEnrollees,
                  ),
                ]),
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
            (_loadingEnrollees || _loadingTerms) && _enrollees == null
                ? 'Loading...'
                : _enrollees == null && (_termsError ?? _enrolleesError) != null
                    // A failed load is not an empty term: the reason is shown above the list.
                    ? 'The list could not be loaded.'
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
            : _error != null
            // The reason is shown above the list.
            ? 'The list could not be loaded.'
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
          onTap: () => _selectResult(s),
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
    final detailError = _detailError;
    if (detailError != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.error_outline, size: 44, color: AppColors.error),
              const SizedBox(height: 12),
              Text(
                detailError,
                key: const ValueKey('student_load_error'),
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 14, color: AppColors.textSecondary),
              ),
              const SizedBox(height: 16),
              OutlinedButton.icon(
                key: const ValueKey('retry_student'),
                onPressed: () => _select(student),
                icon: const Icon(Icons.refresh),
                label: const Text('Retry'),
              ),
            ],
          ),
        ),
      );
    }

    final hold = _openUnpaidHold;
    final held = hold != null;
    final others = _otherOpenHolds;
    // Amber for any open hold: green "Cleared" is said only when nothing stops them enrolling.
    final blocked = held || others.isNotEmpty;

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
              color: blocked ? AppColors.accentAmberLight : AppColors.accentGreenLight,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                  color: blocked ? AppColors.accentAmber : AppColors.accentGreenDark, width: 0.5),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(children: [
                  Icon(blocked ? Icons.pause_circle_filled : Icons.check_circle,
                      color: blocked ? AppColors.accentAmber : AppColors.accentGreenDark),
                  const SizedBox(width: 8),
                  Text(
                      held
                          ? 'On hold \u2014 unpaid balance'
                          : blocked
                              ? 'No unpaid balance hold'
                              : 'Cleared',
                      key: const ValueKey('hold_state'),
                      style: TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 15,
                          color: blocked ? const Color(0xFFB45309) : AppColors.accentGreenDark)),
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
                for (final h in others) ...[
                  const SizedBox(height: 8),
                  Text(
                    'Also on hold: ${h.reasonLabel}${h.note != null ? ' \u2014 ${h.note}' : ''}',
                    style: const TextStyle(fontSize: 13, color: AppColors.textPrimary),
                  ),
                  if (h.addedByName != null)
                    Text('Placed by ${h.addedByName}',
                        style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
                ],
              ],
            ),
          ),
          const SizedBox(height: 16),

          Text(
            held
                ? 'While this hold is open the student cannot enrol for next term, and this term\'s grades are hidden from them.'
                : others.isNotEmpty
                    ? 'This student has no unpaid balance hold, but another hold is open, so they cannot enrol until it is cleared.'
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

          KeyedSubtree(
            key: ValueKey('payment_term_gen_$_termPickerGen'),
            child: DropdownButtonFormField<String>(
              key: const ValueKey('payment_term'),
              initialValue: _termId,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Term', border: OutlineInputBorder()),
              items: [
                for (final t in _terms)
                  DropdownMenuItem(value: t.termId, child: Text(t.isActive ? '${t.label}  ·  current' : t.label)),
              ],
              // Switching term must show THAT term's record, not the last one typed.
              onChanged: _changeTerm,
            ),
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

/// The note asked for when placing or clearing a hold. Its own widget so the text box is
/// disposed with the dialog, after the closing animation, not while it still draws.
class _NoteDialog extends StatefulWidget {
  final String title;
  final String hint;
  final String confirmLabel;

  const _NoteDialog({required this.title, required this.hint, required this.confirmLabel});

  @override
  State<_NoteDialog> createState() => _NoteDialogState();
}

class _NoteDialogState extends State<_NoteDialog> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(widget.title),
        content: TextField(
          controller: _controller,
          autofocus: true,
          maxLength: 500,
          decoration: InputDecoration(hintText: widget.hint, border: const OutlineInputBorder()),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          FilledButton(
            onPressed: () => Navigator.pop(context, _controller.text.trim()),
            child: Text(widget.confirmLabel),
          ),
        ],
      );
}
