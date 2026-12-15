import 'dart:convert';
import 'package:http/http.dart' as http;
import '../config/api_config.dart';
import '../models/grading_models.dart';
import '../services/auth_service.dart';
import '../utils/error_handler.dart';

String _extractMessage(String body) {
  try {
    final decoded = jsonDecode(body);
    if (decoded is Map<String, dynamic>) {
      return (decoded['message'] ?? decoded['error'] ?? body).toString();
    }
    return body;
  } catch (_) {
    return body;
  }
}

class StudentRepository {
  final AuthService _auth;
  final http.Client _client;

  StudentRepository(this._auth, [http.Client? client])
      : _client = client ?? http.Client();

  /// Searches students by LRN or name across all programs. [standing] is the
  /// API's own vocabulary -- "Studying", "Graduated" or "Left" -- and is left
  /// off entirely to search every standing.
  Future<List<UserSearchResultModel>> searchStudents(
    String query, {
    String? standing,
  }) async {
    final headers = await _auth.getAuthHeaders();
    final uri = Uri.parse('$baseUrl/api/students/search').replace(
      queryParameters: {
        'q': query.trim(),
        'standing': ?standing,
      },
    );
    final res = await _client.get(uri, headers: headers);
    if (res.statusCode != 200) {
      throw ApiException(
          statusCode: res.statusCode, message: _extractMessage(res.body));
    }
    return (jsonDecode(res.body) as List)
        .map((e) => UserSearchResultModel.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  /// Every student in the college, in one call, for a list that is filtered on screen. The API
  /// answers 20 rows unless asked for more; 2000 is its ceiling.
  Future<List<UserSearchResultModel>> getAllStudents() async {
    final headers = await _auth.getAuthHeaders();
    final uri = Uri.parse('$baseUrl/api/students/search')
        .replace(queryParameters: {'limit': '2000'});
    final res = await _client.get(uri, headers: headers);
    if (res.statusCode != 200) {
      throw ApiException(
          statusCode: res.statusCode, message: _extractMessage(res.body));
    }
    return (jsonDecode(res.body) as List)
        .map((e) => UserSearchResultModel.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  /// Students on irregular standing across the whole college, with their
  /// progress back to regular. Read-only here: only the Registrar may change
  /// a student's standing.
  Future<List<IrregularStudentModel>> getIrregularStudents() async {
    final headers = await _auth.getAuthHeaders();
    final uri = Uri.parse('$baseUrl/api/student-records/irregular');
    final res = await _client.get(uri, headers: headers);
    if (res.statusCode != 200) {
      throw ApiException(
          statusCode: res.statusCode, message: _extractMessage(res.body));
    }
    return (jsonDecode(res.body) as List)
        .map((e) => IrregularStudentModel.fromJson(e as Map<String, dynamic>))
        .toList();
  }
}
