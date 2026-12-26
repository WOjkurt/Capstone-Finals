import 'dart:convert';
import 'package:http/http.dart' as http;
import '../config/api_config.dart';
import '../models/enrollment_models.dart';
import '../models/setup_models.dart';
import '../services/auth_service.dart';
import '../utils/error_handler.dart';

String _extractMessage(String body) {
  try {
    final decoded = jsonDecode(body);
    if (decoded is Map<String, dynamic>) {
      if (decoded['message'] != null) return decoded['message'].toString();
      if (decoded['error'] != null) return decoded['error'].toString();
      if (decoded['detail'] != null) return decoded['detail'].toString();
      if (decoded['title'] != null) return decoded['title'].toString();
      if (decoded['errors'] != null && decoded['errors'] is Map) {
        final errMap = decoded['errors'] as Map;
        final firstList = errMap.values.firstWhere((v) => v is List && v.isNotEmpty, orElse: () => null);
        if (firstList != null && (firstList as List).isNotEmpty) {
          return firstList.first.toString();
        }
      }
    }
    return body;
  } catch (_) {
    return body;
  }
}

class EnrollmentRepository {
  final AuthService _auth;
  EnrollmentRepository(this._auth);

  Future<List<EnrollmentResponseModel>> getUnprocessedResponses() async {
    final headers = await _auth.getAuthHeaders();
    final res =
        await http.get(Uri.parse('$baseUrl/api/EnrollmentResponses/unprocessed'), headers: headers);
    if (res.statusCode != 200) throw ApiException(statusCode: res.statusCode, message: _extractMessage(res.body));
    return (jsonDecode(res.body) as List)
        .map((e) => EnrollmentResponseModel.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  /// The Enrollment list. Everything but [status] is optional, and an omitted filter does not
  /// narrow: only the ones she actually chose are sent, so the query string stays readable in
  /// the network log when something goes wrong.
  Future<List<EnrollmentApplicationModel>> getApplications(
    String? status, {
    String? schoolYear,
    int? semester,
    int? yearLevel,
    bool? isReturning,
    int? programId,
    bool? enrollmentFeePaid,
    DateTime? confirmedFrom,
    DateTime? confirmedTo,
    String? search,
    String? studentUserId,
  }) async {
    final headers = await _auth.getAuthHeaders();
    String day(DateTime d) => '${d.year.toString().padLeft(4, '0')}-'
        '${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
    final params = <String, String>{
      if (schoolYear != null && schoolYear.isNotEmpty) 'schoolYear': schoolYear,
      if (semester != null) 'semester': '$semester',
      if (yearLevel != null) 'yearLevel': '$yearLevel',
      if (isReturning != null) 'isReturning': '$isReturning',
      if (programId != null) 'programID': '$programId',
      if (enrollmentFeePaid != null) 'enrollmentFeePaid': '$enrollmentFeePaid',
      if (confirmedFrom != null) 'confirmedFrom': day(confirmedFrom),
      if (confirmedTo != null) 'confirmedTo': day(confirmedTo),
      if (search != null && search.trim().isNotEmpty) 'search': search.trim(),
      if (studentUserId != null && studentUserId.isNotEmpty) 'studentUserID': studentUserId,
    };
    if (status != null) params['status'] = status;
    final uri = Uri.parse('$baseUrl/api/EnrollmentApplications')
        .replace(queryParameters: params.isEmpty ? null : params);
    final res = await http.get(uri, headers: headers);
    if (res.statusCode != 200) throw ApiException(statusCode: res.statusCode, message: _extractMessage(res.body));
    return (jsonDecode(res.body) as List)
        .map((e) => EnrollmentApplicationModel.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<List<EnrollmentApplicationModel>> getApprovedApplications() async {
    final headers = await _auth.getAuthHeaders();
    final res = await http
        .get(Uri.parse('$baseUrl/api/EnrollmentApplications/approved'), headers: headers);
    if (res.statusCode != 200) throw ApiException(statusCode: res.statusCode, message: _extractMessage(res.body));
    return (jsonDecode(res.body) as List)
        .map((e) => EnrollmentApplicationModel.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<EnrollmentApplicationModel> getApplicationById(String id) async {
    final headers = await _auth.getAuthHeaders();
    final res =
        await http.get(Uri.parse('$baseUrl/api/EnrollmentApplications/$id'), headers: headers);
    if (res.statusCode != 200) throw ApiException(statusCode: res.statusCode, message: _extractMessage(res.body));
    return EnrollmentApplicationModel.fromJson(
        jsonDecode(res.body) as Map<String, dynamic>);
  }

  Future<void> createApplication({
    required String responseId,
    required int programId,
    required String termId,
    required EnrollmentFormModel form,
    required List<ContactModel> contacts,
  }) async {
    final headers = await _auth.getAuthHeaders();
    final body = jsonEncode({
      'responseID': responseId,
      'programID': programId,
      'termID': termId,
      'form': form.toJson(),
      'contacts': contacts.map((c) => c.toJson()).toList(),
    });
    final res = await http.post(
        Uri.parse('$baseUrl/api/EnrollmentApplications'),
        headers: headers,
        body: body);
    if (res.statusCode != 201) throw ApiException(statusCode: res.statusCode, message: _extractMessage(res.body));
  }

  /// [unpaidFeeReason] is needed when Accounting has not recorded the enrollment fee.
  Future<void> approveApplication(String id, {int? yearLevel, String? unpaidFeeReason}) async {
    final headers = await _auth.getAuthHeaders();
    final body = jsonEncode({'yearLevel': ?yearLevel, 'unpaidFeeReason': ?unpaidFeeReason});
    final res = await http.patch(
        Uri.parse('$baseUrl/api/EnrollmentApplications/$id/approve'),
        headers: headers,
        body: body);
    if (res.statusCode != 200) throw ApiException(statusCode: res.statusCode, message: _extractMessage(res.body));
  }

  Future<void> rejectApplication(String id, {String? reason}) async {
    final headers = await _auth.getAuthHeaders();
    final body = reason != null ? jsonEncode({'reason': reason}) : '{}';
    final res = await http.patch(
        Uri.parse('$baseUrl/api/EnrollmentApplications/$id/reject'),
        headers: headers,
        body: body);
    if (res.statusCode != 200) throw ApiException(statusCode: res.statusCode, message: _extractMessage(res.body));
  }

  /// Confirms this term's enrollment: the step that produces the Enrollment Sheet.
  /// [unpaidFeeReason] is needed when Accounting has not recorded the enrollment fee.
  Future<EnrollmentApplicationModel> confirmEnrollment(String id, {String? unpaidFeeReason}) async {
    final headers = await _auth.getAuthHeaders();
    final res = await http.patch(
        Uri.parse('$baseUrl/api/EnrollmentApplications/$id/confirm'),
        headers: headers,
        body: unpaidFeeReason != null ? jsonEncode({'unpaidFeeReason': unpaidFeeReason}) : '{}');
    if (res.statusCode != 200) throw ApiException(statusCode: res.statusCode, message: _extractMessage(res.body));
    return EnrollmentApplicationModel.fromJson(jsonDecode(res.body) as Map<String, dynamic>);
  }

  /// Sends the enrollment confirmation email again. Returns the addresses it reached.
  Future<List<String>> resendConfirmation(String id) async {
    final headers = await _auth.getAuthHeaders();
    final res = await http.post(
        Uri.parse('$baseUrl/api/EnrollmentApplications/$id/resend-confirmation'),
        headers: headers);
    if (res.statusCode != 200) throw ApiException(statusCode: res.statusCode, message: _extractMessage(res.body));
    final sentTo = (jsonDecode(res.body) as Map<String, dynamic>)['sentTo'] as List? ?? const [];
    return sentTo.map((e) => e.toString()).toList();
  }

  /// Withdraws this term's enrollment. The student keeps their account.
  Future<EnrollmentApplicationModel> withdrawEnrollment(String id, {String? reason}) async {
    final headers = await _auth.getAuthHeaders();
    final res = await http.patch(
        Uri.parse('$baseUrl/api/EnrollmentApplications/$id/withdraw'),
        headers: {...headers, 'Content-Type': 'application/json'},
        body: jsonEncode({'reason': reason}));
    if (res.statusCode != 200) throw ApiException(statusCode: res.statusCode, message: _extractMessage(res.body));
    return EnrollmentApplicationModel.fromJson(jsonDecode(res.body) as Map<String, dynamic>);
  }

  Future<Map<String, dynamic>> linkAccount(String id, String email) async {
    final headers = await _auth.getAuthHeaders();
    final res = await http.patch(
        Uri.parse('$baseUrl/api/EnrollmentApplications/$id/link-account'),
        headers: headers,
        body: jsonEncode({'email': email}));
    if (res.statusCode != 200) throw ApiException(statusCode: res.statusCode, message: _extractMessage(res.body));
    return jsonDecode(res.body) as Map<String, dynamic>;
  }

  Future<void> updateApplicationLrn(String id, String? lrn) async {
    final headers = await _auth.getAuthHeaders();
    final res = await http.patch(
      Uri.parse('$baseUrl/api/EnrollmentApplications/$id/lrn'),
      headers: headers,
      body: jsonEncode({'lrn': lrn}),
    );
    if (res.statusCode != 200) throw ApiException(statusCode: res.statusCode, message: _extractMessage(res.body));
  }

  Future<EnrollmentApplicationModel> updateApplicationSchoolEmail(String id, String? schoolEmail) async {
    final headers = await _auth.getAuthHeaders();
    final res = await http.patch(
      Uri.parse('$baseUrl/api/EnrollmentApplications/$id/school-email'),
      headers: headers,
      body: jsonEncode({'schoolEmail': schoolEmail}),
    );
    if (res.statusCode != 200) throw ApiException(statusCode: res.statusCode, message: _extractMessage(res.body));
    return EnrollmentApplicationModel.fromJson(jsonDecode(res.body) as Map<String, dynamic>);
  }
}

class AcademicSetupRepository {
  final AuthService _auth;
  AcademicSetupRepository(this._auth);

  // Programs
  Future<List<AcademicProgramModel>> getPrograms() async {
    final headers = await _auth.getAuthHeaders();
    final res =
        await http.get(Uri.parse('$baseUrl/api/AcademicPrograms'), headers: headers);
    if (res.statusCode != 200) throw ApiException(statusCode: res.statusCode, message: _extractMessage(res.body));
    return (jsonDecode(res.body) as List)
        .map((e) => AcademicProgramModel.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<AcademicProgramModel> createProgram(
      {required String code, required String name, String? major}) async {
    final headers = await _auth.getAuthHeaders();
    final res = await http.post(Uri.parse('$baseUrl/api/AcademicPrograms'),
        headers: headers,
        body: jsonEncode({'programCode': code, 'programName': name, 'major': major}));
    if (res.statusCode != 201) throw ApiException(statusCode: res.statusCode, message: _extractMessage(res.body));
    return AcademicProgramModel.fromJson(
        jsonDecode(res.body) as Map<String, dynamic>);
  }

  Future<AcademicProgramModel> updateProgram(
      int id, {required String code, required String name, String? major}) async {
    final headers = await _auth.getAuthHeaders();
    final res = await http.put(Uri.parse('$baseUrl/api/AcademicPrograms/$id'),
        headers: headers,
        body: jsonEncode({'programCode': code, 'programName': name, 'major': major}));
    if (res.statusCode != 200) throw ApiException(statusCode: res.statusCode, message: _extractMessage(res.body));
    return AcademicProgramModel.fromJson(
        jsonDecode(res.body) as Map<String, dynamic>);
  }

  Future<void> deleteProgram(int id) async {
    final headers = await _auth.getAuthHeaders();
    final res = await http.delete(
        Uri.parse('$baseUrl/api/AcademicPrograms/$id'),
        headers: headers);
    if (res.statusCode != 200) throw ApiException(statusCode: res.statusCode, message: _extractMessage(res.body));
  }

  // Terms
  Future<List<AcademicTermModel>> getTerms() async {
    final headers = await _auth.getAuthHeaders();
    final res =
        await http.get(Uri.parse('$baseUrl/api/AcademicTerms'), headers: headers);
    if (res.statusCode != 200) throw ApiException(statusCode: res.statusCode, message: _extractMessage(res.body));
    return (jsonDecode(res.body) as List)
        .map((e) => AcademicTermModel.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<AcademicTermModel> createTerm(
      {required String schoolYear, required int semester}) async {
    final headers = await _auth.getAuthHeaders();
    final res = await http.post(Uri.parse('$baseUrl/api/AcademicTerms'),
        headers: headers,
        body: jsonEncode({'schoolYear': schoolYear, 'semester': semester}));
    if (res.statusCode != 201) throw ApiException(statusCode: res.statusCode, message: _extractMessage(res.body));
    return AcademicTermModel.fromJson(
        jsonDecode(res.body) as Map<String, dynamic>);
  }

  Future<AcademicTermModel> updateTerm(String id,
      {required String schoolYear, required int semester}) async {
    final headers = await _auth.getAuthHeaders();
    final res = await http.put(Uri.parse('$baseUrl/api/AcademicTerms/$id'),
        headers: headers,
        body: jsonEncode({'schoolYear': schoolYear, 'semester': semester}));
    if (res.statusCode != 200) throw ApiException(statusCode: res.statusCode, message: _extractMessage(res.body));
    return AcademicTermModel.fromJson(
        jsonDecode(res.body) as Map<String, dynamic>);
  }

  Future<void> deleteTerm(String id) async {
    final headers = await _auth.getAuthHeaders();
    final res = await http.delete(
        Uri.parse('$baseUrl/api/AcademicTerms/$id'),
        headers: headers);
    if (res.statusCode != 200) throw ApiException(statusCode: res.statusCode, message: _extractMessage(res.body));
  }

  /// Sets the days old students can enroll online; both null closes enrollment.
  Future<AcademicTermModel> setEnrollmentPeriod(String id, {DateTime? opensOn, DateTime? closesOn}) async {
    String? day(DateTime? d) => d == null
        ? null
        : '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
    final headers = await _auth.getAuthHeaders();
    final res = await http.patch(Uri.parse('$baseUrl/api/AcademicTerms/$id/enrollment-period'),
        headers: headers, body: jsonEncode({'opensOn': day(opensOn), 'closesOn': day(closesOn)}));
    if (res.statusCode != 200) throw ApiException(statusCode: res.statusCode, message: _extractMessage(res.body));
    return AcademicTermModel.fromJson(jsonDecode(res.body) as Map<String, dynamic>);
  }

  /// Lets a term's grades out to students, or withholds them again. The reply carries how
  /// many sheets nobody verified, so the caller can say what went out unchecked.
  Future<AcademicTermModel> setGradeRelease(String id, bool released) async {
    final headers = {...await _auth.getAuthHeaders(), 'Content-Type': 'application/json'};
    final res = await http.patch(
      Uri.parse('$baseUrl/api/AcademicTerms/$id/grade-release'),
      headers: headers,
      body: jsonEncode({'released': released}),
    );
    if (res.statusCode != 200) {
      throw ApiException(statusCode: res.statusCode, message: _extractMessage(res.body));
    }
    return AcademicTermModel.fromJson(jsonDecode(res.body) as Map<String, dynamic>);
  }

  Future<AcademicTermModel> activateTerm(String id) async {
    final headers = await _auth.getAuthHeaders();
    final res = await http.patch(
        Uri.parse('$baseUrl/api/AcademicTerms/$id/activate'),
        headers: headers);
    if (res.statusCode != 200) throw ApiException(statusCode: res.statusCode, message: _extractMessage(res.body));
    return AcademicTermModel.fromJson(
        jsonDecode(res.body) as Map<String, dynamic>);
  }

  // Subjects
  Future<List<SubjectModel>> getSubjects({int? programId, int? yearLevel}) async {
    final headers = await _auth.getAuthHeaders();
    final params = <String, String>{};
    if (programId != null) params['programId'] = programId.toString();
    if (yearLevel != null) params['yearLevel'] = yearLevel.toString();
    final uri =
        Uri.parse('$baseUrl/api/Subjects').replace(queryParameters: params.isNotEmpty ? params : null);
    final res = await http.get(uri, headers: headers);
    if (res.statusCode != 200) throw ApiException(statusCode: res.statusCode, message: _extractMessage(res.body));
    return (jsonDecode(res.body) as List)
        .map((e) => SubjectModel.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<SubjectModel> createSubject(Map<String, dynamic> dto) async {
    final headers = await _auth.getAuthHeaders();
    final res = await http.post(Uri.parse('$baseUrl/api/Subjects'),
        headers: headers, body: jsonEncode(dto));
    if (res.statusCode != 201) throw ApiException(statusCode: res.statusCode, message: _extractMessage(res.body));
    return SubjectModel.fromJson(jsonDecode(res.body) as Map<String, dynamic>);
  }

  Future<SubjectModel> updateSubject(String id, Map<String, dynamic> dto) async {
    final headers = await _auth.getAuthHeaders();
    final res = await http.put(Uri.parse('$baseUrl/api/Subjects/$id'),
        headers: headers, body: jsonEncode(dto));
    if (res.statusCode != 200) throw ApiException(statusCode: res.statusCode, message: _extractMessage(res.body));
    return SubjectModel.fromJson(jsonDecode(res.body) as Map<String, dynamic>);
  }

  Future<void> deleteSubject(String id) async {
    final headers = await _auth.getAuthHeaders();
    final res = await http.delete(Uri.parse('$baseUrl/api/Subjects/$id'),
        headers: headers);
    if (res.statusCode != 200) throw ApiException(statusCode: res.statusCode, message: _extractMessage(res.body));
  }

  Future<List<PrerequisiteModel>> getPrerequisites(String subjectId) async {
    final headers = await _auth.getAuthHeaders();
    final res = await http.get(
        Uri.parse('$baseUrl/api/Subjects/$subjectId/prerequisites'),
        headers: headers);
    if (res.statusCode != 200) throw ApiException(statusCode: res.statusCode, message: _extractMessage(res.body));
    return (jsonDecode(res.body) as List)
        .map((e) => PrerequisiteModel.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<void> addPrerequisite(
      String subjectId, String prerequisiteSubjectId,
      {int requisiteType = 0}) async {
    final headers = await _auth.getAuthHeaders();
    final res = await http.post(
        Uri.parse('$baseUrl/api/Subjects/$subjectId/prerequisites'),
        headers: headers,
        body: jsonEncode({
          'prerequisiteSubjectID': prerequisiteSubjectId,
          'requisiteType': requisiteType,
        }));
    if (res.statusCode != 201) throw ApiException(statusCode: res.statusCode, message: _extractMessage(res.body));
  }

  Future<void> removePrerequisite(String prerequisiteId) async {
    final headers = await _auth.getAuthHeaders();
    final res = await http.delete(
        Uri.parse('$baseUrl/api/Subjects/prerequisites/$prerequisiteId'),
        headers: headers);
    if (res.statusCode != 200) throw ApiException(statusCode: res.statusCode, message: _extractMessage(res.body));
  }
}
