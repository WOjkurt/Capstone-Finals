import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sis_college_head_app/injection.dart';
import 'package:sis_college_head_app/models/grading_models.dart';
import 'package:sis_college_head_app/repositories/class_repository.dart';
import 'package:sis_college_head_app/views/widgets/student_load_dialog.dart';

import 'test_helpers.dart';

Map<String, dynamic> _load(String code, String status) => {
      'studyLoadId': 'sl-${code.replaceAll(' ', '')}',
      'subjectCode': code,
      'subjectTitle': '$code title',
      'className': 'BSIT 1A',
      'loadStatus': status,
      'termLabel': 'T',
      'units': 3,
      'schedules': [],
    };

const _student = UserSearchResultModel(
    userId: 'u1', firstname: 'Ana', lastname: 'Cruz', email: 'a@x.com', role: 5, programCode: 'BSIT', yearLevel: 1);

void main() {
  late List<http.Request> requests;
  late List<Map<String, dynamic>> advice;

  setUp(() async {
    await getIt.reset();
    requests = [];
    advice = [];
  });
  tearDown(() async => getIt.reset());

  Future<void> pump(WidgetTester tester, List<Map<String, dynamic>> loads) async {
    getIt.registerSingleton<ClassRepository>(ClassRepository(
      MockAuthService(),
      MockClient((req) async {
        requests.add(req);
        final path = req.url.path;
        if (path.startsWith('/api/studyloads/student/')) return http.Response(jsonEncode(loads), 200);
        if (path == '/api/studyloads/advice') return http.Response(jsonEncode(advice), 200);
        if (path.endsWith('/advice') && req.method == 'POST') {
          final body = jsonDecode(req.body) as Map<String, dynamic>;
          advice = [
            {'changeId': 'c1', 'studyLoadId': 'sl-IT101', 'kind': 'Drop advised', 'reason': body['reason']}
          ];
          return http.Response(jsonEncode(advice), 200);
        }
        return http.Response('[]', 200);
      }),
    ));
    await tester.binding.setSurfaceSize(const Size(1400, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(body: StudentLoadDialog(student: _student, termId: 't1', termLabel: 'T')),
    ));
    await tester.pumpAndSettle();
  }

  testWidgets('an enrolled subject can be advised for dropping, with a reason', (tester) async {
    await pump(tester, [_load('IT 101', 'Enrolled')]);

    await tester.tap(find.byKey(const ValueKey('advise_menu_sl-IT101')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Advise drop'));
    await tester.pumpAndSettle();

    // No reason, no advice.
    await tester.tap(find.byKey(const ValueKey('advice_send_button')));
    await tester.pumpAndSettle();
    expect(requests.where((r) => r.method == 'POST'), isEmpty);

    await tester.enterText(find.byKey(const ValueKey('advice_reason_field')), 'Schedule conflict');
    await tester.tap(find.byKey(const ValueKey('advice_send_button')));
    await tester.pumpAndSettle();

    final post = requests.singleWhere((r) => r.method == 'POST');
    expect(post.url.path, '/api/studyloads/sl-IT101/advice');
    expect(jsonDecode(post.body), {'loadStatus': 2, 'reason': 'Schedule conflict'});
    expect(find.byKey(const ValueKey('advice_chip_sl-IT101')), findsOneWidget);
    expect(find.text('Drop advised'), findsOneWidget);
  });

  testWidgets('a pending subject offers no advice: it is changed in the builder', (tester) async {
    await pump(tester, [_load('IT 101', 'Pending')]);

    expect(find.byKey(const ValueKey('advise_menu_sl-IT101')), findsNothing);
  });
}
