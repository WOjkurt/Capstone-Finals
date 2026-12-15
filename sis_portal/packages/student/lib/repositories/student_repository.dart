import 'dart:convert';
import 'package:http/http.dart' as http;
import '../config/api_config.dart';
import '../models/class_models.dart';
import '../models/grading_models.dart';
import '../models/payment_models.dart';
import '../models/setup_models.dart';
import '../models/student_models.dart';
import '../services/auth_service.dart';
import '../utils/error_handler.dart';

String _extractMessage(String body) {
  try {
    final j = jsonDecode(body) as Map<String, dynamic>;
    return (j['message'] ?? j['error'] ?? body).toString();
  } catch (_) {
    return body;
  }
}

class StudentRepository {
  final AuthService _auth;

  StudentRepository(this._auth);

  Future<AcademicTermModel?> getActiveTerm() async {
    final headers = await _auth.getAuthHeaders();
    final uri = Uri.parse('$baseUrl/api/academicterms/active');
    final res = await http.get(uri, headers: headers);

    if (res.statusCode == 404) {
      return null;
    }

    if (res.statusCode != 200) {
      throw ApiException(
        statusCode: res.statusCode,
        message: _extractMessage(res.body),
      );
    }

    final data = jsonDecode(res.body) as Map<String, dynamic>;
    return AcademicTermModel.fromJson(data);
  }

  Future<List<StudentScheduleItemModel>> getMySchedule(
    String userId,
    String termId,
  ) async {
    final headers = await _auth.getAuthHeaders();
    final uri = Uri.parse('$baseUrl/api/studyloads/student/$userId')
        .replace(queryParameters: {'termId': termId});
    final res = await http.get(uri, headers: headers);

    if (res.statusCode != 200) {
      throw ApiException(
        statusCode: res.statusCode,
        message: _extractMessage(res.body),
      );
    }

    final list = jsonDecode(res.body) as List<dynamic>;
    return list
        .map((e) => StudentScheduleItemModel.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<List<AcademicTermModel>> getAllTerms() async {
    final headers = await _auth.getAuthHeaders();
    final uri = Uri.parse('$baseUrl/api/academicterms');
    final res = await http.get(uri, headers: headers);

    if (res.statusCode != 200) {
      throw ApiException(
        statusCode: res.statusCode,
        message: _extractMessage(res.body),
      );
    }

    final list = jsonDecode(res.body) as List<dynamic>;
    return list
        .map((e) => AcademicTermModel.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<List<GradeClearanceModel>> getGradeClearances(String userId) async {
    final headers = await _auth.getAuthHeaders();
    final uri = Uri.parse('$baseUrl/api/gradeclearances/$userId');
    final res = await http.get(uri, headers: headers);

    if (res.statusCode != 200) {
      throw ApiException(
        statusCode: res.statusCode,
        message: _extractMessage(res.body),
      );
    }

    final list = jsonDecode(res.body) as List<dynamic>;
    return list
        .map((e) => GradeClearanceModel.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  /// Why this term's grades are not showing, when they are not.
  ///
  /// The grades endpoint simply omits what a student may not see, so an empty list means
  /// either "nothing entered yet" or "withheld" and the app cannot tell which. This says
  /// which, and names the office to go and see.
  ///
  /// Returns null when nothing is withheld, or when the call fails -- a missing explanation
  /// should never be what stops the grades page from rendering.
  Future<String?> getGradeVisibilityMessage() async {
    try {
      final headers = await _auth.getAuthHeaders();
      final uri = Uri.parse('$baseUrl/api/Me/grade-visibility');
      final res = await http.get(uri, headers: headers);
      if (res.statusCode != 200) return null;
      final body = jsonDecode(res.body) as Map<String, dynamic>;
      if (body['withheld'] != true) return null;
      return body['message'] as String?;
    } catch (_) {
      return null;
    }
  }

  /// Which year level the student was in, per term id.
  ///
  /// Soft-failing on purpose. A year level is a nicety on a label; a schedule or a set of marks
  /// is the thing the student came for. If this call fails the terms simply read without it,
  /// rather than the whole screen reporting an error over a missing ordinal.
  Future<Map<String, int>> getTermYearLevels() async {
    try {
      final headers = await _auth.getAuthHeaders();
      final uri = Uri.parse('$baseUrl/api/Me/term-year-levels');
      final res = await http.get(uri, headers: headers);
      if (res.statusCode != 200) return const {};
      final body = jsonDecode(res.body) as Map<String, dynamic>;
      return body.map((k, v) => MapEntry(k, (v as num).toInt()));
    } catch (_) {
      return const {};
    }
  }

  /// What Accounting has recorded for each of the student's own terms, newest first.
  ///
  /// Not a list of payments: the system stores no amounts at all, only what the office settled
  /// per term.
  ///
  /// Throws when the lookup fails, rather than answering with an empty list. An empty list
  /// means "the office has recorded nothing for you", and a failure dressed up as that made the
  /// whole section vanish without a word -- which testers reported as the screen not changing.
  /// The caller catches it, so the clearance list beside it still shows.
  Future<List<StudentPaymentStatusModel>> getMyPaymentStatuses() async {
    final headers = await _auth.getAuthHeaders();
    final uri = Uri.parse('$baseUrl/api/Me/payment-statuses');
    final res = await http.get(uri, headers: headers);
    if (res.statusCode != 200) {
      throw ApiException(
        statusCode: res.statusCode,
        message: _extractMessage(res.body),
      );
    }
    final list = jsonDecode(res.body) as List<dynamic>;
    return list
        .map((e) => StudentPaymentStatusModel.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  /// Every grade the student is allowed to see, or one term's worth when [termId] is given.
  ///
  /// The app asks for the lot: a student's record is small, the server already decides what
  /// they may see, and fetching it once means moving between terms costs nothing -- and that
  /// the screen can open on a term that actually has marks in it.
  Future<List<GradeModel>> getGrades(String userId, [String? termId]) async {
    final headers = await _auth.getAuthHeaders();
    final uri = Uri.parse('$baseUrl/api/grades/student/$userId')
        .replace(queryParameters: termId == null ? null : {'termId': termId});
    final res = await http.get(uri, headers: headers);

    if (res.statusCode != 200) {
      throw ApiException(
        statusCode: res.statusCode,
        message: _extractMessage(res.body),
      );
    }

    final list = jsonDecode(res.body) as List<dynamic>;
    return list
        .map((e) => GradeModel.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<StudentProfileModel> getMyProfile() async {
    final headers = await _auth.getAuthHeaders();
    final uri = Uri.parse('$baseUrl/api/userdetails/me');
    final res = await http.get(uri, headers: headers);

    if (res.statusCode != 200) {
      throw ApiException(
        statusCode: res.statusCode,
        message: _extractMessage(res.body),
      );
    }

    final data = jsonDecode(res.body) as Map<String, dynamic>;
    return StudentProfileModel.fromJson(data);
  }
}
