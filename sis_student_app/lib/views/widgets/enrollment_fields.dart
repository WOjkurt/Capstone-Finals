import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../theme/app_theme.dart';
import '../../utils/phone_zip.dart';

/// The enrollment form's fields, shared by the two places it is filled in: an old student
/// enrolling again from inside the portal, and someone applying from the public page with no
/// account at all. Both send the same jsonb to the same Registrar queue, so both ask for the
/// same things, by the same names, checked the same way.
///
/// Who may change what is the difference between them, and that is the caller's to say: the
/// re-enrollment form locks what only the Registrar may edit, while an applicant filling this
/// in for the first time locks nothing.

final _day = DateFormat('MMM d, yyyy');

/// A section of the form as its own card: a white panel on the page's grey, holding a heading
/// and the questions under it.
///
/// Dividing a long form into cards is what makes it answerable. The student is never looking at
/// thirty questions -- they are looking at "Address", then "Family" -- and the gap between cards
/// is the pause between one subject and the next. The first card on a step carries a coloured
/// bar so the eye lands there before anything else.
class EnrollmentFormCard extends StatelessWidget {
  final String? title;
  final String? description;

  /// Marks the description where something else needs to point at it by name.
  final Key? descriptionKey;
  final Widget child;

  /// Draws the school's colour across the top. Used once per step, on the first card.
  final bool accent;

  const EnrollmentFormCard({
    super.key,
    this.title,
    this.description,
    this.descriptionKey,
    required this.child,
    this.accent = false,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.cardBg,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: AppColors.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (accent) Container(height: 8, color: AppColors.primary),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 22),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (title != null)
                  Text(title!,
                      style: const TextStyle(
                          fontSize: 17, fontWeight: FontWeight.w700, color: AppColors.textPrimary)),
                if (description != null) ...[
                  const SizedBox(height: 4),
                  Text(description!,
                      key: descriptionKey,
                      style: const TextStyle(fontSize: 13, height: 1.45, color: AppColors.textSecondary)),
                ],
                if (title != null || description != null) ...[
                  const SizedBox(height: 14),
                  const Divider(height: 1, color: AppColors.border),
                  const SizedBox(height: 18),
                ],
                child,
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// What a field looks like on this form: a rule under the answer rather than a box around it.
///
/// Thirty boxed fields read as thirty objects competing for attention. An underline leaves the
/// question itself as the loudest thing on the line, which is what a form is for.
InputDecoration enrollmentInputDecoration({String? hintText, bool changed = false}) {
  final line = changed ? const Color(0xFFF59E0B) : AppColors.border;
  return InputDecoration(
    isDense: true,
    hintText: hintText,
    contentPadding: const EdgeInsets.only(bottom: 8),
    errorMaxLines: 2,
    enabledBorder: UnderlineInputBorder(borderSide: BorderSide(color: line, width: changed ? 1.5 : 1)),
    border: UnderlineInputBorder(borderSide: BorderSide(color: line)),
    focusedBorder: const UnderlineInputBorder(borderSide: BorderSide(color: AppColors.primary, width: 2)),
  );
}

/// One question: what is being asked, then the answer under it.
///
/// The label sits above the field rather than floating inside it, because a floating label
/// disappears into the value once something is typed -- fine for a login box, poor on a form of
/// thirty questions somebody is checking over before sending.
class EnrollmentQuestion extends StatelessWidget {
  final String label;
  final bool required;

  /// A line under the answer, for anything the applicant needs told before answering.
  final String? help;

  /// Shows the padlock: the Registrar's to change, not theirs.
  final bool locked;

  /// Differs from what was on record. Marked beside the question, where they are reading.
  final bool changed;
  final Widget child;

  const EnrollmentQuestion({
    super.key,
    required this.label,
    required this.child,
    this.required = false,
    this.help,
    this.locked = false,
    this.changed = false,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Flexible(
              child: RichText(
                text: TextSpan(
                  text: label,
                  style: const TextStyle(
                      fontSize: 14, fontWeight: FontWeight.w500, color: AppColors.textPrimary, height: 1.35),
                  children: [
                    if (required)
                      const TextSpan(
                          text: ' *', style: TextStyle(color: AppColors.error, fontWeight: FontWeight.w700)),
                  ],
                ),
              ),
            ),
            if (locked) ...[
              const SizedBox(width: 6),
              const Icon(Icons.lock_outline_rounded, size: 14, color: AppColors.textMuted),
            ],
            if (changed) ...[
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                decoration: BoxDecoration(
                  color: AppColors.accentAmberLight,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Text('changed',
                    style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Color(0xFFB45309))),
              ),
            ],
          ],
        ),
        const SizedBox(height: 6),
        child,
        if (help != null) ...[
          const SizedBox(height: 5),
          Text(help!, style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
        ],
      ],
    );
  }
}

/// One field of the form: its key in the API's form, its label, and how to check it.
class EnrollmentField {
  final String key;
  final String label;
  final bool required;
  final String? Function(String?)? check;
  final List<String>? choices;
  final bool wide;
  final bool number;

  /// Picked from a calendar rather than typed. The Google Form used a date picker for these, and
  /// the Registrar's own form takes a real date, so free text would reach them unusable.
  final bool date;

  /// A school year, picked as "2025-2026" rather than as a day on a calendar.
  ///
  /// The column behind this is a date, which put "1/27/2026" on the screen for a question nobody
  /// answers with a day. The office's own spreadsheet column holds a bare year ("2022") and the
  /// importer stores it as the 1st of January, so the day was never meaningful. Stored as
  /// 1 January of the year the school year ENDS, which is the year that labels it.
  final bool schoolYear;

  const EnrollmentField(this.key, this.label,
      {this.required = false, this.check, this.choices, this.wide = false, this.number = false,
      this.date = false, this.schoolYear = false});
}

/// "2026-01-01" as the school year it stands for: "2025-2026". Empty stays empty.
String schoolYearLabel(String stored) {
  final year = DateTime.tryParse(stored)?.year ?? int.tryParse(stored.trim());
  return year == null ? stored.trim() : '${year - 1}-$year';
}

/// The reverse: "2025-2026" back to the stored 1 January of its closing year.
String schoolYearValue(String label) {
  final end = int.tryParse(label.split('-').last.trim());
  return end == null ? '' : '$end-01-01';
}

/// Every school year a student could plausibly have come from, newest first.
List<String> schoolYearChoices(int thisYear) =>
    [for (var end = thisYear + 1; end >= thisYear - 60; end--) '${end - 1}-$end'];

const enrollmentPersonalFields = [
  EnrollmentField('lastName', 'Last name'),
  EnrollmentField('firstName', 'First name'),
  EnrollmentField('middleName', 'Middle name'),
  EnrollmentField('suffix', 'Suffix'),
  EnrollmentField('dateOfBirth', 'Date of birth', required: true, date: true),
  EnrollmentField('placeOfBirth', 'Place of birth'),
  EnrollmentField('sex', 'Sex', required: true, choices: ['Male', 'Female']),
  EnrollmentField('lrn', 'LRN'),
  EnrollmentField('civilStatus', 'Civil status', required: true, choices: ['Single', 'Married', 'Widowed', 'Separated']),
  EnrollmentField('nationality', 'Nationality', required: true),
  EnrollmentField('religion', 'Religion'),
  EnrollmentField('bloodType', 'Blood type'),
  EnrollmentField('facebookName', 'Facebook name'),
];

const enrollmentAddressFields = [
  EnrollmentField('mobileNumber', 'Mobile number', required: true, check: mobileError),
  EnrollmentField('houseStreet', 'House no. / street', wide: true),
  EnrollmentField('barangay', 'Barangay', required: true),
  EnrollmentField('cityMunicipality', 'City / municipality', required: true),
  EnrollmentField('province', 'Province', required: true),
  EnrollmentField('zipCode', 'ZIP code', required: true, check: zipError),
  EnrollmentField('provHouseStreet', 'Provincial house no. / street', wide: true),
  EnrollmentField('provBarangay', 'Provincial barangay'),
  EnrollmentField('provCityMunicipality', 'Provincial city / municipality'),
  EnrollmentField('provProvince', 'Provincial province'),
  EnrollmentField('provZipCode', 'Provincial ZIP code', check: zipError),
];

/// The same choices the Registrar's screen offers when processing a response, word for word, so
/// an answer given here arrives already selected there.
const familyStatusChoices = [
  'Parents are Separated',
  'Both parents are present / living together',
  'Father is deceased',
  'Mother is deceased',
  'Both parents are deceased',
  'Mother is living abroad',
  'Father is living abroad',
];

const enrollmentFamilyFields = [
  EnrollmentField('birthOrder', 'Birth order'),
  EnrollmentField('numberOfSiblings', 'Number of siblings', number: true),
  EnrollmentField('familyStatus', 'Family status', choices: familyStatusChoices, wide: true),
];

const enrollmentHealthFields = [
  EnrollmentField('ongoingMedications', 'Medicines you take now', wide: true),
  EnrollmentField('developmentalConditions', 'Developmental conditions', wide: true),
  EnrollmentField('otherMedicalDiagnosis', 'Other medical diagnosis', wide: true),
  EnrollmentField('familyMedicalConditionsNotes', 'Family medical history notes', wide: true),
];

/// Schooling before DBTC.
///
/// Re-enrollment never drew these: they are all in LockedFields, so for a returning student they
/// are the Registrar's and only ever displayed. A student with no enrollment form on file has
/// none of them on record, nothing locks, and without a card there was no way to supply them --
/// they would have stayed empty for all 279 imported students forever.
///
/// None is required. The API accepts them empty by design, and marking a field required that
/// may arrive locked would put an error on a box the student cannot type in.
const enrollmentSchoolingFields = [
  EnrollmentField('lastSchoolAttended', 'Last school attended', wide: true),
  EnrollmentField('schoolAddress', 'School address', wide: true),
  EnrollmentField('programTrackStrand', 'Track / strand'),
  EnrollmentField('yearGraduated', 'Year of last school attended', schoolYear: true),
  EnrollmentField('previousCollege', 'Previous college', wide: true),
  EnrollmentField('previousCourse', 'Previous course', wide: true),
  EnrollmentField('previousStudentID', 'Previous student number'),
];

const enrollmentContactFields = [
  EnrollmentField('lastName', 'Last name', required: true),
  EnrollmentField('firstName', 'First name', required: true),
  EnrollmentField('middleName', 'Middle name'),
  EnrollmentField('contactNo', 'Contact number', required: true, check: phoneError),
  EnrollmentField('occupation', 'Occupation'),
  EnrollmentField('email', 'Email'),
  EnrollmentField('workplace', 'Workplace'),
];

/// The same contact questions with nothing required, for a card the student has left blank.
///
/// A student may have no father on file, no mother, or no guardian, and must not be made to
/// invent one. A card stays optional until they type something into it; from the first character
/// the name and contact number are required, because half a contact is no contact.
const enrollmentContactFieldsOptional = [
  EnrollmentField('lastName', 'Last name'),
  EnrollmentField('firstName', 'First name'),
  EnrollmentField('middleName', 'Middle name'),
  EnrollmentField('contactNo', 'Contact number', check: phoneError),
  EnrollmentField('occupation', 'Occupation'),
  EnrollmentField('email', 'Email'),
  EnrollmentField('workplace', 'Workplace'),
];

const enrollmentRelations = {1: 'Father', 2: 'Mother', 3: 'Guardian'};

/// The Google Form asked different things of each contact, and the Excel importer still reads it
/// that way: a parent is asked for a birthday, a workplace and a Messenger account, while a
/// guardian is asked instead how they are related and whether the student lives with them.
/// Keeping that split means an imported row and one typed in here hold the same shape.
List<EnrollmentField> enrollmentContactFieldsFor(int relation) => [
      const EnrollmentField('lastName', 'Last name'),
      const EnrollmentField('firstName', 'First name'),
      const EnrollmentField('middleName', 'Middle name'),
      const EnrollmentField('contactNo', 'Mobile number', check: phoneError),
      const EnrollmentField('occupation', 'Occupation'),
      const EnrollmentField('email', 'Email'),
      if (relation != 3) ...[
        const EnrollmentField('dateOfBirth', 'Date of birth', date: true),
        const EnrollmentField('workplace', 'Workplace or company'),
        const EnrollmentField('facebookAccount', 'Facebook Messenger account'),
      ],
      if (relation == 3) const EnrollmentField('guardianRelationshipDescription', 'How they are related to you'),
    ];

/// Guardian only, and a plain yes or no rather than a blank that could mean either.
const guardianLivesWithKey = 'livingWithGuardian';

// The three checkbox lists the Google Form asked a new applicant for, stored as arrays of
// strings. The Registrar's own screen offers exactly these choices when processing a response,
// so an applicant who ticks a box here produces the same value the Registrar would have.
const presentConditionChoices = [
  'Allergies',
  'Birth Deficiencies',
  'Eye-Vision Problems',
  'Hearing Problems',
  'Lung Problems',
  'Physically Challenged',
  'Other',
];

const pastHistoryChoices = [
  'Fractures',
  'Heart Problems',
  'Kidney Problems',
  'Other',
];

const immunizationChoices = [
  'BCG',
  'COVID-19',
  'Diphtheria',
  'Hepatitis A',
  'Hepatitis B',
  'HiB',
  'Influenza A annual',
  'Influenza A not annual',
  'IPV or OPV',
  'MMR',
  'Pertussis',
  'Pneumococcal',
  'Tetanus',
  'Varicella',
];

/// Tick as many as apply, or none. Sends a list of the chosen labels, or null when nothing is
/// chosen, so an untouched list is absent from the form rather than an empty array.
class EnrollmentChecklist extends StatelessWidget {
  final String label;
  final List<String> choices;
  final List<String> chosen;
  final String keyPrefix;
  final void Function(List<String>? chosen) onChanged;

  const EnrollmentChecklist({
    super.key,
    required this.label,
    required this.choices,
    required this.chosen,
    required this.keyPrefix,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.textPrimary)),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final choice in choices)
                FilterChip(
                  key: ValueKey('$keyPrefix:$choice'),
                  label: Text(choice),
                  selected: chosen.contains(choice),
                  onSelected: (on) {
                    final next = [...chosen];
                    on ? next.add(choice) : next.remove(choice);
                    onChanged(next.isEmpty ? null : next);
                  },
                ),
            ],
          ),
        ],
      );
}

/// What the applicant typed, as the API will receive it.
String fieldText(Object? v) => v == null ? '' : '$v'.trim();

/// The one rule for whether an answer will do, wherever the form is filled in.
String? fieldProblem(EnrollmentField f, Object? raw) {
  final t = fieldText(raw);
  if (f.required && t.isEmpty) return '${f.label} is required';
  if (f.number && t.isNotEmpty && int.tryParse(t) == null) return 'Numbers only';
  return f.check?.call(t);
}

String _shown(Map<String, dynamic> data, EnrollmentField f) {
  final value = fieldText(data[f.key]);
  if (f.schoolYear) return value.isEmpty ? '—' : schoolYearLabel(value);
  if (f.key == 'dateOfBirth' && DateTime.tryParse(value) != null) return _day.format(DateTime.parse(value));
  return value.isEmpty ? '—' : value;
}

/// A block of the form, laid out in one to three columns depending on the width it is given.
class EnrollmentFieldGrid extends StatelessWidget {
  final Map<String, dynamic> data;
  final List<EnrollmentField> fields;

  /// Keys only the Registrar may change; shown as read-only. Empty when nothing is locked.
  final Set<String> locked;

  /// Whether a key differs from what was on record, for the "changed" highlight. Always false
  /// on a first application, where there is nothing to differ from.
  final bool Function(String)? changed;

  /// Keys are prefixed so two grids on one screen cannot collide.
  final String prefix;

  final void Function(String key, Object? value) onChanged;

  const EnrollmentFieldGrid({
    super.key,
    required this.data,
    required this.fields,
    required this.onChanged,
    this.locked = const {},
    this.changed,
    this.prefix = 'f',
  });

  bool _changed(String key) => changed?.call(key) ?? false;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, box) {
      // One question under the last, the way a form you fill in reads: the eye goes straight down
      // the page and the next thing asked is always directly below. Side-by-side columns save
      // height but make a long form a puzzle about where to look next.
      final narrow = box.maxWidth < 520;
      // On a phone, fields the student cannot change are one short card instead of a tall box each.
      final compact = narrow && fields.any((f) => locked.contains(f.key));
      final shownAsQuestions = compact ? fields.where((f) => !locked.contains(f.key)) : fields;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (compact) ...[
            _LockedCard(data: data, fields: [for (final f in fields) if (locked.contains(f.key)) f]),
            const SizedBox(height: 20),
          ],
          for (final (i, f) in shownAsQuestions.indexed) ...[
            if (i > 0) const SizedBox(height: 22),
            _question(f, locked.contains(f.key), _changed(f.key)),
          ],
        ],
      );
    });
  }

  Widget _question(EnrollmentField f, bool isLocked, bool isChanged) => EnrollmentQuestion(
        label: f.label,
        required: f.required,
        locked: isLocked,
        changed: isChanged,
        child: _field(f, isLocked, isChanged),
      );

  Widget _field(EnrollmentField f, bool isLocked, bool isChanged) {
    final value = fieldText(data[f.key]);
    if (isLocked) {
      final shown = f.schoolYear
          ? (value.isEmpty ? '—' : schoolYearLabel(value))
          : f.key == 'dateOfBirth' && DateTime.tryParse(value) != null
              ? _day.format(DateTime.parse(value))
              : (value.isEmpty ? '—' : value);
      return InputDecorator(
        key: ValueKey('$prefix:${f.key}'),
        decoration: const InputDecoration(
          isDense: true,
          contentPadding: EdgeInsets.only(bottom: 8),
          enabledBorder: UnderlineInputBorder(borderSide: BorderSide(color: AppColors.border)),
          border: UnderlineInputBorder(borderSide: BorderSide(color: AppColors.border)),
        ),
        child: Text(shown, style: const TextStyle(fontSize: 15, color: AppColors.textSecondary)),
      );
    }

    final decoration = enrollmentInputDecoration(changed: isChanged);
    String? validate(String? v) => fieldProblem(f, v);

    if (f.schoolYear) {
      final label = schoolYearLabel(value);
      final choices = schoolYearChoices(DateTime.now().year);
      return DropdownButtonFormField<String>(
        key: ValueKey('$prefix:${f.key}'),
        initialValue: label.isEmpty ? null : label,
        isExpanded: true,
        decoration: decoration,
        items: [
          for (final c in [...choices, if (label.isNotEmpty && !choices.contains(label)) label])
            DropdownMenuItem(value: c, child: Text(c)),
        ],
        validator: (v) => fieldProblem(f, v),
        onChanged: (v) => onChanged(f.key, v == null ? null : schoolYearValue(v)),
      );
    }

    if (f.date) {
      return _DateField(
        key: ValueKey('$prefix:${f.key}'),
        field: f,
        value: value,
        decoration: decoration,
        onChanged: (picked) => onChanged(f.key, picked),
      );
    }

    if (f.choices != null) {
      final choices = [...f.choices!, if (value.isNotEmpty && !f.choices!.contains(value)) value];
      return DropdownButtonFormField<String>(
        key: ValueKey('$prefix:${f.key}'),
        initialValue: value.isEmpty ? null : value,
        isExpanded: true,
        decoration: decoration,
        items: [for (final c in choices) DropdownMenuItem(value: c, child: Text(c))],
        validator: validate,
        onChanged: (v) => onChanged(f.key, v),
      );
    }
    return TextFormField(
      key: ValueKey('$prefix:${f.key}'),
      initialValue: value,
      decoration: decoration,
      keyboardType: f.number || f.check == mobileError || f.check == zipError || f.check == phoneError
          ? TextInputType.phone
          : TextInputType.text,
      validator: validate,
      onChanged: (v) {
        final t = v.trim();
        onChanged(f.key, f.number ? (t.isEmpty ? null : int.tryParse(t)) : (t.isEmpty && data[f.key] == null ? null : v));
      },
    );
  }
}

/// Phone view of the locked fields: label and value rows in one grey card.
class _LockedCard extends StatelessWidget {
  final Map<String, dynamic> data;
  final List<EnrollmentField> fields;

  const _LockedCard({required this.data, required this.fields});

  @override
  Widget build(BuildContext context) => Container(
        key: const ValueKey('locked_card'),
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
        decoration: BoxDecoration(color: AppColors.borderSubtle, borderRadius: BorderRadius.circular(8)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Row(
              children: [
                Icon(Icons.lock_outline_rounded, size: 14, color: AppColors.textMuted),
                SizedBox(width: 6),
                Expanded(
                  child: Text('Only the Registrar can change these',
                      style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: AppColors.textMuted)),
                ),
              ],
            ),
            const SizedBox(height: 6),
            for (final f in fields)
              Padding(
                key: ValueKey('locked:${f.key}'),
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: 104,
                      child: Text(f.label, style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
                    ),
                    Expanded(
                      child: Text(_shown(data, f),
                          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.textPrimary)),
                    ),
                  ],
                ),
              ),
          ],
        ),
      );
}


/// A date the applicant picks from a calendar, or types. It reads yyyy-MM-dd and writes
/// yyyy-MM-dd, which is what the API stores. It is a FormField so that a required date left empty
/// is marked here, beside the question, rather than only coming back from the server as a refusal.
///
/// The picker's own keyboard mode parses with [MaterialLocalizations.parseCompactDate], which
/// accepts only mm/dd/yyyy with slashes -- so "10-27-2004" was refused with a bare
/// "Invalid format." that never said what the format was. The hint and the two error strings
/// below say it. A birthday opens straight in typing mode: nobody wants to page a calendar back
/// twenty years.
class _DateField extends StatelessWidget {
  final EnrollmentField field;
  final String value;
  final InputDecoration decoration;
  final void Function(String? value) onChanged;

  const _DateField({
    super.key,
    required this.field,
    required this.value,
    required this.decoration,
    required this.onChanged,
  });

  static final _iso = DateFormat('yyyy-MM-dd');

  @override
  Widget build(BuildContext context) => FormField<String>(
        initialValue: value,
        validator: (v) => fieldProblem(field, v),
        builder: (state) {
          final chosen = DateTime.tryParse(state.value ?? '');
          return InkWell(
            onTap: () async {
              final now = DateTime.now();
              final birthday = field.key == 'dateOfBirth';
              final picked = await showDatePicker(
                context: context,
                // A birthday opens around school age; anything else opens at this year.
                initialDate: chosen ??
                    (birthday ? DateTime(now.year - 18) : DateTime(now.year)),
                firstDate: DateTime(now.year - 100),
                lastDate: now,
                helpText: field.label,
                // Typing beats paging a calendar back twenty years.
                initialEntryMode: birthday && chosen == null
                    ? DatePickerEntryMode.input
                    : DatePickerEntryMode.calendar,
                fieldHintText: 'mm/dd/yyyy',
                fieldLabelText: field.label,
                errorFormatText: 'Type it like 10/27/2004, with slashes.',
                errorInvalidText: 'That date is outside the years we accept.',
              );
              if (picked == null) return;
              final iso = _iso.format(picked);
              state.didChange(iso);
              onChanged(iso);
            },
            child: InputDecorator(
              decoration: decoration.copyWith(
                errorText: state.errorText,
                suffixIcon: const Icon(Icons.calendar_today_rounded, size: 18),
              ),
              child: Text(
                chosen == null ? 'Tap to choose' : _day.format(chosen),
                style: TextStyle(
                  fontSize: 14,
                  color: chosen == null ? AppColors.textMuted : AppColors.textPrimary,
                ),
              ),
            ),
          );
        },
      );
}
