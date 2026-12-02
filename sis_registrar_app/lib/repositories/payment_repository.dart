import 'dart:convert';
import 'package:http/http.dart' as http;
import '../config/api_config.dart';
import '../models/payment_models.dart';
import '../services/auth_service.dart';
import '../utils/error_handler.dart';

/// What Accounting has settled for a student, per term.
///
/// Reading is open to the offices that need to know -- Admin, Registrar, College Head and
/// Accounting. Writing is Accounting and the Registrar only. Saving here never touches an
/// enrollment hold: marking a student paid in full and lifting their hold are two deliberate
/// actions, and holds go through [HoldRepository].
class PaymentRepository {
  final AuthService _auth;
  final http.Client _client;

  PaymentRepository(this._auth, {http.Client? client}) : _client = client ?? http.Client();

  /// The terms to record a payment against.
  ///
  /// Read straight from the shared endpoint rather than through the Registrar's repository:
  /// every signed-in role may read terms, and routing Accounting through a Registrar object
  /// would put endpoints in reach that its role is refused anyway.
  Future<List<PaymentTerm>> terms() async {
    final headers = await _auth.getAuthHeaders();
    final res = await _client.get(Uri.parse('$baseUrl/api/AcademicTerms'), headers: headers);
    _throwIfFailed(res, 'Could not load terms');
    final terms = (jsonDecode(res.body) as List)
        .map((e) => PaymentTerm.fromJson(e as Map<String, dynamic>))
        .toList();
    // Newest first: the office records this term's payments far more often than an old one's.
    terms.sort((a, b) {
      final year = b.schoolYear.compareTo(a.schoolYear);
      return year != 0 ? year : b.semester.compareTo(a.semester);
    });
    return terms;
  }

  Future<List<PaymentStatus>> forStudent(String userId) async {
    final headers = await _auth.getAuthHeaders();
    final res = await _client.get(Uri.parse('$baseUrl/api/payment-status/student/$userId'), headers: headers);
    _throwIfFailed(res, 'Could not load payment status');
    return (jsonDecode(res.body) as List)
        .map((e) => PaymentStatus.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<PaymentStatus> save(
    String userId, {
    required String termId,
    String? paymentForm,
    String? plan,
    required bool enrollmentFeePaid,
    String? note,
  }) async {
    final headers = await _auth.getAuthHeaders();
    final res = await _client.put(
      Uri.parse('$baseUrl/api/payment-status/student/$userId'),
      headers: {...headers, 'Content-Type': 'application/json'},
      body: jsonEncode({
        'termID': termId,
        'paymentForm': paymentForm,
        'plan': plan,
        'enrollmentFeePaid': enrollmentFeePaid,
        'note': note,
      }),
    );
    _throwIfFailed(res, 'Could not save');
    return PaymentStatus.fromJson(jsonDecode(res.body) as Map<String, dynamic>);
  }

  void _throwIfFailed(http.Response res, String fallback) {
    if (res.statusCode >= 200 && res.statusCode < 300) return;
    var message = '$fallback (${res.statusCode}).';
    try {
      message = (jsonDecode(res.body) as Map<String, dynamic>)['message'] as String? ?? message;
    } catch (_) {}
    throw ApiException(statusCode: res.statusCode, message: message);
  }
}
