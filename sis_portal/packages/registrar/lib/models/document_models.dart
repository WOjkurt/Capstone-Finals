/// A document the office was asked for, and when it was handed over.
///
/// Recorded by the office, never by the student: there is no request form in the Student Portal,
/// so every one of these was typed in at the counter on somebody's behalf.
class DocumentRequest {
  final String requestId;
  final String studentUserId;
  final String? studentName;
  final String? studentNumber;
  final String documentKind;
  final String documentLabel;
  final String? requestedBy;
  final String? purpose;
  final int copies;
  final String? note;
  final DateTime? recordedAt;
  final String? recordedByName;
  final DateTime? releasedAt;
  final String? releasedByName;
  final String? releaseNote;
  final bool isReleased;

  const DocumentRequest({
    required this.requestId,
    required this.studentUserId,
    this.studentName,
    this.studentNumber,
    required this.documentKind,
    required this.documentLabel,
    this.requestedBy,
    this.purpose,
    this.copies = 1,
    this.note,
    this.recordedAt,
    this.recordedByName,
    this.releasedAt,
    this.releasedByName,
    this.releaseNote,
    required this.isReleased,
  });

  factory DocumentRequest.fromJson(Map<String, dynamic> j) => DocumentRequest(
        requestId: j['requestId'] as String? ?? '',
        studentUserId: j['studentUserId'] as String? ?? '',
        studentName: j['studentName'] as String?,
        studentNumber: j['studentNumber'] as String?,
        documentKind: j['documentKind'] as String? ?? '',
        documentLabel: j['documentLabel'] as String? ?? '',
        requestedBy: j['requestedBy'] as String?,
        purpose: j['purpose'] as String?,
        copies: (j['copies'] as num?)?.toInt() ?? 1,
        note: j['note'] as String?,
        recordedAt: DateTime.tryParse(j['recordedAt'] as String? ?? ''),
        recordedByName: j['recordedByName'] as String?,
        releasedAt: DateTime.tryParse(j['releasedAt'] as String? ?? ''),
        releasedByName: j['releasedByName'] as String?,
        releaseNote: j['releaseNote'] as String?,
        isReleased: j['isReleased'] as bool? ?? false,
      );
}

/// One entry of the documents dropdown, as the API lists them.
class DocumentKindOption {
  final String kind;
  final String label;

  const DocumentKindOption(this.kind, this.label);

  factory DocumentKindOption.fromJson(Map<String, dynamic> j) =>
      DocumentKindOption(j['kind'] as String? ?? '', j['label'] as String? ?? '');
}

/// The kinds the app names directly, so printing can record itself without a round trip for the
/// list. Kept in step with Api/Domain/Enrollment/DocumentRequest.cs; the server is the authority
/// and refuses anything it does not know, so a drift here shows up as a refusal, not bad data.
class DocumentKinds {
  static const certificateOfEnrollment = 'CertificateOfEnrollment';
  static const certificateOfGrades = 'CertificateOfGrades';
  static const certificateOfGoodMoral = 'CertificateOfGoodMoral';
  static const transcriptOfRecords = 'TranscriptOfRecords';
  static const enrollmentSheet = 'EnrollmentSheet';
  static const evaluationChecklist = 'EvaluationChecklist';
  static const residencySheet = 'ResidencySheet';
  static const honorableDismissal = 'HonorableDismissal';
  static const certificateOfGraduation = 'CertificateOfGraduation';
}
