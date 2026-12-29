import 'package:flutter_bloc/flutter_bloc.dart';
import '../models/class_models.dart';
import '../models/grading_models.dart';
import '../models/setup_models.dart';
import '../repositories/class_repository.dart';
import '../repositories/setup_repository.dart';
import '../repositories/teacher_repository.dart';
import '../utils/error_handler.dart';

/// Which kind of subject the class list is narrowed to. Minors are the College Head's to
/// assign; majors are shown for backup cover.
enum FacultySubjectKind { all, minor, major }

/// Whether the class list is narrowed to classes that still need a teacher.
enum FacultyAssignment { all, unassigned, assigned }

/// Teachers and Program Heads both teach; this narrows the staff list to one of them.
enum StaffRole { all, teacher, programHead }

/// Whether the staff list is narrowed by how much they teach this term.
enum StaffLoad { all, teaching, free }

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

/// Reloads the current term's classes, e.g. after a schedule change.
class FacultyRefreshRequested extends FacultyEvent {}

class FacultyAssignRequested extends FacultyEvent {
  final String classId;
  final String? teacherUserId;
  FacultyAssignRequested({required this.classId, this.teacherUserId});
}

/// The Teaching staff tab's filters. Null fields keep what is set.
class StaffFiltered extends FacultyEvent {
  final String? query;
  final int? programId;
  final bool clearProgram;
  final StaffRole? role;
  final StaffLoad? load;
  StaffFiltered({this.query, this.programId, this.clearProgram = false, this.role, this.load});
}

/// The Assign teachers tab's filters. Null fields keep what is set.
class ClassesFiltered extends FacultyEvent {
  final String? query;
  final int? programId;
  final bool clearProgram;
  final FacultySubjectKind? subjectKind;
  final FacultyAssignment? assignment;
  ClassesFiltered({
    this.query,
    this.programId,
    this.clearProgram = false,
    this.subjectKind,
    this.assignment,
  });
}

// State
class FacultyState {
  final List<AcademicTermModel> terms;
  final List<AcademicProgramModel> programs;
  final String? selectedTermId;
  final List<UserSearchResultModel> teachers;
  final List<ClassModel> classes;
  final bool isLoading;
  final bool isAssigning;
  final String? errorMessage;
  final String? successMessage;

  final String staffQuery;
  final int? staffProgramId;
  final StaffRole staffRole;
  final StaffLoad staffLoad;

  final String classQuery;
  final int? classProgramId;
  final FacultySubjectKind subjectKind;
  final FacultyAssignment assignment;

  const FacultyState({
    this.terms = const [],
    this.programs = const [],
    this.selectedTermId,
    this.teachers = const [],
    this.classes = const [],
    this.isLoading = false,
    this.isAssigning = false,
    this.errorMessage,
    this.successMessage,
    this.staffQuery = '',
    this.staffProgramId,
    this.staffRole = StaffRole.all,
    this.staffLoad = StaffLoad.all,
    this.classQuery = '',
    this.classProgramId,
    this.subjectKind = FacultySubjectKind.all,
    this.assignment = FacultyAssignment.all,
  });

  static bool _has(String? field, String needle) =>
      (field ?? '').toLowerCase().contains(needle);

  bool _classMatches(ClassModel c, String needle) =>
      _has(c.subjectCode, needle) ||
      _has(c.subjectTitle, needle) ||
      _has(c.className, needle) ||
      _has(c.teacherName, needle);

  /// Every teacher with the classes they hold this term, under the Teaching staff filters.
  /// The search matches the teacher, or any subject or section they teach.
  List<FacultyMember> get staff {
    final byTeacher = <String, List<ClassModel>>{};
    for (final c in classes) {
      if (c.userId != null && c.userId!.isNotEmpty) {
        byTeacher.putIfAbsent(c.userId!, () => []).add(c);
      }
    }
    final needle = staffQuery.trim().toLowerCase();
    final members = <FacultyMember>[];
    for (final t in teachers) {
      final own = byTeacher[t.userId] ?? const <ClassModel>[];
      if (staffProgramId != null && t.programId != staffProgramId) continue;
      if (staffRole == StaffRole.teacher && t.role != 3) continue;
      if (staffRole == StaffRole.programHead && t.role != 4) continue;
      if (staffLoad == StaffLoad.teaching && own.isEmpty) continue;
      if (staffLoad == StaffLoad.free && own.isNotEmpty) continue;
      if (needle.isNotEmpty &&
          !_has(t.fullName, needle) &&
          !_has(t.email, needle) &&
          !own.any((c) => _classMatches(c, needle))) {
        continue;
      }
      members.add(FacultyMember(teacher: t, classes: own));
    }
    members.sort((a, b) =>
        a.teacher.lastname.toLowerCase().compareTo(b.teacher.lastname.toLowerCase()));
    return members;
  }

  /// The term's classes under the Assign teachers filters: those without a teacher first,
  /// minors before majors, then by subject code.
  List<ClassModel> get visibleClasses {
    final needle = classQuery.trim().toLowerCase();
    final list = classes.where((c) {
      if (classProgramId != null && c.programId != classProgramId) return false;
      if (subjectKind == FacultySubjectKind.minor && !c.isMinor) return false;
      if (subjectKind == FacultySubjectKind.major && c.isMinor) return false;
      final has = c.userId != null && c.userId!.isNotEmpty;
      if (assignment == FacultyAssignment.unassigned && has) return false;
      if (assignment == FacultyAssignment.assigned && !has) return false;
      return needle.isEmpty || _classMatches(c, needle);
    }).toList();
    list.sort((a, b) {
      final aHas = a.userId != null && a.userId!.isNotEmpty;
      final bHas = b.userId != null && b.userId!.isNotEmpty;
      if (aHas != bHas) return aHas ? 1 : -1;
      if (a.isMinor != b.isMinor) return a.isMinor ? -1 : 1;
      return (a.subjectCode ?? '').compareTo(b.subjectCode ?? '');
    });
    return list;
  }

  int get unassignedCount =>
      classes.where((c) => c.userId == null || c.userId!.isEmpty).length;

  AcademicTermModel? get selectedTerm {
    for (final t in terms) {
      if (t.termId == selectedTermId) return t;
    }
    return null;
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
    List<UserSearchResultModel>? teachers,
    List<ClassModel>? classes,
    bool? isLoading,
    bool? isAssigning,
    String? errorMessage,
    String? successMessage,
    bool clearMessages = false,
    String? staffQuery,
    int? staffProgramId,
    bool clearStaffProgram = false,
    StaffRole? staffRole,
    StaffLoad? staffLoad,
    String? classQuery,
    int? classProgramId,
    bool clearClassProgram = false,
    FacultySubjectKind? subjectKind,
    FacultyAssignment? assignment,
  }) {
    return FacultyState(
      terms: terms ?? this.terms,
      programs: programs ?? this.programs,
      selectedTermId: selectedTermId ?? this.selectedTermId,
      teachers: teachers ?? this.teachers,
      classes: classes ?? this.classes,
      isLoading: isLoading ?? this.isLoading,
      isAssigning: isAssigning ?? this.isAssigning,
      errorMessage: clearMessages ? null : (errorMessage ?? this.errorMessage),
      successMessage: clearMessages ? null : (successMessage ?? this.successMessage),
      staffQuery: staffQuery ?? this.staffQuery,
      staffProgramId:
          clearStaffProgram ? null : (staffProgramId ?? this.staffProgramId),
      staffRole: staffRole ?? this.staffRole,
      staffLoad: staffLoad ?? this.staffLoad,
      classQuery: classQuery ?? this.classQuery,
      classProgramId:
          clearClassProgram ? null : (classProgramId ?? this.classProgramId),
      subjectKind: subjectKind ?? this.subjectKind,
      assignment: assignment ?? this.assignment,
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
    on<FacultyAssignRequested>(_onAssignRequested);
    on<FacultyRefreshRequested>(_onRefreshRequested);
    on<StaffFiltered>((e, emit) => emit(state.copyWith(
          clearMessages: true,
          staffQuery: e.query,
          staffProgramId: e.programId,
          clearStaffProgram: e.clearProgram,
          staffRole: e.role,
          staffLoad: e.load,
        )));
    on<ClassesFiltered>((e, emit) => emit(state.copyWith(
          clearMessages: true,
          classQuery: e.query,
          classProgramId: e.programId,
          clearClassProgram: e.clearProgram,
          subjectKind: e.subjectKind,
          assignment: e.assignment,
        )));
  }

  Future<void> _onRefreshRequested(
      FacultyRefreshRequested event, Emitter<FacultyState> emit) async {
    final termId = state.selectedTermId;
    // The first load failed, so there is no term to refresh: start again.
    if (termId == null) return _onStarted(FacultyStarted(), emit);
    try {
      final classes = await _classRepo.getClasses(termId: termId);
      if (state.selectedTermId != termId) return;
      emit(state.copyWith(classes: classes, clearMessages: true));
    } catch (e, st) {
      if (state.selectedTermId != termId) return;
      emit(state.copyWith(errorMessage: getFriendlyErrorMessage(e, st)));
    }
  }

  Future<void> _onStarted(FacultyStarted event, Emitter<FacultyState> emit) async {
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

      // Newest first; keep the chosen term, else the active one, else the newest.
      terms.sort((a, b) {
        final byYear = b.schoolYear.compareTo(a.schoolYear);
        return byYear != 0 ? byYear : b.semester.compareTo(a.semester);
      });
      String? termId =
          terms.any((t) => t.termId == state.selectedTermId) ? state.selectedTermId : null;
      if (termId == null) {
        for (final t in terms) {
          if (t.isActive) termId = t.termId;
        }
      }
      termId ??= terms.isNotEmpty ? terms.first.termId : null;

      final classes =
          termId == null ? <ClassModel>[] : await _classRepo.getClasses(termId: termId);

      emit(state.copyWith(
        terms: terms,
        programs: programs,
        teachers: teachers,
        selectedTermId: termId,
        classes: classes,
        isLoading: false,
      ));
    } catch (e, st) {
      emit(state.copyWith(isLoading: false, errorMessage: getFriendlyErrorMessage(e, st)));
    }
  }

  Future<void> _onTermSelected(
      FacultyTermSelected event, Emitter<FacultyState> emit) async {
    emit(state.copyWith(selectedTermId: event.termId, isLoading: true, clearMessages: true));
    try {
      final classes = await _classRepo.getClasses(termId: event.termId);
      // Only the term chosen now: a slow answer for an earlier choice used to land last and show
      // that term's classes under the newer term.
      if (state.selectedTermId != event.termId) return;
      emit(state.copyWith(classes: classes, isLoading: false));
    } catch (e, st) {
      if (state.selectedTermId != event.termId) return;
      // The classes still here belong to the term chosen before.
      emit(state.copyWith(
          classes: const [], isLoading: false, errorMessage: getFriendlyErrorMessage(e, st)));
    }
  }

  Future<void> _onAssignRequested(
      FacultyAssignRequested event, Emitter<FacultyState> emit) async {
    final termId = state.selectedTermId;
    emit(state.copyWith(isAssigning: true, clearMessages: true));
    try {
      await _classRepo.assignTeacher(event.classId, event.teacherUserId);
      final classes =
          termId == null ? state.classes : await _classRepo.getClasses(termId: termId);
      emit(state.copyWith(
        // The term may have changed while saving; then that term's list stays.
        classes: state.selectedTermId == termId ? classes : state.classes,
        isAssigning: false,
        successMessage: event.teacherUserId == null
            ? 'Teacher removed from the class.'
            : 'Teacher assigned.',
      ));
    } catch (e, st) {
      emit(state.copyWith(isAssigning: false, errorMessage: getFriendlyErrorMessage(e, st)));
    }
  }
}
