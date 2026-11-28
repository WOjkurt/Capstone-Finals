import 'dart:convert';
import 'package:http/http.dart' as http;
import '../config/api_config.dart';
import '../models/document_models.dart';
import '../services/auth_service.dart';
import '../utils/error_handler.dart';

/// The log of documents the office was asked for and handed out.
class DocumentRepository {
  final AuthService _auth;
  final http.Client _client;
  DocumentRepository(this._auth, {http.Client? client}) : _client = client ?? http.Client();

  Future<List<DocumentRequest>> forStudent(String userId) async => [
        for (final j in await _send('GET', 'student/$userId') as List)
          DocumentRequest.fromJson(j as Map<String, dynamic>)
      ];

  /// The office-wide list. [outstandingOnly] is the queue of things promised and not yet handed over.
  Future<List<DocumentRequest>> all({bool outstandingOnly = false, String? kind, int limit = 200}) async {
    final query = <String, String>{'outstandingOnly': '$outstandingOnly', 'limit': '$limit'};
    if (kind != null) query['kind'] = kind;
    final path = '?${query.entries.map((e) => '${e.key}=${Uri.encodeQueryComponent(e.value)}').join('&')}';
    return [
      for (final j in await _send('GET', path) as List) DocumentRequest.fromJson(j as Map<String, dynamic>)
    ];
  }

  Future<List<DocumentKindOption>> kinds() async => [
        for (final j in await _send('GET', 'kinds') as List) DocumentKindOption.fromJson(j as Map<String, dynamic>)
      ];

  /// Takes a request down. [releaseNow] is the counter case: asked for and printed in one go.
  Future<DocumentRequest> record(
    String userId, {
    required String documentKind,
    String? requestedBy,
    String? purpose,
    int copies = 1,
    String? note,
    bool releaseNow = false,
    String? releaseNote,
  }) async =>
      DocumentRequest.fromJson(await _send('POST', 'student/$userId', {
        'documentKind': documentKind,
        'requestedBy': requestedBy,
        'purpose': purpose,
        'copies': copies,
        'note': note,
        'releaseNow': releaseNow,
        'releaseNote': releaseNote,
      }) as Map<String, dynamic>);

  Future<DocumentRequest> release(String requestId, {String? note}) async =>
      DocumentRequest.fromJson(await _send('PATCH', '$requestId/release', {'note': note}) as Map<String, dynamic>);

  /// Records that a document was just printed, for the print dialogs to call after they build a
  /// PDF. The server settles an outstanding request for the same document if there is one, so
  /// printing something asked for last week closes that request instead of filing a second row.
  ///
  /// Deliberately swallows its errors: the document is already in the clerk's hands by the time
  /// this runs, and failing the print because the log could not be written would be worse than a
  /// missing row. Returns whether it was recorded, so the caller can say so.
  Future<bool> recordPrinted(
    String userId, {
    required String documentKind,
    String? purpose,
    String? releaseNote,
  }) async {
    try {
      await _send('POST', 'student/$userId/printed', {
        'documentKind': documentKind,
        'purpose': purpose,
        'releaseNote': releaseNote,
      });
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<Object?> _send(String method, String path, [Object? body]) async {
    final headers = await _auth.getAuthHeaders();
    final uri = Uri.parse('$baseUrl/api/document-requests/$path');
    final json = {...headers, 'Content-Type': 'application/json'};
    final res = switch (method) {
      'POST' => await _client.post(uri, headers: json, body: jsonEncode(body)),
      'PATCH' => await _client.patch(uri, headers: json, body: jsonEncode(body)),
      _ => await _client.get(uri, headers: headers),
    };
    if (res.statusCode != 200) {
      String message = 'Request failed (${res.statusCode}).';
      try {
        message = (jsonDecode(res.body) as Map<String, dynamic>)['message'] as String? ?? message;
      } catch (_) {}
      throw ApiException(statusCode: res.statusCode, message: message);
    }
    return jsonDecode(res.body);
  }
}
