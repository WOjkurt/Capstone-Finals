import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../injection.dart';
import '../models/reenrollment_models.dart';
import '../repositories/reenrollment_repository.dart';
import '../theme/app_theme.dart';
import '../utils/error_handler.dart';
import 'widgets/enrollment_fields.dart';
import 'widgets/page_header.dart';

final _day = DateFormat('MMM d, yyyy');

// The fields themselves live in widgets/enrollment_fields.dart, shared with the public
// application form so the two cannot ask for different things. These names are kept so the
// rest of this file reads as it did.
typedef _Field = EnrollmentField;

const _personal = enrollmentPersonalFields;
const _address = enrollmentAddressFields;
const _schooling = enrollmentSchoolingFields;
const _family = enrollmentFamilyFields;
const _health = enrollmentHealthFields;
const _contactFields = enrollmentContactFields;
const _relations = enrollmentRelations;

/// Old students enroll for the next term here, with last time's information already filled in.
class EnrollmentView extends StatefulWidget {
  final ReenrollmentRepository? repository;

  const EnrollmentView({super.key, this.repository});

  @override
  State<EnrollmentView> createState() => _EnrollmentViewState();
}

class _EnrollmentViewState extends State<EnrollmentView> {
  late final ReenrollmentRepository _repo = widget.repository ?? getIt<ReenrollmentRepository>();
  final _formKey = GlobalKey<FormState>();

  ReenrollmentStatus? _status;
  String? _error;
  bool _editing = false;
  bool _sending = false;
  bool _confirmed = false;
  int? _yearLevel;
  int _step = 0;

  /// Shown in the bottom bar when Next finds a mistake (a pop-up message would cover the buttons).
  String? _stepError;
  bool _showProvincial = false;
  final Set<int> _openContacts = {};
  Map<String, dynamic> _form = {};
  Map<String, dynamic> _original = {};
  Map<int, Map<String, dynamic>> _contacts = {};
  Map<int, Map<String, dynamic>> _originalContacts = {};

  static const _steps = ['Personal information', 'Contact and address', 'Parents and guardian', 'Schooling and family', 'Review and send'];
  static const _reviewStep = 4;

  // "provBarangay", "provZipCode"... but not "province", which is part of the main address.
  static final _isProvincial = RegExp(r'^prov[A-Z]');
  static final _mainAddress = _address.where((f) => !_isProvincial.hasMatch(f.key)).toList();
  static final _provincial = _address.where((f) => _isProvincial.hasMatch(f.key)).toList();

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _error = null;
      _status = null;
    });
    try {
      final s = await _repo.status();
      if (!mounted) return;
      setState(() {
        _status = s;
        _editing = false;
        _confirmed = false;
        _step = 0;
        _stepError = null;
        _openContacts.clear();
        _form = Map.of(s.form ?? {});
        _original = Map.of(s.form ?? {});
        _showProvincial = _provincial.any((f) => _text(_form[f.key]).isNotEmpty);
        _contacts = {for (final c in s.contacts) (c['relationType'] as num).toInt(): Map.of(c)};
        _originalContacts = {for (final c in s.contacts) (c['relationType'] as num).toInt(): Map.of(c)};
        // A relation with nothing on file still gets a card, so the student can supply it. The
        // office holds no parent or guardian for ANY imported student, and until this the form
        // drew only the contacts it already had -- which for them was none, with no way to add
        // one. _originalContacts deliberately keeps only the real ones, so an untouched blank
        // card does not count as a change.
        for (final type in _relations.keys) {
          _contacts.putIfAbsent(type, () => <String, dynamic>{'relationType': type});
        }
        _yearLevel = s.yearLevelChoices.contains(s.currentYearLevel)
            ? s.currentYearLevel
            : (s.yearLevelChoices.isEmpty ? null : s.yearLevelChoices.first);
      });
    } catch (e) {
      if (mounted) setState(() => _error = e is ApiException ? e.message : 'Could not load enrollment. $e');
    }
  }

  /// What is wrong with a value, or null. Used by the fields and to check hidden fields before Next.
  static String? _problem(_Field f, Object? raw) => fieldProblem(f, raw);

  /// Checks this step only. Fields folded away (provincial address, a parent's card) are opened first
  /// when they have a mistake, so the student sees it.
  Future<void> _next() async {
    if (_step == 1 && _provincial.any((f) => _problem(f, _form[f.key]) != null)) _showProvincial = true;
    if (_step == 2) {
      for (final type in _contacts.keys) {
        if (_hasContact(type) &&
            _contactFields.any((f) => _problem(f, _contacts[type]![f.key]) != null)) {
          _openContacts.add(type);
        }
      }
      // Asked for, not demanded. Kurt's decision, 2026-12-05: a student who does not want to
      // give a parent or guardian may go on without one.
      //
      // The office holds no contacts at all for the 279 imported students, and this form is the
      // only route by which any ever arrive -- so a student who gives up at this step costs more
      // than one who skips it. The per-card rule still stands below: a card half filled in is a
      // mistake, a card left alone is a choice.
    }
    setState(() {});
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted) return;
    if (!(_formKey.currentState?.validate() ?? true)) {
      setState(() => _stepError = 'Please fix the fields marked in red.');
      return;
    }
    _goTo(_step + 1);
  }

  void _back() => _goTo(_step - 1);

  void _goTo(int step) => setState(() {
        _step = step;
        _stepError = null;
      });

  Future<void> _cancel() async {
    if (_changedItems.isNotEmpty) {
      final leave = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Leave without sending?'),
          content: const Text('Your changes will not be saved.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Keep editing')),
            TextButton(
              key: const ValueKey('confirm_leave_button'),
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Leave'),
            ),
          ],
        ),
      );
      if (leave != true) return;
    }
    await _load();
  }

  Future<void> _submit() async {
    final s = _status!;
    setState(() => _sending = true);
    try {
      final message = await _repo.submit(
        termId: s.termId!,
        yearLevel: _yearLevel!,
        form: _form,
        // A blank card is not a contact: the API requires a name and number on any it is sent.
        contacts: [
          for (final type in _contacts.keys.toList()..sort())
            if (_hasContact(type)) _contacts[type]!,
        ],
      );
      _snack(message);
      await _load();
    } catch (e) {
      _snack(e is ApiException ? e.message : 'Could not send. $e', error: true);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  void _snack(String text, {bool error = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(text), backgroundColor: error ? AppColors.error : AppColors.success),
    );
  }

  static String _text(Object? v) => fieldText(v);

  /// Whether the student has put anything in this contact's card.
  bool _hasContact(int type) =>
      _contactFields.any((f) => _text(_contacts[type]?[f.key]).isNotEmpty);

  /// Required only once they have started filling it in.
  List<_Field> _fieldsForContact(int type) =>
      _hasContact(type) ? _contactFields : enrollmentContactFieldsOptional;

  bool _changed(String key) => _text(_form[key]) != _text(_original[key]);

  bool _contactChanged(int type, String key) =>
      _text(_contacts[type]?[key]) != _text(_originalContacts[type]?[key]);

  bool _anyContactChange(int type) => _contactFields.any((f) => _contactChanged(type, f.key));

  /// Each change and the step it is on, for the review list.
  List<(String, int)> get _changedItems => [
        for (final f in _personal) if (_changed(f.key)) (f.label, 0),
        for (final f in _address) if (_changed(f.key)) (f.label, 1),
        for (final type in _relations.keys) if (_anyContactChange(type)) (_relations[type]!, 2),
        for (final f in [..._schooling, ..._family, ..._health]) if (_changed(f.key)) (f.label, 3),
      ];

  @override
  Widget build(BuildContext context) {
    final s = _status;
    if (_editing && s != null && s.state == ReenrollmentStatus.ready) return _wizard(s);
    return Scaffold(
      backgroundColor: AppColors.scaffoldBg,
      body: CustomScrollView(
        slivers: [
          SliverToBoxAdapter(
            child: PageHeader(
              title: 'Enrollment',
              onRefresh: _load,
              // This page has no pull-to-refresh, so keep the button on phones.
              collapseWhenEmptyOnPhone: false,
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
            sliver: SliverToBoxAdapter(
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 900),
                  child: _body(),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _body() {
    if (_error != null) {
      return _Notice(
        key: const ValueKey('enrollment_error'),
        icon: Icons.error_outline_rounded,
        color: AppColors.error,
        title: 'Could not load enrollment',
        lines: [_error!],
        action: OutlinedButton(onPressed: _load, child: const Text('Try again')),
      );
    }
    final s = _status;
    if (s == null) {
      return const Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator()));
    }
    switch (s.state) {
      case ReenrollmentStatus.closed:
        return const _Notice(
          key: ValueKey('enrollment_closed'),
          icon: Icons.event_busy_outlined,
          color: AppColors.textSecondary,
          title: 'Online enrollment is not open right now',
          lines: ['When the Registrar opens enrollment for the next term, you can enroll here.'],
        );
      case ReenrollmentStatus.notEligible:
        return _Notice(
          key: const ValueKey('enrollment_not_eligible'),
          icon: Icons.info_outline_rounded,
          color: const Color(0xFFB45309),
          title: 'You can\'t enroll online for ${s.termLabel ?? 'this term'}',
          lines: s.reasons,
        );
      case ReenrollmentStatus.onHold:
        return _Notice(
          key: const ValueKey('enrollment_on_hold'),
          icon: Icons.block_rounded,
          color: AppColors.error,
          title: 'You can\'t enroll yet',
          lines: [
            ...s.reasons,
            if (s.closesOn != null) 'Enrollment for ${s.termLabel} closes on ${_day.format(s.closesOn!)}.',
          ],
        );
      case ReenrollmentStatus.submitted:
        return _submitted(s);
      default:
        return _openBanner(s);
    }
  }

  Widget _openBanner(ReenrollmentStatus s) => Container(
        key: const ValueKey('enrollment_open_banner'),
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          color: AppColors.primaryLight,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: AppColors.primary),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Enrollment for ${s.termLabel} is open',
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppColors.primaryDark)),
            const SizedBox(height: 6),
            Text(
              [
                if (s.closesOn != null) 'You can enroll until ${_day.format(s.closesOn!)}.',
                'Your information${s.filledFromTerm != null ? ' from ${s.filledFromTerm}' : ''} is already filled in. '
                    'Check it, change what is different, and send it.',
              ].join(' '),
              style: const TextStyle(fontSize: 13, color: AppColors.textSecondary),
            ),
            const SizedBox(height: 14),
            FilledButton.icon(
              key: const ValueKey('start_enrollment_button'),
              icon: const Icon(Icons.how_to_reg_outlined, size: 18),
              label: Text('Enroll for ${s.termLabel}'),
              onPressed: () => setState(() => _editing = true),
            ),
          ],
        ),
      );

  Widget _submitted(ReenrollmentStatus s) {
    final approved = s.applicationStatus == 'Active' || s.applicationStatus == 'Approved';
    Widget step(String text, {required bool done, bool now = false}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 5),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(done ? Icons.check_circle_rounded : (now ? Icons.timelapse_rounded : Icons.radio_button_unchecked),
                  size: 18,
                  color: done ? AppColors.success : (now ? const Color(0xFFB45309) : AppColors.textMuted)),
              const SizedBox(width: 10),
              Expanded(
                child: Text(text,
                    style: TextStyle(
                        fontSize: 13, color: done || now ? AppColors.textPrimary : AppColors.textSecondary)),
              ),
            ],
          ),
        );
    return Container(
      key: const ValueKey('enrollment_submitted'),
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Enrollment for ${s.termLabel}',
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: approved ? AppColors.accentGreenLight : AppColors.accentAmberLight,
              borderRadius: BorderRadius.circular(20),
            ),
            child: Text(approved ? 'Approved by the Registrar' : 'Waiting for the Registrar',
                style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: approved ? AppColors.accentGreenDark : const Color(0xFFB45309))),
          ),
          const SizedBox(height: 12),
          step('Sent${s.submittedAt != null ? ' on ${_day.format(s.submittedAt!.toLocal())}' : ''}', done: true),
          step('The Registrar checks your information', done: approved, now: !approved),
          step('The College Head prepares your study load', done: false, now: approved),
          step('Enrolled: your new classes appear under Schedule', done: false),
        ],
      ),
    );
  }

  // ── The step-by-step form ─────────────────────────────────────────────────

  Widget _wizard(ReenrollmentStatus s) {
    final last = _step == _reviewStep;
    return Scaffold(
      backgroundColor: AppColors.scaffoldBg,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            color: Colors.white,
            padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text('Enroll for ${s.termLabel}',
                          style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
                    ),
                    IconButton(
                      key: const ValueKey('cancel_enrollment_button'),
                      tooltip: 'Cancel',
                      icon: const Icon(Icons.close_rounded),
                      onPressed: _sending ? null : _cancel,
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text('Step ${_step + 1} of ${_steps.length} · ${_steps[_step]}',
                    key: const ValueKey('step_title'),
                    style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.primary)),
                const SizedBox(height: 8),
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    value: (_step + 1) / _steps.length,
                    minHeight: 6,
                    backgroundColor: AppColors.borderSubtle,
                  ),
                ),
              ],
            ),
          ),
          const Divider(height: 1, color: AppColors.border),
          Expanded(
            child: SingleChildScrollView(
              key: ValueKey('step_scroll_$_step'),
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 760),
                  child: Form(key: _formKey, child: _stepBody(s)),
                ),
              ),
            ),
          ),
          Container(
            decoration: const BoxDecoration(
              color: Colors.white,
              border: Border(top: BorderSide(color: AppColors.border)),
            ),
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
            child: SafeArea(
              top: false,
              child: LayoutBuilder(builder: (context, box) {
                // On a phone the main button fills the row (easy to reach with a thumb) and Back is an arrow.
                final narrow = box.maxWidth < 480;
                final Widget main = !last
                    ? FilledButton.icon(
                        key: const ValueKey('next_button'),
                        icon: const Icon(Icons.arrow_forward_rounded, size: 18),
                        label: const Text('Next'),
                        onPressed: _next,
                      )
                    : FilledButton.icon(
                        key: const ValueKey('send_enrollment_button'),
                        icon: _sending
                            ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                            : const Icon(Icons.send_rounded, size: 18),
                        label: const Text('Send enrollment'),
                        onPressed: _sending || !_confirmed || _yearLevel == null ? null : _submit,
                      );
                final buttons = Row(
                  children: [
                    if (_step > 0)
                      narrow
                          ? IconButton.outlined(
                              key: const ValueKey('back_button'),
                              tooltip: 'Back',
                              icon: const Icon(Icons.arrow_back_rounded),
                              onPressed: _sending ? null : _back,
                            )
                          : OutlinedButton.icon(
                              key: const ValueKey('back_button'),
                              icon: const Icon(Icons.arrow_back_rounded, size: 18),
                              label: const Text('Back'),
                              onPressed: _sending ? null : _back,
                            ),
                    if (narrow) ...[
                      if (_step > 0) const SizedBox(width: 10),
                      Expanded(child: main),
                    ] else ...[
                      const Spacer(),
                      main,
                    ],
                  ],
                );
                if (_stepError == null) return buttons;
                return Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Row(
                        key: const ValueKey('step_error'),
                        children: [
                          const Icon(Icons.error_outline_rounded, size: 16, color: AppColors.error),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(_stepError!,
                                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.error)),
                          ),
                        ],
                      ),
                    ),
                    buttons,
                  ],
                );
              }),
            ),
          ),
        ],
      ),
    );
  }

  /// The gap between one card and the next. It is the pause between subjects, so it is wider
  /// than any gap inside a card.
  static const _cardGap = SizedBox(height: 16);

  Widget _stepBody(ReenrollmentStatus s) => switch (_step) {
        0 => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              EnrollmentFormCard(
                accent: true,
                title: _steps[0],
                description: s.filledFromTerm != null
                    ? 'Filled in from your ${s.filledFromTerm} enrollment. Change only what is different.'
                    : 'We do not have your details on file yet, so please fill them in. '
                        'Your name and student number come from the Registrar and cannot be changed here.',
                descriptionKey: const ValueKey('filled_in_note'),
                child: _fields(_form, _personal, s.lockedFields, _changed),
              ),
            ],
          ),
        1 => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              EnrollmentFormCard(
                accent: true,
                title: _steps[1],
                description: 'Where you live now and how we can reach you.',
                child: _fields(_form, _mainAddress, s.lockedFields, _changed),
              ),
              _cardGap,
              if (_showProvincial)
                EnrollmentFormCard(
                  title: 'Provincial address',
                  description: 'Only if your home province address is different.',
                  child: _fields(_form, _provincial, s.lockedFields, _changed),
                )
              else
                EnrollmentFormCard(
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      key: const ValueKey('add_provincial_address'),
                      icon: const Icon(Icons.add_rounded, size: 18),
                      label: const Text('Add a provincial address'),
                      onPressed: () => setState(() => _showProvincial = true),
                    ),
                  ),
                ),
            ],
          ),
        2 => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              EnrollmentFormCard(
                accent: true,
                title: _steps[2],
                description: _originalContacts.isEmpty
                    ? 'We have no parent or guardian on file for you. Please add anyone we should '
                        'contact about you. You can continue without this.'
                    : 'Who we contact about you. Open each one to check their details.',
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [for (final type in _relations.keys) _contactCard(type)],
                ),
              ),
            ],
          ),
        3 => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              EnrollmentFormCard(
                accent: true,
                title: 'Schooling before DBTC',
                description: s.isFirstForm
                    ? 'We have none of this on file for you. Fill in what you can remember.'
                    : 'What the Registrar has on record. Ask the office to correct anything wrong.',
                child: _fields(_form, _schooling, s.lockedFields, _changed, prefix: 's'),
              ),
              _cardGap,
              EnrollmentFormCard(
                title: 'Family',
                child: _fields(_form, _family, s.lockedFields, _changed),
              ),
              _cardGap,
              EnrollmentFormCard(
                title: 'Health',
                description: 'Leave empty what does not apply to you.',
                child: _fields(_form, _health, s.lockedFields, _changed),
              ),
            ],
          ),
        _ => _review(s),
      };

  Widget _contactCard(int type) {
    final c = _contacts[type]!;
    final open = _openContacts.contains(type);
    final changed = _anyContactChange(type);
    final given = _hasContact(type);
    return Container(
      key: ValueKey('contact_card_$type'),
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
      decoration: _card.copyWith(
        border: Border.all(color: changed ? const Color(0xFFF59E0B) : AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(_relations[type]! + (changed ? '  ·  changed' : ''),
                        style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: changed ? const Color(0xFFB45309) : AppColors.textSecondary)),
                    const SizedBox(height: 2),
                    Text(
                      given ? [_text(c['firstName']), _text(c['middleName']), _text(c['lastName'])].where((s) => s.isNotEmpty).join(' ') : 'Not given',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        fontStyle: given ? FontStyle.normal : FontStyle.italic,
                        color: given ? AppColors.textPrimary : AppColors.textMuted,
                      ),
                    ),
                    if (_text(c['contactNo']).isNotEmpty)
                      Text(_text(c['contactNo']), style: const TextStyle(fontSize: 13, color: AppColors.textSecondary)),
                  ],
                ),
              ),
              TextButton(
                key: ValueKey('edit_contact_$type'),
                onPressed: () => setState(() => open ? _openContacts.remove(type) : _openContacts.add(type)),
                child: Text(open
                    ? 'Done'
                    : given
                        ? 'Edit'
                        : 'Add'),
              ),
            ],
          ),
          if (open) ...[
            const SizedBox(height: 10),
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: _fields(c, _fieldsForContact(type), const {}, (k) => _contactChanged(type, k),
                  prefix: 'c$type'),
            ),
          ],
        ],
      ),
    );
  }

  Widget _review(ReenrollmentStatus s) {
    final changes = _changedItems;
    Widget row(String label, String value) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(width: 90, child: Text(label, style: const TextStyle(fontSize: 13, color: AppColors.textSecondary))),
              Expanded(child: Text(value, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600))),
            ],
          ),
        );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.all(14),
          decoration: _card,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              row('Course', s.programName ?? s.programCode ?? '—'),
              row('Term', s.termLabel ?? '—'),
              const SizedBox(height: 10),
              DropdownButtonFormField<int>(
                key: const ValueKey('year_level_field'),
                initialValue: _yearLevel,
                decoration: const InputDecoration(labelText: 'Year level', border: OutlineInputBorder()),
                items: [for (final y in s.yearLevelChoices) DropdownMenuItem(value: y, child: Text('Year $y'))],
                onChanged: (v) => setState(() => _yearLevel = v),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        Container(
          key: const ValueKey('changes_card'),
          padding: const EdgeInsets.fromLTRB(14, 12, 6, 8),
          decoration: _card,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text('What you changed', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
              const SizedBox(height: 6),
              if (changes.isEmpty)
                const Padding(
                  padding: EdgeInsets.only(bottom: 6),
                  child: Text('Nothing. Your information is the same as last time.',
                      style: TextStyle(fontSize: 13, color: AppColors.textSecondary)),
                ),
              for (final (label, step) in changes)
                InkWell(
                  key: ValueKey('change_$label'),
                  onTap: () => _goTo(step),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Row(
                      children: [
                        const Icon(Icons.edit_note_rounded, size: 18, color: Color(0xFFB45309)),
                        const SizedBox(width: 8),
                        Expanded(child: Text(label, style: const TextStyle(fontSize: 14))),
                        Text(_steps[step], style: const TextStyle(fontSize: 12, color: AppColors.textMuted)),
                        const Icon(Icons.chevron_right_rounded, color: AppColors.textMuted),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        CheckboxListTile(
          key: const ValueKey('confirm_checkbox'),
          contentPadding: EdgeInsets.zero,
          controlAffinity: ListTileControlAffinity.leading,
          value: _confirmed,
          onChanged: (v) => setState(() => _confirmed = v ?? false),
          title: const Text('I checked my information and it is correct.', style: TextStyle(fontSize: 14)),
        ),
      ],
    );
  }

  static final _card = BoxDecoration(
    color: Colors.white,
    borderRadius: BorderRadius.circular(10),
    border: Border.all(color: AppColors.border),
  );

  /// A responsive grid: one column on phones, two or three on wider screens.
  Widget _fields(Map<String, dynamic> data, List<_Field> fields, Set<String> locked, bool Function(String) changed,
      {String prefix = 'f'}) =>
      EnrollmentFieldGrid(
        data: data,
        fields: fields,
        locked: locked,
        changed: changed,
        prefix: prefix,
        onChanged: (key, value) => setState(() => data[key] = value),
      );
}

/// A short message card: closed, can't enroll yet, or an error.
class _Notice extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String title;
  final List<String> lines;
  final Widget? action;

  const _Notice({super.key, required this.icon, required this.color, required this.title, required this.lines, this.action});

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: AppColors.border),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: color, size: 26),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 6),
                  for (final l in lines)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: Text(l, style: const TextStyle(fontSize: 13, color: AppColors.textSecondary)),
                    ),
                  if (action != null) ...[const SizedBox(height: 8), action!],
                ],
              ),
            ),
          ],
        ),
      );
}
