import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../models/public_enrollment_models.dart';
import '../repositories/public_enrollment_repository.dart';
import '../theme/app_theme.dart';
import '../utils/error_handler.dart';
import 'widgets/enrollment_fields.dart';
import 'widgets/enrollment_wizard.dart';

final _day = DateFormat('MMM d, yyyy');

/// Applying to DBTC with no account — what the Google Form used to be.
///
/// Reached from the sign-in page, because the people who need it cannot sign in: they have no
/// account yet, and will not have one until the Registrar processes what they send here.
/// Submitting creates no account and grants nothing. It adds an unprocessed response to the
/// Registrar's queue, which is exactly where a Google Forms submission landed.
///
/// It is laid out like re-enrollment, step by step, from the same parts
/// (widgets/enrollment_wizard.dart): a new student and a returning one see one school's form.
///
/// The reference shown at the end is also emailed to the address they gave. When that email
/// could not be sent, the screen says so, so nobody sits waiting for one.
class ApplyView extends StatefulWidget {
  final PublicEnrollmentRepository repository;
  final VoidCallback onBackToSignIn;

  const ApplyView({super.key, required this.repository, required this.onBackToSignIn});

  @override
  State<ApplyView> createState() => _ApplyViewState();
}

class _ApplyViewState extends State<ApplyView> {
  final _formKey = GlobalKey<FormState>();

  PublicEnrollmentStatus? _status;
  PublicEnrollmentReceipt? _receipt;
  DateTime? _sentAt;
  String? _loadError;
  bool _loading = true;
  bool _sending = false;

  bool _editing = false;
  int _step = 0;
  bool _confirmed = false;
  String? _stepError;
  bool _showProvincial = false;
  final Set<int> _openContacts = {};

  int _kind = ApplicantKinds.newStudent;
  String _email = '';
  String? _course;

  final Map<String, dynamic> _form = {};
  final Map<int, Map<String, dynamic>> _contacts = {
    for (final type in enrollmentRelations.keys) type: <String, dynamic>{}
  };

  static const _steps = [
    'Course',
    'Personal information',
    'Contact and address',
    'Parents and guardian',
    'Schooling and family',
    'Review and send',
  ];

  /// The same questions as re-enrollment, except that a name is required here. For a returning
  /// student the name comes locked from the Registrar; an applicant is the only source of it, and
  /// the server refuses an application without one.
  static final _personal = [
    for (final f in enrollmentPersonalFields)
      f.key == 'lastName' || f.key == 'firstName'
          ? EnrollmentField(f.key, f.label, required: true)
          : f,
  ];

  // "provBarangay", "provZipCode"... but not "province", which is part of the main address.
  static final _isProvincial = RegExp(r'^prov[A-Z]');
  static final _mainAddress = enrollmentAddressFields.where((f) => !_isProvincial.hasMatch(f.key)).toList();
  static final _provincial = enrollmentAddressFields.where((f) => _isProvincial.hasMatch(f.key)).toList();

  /// Schooling before DBTC. A transferee is also asked where they are coming from.
  static const _schooling = [
    EnrollmentField('lastSchoolAttended', 'Last school attended', required: true, wide: true),
    EnrollmentField('schoolAddress', 'School address', wide: true),
    EnrollmentField('programTrackStrand', 'Track / strand'),
    EnrollmentField('yearGraduated', 'Year of last school attended', required: true, schoolYear: true),
  ];

  static const _transferring = [
    EnrollmentField('previousCollege', 'Previous college', required: true, wide: true),
    EnrollmentField('previousCourse', 'Previous course', required: true, wide: true),
    // Capital D: the key the rest of the system uses for this is previousStudentID.
    EnrollmentField('previousStudentID', 'Previous student number'),
  ];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _loadError = null;
    });
    try {
      final status = await widget.repository.status();
      if (!mounted) return;
      setState(() {
        _status = status;
        _loading = false;
      });
    } catch (e, st) {
      if (!mounted) return;
      setState(() {
        _loadError = getFriendlyErrorMessage(e, st);
        _loading = false;
      });
    }
  }

  bool get _isTransferee => _kind == ApplicantKinds.transferee;

  List<EnrollmentField> get _schoolingFields => [..._schooling, if (_isTransferee) ..._transferring];

  void _snack(String text, {bool error = false}) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(text),
        backgroundColor: error ? AppColors.error : AppColors.success,
      ));
  }

  // ── Moving between steps ─────────────────────────────────────────────────

  /// Checks this step only. Fields folded away (provincial address, a parent's card) are opened
  /// first when they hold a mistake, so the applicant sees it.
  Future<void> _next() async {
    if (_step == 2 && _provincial.any((f) => fieldProblem(f, _form[f.key]) != null)) _showProvincial = true;
    if (_step == 3) {
      for (final type in _contacts.keys) {
        if (enrollmentContactFieldsFor(type).any((f) => fieldProblem(f, _contacts[type]![f.key]) != null)) {
          _openContacts.add(type);
        }
      }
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

  bool get _anythingTyped =>
      _email.trim().isNotEmpty ||
      _course != null ||
      _form.values.any((v) => fieldText(v).isNotEmpty) ||
      _contacts.values.any(_hasAnswers);

  /// Back to the start, asking first if anything has been typed: nothing is kept.
  Future<void> _cancel() async {
    if (_anythingTyped) {
      final leave = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Leave without sending?'),
          content: const Text('Your answers will not be saved.'),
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
    if (!mounted) return;
    setState(() {
      _editing = false;
      _step = 0;
      _confirmed = false;
      _stepError = null;
      _showProvincial = false;
      _openContacts.clear();
      _kind = ApplicantKinds.newStudent;
      _email = '';
      _course = null;
      _form.clear();
      for (final c in _contacts.values) {
        c.clear();
      }
    });
  }

  Future<void> _submit() async {
    setState(() => _sending = true);
    try {
      final receipt = await widget.repository.submit(
        email: _email.trim(),
        form: {
          ..._form,
          'studentType': _kind,
          'incomingCourse': _course,
        },
        contacts: [
          for (final entry in _contacts.entries)
            if (_hasAnswers(entry.value)) {...entry.value, 'relationType': entry.key}
        ],
      );
      if (!mounted) return;
      setState(() {
        _receipt = receipt;
        _sentAt = DateTime.now();
        _sending = false;
      });
    } catch (e, st) {
      if (!mounted) return;
      setState(() => _sending = false);
      _snack(getFriendlyErrorMessage(e, st), error: true);
    }
  }

  /// The guardian's "I live with them" box is ignored here: on its own it names nobody, and a box
  /// ticked and then unticked would otherwise make an empty card look filled in.
  static bool _hasAnswers(Map<String, dynamic> contact) => contact.entries
      .any((e) => e.key != guardianLivesWithKey && fieldText(e.value).isNotEmpty);

  void _set(String key, Object? value) => setState(() => _form[key] = value);

  /// The same rule the server applies, so the page cannot accept an address the submission will
  /// then be refused for. A name, an @, and a domain with a dot in it — nothing clever, because
  /// the real test of an address is whether the Registrar's reply arrives.
  static final _email_ = RegExp(r'^[^@\s]+@[^@\s.]+(\.[^@\s.]+)+$');

  bool get _emailLooksRight => _email_.hasMatch(_email.trim());

  // ── Pages ────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final status = _status;
    if (_editing && _receipt == null && status != null && status.isOpen) return _wizard(status);
    return Scaffold(
      backgroundColor: AppColors.scaffoldBg,
      appBar: AppBar(
        backgroundColor: AppColors.cardBg,
        foregroundColor: AppColors.textPrimary,
        elevation: 0,
        title: const Text('Enroll at DBTC-Cebu', style: TextStyle(fontWeight: FontWeight.w700)),
        leading: IconButton(
          key: const ValueKey('apply_back_button'),
          icon: const Icon(Icons.arrow_back),
          tooltip: 'Back to sign in',
          onPressed: widget.onBackToSignIn,
        ),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 900),
            child: _body(),
          ),
        ),
      ),
    );
  }

  Widget _body() {
    if (_loading) {
      return const Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator()));
    }
    if (_loadError != null) {
      return EnrollmentNotice(
        key: const ValueKey('apply_load_error'),
        icon: Icons.wifi_off_rounded,
        color: AppColors.error,
        title: 'Could not check whether enrollment is open',
        lines: [_loadError!],
        action: OutlinedButton(onPressed: _load, child: const Text('Try again')),
      );
    }
    if (_receipt != null) return _submitted(_receipt!);

    final status = _status!;
    if (!status.isOpen) {
      return const EnrollmentNotice(
        key: ValueKey('apply_closed'),
        icon: Icons.event_busy_outlined,
        color: AppColors.textSecondary,
        title: 'Online enrollment is closed right now',
        lines: [
          'Applications open when the Registrar opens the next enrollment period. '
              'Please check back then, or visit the Registrar\'s Office.',
        ],
      );
    }
    return EnrollmentOpenBanner(
      key: const ValueKey('apply_open_banner'),
      title: 'Enrollment for ${status.termLabel ?? 'the coming term'} is open',
      lines: [
        [
          if (status.closesOn != null) 'You can apply until ${_day.format(status.closesOn!)}.',
          'The form has ${_steps.length} short steps, and you can go back to any of them before you send it.',
        ].join(' '),
        'Already studying at DBTC? Sign in instead — your details are already on file.',
      ],
      button: FilledButton.icon(
        key: const ValueKey('start_application_button'),
        icon: const Icon(Icons.how_to_reg_outlined, size: 18),
        label: Text('Apply for ${status.termLabel ?? 'the coming term'}'),
        onPressed: () => setState(() => _editing = true),
      ),
    );
  }

  /// After sending: laid out like re-enrollment's "sent" card, with the reference added.
  Widget _submitted(PublicEnrollmentReceipt receipt) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            key: const ValueKey('apply_submitted'),
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: AppColors.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Application for ${receipt.termLabel}',
                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                const SizedBox(height: 8),
                const EnrollmentStatusChip('Waiting for the Registrar', good: false),
                const SizedBox(height: 14),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: AppColors.primaryLight,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Your reference',
                          style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.primaryDark)),
                      const SizedBox(height: 4),
                      SelectableText(
                        receipt.reference,
                        key: const ValueKey('apply_reference'),
                        style: const TextStyle(
                            fontFamily: 'monospace', fontSize: 26, fontWeight: FontWeight.w700, letterSpacing: 2),
                      ),
                      const SizedBox(height: 6),
                      // Said outright either way, because an applicant who expects an email will
                      // sit waiting for one.
                      Text(
                        receipt.emailed
                            ? 'We have emailed this to ${_email.trim()}. Quote it if you need to ask about your application.'
                            : 'Write this down. We could not email it to you, so this is your only record '
                                'of having applied — quote it if you need to ask about your application.',
                        key: const ValueKey('apply_receipt_note'),
                        style: const TextStyle(fontSize: 13, color: AppColors.textSecondary),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                EnrollmentProgressStep(
                    'Sent${_sentAt != null ? ' on ${_day.format(_sentAt!)}' : ''}', done: true),
                const EnrollmentProgressStep('The Registrar reviews your application', done: false, now: true),
                const EnrollmentProgressStep(
                    'The Registrar contacts you on the email and mobile number you gave', done: false),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              key: const ValueKey('apply_done_button'),
              onPressed: widget.onBackToSignIn,
              icon: const Icon(Icons.arrow_back),
              label: const Text('Back to sign in'),
            ),
          ),
        ],
      );

  // ── The step-by-step form ────────────────────────────────────────────────

  Widget _wizard(PublicEnrollmentStatus status) => EnrollmentWizard(
        title: 'Apply for ${status.termLabel ?? 'the coming term'}',
        steps: _steps,
        step: _step,
        cancelKey: const ValueKey('cancel_application_button'),
        onCancel: _cancel,
        onBack: _back,
        onNext: _next,
        sending: _sending,
        stepError: _stepError,
        formKey: _formKey,
        sendButton: FilledButton.icon(
          key: const ValueKey('apply_submit_button'),
          icon: _sending
              ? const SizedBox(
                  width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
              : const Icon(Icons.send_rounded, size: 18),
          label: Text(_sending ? 'Sending…' : 'Send my application'),
          onPressed: _sending || !_confirmed ? null : _submit,
        ),
        child: _stepBody(status),
      );

  /// The gap between one card and the next. It is the pause between subjects, so it is wider
  /// than any gap inside a card.
  static const _cardGap = SizedBox(height: 16);

  Widget _stepBody(PublicEnrollmentStatus status) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: switch (_step) {
          0 => [
              EnrollmentFormCard(
                accent: true,
                title: 'Course',
                description: 'Which course you are applying for, and how you are joining DBTC.',
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _kindPicker(),
                    const SizedBox(height: 16),
                    _coursePicker(status.programs),
                    // The Google Form asked everyone for an incoming year level. A first-year's
                    // answer can only be 1, so only a transferee is asked — and the Registrar
                    // decides in the end anyway, once they know which credits are granted.
                    if (_isTransferee) ...[
                      const SizedBox(height: 16),
                      _yearLevelPicker(),
                    ],
                  ],
                ),
              ),
            ],
          1 => [
              EnrollmentFormCard(
                accent: true,
                title: _steps[1],
                description: 'About you. Questions marked * must be answered.',
                child: _fields(_form, _personal, 'apply'),
              ),
            ],
          2 => [
              EnrollmentFormCard(
                accent: true,
                title: _steps[2],
                description: 'Where you live now and how the Registrar can reach you.',
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _emailQuestion(),
                    const SizedBox(height: 18),
                    _fields(_form, _mainAddress, 'apply'),
                  ],
                ),
              ),
              _cardGap,
              if (_showProvincial)
                EnrollmentFormCard(
                  title: 'Provincial address',
                  description: 'Only if your home province address is different.',
                  child: _fields(_form, _provincial, 'apply'),
                )
              else
                EnrollmentFormCard(
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      key: const ValueKey('apply_add_provincial_address'),
                      icon: const Icon(Icons.add_rounded, size: 18),
                      label: const Text('Add a provincial address'),
                      onPressed: () => setState(() => _showProvincial = true),
                    ),
                  ),
                ),
            ],
          3 => [
              EnrollmentFormCard(
                accent: true,
                title: _steps[3],
                description: 'Who the Registrar contacts if they cannot reach you. '
                    'Please give at least one, but you can continue without this.',
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [for (final type in enrollmentRelations.keys) _contactCard(type)],
                ),
              ),
            ],
          4 => [
              EnrollmentFormCard(
                accent: true,
                title: 'Schooling before DBTC',
                description: _isTransferee
                    ? 'Your last school, and the college you are transferring from.'
                    : 'The last school you attended.',
                child: _fields(_form, _schoolingFields, 'apply'),
              ),
              _cardGap,
              EnrollmentFormCard(
                title: 'Family',
                description: 'Optional. Used by the guidance office, not for admission.',
                child: _fields(_form, enrollmentFamilyFields, 'apply'),
              ),
              _cardGap,
              EnrollmentFormCard(
                title: 'Health',
                description: 'Optional. Leave empty what does not apply to you.',
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // The Google Form asked a new applicant for these three as checkbox lists,
                    // and the Registrar's processing screen offers the same choices.
                    _checklist('Conditions you have now', presentConditionChoices, 'presentMedicalConditions'),
                    _checklist('Conditions you have had before', pastHistoryChoices, 'pastMedicalHistory'),
                    _checklist('Vaccinations you have had', immunizationChoices, 'immunizationHistory'),
                    _fields(_form, enrollmentHealthFields, 'apply'),
                  ],
                ),
              ),
            ],
          _ => [_review(status)],
        },
      );

  Widget _fields(Map<String, dynamic> data, List<EnrollmentField> fields, String prefix,
          {void Function(String key, Object? value)? onChanged}) =>
      EnrollmentFieldGrid(
        data: data,
        fields: fields,
        prefix: prefix,
        onChanged: onChanged ?? _set,
      );

  Widget _kindPicker() => EnrollmentQuestion(
        key: const ValueKey('q_apply_kind'),
        // The office's own word for this, and the same one the Registrar's screens use.
        label: 'Applicant type',
        required: true,
        help: 'Already studying at DBTC? Sign in instead — your details are already on file.',
        child: Align(
          alignment: Alignment.centerLeft,
          child: SegmentedButton<int>(
            key: const ValueKey('apply_kind_picker'),
            showSelectedIcon: false,
            style: ButtonStyle(
              // Material's own segmented colours are a lavender that belongs to no other part
              // of this school's software. These are the same blue as everything else.
              backgroundColor: WidgetStateProperty.resolveWith((states) =>
                  states.contains(WidgetState.selected) ? AppColors.primary : AppColors.cardBg),
              foregroundColor: WidgetStateProperty.resolveWith((states) =>
                  states.contains(WidgetState.selected) ? Colors.white : AppColors.textSecondary),
              side: WidgetStateProperty.all(const BorderSide(color: AppColors.border)),
              textStyle: WidgetStateProperty.all(const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
              padding: WidgetStateProperty.all(const EdgeInsets.symmetric(horizontal: 18, vertical: 12)),
              shape: WidgetStateProperty.all(RoundedRectangleBorder(borderRadius: BorderRadius.circular(6))),
            ),
            segments: const [
              ButtonSegment(
                value: ApplicantKinds.newStudent,
                label: Text('New student'),
                icon: Icon(Icons.person_add_alt_rounded, size: 18),
              ),
              ButtonSegment(
                value: ApplicantKinds.transferee,
                label: Text('Transferring in'),
                icon: Icon(Icons.swap_horiz_rounded, size: 18),
              ),
            ],
            selected: {_kind},
            // Answers that belong only to a transferee are dropped on the way back, not just
            // hidden. Left in, they would reach the Registrar as a first-year with a previous
            // college and a year level of 3 -- which reads like somebody with credits to record.
            onSelectionChanged: (s) => setState(() {
              _kind = s.first;
              if (_kind != ApplicantKinds.transferee) {
                for (final field in _transferring) {
                  _form.remove(field.key);
                }
                _form.remove('yearLevel');
              }
            }),
          ),
        ),
      );

  Widget _coursePicker(List<PublicProgram> programs) => EnrollmentQuestion(
        key: const ValueKey('q_apply_course'),
        label: 'Course you are applying for',
        required: true,
        child: DropdownButtonFormField<String>(
          key: const ValueKey('apply_course_picker'),
          initialValue: _course,
          isExpanded: true,
          decoration: enrollmentInputDecoration(hintText: 'Choose a course'),
          items: [
            for (final p in programs)
              DropdownMenuItem(value: p.programCode, child: Text(p.label, overflow: TextOverflow.ellipsis)),
          ],
          validator: (v) => (v == null || v.isEmpty) ? 'Choose a course' : null,
          onChanged: (v) => setState(() => _course = v),
        ),
      );

  Widget _yearLevelPicker() => EnrollmentQuestion(
        key: const ValueKey('q_apply_year_level'),
        label: 'Year level you are entering',
        help: 'Your best idea of it. The Registrar confirms this from your credits.',
        child: DropdownButtonFormField<int>(
          key: const ValueKey('apply_year_level_picker'),
          initialValue: _form['yearLevel'] as int?,
          isExpanded: true,
          decoration: enrollmentInputDecoration(),
          items: const [
            DropdownMenuItem(value: 1, child: Text('1st year')),
            DropdownMenuItem(value: 2, child: Text('2nd year')),
            DropdownMenuItem(value: 3, child: Text('3rd year')),
            DropdownMenuItem(value: 4, child: Text('4th year')),
          ],
          onChanged: (v) => _set('yearLevel', v),
        ),
      );

  Widget _emailQuestion() => EnrollmentQuestion(
        key: const ValueKey('q_apply_email'),
        label: 'Your email address',
        required: true,
        help: 'The Registrar replies here, and we email your reference to it. Use one you check.',
        child: TextFormField(
          key: const ValueKey('apply_email'),
          initialValue: _email,
          decoration: enrollmentInputDecoration(hintText: 'you@example.com'),
          keyboardType: TextInputType.emailAddress,
          validator: (v) {
            if ((v ?? '').trim().isEmpty) return 'Email address is required';
            return _emailLooksRight ? null : 'That does not look like an email address';
          },
          onChanged: (v) => _email = v,
        ),
      );

  Widget _checklist(String label, List<String> choices, String key) => Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: EnrollmentChecklist(
          label: label,
          choices: choices,
          chosen: [for (final v in (_form[key] as List<dynamic>? ?? [])) '$v'],
          keyPrefix: 'apply_$key',
          onChanged: (chosen) => _set(key, chosen),
        ),
      );

  /// Folded like re-enrollment's. Nothing inside is required on its own: a card left empty is
  /// simply not sent, so an applicant with no father to name is not stopped from applying.
  Widget _contactCard(int type) {
    final open = _openContacts.contains(type);
    final contact = _contacts[type]!;
    return EnrollmentContactCard(
      key: ValueKey('apply_contact_$type'),
      relation: enrollmentRelations[type]!,
      contact: contact,
      open: open,
      given: _hasAnswers(contact),
      toggleKey: ValueKey('apply_edit_contact_$type'),
      onToggle: () => setState(() => open ? _openContacts.remove(type) : _openContacts.add(type)),
      fields: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _fields(contact, enrollmentContactFieldsFor(type), 'apply_c$type',
              onChanged: (key, value) => setState(() => contact[key] = value)),
          if (type == 3)
            CheckboxListTile(
              key: const ValueKey('apply_lives_with_guardian'),
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              dense: true,
              value: contact[guardianLivesWithKey] == true,
              title: const Text('I live with this guardian', style: TextStyle(fontSize: 13)),
              onChanged: (on) => setState(() => contact[guardianLivesWithKey] = on == true),
            ),
        ],
      ),
    );
  }

  // ── Review ───────────────────────────────────────────────────────────────

  String _name(Map<String, dynamic> m) =>
      [fieldText(m['firstName']), fieldText(m['middleName']), fieldText(m['lastName'])]
          .where((s) => s.isNotEmpty)
          .join(' ');

  /// One line per step, saying what was given there, so the applicant can see the whole
  /// application at a glance and jump back to any part of it.
  List<(int, String)> get _summary {
    final course = _status?.programs.where((p) => p.programCode == _course).firstOrNull;
    final contacts = [
      for (final type in enrollmentRelations.keys)
        if (_hasAnswers(_contacts[type]!))
          '${enrollmentRelations[type]}${_name(_contacts[type]!).isEmpty ? '' : ': ${_name(_contacts[type]!)}'}',
    ];
    final city = [fieldText(_form['cityMunicipality']), fieldText(_form['province'])].where((s) => s.isNotEmpty);
    return [
      (0, [course?.label ?? _course ?? '—', _isTransferee ? 'Transferring in' : 'New student'].join(' · ')),
      (1, _name(_form).isEmpty ? '—' : _name(_form)),
      (2, [_email.trim(), fieldText(_form['mobileNumber']), city.join(', ')].where((s) => s.isNotEmpty).join(' · ')),
      (3, contacts.isEmpty ? 'None given' : contacts.join(' · ')),
      (4, fieldText(_form['lastSchoolAttended']).isEmpty ? '—' : fieldText(_form['lastSchoolAttended'])),
    ];
  }

  Widget _review(PublicEnrollmentStatus status) {
    Widget row(String label, String value) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                  width: 90, child: Text(label, style: const TextStyle(fontSize: 13, color: AppColors.textSecondary))),
              Expanded(child: Text(value, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600))),
            ],
          ),
        );
    final course = status.programs.where((p) => p.programCode == _course).firstOrNull;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.all(14),
          decoration: enrollmentCardDecoration,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              row('Course', course?.programName ?? _course ?? '—'),
              row('Applying as', _isTransferee ? 'Transferring in' : 'New student'),
              if (_isTransferee && _form['yearLevel'] != null) row('Year level', 'Year ${_form['yearLevel']}'),
              row('Term', status.termLabel ?? '—'),
              row('Email', _email.trim()),
            ],
          ),
        ),
        const SizedBox(height: 14),
        Container(
          key: const ValueKey('apply_answers_card'),
          padding: const EdgeInsets.fromLTRB(14, 12, 6, 8),
          decoration: enrollmentCardDecoration,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text('Your answers', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
              const SizedBox(height: 2),
              const Text('Tap a part to check or change it.',
                  style: TextStyle(fontSize: 12, color: AppColors.textSecondary)),
              const SizedBox(height: 4),
              for (final (step, text) in _summary)
                InkWell(
                  key: ValueKey('apply_review_step_$step'),
                  onTap: () => _goTo(step),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Row(
                      children: [
                        const Icon(Icons.check_circle_outline_rounded, size: 18, color: AppColors.success),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(_steps[step], style: const TextStyle(fontSize: 12, color: AppColors.textMuted)),
                              Text(text, style: const TextStyle(fontSize: 14)),
                            ],
                          ),
                        ),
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
        const Padding(
          padding: EdgeInsets.only(top: 4),
          child: Text(
            'Sending this does not enrol you or create an account. The Registrar reviews it first.',
            style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
          ),
        ),
      ],
    );
  }
}
