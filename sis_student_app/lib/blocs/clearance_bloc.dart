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

  /// What Accounting has recorded, by term id. Empty when they have recorded nothing, and also
  /// when the lookup failed -- the clearance list is the point of this screen and still shows.
  final Map<String, StudentPaymentStatusModel> payments;

  ClearanceLoaded({
    required this.clearances,
    this.payments = const {},
  });

  /// What Accounting recorded for [termId], or null if nothing worth showing.
  StudentPaymentStatusModel? paymentFor(String termId) {
    final p = payments[termId];
    return (p != null && p.hasAnything) ? p : null;
  }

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
      // Both at once: the payment lookup soft-fails on its own, so it cannot delay or break
      // the clearance list it sits beside.
      final results = await Future.wait([
        _repository.getGradeClearances(event.userId),
        _repository.getMyPaymentStatuses(),
      ]);
      final list = results[0] as List<GradeClearanceModel>;
      final paid = results[1] as List<StudentPaymentStatusModel>;

      // Backend orders ascending (older terms first); reverse so most recent is first
      final recentFirst = list.reversed.toList();

      emit(ClearanceLoaded(
        clearances: recentFirst,
        payments: {for (final p in paid) p.termId: p},
      ));
    } catch (e, st) {
      emit(ClearanceError(getFriendlyErrorMessage(e, st)));
    }
  }
}
