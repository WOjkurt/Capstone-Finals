import 'package:flutter_bloc/flutter_bloc.dart';
import '../models/class_models.dart';
import '../models/setup_models.dart';
import '../repositories/class_repository.dart';
import '../repositories/setup_repository.dart';
import '../utils/error_handler.dart';

// Events

abstract class PendingLoadsEvent {}

class PendingLoadsStarted extends PendingLoadsEvent {}

class PendingLoadsTermSelected extends PendingLoadsEvent {
  final String termId;
  PendingLoadsTermSelected(this.termId);
}

class PendingLoadsRefreshed extends PendingLoadsEvent {}

/// Narrows the list on screen; nothing is fetched again.
class PendingLoadsFiltered extends PendingLoadsEvent {
  final String? query;
  final String? programCode;
  final bool clearProgram;
  final int? yearLevel;
  final bool clearYear;
  final bool? overloadedOnly;
  PendingLoadsFiltered({
    this.query,
    this.programCode,
    this.clearProgram = false,
    this.yearLevel,
    this.clearYear = false,
    this.overloadedOnly,
  });
}

// State

class PendingLoadsState {
  final List<AcademicTermModel> terms;
  final String? selectedTermId;
  final bool isLoadingTerms;
  final bool isLoading;
  final List<PendingStudyLoadSummaryModel> pending;
  final String? errorMessage;
  final String query;
  final String? programCode;
  final int? yearLevel;
  final bool overloadedOnly;

  const PendingLoadsState({
    this.terms = const [],
    this.selectedTermId,
    this.isLoadingTerms = false,
    this.isLoading = false,
    this.pending = const [],
    this.errorMessage,
    this.query = '',
    this.programCode,
    this.yearLevel,
    this.overloadedOnly = false,
  });

  List<String> get programCodes => {
        for (final p in pending)
          if (p.programCode != null && p.programCode!.isNotEmpty) p.programCode!,
      }.toList()
        ..sort();

  List<int> get yearLevels => {
        for (final p in pending)
          if (p.yearLevel != null) p.yearLevel!,
      }.toList()
        ..sort();

  /// The pending loads under the search box and filters, by name.
  List<PendingStudyLoadSummaryModel> get visible {
    final needle = query.trim().toLowerCase();
    return pending.where((p) {
      if (programCode != null && p.programCode != programCode) return false;
      if (yearLevel != null && p.yearLevel != yearLevel) return false;
      if (overloadedOnly && !p.isOverloaded) return false;
      if (needle.isEmpty) return true;
      return p.fullName.toLowerCase().contains(needle) ||
          (p.lrn ?? '').toLowerCase().contains(needle);
    }).toList()
      ..sort((a, b) => a.fullName.toLowerCase().compareTo(b.fullName.toLowerCase()));
  }

  AcademicTermModel? get selectedTerm {
    for (final t in terms) {
      if (t.termId == selectedTermId) return t;
    }
    return null;
  }

  int get studentCount => pending.length;

  int get subjectCount =>
      pending.fold<int>(0, (sum, p) => sum + p.pendingCount);

  int get overloadedCount => pending.where((p) => p.isOverloaded).length;

  PendingLoadsState copyWith({
    List<AcademicTermModel>? terms,
    String? selectedTermId,
    bool? isLoadingTerms,
    bool? isLoading,
    List<PendingStudyLoadSummaryModel>? pending,
    String? errorMessage,
    bool clearError = false,
    String? query,
    String? programCode,
    bool clearProgram = false,
    int? yearLevel,
    bool clearYear = false,
    bool? overloadedOnly,
  }) {
    return PendingLoadsState(
      terms: terms ?? this.terms,
      selectedTermId: selectedTermId ?? this.selectedTermId,
      isLoadingTerms: isLoadingTerms ?? this.isLoadingTerms,
      isLoading: isLoading ?? this.isLoading,
      pending: pending ?? this.pending,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
      query: query ?? this.query,
      programCode: clearProgram ? null : (programCode ?? this.programCode),
      yearLevel: clearYear ? null : (yearLevel ?? this.yearLevel),
      overloadedOnly: overloadedOnly ?? this.overloadedOnly,
    );
  }
}

// Bloc

class PendingLoadsBloc extends Bloc<PendingLoadsEvent, PendingLoadsState> {
  final ClassRepository _classRepo;
  final AcademicSetupRepository _setupRepo;

  PendingLoadsBloc(this._classRepo, this._setupRepo)
      : super(const PendingLoadsState()) {
    on<PendingLoadsStarted>(_onStarted);
    on<PendingLoadsTermSelected>(_onTermSelected);
    on<PendingLoadsRefreshed>(_onRefreshed);
    on<PendingLoadsFiltered>((e, emit) => emit(state.copyWith(
          query: e.query,
          programCode: e.programCode,
          clearProgram: e.clearProgram,
          yearLevel: e.yearLevel,
          clearYear: e.clearYear,
          overloadedOnly: e.overloadedOnly,
        )));
  }

  Future<void> _onStarted(
      PendingLoadsStarted event, Emitter<PendingLoadsState> emit) async {
    emit(state.copyWith(isLoadingTerms: true, clearError: true));
    try {
      final terms = await _setupRepo.getTerms();
      final active =
          terms.where((t) => t.isActive).firstOrNull ?? terms.firstOrNull;
      emit(state.copyWith(
        terms: terms,
        selectedTermId: active?.termId,
        isLoadingTerms: false,
      ));
      if (active != null) await _load(active.termId, emit);
    } catch (e, st) {
      emit(state.copyWith(
        isLoadingTerms: false,
        errorMessage: getFriendlyErrorMessage(e, st),
      ));
    }
  }

  Future<void> _onTermSelected(
      PendingLoadsTermSelected event, Emitter<PendingLoadsState> emit) async {
    if (event.termId == state.selectedTermId) return;
    emit(state.copyWith(selectedTermId: event.termId, clearError: true));
    await _load(event.termId, emit);
  }

  Future<void> _onRefreshed(
      PendingLoadsRefreshed event, Emitter<PendingLoadsState> emit) async {
    final termId = state.selectedTermId;
    // The first load failed, so there is no term to refresh: start again.
    if (termId == null) return _onStarted(PendingLoadsStarted(), emit);
    await _load(termId, emit);
  }

  /// Only the answer for the term chosen NOW is kept: a slow answer for a term chosen earlier
  /// used to land last and list that term's students under the newer term.
  Future<void> _load(String termId, Emitter<PendingLoadsState> emit) async {
    emit(state.copyWith(isLoading: true, clearError: true));
    try {
      final pending = await _classRepo.getPendingSummary(termId);
      if (state.selectedTermId != termId) return;
      emit(state.copyWith(pending: pending, isLoading: false));
    } catch (e, st) {
      if (state.selectedTermId != termId) return;
      emit(state.copyWith(
        isLoading: false,
        pending: const [],
        errorMessage: getFriendlyErrorMessage(e, st),
      ));
    }
  }
}
