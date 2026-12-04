import 'package:flutter_bloc/flutter_bloc.dart';
import '../models/class_models.dart';
import '../models/grading_models.dart';
import '../models/setup_models.dart';
import '../repositories/class_repository.dart';
import '../repositories/setup_repository.dart';
import '../repositories/teacher_repository.dart';
import '../utils/error_handler.dart';

/// Which kind of subject the class list is narrowed to. Minors are the
/// College Head's to assign; majors are shown for backup cover.
enum FacultySubjectKind { all, minor, major }

/// Whether the class list is narrowed to classes that still need a teacher.
enum FacultyAssignment { all, unassigned, assigned }

class FacultyMember {
  final UserSearchResultModel teacher;
  final List<ClassModel> classes;

  const FacultyMember({required this.teacher, required this.classes});
}

// Events
abstract class FacultyEvent {}

class FacultyStarted extends FacultyEvent {}

class FacultyTermSelected extends FacultyEvent {
  final String termId;
  FacultyTermSelected(this.termId);
}

/// [programId] null means all programs.
class FacultyProgramSelected extends FacultyEvent {
  final int? programId;
  FacultyProgramSelected(this.programId);
}

/// Narrows both lists by teacher name or email, or by subject/class.
class FacultySearchChanged extends FacultyEvent {
  final String query;
  FacultySearchChanged(this.query);
}

class FacultySubjectKindSelected extends FacultyEvent {
  final FacultySubjectKind kind;
  FacultySubjectKindSelected(this.kind);
}

class FacultyAssignmentSelected extends FacultyEvent {
  final FacultyAssignment assignment;
  FacultyAssignmentSelected(this.assignment);
}

/// Reloads the current term's classes, e.g. after a schedule change.
class FacultyRefreshRequested extends FacultyEvent {}

class FacultyAssignRequested extends FacultyEvent {
  final String classId;
  final String? teacherUserId;
  FacultyAssignRequested({required this.classId, this.teacherUserId});
}

// State
class FacultyState {
  final List<AcademicTermModel> terms;
  final List<AcademicProgramModel> programs;
  final String? selectedTermId;
  final int? selectedProgramId;
  final String query;
  final FacultySubjectKind subjectKind;
  final FacultyAssignment assignment;
  final List<UserSearchResultModel> teachers;
  final List<ClassModel> classes;
  final bool isLoading;
  final bool isAssigning;
  final String? errorMessage;
  final String? successMessage;

  const FacultyState({
    this.terms = const [],
    this.programs = const [],
    this.selectedTermId,
    this.selectedProgramId,
    this.query = '',
    this.subjectKind = FacultySubjectKind.all,
    this.assignment = FacultyAssignment.all,
    this.teachers = const [],
    this.classes = const [],
    this.isLoading = false,
    this.isAssigning = false,
    this.errorMessage,
    this.successMessage,
  });

  /// Classes left by the program and subject-kind filters. The search text and
  /// the with/without-a-teacher filter are applied per section below.
  List<ClassModel> get filteredClasses => classes.where((c) {
        if (selectedProgramId != null && c.programId != selectedProgramId) {
          return false;
        }
        switch (subjectKind) {
          case FacultySubjectKind.minor:
            return c.isMinor;
          case FacultySubjectKind.major:
            return !c.isMinor;
          case FacultySubjectKind.all:
            return true;
        }
      }).toList();

  String get _needle => query.trim().toLowerCase();

  bool get hasQuery => _needle.isNotEmpty;

  /// A class matches the search by its subject code, title or section name.
  bool matchesQuery(ClassModel c) {
    if (!hasQuery) return true;
    final needle = _needle;
    return (c.subjectCode ?? '').toLowerCase().contains(needle) ||
        (c.subjectTitle ?? '').toLowerCase().contains(needle) ||
        c.className.toLowerCase().contains(needle);
  }

  bool matchesTeacher(UserSearchResultModel t) {
    if (!hasQuery) return true;
    final needle = _needle;
    return t.fullName.toLowerCase().contains(needle) ||
        t.email.toLowerCase().contains(needle);
  }

  /// Whether each section is worth drawing at all under the current filter.
  bool get showsUnassigned => assignment != FacultyAssignment.assigned;
  bool get showsFaculty => assignment != FacultyAssignment.unassigned;

  /// Classes with no teacher, minor subjects first.
  List<ClassModel> get unassignedClasses {
    if (!showsUnassigned) return const [];
    final list = filteredClasses
        .where((c) => (c.userId == null || c.userId!.isEmpty) && matchesQuery(c))
        .toList();
    list.sort((a, b) {
      if (a.isMinor != b.isMinor) return a.isMinor ? -1 : 1;
      return (a.subjectCode ?? '').compareTo(b.subjectCode ?? '');
    });
    return list;
  }

  /// Teachers with their classes in the current filter. With a program
  /// selected, shows teachers of that program plus anyone teaching in it.
  List<FacultyMember> get faculty {
    if (!showsFaculty) return const [];
    final byTeacher = <String, List<ClassModel>>{};
    for (final c in filteredClasses) {
      if (c.userId != null && c.userId!.isNotEmpty) {
        byTeacher.putIfAbsent(c.userId!, () => []).add(c);
      }
    }
    final members = teachers
        .where((t) =>
            selectedProgramId == null ||
            t.programId == selectedProgramId ||
            byTeacher.containsKey(t.userId))
        .map((t) {
          final own = byTeacher[t.userId] ?? const <ClassModel>[];
          // A teacher whose own name matches keeps their whole load; otherwise
          // only the classes that match are shown under them.
          final shown = !hasQuery || matchesTeacher(t)
              ? own
              : own.where(matchesQuery).toList();
          return FacultyMember(teacher: t, classes: shown);
        })
        .where((m) =>
            !hasQuery || matchesTeacher(m.teacher) || m.classes.isNotEmpty)
        .toList();
    members.sort((a, b) => a.teacher.lastname
        .toLowerCase()
        .compareTo(b.teacher.lastname.toLowerCase()));
    return members;
  }

  String programCodeFor(int? programId) {
    if (programId == null) return 'No program';
    for (final p in programs) {
      if (p.programId == programId) return p.programCode;
    }
    return 'Unknown';
  }

  FacultyState copyWith({
    List<AcademicTermModel>? terms,
    List<AcademicProgramModel>? programs,
    String? selectedTermId,
    int? selectedProgramId,
    bool clearProgram = false,
    String? query,
    FacultySubjectKind? subjectKind,
    FacultyAssignment? assignment,
    List<UserSearchResultModel>? teachers,
    List<ClassModel>? classes,
    bool? isLoading,
    bool? isAssigning,
    String? errorMessage,
    String? successMessage,
    bool clearMessages = false,
  }) {
    return FacultyState(
      terms: terms ?? this.terms,
      programs: programs ?? this.programs,
      selectedTermId: selectedTermId ?? this.selectedTermId,
      selectedProgramId:
          clearProgram ? null : (selectedProgramId ?? this.selectedProgramId),
      query: query ?? this.query,
      subjectKind: subjectKind ?? this.subjectKind,
      assignment: assignment ?? this.assignment,
      teachers: teachers ?? this.teachers,
      classes: classes ?? this.classes,
      isLoading: isLoading ?? this.isLoading,
      isAssigning: isAssigning ?? this.isAssigning,
      errorMessage: clearMessages ? null : (errorMessage ?? this.errorMessage),
      successMessage:
          clearMessages ? null : (successMessage ?? this.successMessage),
    );
  }
}

// Bloc
class FacultyBloc extends Bloc<FacultyEvent, FacultyState> {
  final TeacherRepository _teacherRepo;
  final ClassRepository _classRepo;
  final AcademicSetupRepository _setupRepo;

  FacultyBloc(this._teacherRepo, this._classRepo, this._setupRepo)
      : super(const FacultyState()) {
    on<FacultyStarted>(_onStarted);
    on<FacultyTermSelected>(_onTermSelected);
    on<FacultyProgramSelected>(_onProgramSelected);
    on<FacultySearchChanged>(_onSearchChanged);
    on<FacultySubjectKindSelected>(_onSubjectKindSelected);
    on<FacultyAssignmentSelected>(_onAssignmentSelected);
    on<FacultyAssignRequested>(_onAssignRequested);
    on<FacultyRefreshRequested>(_onRefreshRequested);
  }

  Future<void> _onRefreshRequested(
      FacultyRefreshRequested event, Emitter<FacultyState> emit) async {
    final termId = state.selectedTermId;
    if (termId == null) return;
    try {
      final classes = await _classRepo.getClasses(termId: termId);
      emit(state.copyWith(classes: classes, clearMessages: true));
    } catch (e, st) {
      emit(state.copyWith(errorMessage: getFriendlyErrorMessage(e, st)));
    }
  }

  Future<void> _onStarted(
      FacultyStarted event, Emitter<FacultyState> emit) async {
    emit(state.copyWith(isLoading: true, clearMessages: true));
    try {
      final results = await Future.wait([
        _setupRepo.getTerms(),
        _setupRepo.getPrograms(),
        _teacherRepo.searchTeachers(''),
      ]);
      final terms = results[0] as List<AcademicTermModel>;
      final programs = results[1] as List<AcademicProgramModel>;
      final teachers = results[2] as List<UserSearchResultModel>;

      // Newest first; default to the active term, else the newest one.
      terms.sort((a, b) {
        final byYear = b.schoolYear.compareTo(a.schoolYear);
        return byYear != 0 ? byYear : b.semester.compareTo(a.semester);
      });
      String? termId;
      for (final t in terms) {
        if (t.isActive) termId = t.termId;
      }
      termId ??= terms.isNotEmpty ? terms.first.termId : null;

      final classes = termId == null
          ? <ClassModel>[]
          : await _classRepo.getClasses(termId: termId);

      emit(state.copyWith(
        terms: terms,
        programs: programs,
        teachers: teachers,
        selectedTermId: termId,
        classes: classes,
        isLoading: false,
      ));
    } catch (e, st) {
      emit(state.copyWith(
        isLoading: false,
        errorMessage: getFriendlyErrorMessage(e, st),
      ));
    }
  }

  Future<void> _onTermSelected(
      FacultyTermSelected event, Emitter<FacultyState> emit) async {
    emit(state.copyWith(
        selectedTermId: event.termId, isLoading: true, clearMessages: true));
    try {
      final classes = await _classRepo.getClasses(termId: event.termId);
      emit(state.copyWith(classes: classes, isLoading: false));
    } catch (e, st) {
      emit(state.copyWith(
        isLoading: false,
        errorMessage: getFriendlyErrorMessage(e, st),
      ));
    }
  }

  void _onProgramSelected(
      FacultyProgramSelected event, Emitter<FacultyState> emit) {
    emit(event.programId == null
        ? state.copyWith(clearProgram: true, clearMessages: true)
        : state.copyWith(
            selectedProgramId: event.programId, clearMessages: true));
  }

  void _onSearchChanged(
      FacultySearchChanged event, Emitter<FacultyState> emit) {
    emit(state.copyWith(query: event.query, clearMessages: true));
  }

  void _onSubjectKindSelected(
      FacultySubjectKindSelected event, Emitter<FacultyState> emit) {
    emit(state.copyWith(subjectKind: event.kind, clearMessages: true));
  }

  void _onAssignmentSelected(
      FacultyAssignmentSelected event, Emitter<FacultyState> emit) {
    emit(state.copyWith(assignment: event.assignment, clearMessages: true));
  }

  Future<void> _onAssignRequested(
      FacultyAssignRequested event, Emitter<FacultyState> emit) async {
    final termId = state.selectedTermId;
    emit(state.copyWith(isAssigning: true, clearMessages: true));
    try {
      await _classRepo.assignTeacher(event.classId, event.teacherUserId);
      final classes = termId == null
          ? state.classes
          : await _classRepo.getClasses(termId: termId);
      emit(state.copyWith(
        classes: classes,
        isAssigning: false,
        successMessage: event.teacherUserId == null
            ? 'Teacher removed from the class.'
            : 'Teacher assigned.',
      ));
    } catch (e, st) {
      emit(state.copyWith(
        isAssigning: false,
        errorMessage: getFriendlyErrorMessage(e, st),
      ));
    }
  }
}
