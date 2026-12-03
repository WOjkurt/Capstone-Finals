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
  List<EnrollmentHold> _studentHolds = const [];
  List<PaymentStatus> _studentPayments = const [];
  List<PaymentTerm> _terms = const [];
  bool _searching = false;
  bool _loadingHolds = false;
  bool _saving = false;
  String? _error;

  /// Whether this user may record anything. One getter, so no control can disagree with another.
  bool get _canRecord => widget.role == 7;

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
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _error = e.message);
    }
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _searchController.dispose();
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
                  final listWidth = constraints.maxWidth < 900
                      ? (constraints.maxWidth * 0.35).clamp(240.0, 320.0)
                      : 320.0;
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SizedBox(width: listWidth, child: _searchPanel()),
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

  Widget _searchPanel() {
    return Container(
      decoration: _panel,
      // The list runs to the panel's edge, so without this it paints over the rounded corners.
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Find a student', style: _sectionTitle),
                const SizedBox(height: 10),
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
                    '${_results.length} found',
                    style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
                  ),
                ],
              ],
            ),
          ),
          const Divider(height: 1, color: AppColors.border),
          Expanded(child: _resultsList()),
        ],
      ),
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

  Widget _detailPanel() {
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
