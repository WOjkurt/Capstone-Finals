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
/// enrollment as a side effect of ticking a box. The Registrar reaches the same screen read-write
/// and sees exactly what Accounting entered.
class AccountingView extends StatefulWidget {
  const AccountingView({super.key});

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

  Future<void> _search(String query) async {
    setState(() {
      _searching = true;
      _error = null;
    });
    try {
      final results = await _accounting.searchStudents(query);
      if (!mounted) return;
      setState(() => _results = results);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _searching = false);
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

  void _toast(String message, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(message),
      backgroundColor: isError ? Colors.red.shade700 : AppColors.accentGreenDark,
    ));
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const PageHeader(
          title: 'Student accounts',
          subtitle: 'Place or clear an unpaid balance hold. The Registrar decides what happens next.',
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: TextField(
            controller: _searchController,
            onSubmitted: _search,
            decoration: InputDecoration(
              hintText: 'Search by name or student number',
              prefixIcon: const Icon(Icons.search),
              border: const OutlineInputBorder(),
              suffixIcon: _searching
                  ? const Padding(
                      padding: EdgeInsets.all(12),
                      child: SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
                    )
                  : IconButton(
                      icon: const Icon(Icons.arrow_forward),
                      onPressed: () => _search(_searchController.text),
                    ),
            ),
          ),
        ),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 12, 24, 0),
            child: Text(_error!, style: TextStyle(color: Colors.red.shade700)),
          ),
        const SizedBox(height: 12),
        Expanded(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(flex: 2, child: _resultsList()),
              const VerticalDivider(width: 1),
              Expanded(flex: 3, child: _detailPanel()),
            ],
          ),
        ),
      ],
    );
  }

  Widget _resultsList() {
    if (_results.isEmpty && !_searching) {
      return const Center(child: Text('No students found.'));
    }
    return ListView.builder(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      itemCount: _results.length,
      itemBuilder: (context, i) {
        final s = _results[i];
        final selected = _selected?.userId == s.userId;
        return ListTile(
          selected: selected,
          selectedTileColor: AppColors.primaryLight,
          title: Text('${s.lastname}, ${s.firstname}'),
          subtitle: Text([
            if (s.studentId != null && s.studentId!.isNotEmpty) s.studentId!,
            if (s.programCode != null) s.programCode!,
            if (s.yearLevel != null) 'Year ${s.yearLevel}',
          ].join(' · ')),
          onTap: () => _select(s),
        );
      },
    );
  }

  Widget _detailPanel() {
    final student = _selected;
    if (student == null) {
      return const Center(child: Text('Select a student.'));
    }
    if (_loadingHolds) {
      return const Center(child: CircularProgressIndicator());
    }

    final hold = _openUnpaidHold;
    final held = hold != null;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('${student.firstname} ${student.lastname}',
              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w600)),
          const SizedBox(height: 4),
          Text([
            if (student.studentId != null && student.studentId!.isNotEmpty) student.studentId!,
            if (student.programCode != null) student.programCode!,
            if (student.yearLevel != null) 'Year ${student.yearLevel}',
          ].join(' · '), style: const TextStyle(color: AppColors.textSecondary)),
          const SizedBox(height: 24),

          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: held ? AppColors.accentAmberLight : AppColors.accentGreenLight,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(children: [
                  Icon(held ? Icons.pause_circle_filled : Icons.check_circle,
                      color: held ? AppColors.accentAmber : AppColors.accentGreenDark),
                  const SizedBox(width: 8),
                  Text(held ? 'On hold — unpaid balance' : 'Cleared',
                      style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 16)),
                ]),
                if (held) ...[
                  const SizedBox(height: 8),
                  if (hold.note != null) Text(hold.note!),
                  if (hold.addedByName != null)
                    Text('Placed by ${hold.addedByName}', style: const TextStyle(fontSize: 12)),
                ],
              ],
            ),
          ),
          const SizedBox(height: 16),

          Text(
            held
                ? 'While this hold is open the student cannot enrol for next term, and this term\'s grades are hidden from them.'
                : 'This student has no unpaid balance hold. They can enrol and see their grades as normal.',
            style: const TextStyle(color: AppColors.textSecondary),
          ),
          const SizedBox(height: 24),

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
              child: Text('Payment status', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 16)),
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
            onChanged: (v) => setState(() => _form = v),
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
            onChanged: (v) => setState(() => _plan = v),
          ),
          const SizedBox(height: 4),

          CheckboxListTile(
            key: const ValueKey('enrollment_fee_paid'),
            value: _feePaid,
            onChanged: (v) => setState(() => _feePaid = v ?? false),
            title: const Text('Enrollment fee paid'),
            controlAffinity: ListTileControlAffinity.leading,
            contentPadding: EdgeInsets.zero,
            dense: true,
          ),

          TextField(
            controller: _noteController,
            maxLength: 500,
            decoration: const InputDecoration(
              labelText: 'Note (optional)',
              hintText: 'e.g. second instalment due January',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 8),

          Row(children: [
            FilledButton.icon(
              key: const ValueKey('save_payment'),
              onPressed: _saving || _termId == null ? null : _savePayment,
              icon: _saving
                  ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.save_outlined),
              label: Text(recorded == null ? 'Record payment' : 'Update'),
            ),
            const SizedBox(width: 12),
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
