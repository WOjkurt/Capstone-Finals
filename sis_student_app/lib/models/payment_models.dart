/// What the Accounting Office has recorded for one of the student's terms.
///
/// There are no amounts here, and none anywhere in the system: the school's books live in the
/// cashier's own records, and a figure kept here would have to agree with them. So this says
/// what was settled and how, and the screen that shows it says plainly that it is not a balance.
class StudentPaymentStatusModel {
  final String termId;
  final String? termLabel;

  /// "Cash", "GCash", "Cheque", "Bank deposit or transfer", or "Not recorded".
  final String paymentFormLabel;

  /// "Paid in full", "Installment", or "Not recorded".
  final String planLabel;

  final bool enrollmentFeePaid;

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
      recordedAt: DateTime.tryParse(json['recordedAt']?.toString() ?? ''),
      updatedAt: DateTime.tryParse(json['updatedAt']?.toString() ?? ''),
    );
  }

  /// Whether the office has recorded anything at all for this term.
  ///
  /// A row can exist with every field still blank -- Accounting may tick the enrollment fee
  /// before they know the plan -- so the presence of a row is not the same as an answer.
  bool get hasAnything =>
      enrollmentFeePaid ||
      paymentFormLabel != 'Not recorded' ||
      planLabel != 'Not recorded';
}
