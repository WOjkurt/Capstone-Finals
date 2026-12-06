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

  /// Every grade the student may see, across all terms. [grades] is this, narrowed to the
  /// term on screen.
  final List<GradeModel> allGrades;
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
    this.allGrades = const [],
    this.isTermGradesLoading = false,
    this.withheldMessage,
  });

  /// Evaluates whether grades are withheld for the currently selected term.
  /// Per the audit: If there is no clearance record for the term or isCleared == false,
  /// clearance is withheld.
  /// True only when the Registrar has a clearance record for this term and it is NOT cleared.
  ///
  /// No record at all used to count as withheld. It is not: it means nobody has decided yet,
  /// which is the normal state of a term the student has not finished -- including the term
  /// they are in right now. So opening My Grades, which lands on the active term, told every
  /// student their grades were being withheld pending a clearance nobody had been asked for.
  bool get isClearanceWithheld {
    if (selectedTerm == null) return false;
    final match = clearances.where((c) => c.termId == selectedTerm!.termId);
    if (match.isEmpty) return false;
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
    List<GradeModel>? allGrades,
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
      allGrades: allGrades ?? this.allGrades,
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
        _repository.getTermYearLevels(),
      ]);

      final loadedTerms = results[0] as List<AcademicTermModel>;
      final loadedActiveTerm = results[1] as AcademicTermModel?;
      final clearances = results[2] as List<GradeClearanceModel>;
      final yearLevels = results[3] as Map<String, int>;

      // Label each term with the year level the student was in at the time. The term list is
      // shared by every student, so the year level cannot live on it -- it is attached here,
      // per student. A term they were never enrolled in keeps no year level: there is nothing
      // to read it from, and a guess is worse than a blank.
      final terms = loadedTerms
          .map((t) => t.withStudentYearLevel(yearLevels[t.termId]))
          .toList();
      final activeTerm = loadedActiveTerm
          ?.withStudentYearLevel(yearLevels[loadedActiveTerm.termId]);

      // The whole record in one call, so the screen can see which terms actually have marks
      // before choosing which to open on.
      final allGrades = await _repository.getGrades(event.userId);

      // Refreshing keeps the term the student is looking at. It used to snap back to the
      // active term and reload that instead, so pressing refresh while reading last year
      // silently threw the selection away -- which reads as a button that does nothing.
      final previous = state is GradesLoaded ? (state as GradesLoaded).selectedTerm : null;
      AcademicTermModel? selectedTerm;
      if (previous != null && terms.any((t) => t.termId == previous.termId)) {
        selectedTerm = terms.firstWhere((t) => t.termId == previous.termId);
      } else {
        // Open where the student's marks are. Landing on the active term showed an empty
        // screen to anyone whose current term has not been graded yet -- which is everyone,
        // most of the year -- and left a full record sitting behind a dropdown nobody knew
        // to touch. The active term wins only when it has marks of its own.
        selectedTerm = _termWithGrades(terms, activeTerm, allGrades);
      }

      final grades = _gradesFor(selectedTerm, allGrades);
      final withheld = await _withheldMessageFor(selectedTerm, activeTerm, grades);

      emit(GradesLoaded(
        terms: terms,
        selectedTerm: selectedTerm,
        activeTerm: activeTerm,
        clearances: clearances,
        grades: grades,
        allGrades: allGrades,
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

  /// The grades belonging to one term.
  ///
  /// If NOTHING in the record carries a term, the whole record is shown rather than none of it.
  /// The API does stamp every grade with its term, so this is for the case where a student's
  /// app is newer than the server it is talking to -- the two deploy separately. Losing one
  /// term's heading is a small wrong; a student seeing an empty record is the kind of wrong
  /// that sends them to the Registrar's office.
  static List<GradeModel> _gradesFor(AcademicTermModel? term, List<GradeModel> all) {
    if (all.isNotEmpty && all.every((g) => g.termId == null)) return all;
    return term == null ? const [] : all.where((g) => g.termId == term.termId).toList();
  }

  /// The term to open on: the most recent one the student actually has marks in.
  ///
  /// The active term wins when it has marks of its own, because that is what a student checking
  /// mid-semester is after. Otherwise the newest term with anything in it, so a record is never
  /// hidden behind a dropdown. With no marks anywhere, the active term, which is where the
  /// explanation belongs.
  static AcademicTermModel? _termWithGrades(
    List<AcademicTermModel> terms,
    AcademicTermModel? activeTerm,
    List<GradeModel> all,
  ) {
    if (terms.isEmpty) return activeTerm;
    final withGrades = all.map((g) => g.termId).whereType<String>().toSet();

    if (activeTerm != null && withGrades.contains(activeTerm.termId)) {
      return terms.firstWhere((t) => t.termId == activeTerm.termId, orElse: () => activeTerm);
    }

    final candidates = terms.where((t) => withGrades.contains(t.termId)).toList()
      ..sort((a, b) {
        final year = b.schoolYear.compareTo(a.schoolYear);
        return year != 0 ? year : b.semester.compareTo(a.semester);
      });
    if (candidates.isNotEmpty) return candidates.first;

    if (activeTerm != null) {
      return terms.firstWhere((t) => t.termId == activeTerm.termId, orElse: () => activeTerm);
    }
    return terms.first;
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

    // No round trip: the whole record is already here, so moving between terms is instant.
    try {
      final grades = _gradesFor(event.term, currentState.allGrades);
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
