/// One line of the student's payment statement: what Accounting settled for one term.
///
/// The same columns the Accounting Office already prints and hands across the counter (see
/// `payment_pdf.dart` in the registrar app), so the screen and the paper cannot disagree.
///
/// There are no amounts here, and none anywhere in the system: the school's books live in the
/// cashier's own records, and a figure kept here would have to agree with them. This says what
/// was settled, how, by whom and when.
class StudentPaymentStatusModel {
  final String termId;
  final String? termLabel;

  /// "Cash", "GCash", "Cheque", "Bank deposit or transfer", or "Not recorded".
  final String paymentFormLabel;

  /// "Paid in full", "Installment", or "Not recorded". The statement's Status column.
  final String planLabel;

  final bool enrollmentFeePaid;

  /// Accounting's note for the term, printed under the table on the office's own slip.
  final String? note;

  /// Who in the office recorded it. The statement's "Recorded by" column.
  final String? recordedByName;

  /// When Accounting first recorded this term.
  final DateTime? recordedAt;

  /// When they last changed it, or null if they never have.
  final DateTime? updatedAt;

  const StudentPaymentStatusModel({
    required this.termId,
    this.termLabel,
    this.paymentFormLabel = 'Not recorded',
    this.planLabel = 'Not recorded',
    this.enrollmentFeePaid = false,
    this.note,
    this.recordedByName,
    this.recordedAt,
    this.updatedAt,
  });

  factory StudentPaymentStatusModel.fromJson(Map<String, dynamic> json) {
    return StudentPaymentStatusModel(
      termId: json['termID'] as String? ?? json['termId'] as String? ?? '',
      termLabel: json['termLabel'] as String?,
      paymentFormLabel: json['paymentFormLabel'] as String? ?? 'Not recorded',
      planLabel: json['planLabel'] as String? ?? 'Not recorded',
      enrollmentFeePaid: json['enrollmentFeePaid'] as bool? ?? false,
      note: json['note'] as String?,
      recordedByName: json['recordedByName'] as String?,
      recordedAt: DateTime.tryParse(json['recordedAt']?.toString() ?? ''),
      updatedAt: DateTime.tryParse(json['updatedAt']?.toString() ?? ''),
    );
  }

  /// "Paid" or "Not paid", the wording the office's own statement uses.
  String get enrollmentFeeLabel => enrollmentFeePaid ? 'Paid' : 'Not paid';
}
