import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sis_teacher_app/injection.dart';
import 'package:sis_teacher_app/portal.dart';
import 'package:sis_teacher_app/services/auth_service.dart';
import 'package:sis_teacher_app/views/widgets/page_header.dart';

import 'role_permissions.dart';

/// "Nothing here" and "could not look" are different answers. A dropped connection used to show the
/// first one, and on some pages Refresh did nothing afterwards.
class _Auth implements AuthService {
  @override
  Future<Map<String, String>> getAuthHeaders() async => {'Authorization': 'Bearer t'};
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

const _terms = '[{"termID":"t1","schoolYear":"2026-2027","semester":1,"isActive":true}]';

/// What each page says when a list really is empty.
final _claimsEmpty = RegExp(r'^No |^Nobody |not assigned|have no classes');

void main() {
  late bool down;
  late bool termsDown;
  late List<Uri> asked;

  Future<void> on(WidgetTester tester, Future<void> Function() body,
          {Set<String> permissions = programHeadPermissions}) => http.runWithClient(() async {
        await getIt.reset();
        setupLocator();
        getIt.allowReassignment = true;
        getIt.registerSingleton<AuthService>(_Auth());
        tester.view.physicalSize = const Size(1600, 1200);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(TeacherPortal(
            email: 'a@b', role: 4, roleName: 'Program Head', userId: 'u',
            permissions: permissions, onSignOut: () {}));
        await tester.pump(const Duration(seconds: 1));
        await tester.pump(const Duration(seconds: 1));
        await body();
      }, () => MockClient((req) async {
            asked.add(req.url);
            final terms = req.url.path.toLowerCase().endsWith('/academicterms');
            if (down || (terms && termsDown)) throw http.ClientException('Failed to fetch', req.url);
            return http.Response(terms ? _terms : '[]', 200);
          }));

  Future<void> wait(WidgetTester tester) async {
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
  }

  Set<String> shown(WidgetTester tester) => tester
      .widgetList<Text>(find.byType(Text).hitTestable())
      .map((t) => t.data ?? '')
      .where((t) => t.isNotEmpty)
      .toSet();

  setUp(() {
    down = false;
    termsDown = false;
    asked = [];
  });

  for (final page in ['My Classes', 'Grades', 'Program Overview', 'Faculty']) {
    testWidgets('$page: a lost connection is not shown as an empty list, and Refresh recovers', (tester) async {
      down = true;
      await on(tester, () async {
        await tester.tap(find.byKey(ValueKey('nav_$page')));
        await wait(tester);
        expect(find.descendant(of: find.byType(PageHeader), matching: find.text(page)).hitTestable(),
            findsOneWidget);

        final texts = shown(tester);
        expect(texts.where(_claimsEmpty.hasMatch), isEmpty);
        expect(texts.where((t) => t.contains("Can't connect")), isNotEmpty);
        expect(texts.where((t) => t.contains('ClientException')), isEmpty);

        down = false;
        asked.clear();
        await tester.tap(find.byTooltip('Refresh').hitTestable().first);
        await wait(tester);

        expect(shown(tester).where((t) => t.contains("Can't connect")), isEmpty);
        expect(find.byType(CircularProgressIndicator).hitTestable(), findsNothing);
      });
    });
  }

  for (final page in ['My Classes', 'Grades', 'Program Overview']) {
    testWidgets('$page: without the terms, the classes of every term are not shown as this one', (tester) async {
      termsDown = true;
      await on(tester, () async {
        await tester.tap(find.byKey(ValueKey('nav_$page')));
        await wait(tester);
        expect(find.descendant(of: find.byType(PageHeader), matching: find.text(page)).hitTestable(),
            findsOneWidget);
        expect(shown(tester).where((t) => t.contains("Can't connect")), isNotEmpty);
        expect(asked.where((u) => u.path.toLowerCase().contains('/classes') && !u.query.toLowerCase().contains('termid')),
            isEmpty);
        // Faculty has no term of its own; it always asks for every class.
      }, permissions: {...teacherPermissions, 'program-overview'});
    });
  }
}
