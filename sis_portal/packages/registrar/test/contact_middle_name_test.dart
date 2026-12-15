/// Parents' middle names, added 2026-12-11: the Process window shows the one the applicant gave,
/// and the Father / Mother / Guardian rows still fit with a fourth box in them.
library;

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sis_registrar_app/blocs/responses_bloc.dart';
import 'package:sis_registrar_app/models/enrollment_models.dart';
import 'package:sis_registrar_app/models/setup_models.dart';
import 'package:sis_registrar_app/views/responses_view.dart';

import 'ui_fixes_test.dart' show TestResponsesBloc;

void main() {
  test('a contact\'s middle name is read, sent, and part of the full name', () {
    final c = ContactModel.fromJson({'firstName': 'Juan', 'middleName': 'Santos', 'lastName': 'Reyes', 'relationType': 1, 'contactNo': '0917'});
    expect(c.middleName, 'Santos');
    expect(c.toJson()['middleName'], 'Santos');
    expect(c.fullName, 'Juan Santos Reyes');

    final none = ContactModel.fromJson({'firstName': 'Maria', 'lastName': 'Reyes', 'relationType': 2, 'contactNo': '0917'});
    expect(none.fullName, 'Maria Reyes');
    expect(none.toJson().containsKey('middleName'), isFalse);
  });

  for (final width in [1280.0, 1920.0]) {
    testWidgets('the Process window fills in the father\'s middle name and fits ${width.toInt()}px', (tester) async {
      tester.view.physicalSize = Size(width, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final bloc = TestResponsesBloc(ResponsesLoaded(
        responses: [
          EnrollmentResponseModel(
            responseId: 'r1',
            timestamp: DateTime(2026, 12, 11),
            emailAddress: 'applicant@example.com',
            isProcessed: false,
            data: const EnrollmentResponseDataModel(contacts: [
              ContactModel(firstName: 'Juan Pedro', middleName: 'Villanueva', lastName: 'Dela Cruz-Reyes', relationType: 1, occupation: '', contactNo: '09171234567'),
            ]),
          ),
        ],
        programs: const [AcademicProgramModel(programId: 1, programCode: 'BSIT', programName: 'Bachelor of Science in Information Technology')],
        terms: const [AcademicTermModel(termId: 't1', schoolYear: '2026-2027', semester: 2)],
      ));
      await tester.pumpWidget(MaterialApp(
        home: BlocProvider<ResponsesBloc>.value(value: bloc, child: const ResponsesView()),
      ));
      await tester.pumpAndSettle();

      final process = find.text('Process into application');
      await tester.ensureVisible(process);
      await tester.tap(process);
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Father / Mother / Guardian'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Father / Mother / Guardian'));
      await tester.pumpAndSettle();

      final middle = find.byWidgetPredicate((w) => w is TextField && w.decoration?.labelText == 'Middle Name');
      expect(middle, findsNWidgets(3), reason: 'father, mother and guardian');
      expect(find.widgetWithText(TextField, 'Villanueva'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
