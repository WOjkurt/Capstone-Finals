import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sis_registrar_app/injection.dart';
import 'package:sis_registrar_app/models/grading_models.dart';
import 'package:sis_registrar_app/repositories/grading_repository.dart';
import 'package:sis_registrar_app/repositories/student_record_repository.dart';
import 'package:sis_registrar_app/services/auth_service.dart';
import 'package:sis_registrar_app/utils/student_record_pdf.dart';
import 'package:sis_registrar_app/views/residency_view.dart';

class _FakeAuth implements AuthService {
  @override
  Future<Map<String, String>> getAuthHeaders() async => {'Authorization': 'Bearer t'};
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeSearch implements UserSearchRepository {
  @override
  Future<List<UserSearchResultModel>> search({String? query, int? role, bool? missingLrn, int? programId, int? yearLevel, String? standing, int? limit}) async => [
        const UserSearchResultModel(
            userId: 'u1', firstname: 'Ana', lastname: 'Cruz', email: 'a@x', programCode: 'BSIT', yearLevel: 2, role: 5, studentId: '25060208'),
      ];
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

StudentGradeModel _g({int? year, int sem = 1, String sy = '2020-2021'}) =>
    StudentGradeModel(gradeId: 'g', schoolYear: sy, semester: sem, termLabel: '$sy (x)', yearLevel: year);

void main() {
  group('the heading over each term', () {
    test('names the year the student was in, the semester and the school year', () {
      expect(residencyTermTitle(_g(year: 1)), '1st Year - 1st Semester - SY 2020-2021');
      expect(residencyTermTitle(_g(year: 2, sem: 2)), '2nd Year - 2nd Semester - SY 2020-2021');
      expect(residencyTermTitle(_g(year: 3, sem: 3)), '3rd Year - Summer - SY 2020-2021');
      expect(residencyTermTitle(_g(year: 4)), '4th Year - 1st Semester - SY 2020-2021');
    });

    test('leaves the year out when it is not known, rather than guessing', () {
      expect(residencyTermTitle(_g()), '1st Semester - SY 2020-2021');
    });
  });

  test('the summary says regular or irregular when the standing is known', () {
    expect(residencySummaryParts(const RecordStudentInfo(name: 'A', isRegular: true), null), ['Status: Regular']);
    expect(residencySummaryParts(const RecordStudentInfo(name: 'A', isRegular: false), null), ['Status: Irregular']);
  });

  group('Residency page', () {
    setUp(() async {
      await getIt.reset();
      final client = MockClient((req) async {
        final path = req.url.path;
        Object body = <Object>[];
        if (path.endsWith('/u1/grades')) {
          body = [
            {'gradeId': 'g1', 'subjectCode': 'IT 101', 'subjectTitle': 'Intro', 'units': 3, 'finalGrade': 1.5, 'remarks': 1, 'loadStatus': 1,
             'schoolYear': '2024-2025', 'semester': 1, 'termLabel': '2024-2025 (1st Sem)', 'yearLevel': 1},
            {'gradeId': 'g2', 'subjectCode': 'IT 201', 'subjectTitle': 'Data', 'units': 3, 'finalGrade': 2.0, 'remarks': 1, 'loadStatus': 1,
             'schoolYear': '2025-2026', 'semester': 1, 'termLabel': '2025-2026 (1st Sem)', 'yearLevel': 2},
          ];
        } else if (path.endsWith('/u1/standing')) {
          body = {'isRegular': true, 'backMajorUnitsPassed': 0, 'unitsToRegular': 6};
        } else if (path.endsWith('/u1/evaluation')) {
          body = {'programCode': 'BSIT', 'programName': 'BS Information Technology', 'yearLevel': 2,
                  'totalUnits': 160, 'earnedUnits': 6, 'inProgressUnits': 0, 'remainingUnits': 154, 'subjects': []};
        }
        return http.Response(jsonEncode(body), 200);
      });
      final auth = _FakeAuth();
      getIt.registerSingleton<AuthService>(auth);
      getIt.registerSingleton<StudentGradeRepository>(StudentGradeRepository(auth, client: client));
      getIt.registerSingleton<CreditedSubjectRepository>(CreditedSubjectRepository(auth, client: client));
      getIt.registerSingleton<StudentRecordRepository>(StudentRecordRepository(auth, client: client));
    });

    tearDown(() async => getIt.reset());

    testWidgets('find a student, then read their record term by term on screen', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1400, 1000));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(MaterialApp(home: ResidencyView(repository: _FakeSearch())));

      await tester.enterText(find.byKey(const ValueKey('residency_search')), 'Ana');
      await tester.tap(find.byKey(const ValueKey('residency_search_button')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('residency_open_u1')));
      await tester.pumpAndSettle();

      expect(find.text('1st Year - 1st Semester - SY 2024-2025'), findsOneWidget);
      expect(find.text('2nd Year - 1st Semester - SY 2025-2026'), findsOneWidget);
      expect(tester.widget<Text>(find.byKey(const ValueKey('residency_status'))).data, 'Regular');
      expect(tester.widget<Text>(find.byKey(const ValueKey('residency_year'))).data, 'Year 2');
      expect(tester.widget<Text>(find.byKey(const ValueKey('residency_gwa'))).data, '1.75');
      expect(find.text('25060208'), findsOneWidget);
      expect(find.byKey(const ValueKey('residency_print')), findsOneWidget);
    });
  });
}
