import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sis_registrar_app/blocs/applications_bloc.dart';
import 'package:sis_registrar_app/injection.dart';
import 'package:sis_registrar_app/models/enrollment_models.dart';
import 'package:sis_registrar_app/portal.dart';
import 'package:sis_registrar_app/services/auth_service.dart';
import 'package:sis_registrar_app/views/applications_view.dart';
import 'package:sis_registrar_app/views/widgets/page_header.dart';

import 'role_permissions.dart';

/// "Nothing here" and "could not look" are different answers. A dropped connection used to show the
/// first one, or spin for ever, and on some pages Refresh did nothing.
class _Auth implements AuthService {
  @override
  Future<Map<String, String>> getAuthHeaders() async => {'Authorization': 'Bearer t'};
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

const _terms = '[{"termID":"t1","schoolYear":"2026-2027","semester":1,"isActive":true}]';

/// What each page says when a list really is empty.
final _claimsEmpty = RegExp(
    r'No Applications Found|Nobody is enrolling|No classes in this term|No student matched|No students found|No pending|No curriculum yet|No academic terms');

void main() {
  late bool down;

  /// The one address that fails while the rest work.
  var broken = 'nothing';

  Future<void> on(WidgetTester tester, Future<void> Function() body) => http.runWithClient(() async {
        await getIt.reset();
        setupLocator();
        getIt.allowReassignment = true;
        getIt.registerSingleton<AuthService>(_Auth());
        tester.view.physicalSize = const Size(1600, 1200);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(RegistrarPortal(
            email: 'a@b', role: 2, roleName: 'Registrar', userId: 'u',
            permissions: registrarPermissions, onSignOut: () {}));
        await tester.pump(const Duration(seconds: 1));
        await tester.pump(const Duration(seconds: 1));
        await body();
      }, () => MockClient((req) async {
            final path = req.url.path.toLowerCase();
            if (down || path.contains(broken)) throw http.ClientException('Failed to fetch', req.url);
            return http.Response(
                path.endsWith('/academicterms')
                    ? _terms
                    : path.endsWith('/enrollees')
                        ? '{"enrollees": []}'
                        : '[]',
                200);
          }));

  Future<void> wait(WidgetTester tester) async {
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
  }

  Future<void> open(WidgetTester tester, String page) async {
    if (page.startsWith('Grade')) {
      await tester.tap(find.byKey(const ValueKey('nav_Grades'))); // a group, not a page
      await wait(tester);
    }
    await tester.tap(find.byKey(ValueKey('nav_$page')));
    await wait(tester);
    // In the page's own header, not only in the menu. Otherwise this would test the Dashboard.
    expect(find.descendant(of: find.byType(PageHeader), matching: find.text(page == 'Pending loads' ? 'Pending Loads' : page)).hitTestable(),
        findsOneWidget);
  }

  Set<String> shown(WidgetTester tester) => tester
      .widgetList<Text>(find.byType(Text).hitTestable())
      .map((t) => t.data ?? '')
      .where((t) => t.isNotEmpty)
      .toSet();

  for (final page in ['Enrollment', 'Pending loads', 'Grade Sheets', 'Reports', 'Student accounts', 'Students', 'Setup']) {
    testWidgets('$page: a lost connection is not shown as an empty list, and the page recovers', (tester) async {
      down = true;
      await on(tester, () async {
        await open(tester, page);

        final texts = shown(tester);
        expect(texts.where(_claimsEmpty.hasMatch), isEmpty);
        expect(texts.where((t) => t.contains("Can't connect")), isNotEmpty);
        expect(texts.where((t) => t.contains('ClientException')), isEmpty);
        expect(find.byType(CircularProgressIndicator).hitTestable(), findsNothing);

        down = false;
        final retry = find.byKey(const ValueKey('load_retry_button')).hitTestable();
        await tester.tap(retry.evaluate().isNotEmpty
            ? retry.first
            : find.byTooltip('Refresh').hitTestable().first);
        await wait(tester);
        await wait(tester);

        expect(shown(tester).where((t) => t.contains("Can't connect") || t.contains('went wrong')), isEmpty);
        expect(find.byType(CircularProgressIndicator).hitTestable(), findsNothing);
      });
    });
  }

  testWidgets('Grade Modification: a failed search does not say nobody matched', (tester) async {
    down = false;
    await on(tester, () async {
      await open(tester, 'Grade Modification');

      down = true;
      await tester.enterText(find.byType(TextField).hitTestable().first, 'Cruz');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await wait(tester);
      final texts = shown(tester);
      expect(texts.where(_claimsEmpty.hasMatch), isEmpty);
      expect(texts.where((t) => t.contains("Can't connect")), isNotEmpty);
    });
  });

  test('trying again asks for the list that failed, with its filters', () {
    const filters = EnrollmentListFilters(enrollmentFeePaid: false);
    final again = ApplicationsView.reload(
        ApplicationsError('down', statusFilter: 'pending', filters: filters));
    expect(again.statusFilter, 'pending');
    expect(again.filters, same(filters));
  });

  testWidgets('Dashboard does not claim zero pending loads when it could not ask', (tester) async {
    down = false;
    broken = 'pending-summary';
    addTearDown(() => broken = 'nothing');
    await on(tester, () async {
      final card = find.ancestor(of: find.text('Pending Loads'), matching: find.byType(InkWell)).first;
      expect(find.descendant(of: card, matching: find.text('–')), findsOneWidget);
      expect(find.descendant(of: card, matching: find.text('0')), findsNothing);
    });
  });
}
