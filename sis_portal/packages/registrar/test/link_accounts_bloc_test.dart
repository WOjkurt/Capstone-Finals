import 'package:flutter_test/flutter_test.dart';
import 'package:sis_registrar_app/blocs/link_accounts_bloc.dart';
import 'package:sis_registrar_app/repositories/enrollment_repository.dart';
import 'package:sis_registrar_app/utils/error_handler.dart';

/// Refuses the first Create login, accepts the rest.
class _Enrollment implements EnrollmentRepository {
  final calls = <(String, String)>[];

  @override
  Future<Map<String, dynamic>> linkAccount(String applicationId, String email) async {
    calls.add((applicationId, email));
    if (calls.length == 1) throw ApiException(statusCode: 400, message: 'No account found for this email.');
    return {'studentID': '2026-0001'};
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Setup implements AcademicSetupRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test('A2: Create login is sent from a fresh page, and again after a refusal', () async {
    final repo = _Enrollment();
    final bloc = LinkAccountsBloc(repo, _Setup());
    expect(bloc.state, isA<LinkAccountsInitial>()); // nothing loads a list on the Enrollment page

    bloc.add(LinkAccountSubmitted('app-1', 'ana@dbtc-cebu.edu.ph'));
    final refused = await bloc.stream.firstWhere((s) => s is LinkAccountsError) as LinkAccountsError;
    expect(refused.message, contains('No account found'));

    bloc.add(LinkAccountSubmitted('app-1', 'ana@dbtc-cebu.edu.ph'));
    final done = await bloc.stream.firstWhere((s) => s is LinkAccountsActionSuccess) as LinkAccountsActionSuccess;
    expect(done.message, contains('2026-0001'));
    expect(repo.calls.length, 2);
    await bloc.close();
  });
}
