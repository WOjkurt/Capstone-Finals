import 'package:flutter_test/flutter_test.dart';
import 'package:sis_registrar_app/blocs/applications_bloc.dart';
import 'package:sis_registrar_app/models/enrollment_models.dart';
import 'package:sis_registrar_app/models/setup_models.dart';
import 'package:sis_registrar_app/repositories/enrollment_repository.dart';
import 'package:sis_registrar_app/utils/error_handler.dart';

/// Refuses the first Approve, accepts the rest.
class _Enrollment implements EnrollmentRepository {
  int approvals = 0;

  @override
  Future<List<EnrollmentApplicationModel>> getApplications(String? status,
          {String? schoolYear,
          int? semester,
          int? yearLevel,
          bool? isReturning,
          int? programId,
          bool? enrollmentFeePaid,
          DateTime? confirmedFrom,
          DateTime? confirmedTo,
          String? search,
          String? studentUserId}) async =>
      [];

  @override
  Future<void> approveApplication(String id, {int? yearLevel, String? unpaidFeeReason}) async {
    approvals++;
    if (approvals == 1) throw ApiException(statusCode: 400, message: 'Enter the enrollment fee first.');
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Setup implements AcademicSetupRepository {
  @override
  Future<List<AcademicProgramModel>> getPrograms() async => [];
  @override
  Future<List<AcademicTermModel>> getTerms() async => [];
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test('A7: after a refused Approve the list stays loaded, so the next Approve is sent', () async {
    final repo = _Enrollment();
    final bloc = ApplicationsBloc(repo, _Setup());
    bloc.add(LoadApplications());
    await bloc.stream.firstWhere((s) => s is ApplicationsLoaded);

    bloc.add(ApproveApplicationEvent('app-1'));
    final refused = await bloc.stream.firstWhere((s) => s is ApplicationsActionFailure) as ApplicationsActionFailure;
    expect(refused.message, contains('enrollment fee'));
    expect(bloc.state, isA<ApplicationsLoaded>());

    bloc.add(ApproveApplicationEvent('app-1'));
    await bloc.stream.firstWhere((s) => s is ApplicationsActionSuccess);
    expect(repo.approvals, 2);
    await bloc.close();
  });
}
