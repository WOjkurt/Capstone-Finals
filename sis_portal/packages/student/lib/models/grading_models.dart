class GradeClearanceModel {
  final String clearanceId;
  final String userId;
  final String termId;
  final String? termLabel;
  final bool isCleared;
  final String? clearedByUserId;
  final String? clearedByUserName;
  final DateTime? clearedAt;

  const GradeClearanceModel({
    required this.clearanceId,
    required this.userId,
    required this.termId,
    this.termLabel,
    required this.isCleared,
    this.clearedByUserId,
    this.clearedByUserName,
    this.clearedAt,
  });

  factory GradeClearanceModel.fromJson(Map<String, dynamic> json) {
    return GradeClearanceModel(
      clearanceId: json['clearanceID'] as String? ?? json['clearanceId'] as String? ?? '',
      userId: json['userID'] as String? ?? json['userId'] as String? ?? '',
      termId: json['termID'] as String? ?? json['termId'] as String? ?? '',
      termLabel: json['termLabel'] as String?,
      isCleared: json['isCleared'] as bool? ?? false,
      clearedByUserId: json['clearedByUserID'] as String? ?? json['clearedByUserId'] as String?,
      clearedByUserName: json['clearedByUserName'] as String?,
      clearedAt: json['clearedAt'] != null
          ? DateTime.tryParse(json['clearedAt'] as String)
          : null,
    );
  }
}

class UserSearchResultModel {
  final String userId;
  final String firstname;
  final String lastname;
  final String email;
  final int? programId;
  final String? programCode;
  final int? yearLevel;
  final int? studentStatus;
  final int role;
  final String? roleName;

  const UserSearchResultModel({
    required this.userId,
    required this.firstname,
    required this.lastname,
    required this.email,
    this.programId,
    this.programCode,
    this.yearLevel,
    this.studentStatus,
    required this.role,
    this.roleName,
  });

  factory UserSearchResultModel.fromJson(Map<String, dynamic> json) {
    return UserSearchResultModel(
      userId: json['userID'] as String? ?? json['userId'] as String? ?? '',
      firstname: json['firstname'] as String? ?? json['firstName'] as String? ?? '',
      lastname: json['lastname'] as String? ?? json['lastName'] as String? ?? '',
      email: json['email'] as String? ?? '',
      programId: (json['programID'] as num?)?.toInt() ?? (json['programId'] as num?)?.toInt(),
      programCode: json['programCode'] as String?,
      yearLevel: (json['yearLevel'] as num?)?.toInt(),
      studentStatus: (json['studentStatus'] as num?)?.toInt(),
      role: (json['role'] as num?)?.toInt() ?? 5,
      roleName: json['roleName'] as String?,
    );
  }

  String get fullName => '$firstname $lastname'.trim();
}

class GradeModel {
  final String gradeId;
  final String studyLoadId;
  final double? midtermGrade;
  final double? finalGrade;

  /// When the Registrar changed this mark after it was first recorded, or null if nobody did.
  /// Shown to the student: a grade that was corrected is not the same as one that was right
  /// the first time, and noticing the number has quietly moved is worse than being told.
  final DateTime? modifiedAt;
  final int? remarks;
  final String? remarksLabel;
  final String? submittedByUserID;
  final String? teacherName;
  final DateTime? dateSubmitted;
  final String? studentUserId;
  final String? studentName;
  final String? subjectCode;
  final String? subjectTitle;
  final String? className;
  final double? units;

  /// Which term this mark belongs to. The whole record is fetched in one go and sorted into
  /// terms here, so each grade has to know its own.
  final String? termId;

  const GradeModel({
    required this.gradeId,
    required this.studyLoadId,
    this.midtermGrade,
    this.finalGrade,
    this.modifiedAt,
    this.remarks,
    this.remarksLabel,
    this.submittedByUserID,
    this.teacherName,
    this.dateSubmitted,
    this.studentUserId,
    this.studentName,
    this.subjectCode,
    this.subjectTitle,
    this.className,
    this.termId,
    this.units,
  });

  /// 1 passed, 2 failed, as the server judged it by the school's passing mark; null without a
  /// final grade. The usual 3.0 is only for a final grade that came without a verdict.
  int? get verdict => remarks ?? (finalGrade == null ? null : (finalGrade! <= 3.0 ? 1 : 2));

  factory GradeModel.fromJson(Map<String, dynamic> json) {
    return GradeModel(
      gradeId: json['gradeId'] as String? ?? json['gradeID'] as String? ?? '',
      studyLoadId: json['studyLoadId'] as String? ?? json['studyLoadID'] as String? ?? '',
      midtermGrade: (json['midtermGrade'] as num?)?.toDouble(),
      finalGrade: (json['finalGrade'] as num?)?.toDouble(),
      modifiedAt: DateTime.tryParse(json['modifiedAt']?.toString() ?? ''),
      remarks: (json['remarks'] as num?)?.toInt(),
      remarksLabel: json['remarksLabel'] as String?,
      submittedByUserID: json['submittedByUserID'] as String? ?? json['submittedByUserId'] as String?,
      teacherName: json['teacherName'] as String?,
      dateSubmitted: json['dateSubmitted'] != null
          ? DateTime.tryParse(json['dateSubmitted'] as String)
          : null,
      studentUserId: json['studentUserId'] as String? ?? json['studentUserID'] as String?,
      studentName: json['studentName'] as String?,
      subjectCode: json['subjectCode'] as String?,
      subjectTitle: json['subjectTitle'] as String?,
      className: json['className'] as String?,
      termId: json['termId'] as String? ?? json['termID'] as String?,
      units: (json['units'] as num?)?.toDouble(),
    );
  }

  bool get isMidtermSubmitted => midtermGrade != null;
  bool get isFinalSubmitted => finalGrade != null;
}

class SubmitGradeBatchItemModel {
  final String studyLoadId;
  final double? midtermGrade;
  final double? finalGrade;

  const SubmitGradeBatchItemModel({
    required this.studyLoadId,
    this.midtermGrade,
    this.finalGrade,
  });

  Map<String, dynamic> toJson() => {
        'studyLoadId': studyLoadId,
        'midtermGrade': midtermGrade,
        'finalGrade': finalGrade,
      };
}

class SubmitGradeBatchModel {
  final String classId;
  final List<SubmitGradeBatchItemModel> grades;

  const SubmitGradeBatchModel({
    required this.classId,
    required this.grades,
  });

  Map<String, dynamic> toJson() => {
        'classId': classId,
        'grades': grades.map((g) => g.toJson()).toList(),
      };
}

class GradeBatchFailedItemModel {
  final String studyLoadId;
  final String reason;

  const GradeBatchFailedItemModel({
    required this.studyLoadId,
    required this.reason,
  });

  factory GradeBatchFailedItemModel.fromJson(Map<String, dynamic> json) {
    return GradeBatchFailedItemModel(
      studyLoadId: json['studyLoadId'] as String? ?? json['studyLoadID'] as String? ?? '',
      reason: json['reason'] as String? ?? 'Unknown error',
    );
  }
}

class GradeBatchResultModel {
  final List<GradeModel> succeeded;
  final List<GradeBatchFailedItemModel> failed;

  const GradeBatchResultModel({
    this.succeeded = const [],
    this.failed = const [],
  });

  factory GradeBatchResultModel.fromJson(Map<String, dynamic> json) {
    return GradeBatchResultModel(
      succeeded: (json['succeeded'] as List<dynamic>?)
              ?.map((e) => GradeModel.fromJson(e as Map<String, dynamic>))
              .toList() ??
          [],
      failed: (json['failed'] as List<dynamic>?)
              ?.map((e) =>
                  GradeBatchFailedItemModel.fromJson(e as Map<String, dynamic>))
              .toList() ??
          [],
    );
  }
}

/// DBTC-Cebu collegiate grades: 1.0 to 5.0 in steps of 0.1, plus the quarter
/// steps (1.25, 1.75 …). 3.0 and below is Passed; above 3.0 is Failed.
const double kMinGrade = 1.0;
const double kMaxGrade = 5.0;
const String kGradeScaleMessage =
    'Must be from 1.0 to 5.0 in steps of 0.1 (1.25, 1.75 … also allowed)';

bool isValidGradeValue(double value) {
  if (value < kMinGrade - 0.0001 || value > kMaxGrade + 0.0001) return false;
  final hundredths = (value * 100).round();
  if ((value * 100 - hundredths).abs() > 0.001) return false;
  return hundredths % 10 == 0 || hundredths % 25 == 0;
}

String? validateGradeString(String? text) {
  if (text == null || text.trim().isEmpty) return null; // empty is allowed
  final parsed = double.tryParse(text.trim());
  if (parsed == null || !isValidGradeValue(parsed)) {
    return kGradeScaleMessage;
  }
  return null;
}
