import 'package:flutter_bloc/flutter_bloc.dart';
import '../models/grading_models.dart';
import '../models/setup_models.dart';
import '../repositories/student_repository.dart';
import '../utils/error_handler.dart';

// ── Events ───────────────────────────────────────────────────────────────────

abstract class GradesEvent {}

class LoadGradesEvent extends GradesEvent {
  final String userId;
  final bool refresh;

  LoadGradesEvent({
    required this.userId,
    this.refresh = false,
  });
}

class SelectTermEvent extends GradesEvent {
  final AcademicTermModel term;
  final String userId;

  SelectTermEvent({
    required this.term,
    required this.userId,
  });
}

// ── States ───────────────────────────────────────────────────────────────────

abstract class GradesState {}

class GradesInitial extends GradesState {}

class GradesLoading extends GradesState {}

class GradesLoaded extends GradesState {
  final List<AcademicTermModel> terms;
  final AcademicTermModel? selectedTerm;
  final AcademicTermModel? activeTerm;
  final List<GradeClearanceModel> clearances;
  final List<GradeModel> grades;
  final bool isTermGradesLoading;

  /// Why this term's grades are withheld, when they are, in words meant for the student --
  /// including which office to see. Null when nothing is withheld, or when the API could not
  /// say; the page still renders either way.
  final String? withheldMessage;

  GradesLoaded({
    required this.terms,
    required this.selectedTerm,
    required this.activeTerm,
    required this.clearances,
    required this.grades,
    this.isTermGradesLoading = false,
    this.withheldMessage,
  });

  /// Evaluates whether grades are withheld for the currently selected term.
  /// Per the audit: If there is no clearance record for the term or isCleared == false,
  /// clearance is withheld.
  bool get isClearanceWithheld {
    if (selectedTerm == null) return false;
    final match = clearances.where((c) => c.termId == selectedTerm!.termId);
    if (match.isEmpty) return true;
    return !match.any((c) => c.isCleared);
  }

  int get totalSubjects => grades.length;

  int get passedCount => grades.where((g) {
        if (g.remarks == 1) return true;
        if (g.finalGrade != null && g.finalGrade! <= 3.0) return true;
        return false;
      }).length;

  int get failedCount => grades.where((g) {
        if (g.remarks == 2) return true;
        if (g.finalGrade != null && g.finalGrade! > 3.0) return true;
        return false;
      }).length;

  int get pendingFinalCount => grades.where((g) => g.finalGrade == null).length;

  GradesLoaded copyWith({
    List<AcademicTermModel>? terms,
    AcademicTermModel? selectedTerm,
    AcademicTermModel? activeTerm,
    List<GradeClearanceModel>? clearances,
    List<GradeModel>? grades,
    bool? isTermGradesLoading,
    String? withheldMessage,
    /// Null means "keep what is there", so clearing the notice needs its own flag -- and
    /// clearing it is the normal case when the student moves to a term that is not held.
    bool clearWithheldMessage = false,
  }) {
    return GradesLoaded(
      terms: terms ?? this.terms,
      selectedTerm: selectedTerm ?? this.selectedTerm,
      activeTerm: activeTerm ?? this.activeTerm,
      clearances: clearances ?? this.clearances,
      grades: grades ?? this.grades,
      isTermGradesLoading: isTermGradesLoading ?? this.isTermGradesLoading,
      withheldMessage: clearWithheldMessage ? withheldMessage : (withheldMessage ?? this.withheldMessage),
    );
  }
}

class GradesError extends GradesState {
  final String message;

  GradesError(this.message);
}

// ── BLoC ────────────────────────────────────────────────────────────────────

class GradesBloc extends Bloc<GradesEvent, GradesState> {
  final StudentRepository _repository;

  GradesBloc(this._repository) : super(GradesInitial()) {
    on<LoadGradesEvent>(_onLoadGrades);
    on<SelectTermEvent>(_onSelectTerm);
  }

  Future<void> _onLoadGrades(
    LoadGradesEvent event,
    Emitter<GradesState> emit,
  ) async {
    if (!event.refresh && state is! GradesLoaded) {
      emit(GradesLoading());
    }

    try {
      final results = await Future.wait([
        _repository.getAllTerms(),
        _repository.getActiveTerm(),
        _repository.getGradeClearances(event.userId),
      ]);

      final terms = results[0] as List<AcademicTermModel>;
      final activeTerm = results[1] as AcademicTermModel?;
      final clearances = results[2] as List<GradeClearanceModel>;

      // Refreshing keeps the term the student is looking at. It used to snap back to the
      // active term and reload that instead, so pressing refresh while reading last year
      // silently threw the selection away -- which reads as a button that does nothing.
      final previous = state is GradesLoaded ? (state as GradesLoaded).selectedTerm : null;
      AcademicTermModel? selectedTerm;
      if (previous != null && terms.any((t) => t.termId == previous.termId)) {
        selectedTerm = terms.firstWhere((t) => t.termId == previous.termId);
      } else if (activeTerm != null) {
        selectedTerm = terms.firstWhere(
          (t) => t.termId == activeTerm.termId,
          orElse: () => activeTerm,
        );
      } else if (terms.isNotEmpty) {
        selectedTerm = terms.first;
      }

      List<GradeModel> grades = const [];
      if (selectedTerm != null) {
        grades = await _repository.getGrades(event.userId, selectedTerm.termId);
      }

      final withheld = await _withheldMessageFor(selectedTerm, activeTerm, grades);

      emit(GradesLoaded(
        terms: terms,
        selectedTerm: selectedTerm,
        activeTerm: activeTerm,
        clearances: clearances,
        grades: grades,
        withheldMessage: withheld,
      ));
    } catch (e, st) {
      emit(GradesError(getFriendlyErrorMessage(e, st)));
    }
  }

  /// Why the student is seeing no grades for [selected], when the answer is not simply that
  /// none have been entered.
  ///
  /// The server's hold is about the term that is ACTIVE -- it reads one hold with no term on it
  /// -- so the notice only belongs to the active term. Shown against any other term it accuses
  /// the Registrar of holding a year the student was cleared for long ago, which is how this
  /// came back from testing.
  Future<String?> _withheldMessageFor(
    AcademicTermModel? selected,
    AcademicTermModel? activeTerm,
    List<GradeModel> grades,
  ) async {
    if (grades.isNotEmpty) return null;
    if (selected == null || activeTerm == null) return null;
    if (selected.termId != activeTerm.termId) return null;
    // Asked for only when the list came back empty: that is the one case where the student
    // cannot tell "nothing entered yet" from "withheld", and the one case worth a round trip.
    return _repository.getGradeVisibilityMessage();
  }

  Future<void> _onSelectTerm(
    SelectTermEvent event,
    Emitter<GradesState> emit,
  ) async {
    final currentState = state;
    if (currentState is! GradesLoaded) return;

    if (currentState.selectedTerm?.termId == event.term.termId &&
        !currentState.isTermGradesLoading) {
      return;
    }

    emit(currentState.copyWith(
      selectedTerm: event.term,
      isTermGradesLoading: true,
    ));

    try {
      final grades = await _repository.getGrades(event.userId, event.term.termId);
      emit(currentState.copyWith(
        selectedTerm: event.term,
        grades: grades,
        isTermGradesLoading: false,
        // Recomputed for the term just chosen. It used to carry over from whatever was loaded
        // first, so picking a past term that simply has no grades in it showed the hold notice
        // belonging to THIS term -- telling a student their cleared second year was on hold.
        withheldMessage: await _withheldMessageFor(event.term, currentState.activeTerm, grades),
        clearWithheldMessage: true,
      ));
    } catch (e, st) {
      emit(GradesError(getFriendlyErrorMessage(e, st)));
    }
  }
}
