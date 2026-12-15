import 'package:flutter_bloc/flutter_bloc.dart';
import '../models/grading_models.dart';
import '../models/payment_models.dart';
import '../repositories/student_repository.dart';
import '../utils/error_handler.dart';

// ── Events ───────────────────────────────────────────────────────────────────

abstract class ClearanceEvent {}

class LoadClearancesEvent extends ClearanceEvent {
  final String userId;
  final bool refresh;

  LoadClearancesEvent({
    required this.userId,
    this.refresh = false,
  });
}

// ── States ───────────────────────────────────────────────────────────────────

abstract class ClearanceState {}

class ClearanceInitial extends ClearanceState {}

class ClearanceLoading extends ClearanceState {}

class ClearanceLoaded extends ClearanceState {
  final List<GradeClearanceModel> clearances;

  /// The student's payment statement, newest term first -- every term the office has a row for,
  /// including ones they have recorded nothing against yet. Empty when there are none, and also
  /// when the lookup failed: the clearance list is the point of this screen and still shows.
  ///
  /// Terms with nothing filled in are kept rather than hidden, because the office's own printed
  /// statement keeps them. A term missing from the list would read as a term nobody has looked
  /// at, when in fact it is a term somebody has looked at and recorded nothing for.
  final List<StudentPaymentStatusModel> payments;

  /// True when the payment lookup itself failed, as opposed to coming back with nothing. The
  /// two need different words on screen: one is "nothing recorded yet", the other "try again".
  final bool paymentsFailed;

  ClearanceLoaded({
    required this.clearances,
    this.payments = const [],
    this.paymentsFailed = false,
  });

  int get totalTerms => clearances.length;

  int get clearedCount => clearances.where((c) => c.isCleared).length;

  int get withheldCount => clearances.where((c) => !c.isCleared).length;
}

class ClearanceError extends ClearanceState {
  final String message;

  ClearanceError(this.message);
}

// ── BLoC ────────────────────────────────────────────────────────────────────

class ClearanceBloc extends Bloc<ClearanceEvent, ClearanceState> {
  final StudentRepository _repository;

  ClearanceBloc(this._repository) : super(ClearanceInitial()) {
    on<LoadClearancesEvent>(_onLoadClearances);
  }

  Future<void> _onLoadClearances(
    LoadClearancesEvent event,
    Emitter<ClearanceState> emit,
  ) async {
    if (!event.refresh && state is! ClearanceLoaded) {
      emit(ClearanceLoading());
    }

    try {
      // Both at once. The payment lookup's failure is caught on its own, so it cannot break
      // the clearance list it sits beside.
      var paymentsFailed = false;
      final results = await Future.wait<Object>([
        _repository.getGradeClearances(event.userId),
        _repository.getMyPaymentStatuses().catchError((Object _) {
          paymentsFailed = true;
          return const <StudentPaymentStatusModel>[];
        }),
      ]);
      final list = results[0] as List<GradeClearanceModel>;
      final paid = results[1] as List<StudentPaymentStatusModel>;

      // Backend orders ascending (older terms first); reverse so most recent is first
      final recentFirst = list.reversed.toList();

      emit(ClearanceLoaded(
        clearances: recentFirst,
        payments: paid,
        paymentsFailed: paymentsFailed,
      ));
    } catch (e, st) {
      emit(ClearanceError(getFriendlyErrorMessage(e, st)));
    }
  }
}
