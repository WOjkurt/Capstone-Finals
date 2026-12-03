import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sis_registrar_app/models/setup_models.dart';
import 'package:sis_registrar_app/models/staff_model.dart';
import 'package:sis_registrar_app/views/widgets/staff_filter_bar.dart';

StaffModel _staff({
  required String id,
  required int role,
  String roleName = 'Registrar',
  bool isActive = true,
  bool isRegular = true,
  int? programId,
}) =>
    StaffModel(
      userId: id,
      firebaseUid: 'fb-$id',
      email: '$id@dbtc-cebu.edu.ph',
      role: role,
      roleName: roleName,
      firstname: 'Staff',
      lastname: id,
      isRegular: isRegular,
      isActive: isActive,
      programId: programId,
      createdAt: DateTime(2026, 12, 1),
    );

void main() {
  group('StaffFilters', () {
    test('no filters means nothing is hidden', () {
      const f = StaffFilters();
      expect(f.count, 0);
      expect(f.isEmpty, isTrue);
      expect(f.matches(_staff(id: 'a', role: 2)), isTrue);
      expect(f.matches(_staff(id: 'b', role: 7, isActive: false, isRegular: false)), isTrue);
    });

    test('role narrows to that role only', () {
      const f = StaffFilters(role: 7);
      expect(f.matches(_staff(id: 'acct', role: 7)), isTrue);
      expect(f.matches(_staff(id: 'reg', role: 2)), isFalse);
    });

    test('disabled accounts are only hidden when asked for', () {
      final disabled = _staff(id: 'x', role: 2, isActive: false);
      expect(const StaffFilters().matches(disabled), isTrue);
      expect(const StaffFilters(isActive: true).matches(disabled), isFalse);
      expect(const StaffFilters(isActive: false).matches(disabled), isTrue);
    });

    test('part-time filter reads the isRegular flag both ways', () {
      final partTime = _staff(id: 'pt', role: 3, isRegular: false);
      expect(const StaffFilters(isRegular: false).matches(partTime), isTrue);
      expect(const StaffFilters(isRegular: true).matches(partTime), isFalse);
    });

    test('filtering by program excludes the roles that have none', () {
      // A Registrar, College Head or Accounting account has no program at all, so asking for
      // one must leave them out rather than match on a null.
      final teacher = _staff(id: 't', role: 3, programId: 1);
      final accounting = _staff(id: 'a', role: 7);
      const f = StaffFilters(programId: 1);
      expect(f.matches(teacher), isTrue);
      expect(f.matches(accounting), isFalse);
    });

    test('filters combine, and all four count', () {
      const f = StaffFilters(role: 3, isActive: true, programId: 2, isRegular: false);
      expect(f.count, 4);
      expect(
          f.matches(_staff(id: 'ok', role: 3, programId: 2, isRegular: false)), isTrue);
      // Right in every way but the program.
      expect(
          f.matches(_staff(id: 'no', role: 3, programId: 1, isRegular: false)), isFalse);
    });

    test('copyWith clears a field back to Any, which a null alone cannot do', () {
      const f = StaffFilters(role: 3, isActive: true);
      expect(f.copyWith(role: null).role, 3, reason: 'null means leave alone');
      expect(f.copyWith(clearRole: true).role, isNull);
      expect(f.copyWith(clearRole: true).isActive, isTrue, reason: 'only that one is cleared');
      expect(f.copyWith(clearRole: true).count, 1);
    });
  });

  group('StaffFilterBar widget', () {
    Widget host(StaffFilters filters, ValueChanged<StaffFilters> onChanged) => MaterialApp(
          home: Scaffold(
            body: StaffFilterBar(
              filters: filters,
              programs: const [
                AcademicProgramModel(programId: 1, programCode: 'BSIT', programName: 'Info Tech'),
              ],
              onChanged: onChanged,
            ),
          ),
        );

    testWidgets('starts collapsed and shows no count', (tester) async {
      await tester.pumpWidget(host(const StaffFilters(), (_) {}));
      await tester.pumpAndSettle();

      expect(find.text('Filters'), findsOneWidget);
      expect(find.byKey(const ValueKey('staff_filter_role')), findsNothing);
      expect(find.byKey(const ValueKey('staff_filters_clear')), findsNothing);
    });

    testWidgets('opening it reveals all four fields', (tester) async {
      await tester.pumpWidget(host(const StaffFilters(), (_) {}));
      await tester.tap(find.byKey(const ValueKey('staff_filters_toggle')));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('staff_filter_role')), findsOneWidget);
      expect(find.byKey(const ValueKey('staff_filter_active')), findsOneWidget);
      expect(find.byKey(const ValueKey('staff_filter_program')), findsOneWidget);
      expect(find.byKey(const ValueKey('staff_filter_regular')), findsOneWidget);
    });

    testWidgets('picking Accounting reports role 7', (tester) async {
      StaffFilters? got;
      await tester.pumpWidget(host(const StaffFilters(), (f) => got = f));
      await tester.tap(find.byKey(const ValueKey('staff_filters_toggle')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('staff_filter_role')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Accounting').last, warnIfMissed: false);
      await tester.pumpAndSettle();

      expect(got?.role, 7);
    });

    testWidgets('the count badge appears, and Clear filters resets everything', (tester) async {
      StaffFilters? got;
      await tester.pumpWidget(
          host(const StaffFilters(role: 3, isActive: true), (f) => got = f));
      await tester.pumpAndSettle();

      expect(find.text('2'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('staff_filters_clear')));
      await tester.pumpAndSettle();

      expect(got, isNotNull);
      expect(got!.isEmpty, isTrue);
    });

    testWidgets('choosing Any clears that one field', (tester) async {
      StaffFilters? got;
      await tester.pumpWidget(host(const StaffFilters(role: 3), (f) => got = f));
      await tester.tap(find.byKey(const ValueKey('staff_filters_toggle')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('staff_filter_role')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Any').last, warnIfMissed: false);
      await tester.pumpAndSettle();

      expect(got?.role, isNull);
    });
  });
}
