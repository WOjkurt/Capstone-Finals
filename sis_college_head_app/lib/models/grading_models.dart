import '../utils/numbers.dart';

/// Where a student stands, as the API derives it from the graduated and left
/// dates: not the regular/irregular standing the Registrar clears, which is its
/// own list. The strings are the API's vocabulary and are sent back verbatim.
class StudentStandings {
  const StudentStandings._();

  static const String studying = 'Studying';
  static const String graduated = 'Graduated';
  static const String left = 'Left';

  static const List<String> all = [studying, graduated, left];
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
  final String? lrn;
  final bool? hasLrn;

  /// The school's own student number, e.g. 23017834.
  final String? studentId;

  /// "Studying", "Graduated" or "Left", as the API derives it from the
  /// graduated/left dates. Shown on the row so a list narrowed to one standing
  /// cannot be mistaken for the whole list.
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
    required this.role,
    this.roleName,
    this.lrn,
    this.hasLrn,
    this.studentId,
    this.standing = StudentStandings.studying,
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
      role: (json['role'] as num?)?.toInt() ?? 5,
      roleName: json['roleName'] as String?,
      lrn: rawLrn,
      hasLrn: rawHasLrn ?? (rawLrn != null && rawLrn.isNotEmpty),
      studentId: json['studentID'] as String? ?? json['studentId'] as String?,
      standing: json['standing'] as String? ?? StudentStandings.studying,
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
    int? role,
    String? roleName,
    String? lrn,
    bool clearLrn = false,
    bool? hasLrn,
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
      role: role ?? this.role,
      roleName: roleName ?? this.roleName,
      lrn: clearLrn ? null : (lrn ?? this.lrn),
      hasLrn: hasLrn ?? this.hasLrn,
      studentId: studentId,
      standing: standing ?? this.standing,
    );
  }
}

/// A student on irregular standing and how far they are from returning to
/// regular. DBTC's rule is 6 units of back major subjects passed.
class IrregularStudentModel {
  final String userId;
  final String studentName;
  final String? lrn;
  final String? programCode;
  final int? yearLevel;
  final DateTime? irregularSince;
  final double backMajorUnitsPassed;
  final bool readyToBeRegular;

  const IrregularStudentModel({
    required this.userId,
    required this.studentName,
    this.lrn,
    this.programCode,
    this.yearLevel,
    this.irregularSince,
    required this.backMajorUnitsPassed,
    required this.readyToBeRegular,
  });

  /// The units the Registrar's rule asks for before a student is regular again.
  static const double unitsToRegular = 6;

  String get progressLabel {
    final passed = backMajorUnitsPassed;
    final text =
        unitsText(passed);
    return '$text/${unitsToRegular.toStringAsFixed(0)} units';
  }

  /// The same student as a search result, so one row can open the study-load
  /// dialog the Students list already uses. The name arrives as one string
  /// here, so it is split the way a search result would be.
  UserSearchResultModel asSearchResult() {
    final parts = studentName.trim().split(RegExp(r'\s+'));
    return UserSearchResultModel(
      userId: userId,
      firstname: parts.isEmpty ? '' : parts.first,
      lastname: parts.length > 1 ? parts.sublist(1).join(' ') : '',
      email: '',
      programCode: programCode,
      yearLevel: yearLevel,
      role: 5,
      lrn: lrn,
      hasLrn: lrn != null && lrn!.isNotEmpty,
    );
  }

  factory IrregularStudentModel.fromJson(Map<String, dynamic> json) {
    final since = json['irregularSince'] as String?;
    return IrregularStudentModel(
      userId: json['userId'] as String? ?? json['userID'] as String? ?? '',
      studentName: json['studentName'] as String? ?? 'Unknown Student',
      lrn: json['lrn'] as String? ?? json['LRN'] as String?,
      programCode: json['programCode'] as String?,
      yearLevel: (json['yearLevel'] as num?)?.toInt(),
      irregularSince: since == null ? null : DateTime.tryParse(since),
      backMajorUnitsPassed:
          (json['backMajorUnitsPassed'] as num?)?.toDouble() ?? 0.0,
      readyToBeRegular: json['readyToBeRegular'] as bool? ?? false,
    );
  }
}
