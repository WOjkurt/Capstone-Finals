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

  /// The day the Registrar marked them graduated; null while they are still studying.
  final DateTime? graduatedOn;
  final int role;
  final String? roleName;
  final String? lrn;
  final bool? hasLrn;

  /// DBTC student ID (e.g. 25060208); empty until the school assigns one.
  final String? studentId;

  /// False for a student imported from Excel who hasn't signed in yet (their school email can still be set).
  final bool hasSignedIn;

  /// "Studying", "Graduated" or "Left", as the API derives it from the graduated/left dates.
  /// Shown on the row so a list narrowed to one standing cannot be mistaken for the whole list.
  final String standing;

  const UserSearchResultModel({
    required this.userId,
    required this.firstname,
    required this.lastname,
    required this.email,
    this.programId,
    this.programCode,
    this.yearLevel,
    this.studentStatus,
    this.graduatedOn,
    required this.role,
    this.roleName,
    this.lrn,
    this.hasLrn,
    this.studentId,
    this.hasSignedIn = true,
    this.standing = 'Studying',
  });

  factory UserSearchResultModel.fromJson(Map<String, dynamic> json) {
    String fn = json['firstname'] as String? ?? json['firstName'] as String? ?? '';
    String ln = json['lastname'] as String? ?? json['lastName'] as String? ?? '';
    if (fn.isEmpty && ln.isEmpty && json['fullName'] != null) {
      final parts = (json['fullName'] as String).trim().split(' ');
      if (parts.length > 1) {
        fn = parts.first;
        ln = parts.sublist(1).join(' ');
      } else {
        fn = parts.first;
      }
    }
    final rawLrn = json['lrn'] as String? ?? json['LRN'] as String?;
    final rawHasLrn = json['hasLrn'] as bool? ?? json['HasLrn'] as bool?;

    return UserSearchResultModel(
      userId: json['userID'] as String? ?? json['userId'] as String? ?? '',
      firstname: fn,
      lastname: ln,
      email: json['email'] as String? ?? '',
      programId: (json['programID'] as num?)?.toInt() ?? (json['programId'] as num?)?.toInt(),
      programCode: json['programCode'] as String?,
      yearLevel: (json['yearLevel'] as num?)?.toInt(),
      studentStatus: (json['studentStatus'] as num?)?.toInt(),
      graduatedOn: DateTime.tryParse(json['graduatedOn'] as String? ?? ''),
      role: (json['role'] as num?)?.toInt() ?? 5,
      roleName: json['roleName'] as String?,
      lrn: rawLrn,
      hasLrn: rawHasLrn ?? (rawLrn != null && rawLrn.isNotEmpty),
      studentId: json['studentID'] as String? ?? json['studentId'] as String?,
      hasSignedIn: json['hasSignedIn'] as bool? ?? true,
      standing: json['standing'] as String? ??
          // Older API builds do not send it; fall back to the one date the row already carries.
          (DateTime.tryParse(json['graduatedOn'] as String? ?? '') != null ? 'Graduated' : 'Studying'),
    );
  }

  String get fullName => '$firstname $lastname'.trim();

  UserSearchResultModel copyWith({
    String? userId,
    String? firstname,
    String? lastname,
    String? email,
    int? programId,
    String? programCode,
    int? yearLevel,
    int? studentStatus,
    DateTime? graduatedOn,
    bool clearGraduatedOn = false,
    int? role,
    String? roleName,
    String? lrn,
    bool clearLrn = false,
    bool? hasLrn,
    String? studentId,
    String? standing,
  }) {
    return UserSearchResultModel(
      userId: userId ?? this.userId,
      firstname: firstname ?? this.firstname,
      lastname: lastname ?? this.lastname,
      email: email ?? this.email,
      programId: programId ?? this.programId,
      programCode: programCode ?? this.programCode,
      yearLevel: yearLevel ?? this.yearLevel,
      studentStatus: studentStatus ?? this.studentStatus,
      graduatedOn: clearGraduatedOn ? null : (graduatedOn ?? this.graduatedOn),
      role: role ?? this.role,
      roleName: roleName ?? this.roleName,
      lrn: clearLrn ? null : (lrn ?? this.lrn),
      hasLrn: hasLrn ?? this.hasLrn,
      studentId: studentId ?? this.studentId,
      hasSignedIn: hasSignedIn,
      standing: standing ?? this.standing,
    );
  }
}

/// Suggested next year level from the API (75% of the year's units passed).
/// The Registrar always makes the final decision.
class YearLevelSuggestionModel {
  final int currentYearLevel;
  final int suggestedYearLevel;
  final bool isFinalYear;
  final String reason;
  final List<String> failedSubjectCodes;
  final double passedUnits;
  final double totalUnits;
  final int ungradedSubjects;

  const YearLevelSuggestionModel({
    required this.currentYearLevel,
    required this.suggestedYearLevel,
    required this.isFinalYear,
    required this.reason,
    this.failedSubjectCodes = const [],
    this.passedUnits = 0,
    this.totalUnits = 0,
    this.ungradedSubjects = 0,
  });

  bool get movesUp => suggestedYearLevel > currentYearLevel;

  factory YearLevelSuggestionModel.fromJson(Map<String, dynamic> json) {
    return YearLevelSuggestionModel(
      currentYearLevel: json['currentYearLevel'] as int,
      suggestedYearLevel: json['suggestedYearLevel'] as int,
      isFinalYear: json['isFinalYear'] as bool? ?? false,
      reason: json['reason'] as String? ?? '',
      failedSubjectCodes:
          (json['failedSubjectCodes'] as List?)?.cast<String>() ?? const [],
      passedUnits: (json['passedUnits'] as num?)?.toDouble() ?? 0,
      totalUnits: (json['totalUnits'] as num?)?.toDouble() ?? 0,
      ungradedSubjects: (json['ungradedSubjects'] as num?)?.toInt() ?? 0,
    );
  }
}

/// One grade in a student's history, as the Registrar sees it.
class StudentGradeModel {
  final String gradeId;
  final String? subjectCode;
  final String? subjectTitle;
  final String? className;
  final double? units;
  final double? midtermGrade;
  final double? finalGrade;
  final int? remarks; // 1 Passed, 2 Failed
  final String? termId;
  final String? schoolYear;
  final int? semester;
  final String? termLabel;

  /// The year the student was in that term (from the enrollment, or the subjects for imported
  /// records). Null when the server had nothing to go on.
  final int? yearLevel;
  final int? loadStatus; // 1 Enrolled, 2 Dropped, 3 Withdrawn, 4 Pending, 5 Rejected
  final String? teacherName;

  /// When the Registrar last changed this mark, or null if nobody has.
  final DateTime? modifiedAt;

  /// Only the active term's marks can be changed. The server decides this, not the screen.
  final bool canModify;

  const StudentGradeModel({
    required this.gradeId,
    this.subjectCode,
    this.subjectTitle,
    this.className,
    this.units,
    this.midtermGrade,
    this.finalGrade,
    this.remarks,
    this.termId,
    this.schoolYear,
    this.semester,
    this.termLabel,
    this.yearLevel,
    this.loadStatus,
    this.teacherName,
    this.modifiedAt,
    this.canModify = false,
  });

  bool get isPassed => remarks == 1;
  bool get isFailed => remarks == 2;

  factory StudentGradeModel.fromJson(Map<String, dynamic> json) {
    return StudentGradeModel(
      gradeId: json['gradeId']?.toString() ?? '',
      subjectCode: json['subjectCode'] as String?,
      subjectTitle: json['subjectTitle'] as String?,
      className: json['className'] as String?,
      units: (json['units'] as num?)?.toDouble(),
      midtermGrade: (json['midtermGrade'] as num?)?.toDouble(),
      finalGrade: (json['finalGrade'] as num?)?.toDouble(),
      remarks: (json['remarks'] as num?)?.toInt(),
      termId: json['termId']?.toString(),
      schoolYear: json['schoolYear'] as String?,
      semester: (json['semester'] as num?)?.toInt(),
      termLabel: json['termLabel'] as String?,
      yearLevel: (json['yearLevel'] as num?)?.toInt(),
      loadStatus: (json['loadStatus'] as num?)?.toInt(),
      teacherName: json['teacherName'] as String?,
      modifiedAt: DateTime.tryParse(json['modifiedAt']?.toString() ?? ''),
      canModify: json['canModify'] == true,
    );
  }
}

/// Subject codes failed on an enrolled load and not passed in any later attempt
/// (a subject credited from another school also counts as passed).
List<String> unresolvedFailedSubjects(List<StudentGradeModel> grades,
    {Iterable<String> creditedCodes = const []}) {
  final counted = grades.where((g) => g.loadStatus == null || g.loadStatus == 1);
  final passed = {
    ...counted.where((g) => g.isPassed).map((g) => g.subjectCode),
    ...creditedCodes,
  };
  final failed = counted
      .where((g) => g.isFailed && !passed.contains(g.subjectCode))
      .map((g) => g.subjectCode ?? '?')
      .toSet()
      .toList()
    ..sort();
  return failed;
}

/// A DBTC subject credited from another school (transferees, shiftees).
class CreditedSubjectModel {
  final String creditedSubjectId;
  final String subjectId;
  final String subjectCode;
  final String subjectTitle;
  final double units;
  final int yearLevel;
  final String sourceSchool;
  final String? sourceSubjectCode;
  final String? grade;
  final String? schoolYear;
  final String? recordedBy;

  /// Units the Registrar credited; can be fewer than [units] (the DBTC subject's).
  final double creditedUnits;

  /// 1 = from a previous school, 2 = cross-enrolled during a DBTC term.
  final int kind;
  final String? termId;
  final String? termLabel;

  bool get isCrossEnrollment => kind == 2;

  /// Fewer units than the subject has: it still has to be taken.
  bool get isPartial => creditedUnits < units;

  const CreditedSubjectModel({
    required this.creditedSubjectId,
    required this.subjectId,
    required this.subjectCode,
    required this.subjectTitle,
    this.units = 0,
    this.yearLevel = 0,
    required this.sourceSchool,
    this.sourceSubjectCode,
    this.grade,
    this.schoolYear,
    this.recordedBy,
    double? creditedUnits,
    this.kind = 1,
    this.termId,
    this.termLabel,
  }) : creditedUnits = creditedUnits ?? units;

  factory CreditedSubjectModel.fromJson(Map<String, dynamic> json) {
    return CreditedSubjectModel(
      creditedSubjectId: json['creditedSubjectId']?.toString() ?? '',
      subjectId: json['subjectId']?.toString() ?? '',
      subjectCode: json['subjectCode'] as String? ?? '',
      subjectTitle: json['subjectTitle'] as String? ?? '',
      units: (json['units'] as num?)?.toDouble() ?? 0,
      yearLevel: (json['yearLevel'] as num?)?.toInt() ?? 0,
      sourceSchool: json['sourceSchool'] as String? ?? '',
      sourceSubjectCode: json['sourceSubjectCode'] as String?,
      grade: json['grade'] as String?,
      schoolYear: json['schoolYear'] as String?,
      recordedBy: json['recordedBy'] as String?,
      creditedUnits: (json['creditedUnits'] as num?)?.toDouble(),
      termId: json['termId']?.toString(),
      kind: (json['kind'] as num?)?.toInt() ?? 1,
      termLabel: json['termLabel'] as String?,
    );
  }
}

/// One row of the end-of-year promotion list.
class StudentPromotionModel {
  final String userId;
  final String fullName;
  final String? lrn;
  final YearLevelSuggestionModel suggestion;

  const StudentPromotionModel({
    required this.userId,
    required this.fullName,
    this.lrn,
    required this.suggestion,
  });

  factory StudentPromotionModel.fromJson(Map<String, dynamic> json) {
    return StudentPromotionModel(
      userId: json['userId']?.toString() ?? '',
      fullName: json['fullName'] as String? ?? '',
      lrn: json['lrn'] as String?,
      suggestion: YearLevelSuggestionModel.fromJson(
          json['suggestion'] as Map<String, dynamic>),
    );
  }
}
