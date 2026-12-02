/// What the Accounting Office has settled for one student in one term.
///
/// Status only: no amount is stored anywhere in this system. The school's real books live in the
/// cashier's own records, and a figure kept here would have to reconcile with them -- and would
/// disagree visibly the first time it did not. Nobody can dispute a tick.
class PaymentStatus {
  final String paymentStatusId;
  final String userId;
  final String termId;
  final String? termLabel;

  /// One of [PaymentForms], or null when Accounting has not recorded one yet.
  final String? paymentForm;
  final String paymentFormLabel;

  /// One of [PaymentPlans], or null when Accounting has not recorded one yet.
  final String? plan;
  final String planLabel;

  final bool enrollmentFeePaid;
  final String? note;

  final String? recordedByName;
  final DateTime? recordedAt;
  final DateTime? updatedAt;

  const PaymentStatus({
    required this.paymentStatusId,
    required this.userId,
    required this.termId,
    this.termLabel,
    this.paymentForm,
    required this.paymentFormLabel,
    this.plan,
    required this.planLabel,
    required this.enrollmentFeePaid,
    this.note,
    this.recordedByName,
    this.recordedAt,
    this.updatedAt,
  });

  /// Nothing recorded at all is a real state and must not read as "not paid".
  bool get isEmpty => paymentForm == null && plan == null && !enrollmentFeePaid;

  bool get isPaidInFull => plan == PaymentPlans.fullSemester;

  factory PaymentStatus.fromJson(Map<String, dynamic> j) => PaymentStatus(
        paymentStatusId: j['paymentStatusID'] as String? ?? '',
        userId: j['userID'] as String? ?? '',
        termId: j['termID'] as String? ?? '',
        termLabel: j['termLabel'] as String?,
        paymentForm: j['paymentForm'] as String?,
        paymentFormLabel: j['paymentFormLabel'] as String? ?? 'Not recorded',
        plan: j['plan'] as String?,
        planLabel: j['planLabel'] as String? ?? 'Not recorded',
        enrollmentFeePaid: j['enrollmentFeePaid'] as bool? ?? false,
        note: j['note'] as String?,
        recordedByName: j['recordedByName'] as String?,
        recordedAt: DateTime.tryParse(j['recordedAt'] as String? ?? ''),
        updatedAt: DateTime.tryParse(j['updatedAt'] as String? ?? ''),
      );
}

/// How the school takes money. These strings must match Api/Domain/Enrollment/PaymentStatus.cs:
/// the API refuses anything else as a typo rather than accepting it as a new policy.
class PaymentForms {
  static const cash = 'Cash';
  static const gcash = 'GCash';
  static const cheque = 'Cheque';
  static const bankDeposit = 'BankDeposit';

  static const all = [cash, gcash, cheque, bankDeposit];

  static String label(String? form) => switch (form) {
        cash => 'Cash',
        gcash => 'GCash',
        cheque => 'Cheque',
        bankDeposit => 'Bank deposit or transfer',
        _ => 'Not recorded',
      };
}

/// Whether the term is settled in one go or spread out.
class PaymentPlans {
  static const fullSemester = 'FullSemester';
  static const installment = 'Installment';

  static const all = [fullSemester, installment];

  static String label(String? plan) => switch (plan) {
        fullSemester => 'Paid in full',
        installment => 'Installment',
        _ => 'Not recorded',
      };
}

/// A term, as the Accounting screen needs it: enough to name it and nothing else.
class PaymentTerm {
  final String termId;
  final String schoolYear;
  final int semester;
  final bool isActive;

  const PaymentTerm({
    required this.termId,
    required this.schoolYear,
    required this.semester,
    required this.isActive,
  });

  String get label {
    final name = switch (semester) {
      1 => '1st Sem',
      2 => '2nd Sem',
      3 => 'Summer',
      _ => 'Sem $semester',
    };
    return '$schoolYear ($name)';
  }

  factory PaymentTerm.fromJson(Map<String, dynamic> j) => PaymentTerm(
        termId: j['termID'] as String? ?? '',
        schoolYear: j['schoolYear'] as String? ?? '',
        semester: (j['semester'] as num?)?.toInt() ?? 0,
        isActive: j['isActive'] as bool? ?? false,
      );
}
