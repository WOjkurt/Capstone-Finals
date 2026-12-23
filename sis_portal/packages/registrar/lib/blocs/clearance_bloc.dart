import 'dart:async';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../models/grading_models.dart';
import '../repositories/grading_repository.dart';
import '../utils/error_handler.dart';

// Events
abstract class ClearanceEvent {}

class SearchStudentsEvent extends ClearanceEvent {
  final String query;
  SearchStudentsEvent(this.query);
}

/// Open one student's record from somewhere else in the app -- the Enrollment list, where the
/// row knows the account but not the whole search result the panel needs.
///
/// The query is only how the student is found: the account is what identifies them, so a search
/// that returns ten Santoses still opens the right one. Any filter in force is dropped first,
/// because a student outside the current filter would otherwise be unfindable and the jump
/// would silently do nothing.
///
/// **Give it ONE name, not a full name.** The student search matches the query against the first
/// name OR the last name, each on its own -- so "Ana Santos Cruz" is contained in neither and
/// matches nobody. Passing the whole name was why this reported that an account it had just
/// linked to could not be found.
class OpenStudentByIdEvent extends ClearanceEvent {
  final String userId;

  /// A single name to search on, normally the surname.
  final String query;

  OpenStudentByIdEvent(this.userId, this.query);
}

class SelectStudentEvent extends ClearanceEvent {
  final UserSearchResultModel student;
  SelectStudentEvent(this.student);
}

class ToggleClearanceEvent extends ClearanceEvent {
  final String termId;
  final bool isCleared;
  ToggleClearanceEvent(this.termId, this.isCleared);
}

class InitializeClearanceEvent extends ClearanceEvent {
  final String termId;
  final bool isCleared;
  InitializeClearanceEvent({required this.termId, this.isCleared = false});
}

class ToggleMissingLrnFilterEvent extends ClearanceEvent {
  final bool missingLrnOnly;
  ToggleMissingLrnFilterEvent(this.missingLrnOnly);
}

/// Program, year level and standing, set from the Students page's filter bar. All three are
/// server-side: the search returns at most 20 rows, so narrowing the page already in the
/// browser would answer "none" while matches sat beyond the cap.
class SetStudentFiltersEvent extends ClearanceEvent {
  final int? programId;
  final int? yearLevel;
  final String? standing;
  final bool clearProgramId;
  final bool clearYearLevel;
  final bool clearStanding;

  SetStudentFiltersEvent({
    this.programId,
    this.yearLevel,
    this.standing,
    this.clearProgramId = false,
    this.clearYearLevel = false,
    this.clearStanding = false,
  });
}

class StudentLrnUpdatedEvent extends ClearanceEvent {
  final String userId;
  final String? cleanLrn;
  StudentLrnUpdatedEvent(this.userId, this.cleanLrn);
}

/// A student marked graduated (a date) or unmarked (null) on their profile, so the list and the
/// profile agree without a new search.
class StudentGraduationUpdatedEvent extends ClearanceEvent {
  final String userId;
  final DateTime? graduatedOn;
  StudentGraduationUpdatedEvent(this.userId, this.graduatedOn);
}

class StudentProgramShiftedEvent extends ClearanceEvent {
  final String userId;
  final int programId;
  final String programCode;
  StudentProgramShiftedEvent(this.userId, this.programId, this.programCode);
}

// States
abstract class ClearanceState {}

class ClearanceInitial extends ClearanceState {}

class ClearanceStateData extends ClearanceState {
  final String searchQuery;
  final bool isSearching;
  final List<UserSearchResultModel> searchResults;
  final UserSearchResultModel? selectedStudent;
  final bool isClearanceLoading;
  final List<GradeClearanceModel> clearances;
  final String? togglingTermId;
  final String? errorMessage;
  final String? successMessage;
  final bool missingLrnOnly;

  /// Null means "Any" for each of these. Nothing is narrowed until the office asks.
  final int? filterProgramId;
  final int? filterYearLevel;
  final String? filterStanding;

  ClearanceStateData({
    this.searchQuery = '',
    this.isSearching = false,
    this.searchResults = const [],
    this.selectedStudent,
    this.isClearanceLoading = false,
    this.clearances = const [],
    this.togglingTermId,
    this.errorMessage,
    this.successMessage,
    this.missingLrnOnly = false,
    this.filterProgramId,
    this.filterYearLevel,
    this.filterStanding,
  });

  /// How many filters are on, for the badge that stops a narrowed list looking like the whole one.
  int get activeFilterCount => [
        filterProgramId,
        filterYearLevel,
        filterStanding,
        missingLrnOnly ? true : null,
      ].where((f) => f != null).length;

  ClearanceStateData copyWith({
    String? searchQuery,
    bool? isSearching,
    List<UserSearchResultModel>? searchResults,
    UserSearchResultModel? selectedStudent,
    /// Null means "keep the one already selected", so dropping the selection needs its own flag.
    bool clearSelectedStudent = false,
    bool? isClearanceLoading,
    List<GradeClearanceModel>? clearances,
    String? togglingTermId,
    bool clearToggling = false,
    String? errorMessage,
    String? successMessage,
    bool clearMessages = false,
    bool? missingLrnOnly,
    int? filterProgramId,
    int? filterYearLevel,
    String? filterStanding,
    bool clearFilterProgramId = false,
    bool clearFilterYearLevel = false,
    bool clearFilterStanding = false,
  }) {
    return ClearanceStateData(
      searchQuery: searchQuery ?? this.searchQuery,
      isSearching: isSearching ?? this.isSearching,
      searchResults: searchResults ?? this.searchResults,
      selectedStudent: clearSelectedStudent ? null : (selectedStudent ?? this.selectedStudent),
      isClearanceLoading: isClearanceLoading ?? this.isClearanceLoading,
      clearances: clearances ?? this.clearances,
      togglingTermId: clearToggling ? null : (togglingTermId ?? this.togglingTermId),
      errorMessage: clearMessages ? null : (errorMessage ?? this.errorMessage),
      successMessage: clearMessages ? null : (successMessage ?? this.successMessage),
      missingLrnOnly: missingLrnOnly ?? this.missingLrnOnly,
      filterProgramId: clearFilterProgramId ? null : (filterProgramId ?? this.filterProgramId),
      filterYearLevel: clearFilterYearLevel ? null : (filterYearLevel ?? this.filterYearLevel),
      filterStanding: clearFilterStanding ? null : (filterStanding ?? this.filterStanding),
    );
  }
}

// Bloc with debounce
class ClearanceBloc extends Bloc<ClearanceEvent, ClearanceState> {
  final UserSearchRepository _userRepo;
  final GradeClearanceRepository _clearanceRepo;

  /// Counts keystrokes. Each search remembers the number it was started with and gives up
  /// as soon as a newer one exists, so a slow reply can never overwrite a newer search.
  int _searchSeq = 0;

  ClearanceBloc(this._userRepo, this._clearanceRepo)
      : super(ClearanceStateData()) {
    on<SearchStudentsEvent>(_onSearchStudents);
    on<SelectStudentEvent>(_onSelectStudent);
    on<OpenStudentByIdEvent>(_onOpenStudentById);
    on<ToggleClearanceEvent>(_onToggleClearance);
    on<InitializeClearanceEvent>(_onInitializeClearance);
    on<ToggleMissingLrnFilterEvent>(_onToggleMissingLrnFilter);
    on<SetStudentFiltersEvent>(_onSetStudentFilters);
    on<StudentLrnUpdatedEvent>(_onStudentLrnUpdated);
    on<StudentProgramShiftedEvent>(_onStudentProgramShifted);
    on<StudentGraduationUpdatedEvent>(_onStudentGraduationUpdated);
  }


  Future<void> _onSearchStudents(
      SearchStudentsEvent event, Emitter<ClearanceState> emit) async {
    final mine = ++_searchSeq;

    // Wait out the typing: another keystroke within 300ms replaces this search before it starts.
    await Future<void>.delayed(const Duration(milliseconds: 300));
    if (mine != _searchSeq || emit.isDone) return;

    // Read the state now, not before the wait, so the selected student and filter are current.
    var current = state is ClearanceStateData
        ? state as ClearanceStateData
        : ClearanceStateData();

    emit(current.copyWith(
      searchQuery: event.query,
      isSearching: true,
      clearMessages: true,
    ));
    try {
      final results = await _userRepo.search(
        query: event.query,
        role: 5,
        missingLrn: current.missingLrnOnly ? true : null,
        programId: current.filterProgramId,
        yearLevel: current.filterYearLevel,
        standing: current.filterStanding,
      );
      if (mine != _searchSeq || emit.isDone) return;
      current = state is ClearanceStateData
          ? state as ClearanceStateData
          : current;
      emit(current.copyWith(
        searchQuery: event.query,
        isSearching: false,
        searchResults: results,
      ));
    } catch (e, st) {
      if (mine != _searchSeq || emit.isDone) return;
      current = state is ClearanceStateData
          ? state as ClearanceStateData
          : current;
      emit(current.copyWith(
        searchQuery: event.query,
        isSearching: false,
        errorMessage: getFriendlyErrorMessage(e, st),
      ));
    }
  }

  /// Setting a filter re-runs the search immediately, with no debounce: this is a deliberate
  /// click, not typing. It shares the keystroke counter so a filter change still cannot be
  /// overwritten by a slower search that was already in flight.
  Future<void> _onSetStudentFilters(
      SetStudentFiltersEvent event, Emitter<ClearanceState> emit) async {
    final mine = ++_searchSeq;

    final current = state is ClearanceStateData
        ? state as ClearanceStateData
        : ClearanceStateData();

    final updated = current.copyWith(
      filterProgramId: event.programId,
      filterYearLevel: event.yearLevel,
      filterStanding: event.standing,
      clearFilterProgramId: event.clearProgramId,
      clearFilterYearLevel: event.clearYearLevel,
      clearFilterStanding: event.clearStanding,
      isSearching: true,
      clearMessages: true,
    );
    emit(updated);

    try {
      final results = await _userRepo.search(
        query: updated.searchQuery,
        role: 5,
        missingLrn: updated.missingLrnOnly ? true : null,
        programId: updated.filterProgramId,
        yearLevel: updated.filterYearLevel,
        standing: updated.filterStanding,
      );
      if (mine != _searchSeq || emit.isDone) return;
      emit(updated.copyWith(isSearching: false, searchResults: results));
    } catch (e, st) {
      if (mine != _searchSeq || emit.isDone) return;
      emit(updated.copyWith(
        isSearching: false,
        errorMessage: getFriendlyErrorMessage(e, st),
      ));
    }
  }

  Future<void> _onToggleMissingLrnFilter(
      ToggleMissingLrnFilterEvent event, Emitter<ClearanceState> emit) async {
    final current = state is ClearanceStateData
        ? state as ClearanceStateData
        : ClearanceStateData();

    emit(current.copyWith(
      missingLrnOnly: event.missingLrnOnly,
      isSearching: true,
      clearMessages: true,
    ));

    try {
      final results = await _userRepo.search(
        query: current.searchQuery,
        role: 5,
        missingLrn: event.missingLrnOnly ? true : null,
        programId: current.filterProgramId,
        yearLevel: current.filterYearLevel,
        standing: current.filterStanding,
      );
      emit(current.copyWith(
        missingLrnOnly: event.missingLrnOnly,
        isSearching: false,
        searchResults: results,
      ));
    } catch (e, st) {
      emit(current.copyWith(
        missingLrnOnly: event.missingLrnOnly,
        isSearching: false,
        errorMessage: getFriendlyErrorMessage(e, st),
      ));
    }
  }

  void _onStudentProgramShifted(
      StudentProgramShiftedEvent event, Emitter<ClearanceState> emit) {
    if (state is! ClearanceStateData) return;
    final current = state as ClearanceStateData;
    UserSearchResultModel shifted(UserSearchResultModel s) =>
        s.userId == event.userId ? s.copyWith(programId: event.programId, programCode: event.programCode) : s;
    emit(current.copyWith(
      searchResults: current.searchResults.map(shifted).toList(),
      selectedStudent: current.selectedStudent == null ? null : shifted(current.selectedStudent!),
    ));
  }

  void _onStudentGraduationUpdated(
      StudentGraduationUpdatedEvent event, Emitter<ClearanceState> emit) {
    if (state is! ClearanceStateData) return;
    final current = state as ClearanceStateData;
    UserSearchResultModel updated(UserSearchResultModel s) => s.userId != event.userId
        ? s
        : s.copyWith(
            graduatedOn: event.graduatedOn,
            clearGraduatedOn: event.graduatedOn == null,
            standing: event.graduatedOn != null
                ? 'Graduated'
                : (s.standing == 'Graduated' ? 'Studying' : s.standing),
          );
    emit(current.copyWith(
      searchResults: current.searchResults.map(updated).toList(),
      selectedStudent: current.selectedStudent == null ? null : updated(current.selectedStudent!),
    ));
  }

  void _onStudentLrnUpdated(
      StudentLrnUpdatedEvent event, Emitter<ClearanceState> emit) {
    if (state is! ClearanceStateData) return;
    final current = state as ClearanceStateData;

    final updatedResults = current.searchResults.map((s) {
      if (s.userId == event.userId) {
        return s.copyWith(
          lrn: event.cleanLrn,
          clearLrn: event.cleanLrn == null || event.cleanLrn!.isEmpty,
          hasLrn: event.cleanLrn != null && event.cleanLrn!.isNotEmpty,
        );
      }
      return s;
    }).toList();

    UserSearchResultModel? updatedSelected = current.selectedStudent;
    if (current.selectedStudent?.userId == event.userId) {
      updatedSelected = current.selectedStudent!.copyWith(
        lrn: event.cleanLrn,
        clearLrn: event.cleanLrn == null || event.cleanLrn!.isEmpty,
        hasLrn: event.cleanLrn != null && event.cleanLrn!.isNotEmpty,
      );
    }

    emit(current.copyWith(
      searchResults: updatedResults,
      selectedStudent: updatedSelected,
    ));
  }

  Future<void> _onOpenStudentById(
      OpenStudentByIdEvent event, Emitter<ClearanceState> emit) async {
    final mine = ++_searchSeq;
    final current = state is ClearanceStateData
        ? state as ClearanceStateData
        : ClearanceStateData();

    emit(current.copyWith(
      searchQuery: event.query,
      isSearching: true,
      clearSelectedStudent: true,
      clearMessages: true,
      missingLrnOnly: false,
      clearFilterProgramId: true,
      clearFilterYearLevel: true,
      clearFilterStanding: true,
    ));

    try {
      // A big limit, not the search panel's default page: this is a lookup for one known
      // account, and a common surname must not push it off the end of the first twenty.
      final results = await _userRepo.search(query: event.query, role: 5, limit: 200);
      if (mine != _searchSeq || emit.isDone) return;

      final match = results.where((r) => r.userId == event.userId).toList();
      emit((state is ClearanceStateData ? state as ClearanceStateData : current).copyWith(
        searchQuery: event.query,
        isSearching: false,
        searchResults: results,
        errorMessage: match.isEmpty
            ? 'Could not open that student\'s record. Their account was not found in the '
                'student list -- search for them by name here.'
            : null,
      ));

      if (match.isNotEmpty) add(SelectStudentEvent(match.first));
    } catch (e, st) {
      if (mine != _searchSeq || emit.isDone) return;
      emit((state is ClearanceStateData ? state as ClearanceStateData : current).copyWith(
        searchQuery: event.query,
        isSearching: false,
        errorMessage: getFriendlyErrorMessage(e, st),
      ));
    }
  }

  Future<void> _onSelectStudent(
      SelectStudentEvent event, Emitter<ClearanceState> emit) async {
    final current = state is ClearanceStateData
        ? state as ClearanceStateData
        : ClearanceStateData();

    emit(current.copyWith(
      selectedStudent: event.student,
      isClearanceLoading: true,
      clearances: [],
      clearMessages: true,
    ));

    // A slow answer for a student clicked earlier used to take the page back from the student
    // clicked since. Only the answer for the student still selected is kept, and it is laid on
    // the latest state, not on the one read before the wait.
    ClearanceStateData? stillSelected() {
      final latest = state;
      return latest is ClearanceStateData && latest.selectedStudent?.userId == event.student.userId
          ? latest
          : null;
    }

    try {
      final list =
          await _clearanceRepo.getClearancesForUser(event.student.userId);
      final latest = stillSelected();
      if (latest == null) return;
      emit(latest.copyWith(
        isClearanceLoading: false,
        clearances: list,
      ));
    } catch (e, st) {
      final latest = stillSelected();
      if (latest == null) return;
      emit(latest.copyWith(
        isClearanceLoading: false,
        errorMessage: getFriendlyErrorMessage(e, st),
      ));
    }
  }

  Future<void> _onToggleClearance(
      ToggleClearanceEvent event, Emitter<ClearanceState> emit) async {
    if (state is! ClearanceStateData) return;
    final current = state as ClearanceStateData;
    if (current.selectedStudent == null) return;

    emit(current.copyWith(
      togglingTermId: event.termId,
      clearMessages: true,
    ));

    try {
      final updated = await _clearanceRepo.toggleClearance(
        current.selectedStudent!.userId,
        event.termId,
        event.isCleared,
      );

      final updatedList = current.clearances.map((c) {
        if (c.termId == event.termId) {
          return updated;
        }
        return c;
      }).toList();

      emit(current.copyWith(
        clearances: updatedList,
        clearToggling: true,
        successMessage:
            'Clearance status updated to ${event.isCleared ? "Cleared" : "Hold"}!',
      ));
    } catch (e, st) {
      emit(current.copyWith(
        clearToggling: true,
        errorMessage: getFriendlyErrorMessage(e, st),
      ));
    }
  }

  Future<void> _onInitializeClearance(
      InitializeClearanceEvent event, Emitter<ClearanceState> emit) async {
    if (state is! ClearanceStateData) return;
    final current = state as ClearanceStateData;
    if (current.selectedStudent == null) return;

    emit(current.copyWith(
      isClearanceLoading: true,
      clearMessages: true,
    ));

    try {
      final created = await _clearanceRepo.createClearance(
        userId: current.selectedStudent!.userId,
        termId: event.termId,
        isCleared: event.isCleared,
      );

      final updatedList = List<GradeClearanceModel>.from(current.clearances)
        ..add(created);

      emit(current.copyWith(
        clearances: updatedList,
        isClearanceLoading: false,
        successMessage: 'Grade clearance initialized successfully!',
      ));
    } catch (e, st) {
      emit(current.copyWith(
        isClearanceLoading: false,
        errorMessage: getFriendlyErrorMessage(e, st),
      ));
    }
  }
}
