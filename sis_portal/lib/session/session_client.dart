import 'dart:convert';

import 'package:http/http.dart' as http;

/// The API turned a request away because of who sent it, not because of what was asked.
class SessionRefused {
  /// The sign-in the request carried; null when it carried none. A refusal is only about the person
  /// signed in now when this is still their sign-in.
  final String? token;

  /// The account itself was switched off or removed, so signing in again will not help.
  final bool accountClosed;

  const SessionRefused(this.token, {this.accountClosed = false});
}

/// Every request in the portal goes through this, whichever package sends it, so an expired sign-in
/// is noticed in one place. Before, each page showed it as an empty list.
class SessionClient extends http.BaseClient {
  final http.Client _inner;
  final void Function(SessionRefused) _onRefused;

  SessionClient(this._inner, this._onRefused);

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final response = await _inner.send(request);
    if (response.statusCode == 401) {
      _onRefused(SessionRefused(_token(request)));
      return response;
    }
    if (response.statusCode != 403) return response;

    // Most 403s only mean "not this page". The body says when it is the account.
    final bytes = await response.stream.toBytes();
    final body = utf8.decode(bytes, allowMalformed: true);
    if (body.contains('"account_inactive"') || body.contains('"account_not_registered"')) {
      _onRefused(SessionRefused(_token(request), accountClosed: true));
    }
    return http.StreamedResponse(
      Stream.value(bytes),
      response.statusCode,
      contentLength: bytes.length,
      request: response.request,
      headers: response.headers,
      isRedirect: response.isRedirect,
      persistentConnection: response.persistentConnection,
      reasonPhrase: response.reasonPhrase,
    );
  }

  static String? _token(http.BaseRequest request) {
    final header = request.headers['Authorization'] ?? request.headers['authorization'];
    if (header == null || !header.startsWith('Bearer ')) return null;
    return header.substring('Bearer '.length);
  }

  @override
  void close() => _inner.close();
}
