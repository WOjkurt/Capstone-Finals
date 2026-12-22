import 'dart:convert';
import 'package:http/http.dart' as http;
import '../config/api_config.dart';
import '../models/class_models.dart';
import '../services/auth_service.dart';
import '../utils/error_handler.dart';

String _extractMessage(String body) {
  try {
    final j = jsonDecode(body) as Map<String, dynamic>;
    if (j['findings'] is List && (j['findings'] as List).isNotEmpty) {
      final list = (j['findings'] as List);
      final details = list.map((f) {
        if (f is Map) {
          final msg = f['message']?.toString();
          final code = f['code']?.toString();
          final sc = f['subjectCode']?.toString();
          if (sc != null && sc.isNotEmpty) {
            return '$sc: ${msg ?? code}';
          }
          return msg ?? code ?? '';
        }
        return f.toString();
      }).where((s) => s.isNotEmpty).join('; ');
      final mainMsg = j['message'] ?? j['error'];
      return mainMsg != null ? '$mainMsg: $details' : details;
    }
    return (j['message'] ?? j['error'] ?? body).toString();
  } catch (_) {
    return body;
  }
}

class ClassRepository {
  final AuthService _auth;
  final http.Client _client;

  ClassRepository(this._auth, [http.Client? client])
      : _client = client ?? http.Client();

  Future<List<ClassModel>> getClasses({String? termId}) async {
    final headers = await _auth.getAuthHeaders();
    final uri = Uri.parse('$baseUrl/api/Classes').replace(
      queryParameters: termId != null && termId.isNotEmpty
          ? {'termId': termId}
          : null,
    );
    final res = await _client.get(uri, headers: headers);
    if (res.statusCode != 200) {
      throw ApiException(
        statusCode: res.statusCode,
        message: _extractMessage(res.body),
      );
    }
    final list = (jsonDecode(res.body) as List)
        .map((e) => ClassModel.fromJson(e as Map<String, dynamic>))
        .toList();

    list.sort((a, b) =>
        (a.subjectCode ?? '').compareTo(b.subjectCode ?? ''));
    return list;
  }

  Future<List<ClassRosterItemModel>> getClassRoster(String classId) async {
    final headers = await _auth.getAuthHeaders();
    final uri = Uri.parse('$baseUrl/api/studyloads/class/$classId');
    final res = await _client.get(uri, headers: headers);
    if (res.statusCode != 200) {
      throw ApiException(
        statusCode: res.statusCode,
        message: _extractMessage(res.body),
      );
    }
    final list = (jsonDecode(res.body) as List)
        .map((e) => ClassRosterItemModel.fromJson(e as Map<String, dynamic>))
        .toList();

    list.sort((a, b) =>
        a.displayName.toLowerCase().compareTo(b.displayName.toLowerCase()));
    return list;
  }

  Future<List<ClassRosterItemModel>> getStudentStudyLoads(
      String userId, String termId) async {
    final headers = await _auth.getAuthHeaders();
    final uri = Uri.parse('$baseUrl/api/studyloads/student/$userId')
        .replace(queryParameters: {'termId': termId});
    final res = await _client.get(uri, headers: headers);
    if (res.statusCode != 200) {
      throw ApiException(
        statusCode: res.statusCode,
        message: _extractMessage(res.body),
      );
    }
    final list = (jsonDecode(res.body) as List)
        .map((e) => ClassRosterItemModel.fromJson(e as Map<String, dynamic>))
        .toList();

    list.sort((a, b) =>
        a.subjectCode.toLowerCase().compareTo(b.subjectCode.toLowerCase()));
    return list;
  }

  /// [reason] is required to drop or withdraw an enrolled subject; it goes on the Adding/Dropping form.
  Future<ClassRosterItemModel> updateStudyLoadStatus(
      String studyLoadId, int loadStatus, {String? reason}) async {
    final headers = await _auth.getAuthHeaders();
    final uri = Uri.parse('$baseUrl/api/studyloads/$studyLoadId/status');
    final res = await _client.patch(
      uri,
      headers: headers,
      body: jsonEncode({'loadStatus': loadStatus, if (reason != null) 'reason': reason}),
    );
    if (res.statusCode != 200) {
      throw ApiException(
        statusCode: res.statusCode,
        message: _extractMessage(res.body),
      );
    }
    return ClassRosterItemModel.fromJson(
        jsonDecode(res.body) as Map<String, dynamic>);
  }

  Future<OpenTermResultModel> openTerm({
    required int programId,
    required String termId,
    int? yearLevel,
    int sections = 1,
    required bool dryRun,
  }) async {
    final headers = await _auth.getAuthHeaders();
    headers['Content-Type'] = 'application/json';
    final uri = Uri.parse('$baseUrl/api/Classes/open-term').replace(
      queryParameters: {'dryRun': dryRun.toString()},
    );
    final body = jsonEncode({
      'programId': programId,
      'termId': termId,
      'yearLevel': ?yearLevel,
      'sections': sections,
    });
    final res = await _client.post(uri, headers: headers, body: body);
    if (res.statusCode != 200) {
      throw ApiException(
        statusCode: res.statusCode,
        message: _extractMessage(res.body),
      );
    }
    return OpenTermResultModel.fromJson(
        jsonDecode(res.body) as Map<String, dynamic>);
  }

  Future<Map<String, dynamic>> finalizeStudyLoads({
    required String userId,
    required String termId,
    List<String>? studyLoadIds,
  }) async {
    final headers = await _auth.getAuthHeaders();
    headers['Content-Type'] = 'application/json';
    final uri = Uri.parse('$baseUrl/api/studyloads/finalize');
    final body = jsonEncode({
      'userId': userId,
      'termId': termId,
      'studyLoadIds': studyLoadIds,
    });
    final res = await _client.post(uri, headers: headers, body: body);
    if (res.statusCode != 200) {
      throw ApiException(
        statusCode: res.statusCode,
        message: _extractMessage(res.body),
      );
    }
    return jsonDecode(res.body) as Map<String, dynamic>;
  }

  Future<List<PendingStudyLoadSummaryModel>> getPendingSummary({String? termId}) async {
    final headers = await _auth.getAuthHeaders();
    final queryParams = <String, String>{};
    if (termId != null && termId.isNotEmpty) {
      queryParams['termId'] = termId;
    }
    final uri = Uri.parse('$baseUrl/api/studyloads/pending-summary')
        .replace(queryParameters: queryParams.isEmpty ? null : queryParams);
    final res = await _client.get(uri, headers: headers);
    if (res.statusCode != 200) {
      throw ApiException(
        statusCode: res.statusCode,
        message: _extractMessage(res.body),
      );
    }
    final list = (jsonDecode(res.body) as List)
        .map((e) => PendingStudyLoadSummaryModel.fromJson(e as Map<String, dynamic>))
        .toList();
    return list;
  }

  Future<UnitLimitModel> getUnitLimit(String userId, String termId) async {
    final headers = await _auth.getAuthHeaders();
    final uri = Uri.parse('$baseUrl/api/studyloads/unit-limit').replace(
      queryParameters: {'userId': userId, 'termId': termId},
    );
    final res = await _client.get(uri, headers: headers);
    if (res.statusCode != 200) {
      throw ApiException(
        statusCode: res.statusCode,
        message: _extractMessage(res.body),
      );
    }
    return UnitLimitModel.fromJson(jsonDecode(res.body) as Map<String, dynamic>);
  }

  Future<List<ProposedBlockItemModel>> getProposedBlock(
      String userId, String termId) async {
    final headers = await _auth.getAuthHeaders();
    final uri = Uri.parse('$baseUrl/api/studyloads/proposed-block').replace(
      queryParameters: {
        'userId': userId,
        'termId': termId,
      },
    );
    final res = await _client.get(uri, headers: headers);
    if (res.statusCode != 200) {
      throw ApiException(
        statusCode: res.statusCode,
        message: _extractMessage(res.body),
      );
    }
    final list = (jsonDecode(res.body) as List)
        .map((e) => ProposedBlockItemModel.fromJson(e as Map<String, dynamic>))
        .toList();
    return list;
  }

  Future<List<EnrollBatchResponseModel>> enrollBatch({
    required String userId,
    required String termId,
    required List<String> classIds,
    bool asPending = false,
    String? overloadReason,
    String? changeReason,
  }) async {
    final headers = await _auth.getAuthHeaders();
    headers['Content-Type'] = 'application/json';
    final uri = Uri.parse('$baseUrl/api/studyloads/enroll-batch');
    final body = jsonEncode({
      'userId': userId,
      'termId': termId,
      'classIds': classIds,
      'asPending': asPending,
      if (overloadReason != null) 'overloadReason': overloadReason,
      if (changeReason != null) 'changeReason': changeReason,
    });
    final res = await _client.post(uri, headers: headers, body: body);
    if (res.statusCode != 200) {
      throw ApiException(
        statusCode: res.statusCode,
        message: _extractMessage(res.body),
      );
    }
    final list = (jsonDecode(res.body) as List)
        .map((e) => EnrollBatchResponseModel.fromJson(e as Map<String, dynamic>))
        .toList();
    return list;
  }

  Future<EnrollSingleResponseModel> enrollSingle({
    required String userId,
    required String classId,
    bool force = false,
    String? forceReason,
    bool asPending = false,
    List<String>? acknowledgedCodes,
    String? changeReason,
  }) async {
    final headers = await _auth.getAuthHeaders();
    headers['Content-Type'] = 'application/json';
    final uri = Uri.parse('$baseUrl/api/studyloads/enroll-single');
    final body = jsonEncode({
      'userId': userId,
      'classId': classId,
      'force': force,
      'forceReason': forceReason,
      'asPending': asPending,
      if (acknowledgedCodes != null) 'acknowledgedCodes': acknowledgedCodes,
      if (changeReason != null) 'changeReason': changeReason,
    });
    final res = await _client.post(uri, headers: headers, body: body);
    if (res.statusCode != 200) {
      throw ApiException(
        statusCode: res.statusCode,
        message: _extractMessage(res.body),
      );
    }
    return EnrollSingleResponseModel.fromJson(
        jsonDecode(res.body) as Map<String, dynamic>);
  }

  /// Subjects added, dropped, withdrawn or re-enrolled after enrollment, oldest first.
  Future<List<StudyLoadChangeModel>> getChanges(String userId, String termId) async {
    final headers = await _auth.getAuthHeaders();
    final res = await _client.get(
      Uri.parse('$baseUrl/api/studyloads/changes').replace(queryParameters: {'userId': userId, 'termId': termId}),
      headers: headers,
    );
    if (res.statusCode != 200) {
      throw ApiException(statusCode: res.statusCode, message: _extractMessage(res.body));
    }
    return (jsonDecode(res.body) as List)
        .map((e) => StudyLoadChangeModel.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  /// The College Head's open advice to drop or withdraw this student's enrolled subjects.
  Future<List<StudyLoadChangeModel>> getAdvice(String userId, String termId) async {
    final headers = await _auth.getAuthHeaders();
    final res = await _client.get(
      Uri.parse('$baseUrl/api/studyloads/advice').replace(queryParameters: {'userId': userId, 'termId': termId}),
      headers: headers,
    );
    if (res.statusCode != 200) {
      throw ApiException(statusCode: res.statusCode, message: _extractMessage(res.body));
    }
    return (jsonDecode(res.body) as List)
        .map((e) => StudyLoadChangeModel.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  /// Dismisses advice without acting on it.
  Future<void> dismissAdvice(String changeId) async {
    final headers = await _auth.getAuthHeaders();
    final res = await _client.delete(Uri.parse('$baseUrl/api/studyloads/advice/$changeId'), headers: headers);
    if (res.statusCode != 204 && res.statusCode != 404) {
      throw ApiException(statusCode: res.statusCode, message: _extractMessage(res.body));
    }
  }
}
