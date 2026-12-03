import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sis_registrar_app/blocs/clearance_bloc.dart';
import 'package:sis_registrar_app/models/grading_models.dart';
import 'package:sis_registrar_app/models/setup_models.dart';
import 'package:sis_registrar_app/repositories/grading_repository.dart';
import 'package:sis_registrar_app/views/widgets/student_filter_bar.dart';

/// Records what the bloc asked the API for. The point of most of these tests is the request,
/// not the reply: these filters are only correct if they reach the server, because the search
/// is capped at 20 rows.
class RecordingUserSearchRepository implements UserSearchRepository {
  int calls = 0;
  String? lastQuery;
  int? lastRole;
  bool? lastMissingLrn;
  int? lastProgramId;
  int? lastYearLevel;
  String? lastStanding;
  int? lastLimit;
  List<UserSearchResultModel> resultsToReturn = [];
  Object? throwThis;

  @override
  Future<List<UserSearchResultModel>> search({
    String? query,
    int? role,
    bool? missingLrn,
    int? programId,
    int? yearLevel,
    String? standing,
    int? limit,
  }) async {
    calls++;
    lastQuery = query;
    lastRole = role;
    lastMissingLrn = missingLrn;
    lastProgramId = programId;
    lastYearLevel = yearLevel;
    lastStanding = standing;
    lastLimit = limit;
    if (throwThis != null) throw throwThis!;
    return resultsToReturn;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class StubClearanceRepository implements GradeClearanceRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

UserSearchResultModel _student(String id, {String standing = 'Studying'}) =>
    UserSearchResultModel(
      userId: id,
      firstname: 'Test',
      lastname: id,
      email: '$id@dbtc-cebu.edu.ph',
      role: 5,
      standing: standing,
    );

void main() {
  group('ClearanceBloc student filters', () {
    late RecordingUserSearchRepository repo;
    late ClearanceBloc bloc;

    setUp(() {
      repo = RecordingUserSearchRepository();
      bloc = ClearanceBloc(repo, StubClearanceRepository());
    });

    tearDown(() => bloc.close());

    test('a year level is sent to the API, not applied to the rows on screen', () async {
      bloc.add(SetStudentFiltersEvent(yearLevel: 2));
      await Future<void>.delayed(const Duration(milliseconds: 60));

      expect(repo.lastYearLevel, 2);
      expect(repo.lastRole, 5);
      final data = bloc.state as ClearanceStateData;
      expect(data.filterYearLevel, 2);
    });

    test('standing is sent as the API spells it', () async {
      bloc.add(SetStudentFiltersEvent(standing: 'Graduated'));
      await Future<void>.delayed(const Duration(milliseconds: 60));

      expect(repo.lastStanding, 'Graduated');
    });

    test('a program is sent, and filters accumulate across separate changes', () async {
      bloc.add(SetStudentFiltersEvent(programId: 3));
      await Future<void>.delayed(const Duration(milliseconds: 60));
      bloc.add(SetStudentFiltersEvent(yearLevel: 4));
      await Future<void>.delayed(const Duration(milliseconds: 60));

      expect(repo.lastProgramId, 3, reason: 'the program must survive the second change');
      expect(repo.lastYearLevel, 4);
      final data = bloc.state as ClearanceStateData;
      expect(data.activeFilterCount, 2);
    });

    test('clearing one filter leaves the others set', () async {
      bloc.add(SetStudentFiltersEvent(programId: 3));
      await Future<void>.delayed(const Duration(milliseconds: 60));
      bloc.add(SetStudentFiltersEvent(standing: 'Left'));
      await Future<void>.delayed(const Duration(milliseconds: 60));
      bloc.add(SetStudentFiltersEvent(clearStanding: true));
      await Future<void>.delayed(const Duration(milliseconds: 60));

      expect(repo.lastStanding, isNull);
      expect(repo.lastProgramId, 3);
      final data = bloc.state as ClearanceStateData;
      expect(data.activeFilterCount, 1);
    });

    test('a filter change does not clear the typed search text', () async {
      bloc.add(SearchStudentsEvent('santos'));
      await Future<void>.delayed(const Duration(milliseconds: 400));
      bloc.add(SetStudentFiltersEvent(yearLevel: 1));
      await Future<void>.delayed(const Duration(milliseconds: 60));

      expect(repo.lastQuery, 'santos');
      expect(repo.lastYearLevel, 1);
    });

    test('the missing-LRN chip keeps the filters that are already on', () async {
      bloc.add(SetStudentFiltersEvent(yearLevel: 3, standing: 'Studying'));
      await Future<void>.delayed(const Duration(milliseconds: 60));
      bloc.add(ToggleMissingLrnFilterEvent(true));
      await Future<void>.delayed(const Duration(milliseconds: 60));

      expect(repo.lastMissingLrn, isTrue);
      expect(repo.lastYearLevel, 3, reason: 'toggling the chip must not widen the list again');
      expect(repo.lastStanding, 'Studying');
    });

    test('a filter change is not debounced, unlike typing', () async {
      bloc.add(SetStudentFiltersEvent(yearLevel: 1));
      // Shorter than the 300ms typing debounce: a deliberate click should already have fired.
      await Future<void>.delayed(const Duration(milliseconds: 80));

      expect(repo.calls, 1);
    });

    test('the active filter count includes the missing-LRN chip', () async {
      bloc.add(SetStudentFiltersEvent(yearLevel: 1));
      await Future<void>.delayed(const Duration(milliseconds: 60));
      bloc.add(ToggleMissingLrnFilterEvent(true));
      await Future<void>.delayed(const Duration(milliseconds: 60));

      expect((bloc.state as ClearanceStateData).activeFilterCount, 2);
    });

    test('a failed filtered search reports an error and stops the spinner', () async {
      repo.throwThis = Exception('offline');
      bloc.add(SetStudentFiltersEvent(yearLevel: 2));
      await Future<void>.delayed(const Duration(milliseconds: 60));

      final data = bloc.state as ClearanceStateData;
      expect(data.isSearching, isFalse);
      expect(data.errorMessage, isNotNull);
      expect(data.filterYearLevel, 2, reason: 'the chosen filter stays visible after a failure');
    });
  });

  group('standing on the student model', () {
    test('it is read from the API', () {
      final m = UserSearchResultModel.fromJson({
        'userId': 'a',
        'fullName': 'Ana Santos',
        'standing': 'Left',
      });
      expect(m.standing, 'Left');
    });

    test('an older API build that sends no standing falls back to the graduated date', () {
      final graduated = UserSearchResultModel.fromJson({
        'userId': 'a',
        'fullName': 'Ana Santos',
        'graduatedOn': '2026-04-01T00:00:00Z',
      });
      final studying = UserSearchResultModel.fromJson({
        'userId': 'b',
        'fullName': 'Ben Cruz',
      });
      expect(graduated.standing, 'Graduated');
      expect(studying.standing, 'Studying');
    });
  });

  group('StudentFilterBar widget', () {
    Widget host({
      int? programId,
      int? yearLevel,
      String? standing,
      void Function(int?)? onProgram,
      void Function(int?)? onYear,
      void Function(String?)? onStanding,
      VoidCallback? onClear,
    }) =>
        MaterialApp(
          home: Scaffold(
            body: StudentFilterBar(
              programId: programId,
              yearLevel: yearLevel,
              standing: standing,
              programs: const [
                AcademicProgramModel(programId: 1, programCode: 'BSIT', programName: 'Info Tech'),
              ],
              onProgramChanged: onProgram ?? (_) {},
              onYearLevelChanged: onYear ?? (_) {},
              onStandingChanged: onStanding ?? (_) {},
              onClearAll: onClear ?? () {},
            ),
          ),
        );

    testWidgets('starts collapsed', (tester) async {
      await tester.pumpWidget(host());
      await tester.pumpAndSettle();

      expect(find.text('Filters'), findsOneWidget);
      expect(find.byKey(const ValueKey('student_filter_year')), findsNothing);
    });

    testWidgets('opening reveals program, year level and standing', (tester) async {
      await tester.pumpWidget(host());
      await tester.tap(find.byKey(const ValueKey('student_filters_toggle')));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('student_filter_program')), findsOneWidget);
      expect(find.byKey(const ValueKey('student_filter_year')), findsOneWidget);
      expect(find.byKey(const ValueKey('student_filter_standing')), findsOneWidget);
    });

    testWidgets('picking a year level reports it', (tester) async {
      int? got;
      await tester.pumpWidget(host(onYear: (v) => got = v));
      await tester.tap(find.byKey(const ValueKey('student_filters_toggle')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('student_filter_year')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('3rd year').last, warnIfMissed: false);
      await tester.pumpAndSettle();

      expect(got, 3);
    });

    testWidgets('picking Any reports null, so the caller can clear it', (tester) async {
      int? got = 2;
      await tester.pumpWidget(host(yearLevel: 2, onYear: (v) => got = v));
      await tester.tap(find.byKey(const ValueKey('student_filters_toggle')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('student_filter_year')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Any').last, warnIfMissed: false);
      await tester.pumpAndSettle();

      expect(got, isNull);
    });

    testWidgets('the count badge counts only what is set, and Clear is offered', (tester) async {
      var cleared = false;
      await tester.pumpWidget(
          host(yearLevel: 2, standing: 'Graduated', onClear: () => cleared = true));
      await tester.pumpAndSettle();

      expect(find.text('2'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('student_filters_clear')));
      await tester.pumpAndSettle();

      expect(cleared, isTrue);
    });

    testWidgets('no Clear button when nothing is filtered', (tester) async {
      await tester.pumpWidget(host());
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('student_filters_clear')), findsNothing);
    });

    testWidgets('the standing options are exactly what the API accepts', (tester) async {
      await tester.pumpWidget(host());
      await tester.tap(find.byKey(const ValueKey('student_filters_toggle')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('student_filter_standing')));
      await tester.pumpAndSettle();

      for (final s in StudentFilterBar.standings) {
        expect(find.text(s), findsWidgets, reason: '$s must be offered');
      }
      // The untyped StudentStatus vocabulary must not leak into the UI.
      expect(find.text('Enrolled'), findsNothing);
    });
  });
}
