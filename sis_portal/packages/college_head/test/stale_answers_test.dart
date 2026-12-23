// F1 (batch 3): choosing a term, then another quickly, let the slower answer for the first land
// last, so Pending loads, Assign teachers and Teaching staff listed the wrong term's rows.
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sis_college_head_app/blocs/faculty_bloc.dart';
import 'package:sis_college_head_app/blocs/pending_loads_bloc.dart';
import 'package:sis_college_head_app/repositories/class_repository.dart';
import 'package:sis_college_head_app/repositories/setup_repository.dart';
import 'package:sis_college_head_app/repositories/teacher_repository.dart';
import 'test_helpers.dart';

MockClient _api() => MockClient((r) async {
      final path = r.url.path.toLowerCase();
      final term = r.url.queryParameters['termId'];
      if (term == 'slow') await Future<void>.delayed(const Duration(milliseconds: 300));
      Object body = [];
      if (path.endsWith('/academicterms')) {
        body = [
          {'termID': 't1', 'schoolYear': '2026-2027', 'semester': 1, 'isActive': true},
          {'termID': 'slow', 'schoolYear': '2025-2026', 'semester': 1, 'isActive': false},
        ];
      }
      if (path.contains('pending-summary')) {
        body = [
          {'userId': 'u', 'fullName': 'student of $term', 'pendingCount': 1, 'pendingUnits': 3}
        ];
      }
      if (path.endsWith('/classes')) {
        body = [
          {'classID': 'c', 'subjectID': 's', 'termID': term, 'className': 'class of $term', 'schedules': []}
        ];
      }
      return http.Response(jsonEncode(body), 200);
    });

void main() {
  test('Pending loads: the last term chosen is the one listed', () async {
    final client = _api();
    final bloc = PendingLoadsBloc(
        ClassRepository(MockAuthService(), client), AcademicSetupRepository(MockAuthService(), client));
    addTearDown(bloc.close);
    bloc.add(PendingLoadsStarted());
    await Future<void>.delayed(const Duration(milliseconds: 50));

    bloc.add(PendingLoadsTermSelected('slow'));
    await Future<void>.delayed(const Duration(milliseconds: 20));
    bloc.add(PendingLoadsTermSelected('t1'));
    await Future<void>.delayed(const Duration(milliseconds: 500));

    expect(bloc.state.selectedTermId, 't1');
    expect(bloc.state.pending.map((p) => p.fullName), ['student of t1']);
  });

  test('Assign teachers and Teaching staff: the last term chosen is the one listed', () async {
    final client = _api();
    final bloc = FacultyBloc(TeacherRepository(MockAuthService(), client),
        ClassRepository(MockAuthService(), client), AcademicSetupRepository(MockAuthService(), client));
    addTearDown(bloc.close);
    bloc.add(FacultyStarted());
    await Future<void>.delayed(const Duration(milliseconds: 50));

    bloc.add(FacultyTermSelected('slow'));
    await Future<void>.delayed(const Duration(milliseconds: 20));
    bloc.add(FacultyTermSelected('t1'));
    await Future<void>.delayed(const Duration(milliseconds: 500));

    expect(bloc.state.selectedTermId, 't1');
    expect(bloc.state.classes.map((c) => c.className), ['class of t1']);
    expect(bloc.state.isLoading, isFalse);
  });
}
