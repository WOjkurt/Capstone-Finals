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

  /// Assigns (or unassigns when [teacherUserId] is null) a teacher to a class.
  Future<void> assignTeacher(String classId, String? teacherUserId) async {
    final headers = await _auth.getAuthHeaders();
    final res = await _client.patch(
      Uri.parse('$baseUrl/api/classes/$classId/teacher'),
      headers: {...headers, 'Content-Type': 'application/json'},
      body: jsonEncode({'userID': teacherUserId}),
    );
    if (res.statusCode != 200 && res.statusCode != 204) {
      throw ApiException(
        statusCode: res.statusCode,
        message: _extractMessage(res.body),
      );
    }
  }

  Future<List<ClassScheduleModel>> getSchedules(String classId) async {
    final headers = await _auth.getAuthHeaders();
    final res = await _client.get(
        Uri.parse('$baseUrl/api/classes/$classId/schedules'),
        headers: headers);
    if (res.statusCode != 200) {
      throw ApiException(
        statusCode: res.statusCode,
        message: _extractMessage(res.body),
      );
    }
    return (jsonDecode(res.body) as List)
        .map((e) => ClassScheduleModel.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  /// [startTime] and [endTime] are 24-hour "HH:mm". Room and teacher clashes
  /// come back as 409 with a readable message.
  Future<void> createSchedule({
    required String classId,
    required String daysOfWeek,
    required String startTime,
    required String endTime,
    required String room,
  }) async {
    final headers = await _auth.getAuthHeaders();
    final res = await _client.post(
      Uri.parse('$baseUrl/api/classes/$classId/schedules'),
      headers: {...headers, 'Content-Type': 'application/json'},
      body: jsonEncode({
        'classID': classId,
        'daysOfWeek': daysOfWeek,
        'startTime': '$startTime:00',
        'endTime': '$endTime:00',
        'room': room,
      }),
    );
    if (res.statusCode != 201 && res.statusCode != 200) {
      throw ApiException(
        statusCode: res.statusCode,
        message: _extractMessage(res.body),
      );
    }
  }

  Future<void> updateSchedule({
    required String scheduleId,
    required String classId,
    required String daysOfWeek,
    required String startTime,
    required String endTime,
    required String room,
  }) async {
    final headers = await _auth.getAuthHeaders();
    final res = await _client.put(
      Uri.parse('$baseUrl/api/ClassSchedules/$scheduleId'),
      headers: {...headers, 'Content-Type': 'application/json'},
      body: jsonEncode({
        'classID': classId,
        'daysOfWeek': daysOfWeek,
        'startTime': '$startTime:00',
        'endTime': '$endTime:00',
        'room': room,
      }),
    );
    if (res.statusCode != 200) {
      throw ApiException(
        statusCode: res.statusCode,
        message: _extractMessage(res.body),
      );
    }
  }

  Future<void> deleteSchedule(String scheduleId) async {
    final headers = await _auth.getAuthHeaders();
    final res = await _client.delete(
      Uri.parse('$baseUrl/api/ClassSchedules/$scheduleId'),
      headers: headers,
    );
    if (res.statusCode != 200 && res.statusCode != 204) {
      throw ApiException(
        statusCode: res.statusCode,
        message: _extractMessage(res.body),
      );
    }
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

  /// Study loads saved as Pending that the Registrar has not finalized yet.
  /// The College Head builds these, so this is their own outbox.
  Future<List<PendingStudyLoadSummaryModel>> getPendingSummary(
      String termId) async {
    final headers = await _auth.getAuthHeaders();
    final uri = Uri.parse('$baseUrl/api/studyloads/pending-summary')
        .replace(queryParameters: {'termId': termId});
    final res = await _client.get(uri, headers: headers);
    if (res.statusCode != 200) {
      throw ApiException(
        statusCode: res.statusCode,
        message: _extractMessage(res.body),
      );
    }

    final list = (jsonDecode(res.body) as List)
        .map((e) =>
            PendingStudyLoadSummaryModel.fromJson(e as Map<String, dynamic>))
        .toList();

    list.sort((a, b) =>
        a.fullName.toLowerCase().compareTo(b.fullName.toLowerCase()));
    return list;
  }

  /// Open drop/withdraw advice on the student's subjects for the term.
  Future<List<LoadAdviceModel>> getAdvice(String userId, String termId) async {
    final headers = await _auth.getAuthHeaders();
    final uri = Uri.parse('$baseUrl/api/studyloads/advice')
        .replace(queryParameters: {'userId': userId, 'termId': termId});
    final res = await _client.get(uri, headers: headers);
    if (res.statusCode != 200) {
      throw ApiException(statusCode: res.statusCode, message: _extractMessage(res.body));
    }
    return (jsonDecode(res.body) as List)
        .map((e) => LoadAdviceModel.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  /// Advises the Registrar to drop ([loadStatus] 2) or withdraw (3) an enrolled subject.
  Future<void> advise(String studyLoadId, int loadStatus, String reason) async {
    final headers = await _auth.getAuthHeaders();
    final res = await _client.post(
      Uri.parse('$baseUrl/api/studyloads/$studyLoadId/advice'),
      headers: {...headers, 'Content-Type': 'application/json'},
      body: jsonEncode({'loadStatus': loadStatus, 'reason': reason}),
    );
    if (res.statusCode != 200) {
      throw ApiException(statusCode: res.statusCode, message: _extractMessage(res.body));
    }
  }

  /// Takes advice back before the Registrar acts on it.
  Future<void> dismissAdvice(String changeId) async {
    final headers = await _auth.getAuthHeaders();
    final res = await _client.delete(
      Uri.parse('$baseUrl/api/studyloads/advice/$changeId'),
      headers: headers,
    );
    if (res.statusCode != 204 && res.statusCode != 404) {
      throw ApiException(statusCode: res.statusCode, message: _extractMessage(res.body));
    }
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
}

