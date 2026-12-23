// F1 (batch 3): on Students, a slow answer for the student clicked first took the page back from
// the student clicked second.
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:sis_registrar_app/blocs/clearance_bloc.dart';
import 'package:sis_registrar_app/models/grading_models.dart';
import 'package:sis_registrar_app/repositories/grading_repository.dart';

class _NoSearch implements UserSearchRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Clearances implements GradeClearanceRepository {
  final answers = <String, Future<List<GradeClearanceModel>>>{};

  @override
  Future<List<GradeClearanceModel>> getClearancesForUser(String userId) =>
      answers[userId] ?? Future.value(const []);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test('the student clicked last stays on the page with their own clearances', () async {
    final repo = _Clearances();
    final bloc = ClearanceBloc(_NoSearch(), repo);
    addTearDown(bloc.close);
    final slowA = Completer<List<GradeClearanceModel>>();
    repo.answers['uA'] = slowA.future;
    repo.answers['uB'] = Future.value([
      GradeClearanceModel(clearanceId: 'cB', userId: 'uB', termId: 't1', termLabel: 'B term', isCleared: true),
    ]);

    bloc.add(SelectStudentEvent(
        const UserSearchResultModel(userId: 'uA', firstname: 'A', lastname: 'Slow', email: 'a', role: 5)));
    await Future<void>.delayed(Duration.zero);
    bloc.add(SelectStudentEvent(
        const UserSearchResultModel(userId: 'uB', firstname: 'B', lastname: 'Fast', email: 'b', role: 5)));
    await Future<void>.delayed(const Duration(milliseconds: 10));

    slowA.complete([
      GradeClearanceModel(clearanceId: 'cA', userId: 'uA', termId: 't1', termLabel: 'A term', isCleared: false),
    ]);
    await Future<void>.delayed(const Duration(milliseconds: 10));

    final state = bloc.state as ClearanceStateData;
    expect(state.selectedStudent?.userId, 'uB');
    expect(state.clearances.map((c) => c.clearanceId), ['cB']);
    expect(state.isClearanceLoading, isFalse);
  });
}
