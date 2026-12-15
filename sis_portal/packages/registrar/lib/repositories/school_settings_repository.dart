import 'dart:convert';
import 'package:http/http.dart' as http;
import '../config/api_config.dart';
import '../services/auth_service.dart';
import '../utils/error_handler.dart';

/// The unit limits the Registrar can change: the summer study load, and how big one subject
/// may be.
class UnitLimitSettings {
  final double summerMaxUnits;
  final double graduatingSummerMaxUnits;

  /// The most units one subject may carry, lecture and laboratory together.
  final double maxSubjectUnits;

  /// The most hours a week one subject may carry, lecture and laboratory together.
  final double maxSubjectHours;

  /// True while the two subject limits are still the built-in defaults.
  final bool subjectLimitsAreDefault;
  final String? updatedBy;
  final DateTime? updatedAt;

  const UnitLimitSettings({
    required this.summerMaxUnits,
    required this.graduatingSummerMaxUnits,
    required this.maxSubjectUnits,
    required this.maxSubjectHours,
    this.subjectLimitsAreDefault = false,
    this.updatedBy,
    this.updatedAt,
  });

  factory UnitLimitSettings.fromJson(Map<String, dynamic> j) => UnitLimitSettings(
        summerMaxUnits: (j['summerMaxUnits'] as num?)?.toDouble() ?? 0,
        graduatingSummerMaxUnits: (j['graduatingSummerMaxUnits'] as num?)?.toDouble() ?? 0,
        maxSubjectUnits: (j['maxSubjectUnits'] as num?)?.toDouble() ?? 12,
        maxSubjectHours: (j['maxSubjectHours'] as num?)?.toDouble() ?? 24,
        subjectLimitsAreDefault: j['subjectLimitsAreDefault'] as bool? ?? false,
        updatedBy: j['updatedBy'] as String?,
        updatedAt: DateTime.tryParse(j['updatedAt'] as String? ?? '')?.toLocal(),
      );
}

/// Setup → Dean's list rules. Units are always the student's regular study load.
class DeansListRules {
  final double maxGwa;
  final double worstGrade;
  final String? updatedBy;
  final DateTime? updatedAt;

  const DeansListRules({required this.maxGwa, required this.worstGrade, this.updatedBy, this.updatedAt});

  factory DeansListRules.fromJson(Map<String, dynamic> j) => DeansListRules(
        maxGwa: (j['maxGwa'] as num?)?.toDouble() ?? 1.7,
        worstGrade: (j['worstGrade'] as num?)?.toDouble() ?? 2.3,
        updatedBy: j['updatedBy'] as String?,
        updatedAt: DateTime.tryParse(j['updatedAt'] as String? ?? '')?.toLocal(),
      );
}


/// Setup → Limits & Rules: whether an unpaid balance hides a student's grades.
class GradeWithholding {
  final bool withholdOnUnpaidBalance;
  final String? updatedBy;
  final DateTime? updatedAt;

  const GradeWithholding({
    required this.withholdOnUnpaidBalance,
    this.updatedBy,
    this.updatedAt,
  });

  factory GradeWithholding.fromJson(Map<String, dynamic> j) => GradeWithholding(
        // Missing means the school has never chosen, and the answer then is what the system
        // has always done -- never "off because the server said nothing".
        withholdOnUnpaidBalance: j['withholdOnUnpaidBalance'] as bool? ?? true,
        updatedBy: j['updatedBy'] as String?,
        updatedAt: DateTime.tryParse(j['updatedAt'] as String? ?? '')?.toLocal(),
      );
}

/// The school's grading system: what marks exist and which of them pass.
class GradingSystem {
  final double minGrade;
  final double maxGrade;
  final double passingGrade;

  /// True while nobody has changed it and the DBTC default is in force.
  final bool isDefault;
  final String steps;
  final String passing;
  final String? updatedBy;
  final DateTime? updatedAt;

  const GradingSystem({
    required this.minGrade,
    required this.maxGrade,
    required this.passingGrade,
    required this.isDefault,
    required this.steps,
    required this.passing,
    this.updatedBy,
    this.updatedAt,
  });

  factory GradingSystem.fromJson(Map<String, dynamic> j) => GradingSystem(
        minGrade: (j['minGrade'] as num?)?.toDouble() ?? 1.0,
        maxGrade: (j['maxGrade'] as num?)?.toDouble() ?? 5.0,
        passingGrade: (j['passingGrade'] as num?)?.toDouble() ?? 3.0,
        isDefault: j['isDefault'] as bool? ?? true,
        steps: j['steps'] as String? ?? '',
        passing: j['passing'] as String? ?? '',
        updatedBy: j['updatedBy'] as String?,
        updatedAt: DateTime.tryParse(j['updatedAt'] as String? ?? '')?.toLocal(),
      );
}

class SchoolSettingsRepository {
  final AuthService _auth;
  final http.Client _client;
  SchoolSettingsRepository(this._auth, {http.Client? client}) : _client = client ?? http.Client();

  Future<UnitLimitSettings> getUnitLimits() => _send(null);

  Future<UnitLimitSettings> saveUnitLimits({
    required double summer,
    required double graduating,
    required double maxSubjectUnits,
    required double maxSubjectHours,
  }) =>
      _send({
        'summerMaxUnits': summer,
        'graduatingSummerMaxUnits': graduating,
        'maxSubjectUnits': maxSubjectUnits,
        'maxSubjectHours': maxSubjectHours,
      });

  Future<DeansListRules> getDeansListRules() async => DeansListRules.fromJson(await _raw('deans-list', null));

  Future<DeansListRules> saveDeansListRules({required double maxGwa, required double worstGrade}) async =>
      DeansListRules.fromJson(await _raw('deans-list', {'maxGwa': maxGwa, 'worstGrade': worstGrade}));

  Future<GradeWithholding> getGradeWithholding() async =>
      GradeWithholding.fromJson(await _raw('grade-withholding', null));

  Future<GradeWithholding> saveGradeWithholding({required bool withhold}) async =>
      GradeWithholding.fromJson(await _raw('grade-withholding', {'withholdOnUnpaidBalance': withhold}));

  Future<GradingSystem> getGradingSystem() async => GradingSystem.fromJson(await _raw('grading-system', null));

  Future<GradingSystem> saveGradingSystem({required double passingGrade}) async =>
      GradingSystem.fromJson(await _raw('grading-system', {'passingGrade': passingGrade}));

  Future<UnitLimitSettings> _send(Object? body) async => UnitLimitSettings.fromJson(await _raw('unit-limits', body));

  Future<Map<String, dynamic>> _raw(String path, Object? body) async {
    final headers = await _auth.getAuthHeaders();
    final uri = Uri.parse('$baseUrl/api/school-settings/$path');
    final res = body == null
        ? await _client.get(uri, headers: headers)
        : await _client.put(uri, headers: {...headers, 'Content-Type': 'application/json'}, body: jsonEncode(body));
    if (res.statusCode != 200) {
      String message = 'Request failed (${res.statusCode}).';
      try {
        message = (jsonDecode(res.body) as Map<String, dynamic>)['message'] as String? ?? message;
      } catch (_) {}
      throw ApiException(statusCode: res.statusCode, message: message);
    }
    return jsonDecode(res.body) as Map<String, dynamic>;
  }
}
