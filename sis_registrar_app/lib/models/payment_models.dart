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

/// One line of the office's term report: a student, and what Accounting has settled for them.
///
/// [status] is null when nothing has been recorded for that student in that term, which is the
/// half of the report the office actually acts on.
class TermPaymentRow {
  final String userId;
  final String studentName;
  final String? studentId;
  final String? lrn;
  final String? programCode;
  final int? yearLevel;
  final PaymentStatus? status;

  const TermPaymentRow({
    required this.userId,
    required this.studentName,
    this.studentId,
    this.lrn,
    this.programCode,
    this.yearLevel,
    this.status,
  });

  bool get hasRecord => status != null;

  factory TermPaymentRow.fromJson(Map<String, dynamic> json) => TermPaymentRow(
        userId: json['userID'] as String? ?? json['userId'] as String? ?? '',
        studentName: json['studentName'] as String? ?? '',
        studentId: json['studentID'] as String? ?? json['studentId'] as String?,
        lrn: json['lrn'] as String?,
        programCode: json['programCode'] as String?,
        yearLevel: (json['yearLevel'] as num?)?.toInt(),
        status: json['status'] == null
            ? null
            : PaymentStatus.fromJson(json['status'] as Map<String, dynamic>),
      );
}

/// One student enrolling for a term, on the Accounting Office's "New enrollees" list.
///
/// The name comes from the student's account, never from the enrollment form: the form holds
/// personal details the Accounting role is not given.
class TermEnrollee {
  final String applicationId;
  final String userId;
  final String firstname;
  final String lastname;
  final String? studentId;
  final int? programId;
  final String? programCode;
  final int? yearLevel;

  /// True for an old student enrolling again; false for a first-time enrollee.
  final bool isReturning;

  /// Where the enrollment stands, in the office's words, e.g. "Waiting for the fee".
  final String stageLabel;
  final bool enrollmentFeePaid;

  const TermEnrollee({
    required this.applicationId,
    required this.userId,
    required this.firstname,
    required this.lastname,
    this.studentId,
    this.programId,
    this.programCode,
    this.yearLevel,
    this.isReturning = false,
    this.stageLabel = '',
    this.enrollmentFeePaid = false,
  });

  factory TermEnrollee.fromJson(Map<String, dynamic> j) => TermEnrollee(
        applicationId: j['applicationID'] as String? ?? '',
        userId: j['userID'] as String? ?? j['userId'] as String? ?? '',
        firstname: j['firstname'] as String? ?? '',
        lastname: j['lastname'] as String? ?? '',
        studentId: j['studentID'] as String? ?? j['studentId'] as String?,
        programId: (j['programID'] as num?)?.toInt(),
        programCode: j['programCode'] as String?,
        yearLevel: (j['yearLevel'] as num?)?.toInt(),
        isReturning: j['isReturning'] as bool? ?? false,
        stageLabel: j['stageLabel'] as String? ?? '',
        enrollmentFeePaid: j['enrollmentFeePaid'] as bool? ?? false,
      );
}

/// The "New enrollees" list for one term.
class TermEnrollees {
  final List<TermEnrollee> enrollees;

  /// New applicants with no student account yet. A fee cannot be recorded against them until
  /// the Registrar approves them and links their login, so they are counted, not listed.
  final int waitingForAccount;

  const TermEnrollees({this.enrollees = const [], this.waitingForAccount = 0});

  factory TermEnrollees.fromJson(Map<String, dynamic> j) => TermEnrollees(
        enrollees: ((j['enrollees'] as List?) ?? const [])
            .map((e) => TermEnrollee.fromJson(e as Map<String, dynamic>))
            .toList(),
        waitingForAccount: (j['waitingForAccount'] as num?)?.toInt() ?? 0,
      );
}
