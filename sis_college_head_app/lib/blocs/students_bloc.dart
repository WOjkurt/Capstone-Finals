import 'package:flutter_bloc/flutter_bloc.dart';
import '../models/grading_models.dart';
import '../models/setup_models.dart';
import '../repositories/setup_repository.dart';
import '../repositories/student_repository.dart';
import '../utils/error_handler.dart';

/// Which students the one list shows. Irregular is DBTC's own rule -- back
/// major subjects still to pass -- not the API's Studying/Graduated/Left,
/// which is the separate standing filter below. Both are read-only here: only
/// the Registrar changes either.
enum StudentType { all, regular, irregular }

// Events
abstract class StudentsEvent {}

class StudentsStarted extends StudentsEvent {}

class StudentsTermSelected extends StudentsEvent {
  final String termId;
  StudentsTermSelected(this.termId);
}

class StudentsSearchRequested extends StudentsEvent {
  final String query;
  StudentsSearchRequested(this.query);
}

/// Typing in the search box while the irregular list is shown: that list is
/// already in hand, so it is narrowed here rather than by another API call.
class StudentsQueryChanged extends StudentsEvent {
  final String query;
  StudentsQueryChanged(this.query);
}

class StudentsTypeSelected extends StudentsEvent {
  final StudentType type;
  StudentsTypeSelected(this.type);
}

/// "Studying", "Graduated", "Left", or null for every standing. The API does
/// the narrowing, so choosing one runs the search again.
class StudentsStandingSelected extends StudentsEvent {
  final String? standing;
  StudentsStandingSelected(this.standing);
}

/// Narrows the irregular list to one program; null means every program.
class StudentsProgramFiltered extends StudentsEvent {
  final String? programCode;
  StudentsProgramFiltered(this.programCode);
}

// State
class StudentsState {
  final List<AcademicTermModel> terms;
  final String? selectedTermId;
  final bool isLoadingTerms;
  final bool isSearching;
  final bool hasSearched;
  final String query;
  final List<UserSearchResultModel> results;
  final StudentType type;
  final String? standing;
  final List<IrregularStudentModel> irregular;
  final bool isLoadingIrregular;
  final String? irregularProgramCode;
  final String? irregularError;
  final String? errorMessage;

  const StudentsState({
    this.terms = const [],
    this.selectedTermId,
    this.isLoadingTerms = false,
    this.isSearching = false,
    this.hasSearched = false,
    this.query = '',
    this.results = const [],
    this.type = StudentType.all,
    this.standing,
    this.irregular = const [],
    this.isLoadingIrregular = false,
    this.irregularProgramCode,
    this.irregularError,
    this.errorMessage,
  });

  /// The user IDs on irregular standing, so a search result can be badged or
  /// held back without a second call.
  Set<String> get irregularIds => {for (final s in irregular) s.userId};

  /// Search results under the standing filter. Regular means "not on the
  /// irregular list"; the list is loaded once when the page opens.
  List<UserSearchResultModel> get visibleResults {
    if (type != StudentType.regular) return results;
    final ids = irregularIds;
    return results.where((r) => !ids.contains(r.userId)).toList();
  }

  bool isIrregular(UserSearchResultModel s) => irregularIds.contains(s.userId);

  /// Programs present on the irregular list, for its filter.
  List<String> get programCodes {
    final codes = <String>{
      for (final s in irregular)
        if (s.programCode != null && s.programCode!.isNotEmpty) s.programCode!,
    }.toList()
      ..sort();
    return codes;
  }

  /// The irregular list under its program filter and the search box, which
  /// narrows it here by name or LRN rather than calling the API.
  List<IrregularStudentModel> get visibleIrregular {
    final needle = query.trim().toLowerCase();
    return irregular.where((s) {
      if (irregularProgramCode != null &&
          s.programCode != irregularProgramCode) {
        return false;
      }
      if (needle.isEmpty) return true;
      return s.studentName.toLowerCase().contains(needle) ||
          (s.lrn ?? '').toLowerCase().contains(needle);
    }).toList();
  }

  /// The ones the Registrar could return to regular standing now.
  List<IrregularStudentModel> get ready =>
      visibleIrregular.where((s) => s.readyToBeRegular).toList();

  List<IrregularStudentModel> get stillShort =>
      visibleIrregular.where((s) => !s.readyToBeRegular).toList();

  AcademicTermModel? get selectedTerm {
    for (final t in terms) {
      if (t.termId == selectedTermId) return t;
    }
    return null;
  }

  StudentsState copyWith({
    List<AcademicTermModel>? terms,
    String? selectedTermId,
    bool? isLoadingTerms,
    bool? isSearching,
    bool? hasSearched,
    String? query,
    List<UserSearchResultModel>? results,
    StudentType? type,
    String? standing,
    bool clearStanding = false,
    List<IrregularStudentModel>? irregular,
    bool? isLoadingIrregular,
    String? irregularProgramCode,
    bool clearProgram = false,
    String? irregularError,
    bool clearIrregularError = false,
    String? errorMessage,
    bool clearError = false,
  }) {
    return StudentsState(
      terms: terms ?? this.terms,
      selectedTermId: selectedTermId ?? this.selectedTermId,
      isLoadingTerms: isLoadingTerms ?? this.isLoadingTerms,
      isSearching: isSearching ?? this.isSearching,
      hasSearched: hasSearched ?? this.hasSearched,
      query: query ?? this.query,
      results: results ?? this.results,
      type: type ?? this.type,
      standing: clearStanding ? null : (standing ?? this.standing),
      irregular: irregular ?? this.irregular,
      isLoadingIrregular: isLoadingIrregular ?? this.isLoadingIrregular,
      irregularProgramCode: clearProgram
          ? null
          : (irregularProgramCode ?? this.irregularProgramCode),
      irregularError: clearIrregularError
          ? null
          : (irregularError ?? this.irregularError),
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }
}

// Bloc
class StudentsBloc extends Bloc<StudentsEvent, StudentsState> {
  final StudentRepository _studentRepo;
  final AcademicSetupRepository _setupRepo;

  StudentsBloc(this._studentRepo, this._setupRepo)
      : super(const StudentsState()) {
    on<StudentsStarted>(_onStarted);
    on<StudentsTermSelected>(_onTermSelected);
    on<StudentsSearchRequested>(_onSearchRequested);
    on<StudentsQueryChanged>(_onQueryChanged);
    on<StudentsTypeSelected>(_onTypeSelected);
    on<StudentsStandingSelected>(_onStandingSelected);
    on<StudentsProgramFiltered>(_onProgramFiltered);
  }

  Future<void> _onStarted(
      StudentsStarted event, Emitter<StudentsState> emit) async {
    emit(state.copyWith(
      isLoadingTerms: true,
      isLoadingIrregular: true,
      clearError: true,
      clearIrregularError: true,
    ));
    // Both calls go out together. The irregular list carries its own message:
    // a failure there must not take the term list and the search down with it.
    final irregularFuture = _studentRepo.getIrregularStudents();
    List<IrregularStudentModel> irregular = const [];
    String? irregularError;
    try {
      irregular = await irregularFuture;
      irregular.sort((a, b) =>
          a.studentName.toLowerCase().compareTo(b.studentName.toLowerCase()));
    } catch (e, st) {
      irregularError = getFriendlyErrorMessage(e, st);
    }
    emit(state.copyWith(
      irregular: irregular,
      isLoadingIrregular: false,
      irregularError: irregularError,
      clearIrregularError: irregularError == null,
    ));
    try {
      final terms = await _setupRepo.getTerms();
      // Newest first; default to the active term, else the newest one.
      terms.sort((a, b) {
        final byYear = b.schoolYear.compareTo(a.schoolYear);
        return byYear != 0 ? byYear : b.semester.compareTo(a.semester);
      });
      String? selected = terms.any((t) => t.termId == state.selectedTermId) ? state.selectedTermId : null;
      if (selected == null) {
        for (final t in terms) {
          if (t.isActive) selected = t.termId;
        }
      }
      selected ??= terms.isNotEmpty ? terms.first.termId : null;
      emit(state.copyWith(
        terms: terms,
        selectedTermId: selected,
        isLoadingTerms: false,
      ));
    } catch (e, st) {
      emit(state.copyWith(
        isLoadingTerms: false,
        errorMessage: getFriendlyErrorMessage(e, st),
      ));
    }
  }

  void _onQueryChanged(
      StudentsQueryChanged event, Emitter<StudentsState> emit) {
    emit(state.copyWith(query: event.query));
  }

  void _onTypeSelected(
      StudentsTypeSelected event, Emitter<StudentsState> emit) {
    emit(state.copyWith(type: event.type));
  }

  Future<void> _onStandingSelected(
      StudentsStandingSelected event, Emitter<StudentsState> emit) async {
    emit(state.copyWith(
      standing: event.standing,
      clearStanding: event.standing == null,
    ));
    // The narrowing happens on the server, so a list already on screen would
    // otherwise go on showing the old standing.
    if (state.hasSearched && state.query.trim().isNotEmpty) {
      await _runSearch(state.query, emit);
    }
  }

  void _onProgramFiltered(
      StudentsProgramFiltered event, Emitter<StudentsState> emit) {
    emit(event.programCode == null
        ? state.copyWith(clearProgram: true)
        : state.copyWith(irregularProgramCode: event.programCode));
  }

  void _onTermSelected(
      StudentsTermSelected event, Emitter<StudentsState> emit) {
    emit(state.copyWith(selectedTermId: event.termId));
  }

  Future<void> _onSearchRequested(
      StudentsSearchRequested event, Emitter<StudentsState> emit) async {
    final query = event.query.trim();
    if (query.isEmpty) {
      emit(state.copyWith(
        query: '',
        results: const [],
        hasSearched: false,
        clearError: true,
      ));
      return;
    }
    await _runSearch(query, emit);
  }

  Future<void> _runSearch(String rawQuery, Emitter<StudentsState> emit) async {
    final query = rawQuery.trim();
    emit(state.copyWith(query: query, isSearching: true, clearError: true));
    try {
      final results = await _studentRepo.searchStudents(
        query,
        standing: state.standing,
      );
      emit(state.copyWith(
        results: results,
        isSearching: false,
        hasSearched: true,
      ));
    } catch (e, st) {
      emit(state.copyWith(
        isSearching: false,
        hasSearched: true,
        results: const [],
        errorMessage: getFriendlyErrorMessage(e, st),
      ));
    }
  }
}
