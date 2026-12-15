import '../utils/formatters.dart';

class AcademicProgramModel {
  final int programId;
  final String programCode;
  final String programName;

  const AcademicProgramModel({
    required this.programId,
    required this.programCode,
    required this.programName,
  });

  factory AcademicProgramModel.fromJson(Map<String, dynamic> json) {
    return AcademicProgramModel(
      programId: (json['programID'] as num?)?.toInt() ?? (json['programId'] as num?)?.toInt() ?? 0,
      programCode: json['programCode'] as String? ?? '',
      programName: json['programName'] as String? ?? '',
    );
  }

  Map<String, dynamic> toJson() => {
        'programCode': programCode,
        'programName': programName,
      };
}

class AcademicTermModel {
  final String termId;
  final String schoolYear;
  final int semester;
  final bool isActive;

  /// Whether the school has let this term's grades out. Separate from the student's own
  /// clearance: this one is about the term being finished at all.
  final bool areGradesReleased;

  /// The signed-in student's year level in this term, where it is known.
  ///
  /// Not part of the term itself -- a term has no year level, a student's enrollment in it does --
  /// so this is filled in per student by whatever screen knows, and stays null everywhere else.
  final int? studentYearLevel;

  const AcademicTermModel({
    required this.termId,
    required this.schoolYear,
    required this.semester,
    this.isActive = false,
    this.areGradesReleased = false,
    this.studentYearLevel,
  });

  /// The same term, carrying [yearLevel].
  ///
  /// Returns this very object when there is nothing to change, which is the common case -- most
  /// terms have no year level on record. The schedule bloc relies on a selected term being the
  /// same instance as its element of the term list, so needless copies are worth avoiding.
  AcademicTermModel withStudentYearLevel(int? yearLevel) {
    if (yearLevel == studentYearLevel) return this;
    return AcademicTermModel(
      termId: termId,
      schoolYear: schoolYear,
      semester: semester,
      isActive: isActive,
      areGradesReleased: areGradesReleased,
      studentYearLevel: yearLevel,
    );
  }

  factory AcademicTermModel.fromJson(Map<String, dynamic> json) {
    return AcademicTermModel(
      termId: json['termID'] as String? ?? json['termId'] as String? ?? '',
      schoolYear: json['schoolYear'] as String? ?? '',
      semester: (json['semester'] as num?)?.toInt() ?? 1,
      isActive: json['isActive'] as bool? ?? false,
      areGradesReleased: json['areGradesReleased'] as bool? ?? false,
    );
  }

  Map<String, dynamic> toJson() => {
        'schoolYear': schoolYear,
        'semester': semester,
        'isActive': isActive,
      };

  String get label =>
      formatTermLabel(schoolYear, semester, yearLevel: studentYearLevel);
}

class PrerequisiteModel {
  final String prerequisiteId;
  final String subjectId;
  final String prerequisiteSubjectId;
  final String? prerequisiteSubjectCode;
  final String? prerequisiteSubjectTitle;

  const PrerequisiteModel({
    required this.prerequisiteId,
    required this.subjectId,
    required this.prerequisiteSubjectId,
    this.prerequisiteSubjectCode,
    this.prerequisiteSubjectTitle,
  });

  factory PrerequisiteModel.fromJson(Map<String, dynamic> json) {
    return PrerequisiteModel(
      prerequisiteId: json['prerequisiteID'] as String? ?? json['prerequisiteId'] as String? ?? '',
      subjectId: json['subjectID'] as String? ?? json['subjectId'] as String? ?? '',
      prerequisiteSubjectId:
          json['prerequisiteSubjectID'] as String? ?? json['prerequisiteSubjectId'] as String? ?? '',
      prerequisiteSubjectCode:
          json['prerequisiteSubjectCode'] as String?,
      prerequisiteSubjectTitle:
          json['prerequisiteSubjectTitle'] as String?,
    );
  }
}

class SubjectModel {
  final String subjectId;
  final String subjectCode;
  final String subjectTitle;
  final double lecUnits;
  final double labUnits;
  final double lecHours;
  final double labHours;
  final int programId;
  final String? programCode;
  final int yearLevel;
  final int defaultSemester;
  final List<PrerequisiteModel> prerequisites;

  const SubjectModel({
    required this.subjectId,
    required this.subjectCode,
    required this.subjectTitle,
    required this.lecUnits,
    required this.labUnits,
    required this.lecHours,
    required this.labHours,
    required this.programId,
    this.programCode,
    required this.yearLevel,
    required this.defaultSemester,
    this.prerequisites = const [],
  });

  factory SubjectModel.fromJson(Map<String, dynamic> json) {
    return SubjectModel(
      subjectId: json['subjectID'] as String? ?? json['subjectId'] as String? ?? '',
      subjectCode: json['subjectCode'] as String? ?? '',
      subjectTitle: json['subjectTitle'] as String? ?? '',
      lecUnits: (json['lecUnits'] as num?)?.toDouble() ?? 0,
      labUnits: (json['labUnits'] as num?)?.toDouble() ?? 0,
      lecHours: (json['lecHours'] as num?)?.toDouble() ?? 0,
      labHours: (json['labHours'] as num?)?.toDouble() ?? 0,
      programId: (json['programID'] as num?)?.toInt() ?? (json['programId'] as num?)?.toInt() ?? 0,
      programCode: json['programCode'] as String?,
      yearLevel: (json['yearLevel'] as num?)?.toInt() ?? 1,
      defaultSemester: (json['defaultSemester'] as num?)?.toInt() ?? 1,
      prerequisites: (json['prerequisites'] as List<dynamic>?)
              ?.map((e) =>
                  PrerequisiteModel.fromJson(e as Map<String, dynamic>))
              .toList() ??
          [],
    );
  }
}
