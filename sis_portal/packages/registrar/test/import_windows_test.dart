import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sis_registrar_app/models/curriculum_models.dart';
import 'package:sis_registrar_app/repositories/curriculum_repository.dart';
import 'package:sis_registrar_app/repositories/records_import_repository.dart';
import 'package:sis_registrar_app/services/auth_service.dart';
import 'package:sis_registrar_app/utils/file_pick.dart';
import 'package:sis_registrar_app/views/widgets/credits_import_dialog.dart';
import 'package:sis_registrar_app/views/widgets/curricula_tab.dart';
import 'package:sis_registrar_app/views/widgets/emails_import_dialog.dart';
import 'package:sis_registrar_app/views/widgets/forms_import_dialog.dart';
import 'package:sis_registrar_app/views/widgets/records_import_dialog.dart';

class _FakeAuth implements AuthService {
  @override
  Future<Map<String, String>> getAuthHeaders() async => {'Authorization': 'Bearer t'};

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// The check finds [skipped] rows to skip; the import itself is refused.
RecordsImportRepository _refusing(int skipped) =>
    RecordsImportRepository(_FakeAuth(), client: MockClient.streaming((request, body) async {
      final raw = utf8.decode(await body.toBytes(), allowMalformed: true);
      final dry = RegExp(r'name="dryRun"\r\n\r\n([^\r]*)').firstMatch(raw)!.group(1) == 'true';
      http.StreamedResponse answer(Object json, int status) =>
          http.StreamedResponse(Stream.value(utf8.encode(jsonEncode(json))), status);
      if (!dry) return answer({'message': 'The file could not be saved.'}, 400);
      return answer({
        'dryRun': true,
        'schoolYearsFound': ['2025-2026'],
        'newStudents': 1, 'gradesPassed': 1, 'credits': 1, 'students': 1, 'forms': 1, 'emails': 1,
        'rows': <Object>[],
        'problems': [for (var i = 1; i <= skipped; i++) {'file': 'F', 'sheet': 'S', 'row': i, 'message': 'Reason $i.'}],
        'totalProblems': skipped,
        'notes': ['Look at this.'],
      }, 200);
    }));

void main() {
  setUp(() => pickFile = ({String accept = ''}) async => PickedFile('file.xlsx', Uint8List.fromList([1])));
  tearDown(() => pickFile = ({String accept = ''}) async => null);

  Future<void> open(WidgetTester tester, Widget window) async {
    // An office laptop.
    tester.view.physicalSize = const Size(1280, 720);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: window)));
  }

  final windows = <String, (Widget Function(RecordsImportRepository), String, String, String)>{
    'grades': ((r) => RecordsImportDialog(repository: r), 'choose_grades_file', 'run_records_import', 'import_error'),
    'credits': ((r) => CreditsImportDialog(repository: r), 'choose_credits_file', 'run_credits_import', 'credits_import_error'),
    'forms': ((r) => FormsImportDialog(repository: r), 'choose_forms_file', 'run_forms_import', 'forms_import_error'),
    'emails': ((r) => EmailsImportDialog(repository: r), 'choose_emails_file', 'run_emails_import', 'emails_import_error'),
  };

  for (final MapEntry(key: name, value: (build, choose, run, error)) in windows.entries) {
    testWidgets('$name: every skipped row is listed, and a refusal is in view', (tester) async {
      await open(tester, build(_refusing(60)));
      await tester.tap(find.byKey(ValueKey(choose)));
      await tester.pumpAndSettle();

      expect(find.textContaining('Reason 1.'), findsOneWidget);
      expect(find.textContaining('Reason 60.'), findsOneWidget);
      expect(find.textContaining('and more'), findsNothing);
      expect(find.textContaining('Only the first'), findsNothing);

      // Read to the end of the list, then import.
      await tester.ensureVisible(find.textContaining('Reason 60.'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(ValueKey(run)));
      await tester.pumpAndSettle();

      final message = find.byKey(ValueKey(error));
      expect(find.descendant(of: find.byType(AlertDialog), matching: find.text('The file could not be saved.')), findsOneWidget);
      // hitTestable: really on screen, not scrolled out of the window.
      expect(message.hitTestable(), findsOneWidget);
      expect(tester.getRect(message).bottom, lessThan(tester.getRect(find.byKey(ValueKey(run))).top));

      // Still there after scrolling to the end again.
      await tester.ensureVisible(find.textContaining('Reason 60.'));
      await tester.pumpAndSettle();
      expect(message.hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  for (final (count, text) in [
    ('midtermsRecorded', '30 midterm grade(s) kept while the final grade is still to come'),
    ('midtermsAdded', '30 midterm grade(s) added to subjects that already have a final grade'),
  ]) {
    testWidgets('grades: a file that only brings midterms can be imported ($count)', (tester) async {
      // Mid-semester: the students are enrolled already, so nothing else in the file is new.
      final repo = RecordsImportRepository(_FakeAuth(), client: MockClient.streaming((request, body) async {
        await body.toBytes();
        return http.StreamedResponse(
            Stream.value(utf8.encode(jsonEncode({
              'schoolYearsFound': ['2026-2027'],
              'schoolYearsImported': ['2026-2027'],
              'existingStudents': 30,
              count: 30,
            }))),
            200);
      }));
      await open(tester, RecordsImportDialog(repository: repo));
      await tester.tap(find.byKey(const ValueKey('choose_grades_file')));
      await tester.pumpAndSettle();

      expect(find.text('Ready to import:'), findsOneWidget);
      expect(find.text(text), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('run_records_import')));
      await tester.pump();
      await tester.pump();
      expect(find.textContaining('with 30 midterm grade(s)'), findsOneWidget);
      await tester.pumpAndSettle();
    });
  }

  testWidgets('a list cut off by the server says so', (tester) async {
    await open(tester, CreditsImportDialog(repository: _refusing(200)));
    await tester.tap(find.byKey(const ValueKey('choose_credits_file')));
    await tester.pumpAndSettle();
    expect(find.text('Only the first 200 are listed.'), findsOneWidget);
  });

  testWidgets('curriculum: a prerequisite that is now a corequisite is shown, and can be the only change', (tester) async {
    await open(
      tester,
      CurriculumImportDialog(
        repo: _FakeCurricula(),
        curriculum: const CurriculumModel(
            curriculumId: 'c', programId: 1, name: '2026', effectiveFromYear: 2026, effectiveSchoolYear: '2026-2027'),
      ),
    );
    await tester.tap(find.byKey(const ValueKey('choose_csv_button')));
    await tester.pumpAndSettle();
    expect(find.textContaining('will be left as they are'), findsWidgets);
    FilledButton button() => tester.widget<FilledButton>(find.byKey(const ValueKey('run_import_button')));
    expect(button().onPressed, isNull);

    await tester.tap(find.byKey(const ValueKey('update_existing_checkbox')));
    await tester.pumpAndSettle();
    expect(find.text('1 prerequisite(s) or corequisite(s) changed to the other kind'), findsOneWidget);
    expect(button().onPressed, isNotNull);
  });
}

class _FakeCurricula implements CurriculumRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) {
    if (invocation.memberName == #importCsv) {
      return Future.value(CurriculumImportResult.fromJson({
        'dryRun': true,
        'program': 'BSIT',
        'subjects': {'create': 0, 'update': 0, 'unchanged': 10},
        'requisites': {'kindsToChange': 1},
      }));
    }
    return super.noSuchMethod(invocation);
  }
}
