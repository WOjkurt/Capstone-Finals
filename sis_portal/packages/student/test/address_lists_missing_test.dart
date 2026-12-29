import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sis_student_app/repositories/public_enrollment_repository.dart';
import 'package:sis_student_app/views/apply_view.dart';
import 'enrollment_helpers.dart';

/// In a file of its own: once read, the lists are kept for as long as the page is open.
void main() {
  testWidgets('without the address lists, the address is typed and the form goes on', (tester) async {
    tester.view.physicalSize = const Size(1000, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    var asked = 0;
    tester.binding.defaultBinaryMessenger.setMockMessageHandler('flutter/assets', (message) async {
      final key = Uri.decodeFull(utf8.decode(message!.buffer.asUint8List(message.offsetInBytes, message.lengthInBytes)));
      if (key.contains('ph_addresses')) {
        asked++;
        return null;
      }
      final file = File('build/unit_test_assets/$key');
      return file.existsSync() ? ByteData.sublistView(file.readAsBytesSync()) : null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMessageHandler('flutter/assets', null));

    await http.runWithClient(() async {
      await tester.pumpWidget(MaterialApp(home: ApplyView(repository: PublicEnrollmentRepository(), onBackToSignIn: () {})));
      await tester.pumpAndSettle();
      await tapField(tester, 'start_application_button');
      await pickFrom(tester, 'apply_course_picker', 'BSIT — BS Information Technology');
      await tapField(tester, 'next_button');
      await settleStep(tester);
      await tester.enterText(find.byKey(const ValueKey('apply:lastName')), 'Dela Cruz');
      await tester.enterText(find.byKey(const ValueKey('apply:firstName')), 'Juan');
      await typeDate(tester, 'apply:dateOfBirth', '03/14/2006');
      for (final (key, value) in [('apply:sex', 'Male'), ('apply:civilStatus', 'Single')]) {
        await tapField(tester, key);
        await tester.tap(find.text(value).last);
        await tester.pumpAndSettle();
      }
      await tapField(tester, 'next_button');
      await settleStep(tester);

      await tester.enterText(find.byKey(const ValueKey('apply_email')), 'juan@example.com');
      await tester.enterText(find.byKey(const ValueKey('apply:mobileNumber')), '09171234567');
      await pickTyped(tester, 'apply:province', 'Cebu');
      await pickTyped(tester, 'apply:cityMunicipality', 'Talisay City');
      await pickTyped(tester, 'apply:barangay', 'Tabunoc');
      await tester.enterText(find.byKey(const ValueKey('apply:zipCode')), '6045');
      await tapField(tester, 'next_button');
      await settleStep(tester);
      expect(asked, greaterThan(0));
      expect(find.textContaining('Step 4 of 6'), findsOneWidget);
    }, () => MockClient((_) async => http.Response(jsonEncode({
          'isOpen': true,
          'termLabel': '2026-2027 (2nd Sem)',
          'programs': [{'programId': 1, 'programCode': 'BSIT', 'programName': 'BS Information Technology'}],
        }), 200)));
  });
}
