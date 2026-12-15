import 'package:flutter_bloc/flutter_bloc.dart';
import '../models/grading_models.dart';
import '../models/setup_models.dart';
import '../repositories/setup_repository.dart';
import '../repositories/student_repository.dart';
import '../utils/error_handler.dart';

/// Which students the list shows. Irregular is DBTC's own rule -- back major subjects still to
/// pass -- not the API's Studying/Graduated/Left, which is the separate standing filter. Both
/// are read-only here: only the Registrar changes either.
enum StudentType { all, regular, irregular, ready }

// Events
abstract class StudentsEvent {}

class StudentsStarted extends StudentsEvent {}

class StudentsTermSelected extends StudentsEvent {
  final String termId;
  StudentsTermSelected(this.termId);
}

/// Typing in the search box. The whole college is already in hand, so this narrows on screen.
class StudentsQueryChanged extends StudentsEvent {
  final String query;
  StudentsQueryChanged(this.query);
}

class StudentsTypeSelected extends StudentsEvent {
  final StudentType type;
  StudentsTypeSelected(this.type);
}

/// "Studying", "Graduated", "Left", or null for every standing.
class StudentsStandingSelected extends StudentsEvent {
  final String? standing;
  StudentsStandingSelected(this.standing);
}

/// One program's students; null means every program.
class StudentsProgramFiltered extends StudentsEvent {
  final String? programCode;
  StudentsProgramFiltered(this.programCode);
}

/// One year level; null means every year.
class StudentsYearFiltered extends StudentsEvent {
  final int? yearLevel;
  StudentsYearFiltered(this.yearLevel);
}

// State
class StudentsState {
  final List<AcademicTermModel> terms;
  final String? selectedTermId;
  final bool isLoadingTerms;
  final List<UserSearchResultModel> students;
  final bool isLoadingStudents;
  final List<IrregularStudentModel> irregular;
  final String query;
  final StudentType type;
  final String? standing;
  final String? programCode;
  final int? yearLevel;

  /// The irregular records failed to load. The list still shows, but without anyone marked
  /// irregular -- so this has to be said, or every student reads as regular.
  final String? irregularError;
  final String? errorMessage;

  const StudentsState({
    this.terms = const [],
    this.selectedTermId,
    this.isLoadingTerms = false,
    this.students = const [],
    this.isLoadingStudents = false,
    this.irregular = const [],
    this.query = '',
    this.type = StudentType.all,
    // Studying by default: loads are built for students who are still here, and a college's
    // graduates outnumber them. The filter shows it, so it cannot pass for the whole list.
    this.standing = StudentStandings.studying,
    this.programCode,
    this.yearLevel,
    this.irregularError,
    this.errorMessage,
  });

  bool get isLoading => isLoadingTerms || isLoadingStudents;

  Map<String, IrregularStudentModel> get irregularById =>
      {for (final s in irregular) s.userId: s};

  IrregularStudentModel? irregularFor(String userId) => irregularById[userId];

  /// Programs present in the college, for the program filter.
  List<String> get programCodes => {
        for (final s in students)
          if (s.programCode != null && s.programCode!.isNotEmpty) s.programCode!,
      }.toList()
        ..sort();

  /// Year levels present, for the year filter.
  List<int> get yearLevels => {
        for (final s in students)
          if (s.yearLevel != null) s.yearLevel!,
      }.toList()
        ..sort();

  /// The list under every filter and the search box, by surname.
  List<UserSearchResultModel> get visible {
    final byId = irregularById;
    final needle = query.trim().toLowerCase();
    final list = students.where((s) {
      if (programCode != null && s.programCode != programCode) return false;
      if (yearLevel != null && s.yearLevel != yearLevel) return false;
      if (standing != null && s.standing != standing) return false;
      final irr = byId[s.userId];
      switch (type) {
        case StudentType.regular:
          if (irr != null) return false;
        case StudentType.irregular:
          if (irr == null) return false;
        case StudentType.ready:
          if (irr == null || !irr.readyToBeRegular) return false;
        case StudentType.all:
          break;
      }
      if (needle.isEmpty) return true;
      return s.fullName.toLowerCase().contains(needle) ||
          s.email.toLowerCase().contains(needle) ||
          (s.lrn ?? '').toLowerCase().contains(needle) ||
          (s.studentId ?? '').toLowerCase().contains(needle);
    }).toList();
    list.sort((a, b) {
      final byLast = a.lastname.toLowerCase().compareTo(b.lastname.toLowerCase());
      return byLast != 0
          ? byLast
          : a.firstname.toLowerCase().compareTo(b.firstname.toLowerCase());
    });
    return list;
  }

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
    List<UserSearchResultModel>? students,
    bool? isLoadingStudents,
    List<IrregularStudentModel>? irregular,
    String? query,
    StudentType? type,
    String? standing,
    bool clearStanding = false,
    String? programCode,
    bool clearProgram = false,
    int? yearLevel,
    bool clearYear = false,
    String? irregularError,
    bool clearIrregularError = false,
    String? errorMessage,
    bool clearError = false,
  }) {
    return StudentsState(
      terms: terms ?? this.terms,
      selectedTermId: selectedTermId ?? this.selectedTermId,
      isLoadingTerms: isLoadingTerms ?? this.isLoadingTerms,
      students: students ?? this.students,
      isLoadingStudents: isLoadingStudents ?? this.isLoadingStudents,
      irregular: irregular ?? this.irregular,
      query: query ?? this.query,
      type: type ?? this.type,
      standing: clearStanding ? null : (standing ?? this.standing),
      programCode: clearProgram ? null : (programCode ?? this.programCode),
      yearLevel: clearYear ? null : (yearLevel ?? this.yearLevel),
      irregularError:
          clearIrregularError ? null : (irregularError ?? this.irregularError),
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
    on<StudentsTermSelected>(
        (e, emit) => emit(state.copyWith(selectedTermId: e.termId)));
    on<StudentsQueryChanged>((e, emit) => emit(state.copyWith(query: e.query)));
    on<StudentsTypeSelected>((e, emit) => emit(state.copyWith(type: e.type)));
    on<StudentsStandingSelected>((e, emit) => emit(state.copyWith(
        standing: e.standing, clearStanding: e.standing == null)));
    on<StudentsProgramFiltered>((e, emit) => emit(state.copyWith(
        programCode: e.programCode, clearProgram: e.programCode == null)));
    on<StudentsYearFiltered>((e, emit) => emit(
        state.copyWith(yearLevel: e.yearLevel, clearYear: e.yearLevel == null)));
  }

  Future<void> _onStarted(
      StudentsStarted event, Emitter<StudentsState> emit) async {
    emit(state.copyWith(
      isLoadingTerms: true,
      isLoadingStudents: true,
      clearError: true,
      clearIrregularError: true,
    ));

    // All three at once. Each failure is caught where its call starts, so one that fails while
    // another is still being awaited is never an uncaught error. The irregular records carry
    // their own message: a failure there must not take the student list down with it.
    Future<(T?, String?)> settle<T>(Future<T> f) => f.then<(T?, String?)>(
          (v) => (v, null),
          onError: (Object e, StackTrace st) => (null, getFriendlyErrorMessage(e, st)),
        );
    final termsFuture = settle(_setupRepo.getTerms());
    final studentsFuture = settle(_studentRepo.getAllStudents());
    final irregularFuture = settle(_studentRepo.getIrregularStudents());

    final (terms, termsError) = await termsFuture;
    if (terms != null) {
      // Newest first; keep the chosen term, else the active one, else the newest.
      terms.sort((a, b) {
        final byYear = b.schoolYear.compareTo(a.schoolYear);
        return byYear != 0 ? byYear : b.semester.compareTo(a.semester);
      });
      String? selected =
          terms.any((t) => t.termId == state.selectedTermId) ? state.selectedTermId : null;
      if (selected == null) {
        for (final t in terms) {
          if (t.isActive) selected = t.termId;
        }
      }
      selected ??= terms.isNotEmpty ? terms.first.termId : null;
      emit(state.copyWith(terms: terms, selectedTermId: selected, isLoadingTerms: false));
    } else {
      emit(state.copyWith(isLoadingTerms: false, errorMessage: termsError));
    }

    final (irregular, irregularError) = await irregularFuture;
    final (students, studentsError) = await studentsFuture;
    emit(state.copyWith(
      students: students ?? const [],
      irregular: irregular ?? const [],
      isLoadingStudents: false,
      irregularError: irregularError,
      clearIrregularError: irregularError == null,
      errorMessage: studentsError,
    ));
  }
}
