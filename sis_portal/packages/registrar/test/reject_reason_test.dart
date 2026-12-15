import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sis_registrar_app/blocs/applications_bloc.dart';
import 'package:sis_registrar_app/models/enrollment_models.dart';
import 'package:sis_registrar_app/models/setup_models.dart';
import 'package:sis_registrar_app/views/applications_view.dart';

/// UAT-005: rejecting an application needs a reason, and the reason is read on the application.
class _Bloc extends Bloc<ApplicationsEvent, ApplicationsState> implements ApplicationsBloc {
  final List<ApplicationsEvent> seen = [];
  _Bloc(super.initialState) {
    on<ApplicationsEvent>((e, emit) => seen.add(e));
  }
}

EnrollmentApplicationModel app({int status = 1, DateTime? rejectedAt, String? reason}) =>
    EnrollmentApplicationModel(
      applicationId: 'a1',
      responseId: 'r1',
      programId: 1,
      termId: 't2',
      status: status,
      createdAt: DateTime(2026, 11, 20),
      rejectedAt: rejectedAt,
      rejectionReason: reason,
      form: const EnrollmentFormModel(
        firstName: 'Ana', middleName: 'Santos', lastName: 'Cruz', suffix: '', dateOfBirth: '2006-03-14',
        placeOfBirth: 'Cebu City', sex: 'Female', civilStatus: 'Single', nationality: 'Filipino',
        mobileNumber: '09189999999', barangay: 'Inayawan', cityMunicipality: 'Cebu City', province: 'Cebu',
        zipCode: '6000', lastSchoolAttended: 'Abellana NHS', schoolAddress: 'Cebu', programTrackStrand: 'STEM',
        yearGraduated: '2025-03-01', previousCollege: '', previousCourse: '', yearLevel: 2,
      ),
    );

void main() {
  test('reads when and why it was rejected', () {
    final a = EnrollmentApplicationModel.fromJson({
      'applicationID': 'a1', 'status': 3, 'createdAt': '2026-11-20T00:00:00Z',
      'rejectedAt': '2026-12-01T02:00:00Z', 'rejectionReason': 'No Form 138',
    });
    expect(a.rejectionReason, 'No Form 138');
    expect(a.rejectedAt, isNotNull);
    expect(EnrollmentApplicationModel.fromJson({'createdAt': '2026-11-20T00:00:00Z'}).rejectionReason, isNull);
  });

  Future<_Bloc> pump(WidgetTester tester, EnrollmentApplicationModel a) async {
    tester.view.physicalSize = const Size(2600, 1080);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    final bloc = _Bloc(ApplicationsLoaded(
      applications: [a],
      programs: const [AcademicProgramModel(programId: 1, programCode: 'BSIT', programName: 'Information Technology')],
      terms: const [AcademicTermModel(termId: 't2', schoolYear: '2026-2027', semester: 2)],
    ));
    addTearDown(bloc.close);
    await tester.pumpWidget(MaterialApp(home: BlocProvider<ApplicationsBloc>.value(value: bloc, child: const ApplicationsView())));
    await tester.pumpAndSettle();
    return bloc;
  }

  testWidgets('Reject waits for a reason, then sends it', (tester) async {
    final bloc = await pump(tester, app());
    await tester.tap(find.byKey(const ValueKey('more_a1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('reject_a1')));
    await tester.pumpAndSettle();

    ElevatedButton confirm() => tester.widget(find.byKey(const ValueKey('confirm_reject_button')));
    expect(confirm().onPressed, isNull);

    await tester.enterText(find.byKey(const ValueKey('reject_reason_field')), '   ');
    await tester.pump();
    expect(confirm().onPressed, isNull, reason: 'spaces are not a reason');

    await tester.enterText(find.byKey(const ValueKey('reject_reason_field')), '  Incomplete requirements ');
    await tester.pump();
    expect(confirm().onPressed, isNotNull);
    await tester.tap(find.byKey(const ValueKey('confirm_reject_button')));
    await tester.pumpAndSettle();

    final sent = bloc.seen.whereType<RejectApplicationEvent>().single;
    expect(sent.applicationId, 'a1');
    expect(sent.reason, 'Incomplete requirements');
  });

  testWidgets('a rejected application shows when and why on Review', (tester) async {
    await pump(tester, app(status: 3, rejectedAt: DateTime(2026, 12, 1), reason: 'No Form 138'));
    await tester.tap(find.byKey(const ValueKey('review_button_a1')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('rejected_banner')), findsOneWidget);
    expect(find.textContaining('Reason: No Form 138'), findsOneWidget);
  });

  testWidgets('an old rejection with no reason says so instead of showing nothing', (tester) async {
    await pump(tester, app(status: 3));
    await tester.tap(find.byKey(const ValueKey('review_button_a1')));
    await tester.pumpAndSettle();
    expect(find.textContaining('No reason was recorded'), findsOneWidget);
  });

  testWidgets('a pending application has no rejected banner', (tester) async {
    await pump(tester, app());
    expect(find.byKey(const ValueKey('rejected_banner')), findsNothing);
  });
}
